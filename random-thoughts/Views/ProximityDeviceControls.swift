import SwiftUI

struct ProximityDeviceControls: View {
    let hasSelection: Bool
    let displayName: String?
    let reportedName: String?
    let choose: () -> Void
    let rename: () -> Void
    let stop: () -> Void

    var body: some View {
        LabeledContent("当前设备") {
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(displayName ?? (hasSelection ? "未知蓝牙设备" : "未选择设备"))
                        .foregroundStyle(hasSelection ? .primary : .secondary)
                    if hasSelection, let reportedName, reportedName != displayName {
                        Text("设备原名：\(reportedName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)

                HStack(spacing: 8) {
                    Button(hasSelection ? "更换…" : "选择…", action: choose)
                        .pointerStyle(.link)
                    if hasSelection {
                        Button("重命名…", action: rename)
                            .pointerStyle(.link)
                        Button("停止监控", role: .destructive, action: stop)
                            .pointerStyle(.link)
                    }
                }
                .fixedSize()
            }
        }
    }
}
