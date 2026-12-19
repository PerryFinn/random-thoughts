import Foundation
@testable import random_thoughts

@MainActor
final class FakeBluetoothController: ProximityBluetoothControlling {
    var eventHandler: ((ProximityBluetoothEvent) -> Void)?
    var configuration = ProximityConfiguration.default
    var monitoredDeviceID: UUID?
    var monitoringRequests: [UUID?] = []
    var restartScanningRequests = 0

    func apply(configuration: ProximityConfiguration) {
        self.configuration = configuration
    }

    func startMonitoring(deviceID: UUID?) {
        monitoredDeviceID = deviceID
        monitoringRequests.append(deviceID)
    }

    func startScanning() {}
    func restartScanning() { restartScanningRequests += 1 }
    func stopScanning() {}

    func send(_ event: ProximityBluetoothEvent) {
        eventHandler?(event)
    }

    func sendReadings(_ readings: [Int], startingAt start: Date) {
        guard let id = monitoredDeviceID else { return }
        for (index, rssi) in readings.enumerated() {
            send(.signal(deviceID: id, rssi: rssi, active: true, at: start.addingTimeInterval(Double(index))))
        }
    }

    func simulateSignalLoss(startingAt start: Date) {
        sendReadings([-50, -50], startingAt: start)
        send(.tick(start.addingTimeInterval(1 + configuration.signalTimeout)))
    }
}

@MainActor
final class FakeProximitySystemController: ProximitySystemControlling {
    enum LockResponse { case locked, pending, rejected }
    private enum LockError: Error { case rejected }

    var screenLocked = false
    var password: String?
    var accessibilityTrusted = true
    var launchAtLoginRequested = false
    var lockRequests = 0
    var lockResponse = LockResponse.locked
    var lockFailures: [String] = []
    var displaySleepRequests = 0
    var wakeRequests = 0
    var notifiedReasons: [ProximityPresenceReason] = []
    var lockNotification: ProximityPresenceReason?
    var scriptEvents: [String] = []
    var enteredPasswords: [String] = []
    var accessibilityPermissionRequests = 0
    var playerPID: pid_t = 101
    var isPlaying = false
    var acceptsPause = true
    var delayNextPlaybackCheck = false
    var completePlaybackCheck: (() -> Void)?
    var pauseCount = 0
    var resumeCount = 0
    var powerWarnings = 0
    var passwordPrompts = 0

    var isScreenLocked: Bool { screenLocked }
    var isAccessibilityTrusted: Bool { accessibilityTrusted }
    var containsPassword: Bool { password != nil }
    var isLaunchAtLoginRequested: Bool { launchAtLoginRequested }
    var applicationScriptURL: URL? { URL(fileURLWithPath: "/tmp/event") }

    func requestAccessibilityPermission() { accessibilityPermissionRequests += 1 }
    func promptForPassword() -> String? {
        passwordPrompts += 1
        return password
    }
    func storePassword(_ password: String) throws { self.password = password }
    func fetchPassword() throws -> String? { password }
    func deletePassword() throws { password = nil }

    func lockScreen() throws {
        lockRequests += 1
        switch lockResponse {
        case .locked: screenLocked = true
        case .pending: break
        case .rejected: throw LockError.rejected
        }
    }

    func presentLockFailure(_ message: String) { lockFailures.append(message) }
    func sleepDisplay() { displaySleepRequests += 1 }
    func wakeDisplay() { wakeRequests += 1 }
    func sendEscapeKey() {}
    func enterPassword(_ password: String) { enteredPasswords.append(password) }
    func checkNowPlaying(completion: @escaping (pid_t, Bool) -> Void) {
        if delayNextPlaybackCheck {
            delayNextPlaybackCheck = false
            completePlaybackCheck = { [playerPID, isPlaying] in completion(playerPID, isPlaying) }
        } else {
            completion(playerPID, isPlaying)
        }
    }
    func pauseNowPlaying() -> Bool {
        pauseCount += 1
        guard acceptsPause else { return false }
        isPlaying = false
        return true
    }
    func resumeNowPlaying() {
        resumeCount += 1
        isPlaying = true
    }

    func runEventScript(argument: String, rssi: Int?) {
        scriptEvents.append("\(argument):\(rssi.map(String.init) ?? "none")")
    }

    func openApplicationScriptsFolder() {}
    func requestNotificationAuthorization() {}
    func notifyLocked(reason: ProximityPresenceReason) {
        notifiedReasons.append(reason)
        lockNotification = reason
    }
    func removeLockNotification() { lockNotification = nil }
    func notifyUpdateAvailable(version: String, releasesURL: URL) {}
    func setLaunchAtLogin(_ enabled: Bool) throws { launchAtLoginRequested = enabled }
    func presentBluetoothPowerWarning() { powerWarnings += 1 }
}

@MainActor
func waitUntil(
    timeout: Duration,
    condition: () -> Bool
) async {
    // Let queued MainActor work start before measuring the timeout.
    await Task.yield()
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition(), clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(25))
    }
}
