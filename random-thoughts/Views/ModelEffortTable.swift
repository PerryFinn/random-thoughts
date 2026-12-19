import AppKit
import SwiftUI

struct ModelEffortTable: View {
    let store: IntelligenceStore
    let modelIDs: [String]
    @State private var sort: EffortSort?
    @Environment(\.defaultMinListRowHeight) private var minimumRowHeight

    var body: some View {
        let pointsByModel = Dictionary(grouping: store.points, by: \.model)
        let rows = modelIDs.map { model in
            ModelRow(
                name: store.modelName(for: model),
                pointsByEffort: Dictionary(grouping: pointsByModel[model] ?? [], by: store.effortName(for:))
            )
        }
        let efforts = Set(store.points.map(store.effortName(for:)))
        let usualOrder = ["max", "xhigh", "high", "medium", "low", "minimal", "none"]
        let columns = usualOrder.filter(efforts.contains) + efforts.subtracting(usualOrder).sorted()

        ModelTableView(
            rows: sort.map { rows.sorted(using: $0) } ?? rows,
            modelIDs: modelIDs,
            batchID: store.batchID,
            efforts: columns,
            store: store,
            selectedIDs: store.selectedPointIDs,
            minimumRowHeight: max(minimumRowHeight, ScoreCell.singleRowHeight),
            sort: $sort
        )
        .onChange(of: efforts) {
            if let sort, !efforts.contains(sort.effort) { self.sort = nil }
        }
    }
}

private final class ScoreTable: NSTableView {
    // AppKit prepares an entire temporary row for each offscreen accessibility query.
    // Keep only the last requested cell and its accessibility parent (weak on NSControl).
    private var lastQuery: (row: Int, column: Int, frame: NSRect, cell: NSView, parent: Any?)?

    func invalidateOffscreenCell() { lastQuery = nil }

    override func view(atColumn column: Int, row: Int, makeIfNecessary create: Bool) -> NSView? {
        if let cell = super.view(atColumn: column, row: row, makeIfNecessary: false) { return cell }
        guard create else { return nil }
        guard let window, tableColumns.indices.contains(column), !visibleRect.intersects(rect(ofRow: row)) else {
            return super.view(atColumn: column, row: row, makeIfNecessary: true)
        }
        let rect = frameOfCell(atColumn: column, row: row)
        let frame = window.convertToScreen(convert(rect, to: nil))
        if let lastQuery, lastQuery.row == row, lastQuery.column == column, lastQuery.frame == frame {
            return lastQuery.cell
        }

        guard let cell = delegate?.tableView?(self, viewFor: tableColumns[column], row: row) else { return nil }
        // This cell is detached. Lay out its controls locally and supply their screen coordinates.
        cell.frame = rect
        cell.layoutSubtreeIfNeeded()
        let parent = accessibilityCell(forColumn: column, row: row)
        for case let control as NSControl in cell.subviews {
            control.setAccessibilityParent(parent)
            let y = cell.isFlipped ? frame.maxY - control.frame.maxY : frame.minY + control.frame.minY
            let origin = NSPoint(x: frame.minX + control.frame.minX, y: y)
            control.setAccessibilityFrame(NSRect(origin: origin, size: control.frame.size))
        }
        lastQuery = (row, column, frame, cell, parent)
        return cell
    }
}

private struct ModelTableView: NSViewRepresentable {
    let rows: [ModelRow]
    let modelIDs: [String]
    let batchID: String?
    let efforts: [String]
    let store: IntelligenceStore
    let selectedIDs: Set<String>
    let minimumRowHeight: CGFloat
    @Binding var sort: EffortSort?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ScoreTable()
        table.style = .inset
        table.rowSizeStyle = .custom
        table.intercellSpacing = NSSize(width: 17, height: 0)
        table.usesAlternatingRowBackgroundColors = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.autoresizingMask = [.width]
        table.dataSource = context.coordinator
        table.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.clipsToBounds = true
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? ScoreTable else { return }
        context.coordinator.update(self, in: table)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private var content: ModelTableView
        private var isUpdating = false

        init(_ content: ModelTableView) { self.content = content }

        func update(_ next: ModelTableView, in table: ScoreTable) {
            table.invalidateOffscreenCell()
            let previous = content
            content = next
            isUpdating = true
            defer { isUpdating = false }
            let columnsChanged = table.tableColumns.isEmpty || previous.efforts != next.efforts
            if columnsChanged { updateColumns(in: table) }
            if table.rowHeight != next.minimumRowHeight { table.rowHeight = next.minimumRowHeight }
            let descriptors = next.sort.map { [NSSortDescriptor(key: $0.effort, ascending: $0.order == .forward)] } ?? []
            if table.sortDescriptors != descriptors { table.sortDescriptors = descriptors }
            if columnsChanged || previous.rows != next.rows || previous.store !== next.store
                || previous.minimumRowHeight != next.minimumRowHeight {
                table.reloadData()
                // Include offscreen multi-channel rows in the scroll range before they become visible.
                let tallRows = IndexSet(content.rows.indices.filter { content.rows[$0].channelCount > 1 })
                if !tallRows.isEmpty { table.noteHeightOfRows(withIndexesChanged: tallRows) }
                // Within one batch, only filtering changes the list of matching model IDs.
                if !next.rows.isEmpty, previous.batchID == next.batchID, previous.modelIDs != next.modelIDs {
                    table.scrollRowToVisible(0)
                }
            } else if previous.selectedIDs != next.selectedIDs {
                table.enumerateAvailableRowViews { row, _ in
                    for index in 0..<row.numberOfColumns {
                        (row.view(atColumn: index) as? ScoreCell)?.updateSelection()
                    }
                }
            }
        }

        private func updateColumns(in table: NSTableView) {
            let identifiers = ["model"] + content.efforts.map { "effort." + $0 }
            let previous = Dictionary(uniqueKeysWithValues: table.tableColumns.map { ($0.identifier.rawValue, $0) })
            for column in table.tableColumns { table.removeTableColumn(column) }
            for (index, id) in identifiers.enumerated() {
                if let column = previous[id] {
                    table.addTableColumn(column)
                    continue
                }
                let column = NSTableColumn(identifier: .init(id))
                if index == 0 {
                    column.title = "模型 / 综合分"
                    column.minWidth = 120
                    column.width = 172
                } else {
                    let effort = content.efforts[index - 1]
                    column.title = effort
                    column.minWidth = 76
                    column.width = 116
                    column.sortDescriptorPrototype = NSSortDescriptor(key: effort, ascending: false)
                }
                table.addTableColumn(column)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { content.rows.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            let extraLines = content.rows[row].channelCount - 1
            return max(content.minimumRowHeight, ScoreCell.singleRowHeight + CGFloat(extraLines) * ScoreCell.lineStride)
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isUpdating else { return }
            if tableView.numberOfRows > 0 { tableView.scrollRowToVisible(0) }
            guard let descriptor = tableView.sortDescriptors.first, let effort = descriptor.key else {
                content.sort = nil
                return
            }
            if let current = content.sort, current.effort == effort {
                let order: SortOrder = descriptor.ascending ? .forward : .reverse
                if current.order != order {
                    content.sort = current.order == .forward ? nil : EffortSort(effort: effort, order: order)
                }
            } else {
                content.sort = EffortSort(effort: effort)
            }
        }

        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row index: Int) -> NSView? {
            guard let column else { return nil }
            let row = content.rows[index]
            if let effort = column.sortDescriptorPrototype?.key, let points = row.pointsByEffort[effort] {
                let id = NSUserInterfaceItemIdentifier("scores.\(points.count)")
                let cell = tableView.makeView(withIdentifier: id, owner: self) as? ScoreCell
                    ?? ScoreCell(channelCount: points.count)
                cell.identifier = id
                cell.display(points, model: row.name, effort: effort, store: content.store)
                return cell
            }

            let isModelName = column.sortDescriptorPrototype == nil
            let id = NSUserInterfaceItemIdentifier(isModelName ? "modelName" : "emptyScore")
            let cell = tableView.makeView(withIdentifier: id, owner: self) as? LabelCell
                ?? LabelCell(isModelName: isModelName)
            cell.identifier = id
            if isModelName {
                cell.textField?.stringValue = row.name
                cell.toolTip = row.name
            }
            return cell
        }
    }
}

private final class LabelCell: NSTableCellView {
    init(isModelName: Bool) {
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: isModelName ? "" : "—")
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: isModelName ? .medium : .regular)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        if !isModelName {
            label.textColor = .secondaryLabelColor
            label.cell?.setAccessibilityLabel("无此档位")
        }
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: 0, y: bounds.midY - height / 2, width: bounds.width, height: height)
        label.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        addSubview(label)
        textField = label
    }

    required init?(coder: NSCoder) { nil }
}

private final class ScoreCell: NSTableCellView {
    static let singleRowHeight: CGFloat = 28.5
    private static let checkboxHeight = NSButton(checkboxWithTitle: "", target: nil, action: nil).intrinsicContentSize.height
    static let lineStride = checkboxHeight + 4

    private let buttons: [ScoreButton]

    init(channelCount: Int) {
        buttons = (0..<channelCount).map { _ in ScoreButton(showsChannel: channelCount > 1) }
        super.init(frame: .zero)
        for button in buttons { addSubview(button) }
        setAccessibilityChildren(buttons)
    }

    required init?(coder: NSCoder) { nil }

    func display(_ points: [IntelligencePoint], model: String, effort: String, store: IntelligenceStore) {
        for (button, point) in zip(buttons, points) {
            button.display(point, model: model, effort: effort, store: store)
        }
        needsLayout = true
    }

    func updateSelection() { buttons.forEach { $0.updateSelection() } }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let height = Self.checkboxHeight
        let totalHeight = height + CGFloat(buttons.count - 1) * Self.lineStride
        var y = bounds.midY - totalHeight / 2
        for button in buttons {
            button.fit(in: NSRect(x: 0, y: y, width: bounds.width, height: height))
            y += Self.lineStride
        }
    }
}

private final class ScoreButton: NSButton {
    private var point: IntelligencePoint?
    private weak var store: IntelligenceStore?
    private var spokenLabel = ""
    private let channelLabel: NSTextField?

    init(showsChannel: Bool) {
        channelLabel = showsChannel ? NSTextField(labelWithString: "") : nil
        super.init(frame: .zero)
        cell = ScoreButtonCell(textCell: "")
        setButtonType(.switch)
        font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        alignment = .left
        target = self
        action = #selector(selectPoint)
        if let channelLabel {
            channelLabel.font = .preferredFont(forTextStyle: .caption1)
            channelLabel.textColor = .secondaryLabelColor
            channelLabel.lineBreakMode = .byTruncatingMiddle
            channelLabel.maximumNumberOfLines = 1
            channelLabel.setAccessibilityElement(false)
            addSubview(channelLabel)
        }
    }

    required init?(coder: NSCoder) { nil }

    func display(_ point: IntelligencePoint, model: String, effort: String, store: IntelligenceStore) {
        self.point = point
        self.store = store
        title = point.overallScoreText
        channelLabel?.stringValue = point.connection
        let effortLabel = channelLabel == nil ? effort : "\(effort) · \(point.connection)"
        spokenLabel = "\(model)，\(effortLabel)，综合分 \(point.overallScoreAccessibilityText)"
        cell?.setAccessibilityLabel(spokenLabel)
        updateSelection()
    }

    func fit(in available: NSRect) {
        let scoreWidth = intrinsicContentSize.width
        let channelSize = channelLabel?.cell?.cellSize ?? .zero
        let channelX = scoreWidth + 2
        let width = min(available.width, channelLabel == nil ? scoreWidth : channelX + ceil(channelSize.width))
        frame = NSRect(origin: available.origin, size: NSSize(width: width, height: available.height))
        channelLabel?.frame = NSRect(
            x: channelX, y: bounds.midY - channelSize.height / 2,
            width: max(0, width - channelX), height: channelSize.height
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    func updateSelection() {
        guard let point, let store else { return }
        state = store.isSelected(point) ? .on : .off
        let enabled = store.canSelect(point)
        if isEnabled != enabled {
            isEnabled = enabled
            channelLabel?.textColor = enabled ? .secondaryLabelColor : .disabledControlTextColor
            window?.invalidateCursorRects(for: self)
        }
        toolTip = enabled ? spokenLabel : "\(spokenLabel)\n最多只能追踪 \(IntelligenceStore.selectionLimit) 项"
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: isEnabled ? .pointingHand : .arrow)
    }

    @objc private func selectPoint() {
        guard let point, let store else { return }
        store.setSelected(state == .on, point: point)
        updateSelection()
    }
}

private final class ScoreButtonCell: NSButtonCell {
    override func accessibilityPerformPress() -> Bool {
        guard let button = controlView as? NSButton, button.isEnabled else { return false }
        button.performClick(nil)
        return true
    }
}

private nonisolated struct ModelRow: Equatable {
    let name: String
    let pointsByEffort: [String: [IntelligencePoint]]

    var channelCount: Int { pointsByEffort.values.lazy.map(\.count).max() ?? 1 }

    func highestScore(for effort: String) -> Double? {
        pointsByEffort[effort]?.compactMap(\.overallScore).max()
    }
}

private nonisolated struct EffortSort: SortComparator {
    let effort: String
    var order: SortOrder = .reverse

    func compare(_ lhs: ModelRow, _ rhs: ModelRow) -> ComparisonResult {
        let missing: Double = order == .reverse ? -.infinity : .infinity
        return ComparableComparator(order: order).compare(
            lhs.highestScore(for: effort) ?? missing, rhs.highestScore(for: effort) ?? missing
        )
    }
}
