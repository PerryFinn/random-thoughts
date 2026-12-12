import SwiftUI

struct MenuBarModelStatusView: View {
    let store: IntelligenceStore
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if store.isRefreshing {
                Label("正在获取模型数据…", systemImage: "arrow.down.circle")
                    .foregroundStyle(.secondary)
            } else if let error = store.errorMessage {
                Label("无法获取模型数据", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .help(error)
                    .accessibilityHint(error)
                Button("重试") {
                    Task { await store.refresh() }
                }
                .pointerStyle(.link)
            } else {
                Label("暂时没有模型数据", systemImage: "tablecells")
                    .foregroundStyle(.secondary)
                Button("打开设置", action: openSettings)
                    .pointerStyle(.link)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }
}
