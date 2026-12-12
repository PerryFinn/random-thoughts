import Foundation
import Testing
@testable import random_thoughts

@MainActor
struct CodexResetTests {
    @Test func readsPublicStatusWithBothResetKindsAndAnOptionalPrediction() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let transport = environment.transport
        transport.respond(with: Data("""
            {"data":{
                "latest_reset":{"reset_type":"banked","announced_at":"2026-12-03T07:47:17.000Z"},
                "scheduled_reset":{"reset_type":"regular","scheduled_for":"2026-12-12T04:00:00Z"},
                "active_watch":null,
                "stats":{"total":76}
            }}
            """.utf8))
        let service = CodexResetService(session: transport.session, endpoint: transport.endpoint)

        let status = try await service.fetch()

        #expect(status.latestReset?.resetType == .banked)
        #expect(status.latestReset?.announcedAt == Date(timeIntervalSince1970: 1_796_284_037))
        #expect(status.scheduledReset?.resetType == .regular)
        #expect(status.scheduledReset?.scheduledFor == Date(timeIntervalSince1970: 1_797_048_000))
        #expect(status.activeWatch == nil)
    }

    @Test func scheduledResetTakesPriorityAndNeedsConfirmationEvenAfterItsDeadline() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let clock = environment.clock
        let deadline = clock.now.addingTimeInterval(60)
        let latest = clock.now.addingTimeInterval(-60)
        let status = CodexResetStatus(
            latestReset: .init(resetType: .banked, announcedAt: latest),
            scheduledReset: .init(resetType: .regular, scheduledFor: deadline),
            activeWatch: nil
        )
        let store = CodexResetStore(fetchStatus: { status }, defaults: environment.defaults)
        await store.refresh()

        #expect(store.reminder(at: clock.now) == .scheduled(.regular, deadline))
        #expect(store.reminderChangeDates.contains(deadline))
        clock.advance(by: 60)
        #expect(store.reminder(at: clock.now) == .awaitingConfirmation(.regular))
        store.settings.showsScheduledResets = false
        #expect(store.reminder(at: clock.now) == .executed(.banked, latest))
    }

    @Test func expiresFromTheAnnouncementAndShowsOnlyOptedInUnexpiredPredictions() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let transport = environment.transport
        transport.respond(with: Data("""
            {"data":{
                "latest_reset":{"reset_type":"regular","announced_at":"1970-01-01T00:00:00Z"},
                "scheduled_reset":null,
                "active_watch":{"reset_chance_percent":75,"expires_at":"1970-01-02T01:00:00Z"}
            }}
            """.utf8))
        let service = CodexResetService(session: transport.session, endpoint: transport.endpoint)
        let store = CodexResetStore(fetchStatus: service.fetch, defaults: environment.defaults)
        let announced = Date(timeIntervalSince1970: 0)
        let dayLater = announced.addingTimeInterval(86_400)
        await store.refresh()

        #expect(store.reminder(at: dayLater) == nil)
        store.settings.showsPredictions = true
        #expect(store.reminderChangeDates == [dayLater, dayLater.addingTimeInterval(3_600)])
        #expect(store.reminder(at: dayLater.addingTimeInterval(-1)) == .executed(.regular, announced))
        #expect(store.reminder(at: dayLater) == .prediction(75))
        #expect(store.reminder(at: dayLater.addingTimeInterval(3_600)) == nil)
        store.settings.retentionHours = 1
        #expect(store.reminder(at: announced.addingTimeInterval(3_600)) == .prediction(75))
        store.settings.retentionHours = nil
        #expect(store.reminder(at: dayLater) == .executed(.regular, announced))
    }

    @Test func restoresPreferencesAndDisablingHidesTheCurrentReminder() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let status = CodexResetStatus(
            latestReset: nil, scheduledReset: .init(resetType: .banked, scheduledFor: nil),
            activeWatch: .init(resetChancePercent: nil, expiresAt: .distantFuture)
        )
        let store = CodexResetStore(fetchStatus: { status }, defaults: environment.defaults)
        #expect(store.settings.isEnabled)
        #expect(store.settings.refreshMinutes == 15)
        #expect(store.settings.showsScheduledResets)
        #expect(!store.settings.showsPredictions)
        #expect(store.settings.retentionHours == 24)
        await store.refresh()
        #expect(store.reminder(at: .now) == .scheduled(.banked, nil))

        store.settings.refreshMinutes = 30
        store.settings.retentionHours = nil
        store.settings.showsScheduledResets = false
        store.settings.showsPredictions = true
        #expect(store.reminder(at: .now) == .prediction(nil))
        store.settings.isEnabled = false
        #expect(store.reminder(at: .now) == nil)

        let reopened = CodexResetStore(fetchStatus: { status }, defaults: environment.defaults)
        #expect(reopened.settings == store.settings)
    }

    @Test(arguments: [1, 5])
    func migratesShortRefreshIntervalsWithoutChangingOtherPreferences(minutes: Int) throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let saved = Data("""
            {
                "isEnabled":false,"refreshMinutes":\(minutes),"showsScheduledResets":false,
                "showsPredictions":true,"retentionHours":6
            }
            """.utf8)
        environment.defaults.set(saved, forKey: "codexResetSettings")

        let store = CodexResetStore(fetchStatus: { throw CancellationError() }, defaults: environment.defaults)
        #expect(store.settings.refreshMinutes == 15)
        #expect(!store.settings.isEnabled)
        #expect(!store.settings.showsScheduledResets)
        #expect(store.settings.showsPredictions)
        #expect(store.settings.retentionHours == 6)
        let updated = try #require(environment.defaults.data(forKey: "codexResetSettings"))
        #expect(try JSONDecoder().decode(CodexResetStore.Settings.self, from: updated) == store.settings)
    }

    @Test func changesTheRefreshIntervalAndStopsRequestsWhileDisabled() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let transport = environment.transport
        let clock = environment.clock
        transport.respond(with: Data(#"{"data":{"latest_reset":null,"scheduled_reset":null,"active_watch":null}}"#.utf8))
        let service = CodexResetService(session: transport.session, endpoint: transport.endpoint)
        var refreshInterval: TimeInterval?
        let store = CodexResetStore(fetchStatus: service.fetch, defaults: environment.defaults) { seconds in
            refreshInterval = seconds
            try await clock.sleep(for: seconds)
        }
        #expect(transport.requests.isEmpty)
        store.startUpdating()
        await clock.waitForSleep(number: 1)
        #expect(store.reminder(at: clock.now) == nil)
        #expect(transport.requests.count == 1)
        try #require(refreshInterval == 900)
        clock.advance(by: 900)
        await clock.waitForSleep(number: 2)
        #expect(transport.requests.count == 2)

        store.settings.refreshMinutes = 60
        await clock.waitForSleep(number: 3)
        #expect(transport.requests.count == 3)
        try #require(refreshInterval == 3_600)
        clock.advance(by: 3_600)
        await clock.waitForSleep(number: 4)
        #expect(transport.requests.count == 4)

        store.settings.isEnabled = false
        clock.advance(by: 7_200)
        await store.refresh()
        #expect(transport.requests.count == 4)
        store.settings.isEnabled = true
        await clock.waitForSleep(number: 5)
        #expect(transport.requests.count == 5)
        store.settings.isEnabled = false
    }

    @Test func keepsConfirmedResetsUntilTheirExpiryWhenRefreshFails() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let transport = environment.transport
        let service = CodexResetService(session: transport.session, endpoint: transport.endpoint)
        let store = CodexResetStore(fetchStatus: service.fetch, defaults: environment.defaults)
        let announced = Date(timeIntervalSince1970: 0)
        transport.respond(with: Data("""
            {"data":{
                "latest_reset":{"reset_type":"banked","announced_at":"1970-01-01T00:00:00Z"},
                "scheduled_reset":null,"active_watch":null
            }}
            """.utf8))
        await store.refresh()
        transport.fail()
        await store.refresh()

        #expect(store.refreshFailed)
        #expect(store.reminder(at: announced.addingTimeInterval(60)) == .executed(.banked, announced))
        #expect(store.reminder(at: announced.addingTimeInterval(86_400)) == nil)
        store.settings.retentionHours = nil
        #expect(store.reminder(at: announced.addingTimeInterval(86_400)) == .executed(.banked, announced))
    }

    @Test func clearsStaleAnnouncementsOnFailureAndRecoversWithTheNextResponse() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let transport = environment.transport
        let service = CodexResetService(session: transport.session, endpoint: transport.endpoint)
        let store = CodexResetStore(fetchStatus: service.fetch, defaults: environment.defaults)
        let upcoming = Data(#"{"data":{"scheduled_reset":{"reset_type":"regular","scheduled_for":null}}}"#.utf8)
        transport.respond(with: upcoming)
        await store.refresh()
        #expect(store.reminder(at: .now) == .scheduled(.regular, nil))

        transport.respond(with: upcoming, statusCode: 503)
        await store.refresh()
        #expect(store.refreshFailed)
        #expect(store.reminder(at: .now) == nil)
        transport.respond(with: Data("invalid".utf8))
        await store.refresh()
        #expect(store.refreshFailed)

        transport.respond(with: Data(#"{"data":{"latest_reset":null,"scheduled_reset":null,"active_watch":null}}"#.utf8))
        await store.refresh()
        #expect(!store.refreshFailed)
        #expect(store.reminder(at: .now) == nil)
    }
}
