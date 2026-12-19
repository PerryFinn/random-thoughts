import Foundation
import Testing
@testable import random_thoughts

@MainActor
struct IntelligenceIsolationTests {
    @Test func fetchesModelDialOverviewThroughInjectedTransport() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let service = environment.intelligenceService

        guard case let .modified(response, _) = try await service.fetch(ifNoneMatch: nil) else {
            Issue.record("Expected a full overview on the first request")
            return
        }

        #expect(response.points.map(\.id) == [
            "route-a:synthetic:xhigh", "route-a:synthetic:high", "route-b:synthetic:xhigh"
        ])
        let partial = try #require(response.points.first)
        let complete = try #require(response.points.first { $0.id == "route-b:synthetic:xhigh" })
        #expect(partial.overallScore == nil)
        #expect(partial.score(for: .backend) == 90)
        #expect(partial.score(for: .frontend) == nil)
        #expect(complete.overallScore == 87.75)
        #expect(IntelligenceAxis.allCases.map { complete.score(for: $0) } == [95, 94, 91, 73, 61])
        let request = try #require(environment.transport.requests.first)
        #expect(environment.transport.requests.count == 1)
        #expect(request.url == environment.transport.endpoint)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(try FileManager.default.contentsOfDirectory(atPath: environment.directory.path).isEmpty)
    }

    @Test func revalidatesRestoredScoresAndClearsTheOfflineWarningWithoutReplacingSelections() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let tag = #"W/"first""#
        environment.transport.respond(with: SyntheticTransport.overview, headers: ["ETag": tag])
        let original = environment.makeIntelligenceStore()
        await original.refresh()
        original.selectTopPoints()
        #expect(environment.transport.requests.first?.value(forHTTPHeaderField: "If-None-Match") == nil)

        let restored = environment.makeIntelligenceStore()
        environment.transport.fail()
        await restored.refresh()
        #expect(restored.cachedDataWarning != nil)

        environment.clock.advance(by: 1_800)
        environment.transport.respond(with: Data(), statusCode: 304)
        await restored.refresh()

        #expect(environment.transport.requests.last?.value(forHTTPHeaderField: "If-None-Match") == tag)
        #expect(restored.points == original.points)
        #expect(restored.selectedPointIDs == original.selectedPointIDs)
        #expect(restored.sourceUpdatedAt == original.sourceUpdatedAt)
        #expect(restored.errorMessage == nil)
        #expect(restored.lastRefreshAt == environment.clock.now)
        #expect(environment.makeIntelligenceStore().lastRefreshAt == environment.clock.now)
        #expect(try FileManager.default.contentsOfDirectory(atPath: environment.directory.path).isEmpty)
    }

    @Test func usesSpokenFallbackOnlyForMissingScores() throws {
        let response = try JSONDecoder().decode(IntelligenceResponse.self, from: SyntheticTransport.overview)
        let partial = try #require(response.points.first { $0.id == "route-a:synthetic:xhigh" })
        #expect(partial.overallScoreText == "—")
        #expect(partial.overallScoreAccessibilityText == "暂无")
        #expect(partial.scoreText(for: .frontend) == "—")
        #expect(partial.scoreAccessibilityText(for: .frontend) == "暂无")

        let complete = try #require(response.points.first { $0.id == "route-b:synthetic:xhigh" })
        #expect(complete.overallScoreAccessibilityText == complete.overallScoreText)
        for axis in IntelligenceAxis.allCases {
            #expect(complete.scoreAccessibilityText(for: axis) == complete.scoreText(for: axis))
        }
    }

    @Test func sendsOnlyTheTagOfTheLastSuccessfullyDecodedOverview() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let transport = environment.transport
        let store = environment.makeIntelligenceStore()
        transport.respond(with: SyntheticTransport.overview, headers: ["ETag": "\"a\""])
        await store.refresh()
        transport.respond(with: Data("invalid".utf8), headers: ["ETag": "\"bad\""])
        await store.refresh()
        #expect(store.cachedDataWarning != nil)
        #expect(store.batchID == "synthetic-batch")

        transport.respond(with: Self.rankedModels, headers: ["ETag": "\"b\""])
        await store.refresh()
        #expect(transport.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"a\"")
        #expect(store.batchID == "search")
        #expect(store.errorMessage == nil)

        transport.respond(with: SyntheticTransport.overview)
        await store.refresh()
        #expect(transport.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"b\"")
        let restored = environment.makeIntelligenceStore()
        #expect(restored.batchID == "synthetic-batch")
        await restored.refresh()
        #expect(transport.requests.last?.value(forHTTPHeaderField: "If-None-Match") == nil)
    }

    @Test func corruptCacheRequiresAFullResponseBeforeRevalidation() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        environment.transport.respond(with: SyntheticTransport.overview, headers: ["ETag": "\"a\""])
        await environment.makeIntelligenceStore().refresh()
        environment.defaults.set(Data("invalid".utf8), forKey: "cachedModelDialOverviewV2")

        let restored = environment.makeIntelligenceStore()
        environment.transport.respond(with: Data(), statusCode: 304)
        await restored.refresh()
        #expect(environment.transport.requests.last?.value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(restored.errorMessage != nil)
        #expect(restored.points.isEmpty)

        environment.transport.respond(with: SyntheticTransport.overview)
        await restored.refresh()
        #expect(restored.batchID == "synthetic-batch")
        #expect(restored.errorMessage == nil)
    }

    @Test func refreshUsesFixedClockWithoutStartingInInitializer() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        #expect(environment.transport.requests.isEmpty)
        #expect(store.points.isEmpty)

        await store.refresh()

        #expect(store.points.map(\.id) == [
            "route-b:synthetic:xhigh", "route-a:synthetic:high", "route-a:synthetic:xhigh"
        ])
        let selected = try #require(store.selectedPoints.first)
        #expect(store.selectedPoints.map(\.id) == ["route-b:synthetic:xhigh"])
        #expect(store.modelName(for: selected.model) == "Synthetic")
        #expect(store.selectionLabel(for: selected) == "max · route-b")
        #expect(store.batchID == "synthetic-batch")
        let publishedAt = try #require(store.sourceUpdatedAt)
        #expect(abs(publishedAt.timeIntervalSince1970 - 1_794_269_940.046) < 0.001)
        #expect(IntelligenceAxis.allCases.map { store.weight(for: $0) } == [20, 25, 35, 10, 10])
        #expect(store.lastRefreshAt == Date(timeIntervalSince1970: 1_000))
        #expect(store.errorMessage == nil)
        #expect(environment.transport.requests.count == 1)
    }

    private static let rankedModels = Data("""
            {
              "displayNames": {"ref-a": "GPT-6.2 Sol", "ref-b": "GPT-6.2 Astra"},
              "snapshot": {
                "batch_id": "search", "published_at": "2026-11-10T00:00:00Z",
                "entries": [
                  {"candidate_id":"sol-high","model_id":"ref-a","reasoning_effort":"high",
                   "connection_id":"test","score_policy":"five-axis","overall_score":60},
                  {"candidate_id":"astra-max","model_id":"ref-b","reasoning_effort":"max",
                   "connection_id":"test","score_policy":"five-axis","overall_score":70},
                  {"candidate_id":"astra-low","model_id":"ref-b","reasoning_effort":"low",
                   "connection_id":"test","score_policy":"five-axis","overall_score":50}
                ]
              }
            }
            """.utf8)

    @Test func searchesAllModelsByDisplayNameAndIDInScoreOrder() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        environment.transport.respond(with: Self.rankedModels)
        let store = environment.makeIntelligenceStore()
        await store.refresh()

        #expect(store.modelNames(matching: "G62") == ["ref-b", "ref-a"])
        #expect(store.modelNames(matching: "  gPt 6.2 sL  ") == ["ref-a"])
        #expect(store.modelNames(matching: "REF_A") == ["ref-a"])
        #expect(store.modelNames(matching: "26g").isEmpty)
        #expect(store.modelNames(matching: " \n ") == ["ref-b", "ref-a"])
        #expect(store.selectedPointIDs == ["astra-max"])
    }

    @Test func menuGroupsFollowFullRankingEvenWhenTheBestConfigurationIsUnchecked() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        environment.transport.respond(with: Self.rankedModels)
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        store.selectTopPoints()
        #expect(store.selectedModelGroups.map { $0.points.map(\.id) } == [["astra-max", "astra-low"], ["sol-high"]])

        let best = try #require(store.points.first)
        store.setSelected(false, point: best)
        #expect(store.selectedPoints.map(\.id) == ["sol-high", "astra-low"])
        #expect(store.selectedModelGroups.map(\.id) == ["ref-b", "ref-a"])
        #expect(store.selectedModelGroups.map { $0.points.map(\.id) } == [["astra-low"], ["sol-high"]])
    }

    @Test(arguments: [false, true])
    func emptySnapshotKeepsSelectionsAcrossRestartUnlessExplicitlyCleared(clearWhileEmpty: Bool) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        store.selectTopPoints()
        let originalIDs = store.selectedPointIDs
        #expect(originalIDs.count == 3)
        environment.transport.respond(with: Data("""
            {"snapshot":{"batch_id":"bots-only","published_at":"2026-12-01T12:00:00Z","entries":[
              {"candidate_id":"bot","model_id":"bot","reasoning_effort":"high","connection_id":"test",
               "score_policy":"five-axis","product_kind":"bot"}
            ]}}
            """.utf8))
        await store.refresh()
        let reopened = environment.makeIntelligenceStore()
        #expect(reopened.batchID == "bots-only")
        #expect(reopened.points.isEmpty && reopened.selectedModelGroups.isEmpty)
        #expect(reopened.selectedPointIDs == originalIDs)
        if clearWhileEmpty { reopened.clearSelection() }

        let restored = environment.makeIntelligenceStore()
        environment.transport.respond(with: SyntheticTransport.overview)
        await restored.refresh()
        #expect(restored.selectedPointIDs == (clearWhileEmpty ? [] : originalIDs))
        #expect(Set(restored.selectedPoints.map(\.id)) == restored.selectedPointIDs)
    }

    @Test func automaticRefreshOnlyContinuesWhenControlledTimeAdvances() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        defer { store.stopUpdating() }

        store.startUpdating()
        store.startUpdating()
        await environment.clock.waitForSleep(number: 1)
        #expect(environment.transport.requests.count == 1)

        environment.clock.advance(by: 1_799)
        #expect(environment.transport.requests.count == 1)
        environment.clock.advance(by: 1)
        await environment.clock.waitForSleep(number: 2)

        #expect(environment.transport.requests.count == 2)
        #expect(store.lastRefreshAt == Date(timeIntervalSince1970: 2_800))
    }

    @Test func transportFailureKeepsCachedContentAndDoesNotRetry() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let points = store.points
        let publishedAt = store.sourceUpdatedAt

        environment.transport.fail()
        environment.clock.advance(by: 60)
        await store.refresh()

        #expect(store.points == points)
        #expect(store.batchID == "synthetic-batch")
        #expect(store.sourceUpdatedAt == publishedAt)
        #expect(store.lastRefreshAt == Date(timeIntervalSince1970: 1_000))
        #expect(store.errorMessage != nil)
        #expect(!store.isRefreshing)
        let restored = environment.makeIntelligenceStore()
        #expect(restored.points == points)
        #expect(restored.sourceUpdatedAt == publishedAt)
        #expect(restored.lastRefreshAt == Date(timeIntervalSince1970: 1_000))
        #expect(environment.transport.requests.count == 2)
    }

    @Test func savesCandidateSelectionsAcrossStoreInstances() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()

        let first = try #require(store.selectedPoints.first)
        let otherRoute = try #require(store.points.last)
        store.setSelected(true, point: otherRoute)
        store.setSelected(false, point: first)

        let restored = environment.makeIntelligenceStore()
        #expect(restored.selectedPoints.map(\.id) == ["route-a:synthetic:xhigh"])
        #expect(restored.selectionLabel(for: otherRoute) == "max · route-a")

        restored.clearSelection()
        let cleared = environment.makeIntelligenceStore()
        #expect(cleared.selectedPoints.isEmpty)
        await cleared.refresh()
        #expect(cleared.selectedPoints.isEmpty)
    }

    @Test func migratesOnlyUniqueLegacySelectionsAfterASuccessfulRefresh() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        environment.defaults.set(["synthetic|high", "synthetic|xhigh", "retired|max"], forKey: "selectedPointIDs")
        environment.defaults.set(
            Data(#"{"points":[{"model":"synthetic","effort":"max","iq":42}]}"#.utf8),
            forKey: "cachedIntelligenceResponse"
        )
        environment.defaults.set(Date(timeIntervalSince1970: 900), forKey: "lastIntelligenceRefreshAt")
        let store = environment.makeIntelligenceStore()
        #expect(store.points.isEmpty)
        #expect(store.lastRefreshAt == nil)

        environment.transport.fail()
        await store.refresh()
        #expect(store.errorMessage != nil)

        environment.transport.respond(with: SyntheticTransport.overview)
        await store.refresh()
        #expect(store.selectedPoints.map(\.id) == ["route-a:synthetic:high"])

        store.clearSelection()
        let restored = environment.makeIntelligenceStore()
        await restored.refresh()
        #expect(restored.selectedPoints.isEmpty)
    }

    @Test(arguments: [[], ["synthetic|xhigh", "retired|max"]] as [[String]])
    func keepsLegacySelectionEmptyWhenNoChoiceCanBeMigrated(legacyIDs: [String]) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        environment.defaults.set(legacyIDs, forKey: "selectedPointIDs")
        let store = environment.makeIntelligenceStore()
        await store.refresh()

        #expect(!store.points.isEmpty)
        #expect(store.selectedPoints.isEmpty)
        #expect(environment.defaults.stringArray(forKey: "modelDialSelectedCandidateIDs") == [])
    }

    @Test func refreshesCacheWithoutProductKindsAndKeepsSavedModelDialSelection() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let oldCache = Data(
            """
            {"snapshot":{"batch_id":"old","published_at":"2026-11-10T00:19:00Z","entries":[{
              "candidate_id":"synthetic-bot","connection_id":"bot","model_id":"synthetic",
              "reasoning_effort":"high","score_policy":"five-axis","overall_score":100
            }]}}
            """.utf8
        )
        environment.defaults.set(oldCache, forKey: "cachedModelDialOverview")
        environment.defaults.set(["route-a:synthetic:high"], forKey: "modelDialSelectedCandidateIDs")
        let store = environment.makeIntelligenceStore()
        #expect(store.points.isEmpty)

        await store.refresh()
        #expect(store.selectedPoints.map(\.id) == ["route-a:synthetic:high"])
        store.selectTopPoints()
        let restored = environment.makeIntelligenceStore()
        #expect(restored.selectedPoints.map(\.id) == [
            "route-b:synthetic:xhigh", "route-a:synthetic:high", "route-a:synthetic:xhigh"
        ])
    }

    @Test func limitsTrackedConfigurationsToEight() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let entries: [IntelligencePoint] = (0..<10).map { index in
            let effort = "level-\(index)"
            let score = Double(index)
            return IntelligencePoint(
                id: "route:synthetic:\(effort)",
                model: "synthetic",
                effort: effort,
                connection: "route",
                scorePolicy: "five-axis",
                productKind: nil,
                overallScore: score,
                backendScore: score,
                frontendScore: score,
                knowledgeScore: score,
                aestheticScore: score,
                maintainabilityScore: score
            )
        }
        let response = IntelligenceResponse(
            snapshot: .init(batchID: "synthetic-batch", publishedAt: "2026-11-10T00:19:00.046Z", entries: entries),
            displayNames: nil,
            effortDisplayNames: nil,
            hiddenModelIds: nil,
            qualityScores: nil
        )
        environment.transport.respond(with: try JSONEncoder().encode(response))
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        store.selectTopPoints()

        #expect(store.selectedPoints.map(\.overallScore) == [9, 8, 7, 6, 5, 4, 3, 2])
        let blocked = entries[1]
        #expect(!store.canSelect(blocked))
        store.setSelected(true, point: blocked)
        #expect(!store.isSelected(blocked))

        store.setSelected(false, point: entries[9])
        store.setSelected(true, point: blocked)
        #expect(store.selectedPoints.map(\.overallScore) == [8, 7, 6, 5, 4, 3, 2, 1])
    }

    @Test(arguments: [200, 503])
    func rejectsMalformedDataAndUnsuccessfulResponses(statusCode: Int) async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        environment.transport.respond(with: Data("invalid-json".utf8), statusCode: statusCode)
        let service = environment.intelligenceService

        await #expect(throws: IntelligenceServiceError.self) { try await service.fetch(ifNoneMatch: nil) }
        #expect(environment.transport.requests.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: environment.directory.path).isEmpty)
    }
}
