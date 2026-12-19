import Foundation

struct ProximityPresenceDetector: Sendable {
    private static let signalFreshnessInterval: TimeInterval = 10

    enum State: Sendable {
        case waiting, nearby, away, lost
    }

    struct SampleResult: Equatable, Sendable {
        var estimatedRSSI: Int
        var transition: ProximityPresenceReason?
    }

    struct TickResult: Equatable, Sendable {
        var signalWasLost: Bool
        var transition: ProximityPresenceReason?
    }

    private(set) var state = State.waiting
    var isPresent: Bool { state == .nearby }
    private var recentRSSIs: [Int] = []
    private var belowLockThresholdSince: Date?
    private var lastSignalAt: Date?
    private let sampleLimit: Int

    init(sampleLimit: Int = 5) {
        self.sampleLimit = sampleLimit
    }

    static func validRSSI(_ value: Int, error: Error? = nil) -> Int? {
        // LE RSSI is measured in dBm. 127 means a reading is unavailable.
        guard error == nil, (-127...20).contains(value) else { return nil }
        return value
    }

    static func isSignalFresh(_ lastSeenAt: Date?, at date: Date) -> Bool {
        guard let lastSeenAt else { return false }
        return date.timeIntervalSince(lastSeenAt) <= signalFreshnessInterval
    }

    func hasFreshSignal(at date: Date) -> Bool {
        Self.isSignalFresh(lastSignalAt, at: date)
    }

    mutating func receive(
        rssi: Int,
        at date: Date,
        configuration: ProximityConfiguration
    ) -> SampleResult {
        let closeThreshold = configuration.unlockRSSI
        if state == .waiting {
            // Initial confirmation establishes presence without triggering a return action.
            if rssi >= closeThreshold,
               let previous = recentRSSIs.last, previous >= closeThreshold,
               let lastSignalAt, date.timeIntervalSince(lastSignalAt) < configuration.signalTimeout {
                state = .nearby
            }
            recentRSSIs = [rssi]
            lastSignalAt = date
            return SampleResult(estimatedRSSI: rssi, transition: nil)
        }

        lastSignalAt = date
        var transition: ProximityPresenceReason?
        if !isPresent, rssi >= closeThreshold {
            state = .nearby
            transition = .close
            recentRSSIs.removeAll(keepingCapacity: true)
            belowLockThresholdSince = nil
        }

        if recentRSSIs.count >= sampleLimit {
            recentRSSIs.removeFirst()
        }
        recentRSSIs.append(rssi)
        let estimatedRSSI = recentRSSIs.reduce(0, +) / recentRSSIs.count

        if estimatedRSSI >= configuration.lockRSSI {
            belowLockThresholdSince = nil
        } else if isPresent, belowLockThresholdSince == nil {
            belowLockThresholdSince = date
        }

        if isPresent,
           let belowLockThresholdSince,
           date.timeIntervalSince(belowLockThresholdSince) >= configuration.lockDelay {
            state = .away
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
            state = .away
            self.belowLockThresholdSince = nil
            return TickResult(signalWasLost: false, transition: .away)
        }

        guard let lastSignalAt,
              date.timeIntervalSince(lastSignalAt) >= configuration.signalTimeout else {
            return TickResult(signalWasLost: false, transition: nil)
        }

        self.lastSignalAt = nil
        recentRSSIs.removeAll(keepingCapacity: true)
        guard isPresent else {
            return TickResult(signalWasLost: true, transition: nil)
        }

        state = .lost
        belowLockThresholdSince = nil
        return TickResult(signalWasLost: true, transition: .lost)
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
            && configuration.approachAction.unlocks
    }

    static func shouldAttempt(
        configuration: ProximityConfiguration,
        hasEnteredPassword: Bool,
        isPresent: Bool,
        systemSleeping: Bool,
        displaySleeping: Bool
    ) -> Bool {
        isEnabled(configuration: configuration)
            && !hasEnteredPassword
            && isPresent
            && !systemSleeping
            && !displaySleeping
    }
}

struct ProximityScreenUnlockPolicy {
    enum Method { case automatic, manual }

    private var passwordEnteredAt: Date?
    private var handledUnlock = false

    var hasEnteredPassword: Bool { passwordEnteredAt != nil }

    mutating func screenDidLock() {
        // Lock notifications can repeat. Only a confirmed unlock clears the attempt.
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
