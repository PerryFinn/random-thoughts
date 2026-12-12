import AppKit
import Observation
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct MenuBarPanelTests {
    @Test func resetReminderFitsInTheTitleRowAsStaticText() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let announcedAt = Date.now.addingTimeInterval(-3_600)
        let status = CodexResetStatus(
            latestReset: .init(resetType: .regular, announcedAt: announcedAt),
            scheduledReset: .init(resetType: .banked, scheduledFor: nil), activeWatch: nil
        )
        let store = CodexResetStore(fetchStatus: { status }, defaults: environment.defaults)
        let host = NSHostingView(
            rootView: MenuBarHeader(resetStore: store)
                .frame(width: 540)
                .environment(\.accessibilityEnabled, true)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        func reminderText() -> String? {
            for child in host.accessibilityChildren() ?? [] {
                let element = child as AnyObject
                let value: (() -> Any?)? = element.accessibilityValue
                let label: (() -> String?)? = element.accessibilityLabel
                guard let text = (value?() as? String) ?? label?(), text.hasPrefix("Codex") else { continue }
                let role: (() -> NSAccessibility.Role?)? = element.accessibilityRole
                #expect(role?() == .staticText)
                let frame = window.convertFromScreen(element.accessibilityFrame())
                #expect(!(host.hitTest(NSPoint(x: frame.midX, y: frame.midY)) is NSButton))
                return text
            }
            return nil
        }
        #expect(reminderText() == nil)
        await store.refresh()
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == size)
        #expect(reminderText() == "Codex 已安排发放备用额度")

        store.settings.showsScheduledResets = false
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == size)
        let header = NSHostingView(rootView: MenuBarHeader(resetStore: store))
        #expect(header.fittingSize.width <= size.width)
        let timestamp = announcedAt.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
        #expect(reminderText() == "Codex 已重置于 \(timestamp)")

        store.settings.isEnabled = false
        host.layoutSubtreeIfNeeded()
        #expect(reminderText() == nil)
        #expect(host.fittingSize == size)
    }

    @Test func retryRefreshesWithoutOpeningSettingsAndCannotBePressedWhileLoading() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let clock = environment.clock
        let service = IntelligenceService(session: environment.transport.session, endpoint: environment.transport.endpoint)
        let store = IntelligenceStore(
            fetchOverview: {
                try await clock.sleep(for: 1)
                return try await service.fetch()
            },
            defaults: environment.defaults, now: { clock.now }, sleep: { _ in throw CancellationError() }
        )
        environment.transport.fail()
        let initial = Task { await store.refresh() }
        await clock.waitForSleep(number: 1)
        clock.advance(by: 1)
        await initial.value

        let host = NSHostingView(
            rootView: MenuBarModelStatusView(store: store, openSettings: { Issue.record("重试不应打开设置") })
                .frame(width: 540)
                .environment(\.accessibilityEnabled, true)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize

        func element(_ text: String) -> AnyObject? {
            host.accessibilityChildren()?.first { child in
                let value: (() -> Any?)? = (child as AnyObject).accessibilityValue
                let label: (() -> String?)? = (child as AnyObject).accessibilityLabel
                return value?() as? String == text || label?() == text
            } as AnyObject?
        }

        func retry(request: Int) async throws {
            let button = try #require(element("重试"))
            let press: (() -> Bool)? = button.accessibilityPerformPress
            try #require(press?() == true)
            await clock.waitForSleep(number: request)
            host.layoutSubtreeIfNeeded()
            #expect(element("正在获取模型数据…") != nil)
            #expect(element("重试") == nil)
            #expect(element("无法获取模型数据") == nil)
            #expect(host.fittingSize == size)

            await withCheckedContinuation { completed in
                withObservationTracking { _ = store.isRefreshing } onChange: { completed.resume() }
                clock.advance(by: 1)
            }
            #expect(!store.isRefreshing)
            #expect(environment.transport.requests.count == request)
            host.layoutSubtreeIfNeeded()
        }

        try await retry(request: 2)
        #expect(element("无法获取模型数据") != nil)
        environment.transport.respond(with: SyntheticTransport.overview)
        try await retry(request: 3)
        #expect(store.errorMessage == nil)
        #expect(store.selectedPoints.count == 1)
    }
}
