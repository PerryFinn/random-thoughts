import SwiftUI

struct IntelligenceSettingsView: View {
    let store: IntelligenceStore
    @State private var searchText = ""

    var body: some View {
        let models = store.modelNames(matching: searchText)
        VStack(alignment: .leading, spacing: 14) {
            Text("菜单栏显示")
                .font(.title2.bold())

            HStack {
                Button("按综合分选前 \(IntelligenceStore.selectionLimit) 项") {
                    store.selectTopPoints()
                }
                .disabled(store.points.isEmpty)
                .pointerStyle(store.points.isEmpty ? .default : .link)

                Button("全部清除") {
                    store.clearSelection()
                }
                .pointerStyle(.link)

                Spacer()

                Button {
                    Task { await store.refresh() }
                } label: {
                    if store.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("刷新模型列表", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(store.isRefreshing)
                .pointerStyle(store.isRefreshing ? .default : .link)
            }

            if store.points.isEmpty {
                ContentUnavailableView {
                    Label("暂无模型", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(store.errorMessage ?? (store.isRefreshing ? "正在从 ModelDial 获取数据…" : "暂无评测数据"))
                } actions: {
                    Button("重试") {
                        Task { await store.refresh() }
                    }
                    .pointerStyle(.link)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("模型配置")
                            .font(.subheadline.weight(.semibold))

                        Spacer()

                        Text("\(store.selectedPointIDs.count)/\(IntelligenceStore.selectionLimit)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(.regularMaterial)

                    Divider()

                    List {
                        ForEach(models, id: \.self) { model in
                            Section {
                                ForEach(store.points(for: model)) { point in
                                    Toggle(isOn: selectionBinding(for: point)) {
                                        HStack {
                                            Text(store.selectionLabel(for: point))
                                                .fontWeight(.medium)

                                            Spacer()

                                            Text("综合分 \(point.overallScoreText)")
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                                    .disabled(!store.canSelect(point))
                                    .pointerStyle(store.canSelect(point) ? .link : .default)
                                    .help(
                                        store.canSelect(point)
                                            ? ""
                                            : "最多只能追踪 \(IntelligenceStore.selectionLimit) 项"
                                    )
                                }
                            } header: {
                                Text(store.modelName(for: model))
                            }
                        }
                    }
                    .listStyle(.inset)
                    .overlay {
                        if models.isEmpty {
                            ContentUnavailableView("未找到匹配的模型", systemImage: "magnifyingglass")
                        }
                    }
                }
            }

            HStack {
                Text("最多追踪 \(IntelligenceStore.selectionLimit) 项 · 自动刷新间隔：30 分钟")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let updatedAt = store.sourceUpdatedAt {
                    Text("发布于 \(Self.formatSourceUpdatedAt(updatedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .searchable(text: $searchText, placement: .toolbar, prompt: "搜索模型")
    }

    static func formatSourceUpdatedAt(
        _ date: Date,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-dd-MM HH:mm"
        return formatter.string(from: date)
    }

    private func selectionBinding(for point: IntelligencePoint) -> Binding<Bool> {
        Binding(
            get: { store.isSelected(point) },
            set: { store.setSelected($0, point: point) }
        )
    }
}

#if DEBUG && !SWIFT_PACKAGE
#Preview("模型监控") {
    @Previewable @StateObject var data = CanvasPreviewData("models")
    data.settings
}
#endif
