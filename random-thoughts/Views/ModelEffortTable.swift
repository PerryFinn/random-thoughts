import SwiftUI

struct ModelEffortTable: View {
    let store: IntelligenceStore
    let modelIDs: [String]
    @State private var sort: EffortSort?

    var body: some View {
        let pointsByModel = Dictionary(grouping: store.points, by: \.model)
        let rows = modelIDs.map { model in
            ModelRow(
                id: model,
                name: store.modelName(for: model),
                pointsByEffort: Dictionary(grouping: pointsByModel[model] ?? [], by: store.effortName(for:))
            )
        }
        let efforts = Set(store.points.map(store.effortName(for:)))
        let usualOrder = ["max", "xhigh", "high", "medium", "low", "minimal", "none"]
        let columns = usualOrder.filter(efforts.contains) + efforts.subtracting(usualOrder).sorted()

        Table(sort.map { rows.sorted(using: $0) } ?? rows, sortOrder: sortOrder) {
            TableColumn("模型 / 综合分") { row in
                Text(row.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .help(row.name)
            }
            .width(min: 120, ideal: 172)

            TableColumnForEach(columns, id: \.self) { effort in
                TableColumn(effort, sortUsing: EffortSort(effort: effort)) { row in
                    scoreCell(row: row, effort: effort)
                }
                .width(min: 76, ideal: 116)
            }
        }
        .onChange(of: efforts) {
            if let sort, !efforts.contains(sort.effort) { self.sort = nil }
        }
    }

    private var sortOrder: Binding<[EffortSort]> {
        Binding(
            get: { sort.map { [$0] } ?? [] },
            set: { requested in
                guard let next = requested.first else {
                    sort = nil
                    return
                }
                guard let current = sort, current.effort == next.effort else {
                    sort = EffortSort(effort: next.effort)
                    return
                }
                if current.order != next.order {
                    sort = current.order == .forward ? nil : next
                }
            }
        )
    }

    @ViewBuilder
    private func scoreCell(row: ModelRow, effort: String) -> some View {
        if let points = row.pointsByEffort[effort] {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(points) { point in
                    let enabled = store.canSelect(point)
                    let label = "\(row.name)，\(store.selectionLabel(for: point))，综合分 \(point.overallScoreAccessibilityText)"
                    Toggle(isOn: Binding(
                        get: { store.isSelected(point) },
                        set: { store.setSelected($0, point: point) }
                    )) {
                        HStack(spacing: 4) {
                            Text(point.overallScoreText)
                                .monospacedDigit()
                                .fixedSize()
                            if points.count > 1 {
                                Text(point.connection)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .disabled(!enabled)
                    .pointerStyle(enabled ? .link : .default)
                    .accessibilityLabel(label)
                    .help(enabled ? label : "最多只能追踪 \(IntelligenceStore.selectionLimit) 项")
                }
            }
            .padding(.vertical, 2)
        } else {
            Text("—")
                .foregroundStyle(.secondary)
                .accessibilityLabel("无此档位")
        }
    }
}

private nonisolated struct ModelRow: Identifiable {
    let id: String
    let name: String
    let pointsByEffort: [String: [IntelligencePoint]]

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
            lhs.highestScore(for: effort) ?? missing,
            rhs.highestScore(for: effort) ?? missing
        )
    }
}
