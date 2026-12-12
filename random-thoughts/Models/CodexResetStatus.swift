import Foundation

nonisolated struct CodexResetStatus: Decodable, Sendable {
    enum ResetType: String, Decodable, Sendable {
        case regular
        case banked
    }

    struct Reset: Decodable, Sendable {
        let resetType: ResetType
        let announcedAt: Date
    }

    struct ScheduledReset: Decodable, Sendable {
        let resetType: ResetType
        let scheduledFor: Date?
    }

    struct Watch: Decodable, Sendable {
        let resetChancePercent: Int?
        let expiresAt: Date
    }

    let latestReset: Reset?
    let scheduledReset: ScheduledReset?
    let activeWatch: Watch?
}
