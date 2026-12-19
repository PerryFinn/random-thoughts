import AppKit
import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class ProximityLockStore {
    static let minimumRSSI = -100
    static let maximumRSSI = -30
    private static let rssiStep = 5
    static let rssiValues = Array(stride(from: maximumRSSI, through: minimumRSSI, by: -rssiStep))
    static let minimumScanRSSIRange = -127...0
    static let lockDelayValues: [TimeInterval] = [2, 5, 15, 30, 60, 120, 300]
    static let signalTimeoutValues: [TimeInterval] = [30, 60, 120, 300, 600]

    private(set) var configuration: ProximityConfiguration
    private(set) var devices: [ProximityDevice] = []
    private(set) var bluetoothState: ProximityBluetoothState = .unknown
    private(set) var latestRSSI: Int?
    private(set) var signalIsActive = false
    private var detector = ProximityPresenceDetector()
    var isPresent: Bool { detector.isPresent }
    private(set) var isScanning = false
    private(set) var hasPassword = false
    private(set) var accessibilityTrusted = false
    private(set) var launchAtLoginRequested = false
    private(set) var lastError: String?
    private var deviceAliases: [String: String]
    private var devicePickerState = ProximityDevicePickerState()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeSystemController: () -> ProximitySystemControlling
    @ObservationIgnored private let sleep: @MainActor @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private lazy var systemController = makeSystemController()
    @ObservationIgnored private let ownsBluetoothController: Bool
    @ObservationIgnored private var bluetoothController: ProximityBluetoothControlling?
#if !SWIFT_PACKAGE
    @ObservationIgnored private var eventMonitor: ProximitySystemEventMonitor?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
#endif
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var storedPasswordIsEmpty = false
    @ObservationIgnored private var unlockEligibleOnReturn = false
    @ObservationIgnored private var unlockOnWakeDeviceID: UUID?
    @ObservationIgnored private var unlockTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var displaySleeping = false
    @ObservationIgnored private var systemSleeping = false
    @ObservationIgnored private var inScreensaver = false
    @ObservationIgnored private var playbackState = PlaybackState.idle
    @ObservationIgnored private var pendingLock: PendingLock?
    @ObservationIgnored private var lockedAutomatically = false
    @ObservationIgnored private var unlockCycle = ProximityScreenUnlockPolicy()
    @ObservationIgnored private var unlockConfirmationTask: Task<Void, Never>?

    private enum PlaybackState: Equatable {
        case idle, checking(UUID), pausedByApp(pid_t)
    }

    private struct PendingLock {
        let automaticReason: ProximityPresenceReason?
        let rssi: Int?
        var hasAcceptedRequest = false
        var confirmationTask: Task<Void, Never>?
    }

    private enum Keys {
        static let configuration = "proximity.configuration.v2"
        static let selectedDeviceReportedName = "proximity.selected-device-name"
        static let deviceAliases = "proximity.device-aliases.v1"
        static let lastUpdateCheck = "proximity.last-update-check"
    }

    init(
        defaults: UserDefaults = .standard,
        bluetoothController: ProximityBluetoothControlling? = nil,
        systemController: @autoclosure @escaping () -> ProximitySystemControlling,
        sleep: @escaping @MainActor @Sendable (TimeInterval) async throws -> Void = {
            try await Task.sleep(for: .seconds($0))
        }
    ) {
        self.defaults = defaults
        self.bluetoothController = bluetoothController
        makeSystemController = systemController
        self.sleep = sleep
        ownsBluetoothController = bluetoothController == nil
        deviceAliases = defaults.dictionary(forKey: Keys.deviceAliases) as? [String: String] ?? [:]

        if let data = defaults.data(forKey: Keys.configuration),
           let saved = try? JSONDecoder().decode(ProximityConfiguration.self, from: data) {
            configuration = Self.normalized(saved)
        } else {
            configuration = .default
        }

        if bluetoothController != nil {
            refreshSecurityState()
        }
    }

#if DEBUG && !SWIFT_PACKAGE
    convenience init(previewing bluetooth: PreviewBluetoothController, defaults: UserDefaults) {
        self.init(defaults: defaults, bluetoothController: bluetooth, systemController: PreviewProximitySystem())
        bluetooth.eventHandler = { [weak self] event in self?.handleBluetoothEvent(event) }
        handleBluetoothEvent(.state(.poweredOn))
        bluetooth.startScanning()
        let phone = bluetooth.phone
        selectDevice(.init(id: phone.id, reportedName: phone.name))
    }
#endif

    var selectedDevice: ProximityDevice? {
        guard let selectedDeviceID = configuration.selectedDeviceID else { return nil }
        return devices.first { $0.id == selectedDeviceID }
    }

    var selectedDeviceName: String? {
        guard let selectedDeviceID = configuration.selectedDeviceID else { return nil }
        return deviceAlias(for: selectedDeviceID)
            ?? selectedDeviceReportedName
    }

    var devicePickerEntries: [ProximityDevicePickerEntry] {
        devicePickerState.entries
    }

    func displayName(for device: ProximityDevice) -> String {
        deviceAlias(for: device.id) ?? device.name
    }

    var availableUnlockRSSIValues: [Int] {
        Self.rssiValues.filter { $0 >= configuration.lockRSSI + Self.rssiStep }
    }

    var availableLockRSSIValues: [Int] {
        Self.rssiValues.filter { $0 <= configuration.unlockRSSI - Self.rssiStep }
    }

    var statusText: String {
        guard configuration.selectedDeviceID != nil else {
            return "尚未选择设备"
        }
        switch bluetoothState {
        case .poweredOff:
            return "蓝牙已关闭"
        case .unauthorized:
            return "未获得蓝牙权限"
        case .unsupported:
            return "这台 Mac 不支持蓝牙低功耗"
        case .resetting:
            return "蓝牙正在重置"
        case .unknown:
            return "正在初始化蓝牙"
        case .poweredOn:
            if detector.state == .waiting {
                return "等待设备"
            }
            if let latestRSSI {
                return "\(latestRSSI) dBm\(signalIsActive ? " · 主动" : "")"
            }
            return "未检测到信号"
        }
    }

    var statusSystemImage: String {
        if bluetoothState == .poweredOff || bluetoothState == .unauthorized {
            return "bluetooth.slash"
        }
        if configuration.selectedDeviceID != nil, detector.state == .waiting {
            return "hourglass"
        }
        if latestRSSI != nil {
            return "lock.open.display"
        }
        return "lock.display"
    }

    var scriptPath: String {
        systemController.applicationScriptURL?.path ?? "无法确定脚本目录"
    }

    func start() {
        guard !started else { return }
        started = true
        checkForUpdatesIfNeeded()
        if configuration.selectedDeviceID != nil || bluetoothController != nil {
            prepareBluetooth()
            bluetoothController?.startMonitoring(deviceID: configuration.selectedDeviceID)
        }
        guard configuration.selectedDeviceID != nil else { return }
        observeSystemEvents()
        if configuration.automaticLockEnabled {
            systemController.requestNotificationAuthorization()
        }
        refreshSecurityState()
        AppTelemetry.proximity.info("Proximity lock module started")
    }

    private func prepareBluetooth() {
#if !SWIFT_PACKAGE
        if bluetoothController == nil {
            bluetoothController = ProximityBluetoothController(configuration: configuration)
        }
#endif
        bluetoothController?.eventHandler = { [weak self] event in
            self?.handleBluetoothEvent(event)
        }
        bluetoothController?.apply(configuration: configuration)
    }

    private func releaseIdleBluetooth() {
        guard ownsBluetoothController, !isScanning, configuration.selectedDeviceID == nil else { return }
        bluetoothController = nil
        bluetoothState = .unknown
        devices = []
    }

    private func observeSystemEvents() {
#if !SWIFT_PACKAGE
        guard eventMonitor == nil else { return }
        let eventMonitor = ProximitySystemEventMonitor()
        eventMonitor.handler = { [weak self] event in
            self?.handleSystemEvent(event)
        }
        self.eventMonitor = eventMonitor
#endif
    }

    func updateConfiguration(_ newValue: ProximityConfiguration) {
        let oldConfiguration = configuration
        let deviceChanged = oldConfiguration.selectedDeviceID != newValue.selectedDeviceID
        var updated = Self.normalized(newValue)
        if deviceChanged {
            updated.lockRSSI = ProximityConfiguration.default.lockRSSI
            updated.unlockRSSI = ProximityConfiguration.default.unlockRSSI
            updated.approachAction = oldConfiguration.approachAction.wakesDisplay ? .wake : .disabled
            resetMonitoringState()
            lockedAutomatically = false
        } else if oldConfiguration.approachAction != updated.approachAction {
            cancelPendingApproachActions()
        }
        configuration = updated
        if !updated.automaticLockEnabled
            || (pendingLock?.automaticReason == .lost && updated.signalTimeout > oldConfiguration.signalTimeout)
            || (pendingLock?.automaticReason == .away && updated.lockDelay > oldConfiguration.lockDelay) {
            stopAutomaticLockRetries()
        }
        saveConfiguration()
        if started, configuration.selectedDeviceID != nil, bluetoothController == nil {
            prepareBluetooth()
        } else {
            bluetoothController?.apply(configuration: configuration)
        }

        if deviceChanged {
            if started, configuration.selectedDeviceID != nil { observeSystemEvents() }
            bluetoothController?.startMonitoring(deviceID: configuration.selectedDeviceID)
            if configuration.selectedDeviceID == nil {
                releaseIdleBluetooth()
            }
        }
        if configuration.selectedDeviceID != nil,
           configuration.automaticLockEnabled,
           (oldConfiguration.selectedDeviceID == nil || !oldConfiguration.automaticLockEnabled) {
            systemController.requestNotificationAuthorization()
        }
        refreshSecurityState()
    }

    func setConfigurationValue<Value>(
        _ keyPath: WritableKeyPath<ProximityConfiguration, Value>,
        to value: Value
    ) {
        var updated = configuration
        updated[keyPath: keyPath] = value
        updateConfiguration(updated)
    }

    func selectDevice(_ selection: ProximityDeviceSelection) {
        var updated = configuration
        updated.selectedDeviceID = selection.id
        defaults.set(selection.reportedName, forKey: Keys.selectedDeviceReportedName)
        updateConfiguration(updated)
    }

    func stopMonitoring() {
        var updated = configuration
        updated.selectedDeviceID = nil
        defaults.removeObject(forKey: Keys.selectedDeviceReportedName)
        updateConfiguration(updated)
    }

    func renameSelectedDevice(to name: String) {
        guard let deviceID = configuration.selectedDeviceID else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deviceAliases.removeValue(forKey: deviceID.uuidString)
        } else {
            deviceAliases[deviceID.uuidString] = trimmed
        }
        defaults.set(deviceAliases, forKey: Keys.deviceAliases)
    }

    func beginDeviceSelection() {
        if bluetoothController == nil { prepareBluetooth() }
        devicePickerState.reset(
            currentDevices: devices.map(makeDevicePickerEntry),
            selectedDevice: selectedDevicePickerEntry
        )
        isScanning = true
        bluetoothController?.startScanning()
    }

    func restartDeviceDiscovery() {
        devicePickerState.reset(
            currentDevices: [],
            selectedDevice: selectedDevicePickerEntry
        )
        isScanning = true
        bluetoothController?.restartScanning()
    }

    func endDeviceSelection() {
        guard isScanning else { return }
        isScanning = false
        bluetoothController?.stopScanning()
        devicePickerState = ProximityDevicePickerState()
        releaseIdleBluetooth()
    }

    func lockNow() {
        guard !systemController.isScreenLocked else { return }
        observeSystemEvents()
        cancelPendingUnlock()
        performLock()
    }

    func promptForPassword() {
        guard let password = systemController.promptForPassword() else { return }
        setPassword(password)
    }

    func setPassword(_ password: String) {
        guard !password.isEmpty else { return }
        do {
            try systemController.storePassword(password)
            storedPasswordIsEmpty = false
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refreshSecurityState()
    }

    func deletePassword() {
        do {
            try systemController.deletePassword()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refreshSecurityState()
    }

    func requestAccessibilityPermission() {
        systemController.requestAccessibilityPermission()
        refreshSecurityState()
    }

    func refreshSystemState() {
        refreshSecurityState()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try systemController.setLaunchAtLogin(enabled)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refreshSecurityState()
    }

    func openApplicationScriptsFolder() {
        systemController.openApplicationScriptsFolder()
    }

    func clearError() {
        lastError = nil
    }

    private func resetMonitoringState() {
        stopAutomaticLockRetries()
        cancelPendingApproachActions()
        detector = ProximityPresenceDetector()
        latestRSSI = nil
        signalIsActive = false
    }

    private func handleBluetoothEvent(_ event: ProximityBluetoothEvent) {
        let previousPresence = detector.state
        switch event {
        case .state(let state):
            let previousState = bluetoothState
            bluetoothState = state
            if state != .poweredOn { resetMonitoringState() }
            if state == .poweredOff, previousState != .poweredOff, configuration.selectedDeviceID != nil {
                systemController.presentBluetoothPowerWarning()
            } else if state == .unauthorized {
                lastError = "随想没有蓝牙访问权限，请在系统设置的隐私与安全性中允许访问。"
            }

        case .devices(let devices):
            self.devices = devices
            if let selectedDevice {
                defaults.set(selectedDevice.name, forKey: Keys.selectedDeviceReportedName)
            }
            if isScanning {
                devicePickerState.merge(
                    currentDevices: devices.map(makeDevicePickerEntry),
                    selectedDevice: selectedDevicePickerEntry
                )
            }

        case let .signal(deviceID, rssi, active, date):
            guard deviceID == configuration.selectedDeviceID, bluetoothState == .poweredOn else { return }
            let result = detector.receive(rssi: rssi, at: date, configuration: configuration)
            latestRSSI = result.estimatedRSSI
            signalIsActive = active
            if let reason = result.transition { handlePresence(reason, from: previousPresence) }

        case .tick(let date):
            guard configuration.selectedDeviceID != nil, bluetoothState == .poweredOn else { return }
            let result = detector.tick(at: date, configuration: configuration)
            if result.signalWasLost {
                latestRSSI = nil
                signalIsActive = false
            }
            if let reason = result.transition { handlePresence(reason, from: previousPresence) }
        }
    }

    private func deviceAlias(for id: UUID) -> String? {
        deviceAliases[id.uuidString]
    }

    var selectedDeviceReportedName: String? {
        selectedDevice?.name
            ?? defaults.string(forKey: Keys.selectedDeviceReportedName)
    }

    private var selectedDevicePickerEntry: ProximityDevicePickerEntry? {
        guard let id = configuration.selectedDeviceID,
              let reportedName = selectedDeviceReportedName else {
            return nil
        }
        if let selectedDevice {
            return makeDevicePickerEntry(selectedDevice)
        }
        return ProximityDevicePickerEntry(
            selection: ProximityDeviceSelection(id: id, reportedName: reportedName),
            displayName: deviceAlias(for: id) ?? reportedName,
            rssi: nil,
            lastSeenAt: nil
        )
    }

    private func makeDevicePickerEntry(
        _ device: ProximityDevice
    ) -> ProximityDevicePickerEntry {
        ProximityDevicePickerEntry(
            selection: ProximityDeviceSelection(id: device.id, reportedName: device.name),
            displayName: displayName(for: device),
            rssi: device.rssi,
            lastSeenAt: device.lastSeenAt
        )
    }

    private func handlePresence(
        _ reason: ProximityPresenceReason,
        from previousState: ProximityPresenceDetector.State
    ) {
        if reason == .close {
            stopAutomaticLockRetries()
            if configuration.automaticLockEnabled {
                systemController.removeLockNotification()
            }
            guard previousState == .away, !systemSleeping,
                  let deviceID = configuration.selectedDeviceID else { return }

            if configuration.approachAction.unlocks { refreshUnlockRequirements() }
            let shouldUnlock = configuration.approachAction.unlocks && unlockEligibleOnReturn
            if displaySleeping {
                guard configuration.approachAction.wakesDisplay else { return }
                if shouldUnlock, systemController.isScreenLocked {
                    unlockOnWakeDeviceID = deviceID
                }
                systemController.wakeDisplay()
                startWakeRetryTimer()
            } else if shouldUnlock {
                tryUnlockScreen(for: deviceID)
            }
            return
        }

        cancelPendingApproachActions()
        if reason == .away {
            if configuration.approachAction.unlocks { refreshUnlockRequirements() }
            unlockEligibleOnReturn = hasPassword && accessibilityTrusted
        }
        if canAutomaticallyLock(for: reason), !systemController.isScreenLocked {
            performLock(automaticReason: reason)
        }
    }

    private func canAutomaticallyLock(for reason: ProximityPresenceReason) -> Bool {
        guard configuration.automaticLockEnabled, configuration.selectedDeviceID != nil,
              bluetoothState == .poweredOn, !systemSleeping else { return false }
        switch reason {
        case .away:
            guard let latestRSSI else { return false }
            return detector.state == .away && latestRSSI < configuration.lockRSSI
        case .lost:
            return detector.state == .lost && latestRSSI == nil
        case .close:
            return false
        }
    }

    private func stopAutomaticLockRetries() {
        guard pendingLock?.automaticReason != nil else { return }
        if systemController.isScreenLocked {
            screenDidLock()
        } else {
            finishUnconfirmedLock()
        }
    }

    private func performLock(automaticReason: ProximityPresenceReason? = nil) {
        let manualOverride = automaticReason == nil && pendingLock?.automaticReason != nil
        guard pendingLock == nil || manualOverride else { return }
        pendingLock?.confirmationTask?.cancel()
        pendingLock = PendingLock(automaticReason: automaticReason, rssi: latestRSSI)
        if !manualOverride { pauseNowPlayingIfNeeded() }
        requestLock(retriesRemaining: automaticReason == nil ? 0 : 2)
    }

    private func requestLock(retriesRemaining: Int) {
        do {
            try systemController.lockScreen()
            pendingLock?.hasAcceptedRequest = true
            AppTelemetry.proximity.info("Screen lock requested")
        } catch {
            if retriesRemaining == 0 {
                finishUnconfirmedLock(failure: error.localizedDescription)
                return
            }
        }
        if systemController.isScreenLocked {
            screenDidLock()
            return
        }
        pendingLock?.confirmationTask = Task { @MainActor [weak self, sleep] in
            do { try await sleep(1) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if self.systemController.isScreenLocked {
                self.screenDidLock()
            } else if let reason = self.pendingLock?.automaticReason, !self.canAutomaticallyLock(for: reason) {
                self.finishUnconfirmedLock()
            } else if retriesRemaining > 0 {
                self.requestLock(retriesRemaining: retriesRemaining - 1)
            } else {
                self.finishUnconfirmedLock(failure: "macOS 未确认锁定，请手动锁屏。")
            }
        }
    }

    private func finishUnconfirmedLock(failure: String? = nil) {
        pendingLock?.confirmationTask?.cancel()
        pendingLock = nil
        resumeNowPlayingIfNeeded()
        if let failure {
            systemController.presentLockFailure(failure)
            AppTelemetry.proximity.error("Screen lock failed")
        }
    }

    private func screenDidLock() {
        unlockConfirmationTask?.cancel()
        unlockConfirmationTask = nil
        unlockCycle.screenDidLock()
        guard let lock = pendingLock else { return }
        lock.confirmationTask?.cancel()
        pendingLock = nil
        guard lock.hasAcceptedRequest else {
            if case .checking = playbackState { playbackState = .idle }
            return
        }
        if configuration.turnOffDisplayOnLock {
            systemController.sleepDisplay()
        }
        if let reason = lock.automaticReason {
            lockedAutomatically = true
            systemController.notifyLocked(reason: reason)
            systemController.runEventScript(argument: reason.rawValue, rssi: lock.rssi)
        }
        AppTelemetry.proximity.info("Screen lock confirmed")
    }

    private func tryUnlockScreen(for deviceID: UUID) {
        guard canAttemptAutomaticUnlock(for: deviceID) else { return }

        if inScreensaver {
            systemController.sendEscapeKey()
        }

        unlockTask?.cancel()
        unlockTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self,
                  !Task.isCancelled,
                  self.canAttemptAutomaticUnlock(for: deviceID) else {
                return
            }

            self.accessibilityTrusted = self.systemController.isAccessibilityTrusted
            guard self.accessibilityTrusted else { return }

            do {
                let password = try self.systemController.fetchPassword()
                guard let password, !password.isEmpty else {
                    self.storedPasswordIsEmpty = password?.isEmpty == true
                    self.hasPassword = false
                    return
                }
                self.accessibilityTrusted = self.systemController.isAccessibilityTrusted
                guard !Task.isCancelled,
                      self.canAttemptAutomaticUnlock(for: deviceID),
                      self.accessibilityTrusted else {
                    return
                }
                self.unlockCycle.passwordEntered(at: Date())
                self.systemController.enterPassword(password)
                AppTelemetry.proximity.info("Unlock keystrokes posted")
            } catch {
                self.lastError = error.localizedDescription
            }
        }
    }

    private func pauseNowPlayingIfNeeded() {
        playbackState = .idle
        guard configuration.pauseNowPlaying else { return }
        withCurrentPlayer { store, playerPID, isPlaying in
            guard isPlaying, store.configuration.pauseNowPlaying else { return }
            if store.systemController.pauseNowPlaying() {
                store.playbackState = .pausedByApp(playerPID)
            }
        }
    }

    private func resumeNowPlayingIfNeeded() {
        guard pendingLock == nil else { return }
        guard case .pausedByApp(let pausedPID) = playbackState else {
            playbackState = .idle
            return
        }
        withCurrentPlayer { store, playerPID, isPlaying in
            guard playerPID == pausedPID, !isPlaying, !store.systemController.isScreenLocked else { return }
            store.systemController.resumeNowPlaying()
        }
    }

    private func withCurrentPlayer(_ action: @escaping (ProximityLockStore, pid_t, Bool) -> Void) {
        // A reply for an earlier lock must not control the next one.
        let checkID = UUID()
        playbackState = .checking(checkID)
        systemController.checkNowPlaying { [weak self] playerPID, isPlaying in
            guard let self, self.playbackState == .checking(checkID) else { return }
            self.playbackState = .idle
            guard playerPID > 0 else { return }
            action(self, playerPID, isPlaying)
        }
    }

    func handleSystemEvent(_ event: ProximitySystemEvent, at receivedAt: Date = Date()) {
        switch event {
        case .displaySleep:
            cancelPendingUnlock()
            displaySleeping = true

        case .displayWake:
            displaySleeping = false
            cancelPendingWake()
            if let deviceID = unlockOnWakeDeviceID {
                unlockOnWakeDeviceID = nil
                refreshUnlockRequirements()
                guard unlockEligibleOnReturn else { return }
                tryUnlockScreen(for: deviceID)
            }

        case .systemSleep:
            stopAutomaticLockRetries()
            cancelPendingApproachActions()
            systemSleeping = true

        case .systemWake:
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.systemSleeping = false
            }

        case .screenLocked:
            if systemController.isScreenLocked { screenDidLock() }

        case .screenUnlocked:
            cancelPendingUnlock()
            if systemController.isScreenLocked {
                guard unlockConfirmationTask == nil else { return }
                // The session dictionary can lag the distributed notification.
                unlockConfirmationTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard let self, !Task.isCancelled else { return }
                    self.unlockConfirmationTask = nil
                    self.confirmScreenUnlock(receivedAt: receivedAt)
                }
            } else {
                unlockConfirmationTask?.cancel()
                unlockConfirmationTask = nil
                confirmScreenUnlock(receivedAt: receivedAt)
            }

        case .screensaverStarted:
            inScreensaver = true

        case .screensaverStopped:
            inScreensaver = false
        }
    }

    private func confirmScreenUnlock(receivedAt: Date) {
        guard let method = unlockCycle.confirm(at: receivedAt, isScreenLocked: systemController.isScreenLocked) else {
            return
        }
        if method == .automatic {
            systemController.runEventScript(argument: "unlocked", rssi: latestRSSI)
        } else if lockedAutomatically, detector.state == .away || detector.state == .lost {
            systemController.runEventScript(argument: "intruded", rssi: latestRSSI)
        }
        lockedAutomatically = false
        // Loss can already be in progress before the automatic lock timeout expires.
        if detector.state != .waiting,
           !isPresent || (method == .manual && !detector.hasFreshSignal(at: receivedAt)) {
            resetMonitoringState()
            systemController.removeLockNotification()
        }
        resumeNowPlayingIfNeeded()
        checkForUpdatesIfNeeded()
    }

    private func startWakeRetryTimer() {
        wakeTask?.cancel()
        wakeTask = Task { @MainActor [weak self, sleep] in
            for _ in 0..<2 {
                do { try await sleep(1) } catch { return }
                guard let self, !Task.isCancelled, self.displaySleeping, !self.systemSleeping,
                      self.isPresent, self.configuration.approachAction.wakesDisplay else { return }
                self.systemController.wakeDisplay()
            }
            // Give the final request the same response time. A later manual wake is a separate event.
            guard self?.unlockOnWakeDeviceID != nil else { return }
            do { try await sleep(1) } catch { return }
            if !Task.isCancelled { self?.unlockOnWakeDeviceID = nil }
        }
    }

    private func canAttemptAutomaticUnlock(for deviceID: UUID) -> Bool {
        guard configuration.selectedDeviceID == deviceID else { return false }
        return ProximityAutomaticUnlockPolicy.shouldAttempt(
            configuration: configuration,
            hasEnteredPassword: unlockCycle.hasEnteredPassword,
            isPresent: isPresent,
            systemSleeping: systemSleeping,
            displaySleeping: displaySleeping
        ) && systemController.isScreenLocked
    }

    private func cancelPendingApproachActions() {
        cancelPendingUnlock()
        cancelPendingWake()
    }

    private func cancelPendingUnlock() {
        unlockOnWakeDeviceID = nil
        unlockTask?.cancel()
        unlockTask = nil
    }

    private func cancelPendingWake() {
        wakeTask?.cancel()
        wakeTask = nil
    }

    private func refreshSecurityState() {
        refreshUnlockRequirements()
        launchAtLoginRequested = systemController.isLaunchAtLoginRequested
    }

    private func refreshUnlockRequirements() {
        // Checking for a keychain item does not read its contents.
        let hasItem = systemController.containsPassword
        if !hasItem { storedPasswordIsEmpty = false }
        hasPassword = hasItem && !storedPasswordIsEmpty
        accessibilityTrusted = systemController.isAccessibilityTrusted
        if !hasPassword || !accessibilityTrusted {
            // Repairing a requirement cannot authorize a departure that already happened.
            unlockEligibleOnReturn = false
            cancelPendingUnlock()
        }
    }

    private func saveConfiguration() {
        if let data = try? JSONEncoder().encode(configuration) {
            defaults.set(data, forKey: Keys.configuration)
        }
    }

    private func checkForUpdatesIfNeeded() {
#if !SWIFT_PACKAGE
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }
        guard updateTask == nil else { return }
        let now = Date()
        if let lastCheck = defaults.object(forKey: Keys.lastUpdateCheck) as? Date,
           now.timeIntervalSince(lastCheck) < 24 * 60 * 60 {
            return
        }

        updateTask = Task { [weak self] in
            guard let self else { return }
            defer { self.updateTask = nil }
            let checker = ReleaseUpdateChecker()
            guard let latestVersion = await checker.latestVersion() else {
                return
            }
            self.defaults.set(Date(), forKey: Keys.lastUpdateCheck)

            guard let currentVersion = Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                  ) as? String,
                  ReleaseUpdateChecker.isNewerVersion(
                    latestVersion,
                    than: currentVersion
                  ) else {
                return
            }
            self.systemController.notifyUpdateAvailable(
                version: latestVersion,
                releasesURL: checker.releasesURL
            )
        }
#endif
    }

    private static func normalized(
        _ configuration: ProximityConfiguration
    ) -> ProximityConfiguration {
        var result = configuration
        result.unlockRSSI = min(max(result.unlockRSSI, minimumRSSI + rssiStep), maximumRSSI)
        result.lockRSSI = min(max(result.lockRSSI, minimumRSSI), result.unlockRSSI - rssiStep)
        result.minimumScanRSSI = min(
            max(result.minimumScanRSSI, minimumScanRSSIRange.lowerBound),
            minimumScanRSSIRange.upperBound
        )
        result.lockDelay = max(1, result.lockDelay)
        result.signalTimeout = max(5, result.signalTimeout)
        return result
    }
}
