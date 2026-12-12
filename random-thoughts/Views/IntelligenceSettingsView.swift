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
                    Label(store.isRefreshing ? "正在刷新列表" : "刷新模型列表", systemImage: "arrow.clockwise")
                }
                .disabled(store.isRefreshing)
                .pointerStyle(store.isRefreshing ? .default : .link)
            }

            if store.points.isEmpty && !store.isRefreshing {
                unavailableModels
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("模型配置")
                            .font(.subheadline.weight(.semibold))

                        Spacer()

                        modelSearchField

                        Text("\(store.selectedPointIDs.count)/\(IntelligenceStore.selectionLimit)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(.regularMaterial)

                    Divider()

                    if store.points.isEmpty {
                        Text("正在从 ModelDial 获取数据…")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ModelEffortTable(store: store, modelIDs: models)
                            .overlay {
                                if models.isEmpty {
                                    ContentUnavailableView("未找到匹配的模型", systemImage: "magnifyingglass")
                                }
                            }
                    }
                }
            }

            HStack {
                Text("最多追踪 \(IntelligenceStore.selectionLimit) 项 · 自动刷新间隔：30 分钟")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let warning = store.cachedDataWarning {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let updatedAt = store.sourceUpdatedAt {
                    Text("发布于 \(Self.formatSourceUpdatedAt(updatedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var unavailableModels: some View {
        if let error = store.errorMessage {
            ContentUnavailableView {
                Label("无法加载模型列表", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("重试") {
                    Task { await store.refresh() }
                }
                .pointerStyle(.link)
            }
        } else {
            ContentUnavailableView("暂无评测数据", systemImage: "tablecells")
        }
    }

    private var modelSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("搜索模型", text: $searchText)
                .textFieldStyle(.plain)
                .onExitCommand { searchText = "" }

            if !searchText.isEmpty {
                Button("清除搜索", systemImage: "xmark.circle.fill") { searchText = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .pointerStyle(.link)
                    .help("清除搜索")
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 180, height: 24)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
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
}

#if DEBUG && !SWIFT_PACKAGE
#Preview("模型监控") {
    @Previewable @StateObject var data = CanvasPreviewData("models")
    data.settings
}
#endif
