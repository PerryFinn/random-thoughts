import Foundation

struct ProximityPresenceDetector: Sendable {
    struct SampleResult: Equatable, Sendable {
        var estimatedRSSI: Int
        var transition: ProximityPresenceReason?
    }

    struct TickResult: Equatable, Sendable {
        var signalWasLost: Bool
        var transition: ProximityPresenceReason?
    }

    private(set) var isPresent = true
    private var recentRSSIs: [Int] = []
    private var belowLockThresholdSince: Date?
    private var lastSignalAt: Date?
    private var reportedSignalLoss = false
    private let sampleLimit: Int

    init(sampleLimit: Int = 5) {
        self.sampleLimit = sampleLimit
    }

    static func validRSSI(_ value: Int, error: Error? = nil) -> Int? {
        // LE RSSI is measured in dBm. 127 means a reading is unavailable.
        guard error == nil, (-127...20).contains(value) else { return nil }
        return value
    }

    mutating func reset(at date: Date, present: Bool = true) {
        isPresent = present
        recentRSSIs.removeAll(keepingCapacity: true)
        belowLockThresholdSince = nil
        lastSignalAt = date
        reportedSignalLoss = false
    }

    mutating func receive(
        rssi: Int,
        at date: Date,
        configuration: ProximityConfiguration
    ) -> SampleResult {
        lastSignalAt = date
        reportedSignalLoss = false

        var transition: ProximityPresenceReason?
        let closeThreshold = configuration.unlockRSSI
            ?? configuration.lockRSSI
            ?? -100

        if !isPresent, rssi >= closeThreshold {
            isPresent = true
            transition = .close
            recentRSSIs.removeAll(keepingCapacity: true)
            belowLockThresholdSince = nil
        }

        if recentRSSIs.count >= sampleLimit {
            recentRSSIs.removeFirst()
        }
        recentRSSIs.append(rssi)
        let estimatedRSSI = recentRSSIs.reduce(0, +) / recentRSSIs.count

        let lockThreshold = configuration.lockRSSI
            ?? configuration.unlockRSSI
            ?? -100

        if estimatedRSSI >= lockThreshold {
            belowLockThresholdSince = nil
        } else if isPresent, belowLockThresholdSince == nil {
            belowLockThresholdSince = date
        }

        if isPresent,
           let belowLockThresholdSince,
           date.timeIntervalSince(belowLockThresholdSince) >= configuration.lockDelay {
            isPresent = false
            self.belowLockThresholdSince = nil
            transition = .away
        }

        return SampleResult(estimatedRSSI: estimatedRSSI, transition: transition)
    }

    mutating func tick(
        at date: Date,
        configuration: ProximityConfiguration
    ) -> TickResult {
        if isPresent,
           let belowLockThresholdSince,
           date.timeIntervalSince(belowLockThresholdSince) >= configuration.lockDelay {
            isPresent = false
            self.belowLockThresholdSince = nil
            return TickResult(signalWasLost: false, transition: .away)
        }

        guard let lastSignalAt,
              date.timeIntervalSince(lastSignalAt) >= configuration.signalTimeout else {
            return TickResult(signalWasLost: false, transition: nil)
        }

        let shouldReportSignalLoss = !reportedSignalLoss
        reportedSignalLoss = true

        guard isPresent else {
            return TickResult(signalWasLost: shouldReportSignalLoss, transition: nil)
        }

        isPresent = false
        belowLockThresholdSince = nil
        recentRSSIs.removeAll(keepingCapacity: true)
        return TickResult(signalWasLost: shouldReportSignalLoss, transition: .lost)
    }
}

enum ProximityBluetoothScanPolicy {
    static func shouldScan(
        isDeviceDiscoveryRequested: Bool,
        hasSelectedDevice: Bool,
        isActivelyReadingRSSI: Bool
    ) -> Bool {
        isDeviceDiscoveryRequested
            || (hasSelectedDevice && !isActivelyReadingRSSI)
    }
}

enum ProximityAutomaticUnlockPolicy {
    static func isEnabled(configuration: ProximityConfiguration) -> Bool {
        configuration.selectedDeviceID != nil
            && configuration.unlockRSSI != nil
    }

    static func shouldPromptForPassword(configuration: ProximityConfiguration, hasPassword: Bool) -> Bool {
        isEnabled(configuration: configuration) && !configuration.wakeWithoutUnlocking && !hasPassword
    }

    static func shouldAttempt(
        configuration: ProximityConfiguration,
        manualLock: Bool,
        isPresent: Bool,
        systemSleeping: Bool,
        displaySleeping: Bool
    ) -> Bool {
        isEnabled(configuration: configuration)
            && !manualLock
            && isPresent
            && !systemSleeping
            && !displaySleeping
    }
}

struct ProximityScreenUnlockPolicy {
    enum Method { case automatic, manual }

    private var passwordEnteredAt: Date?
    private var handledUnlock = false

    mutating func screenDidLock() {
        passwordEnteredAt = nil
        handledUnlock = false
    }

    mutating func passwordEntered(at date: Date) {
        passwordEnteredAt = date
        handledUnlock = false
    }

    mutating func confirm(at notificationDate: Date, isScreenLocked: Bool) -> Method? {
        guard !isScreenLocked, !handledUnlock else { return nil }
        handledUnlock = true
        defer { passwordEnteredAt = nil }
        if let passwordEnteredAt, (0..<10).contains(notificationDate.timeIntervalSince(passwordEnteredAt)) {
            return .automatic
        }
        return .manual
    }
}
