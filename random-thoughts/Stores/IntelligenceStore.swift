import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class IntelligenceStore {
    static let refreshInterval: TimeInterval = 30 * 60
    static let selectionLimit = 8

    private(set) var points: [IntelligencePoint] = []
    private(set) var selectedPointIDs: Set<String> = []
    private(set) var sourceUpdatedAt: Date?
    private(set) var lastRefreshAt: Date?
    private(set) var isRefreshing = false
    private(set) var errorMessage: String?
    private var overview: IntelligenceResponse?

    private struct Services {
        let fetchOverview: @Sendable (String?) async throws -> IntelligenceService.Update
        let defaults: UserDefaults
        let now: @MainActor @Sendable () -> Date
        let sleep: @MainActor @Sendable (TimeInterval) async throws -> Void
    }

    @ObservationIgnored private let services: Services?
    @ObservationIgnored private let send: ((SettingsRequest) -> Void)?
    @ObservationIgnored private var overviewETag: String?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var hasSavedSelection: Bool

    private enum Keys {
        static let selectedPointIDs = "modelDialSelectedCandidateIDs"
        static let legacySelectedPointIDs = "selectedPointIDs"
        // Earlier cached entries did not retain the product kind needed to filter bots.
        static let cachedResponse = "cachedModelDialOverviewV2"
        static let cachedETag = "cachedModelDialOverviewV2ETag"
        static let lastRefreshAt = "lastModelDialRefreshAt"
    }

    init(
        fetchOverview: @escaping @Sendable (String?) async throws -> IntelligenceService.Update,
        defaults: UserDefaults,
        now: @escaping @MainActor @Sendable () -> Date,
        sleep: @escaping @MainActor @Sendable (TimeInterval) async throws -> Void
    ) {
        services = Services(fetchOverview: fetchOverview, defaults: defaults, now: now, sleep: sleep)
        send = nil

        if let savedIDs = defaults.array(forKey: Keys.selectedPointIDs) as? [String] {
            selectedPointIDs = Set(savedIDs)
            hasSavedSelection = true
        } else {
            hasSavedSelection = false
        }

        if let cachedData = defaults.data(forKey: Keys.cachedResponse),
           let cachedResponse = try? JSONDecoder().decode(IntelligenceResponse.self, from: cachedData) {
            apply(cachedResponse)
            overviewETag = defaults.string(forKey: Keys.cachedETag)
        }

        lastRefreshAt = defaults.object(forKey: Keys.lastRefreshAt) as? Date
    }

    init(settingsCopy snapshot: ModelSettingsSnapshot, send: @escaping (SettingsRequest) -> Void) {
        services = nil
        self.send = send
        hasSavedSelection = true
        receive(snapshot)
    }

    var settingsSnapshot: ModelSettingsSnapshot {
        ModelSettingsSnapshot(
            overview: overview, selectedPointIDs: selectedPointIDs,
            isRefreshing: isRefreshing, errorMessage: errorMessage
        )
    }

    func receive(_ snapshot: ModelSettingsSnapshot) {
        if let response = snapshot.overview { display(response) }
        selectedPointIDs = snapshot.selectedPointIDs
        isRefreshing = snapshot.isRefreshing
        errorMessage = snapshot.errorMessage
    }

    func replaceSelection(_ ids: Set<String>) {
        selectedPointIDs = Set(points.lazy.filter { ids.contains($0.id) }.prefix(Self.selectionLimit).map(\.id))
        saveSelection()
    }

    var selectedPoints: [IntelligencePoint] {
        let ids = selectedPointIDs
        return points.filter { ids.contains($0.id) }
    }

    struct SelectedModelGroup: Identifiable {
        let id: String
        let points: [IntelligencePoint]
    }

    var selectedModelGroups: [SelectedModelGroup] {
        let byModel = Dictionary(grouping: selectedPoints, by: \.model)
        guard !byModel.isEmpty else { return [] }
        return modelNames.compactMap { model in
            byModel[model].map { SelectedModelGroup(id: model, points: $0) }
        }
    }

    var cachedDataWarning: String? {
        errorMessage != nil && !points.isEmpty ? "更新失败，正在显示缓存" : nil
    }

    var hasReachedSelectionLimit: Bool {
        selectedPointIDs.count >= Self.selectionLimit
    }

    var modelNames: [String] {
        var seen = Set<String>()
        return points.compactMap { point in
            seen.insert(point.model).inserted ? point.model : nil
        }
    }

    func modelNames(matching searchText: String) -> [String] {
        let query = searchText.lowercased().filter { $0.isLetter || $0.isNumber }
        guard !query.isEmpty else { return modelNames }

        func matches(_ name: String) -> Bool {
            var remaining = name.lowercased()[...]
            for character in query {
                guard let index = remaining.firstIndex(of: character) else { return false }
                remaining = remaining[remaining.index(after: index)...]
            }
            return true
        }

        return modelNames.filter { matches(modelName(for: $0)) || matches($0) }
    }

    var batchID: String? {
        overview?.snapshot.batchID
    }

    func weight(for axis: IntelligenceAxis) -> Int? {
        overview?.qualityScores?.weights[axis.rawValue]
    }

    func modelName(for model: String) -> String {
        overview?.displayNames?[model] ?? model
    }

    func effortName(for point: IntelligencePoint) -> String {
        overview?.effortDisplayNames?[point.model]?[point.effort] ?? point.effort
    }

    func selectionLabel(for point: IntelligencePoint) -> String {
        let effort = effortName(for: point)
        let needsConnection = points.contains {
            $0.model == point.model && $0.id != point.id && effortName(for: $0) == effort
        }
        return needsConnection ? "\(effort) · \(point.connection)" : effort
    }

    func points(for model: String) -> [IntelligencePoint] {
        points.filter { $0.model == model }
    }

    func isSelected(_ point: IntelligencePoint) -> Bool {
        selectedPointIDs.contains(point.id)
    }

    func canSelect(_ point: IntelligencePoint) -> Bool {
        isSelected(point) || !hasReachedSelectionLimit
    }

    func setSelected(_ isSelected: Bool, point: IntelligencePoint) {
        if isSelected {
            guard canSelect(point) else { return }
            selectedPointIDs.insert(point.id)
        } else {
            selectedPointIDs.remove(point.id)
        }
        saveSelection()
    }

    func selectTopPoints() {
        selectedPointIDs = Set(points.prefix(Self.selectionLimit).map(\.id))
        saveSelection()
    }

    func clearSelection() {
        selectedPointIDs.removeAll()
        saveSelection()
    }

    func startUpdating() {
        guard refreshTask == nil, let sleep = services?.sleep else { return }

        AppTelemetry.refresh.info(
            "Automatic refresh started; intervalSeconds=\(Int(Self.refreshInterval), privacy: .public)"
        )

        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()

                do {
                    try await sleep(Self.refreshInterval)
                } catch {
                    return
                }
            }
        }
    }

    func stopUpdating() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func refresh() async {
        guard let services else {
            send?(.refresh)
            return
        }
        let defaults = services.defaults
        guard !isRefreshing else {
            AppTelemetry.refresh.debug("Refresh skipped because one is already active")
            return
        }

        isRefreshing = true
        AppTelemetry.refresh.debug("Refresh started")
        defer { isRefreshing = false }

        do {
            if case let .modified(response, eTag) = try await services.fetchOverview(overviewETag) {
                apply(response)
                overviewETag = eTag
                if let encoded = try? JSONEncoder().encode(response) {
                    defaults.set(encoded, forKey: Keys.cachedResponse)
                    defaults.set(eTag, forKey: Keys.cachedETag)
                }
            }
            lastRefreshAt = services.now()
            errorMessage = nil
            defaults.set(lastRefreshAt, forKey: Keys.lastRefreshAt)
            AppTelemetry.refresh.info(
                "Refresh succeeded; pointCount=\(self.points.count, privacy: .public)"
            )
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            AppTelemetry.refresh.error(
                "Refresh failed; cachedPointCount=\(self.points.count, privacy: .public)"
            )
        }
    }

    private func display(_ response: IntelligenceResponse) {
        overview = response
        sourceUpdatedAt = try? Date(response.snapshot.publishedAt, strategy: .iso8601)
        points = response.points.sorted { lhs, rhs in
            let lhsScore = lhs.overallScore ?? -.infinity
            let rhsScore = rhs.overallScore ?? -.infinity
            return lhsScore == rhsScore ? lhs.id < rhs.id : lhsScore > rhsScore
        }
    }

    private func apply(_ response: IntelligenceResponse) {
        display(response)
        guard let defaultPoint = points.first, let defaults = services?.defaults else { return }
        if hasSavedSelection {
            reconcileSavedSelection()
            return
        }

        if let legacyIDs = defaults.stringArray(forKey: Keys.legacySelectedPointIDs) {
            let candidatesByLegacyID = Dictionary(grouping: points) { "\($0.model)|\($0.effort)" }
            let matchedIDs = legacyIDs.compactMap { legacyID -> String? in
                guard let candidates = candidatesByLegacyID[legacyID], candidates.count == 1 else { return nil }
                return candidates[0].id
            }
            selectedPointIDs = Set(matchedIDs.prefix(Self.selectionLimit))
        } else {
            selectedPointIDs = [defaultPoint.id]
        }
        saveSelection()
    }

    private func reconcileSavedSelection() {
        let reconciledIDs = Set(
            selectedPoints.prefix(Self.selectionLimit).map(\.id)
        )

        guard reconciledIDs != selectedPointIDs else { return }
        selectedPointIDs = reconciledIDs
        saveSelection()
    }

    private func saveSelection() {
        hasSavedSelection = true
        if let send {
            send(.selection(selectedPointIDs))
        } else {
            services?.defaults.set(Array(selectedPointIDs).sorted(), forKey: Keys.selectedPointIDs)
        }
    }
}

#if DEBUG && !SWIFT_PACKAGE
extension IntelligenceStore {
    convenience init(previewing response: IntelligenceResponse, defaults: UserDefaults) {
        self.init(
            fetchOverview: { _ in .modified(response, eTag: nil) }, defaults: defaults,
            now: { .now }, sleep: { _ in throw CancellationError() }
        )
        apply(response)
        for model in modelNames {
            if let point = points(for: model).first {
                setSelected(true, point: point)
            }
        }
    }
}
#endif
