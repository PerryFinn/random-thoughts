import Foundation

@MainActor
protocol ProximityBluetoothControlling: AnyObject {
    var eventHandler: ((ProximityBluetoothEvent) -> Void)? { get set }

    func apply(configuration: ProximityConfiguration)
    func startMonitoring(deviceID: UUID?)
    func startScanning()
    func restartScanning()
    func stopScanning()
}

@MainActor
protocol ProximitySystemControlling: AnyObject {
    var isScreenLocked: Bool { get }
    var isAccessibilityTrusted: Bool { get }
    var containsPassword: Bool { get }
    var isLaunchAtLoginRequested: Bool { get }
    var applicationScriptURL: URL? { get }

    func requestAccessibilityPermission()
    func promptForPassword() -> String?
    func storePassword(_ password: String) throws
    func fetchPassword() throws -> String?
    func deletePassword() throws
    func lockScreen() throws
    func presentLockFailure(_ message: String)
    func sleepDisplay()
    func wakeDisplay()
    func sendEscapeKey()
    func enterPassword(_ password: String)
    func checkNowPlaying(completion: @escaping (_ playerPID: pid_t, _ isPlaying: Bool) -> Void)
    func pauseNowPlaying() -> Bool
    func resumeNowPlaying()
    func runEventScript(argument: String, rssi: Int?)
    func openApplicationScriptsFolder()
    func requestNotificationAuthorization()
    func notifyLocked(reason: ProximityPresenceReason)
    func removeLockNotification()
    func notifyUpdateAvailable(version: String, releasesURL: URL)
    func setLaunchAtLogin(_ enabled: Bool) throws
    func presentBluetoothPowerWarning()
}

enum ProximitySystemEvent: Sendable {
    case displaySleep
    case displayWake
    case systemSleep
    case systemWake
    case screenLocked
    case screenUnlocked
    case screensaverStarted
    case screensaverStopped
}
