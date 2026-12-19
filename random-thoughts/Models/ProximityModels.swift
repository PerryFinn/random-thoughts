import Foundation

struct ProximityDevice: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var rssi: Int
    var lastSeenAt = Date()
}

enum ProximityBluetoothState: Codable, Equatable, Sendable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn
}

enum ProximityPresenceReason: String, Equatable, Sendable {
    case close
    case away
    case lost
}

enum ProximityApproachAction: String, Codable, Sendable {
    case disabled, wake, unlock, wakeAndUnlock

    var wakesDisplay: Bool { self == .wake || self == .wakeAndUnlock }
    var unlocks: Bool { self == .unlock || self == .wakeAndUnlock }
}

struct ProximityConfiguration: Codable, Equatable, Sendable {
    var selectedDeviceID: UUID?
    var automaticLockEnabled: Bool
    var approachAction: ProximityApproachAction
    var lockRSSI: Int
    var unlockRSSI: Int
    var lockDelay: TimeInterval
    var signalTimeout: TimeInterval
    var minimumScanRSSI: Int
    var passiveMode: Bool
    var pauseNowPlaying: Bool
    var useScreensaverToLock: Bool
    var turnOffDisplayOnLock: Bool

    static let `default` = ProximityConfiguration(
        selectedDeviceID: nil,
        automaticLockEnabled: true,
        approachAction: .disabled,
        lockRSSI: -80,
        unlockRSSI: -60,
        lockDelay: 5,
        signalTimeout: 60,
        minimumScanRSSI: -70,
        passiveMode: false,
        pauseNowPlaying: true,
        useScreensaverToLock: false,
        turnOffDisplayOnLock: false
    )
}

enum ProximityBluetoothEvent: Sendable {
    case state(ProximityBluetoothState)
    case devices([ProximityDevice])
    case signal(deviceID: UUID, rssi: Int, active: Bool, at: Date)
    case tick(Date)
}
