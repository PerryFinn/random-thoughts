import SwiftUI

struct CodexResetSettingsView: View {
    @Bindable var store: CodexResetStore

    var body: some View {
        let enabled = store.settings.isEnabled
        Form {
            Section {
                Toggle("启用提醒", isOn: $store.settings.isEnabled)
                    .pointerStyle(.link)

                Picker("刷新间隔", selection: $store.settings.refreshMinutes) {
                    ForEach(CodexResetStore.Settings.refreshMinuteOptions, id: \.self) { minutes in
                        Text(minutes == 60 ? "1 小时" : "\(minutes) 分钟").tag(minutes)
                    }
                }
                .disabled(!enabled)
                .pointerStyle(enabled ? .link : .default)
            }

            Section {
                Picker("重置后显示时长", selection: $store.settings.retentionHours) {
                    ForEach([1, 6, 12, 24, 48], id: \.self) { hours in
                        Text("\(hours) 小时").tag(Optional(hours))
                    }
                    Text("始终显示").tag(Int?.none)
                }
                .pointerStyle(enabled ? .link : .default)

                Toggle("显示重置预告", isOn: $store.settings.showsScheduledResets)
                    .pointerStyle(enabled ? .link : .default)
                Toggle("显示 AI 预测", isOn: $store.settings.showsPredictions)
                    .pointerStyle(enabled ? .link : .default)
            }
            .disabled(!enabled)

            LabeledContent("数据来源") {
                if enabled && store.refreshFailed {
                    Text("更新失败")
                        .foregroundStyle(.secondary)
                }
                Link("Codex Resets", destination: CodexResetService.source)
                    .pointerStyle(.link)
            }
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
