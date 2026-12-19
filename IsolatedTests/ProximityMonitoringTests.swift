import Foundation
import Testing
@testable import random_thoughts

@MainActor
struct ProximityMonitoringTests {
    @Test func oldSwitchesAreIgnoredAndDisablingPlaybackSurvivesRestartAndReselection() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let legacy = """
        {
          "selectedDeviceID": "03D1EE49-81CA-4BF9-93C0-9701A645B8C5",
          "unlockRSSI": -45, "lockDelay": 30, "signalTimeout": 300, "minimumScanRSSI": -75,
          "passiveMode": true, "wakeOnProximity": true, "wakeWithoutUnlocking": false,
          "pauseNowPlaying": false, "useScreensaverToLock": false, "turnOffDisplayOnLock": true
        }
        """
        environment.defaults.set(Data(legacy.utf8), forKey: "proximity.configuration.v1")
        let system = FakeProximitySystemController()
        let device = ProximityDeviceSelection(id: UUID(), reportedName: "手机")
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: FakeBluetoothController(), systemController: system
        )
        store.start()
        store.handleSettings(.select(device))
        #expect(store.configuration.automaticLockEnabled)
        #expect(store.configuration.approachAction == .disabled)
        #expect(store.configuration.pauseNowPlaying)
        #expect(!store.configuration.passiveMode)
        #expect(system.passwordPrompts == 0)
        store.setConfigurationValue(\.pauseNowPlaying, to: false)
        store.setConfigurationValue(\.automaticLockEnabled, to: false)
        store.setConfigurationValue(\.approachAction, to: .unlock)
        store.handleSettings(.stopMonitoring)

        let bluetooth = FakeBluetoothController()
        let reopened = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: bluetooth, systemController: system
        )
        reopened.start()
        bluetooth.send(.state(.poweredOn))
        reopened.handleSettings(.select(device))
        #expect(reopened.statusText == "等待设备")
        #expect(!reopened.configuration.automaticLockEnabled)
        #expect(reopened.configuration.approachAction == .disabled)
        reopened.setConfigurationValue(\.automaticLockEnabled, to: true)
        #expect(!reopened.configuration.pauseNowPlaying)
        #expect(system.passwordPrompts == 0)
    }

    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func lockAndReturnActionsAreIndependent(automaticLock: Bool, unlock: Bool) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let system = FakeProximitySystemController()
        system.password = "test"
        let bluetooth = FakeBluetoothController()
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: bluetooth, systemController: system
        )
        store.start()
        bluetooth.send(.state(.poweredOn))
        store.handleSettings(.select(.init(id: UUID(), reportedName: "手机")))
        var settings = store.configuration
        settings.automaticLockEnabled = automaticLock
        settings.approachAction = unlock ? .unlock : .disabled
        store.handleSettings(.configure(settings))

        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50] + Array(repeating: -70, count: 10), startingAt: start)
        #expect(store.isPresent)
        #expect(system.lockRequests == 0)
        if !automaticLock, unlock {
            store.handleSettings(.lockNow)
            store.handleSystemEvent(.screenLocked)
        }
        let manualRequests = system.lockRequests
        bluetooth.sendReadings(Array(repeating: -95, count: 12), startingAt: start.addingTimeInterval(12))
        #expect(!store.isPresent)
        #expect(system.lockRequests - manualRequests == (automaticLock ? 1 : 0))
        if automaticLock { store.handleSystemEvent(.screenLocked) }
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(24))
        #expect(store.isPresent)
        await Task.yield()
        await waitUntil(timeout: unlock ? .seconds(3) : .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == (unlock ? ["test"] : []))
        if !automaticLock { #expect(system.scriptEvents.isEmpty) }
    }

    @Test func switchingWhileUnlockIsPendingDoesNotTreatInitialPresenceAsAReturn() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let system = FakeProximitySystemController()
        system.password = "test"
        let bluetooth = FakeBluetoothController()
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: bluetooth, systemController: system
        )
        store.start()
        bluetooth.send(.state(.poweredOn))
        store.handleSettings(.select(.init(id: UUID(), reportedName: "手机")))
        store.setConfigurationValue(\.approachAction, to: .unlock)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        #expect(system.lockRequests == 1)
        store.handleSystemEvent(.screenLocked)
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))

        store.handleSettings(.select(.init(id: UUID(), reportedName: "手表")))
        store.setConfigurationValue(\.approachAction, to: .unlock)
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(20))
        #expect(store.isPresent)
        store.handleSystemEvent(.displayWake)
        await Task.yield()
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test func switchingAndReselectingDevicesKeepsPreferencesButStartsFreshMonitoring() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let system = FakeProximitySystemController()
        system.password = "test"
        let bluetooth = FakeBluetoothController()
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: bluetooth, systemController: system
        )
        let first = ProximityDeviceSelection(id: UUID(), reportedName: "手机")
        let second = ProximityDeviceSelection(id: UUID(), reportedName: "手机")
        store.start()
        bluetooth.send(.state(.poweredOn))
        store.handleSettings(.select(first))
        store.handleSettings(.rename("常用手机"))
        var settings = store.configuration
        settings.lockRSSI = -75
        settings.unlockRSSI = -55
        settings.lockDelay = 15
        settings.signalTimeout = 30
        settings.pauseNowPlaying = false
        settings.approachAction = .unlock
        store.handleSettings(.configure(settings))
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50, -95, -95, -95, -95], startingAt: start)
        #expect(store.isPresent)

        store.handleSettings(.select(second))
        store.handleSettings(.configure(settings))
        #expect(store.configuration.selectedDeviceID == second.id)
        #expect(store.configuration.lockRSSI == -80)
        #expect(store.configuration.unlockRSSI == -60)
        #expect(store.configuration.approachAction == .disabled)
        #expect(store.latestRSSI == nil)
        #expect(!store.signalIsActive)
        #expect(store.statusText == "等待设备")
        for offset in [8.0, 10.0] {
            bluetooth.send(.signal(deviceID: first.id, rssi: -45, active: true, at: start.addingTimeInterval(offset)))
        }
        bluetooth.send(.tick(start.addingTimeInterval(65)))
        #expect(store.latestRSSI == nil)
        #expect(system.lockRequests == 0)

        store.handleSettings(.select(first))
        #expect(store.selectedDeviceName == "常用手机")
        #expect(store.statusText == "等待设备")
        #expect(!store.isPresent)
        #expect(store.configuration.approachAction == .disabled)
        #expect(store.configuration.lockDelay == 15)
        #expect(store.configuration.signalTimeout == 30)
        #expect(!store.configuration.pauseNowPlaying)
        #expect(system.password == "test")
        #expect(system.passwordPrompts == 0)
    }

    @Test func restartingWithAutomaticUnlockWaitsForTheDeviceEvenWhenTheDisplayWakes() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let system = FakeProximitySystemController()
        system.password = "test"
        let original = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: FakeBluetoothController(), systemController: system
        )
        original.handleSettings(.select(.init(id: UUID(), reportedName: "手机")))
        original.setConfigurationValue(\.approachAction, to: .unlock)
        let bluetooth = FakeBluetoothController()
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: bluetooth, systemController: system
        )
        store.start()
        bluetooth.send(.state(.poweredOn))
        bluetooth.send(.tick(environment.clock.now.addingTimeInterval(61)))
        #expect(system.lockRequests == 0)
        #expect(store.configuration.approachAction == .unlock)
        #expect(!store.isPresent)
        #expect(store.statusText == "等待设备")

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        store.handleSystemEvent(.displayWake)
        await Task.yield()
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test func thresholdPickersAndSavedEditsKeepAtLeastOneStepBetweenDistances() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: FakeBluetoothController(),
            systemController: FakeProximitySystemController()
        )
        store.handleSettings(.select(.init(id: UUID(), reportedName: "手机")))
        #expect(store.settingsSnapshot.availableUnlockRSSIValues.min() == -75)
        #expect(store.settingsSnapshot.availableLockRSSIValues.max() == -65)

        var settings = store.configuration
        settings.lockRSSI = -60
        settings.unlockRSSI = -60
        store.handleSettings(.configure(settings))
        #expect(store.configuration.lockRSSI == -65)
        #expect(store.configuration.unlockRSSI == -60)
        settings.unlockRSSI = -100
        store.handleSettings(.configure(settings))
        #expect(store.configuration.lockRSSI == -100)
        #expect(store.configuration.unlockRSSI == -95)
    }

    @Test func firstSelectionEnablesLockAndPlaybackWithoutRequestingAPassword() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let system = FakeProximitySystemController()
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: FakeBluetoothController(), systemController: system
        )
        store.start()
        store.handleSettings(.select(.init(id: UUID(), reportedName: "手机")))

        let settings = store.settingsSnapshot.configuration
        #expect(settings.automaticLockEnabled)
        #expect(settings.approachAction == .disabled)
        #expect(settings.pauseNowPlaying)
        #expect(!settings.passiveMode)
        #expect(!settings.turnOffDisplayOnLock)
        #expect(settings.lockRSSI == -80)
        #expect(settings.unlockRSSI == -60)
        #expect(settings.lockDelay == 5)
        #expect(settings.signalTimeout == 60)
        #expect(system.passwordPrompts == 0)
    }
}
