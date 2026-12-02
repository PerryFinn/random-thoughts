import AppKit
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct SettingsLayoutTests {
    @Test(arguments: SettingsRoute.allCases)
    func settingsFitsWithoutCreatingAWindow(route: SettingsRoute) {
        let hostingView = NSHostingView(rootView: makeSettingsView(for: route))

        #expect(hostingView.fittingSize == NSSize(width: 860, height: 620))
        #expect(hostingView.window == nil)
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

    @Test func modelListKeepsItsTrailingEdgeDuringSidebarResizing() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let settings = SettingsView(
            selection: .init(),
            intelligenceContent: AnyView(IntelligenceSettingsView(store: store)),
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
        let table = try #require(firstTable(in: detail.viewController.view))
        let sidebar = try #require(split.arrangedSubviews.first)
        let leadingInset = table.convert(table.bounds, to: host).minX - sidebar.frame.maxX
        let trailingEdge = table.convert(table.bounds, to: host).maxX
        let visibleEdge = table.convert(table.visibleRect, to: host).maxX
        #expect(!table.bounds.isEmpty && trailingEdge <= host.bounds.maxX)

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
            let tableFrame = table.convert(table.bounds, to: host)
            #expect(tableFrame.minX == sidebarWidth + leadingInset)
            #expect(tableFrame.maxX == trailingEdge)
            #expect(table.convert(table.visibleRect, to: host).maxX == visibleEdge)
        }
    }

    private func firstTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { firstTable(in: $0) }.first
    }

    private func makeWindow(hosting settings: SettingsView) -> NSWindow {
        let size = SettingsView.windowSize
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

    private func makeSettingsView(for route: SettingsRoute) -> SettingsView {
        let selection = SettingsView.Selection()
        selection.route = route
        return SettingsView(
            selection: selection,
            intelligenceContent: AnyView(Text("合成模型监控")),
            proximityContent: AnyView(Text("合成蓝牙设置"))
        )
    }
}
