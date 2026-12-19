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
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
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
        #expect(system.lockNotification == (automaticLock ? .away : nil))
        if automaticLock { store.handleSystemEvent(.screenLocked) }
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(24))
        #expect(store.isPresent)
        #expect(system.lockNotification == nil)
        await waitUntil(timeout: unlock ? .seconds(3) : .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == (unlock ? ["test"] : []))
        if !automaticLock { #expect(system.scriptEvents.isEmpty) }
    }

    enum LockSource: CaseIterable {
        case manual, automatic, macOS
    }

    enum Playback: CaseIterable {
        case playing, paused, disabled, pauseRejected, unknownPlayer
    }

    @Test(arguments: LockSource.allCases, Playback.allCases)
    func manualUnlockRestoresOnlyPlaybackPausedByTheApp(source: LockSource, playback: Playback) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.pauseNowPlaying, to: playback != .disabled)
        if playback == .unknownPlayer { system.playerPID = 0 }
        system.isPlaying = playback != .paused
        system.acceptsPause = playback != .pauseRejected
        switch source {
        case .manual: store.lockNow()
        case .automatic: bluetooth.simulateSignalLoss(startingAt: environment.clock.now)
        case .macOS: system.screenLocked = true
        }
        store.handleSystemEvent(.screenLocked)
        store.handleSystemEvent(.screenLocked)
        let shouldPause = source != .macOS && (playback == .playing || playback == .pauseRejected)
        #expect(system.pauseCount == (shouldPause ? 1 : 0))
        #expect(system.resumeCount == 0)

        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.resumeCount == (source != .macOS && playback == .playing ? 1 : 0))
    }

    @Test(arguments: [(pid_t(202), false), (0, false), (101, true)])
    func unlockingSkipsPlaybackUnlessTheSamePlayerIsStillPaused(playerPID: pid_t, isPlaying: Bool) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, _, system) = startMonitoringWithPassword(in: environment)
        system.playerPID = 101
        system.isPlaying = true
        store.lockNow()
        try #require(system.pauseCount == 1)

        system.playerPID = playerPID
        system.isPlaying = isPlaying
        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.resumeCount == 0)
    }

    @Test func disablingPlaybackControlAfterPausingStillRestoresThisPlaybackOnce() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, _, system) = startMonitoringWithPassword(in: environment)
        system.isPlaying = true
        store.lockNow()
        try #require(system.pauseCount == 1)
        store.setConfigurationValue(\.pauseNowPlaying, to: false)
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.resumeCount == 0)

        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.resumeCount == 1)
    }

    @Test(arguments: [LockSource.manual, .automatic])
    func latePlaybackCheckAfterRejectedRequestsDoesNotPauseDuringASystemLock(source: LockSource) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        system.isPlaying = true
        system.delayNextPlaybackCheck = true
        system.lockResponse = .rejected
        if source == .manual {
            store.lockNow()
            try #require(system.lockFailures.count == 1)
        } else {
            bluetooth.simulateSignalLoss(startingAt: environment.clock.now)
            try #require(system.lockFailures.isEmpty)
        }
        try #require(system.lockRequests == 1)

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        let complete = try #require(system.completePlaybackCheck)
        complete()
        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.pauseCount == 0)
        #expect(system.resumeCount == 0)
        #expect(system.scriptEvents.isEmpty)
    }

    @Test func automaticLockReportsSuccessOnceAfterTheSessionConfirmsIt() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        system.lockResponse = .pending
        bluetooth.simulateSignalLoss(startingAt: environment.clock.now)
        try #require(system.lockRequests == 1)
        #expect(system.notifiedReasons.isEmpty)
        #expect(system.scriptEvents.isEmpty)

        store.handleSystemEvent(.screenLocked)
        #expect(system.notifiedReasons.isEmpty)
        #expect(system.scriptEvents.isEmpty)

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        store.handleSystemEvent(.screenLocked)
        #expect(system.notifiedReasons == [.lost])
        #expect(system.scriptEvents == ["lost:none"])
    }

    @Test func automaticUnlockWaitsForConfirmationBeforeResumingPlaybackAndRunningTheScript() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.approachAction, to: .unlock)
        store.setConfigurationValue(\.turnOffDisplayOnLock, to: true)
        system.isPlaying = true
        system.delayNextPlaybackCheck = true
        system.lockResponse = .pending
        let clock = environment.clock
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: clock.now)
        try #require(system.lockRequests == 1)
        await clock.waitForSleep(number: 1)
        system.lockResponse = .locked
        clock.advance(by: 1)
        await waitUntil(timeout: .seconds(1)) { system.screenLocked }
        try #require(system.lockRequests == 2)
        store.handleSystemEvent(.screenLocked)
        let complete = try #require(system.completePlaybackCheck)
        complete()
        #expect(system.pauseCount == 1)
        #expect(system.displaySleepRequests == 1)
        store.handleSystemEvent(.displaySleep)
        store.handleSystemEvent(.displayWake)
        bluetooth.sendReadings([-50, -50], startingAt: clock.now.addingTimeInterval(15))
        await waitUntil(timeout: .seconds(2)) { !system.enteredPasswords.isEmpty }
        try #require(system.enteredPasswords == ["test"])
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.scriptEvents == ["away:-95"])
        #expect(system.resumeCount == 0)

        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.scriptEvents == ["away:-95", "unlocked:-50"])
        #expect(system.resumeCount == 1)
    }

    @Test(arguments: LockSource.allCases)
    func onlyConfirmedAppLocksTurnOffTheDisplayWhenEnabled(source: LockSource) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        system.lockResponse = .pending
        store.setConfigurationValue(\.turnOffDisplayOnLock, to: true)
        switch source {
        case .manual: store.handleSettings(.lockNow)
        case .automatic:
            bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: environment.clock.now)
        case .macOS: break
        }
        #expect(system.lockRequests == (source == .macOS ? 0 : 1))
        #expect(system.displaySleepRequests == 0)

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        store.handleSystemEvent(.screenLocked)
        #expect(system.displaySleepRequests == (source == .macOS ? 0 : 1))
        #expect(system.notifiedReasons == (source == .automatic ? [.away] : []))
    }

    @Test func rejectedManualLockImmediatelyWarnsWithoutWaitingForSettings() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let system = FakeProximitySystemController()
        let store = ProximityLockStore(defaults: environment.defaults, systemController: system)
        system.lockResponse = .rejected
        system.isPlaying = true

        store.lockNow()

        #expect(system.lockRequests == 1)
        #expect(system.lockFailures.count == 1)
        #expect(system.notifiedReasons.isEmpty)
        #expect(system.scriptEvents.isEmpty)
        #expect(system.displaySleepRequests == 0)
        #expect(system.pauseCount == 1)
        #expect(system.resumeCount == 1)
    }

    @Test func unconfirmedManualLockWarnsOnceWithoutRetryingOrClaimingALaterLock() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, _, system) = startMonitoringWithPassword(in: environment)
        system.lockResponse = .pending
        store.setConfigurationValue(\.turnOffDisplayOnLock, to: true)
        store.handleSettings(.lockNow)
        store.lockNow()
        #expect(system.lockFailures.isEmpty)
        await environment.clock.waitForSleep(number: 1)
        environment.clock.advance(by: 1)
        await waitUntil(timeout: .seconds(1)) { !system.lockFailures.isEmpty }
        #expect(system.lockFailures.count == 1)
        #expect(system.lockRequests == 1)

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        #expect(system.displaySleepRequests == 0)
    }

    @Test(arguments: [FakeProximitySystemController.LockResponse.locked, .rejected])
    func manualLockTakesPriorityOverAnAutomaticRetry(
        response: FakeProximitySystemController.LockResponse
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        let clock = environment.clock
        system.lockResponse = .rejected
        system.isPlaying = true
        bluetooth.simulateSignalLoss(startingAt: clock.now)
        try #require(system.lockRequests == 1)
        await clock.waitForSleep(number: 1)

        system.lockResponse = response
        store.lockNow()
        #expect(system.lockRequests == 2)
        #expect(system.lockFailures.count == (response == .rejected ? 1 : 0))
        clock.advance(by: 1)
        await waitUntil(timeout: .milliseconds(100)) { system.lockRequests > 2 }
        #expect(system.lockRequests == 2)
        #expect(system.notifiedReasons.isEmpty)
        #expect(system.scriptEvents.isEmpty)
        #expect(system.pauseCount == 1)
        #expect(system.resumeCount == (response == .rejected ? 1 : 0))
        if response == .locked {
            system.screenLocked = false
            store.handleSystemEvent(.screenUnlocked)
            #expect(system.scriptEvents.isEmpty)
            #expect(system.resumeCount == 1)
        }
    }

    @Test(arguments: [FakeProximitySystemController.LockResponse.pending, .rejected])
    func automaticLockTriesAtOneSecondIntervalsAndWarnsOnceAfterThreeFailures(
        response: FakeProximitySystemController.LockResponse
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        let clock = environment.clock
        system.lockResponse = response
        system.isPlaying = true
        store.setConfigurationValue(\.turnOffDisplayOnLock, to: true)
        bluetooth.simulateSignalLoss(startingAt: clock.now)
        try #require(system.lockRequests == 1)

        for attempt in 1...2 {
            try #require(system.lockFailures.isEmpty)
            #expect(system.resumeCount == 0)
            await clock.waitForSleep(number: attempt)
            clock.advance(by: 0.9)
            await Task.yield()
            #expect(system.lockRequests == attempt)
            clock.advance(by: 0.1)
            await waitUntil(timeout: .seconds(1)) { system.lockRequests > attempt || !system.lockFailures.isEmpty }
            try #require(system.lockRequests == attempt + 1)
        }
        if response == .pending {
            #expect(system.lockFailures.isEmpty)
            await clock.waitForSleep(number: 3)
            clock.advance(by: 1)
        }
        await waitUntil(timeout: .seconds(1)) { !system.lockFailures.isEmpty }
        #expect(system.pauseCount == 1)
        #expect(system.resumeCount == 1)
        clock.advance(by: 60)
        bluetooth.send(.tick(clock.now.addingTimeInterval(120)))
        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        #expect(system.lockRequests == 3)
        #expect(system.lockFailures.count == 1)
        #expect(system.displaySleepRequests == 0)
        #expect(system.notifiedReasons.isEmpty)
        #expect(system.scriptEvents.isEmpty)
    }

    @Test(arguments: [FakeProximitySystemController.LockResponse.rejected, .pending])
    func aLockBetweenRetriesRequiresAnAcceptedRequestToReportSuccess(
        firstResponse: FakeProximitySystemController.LockResponse
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        let clock = environment.clock
        store.setConfigurationValue(\.turnOffDisplayOnLock, to: true)
        system.lockResponse = firstResponse
        bluetooth.simulateSignalLoss(startingAt: clock.now)
        await clock.waitForSleep(number: 1)
        system.lockResponse = .rejected
        clock.advance(by: 1)
        await clock.waitForSleep(number: 2)

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        clock.advance(by: 1)
        #expect(system.lockRequests == 2)
        #expect(system.lockFailures.isEmpty)
        let accepted = firstResponse == .pending
        #expect(system.notifiedReasons == (accepted ? [.lost] : []))
        #expect(system.scriptEvents == (accepted ? ["lost:none"] : []))
        #expect(system.displaySleepRequests == (accepted ? 1 : 0))
    }

    @Test(arguments: [false, true])
    func delayedLockConfirmationStopsRetriesEvenWithoutASystemNotification(
        returnsBeforeNextCheck: Bool
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        let clock = environment.clock
        system.lockResponse = .pending
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: clock.now)
        try #require(system.lockRequests == 1)
        await clock.waitForSleep(number: 1)
        clock.advance(by: 1)
        await clock.waitForSleep(number: 2)
        try #require(system.lockRequests == 2)
        #expect(system.notifiedReasons.isEmpty)

        system.screenLocked = true
        if returnsBeforeNextCheck {
            bluetooth.sendReadings([-50, -50], startingAt: clock.now.addingTimeInterval(15))
        }
        clock.advance(by: 1)
        await waitUntil(timeout: .seconds(1)) { !system.notifiedReasons.isEmpty }
        #expect(system.notifiedReasons == [.away])
        store.handleSystemEvent(.screenLocked)
        #expect(system.lockRequests == 2)
        #expect(system.notifiedReasons == [.away])
        #expect(system.scriptEvents == ["away:-95"])
        if returnsBeforeNextCheck { #expect(system.lockNotification == nil) }
        #expect(system.lockFailures.isEmpty)
        #expect(system.displaySleepRequests == 0)
    }

    enum LockChange: CaseIterable {
        case returned, signalRecovered, disabled, stopped, switched, bluetoothOff, sleeping, longerTimeout
    }

    @Test(arguments: LockChange.allCases)
    func losingALockConditionCancelsRetriesAndDiscardsTheOldRequest(change: LockChange) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        let start = environment.clock.now
        system.lockResponse = .pending
        system.isPlaying = true
        if change == .returned {
            bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        } else {
            bluetooth.simulateSignalLoss(startingAt: start)
        }
        try #require(system.lockRequests == 1)
        await environment.clock.waitForSleep(number: 1)
        switch change {
        case .returned: bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))
        case .signalRecovered: bluetooth.sendReadings([-70, -70], startingAt: start.addingTimeInterval(62))
        case .disabled:
            store.setConfigurationValue(\.automaticLockEnabled, to: false)
            store.setConfigurationValue(\.automaticLockEnabled, to: true)
        case .stopped: store.handleSettings(.stopMonitoring)
        case .switched: store.handleSettings(.select(.init(id: UUID(), reportedName: "手表")))
        case .bluetoothOff: bluetooth.send(.state(.poweredOff))
        case .sleeping: store.handleSystemEvent(.systemSleep)
        case .longerTimeout: store.setConfigurationValue(\.signalTimeout, to: 120)
        }
        environment.clock.advance(by: 1)
        await waitUntil(timeout: .milliseconds(100)) { system.lockRequests > 1 || !system.lockFailures.isEmpty }
        #expect(system.lockRequests == 1)
        #expect(system.lockFailures.isEmpty)
        #expect(system.pauseCount == 1)
        #expect(system.resumeCount == 1)
        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        #expect(system.notifiedReasons.isEmpty)
        #expect(system.scriptEvents.isEmpty)
    }

    @Test(arguments: [LockSource.manual, .macOS])
    func stayingNearbyThroughRepeatedWakesDoesNotEnterThePassword(source: LockSource) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try lockWithoutDeparture(source, in: environment)
        store.handleSystemEvent(.displaySleep)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }

        store.handleSystemEvent(.systemSleep)
        store.handleSystemEvent(.displaySleep)
        store.handleSystemEvent(.systemWake)
        store.handleSystemEvent(.displayWake)
        bluetooth.sendReadings([-50, -50], startingAt: environment.clock.now.addingTimeInterval(5))
        await waitUntil(timeout: .seconds(2)) { !system.enteredPasswords.isEmpty }
        #expect(store.isPresent)
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test(arguments: LockSource.allCases, [false, true])
    func signalRecoveryWithoutDepartureKeepsTheScreenLocked(source: LockSource, sleeping: Bool) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try lockWithoutDeparture(source, in: environment)
        let start = environment.clock.now
        if source != .automatic { bluetooth.send(.tick(start.addingTimeInterval(62))) }
        if sleeping { store.handleSystemEvent(.displaySleep) }
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(65))
        #expect(store.isPresent)
        #expect(system.lockNotification == nil)
        #expect(system.wakeRequests == 0)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)

        store.handleSystemEvent(.displaySleep)
        bluetooth.sendReadings(
            Array(repeating: -95, count: 12) + [-50, -50], startingAt: start.addingTimeInterval(70)
        )
        #expect(system.wakeRequests == 1)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(2)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == ["test"])
    }

    @Test func wakeOnlyTriesAtMostThreeTimesWithoutPasswordOrAccessibility() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        system.accessibilityTrusted = false
        store.handleSettings(.deletePassword)
        store.setConfigurationValue(\.approachAction, to: .wake)
        #expect(!store.settingsSnapshot.automaticUnlockPaused)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        try #require(system.screenLocked)
        store.handleSystemEvent(.displaySleep)
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))
        try #require(system.wakeRequests == 1)

        let clock = environment.clock
        for attempt in 1...2 {
            await clock.waitForSleep(number: attempt)
            clock.advance(by: 0.9)
            await Task.yield()
            #expect(system.wakeRequests == attempt)
            clock.advance(by: 0.1)
            await waitUntil(timeout: .seconds(1)) { system.wakeRequests > attempt }
            try #require(system.wakeRequests == attempt + 1)
        }
        clock.advance(by: 60)
        await waitUntil(timeout: .milliseconds(100)) { system.wakeRequests > 3 }
        #expect(system.wakeRequests == 3)
        store.handleSystemEvent(.displayWake)
        #expect(system.enteredPasswords.isEmpty)
        #expect(system.passwordPrompts == 0)
        #expect(system.accessibilityPermissionRequests == 0)
        #expect(store.settingsSnapshot.lastError == nil)
    }

    @Test(arguments: [false, true])
    func onlyAWakeDuringTheRetryWindowCanUnlockAfterTheLastRequest(displayResponds: Bool) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, _, system) = try returnAfterAutomaticLock(
            in: environment, action: .wakeAndUnlock, displaySleeping: true
        )
        let clock = environment.clock

        for attempt in 1...2 {
            await clock.waitForSleep(number: attempt)
            clock.advance(by: 1)
        }
        await waitUntil(timeout: .seconds(1)) { system.wakeRequests == 3 }
        try #require(system.wakeRequests == 3)
        #expect(system.enteredPasswords.isEmpty)
        clock.advance(by: displayResponds ? 0.9 : 1.1)
        await Task.yield()
        store.handleSystemEvent(.displayWake)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == (displayResponds ? ["test"] : []))
    }

    enum WakeInterruption: CaseIterable {
        case awake, away, sleeping, disabled, stopped, switched, signalLost
    }

    @Test(arguments: WakeInterruption.allCases)
    func wakeRetriesStopWhenNoLongerNeeded(interruption: WakeInterruption) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try returnAfterAutomaticLock(
            in: environment, action: .wakeAndUnlock, displaySleeping: true
        )
        let clock = environment.clock
        try #require(system.wakeRequests == 1)
        await clock.waitForSleep(number: 1)

        switch interruption {
        case .awake: store.handleSystemEvent(.displayWake)
        case .away:
            bluetooth.sendReadings(Array(repeating: -95, count: 12), startingAt: clock.now.addingTimeInterval(17))
        case .sleeping: store.handleSystemEvent(.systemSleep)
        case .disabled:
            store.setConfigurationValue(\.approachAction, to: .disabled)
            store.setConfigurationValue(\.approachAction, to: .wakeAndUnlock)
        case .stopped: store.handleSettings(.stopMonitoring)
        case .switched: store.handleSettings(.select(.init(id: UUID(), reportedName: "手表")))
        case .signalLost: bluetooth.send(.tick(clock.now.addingTimeInterval(77)))
        }
        clock.advance(by: 1)
        await waitUntil(timeout: .milliseconds(100)) { system.wakeRequests > 1 }
        #expect(system.wakeRequests == 1)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == (interruption == .awake ? ["test"] : []))
    }

    enum MissingRequirement: CaseIterable {
        case password, accessibility

        @MainActor
        func remove(from system: FakeProximitySystemController) {
            switch self {
            case .password: system.password = nil
            case .accessibility: system.accessibilityTrusted = false
            }
        }
    }

    @Test(arguments: MissingRequirement.allCases)
    func losingAccessDuringPasswordEntryShowsTheCauseInSettingsWithoutAnAlert(
        missing: MissingRequirement
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, _, system) = try returnAfterAutomaticLock(in: environment)
        missing.remove(from: system)
        await waitUntil(timeout: .seconds(2)) {
            !store.hasPassword || !store.accessibilityTrusted || store.lastError != nil
        }
        let snapshot = store.settingsSnapshot
        #expect(snapshot.automaticUnlockPaused)
        #expect(snapshot.hasPassword == (missing != .password))
        #expect(snapshot.accessibilityTrusted == (missing != .accessibility))
        #expect(snapshot.lastError == nil)
        #expect(snapshot.configuration.approachAction == .unlock)
        #expect(system.enteredPasswords.isEmpty)
        #expect(system.passwordPrompts == 0)
        #expect(system.accessibilityPermissionRequests == 0)
    }

    @Test func refreshingSettingsKeepsAnEmptyPasswordUnavailableUntilReplaced() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, _, system) = try returnAfterAutomaticLock(in: environment)
        system.password = ""
        await waitUntil(timeout: .seconds(2)) { !store.hasPassword }
        try #require(!store.hasPassword)
        store.handleSettings(.refreshSystemState)
        #expect(store.settingsSnapshot.automaticUnlockPaused)
        #expect(!store.settingsSnapshot.hasPassword)
        #expect(store.settingsSnapshot.lastError == nil)
        store.setPassword("replacement")
        #expect(!store.settingsSnapshot.automaticUnlockPaused)
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test(arguments: MissingRequirement.allCases)
    func repairingUnlockWhileAwayKeepsTheCurrentReturnWakeOnly(missing: MissingRequirement) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.approachAction, to: .wakeAndUnlock)
        let start = environment.clock.now
        switch missing {
        case .password: store.handleSettings(.deletePassword)
        case .accessibility: system.accessibilityTrusted = false
        }
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        try #require(system.lockNotification == .away)
        store.handleSystemEvent(.displaySleep)

        #expect(store.settingsSnapshot.automaticUnlockPaused)
        switch missing {
        case .password:
            system.password = "test"
            store.handleSettings(.promptForPassword)
            #expect(system.passwordPrompts == 1)
        case .accessibility:
            store.handleSettings(.requestAccessibilityPermission)
            #expect(system.accessibilityPermissionRequests == 1)
            system.accessibilityTrusted = true
            store.handleSettings(.refreshSystemState)
        }
        #expect(!store.settingsSnapshot.automaticUnlockPaused)
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))
        #expect(system.wakeRequests == 1)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test(arguments: MissingRequirement.allCases, [false, true])
    func restoringUnlockRequiresAnotherDepartureAndReturn(
        missing: MissingRequirement, lostWhileWaking: Bool
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.approachAction, to: .wakeAndUnlock)
        let clock = environment.clock
        let start = clock.now
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        try #require(system.screenLocked)
        store.handleSystemEvent(.displaySleep)
        if !lostWhileWaking { missing.remove(from: system) }
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))
        try #require(system.wakeRequests == 1)
        await clock.waitForSleep(number: 1)
        clock.advance(by: 1)
        await waitUntil(timeout: .seconds(1)) { system.wakeRequests == 2 }
        #expect(system.wakeRequests == 2)
        if lostWhileWaking {
            missing.remove(from: system)
            store.handleSystemEvent(.displayWake)
        }
        #expect(store.settingsSnapshot.hasPassword == (missing != .password))
        #expect(store.settingsSnapshot.accessibilityTrusted == (missing != .accessibility))
        #expect(store.settingsSnapshot.lastError == nil)
        #expect(system.passwordPrompts == 0)
        #expect(system.accessibilityPermissionRequests == 0)

        system.password = "test"
        system.accessibilityTrusted = true
        store.handleSettings(.refreshSystemState)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)

        bluetooth.sendReadings(
            Array(repeating: -95, count: 12) + [-50, -50], startingAt: start.addingTimeInterval(20)
        )
        await waitUntil(timeout: .seconds(2)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == ["test"])
    }

    @Test(arguments: [
        (ProximityApproachAction.disabled, sleeping: false, wakes: 0, unlocks: false),
        (.disabled, sleeping: true, wakes: 0, unlocks: false),
        (.wake, sleeping: false, wakes: 0, unlocks: false),
        (.wake, sleeping: true, wakes: 1, unlocks: false),
        (.unlock, sleeping: false, wakes: 0, unlocks: true),
        (.unlock, sleeping: true, wakes: 0, unlocks: false),
        (.wakeAndUnlock, sleeping: false, wakes: 0, unlocks: true),
        (.wakeAndUnlock, sleeping: true, wakes: 1, unlocks: true)
    ])
    func manualLockWhileAlreadyAwayAllowsTheSelectedActionOnReturn(
        action: ProximityApproachAction, sleeping: Bool, wakes: Int, unlocks: Bool
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        var settings = store.configuration
        settings.automaticLockEnabled = false
        settings.approachAction = action
        store.handleSettings(.configure(settings))
        #expect(store.settingsSnapshot.configuration.approachAction == action)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        store.lockNow()
        store.handleSystemEvent(.screenLocked)
        if sleeping { store.handleSystemEvent(.displaySleep) }

        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))
        #expect(system.wakeRequests == wakes)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: unlocks ? .seconds(3) : .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords == (unlocks ? ["test"] : []))
    }

    @Test(arguments: [ProximityApproachAction.unlock, .wakeAndUnlock])
    func lockingAfterTheDeviceHasAlreadyReturnedDoesNotEnterThePassword(
        action: ProximityApproachAction
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.automaticLockEnabled, to: false)
        store.setConfigurationValue(\.approachAction, to: action)
        if action == .wakeAndUnlock { store.handleSystemEvent(.displaySleep) }
        bluetooth.sendReadings(
            [-50, -50] + Array(repeating: -95, count: 12) + [-50, -50], startingAt: environment.clock.now
        )
        #expect(store.isPresent)
        #expect(!system.screenLocked)

        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test(arguments: [ProximityApproachAction.unlock, .wakeAndUnlock])
    func anotherReturnCanOnlyEnterThePasswordAfterAConfirmedUnlockAndNewLock(
        action: ProximityApproachAction
    ) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.approachAction, to: action)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50], startingAt: start)
        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)

        func leaveAndReturn(at offset: TimeInterval) {
            if action == .wakeAndUnlock { store.handleSystemEvent(.displaySleep) }
            bluetooth.sendReadings(
                Array(repeating: -95, count: 12) + [-50, -50], startingAt: start.addingTimeInterval(offset)
            )
            store.handleSystemEvent(.displayWake)
        }

        leaveAndReturn(at: 2)
        await waitUntil(timeout: .seconds(3)) { !system.enteredPasswords.isEmpty }
        try #require(system.enteredPasswords == ["test"])

        // The password did not unlock the session. Even an unlock notification needs confirmation.
        store.handleSystemEvent(.screenUnlocked)
        store.handleSystemEvent(.screenLocked)
        store.handleSystemEvent(.displaySleep)
        store.handleSystemEvent(.displayWake)
        leaveAndReturn(at: 20)
        await waitUntil(timeout: .seconds(1)) { system.enteredPasswords.count > 1 }
        #expect(system.enteredPasswords == ["test"])

        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        system.screenLocked = true
        store.handleSystemEvent(.screenLocked)
        leaveAndReturn(at: 40)
        await waitUntil(timeout: .seconds(3)) { system.enteredPasswords.count > 1 }
        #expect(system.enteredPasswords == ["test", "test"])
    }

    @Test(arguments: [ProximityPresenceReason.away, .lost])
    func manualUnlockWhileAbsentWaitsForNearbyConfirmationBeforeLockingAgain(
        reason: ProximityPresenceReason
    ) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50], startingAt: start)
        if reason == .away {
            bluetooth.sendReadings(Array(repeating: -95, count: 12), startingAt: start.addingTimeInterval(2))
        } else {
            bluetooth.send(.tick(start.addingTimeInterval(62)))
        }
        try #require(system.lockNotification == reason)
        store.handleSystemEvent(.screenLocked)
        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.scriptEvents == (reason == .away
            ? ["away:-95", "intruded:-95"]
            : ["lost:none", "intruded:none"]))
        #expect(store.statusText == "等待设备")
        #expect(system.lockNotification == nil)

        bluetooth.sendReadings([-95, -50], startingAt: start.addingTimeInterval(65))
        bluetooth.send(.tick(start.addingTimeInterval(127)))
        #expect(system.lockRequests == 1)
        #expect(store.statusText == "等待设备")

        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(130))
        #expect(store.isPresent)
        bluetooth.sendReadings(Array(repeating: -95, count: 12), startingAt: start.addingTimeInterval(135))
        #expect(system.lockRequests == 2)
        #expect(system.lockNotification == .away)
    }

    @Test func losingAnotherDeviceDoesNotReportAnUnlockForThePreviousDevice() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try lockWithoutDeparture(.automatic, in: environment)
        store.handleSettings(.select(.init(id: UUID(), reportedName: "手表")))
        bluetooth.simulateSignalLoss(startingAt: environment.clock.now.addingTimeInterval(65))

        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked)
        #expect(system.scriptEvents == ["lost:none"])
    }

    @Test(arguments: LockSource.allCases)
    func manualUnlockSkipsIntrudedAfterReturnOrWithoutAutomaticLock(source: LockSource) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try lockWithoutDeparture(source, in: environment)
        let start = environment.clock.now
        if source == .automatic {
            bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(65))
            try #require(store.isPresent)
        } else {
            bluetooth.send(.tick(start.addingTimeInterval(62)))
            try #require(!store.isPresent)
        }

        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked, at: start.addingTimeInterval(67))
        #expect(system.scriptEvents == (source == .automatic ? ["lost:none"] : []))
    }

    @Test(arguments: [LockSource.manual, .macOS])
    func manualUnlockDuringSignalLossCancelsTheOldTimeout(source: LockSource) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try lockWithoutDeparture(source, in: environment)
        let start = environment.clock.now
        bluetooth.send(.tick(start.addingTimeInterval(60)))
        let requestsBeforeUnlock = system.lockRequests
        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked, at: start.addingTimeInterval(60))
        #expect(store.statusText == "等待设备")
        bluetooth.send(.tick(start.addingTimeInterval(61)))
        bluetooth.send(.tick(start.addingTimeInterval(121)))
        #expect(system.lockRequests == requestsBeforeUnlock)
    }

    @Test func manualUnlockWithAFreshNearbySignalKeepsAutomaticLockEnabled() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try lockWithoutDeparture(.macOS, in: environment)
        let start = environment.clock.now
        system.screenLocked = false
        store.handleSystemEvent(.screenUnlocked, at: start.addingTimeInterval(6))
        #expect(store.isPresent)
        bluetooth.sendReadings(Array(repeating: -95, count: 12), startingAt: start.addingTimeInterval(7))
        #expect(system.lockNotification == .away)
    }

    enum InputChange: CaseIterable {
        case unlocked, disabled, passwordDeleted, permissionRevoked, signalLost, bluetoothOff
    }

    @Test(arguments: InputChange.allCases)
    func losingAnInputConditionCancelsThePendingPassword(change: InputChange) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try returnAfterAutomaticLock(in: environment)
        let start = environment.clock.now

        switch change {
        case .unlocked:
            system.screenLocked = false
        case .disabled:
            store.setConfigurationValue(\.approachAction, to: .disabled)
            store.setConfigurationValue(\.approachAction, to: .unlock)
        case .passwordDeleted:
            store.deletePassword()
            store.setPassword("replacement")
        case .permissionRevoked:
            system.accessibilityTrusted = false
            store.refreshSystemState()
            system.accessibilityTrusted = true
            store.refreshSystemState()
        case .signalLost:
            bluetooth.send(.tick(start.addingTimeInterval(77)))
        case .bluetoothOff:
            bluetooth.send(.state(.poweredOff))
            bluetooth.send(.state(.poweredOn))
            bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(20))
        }
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test func switchingWhileUnlockIsPendingDoesNotTreatInitialPresenceAsAReturn() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let (store, bluetooth, system) = try returnAfterAutomaticLock(in: environment)

        store.handleSettings(.select(.init(id: UUID(), reportedName: "手表")))
        store.setConfigurationValue(\.approachAction, to: .unlock)
        bluetooth.sendReadings([-50, -50], startingAt: environment.clock.now.addingTimeInterval(20))
        #expect(store.isPresent)
        store.handleSystemEvent(.displayWake)
        await waitUntil(timeout: .seconds(1)) { !system.enteredPasswords.isEmpty }
        #expect(system.enteredPasswords.isEmpty)
    }

    @Test func switchingAndReselectingDevicesKeepsPreferencesButStartsFreshMonitoring() throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let first = ProximityDeviceSelection(id: UUID(), reportedName: "手机")
        let second = ProximityDeviceSelection(id: UUID(), reportedName: "手机")
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment, device: first)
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

    private func lockWithoutDeparture(
        _ source: LockSource,
        in environment: IsolatedTestEnvironment
    ) throws -> (ProximityLockStore, FakeBluetoothController, FakeProximitySystemController) {
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.approachAction, to: .wakeAndUnlock)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50], startingAt: start)
        switch source {
        case .manual: store.lockNow()
        case .macOS: system.screenLocked = true
        case .automatic:
            bluetooth.send(.tick(start.addingTimeInterval(62)))
            try #require(system.lockNotification == .lost)
        }
        try #require(system.screenLocked)
        store.handleSystemEvent(.screenLocked)
        return (store, bluetooth, system)
    }

    private func returnAfterAutomaticLock(
        in environment: IsolatedTestEnvironment,
        action: ProximityApproachAction = .unlock,
        displaySleeping: Bool = false
    ) throws -> (ProximityLockStore, FakeBluetoothController, FakeProximitySystemController) {
        let (store, bluetooth, system) = startMonitoringWithPassword(in: environment)
        store.setConfigurationValue(\.approachAction, to: action)
        let start = environment.clock.now
        bluetooth.sendReadings([-50, -50] + Array(repeating: -95, count: 12), startingAt: start)
        try #require(system.lockRequests == 1)
        try #require(system.screenLocked)
        store.handleSystemEvent(.screenLocked)
        if displaySleeping { store.handleSystemEvent(.displaySleep) }
        bluetooth.sendReadings([-50, -50], startingAt: start.addingTimeInterval(15))
        return (store, bluetooth, system)
    }

    private func startMonitoringWithPassword(
        in environment: IsolatedTestEnvironment,
        device: ProximityDeviceSelection = .init(id: UUID(), reportedName: "手机")
    ) -> (ProximityLockStore, FakeBluetoothController, FakeProximitySystemController) {
        let system = FakeProximitySystemController()
        system.password = "test"
        let bluetooth = FakeBluetoothController()
        let store = ProximityLockStore(
            defaults: environment.defaults, bluetoothController: bluetooth, systemController: system,
            sleep: environment.clock.sleep
        )
        store.start()
        bluetooth.send(.state(.poweredOn))
        store.handleSettings(.select(device))
        return (store, bluetooth, system)
    }
}
