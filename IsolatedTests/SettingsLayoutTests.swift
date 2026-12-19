import AppKit
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct SettingsLayoutTests {
    @Test(arguments: SettingsRoute.allCases)
    func settingsFitsAtItsDefaultSizeWithoutCreatingAWindow(route: SettingsRoute) {
        let hostingView = NSHostingView(rootView: makeSettingsView(for: route))

        #expect(hostingView.fittingSize == SettingsView.defaultWindowSize)
        #expect(hostingView.window == nil)
    }

    @Test func settingsContentFollowsWidthAndHeightIndependently() throws {
        var presentedWindow: NSWindow?
        let coordinator = AppWindowCoordinator(present: { presentedWindow = $0 }) { selection in
            makeSettingsView(for: .intelligence, selection: selection)
        }
        coordinator.showSettings()
        let window = try #require(presentedWindow)
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        host.superview?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let split = try #require(firstSubview(of: NSSplitView.self, in: host))
        #expect(window.styleMask.contains(.resizable))
        #expect(host.bounds.size == NSSize(width: 860, height: 620))

        let sizes = [
            NSSize(width: 1040, height: SettingsView.defaultWindowSize.height),
            NSSize(width: 1040, height: 740),
            NSSize(width: SettingsView.minimumContentSize.width, height: 740)
        ]
        for size in sizes {
            window.setContentSize(size)
            host.superview?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            #expect(host.bounds.size == size)
            #expect(split.bounds.size == size)
        }
        window.setContentSize(window.contentMinSize)
        host.superview?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        #expect(window.contentLayoutRect.size == NSSize(width: 720, height: 480))
        #expect(split.bounds.size == host.bounds.size)
    }

    @Test func sidebarToggleFitsInsideTheSidebarInTheTitleBar() throws {
        let window = makeWindow(hosting: makeSettingsView(for: .intelligence))
        defer { window.contentView = nil }

        let items = try #require(window.toolbar?.items)
        let separator = try #require(items.compactMap { $0 as? NSTrackingSeparatorToolbarItem }.first)
        let sidebar = try #require(separator.splitView.arrangedSubviews.first)
        let toggle = try #require(items.prefix { $0 !== separator }.compactMap(\.view).last)
        let toggleFrame = toggle.convert(toggle.bounds, to: nil)
        #expect(!toggleFrame.isEmpty)
        #expect(sidebar.convert(sidebar.bounds, to: nil).contains(toggleFrame))
    }

    @Test func windowTitleFollowsTheSelectedSettingsPage() {
        let settings = makeSettingsView(for: .intelligence)
        let window = makeWindow(hosting: settings)
        defer { window.contentView = nil }

        #expect(window.title == SettingsRoute.intelligence.title)
        for route in [SettingsRoute.proximityUnlock, .codexReset, .intelligence] {
            settings.selection.route = route
            window.contentView?.superview?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            #expect(window.title == route.title)
        }
    }

    @Test func searchAboveTheModelListFiltersAndRestoresItsRows() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store))
        defer { window.contentView = nil }

        let content = try #require(window.contentView)
        let search = try #require(firstSubview(of: NSTextField.self, in: content))
        let table = try #require(firstSubview(of: NSTableView.self, in: content))
        #expect(search.placeholderString == "搜索模型")
        #expect(search.convert(search.bounds, to: nil).minY >= table.convert(table.visibleRect, to: nil).maxY)
        let allRows = table.numberOfRows
        #expect(allRows > 0)

        try #require(window.makeFirstResponder(search))
        let editor = try #require(search.currentEditor() as? NSTextView)
        editor.insertText("无匹配模型", replacementRange: editor.selectedRange())
        content.layoutSubtreeIfNeeded()
        #expect(table.numberOfRows == 0)

        editor.selectAll(nil)
        editor.deleteBackward(nil)
        content.layoutSubtreeIfNeeded()
        #expect(table.numberOfRows == allRows)
    }

    @Test(arguments: [NSSize(width: 720, height: 480), NSSize(width: 1040, height: 740)])
    func modelListKeepsItsTrailingEdgeDuringSidebarResizing(size: NSSize) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let settings = SettingsView(
            selection: .init(),
            intelligenceContent: AnyView(IntelligenceSettingsView(store: store)),
            codexResetContent: AnyView(EmptyView()),
            proximityContent: AnyView(EmptyView())
        )
        let window = makeWindow(hosting: settings)
        defer { window.contentView = nil }

        let host = try #require(window.contentView)
        let items = try #require(window.toolbar?.items)
        let separator = try #require(items.compactMap { $0 as? NSTrackingSeparatorToolbarItem }.first)
        let split = separator.splitView
        let controller = try #require(split.delegate as? NSSplitViewController)
        let detail = try #require(controller.splitViewItems.last)
        let table = try #require(firstSubview(of: NSTableView.self, in: detail.viewController.view))
        let scrollView = try #require(table.enclosingScrollView)
        let sidebar = try #require(split.arrangedSubviews.first)
        let trailingInset = host.bounds.maxX - scrollView.convert(scrollView.bounds, to: host).maxX
        #expect(trailingInset >= 0)
        window.setContentSize(size)
        host.superview?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let scrollFrame = scrollView.convert(scrollView.bounds, to: host)
        let leadingInset = scrollFrame.minX - sidebar.frame.maxX
        let trailingEdge = scrollFrame.maxX
        let visibleEdge = table.convert(table.visibleRect, to: host).maxX
        #expect(!table.bounds.isEmpty && host.bounds.maxX - trailingEdge == trailingInset)
        let search = try #require(firstSubview(of: NSTextField.self, in: detail.viewController.view))
        #expect(host.bounds.contains(search.convert(search.bounds, to: host)))

        // Reproduce AppKit's intermediate size requests independently of the display's animation clock.
        let width = split.widthAnchor.constraint(equalToConstant: host.bounds.width)
        width.priority = NSLayoutConstraint.Priority(999)
        width.isActive = true
        defer { width.isActive = false }
        let sizes: [(extraWidth: CGFloat, sidebarWidth: CGFloat)] = [
            (-98, 188), (-196, 180), (0, 196), (98, 208), (196, 220), (0, 196)
        ]
        for (extraWidth, sidebarWidth) in sizes {
            width.constant = host.bounds.width + extraWidth
            split.setPosition(sidebarWidth, ofDividerAt: 0)
            host.superview?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let splitFrame = split.convert(split.bounds, to: host)
            #expect(splitFrame.width == host.bounds.width)
            #expect(splitFrame.minX == host.bounds.minX)
            let tableFrame = scrollView.convert(scrollView.bounds, to: host)
            #expect(tableFrame.minX == sidebarWidth + leadingInset)
            #expect(tableFrame.maxX == trailingEdge)
            #expect(table.convert(table.visibleRect, to: host).maxX == visibleEdge)
        }
    }

    @Test(arguments: [1, 2])
    func offscreenScoreQueriesReuseCellsWithoutScrolling(lastRowChannelCount: Int) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = try await makeScrollTestStore(
            in: environment, modelCount: 40, lastRowChannelCount: lastRowChannelCount
        )
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store))
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let table = try #require(firstSubview(of: NSTableView.self, in: host))
        let last = table.numberOfRows - 1
        let visible = table.visibleRect
        try #require(!visible.intersects(table.rect(ofRow: last)))

        // Accessibility clients can query a score repeatedly while it is offscreen.
        let axCell = try #require(table.accessibilityCell(forColumn: 1, row: last) as? NSObject)
        let cell = try #require(table.view(atColumn: 1, row: last, makeIfNecessary: true))
        let boxes = accessibleElements(with: .checkBox, in: cell)
        #expect(boxes.count == lastRowChannelCount)
        let box = try #require(boxes.first)
        let readLabel: (() -> String?)? = box.accessibilityLabel
        #expect(readLabel?()?.contains("model-39") == true)
        #expect(axCell.isEqual(box.accessibilityParent()))
        let frame = window.convertToScreen(table.convert(table.frameOfCell(atColumn: 1, row: last), to: nil))
        #expect(boxes.allSatisfy { frame.intersects($0.accessibilityFrame()) })
        #expect(table.view(atColumn: 1, row: last, makeIfNecessary: true) === cell)
        #expect(table.rowView(atRow: last, makeIfNecessary: false) == nil)

        let press: (() -> Bool)? = box.accessibilityPerformPress
        #expect(press?() == true)
        #expect(store.selectedPointIDs.contains("39-0"))
        host.layoutSubtreeIfNeeded()
        let name = try #require(table.view(atColumn: 0, row: last, makeIfNecessary: true) as? NSTableCellView)
        #expect(name.textField?.stringValue == "model-39")
        let previous = try #require(table.view(atColumn: 1, row: last, makeIfNecessary: true))
        #expect(firstSubview(of: NSButton.self, in: previous)?.state == .on)
        store.selectTopPoints()
        host.layoutSubtreeIfNeeded()
        let updated = try #require(table.view(atColumn: 1, row: last, makeIfNecessary: true))
        #expect(firstSubview(of: NSButton.self, in: updated)?.isEnabled == false)
        #expect(table.visibleRect == visible)

        table.scrollRowToVisible(last)
        host.layoutSubtreeIfNeeded()
        let shown = try #require(table.view(atColumn: 1, row: last, makeIfNecessary: false))
        #expect(table.view(atColumn: 1, row: last, makeIfNecessary: true) === shown)
        #expect(firstSubview(of: NSButton.self, in: shown)?.isEnabled == false)
    }

    @Test(arguments: [1, 2])
    func modelTableScrollerAdvancesNearTheBottom(lastRowChannelCount: Int) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let modelCount = 40
        let store = try await makeScrollTestStore(
            in: environment, modelCount: modelCount, lastRowChannelCount: lastRowChannelCount
        )
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store), size: NSSize(width: 640, height: 440))
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let table = try #require(firstSubview(of: NSTableView.self, in: host))
        let scroll = try #require(table.enclosingScrollView)
        let scroller = try #require(scroll.verticalScroller)
        let clip = scroll.contentView
        if lastRowChannelCount > 1 {
            #expect(table.rect(ofRow: modelCount - 1).height > table.rect(ofRow: 0).height)
        }
        table.scrollRowToVisible(modelCount - 8)
        host.layoutSubtreeIfNeeded()
        let start = scroller.doubleValue
        var largestStepBack = 0.0
        for _ in 0..<400 {
            let before = scroller.doubleValue
            let next = clip.bounds.offsetBy(dx: 0, dy: 1)
            clip.scroll(to: clip.constrainBoundsRect(next).origin)
            scroll.reflectScrolledClipView(clip)
            host.layoutSubtreeIfNeeded()
            largestStepBack = max(largestStepBack, before - scroller.doubleValue)
            if scroller.doubleValue == 1 { break }
        }
        #expect(start < 0.9 && scroller.doubleValue > 0.99)
        #expect(largestStepBack == 0)
    }

    @Test func sortingAndFilteringRevealTheFirstModelWithoutMovingColumns() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = try await makeScrollTestStore(in: environment, modelCount: 60)
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store), size: NSSize(width: 640, height: 440))
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let table = try #require(firstSubview(of: NSTableView.self, in: host))
        let scroll = try #require(table.enclosingScrollView)
        let clip = scroll.contentView
        let column = try #require(table.tableColumns.last)
        let descending = try #require(column.sortDescriptorPrototype)
        let ascending = try #require(descending.reversedSortDescriptor as? NSSortDescriptor)
        column.width = 700
        host.layoutSubtreeIfNeeded()
        clip.scroll(to: NSPoint(x: 40, y: clip.bounds.minY))
        scroll.reflectScrolledClipView(clip)
        let start = clip.bounds.origin
        try #require(start.x > 0)

        func scrollToEnd() {
            table.scrollRowToVisible(table.numberOfRows - 1)
            host.layoutSubtreeIfNeeded()
            #expect(clip.bounds.minY > 0)
        }

        for descriptor in [descending, ascending, descending] {
            scrollToEnd()
            table.sortDescriptors = [descriptor]
            host.layoutSubtreeIfNeeded()
            #expect(clip.bounds.origin == start)
        }

        scrollToEnd()
        let search = try #require(firstSubview(of: NSTextField.self, in: host))
        try #require(window.makeFirstResponder(search))
        let editor = try #require(search.currentEditor() as? NSTextView)
        editor.insertText("1", replacementRange: editor.selectedRange())
        host.layoutSubtreeIfNeeded()
        #expect(table.numberOfRows == 15 && clip.bounds.origin == start)

        scrollToEnd()
        editor.selectAll(nil)
        editor.deleteBackward(nil)
        host.layoutSubtreeIfNeeded()
        #expect(table.numberOfRows == 60 && clip.bounds.origin == start)

        table.scrollRowToVisible(30)
        host.layoutSubtreeIfNeeded()
        let position = clip.bounds.origin
        try #require(position.y > 0)
        let update = IntelligenceResponse(
            snapshot: .init(
                batchID: "next", publishedAt: "2026-12-06T00:00:00Z", entries: Array(store.points.dropLast())
            ),
            displayNames: nil, effortDisplayNames: nil, hiddenModelIds: nil, qualityScores: nil
        )
        environment.transport.respond(with: try JSONEncoder().encode(update))
        await store.refresh()
        host.layoutSubtreeIfNeeded()
        #expect(table.numberOfRows == 59 && clip.bounds.origin == position)
    }

    @Test(arguments: [1, 2])
    func scrolledCheckboxTracksTheDisplayedModelAndSelectionLimit(lastRowChannelCount: Int) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let modelCount = 40
        let last = modelCount - 1
        let store = try await makeScrollTestStore(
            in: environment, modelCount: modelCount, lastRowChannelCount: lastRowChannelCount
        )
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store))
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let table = try #require(firstSubview(of: NSTableView.self, in: host))
        let clip = try #require(table.enclosingScrollView?.contentView)
        func checkbox(in row: Int) throws -> NSButton {
            let cell = try #require(table.view(atColumn: 1, row: row, makeIfNecessary: true))
            return try #require(firstSubview(of: NSButton.self, in: cell))
        }

        let column = try #require(table.tableColumns.last)
        column.width = column.minWidth
        store.selectTopPoints()
        host.layoutSubtreeIfNeeded()
        table.scrollRowToVisible(last)
        host.layoutSubtreeIfNeeded()
        let button = try checkbox(in: last)
        let position = clip.bounds.origin
        #expect(!button.isEnabled && button.state == .off)
        if lastRowChannelCount > 1 {
            let caption = try #require(firstSubview(of: NSTextField.self, in: button))
            let fullSize = try #require(caption.cell?.cellSize)
            #expect(caption.bounds.width < fullSize.width)
        }
        let effort = lastRowChannelCount > 1 ? "high · route-0" : "high"
        let details = "model-\(last)，\(effort)，综合分 \(button.title)"
        #expect(button.toolTip == "\(details)\n最多只能追踪 8 项")

        store.clearSelection()
        host.layoutSubtreeIfNeeded()
        #expect(button.isEnabled && clip.bounds.origin == position)
        #expect(button.toolTip == details)
        button.performClick(nil)
        #expect(store.selectedPointIDs == ["\(last)-0"])

        table.scrollRowToVisible(0)
        host.layoutSubtreeIfNeeded()
        #expect(try checkbox(in: 0).state == .off)
        table.scrollRowToVisible(last)
        host.layoutSubtreeIfNeeded()
        #expect(try checkbox(in: last).state == .on)
        #expect(try checkbox(in: last).toolTip == details)
    }

    @Test func showsAndSelectsEachChannelInOneEffortCell() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store).environment(\.accessibilityEnabled, true))
        defer { window.contentView = nil }

        let content = try #require(window.contentView)
        let table = try #require(firstSubview(of: NSTableView.self, in: content))
        #expect(table.numberOfRows == 1)
        #expect(table.tableColumns.map(\.title) == ["模型 / 综合分", "max", "high"])
        let cell = try #require(table.view(atColumn: 1, row: 0, makeIfNecessary: true))
        let caption = try #require(firstSubview(of: NSTextField.self, in: cell))
        let captionSize = try #require(caption.cell?.cellSize)
        #expect(caption.stringValue == "route-b" && caption.bounds.width >= captionSize.width)
        let center = NSPoint(x: caption.bounds.midX, y: caption.bounds.midY)
        #expect(cell.hitTest(caption.convert(center, to: cell.superview)) is NSButton)

        let boxes = accessibleElements(with: .checkBox, in: cell)
        let labels = boxes.compactMap { element in
            let readLabel: (() -> String?)? = element.accessibilityLabel
            return readLabel?()
        }
        #expect(labels == ["Synthetic，max · route-b，综合分 87.75", "Synthetic，max · route-a，综合分 暂无"])
        let values = boxes.compactMap { element in
            let readValue: (() -> Any?)? = element.accessibilityValue
            return (readValue?() as? NSNumber)?.intValue
        }
        #expect(values == [1, 0])

        let frames = boxes.compactMap { element in
            let readFrame: (() -> NSRect)? = element.accessibilityFrame
            return readFrame?()
        }
        try #require(frames.count == 2)
        let cellFrame = window.convertToScreen(cell.convert(cell.bounds, to: nil))
        #expect(frames.allSatisfy { !$0.isEmpty && cellFrame.insetBy(dx: -1, dy: -1).contains($0) })
        #expect(!frames[0].intersects(frames[1]))

        let press: (() -> Bool)? = boxes[1].accessibilityPerformPress
        #expect(press?() == true)
        #expect(store.selectedPointIDs == ["route-b:synthetic:xhigh", "route-a:synthetic:xhigh"])
    }

    @Test func effortHeadersCycleThroughHighestScoreDescendingAscendingAndDefault() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let scores: [(String, String, String, Double?)] = [
            ("Opus", "max", "A", 95), ("Astra", "max", "A", 92),
            ("Astra", "high", "A", 90), ("Astra", "high", "B", 70),
            ("Sol", "high", "A", 80), ("Tie", "high", "A", 80), ("Unscored", "high", "A", nil)
        ]
        let entries = scores.map { model, effort, channel, score in
            IntelligencePoint(
                id: "\(model)-\(effort)-\(channel)", model: model, effort: effort, connection: channel,
                scorePolicy: "five-axis", productKind: "model", overallScore: score,
                backendScore: nil, frontendScore: nil, knowledgeScore: nil, aestheticScore: nil, maintainabilityScore: nil
            )
        }
        let response = IntelligenceResponse(
            snapshot: .init(batchID: "sort", publishedAt: "2026-12-03T00:00:00Z", entries: entries),
            displayNames: nil, effortDisplayNames: nil, hiddenModelIds: nil, qualityScores: nil
        )
        environment.transport.respond(with: try JSONEncoder().encode(response))
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let window = makeWindow(hosting: IntelligenceSettingsView(store: store).environment(\.accessibilityEnabled, true))
        defer { window.contentView = nil }

        let content = try #require(window.contentView)
        let table = try #require(firstSubview(of: NSTableView.self, in: content))
        func visibleModels() throws -> [String] {
            try (0..<table.numberOfRows).map { index in
                let cell = try #require(table.view(atColumn: 0, row: index, makeIfNecessary: true))
                let text = try #require(accessibleElements(with: .staticText, in: cell).first)
                let readValue: (() -> Any?)? = text.accessibilityValue
                return try #require(readValue?() as? String)
            }
        }
        func applyHeaderSort(_ column: NSTableColumn, reversed: Bool = false) throws {
            // AppKit alternates these two descriptors when a user clicks a column header.
            let prototype = try #require(column.sortDescriptorPrototype)
            let descriptor = reversed ? prototype.reversedSortDescriptor as? NSSortDescriptor : prototype
            table.sortDescriptors = [try #require(descriptor)]
            content.layoutSubtreeIfNeeded()
        }

        let original = ["Opus", "Astra", "Sol", "Tie", "Unscored"]
        #expect(try visibleModels() == original)
        let high = try #require(table.tableColumns.first { $0.title == "high" })
        let max = try #require(table.tableColumns.first { $0.title == "max" })
        let empty = try #require(table.view(
            atColumn: table.column(withIdentifier: high.identifier), row: 0, makeIfNecessary: true
        ))
        #expect(accessibleElement("无此档位", in: empty) != nil)
        try applyHeaderSort(high)
        #expect(table.sortDescriptors.first?.ascending == false)
        #expect(try visibleModels() == ["Astra", "Sol", "Tie", "Opus", "Unscored"])
        try applyHeaderSort(high, reversed: true)
        #expect(table.sortDescriptors.first?.ascending == true)
        #expect(try visibleModels() == ["Sol", "Tie", "Astra", "Opus", "Unscored"])
        try applyHeaderSort(high)
        #expect(table.sortDescriptors.isEmpty)
        #expect(try visibleModels() == original)

        try applyHeaderSort(max)
        try applyHeaderSort(max, reversed: true)
        try applyHeaderSort(high)
        #expect(table.sortDescriptors.count == 1 && table.sortDescriptors.first?.ascending == false)
        #expect(try visibleModels() == ["Astra", "Sol", "Tie", "Opus", "Unscored"])
        #expect(store.selectedPointIDs == ["Opus-max-A"])

        let search = try #require(firstSubview(of: NSTextField.self, in: content))
        try #require(window.makeFirstResponder(search))
        let editor = try #require(search.currentEditor() as? NSTextView)
        editor.insertText("o", replacementRange: editor.selectedRange())
        content.layoutSubtreeIfNeeded()
        #expect(try visibleModels() == ["Sol", "Opus", "Unscored"])
        editor.selectAll(nil)
        editor.deleteBackward(nil)
        content.layoutSubtreeIfNeeded()
        #expect(try visibleModels() == ["Astra", "Sol", "Tie", "Opus", "Unscored"])
    }

    @Test(arguments: [(15, "15 分钟"), (30, "30 分钟"), (60, "1 小时")])
    func codexResetControlsFitTheMinimumSettingsWindow(minutes: Int, title: String) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = CodexResetStore(fetchStatus: { throw CancellationError() }, defaults: environment.defaults)
        store.settings.refreshMinutes = minutes
        await store.refresh()
        let width = SettingsView.minimumContentSize.width - 220 - 1
        let window = makeWindow(
            hosting: CodexResetSettingsView(store: store).environment(\.accessibilityEnabled, true),
            size: NSSize(width: width, height: SettingsView.minimumContentSize.height)
        )
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let bounds = window.convertToScreen(host.convert(host.bounds, to: nil))
        // The grouped form exposes labels and pickers through hit testing, outside its children list.
        func visibleText() -> Set<String> {
            var visible = Set<String>()
            for x in [bounds.minX + 44, bounds.maxX - 44] {
                for y in stride(from: bounds.minY, through: bounds.maxY, by: 8) {
                    guard let hit = host.accessibilityHitTest(NSPoint(x: x, y: y)) else { continue }
                    let element = hit as AnyObject
                    let value: (() -> Any?)? = element.accessibilityValue
                    let label: (() -> String?)? = element.accessibilityLabel
                    if let text = (value?() as? String) ?? label?() { visible.insert(text) }
                }
            }
            return visible
        }
        let visible = visibleText()
        #expect(visible.isSuperset(of: [title, "24 小时", "更新失败"]))
        #expect(visible.isDisjoint(with: ["数据来源", "Codex Resets"]))
        let switches = accessibleElements(with: .button, in: host)
        try #require(switches.count == 3)
        for control in switches {
            let frame: CGRect = control.accessibilityFrame()
            #expect(!frame.isEmpty && bounds.contains(frame))
        }
        let press: (() -> Bool)? = switches[0].accessibilityPerformPress
        _ = press?()
        #expect(!store.settings.isEnabled)
        host.layoutSubtreeIfNeeded()
        #expect(!visibleText().contains("更新失败"))
    }

    @Test func settingsExplainsCachedDataUntilARefreshSucceeds() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let window = makeWindow(
            hosting: IntelligenceSettingsView(store: store).environment(\.accessibilityEnabled, true),
            size: NSSize(width: 640, height: 620)
        )
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let date = try #require(store.sourceUpdatedAt)
        let published = "发布于 \(IntelligenceSettingsView.formatSourceUpdatedAt(date))"
        let warning = "更新失败，正在显示缓存"
        #expect(accessibleElement(published, in: host) != nil)
        environment.transport.fail()
        await store.refresh()
        host.layoutSubtreeIfNeeded()
        #expect(accessibleElement(warning, in: host) != nil)
        #expect(accessibleElement(published, in: host) == nil)
        environment.transport.respond(with: SyntheticTransport.overview)
        await store.refresh()
        host.layoutSubtreeIfNeeded()
        #expect(accessibleElement(warning, in: host) == nil)
        #expect(accessibleElement(published, in: host) != nil)
    }

    @Test func settingsOffersRetryWhenTheFirstRefreshFails() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        environment.transport.fail()
        await store.refresh()
        let error = try #require(store.errorMessage)
        let window = makeWindow(
            hosting: IntelligenceSettingsView(store: store).environment(\.accessibilityEnabled, true),
            size: NSSize(width: 640, height: 620)
        )
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        #expect(accessibleElement(error, in: host) != nil)
        #expect(accessibleElement("重试", in: host) != nil)
        #expect(accessibleElement("更新失败，正在显示缓存", in: host) == nil)
    }

    @Test(arguments: [false, true])
    func longDeviceNameLeavesRenameAndStopVisible(hasAlias: Bool) throws {
        let original = "测试用蓝牙设备"
        let name = hasAlias ? String(repeating: "很长的设备别名", count: 12) : original
        // Leave room for the 220-point sidebar and its divider at the minimum window width.
        let width = SettingsView.minimumContentSize.width - 220 - 1
        var renameCount = 0
        let form = Form {
            Section("监控设备") {
                ProximityDeviceControls(
                    hasSelection: true, displayName: name, reportedName: original,
                    choose: {}, rename: { renameCount += 1 }, stop: {}
                )
            }
        }
        .formStyle(.grouped)
        .environment(\.accessibilityEnabled, true)
        let window = makeWindow(hosting: form, size: NSSize(width: width, height: 150))
        defer { window.contentView = nil }
        let host = try #require(window.contentView)
        let nameElement = try #require(accessibleElement(name, in: host))
        let originalElement = accessibleElement("设备原名：\(original)", in: host)
        #expect((originalElement != nil) == hasAlias)
        var namesFrame = nameElement.accessibilityFrame()
        if let originalElement { namesFrame = namesFrame.union(originalElement.accessibilityFrame()) }
        let bounds = window.convertToScreen(host.convert(host.bounds, to: nil))
        // The grouped form exposes SwiftUI buttons through the scroll view's hit testing.
        var buttons: [String: AnyObject] = [:]
        for x in stride(from: bounds.minX, through: bounds.maxX, by: 8) {
            guard let hit = host.accessibilityHitTest(NSPoint(x: x, y: namesFrame.midY)) else { continue }
            let element = hit as AnyObject
            let role: (() -> NSAccessibility.Role?)? = element.accessibilityRole
            let label: (() -> String?)? = element.accessibilityLabel
            if role?() == .button, let title = label?() { buttons[title] = element }
        }
        var lastEdge = bounds.minX
        for label in ["更换…", "重命名…", "停止监控"] {
            let button = try #require(buttons[label])
            let frame: CGRect = button.accessibilityFrame()
            #expect(!frame.isEmpty && bounds.contains(frame))
            #expect(frame.minX >= lastEdge)
            lastEdge = frame.maxX
        }
        let renameButton = try #require(buttons["重命名…"])
        let press: (() -> Bool)? = renameButton.accessibilityPerformPress
        #expect(press?() == true)
        #expect(renameCount == 1)
    }

    private func accessibleElement(_ text: String, in element: AnyObject) -> AnyObject? {
        let readValue: (() -> Any?)? = element.accessibilityValue
        let readLabel: (() -> String?)? = element.accessibilityLabel
        let readTitle: (() -> String?)? = element.accessibilityTitle
        if readValue?() as? String == text || readLabel?() == text || readTitle?() == text { return element }
        let readChildren: (() -> [Any]?)? = element.accessibilityChildren
        for child in readChildren?() ?? [] {
            if let match = accessibleElement(text, in: child as AnyObject) { return match }
        }
        return nil
    }

    private func accessibleElements(with role: NSAccessibility.Role, in element: AnyObject) -> [AnyObject] {
        let readRole: (() -> NSAccessibility.Role?)? = element.accessibilityRole
        if readRole?() == role { return [element] }
        let children: (() -> [Any]?)? = element.accessibilityChildren
        return (children?() ?? []).flatMap { accessibleElements(with: role, in: $0 as AnyObject) }
    }

    private func firstSubview<V: NSView>(of type: V.Type, in view: NSView) -> V? {
        if let match = view as? V { return match }
        return view.subviews.lazy.compactMap { firstSubview(of: type, in: $0) }.first
    }

    private func makeScrollTestStore(
        in environment: IsolatedTestEnvironment, modelCount: Int, lastRowChannelCount: Int = 1
    ) async throws -> IntelligenceStore {
        let entries = (0..<modelCount).flatMap { row in
            let channelCount = row == modelCount - 1 ? lastRowChannelCount : 1
            return (0..<channelCount).map { channel in
                IntelligencePoint(
                    id: "\(row)-\(channel)", model: "model-\(row)", effort: "high", connection: "route-\(channel)",
                    scorePolicy: "five-axis", productKind: "model", overallScore: Double(modelCount - row),
                    backendScore: nil, frontendScore: nil, knowledgeScore: nil, aestheticScore: nil, maintainabilityScore: nil
                )
            }
        }
        let response = IntelligenceResponse(
            snapshot: .init(batchID: "scroll", publishedAt: "2026-12-05T00:00:00Z", entries: entries),
            displayNames: nil, effortDisplayNames: nil, hiddenModelIds: nil, qualityScores: nil
        )
        environment.transport.respond(with: try JSONEncoder().encode(response))
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        return store
    }

    private func makeWindow(hosting settings: some View, size: NSSize = SettingsView.defaultWindowSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: SettingsView.windowStyleMask, backing: .buffered, defer: true
        )
        window.title = "设置"
        window.contentView = NSHostingView(rootView: settings.environment(\.layoutDirection, .leftToRight))
        window.setContentSize(size)
        window.contentView?.superview?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }

    private func makeSettingsView(
        for route: SettingsRoute, selection: SettingsView.Selection = .init()
    ) -> SettingsView {
        selection.route = route
        return SettingsView(
            selection: selection,
            intelligenceContent: AnyView(Text("合成模型监控")),
            codexResetContent: AnyView(Text("合成重置提醒")),
            proximityContent: AnyView(Text("合成蓝牙设置"))
        )
    }
}
