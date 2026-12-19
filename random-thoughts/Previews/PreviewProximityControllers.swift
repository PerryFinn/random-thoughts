#if DEBUG
import Foundation

@MainActor
final class PreviewBluetoothController: ProximityBluetoothControlling {
    var eventHandler: ((ProximityBluetoothEvent) -> Void)?
    private let phoneID = UUID()
    private let watchID = UUID()

    var phone: ProximityDevice { .init(id: phoneID, name: "示例 iPhone", rssi: -52) }
    private var devices: [ProximityDevice] {
        [phone, .init(id: watchID, name: "示例 Apple Watch", rssi: -65)]
    }

    func apply(configuration: ProximityConfiguration) {}
    func startMonitoring(deviceID: UUID?) {
        guard let device = devices.first(where: { $0.id == deviceID }) else { return }
        let now = Date()
        eventHandler?(.signal(deviceID: device.id, rssi: device.rssi, active: true, at: now.addingTimeInterval(-2)))
        eventHandler?(.signal(deviceID: device.id, rssi: device.rssi, active: true, at: now))
    }
    func startScanning() { eventHandler?(.devices(devices)) }
    func restartScanning() { startScanning() }
    func stopScanning() {}
}

@MainActor
final class PreviewProximitySystem: ProximitySystemControlling {
    let isScreenLocked = false
    var isAccessibilityTrusted = true
    var containsPassword = true
    var isLaunchAtLoginRequested = false
    let applicationScriptURL: URL? = URL(filePath: "/Preview/Scripts/event")

    func requestAccessibilityPermission() { isAccessibilityTrusted = true }
    func promptForPassword() -> String? { "preview" }
    func storePassword(_ password: String) { containsPassword = true }
    func fetchPassword() -> String? { containsPassword ? "preview" : nil }
    func deletePassword() { containsPassword = false }
    func setLaunchAtLogin(_ enabled: Bool) { isLaunchAtLoginRequested = enabled }
    func lockScreen() {}
    func presentLockFailure(_ message: String) {}
    func sleepDisplay() {}
    func wakeDisplay() {}
    func sendEscapeKey() {}
    func enterPassword(_ password: String) {}
    func checkNowPlaying(completion: @escaping (pid_t, Bool) -> Void) { completion(0, false) }
    func pauseNowPlaying() -> Bool { false }
    func resumeNowPlaying() {}
    func runEventScript(argument: String, rssi: Int?) {}
    func openApplicationScriptsFolder() {}
    func requestNotificationAuthorization() {}
    func notifyLocked(reason: ProximityPresenceReason) {}
    func removeLockNotification() {}
    func notifyUpdateAvailable(version: String, releasesURL: URL) {}
    func presentBluetoothPowerWarning() {}
}
#endif
