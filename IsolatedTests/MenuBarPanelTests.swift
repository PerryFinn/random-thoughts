import AppKit
import Observation
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct MenuBarPanelTests {
    @Test func resetReminderFitsInTheTitleRowAndLinksToTheChineseSource() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let announcedAt = Date.now.addingTimeInterval(-3_600)
        let status = CodexResetStatus(
            latestReset: .init(resetType: .regular, announcedAt: announcedAt),
            scheduledReset: .init(resetType: .banked, scheduledFor: nil), activeWatch: nil
        )
        let store = CodexResetStore(fetchStatus: { status }, defaults: environment.defaults)
        var destination: URL?
        let host = NSHostingView(
            rootView: MenuBarHeader(resetStore: store)
                .frame(width: 540)
                .environment(\.accessibilityEnabled, true)
                .environment(\.openURL, OpenURLAction { url in
                    destination = url
                    return .handled
                })
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        func links() -> [AnyObject] {
            (host.accessibilityChildren() ?? []).compactMap { child in
                let role: (() -> NSAccessibility.Role?)? = (child as AnyObject).accessibilityRole
                return role?() == .link ? child as AnyObject : nil
            }
        }
        #expect(links().isEmpty)
        await store.refresh()
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == size)
        #expect(links().first?.accessibilityLabel() == "Codex 已安排发放备用额度")

        store.settings.showsScheduledResets = false
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == size)
        let header = NSHostingView(rootView: MenuBarHeader(resetStore: store))
        #expect(header.fittingSize.width <= size.width)
        let link = try #require(links().first)
        let timestamp = announcedAt.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
        #expect(link.accessibilityLabel() == "Codex 已重置于 \(timestamp)")

        let linkFrame = window.convertFromScreen(link.accessibilityFrame())
        func hoverArea(in view: NSView) -> NSTrackingArea? {
            for area in view.trackingAreas where area.options.contains([.activeAlways, .mouseEnteredAndExited]) {
                let rect = area.options.contains(.inVisibleRect) ? view.visibleRect : area.rect
                if view.convert(rect, to: nil) == linkFrame { return area }
            }
            return view.subviews.lazy.compactMap { hoverArea(in: $0) }.first
        }
        let area = try #require(hoverArea(in: host))
        let receiver = try #require(area.owner as? NSView)
        let center = NSPoint(x: linkFrame.midX, y: linkFrame.midY)
        let button = try #require(host.hitTest(center) as? NSButton)
        button.performClick(nil)
        #expect(destination?.absoluteString == "https://codex-resets.com/zh-CN")
        destination = nil
        let initialCursor = NSCursor.current
        defer { initialCursor.set() }
        func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try #require(NSEvent.enterExitEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, trackingNumber: 0, userData: nil
            ))
        }
        NSCursor.arrow.set()
        receiver.mouseEntered(with: try event(.mouseEntered, at: center))
        #expect(NSCursor.current == .pointingHand)
        receiver.mouseExited(with: try event(.mouseExited, at: .zero))
        #expect(NSCursor.current == .arrow)

        let press: (() -> Bool)? = link.accessibilityPerformPress
        _ = press?()
        #expect(destination?.absoluteString == "https://codex-resets.com/zh-CN")
        receiver.mouseEntered(with: try event(.mouseEntered, at: center))
        store.settings.isEnabled = false
        host.layoutSubtreeIfNeeded()
        #expect(NSCursor.current == .arrow)
        #expect(hoverArea(in: host) == nil)
        #expect(links().isEmpty)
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
