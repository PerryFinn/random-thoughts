import AppKit
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct IntelligenceRefreshLayoutTests {
    @Test func firstLoadAndRetryHideOldErrorsAndKeepTheRefreshButtonInPlace() async throws {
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
        let size = NSSize(width: 640, height: 520)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: SettingsView.windowStyleMask, backing: .buffered, defer: true
        )
        let host = NSHostingView(
            rootView: IntelligenceSettingsView(store: store).environment(\.accessibilityEnabled, true)
        )
        window.contentView = host
        defer { window.contentView = nil }
        window.setContentSize(size)
        host.superview?.layoutSubtreeIfNeeded()

        func element(_ text: String) -> AnyObject? {
            host.accessibilityChildren()?.first { child in
                let value: (() -> Any?)? = (child as AnyObject).accessibilityValue
                let label: (() -> String?)? = (child as AnyObject).accessibilityLabel
                return value?() as? String == text || label?() == text
            } as AnyObject?
        }

        let refreshButton = try #require(element("刷新模型列表"))
        let frame: NSRect = refreshButton.accessibilityFrame()

        func refresh(_ attempt: Int) async throws {
            let task = Task { await store.refresh() }
            await clock.waitForSleep(number: attempt)
            host.layoutSubtreeIfNeeded()
            let loading = try #require(element("正在刷新列表"))
            #expect(loading.accessibilityFrame() == frame)
            #expect(!loading.isAccessibilityEnabled())
            #expect(element("正在从 ModelDial 获取数据…") != nil)
            #expect(element("重试") == nil)
            #expect(element("暂无评测数据") == nil)
            if let error = store.errorMessage {
                #expect(element(error) == nil)
            }

            clock.advance(by: 1)
            await task.value
            host.layoutSubtreeIfNeeded()
        }

        environment.transport.fail()
        try await refresh(1)
        #expect(element("重试") != nil)

        let empty = #"{"snapshot":{"batch_id":"empty","published_at":"2026-12-01T00:00:00Z","entries":[]}}"#
        environment.transport.respond(with: Data(empty.utf8))
        try await refresh(2)
        #expect(element("暂无评测数据") != nil)
        #expect(element("重试") == nil)
        #expect(host.bounds.size == size)
    }
}
