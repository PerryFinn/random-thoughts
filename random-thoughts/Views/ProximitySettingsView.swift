import AppKit
import Combine
import SwiftUI

struct ProximitySettingsView: View {
    let store: ProximitySettingsSnapshot
    let send: (ProximitySettingsAction) -> Void
    @State private var aliasEditorPresented = false
    @State private var aliasDraft = ""
    @State private var devicePickerPresented = false
    @State private var pendingDevicePickerAction: ProximityDevicePickerAction?

    var body: some View {
        Form {
            deviceSection
            thresholdSection
            behaviorSection
            securitySection
            automationSection
        }
        .formStyle(.grouped)
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )
        ) { _ in
            send(.refreshSystemState)
        }
        .alert("蓝牙解锁操作失败", isPresented: errorPresented) {
            Button("好") { send(.clearError) }
        } message: {
            Text(store.lastError ?? "未知错误")
        }
        .alert("重命名设备", isPresented: $aliasEditorPresented) {
            TextField("设备名称", text: $aliasDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                send(.rename(aliasDraft))
            }
        } message: {
            Text("名称仅保存在这台 Mac 上；留空可恢复设备报告的名称。")
        }
        .sheet(
            isPresented: $devicePickerPresented,
            onDismiss: performPendingDevicePickerAction
        ) {
            ProximityDevicePickerSheet(store: store, send: send) { action in
                pendingDevicePickerAction = action
            }
        }
    }

    private var deviceSection: some View {
        Section {
            ProximityDeviceControls(
                hasSelection: store.configuration.selectedDeviceID != nil,
                displayName: store.selectedDeviceName,
                reportedName: store.selectedDeviceReportedName,
                choose: { devicePickerPresented = true },
                rename: {
                    aliasDraft = store.selectedDeviceName ?? ""
                    aliasEditorPresented = true
                },
                stop: { send(.stopMonitoring) }
            )

            LabeledContent("当前状态") {
                Label(store.statusText, systemImage: store.statusSystemImage)
                    .foregroundStyle(statusColor)
            }

            Button {
                send(.lockNow)
            } label: {
                Label("立即锁定屏幕", systemImage: "lock.display")
            }
            .buttonStyle(.borderedProminent)
            .pointerStyle(.link)
        } header: {
            Text("监控设备")
        } footer: {
            Text("点击“选择…”或“更换…”时会扫描附近的低功耗蓝牙设备。设备未报告名称时，可选择后为它设置一个仅在本机使用的名称。")
        }
    }

    private var thresholdSection: some View {
        Section {
            Picker("靠近阈值", selection: valueBinding(\.unlockRSSI)) {
                ForEach(store.availableUnlockRSSIValues, id: \.self) { value in
                    Text("\(value) dBm").tag(value)
                }
            }
            .pointerStyle(.link)

            Picker("锁定阈值", selection: valueBinding(\.lockRSSI)) {
                ForEach(store.availableLockRSSIValues, id: \.self) { value in
                    Text("\(value) dBm").tag(value)
                }
            }
            .pointerStyle(.link)

            Picker("延迟锁定", selection: valueBinding(\.lockDelay)) {
                ForEach(ProximityLockStore.lockDelayValues, id: \.self) { value in
                    Text(durationLabel(value)).tag(value)
                }
            }
            .pointerStyle(.link)

            Picker("无信号超时", selection: valueBinding(\.signalTimeout)) {
                ForEach(ProximityLockStore.signalTimeoutValues, id: \.self) { value in
                    Text(durationLabel(value)).tag(value)
                }
            }
            .pointerStyle(.link)

            Stepper(
                value: valueBinding(\.minimumScanRSSI),
                in: ProximityLockStore.minimumScanRSSIRange
            ) {
                LabeledContent("扫描最低 RSSI") {
                    Text("\(store.configuration.minimumScanRSSI) dBm")
                        .monospacedDigit()
                }
            }
            .pointerStyle(.link)
        } header: {
            Text("距离与超时")
        } footer: {
            Text("靠近阈值至少比锁定阈值高 5 dB。RSSI 越接近 0，设备需要离 Mac 越近。")
        }
    }

    private var behaviorSection: some View {
        Section {
            Toggle("自动锁定", isOn: valueBinding(\.automaticLockEnabled))
                .pointerStyle(.link)
            Picker("靠近时", selection: valueBinding(\.approachAction)) {
                Text("禁用").tag(ProximityApproachAction.disabled)
                Text("仅唤醒显示器").tag(ProximityApproachAction.wake)
                Text("仅在显示器已亮时自动解锁").tag(ProximityApproachAction.unlock)
                Text("唤醒显示器并自动解锁").tag(ProximityApproachAction.wakeAndUnlock)
            }
            .disabled(store.configuration.selectedDeviceID == nil)
            .pointerStyle(store.configuration.selectedDeviceID == nil ? .default : .link)
            Toggle("锁定期间暂停“正在播放”", isOn: valueBinding(\.pauseNowPlaying))
                .pointerStyle(.link)
            Toggle("使用屏幕保护程序锁定", isOn: valueBinding(\.useScreensaverToLock))
                .pointerStyle(.link)
            Toggle("锁定后立即关闭显示器", isOn: valueBinding(\.turnOffDisplayOnLock))
                .disabled(store.configuration.useScreensaverToLock)
                .pointerStyle(store.configuration.useScreensaverToLock ? .default : .link)
            Toggle("被动模式", isOn: valueBinding(\.passiveMode))
                .pointerStyle(.link)
        } header: {
            Text("锁定与唤醒行为")
        } footer: {
            Text("被动模式不会主动连接设备，适合蓝牙热点、键鼠或 2.4 GHz Wi‑Fi 受到干扰时使用。")
        }
    }

    private var securitySection: some View {
        Section {
            LabeledContent("登录密码") {
                Label(
                    store.hasPassword ? "已存储在钥匙串" : "尚未设置",
                    systemImage: store.hasPassword ? "checkmark.circle.fill" : "exclamationmark.circle"
                )
                .foregroundStyle(store.hasPassword ? Color.green : Color.orange)
            }

            HStack {
                Button(store.hasPassword ? "更改密码…" : "设置密码…") {
                    send(.promptForPassword)
                }
                .pointerStyle(.link)

                if store.hasPassword {
                    Button("移除密码", role: .destructive) {
                        send(.deletePassword)
                    }
                    .pointerStyle(.link)
                }
            }

            LabeledContent("辅助功能") {
                Label(
                    store.accessibilityTrusted ? "已授权" : "需要授权",
                    systemImage: store.accessibilityTrusted
                        ? "checkmark.circle.fill"
                        : "exclamationmark.triangle.fill"
                )
                .foregroundStyle(store.accessibilityTrusted ? Color.green : Color.orange)
            }

            if !store.accessibilityTrusted {
                Button("请求辅助功能权限") {
                    send(.requestAccessibilityPermission)
                }
                .pointerStyle(.link)
            }
        } header: {
            Text("自动解锁与权限")
        } footer: {
            Text("自动解锁会从钥匙串读取当前用户密码，并通过辅助功能向锁屏界面输入。")
        }
    }

    private var automationSection: some View {
        Section {
            Toggle("登录时启动随想", isOn: launchAtLoginBinding)
                .pointerStyle(.link)

            LabeledContent("事件脚本") {
                Text(store.scriptPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }

            Button("在 Finder 中打开脚本目录") {
                send(.openApplicationScriptsFolder)
            }
            .pointerStyle(.link)
        } header: {
            Text("自动化")
        } footer: {
            Text("可执行文件名固定为 event；参数为 away、lost、unlocked 或 intruded，并附带最近一次 RSSI。")
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { store.launchAtLoginRequested },
            set: { send(.setLaunchAtLogin($0)) }
        )
    }

    private func performPendingDevicePickerAction() {
        defer { pendingDevicePickerAction = nil }
        switch pendingDevicePickerAction {
        case .select(let selection):
            send(.select(selection))
        case .stopMonitoring:
            send(.stopMonitoring)
        case nil:
            break
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { store.lastError != nil },
            set: { isPresented in
                if !isPresented { send(.clearError) }
            }
        )
    }

    private var statusColor: Color {
        if store.latestRSSI != nil { return .green }
        if store.bluetoothState == .poweredOff || store.bluetoothState == .unauthorized {
            return .orange
        }
        return .secondary
    }

    private func valueBinding<Value>(
        _ keyPath: WritableKeyPath<ProximityConfiguration, Value>
    ) -> Binding<Value> {
        Binding(
            get: { store.configuration[keyPath: keyPath] },
            set: { value in
                var configuration = store.configuration
                configuration[keyPath: keyPath] = value
                send(.configure(configuration))
            }
        )
    }

    private func durationLabel(_ duration: TimeInterval) -> String {
        if duration < 60 {
            return "\(Int(duration)) 秒"
        }
        return "\(Int(duration / 60)) 分钟"
    }
}

#if DEBUG
#Preview("蓝牙解锁") {
    @Previewable @StateObject var data = CanvasPreviewData("bluetooth", route: .proximityUnlock)
    data.settings
}
#endif
