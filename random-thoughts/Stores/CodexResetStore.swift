import Foundation
import Observation

@MainActor
@Observable
final class CodexResetStore {
    nonisolated struct Settings: Sendable, Codable, Equatable {
        static let defaultRefreshMinutes = 15
        static let refreshMinuteOptions = [defaultRefreshMinutes, 30, 60]

        var isEnabled = true
        var refreshMinutes = defaultRefreshMinutes
        var showsScheduledResets = true
        var showsPredictions = false
        var retentionHours: Int? = 24
    }

    enum Reminder: Equatable {
        case scheduled(CodexResetStatus.ResetType, Date?)
        case awaitingConfirmation(CodexResetStatus.ResetType)
        case executed(CodexResetStatus.ResetType, Date)
        case prediction(Int?)
    }

    private static let settingsKey = "codexResetSettings"

    var settings: Settings {
        didSet {
            if let data = try? JSONEncoder().encode(settings) {
                defaults.set(data, forKey: Self.settingsKey)
            }
            if settings.isEnabled != oldValue.isEnabled || settings.refreshMinutes != oldValue.refreshMinutes {
                scheduleUpdates()
            }
        }
    }

    private(set) var refreshFailed = false
    private var status: CodexResetStatus?
    private let fetchStatus: @Sendable () async throws -> CodexResetStatus
    private let defaults: UserDefaults
    private let sleep: @MainActor @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(
        fetchStatus: @escaping @Sendable () async throws -> CodexResetStatus,
        defaults: UserDefaults,
        sleep: @escaping @MainActor @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.fetchStatus = fetchStatus
        self.defaults = defaults
        self.sleep = sleep
        settings = defaults.data(forKey: Self.settingsKey).flatMap {
            try? JSONDecoder().decode(Settings.self, from: $0)
        } ?? Settings()
        if !Settings.refreshMinuteOptions.contains(settings.refreshMinutes) {
            settings.refreshMinutes = Settings.defaultRefreshMinutes
        }
    }

    func reminder(at date: Date) -> Reminder? {
        guard settings.isEnabled, let status else { return nil }
        if settings.showsScheduledResets, let scheduled = status.scheduledReset {
            if let deadline = scheduled.scheduledFor, deadline <= date {
                return .awaitingConfirmation(scheduled.resetType)
            }
            return .scheduled(scheduled.resetType, scheduled.scheduledFor)
        }
        if let latest = status.latestReset, latest.announcedAt <= date,
           date < (latestResetExpiry ?? .distantFuture) {
            return .executed(latest.resetType, latest.announcedAt)
        }
        if settings.showsPredictions, let watch = status.activeWatch, date < watch.expiresAt {
            return .prediction(watch.resetChancePercent)
        }
        return nil
    }

    var reminderChangeDates: [Date] {
        let dates = [status?.scheduledReset?.scheduledFor, latestResetExpiry, status?.activeWatch?.expiresAt]
        return dates.compactMap { $0 }.sorted()
    }

    private var latestResetExpiry: Date? {
        guard let hours = settings.retentionHours else { return nil }
        return status?.latestReset?.announcedAt.addingTimeInterval(TimeInterval(hours) * 3_600)
    }

    func startUpdating() {
        guard !hasStarted else { return }
        hasStarted = true
        scheduleUpdates()
    }

    private func scheduleUpdates() {
        guard hasStarted else { return }
        refreshTask?.cancel()
        guard settings.isEnabled else {
            status = nil
            refreshFailed = false
            return
        }

        let interval = TimeInterval(settings.refreshMinutes) * 60
        refreshTask = Task { [weak self, sleep] in
            while !Task.isCancelled, self != nil {
                await self?.refresh()
                do {
                    try await sleep(interval)
                } catch {
                    return
                }
            }
        }
    }

    func refresh() async {
        guard settings.isEnabled else { return }
        let result = try? await fetchStatus()
        guard !Task.isCancelled else { return }
        if let result {
            status = result
        } else if let status {
            self.status = CodexResetStatus(latestReset: status.latestReset, scheduledReset: nil, activeWatch: nil)
        }
        refreshFailed = result == nil
    }
}
