import SwiftUI

struct CodexResetSettingsView: View {
    @Binding var settings: CodexResetStore.Settings
    let refreshFailed: () -> Bool

    init(settings: Binding<CodexResetStore.Settings>, refreshFailed: @escaping () -> Bool) {
        _settings = settings
        self.refreshFailed = refreshFailed
    }

    init(store: CodexResetStore) {
        self.init(
            settings: Binding(get: { store.settings }, set: { store.settings = $0 }),
            refreshFailed: { store.refreshFailed }
        )
    }

    var body: some View {
        let enabled = settings.isEnabled
        Form {
            Section {
                Toggle("启用提醒", isOn: $settings.isEnabled)
                    .pointerStyle(.link)

                Picker("刷新间隔", selection: $settings.refreshMinutes) {
                    ForEach(CodexResetStore.Settings.refreshMinuteOptions, id: \.self) { minutes in
                        Text(minutes == 60 ? "1 小时" : "\(minutes) 分钟").tag(minutes)
                    }
                }
                .disabled(!enabled)
                .pointerStyle(enabled ? .link : .default)
            } footer: {
                if enabled && refreshFailed() {
                    Text("更新失败")
                }
            }

            Section {
                Picker("重置后显示时长", selection: $settings.retentionHours) {
                    ForEach([1, 6, 12, 24, 48], id: \.self) { hours in
                        Text("\(hours) 小时").tag(Optional(hours))
                    }
                    Text("始终显示").tag(Int?.none)
                }
                .pointerStyle(enabled ? .link : .default)

                Toggle("显示重置预告", isOn: $settings.showsScheduledResets)
                    .pointerStyle(enabled ? .link : .default)
                Toggle("显示 AI 预测", isOn: $settings.showsPredictions)
                    .pointerStyle(enabled ? .link : .default)
            }
            .disabled(!enabled)
        }
        .formStyle(.grouped)
    }
}

#if DEBUG && !SWIFT_PACKAGE
#Preview("Codex Reset 提醒") {
    @Previewable @StateObject var data = CanvasPreviewData("codexReset", route: .codexReset)
    data.settings
}
#endif
