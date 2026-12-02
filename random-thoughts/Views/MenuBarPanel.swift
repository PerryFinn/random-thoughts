import AppKit
import OSLog
import SwiftUI

struct MenuBarPanel: View {
    static let panelWidth: CGFloat = 568

    let store: IntelligenceStore
    let showSettings: () -> Void
    let proximityStore: ProximityLockStore?
    let quit: () -> Void
    @State private var selectedPointID: IntelligencePoint.ID?

    init(
        store: IntelligenceStore,
        showSettings: @escaping () -> Void,
        selectedPointID: IntelligencePoint.ID? = nil,
        proximityStore: ProximityLockStore? = nil,
        quit: @escaping () -> Void = { NSApplication.shared.terminate(nil) }
    ) {
        self.store = store
        self.showSettings = showSettings
        self.proximityStore = proximityStore
        self.quit = quit
        _selectedPointID = State(initialValue: selectedPointID)
    }

    var body: some View {
        Group {
            if let selectedPoint {
                IntelligenceDetailView(
                    store: store,
                    point: selectedPoint,
                    onBack: showOverview
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                overview
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .frame(width: Self.panelWidth)
        .animation(.snappy(duration: 0.22), value: selectedPointID)
        .onChange(of: store.points.map(\.id)) { _, availablePointIDs in
            guard let selectedPointID,
                  !availablePointIDs.contains(selectedPointID) else {
                return
            }
            self.selectedPointID = nil
        }
        .task {
            AppTelemetry.menuBar.debug("Menu bar panel presented")
        }
    }

    private var overview: some View {
        VStack(spacing: 12) {
            header

            if store.points.isEmpty {
                loadingState
            } else if store.selectedPoints.isEmpty {
                emptySelectionState
            } else {
                ScrollView(.vertical) {
                    GlassEffectContainer(spacing: Layout.cardSpacing) {
                        VStack(alignment: .leading, spacing: Layout.groupSpacing) {
                            ForEach(selectedModelNames, id: \.self) { model in
                                VStack(alignment: .leading, spacing: Layout.headerSpacing) {
                                    modelGroupHeader(for: model)

                                    LazyVGrid(columns: gridColumns, spacing: Layout.cardSpacing) {
                                        ForEach(selectedPoints(for: model)) { point in
                                            Button {
                                                showDetail(for: point)
                                            } label: {
                                                IntelligenceCard(
                                                    point: point,
                                                    modelName: store.modelName(for: point.model),
                                                    effortLabel: store.selectionLabel(for: point)
                                                )
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .pointerStyle(.link)
                                            .accessibilityHint("打开模型详情")
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 1)
                    }
                    .padding(.vertical, 1)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(cardContentHeight, Layout.maximumCardAreaHeight))
            }

            footer
        }
        .padding(14)
    }

    private var selectedPoint: IntelligencePoint? {
        guard let selectedPointID else { return nil }
        return store.points.first { $0.id == selectedPointID }
    }

    private func showDetail(for point: IntelligencePoint) {
        AppTelemetry.menuBar.info(
            "Model detail opened; pointID=\(point.id, privacy: .private(mask: .hash))"
        )
        selectedPointID = point.id
    }

    private func showOverview() {
        AppTelemetry.menuBar.info("Model detail closed")
        selectedPointID = nil
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "brain.head.profile.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.cyan, .indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("随想")
                .font(.headline)

            Spacer()
        }
    }

    @ViewBuilder
    private var loadingState: some View {
        VStack(spacing: 10) {
            if store.isRefreshing {
                ProgressView()
                Text("正在获取模型数据…")
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "wifi.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(store.errorMessage ?? "暂时没有模型数据")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("打开设置", action: openSettings)
                    .pointerStyle(.link)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private var emptySelectionState: some View {
        ContentUnavailableView(
            "尚未选择模型",
            systemImage: "checklist.unchecked",
            description: Text("请在设置中选择要显示的模型配置。")
        )
        .frame(height: 160)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if let proximityStore {
                HStack(spacing: 8) {
                    Image(systemName: proximityStore.statusSystemImage)
                        .foregroundStyle(
                            proximityStore.latestRSSI == nil
                                ? Color.secondary
                                : Color.green
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(proximityStore.selectedDeviceName ?? "蓝牙解锁")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Text(proximityStore.statusText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        proximityStore.lockNow()
                    } label: {
                        Label("锁屏", systemImage: "lock.display")
                    }
                    .buttonStyle(.borderless)
                    .pointerStyle(.link)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Circle()
                    .fill(store.errorMessage == nil ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)

                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                Button(action: openSettings) {
                    Label("设置", systemImage: "gearshape")
                }
                .buttonStyle(.borderless)
                .pointerStyle(.link)

                Button {
                    AppTelemetry.menuBar.info("Quit command selected")
                    quit()
                } label: {
                    Label("退出", systemImage: "power")
                }
                .buttonStyle(.borderless)
                .pointerStyle(.link)
            }
        }
    }

    private func openSettings() {
        AppTelemetry.menuBar.info("Settings command selected")
        showSettings()
    }

    private var statusText: String {
        if store.errorMessage != nil {
            return store.points.isEmpty ? "更新失败" : "更新失败，正在显示缓存"
        }

        if let updatedAt = store.sourceUpdatedAt {
            return "发布于 \(updatedAt.formatted(date: .numeric, time: .shortened))"
        }

        return store.isRefreshing ? "正在更新…" : "等待更新"
    }

    private var gridColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: Layout.cardSpacing),
            GridItem(.flexible(), spacing: Layout.cardSpacing)
        ]
    }

    private var cardContentHeight: CGFloat {
        let groupHeights = selectedModelNames.map { model in
            let pointCount = selectedPoints(for: model).count
            let rowCount = CGFloat((pointCount + Layout.columnCount - 1) / Layout.columnCount)
            let gridHeight = rowCount * IntelligenceCard.minimumHeight
                + max(0, rowCount - 1) * Layout.cardSpacing
            return Layout.groupHeaderHeight + Layout.headerSpacing + gridHeight
        }

        return groupHeights.reduce(0, +)
            + CGFloat(max(0, groupHeights.count - 1)) * Layout.groupSpacing
            + 2
    }

    private var selectedModelNames: [String] {
        store.modelNames.filter { !selectedPoints(for: $0).isEmpty }
    }

    private func selectedPoints(for model: String) -> [IntelligencePoint] {
        store.selectedPoints.filter { $0.model == model }
    }

    private func modelGroupHeader(for model: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)

            Text(store.modelName(for: model))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(.horizontal, 3)
        .frame(height: Layout.groupHeaderHeight)
    }

    private enum Layout {
        static let columnCount = 2
        static let cardSpacing: CGFloat = 10
        static let groupSpacing: CGFloat = 16
        static let headerSpacing: CGFloat = 8
        static let groupHeaderHeight: CGFloat = 18
        static let maximumCardAreaHeight: CGFloat = 590
    }
}

#if DEBUG
#Preview("菜单栏面板", traits: .sizeThatFitsLayout) {
    @Previewable @StateObject var data = CanvasPreviewData("menu")
    @Previewable @State var showsSettings = false

    if showsSettings {
        data.settings
            .toolbar {
                Button("返回面板") { showsSettings = false }
                    .keyboardShortcut(.cancelAction)
                    .pointerStyle(.link)
            }
    } else {
        MenuBarPanel(
            store: data.models,
            showSettings: { showsSettings = true },
            proximityStore: data.proximity,
            quit: {}
        )
    }
}
#endif
