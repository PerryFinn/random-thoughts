import AppKit
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct SettingsProcessTests {
    @Test func settingsCopyEditsOnlyThroughTheMainStore() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let main = environment.makeIntelligenceStore()
        await main.refresh()
        let original = main.selectedPointIDs
        var requests: [SettingsRequest] = []
        let copy = IntelligenceStore(settingsCopy: main.settingsSnapshot) { requests.append($0) }
        #expect(copy.points == main.points)
        #expect(copy.selectedPointIDs == original)
        copy.clearSelection()
        #expect(main.selectedPointIDs == original)
        #expect(environment.makeIntelligenceStore().selectedPointIDs == original)
        guard case let .selection(ids) = requests.last else {
            Issue.record("Missing selection edit")
            return
        }
        main.replaceSelection(ids)
        #expect(environment.makeIntelligenceStore().selectedPointIDs.isEmpty)
        copy.receive(main.settingsSnapshot)
        #expect(requests.count == 1)
        await copy.refresh()
        guard case .refresh = requests.last else {
            Issue.record("Retry must reach the main process")
            return
        }
        #expect(environment.transport.requests.count == 1)
    }

    @Test func settingsChannelDeliversLargeAndConsecutiveUpdatesInOrder() async throws {
        let forward = Pipe()
        let backward = Pipe()
        let sender = SettingsChannel<SettingsUpdate, SettingsRequest>(
            input: backward.fileHandleForReading, output: forward.fileHandleForWriting
        )
        let receiver = SettingsChannel<SettingsRequest, SettingsUpdate>(
            input: forward.fileHandleForReading, output: backward.fileHandleForWriting
        )
        defer {
            sender.stop()
            receiver.stop()
        }
        let alias = String(repeating: "设备\n", count: 20_000)
        var names: [String] = []
        var closedOn: SettingsRoute?
        var disconnects = 0
        receiver.start { request in
            if case let .proximity(.rename(name)) = request { names.append(name) }
            if case let .closing(route) = request { closedOn = route }
        } disconnected: {
            disconnects += 1
        }
        sender.send(.proximity(.rename(alias)))
        sender.send(.proximity(.rename("最后一条")))
        sender.send(.closing(.proximityUnlock))
        sender.stop()
        for _ in 0..<100 where disconnects == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(names == [alias, "最后一条"])
        #expect(closedOn == .proximityUnlock)
        #expect(disconnects == 1)
    }

    @Test func settingsReopensOnLastRouteAndReportsChangesOnClose() throws {
        _ = NSApplication.shared
        var window: NSWindow?
        var routeOnClose: SettingsRoute?
        var editor: SettingsView.Selection?
        let coordinator = AppWindowCoordinator(initialRoute: .codexReset, present: { window = $0 }) { selection in
            editor = selection
            return SettingsView(
                selection: selection, intelligenceContent: AnyView(EmptyView()),
                codexResetContent: AnyView(EmptyView()), proximityContent: AnyView(EmptyView())
            )
        }
        coordinator.onClose = { routeOnClose = $0 }
        coordinator.showSettings()
        let original = try #require(window)
        defer { original.contentView = nil }
        #expect(editor?.route == .codexReset)
        editor?.route = .proximityUnlock
        coordinator.showSettings()
        #expect(window === original)
        coordinator.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: original))
        #expect(routeOnClose == .proximityUnlock)
        window = nil
        coordinator.reopenSettingsIfOpen()
        #expect(window == nil)
    }

    @Test func quitIsFlushedBeforeExitButNeverSentOnWindowClose() throws {
        for closingOnly in [true, false] {
            let input = Pipe()
            let output = Pipe()
            let channel = SettingsChannel<SettingsUpdate, SettingsRequest>(
                input: input.fileHandleForReading, output: output.fileHandleForWriting
            )
            if closingOnly { channel.stop() }
            channel.sendBeforeExit(.quit)
            channel.stop()
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            if closingOnly {
                #expect(data.isEmpty)
            } else if case .quit = try JSONDecoder().decode(SettingsRequest.self, from: data) {
                continue
            } else {
                Issue.record("Unexpected last request")
            }
        }
    }

    @Test func panelDropsItsViewTreeWhenDismissed() throws {
        _ = NSApplication.shared
        let panel = MenuBarWindow()
        panel.install(
            Text("测试").frame(width: 568, height: 352),
            anchor: NSRect(x: 450, y: 900, width: 24, height: 24),
            visible: NSRect(x: 0, y: 0, width: 1200, height: 900)
        )
        #expect(!panel.isVisible)
        #expect(panel.frame.size == NSSize(width: 568, height: 352))
        #expect(panel.animationBehavior == .none)
        #expect(panel.contentView != nil)
        panel.hidePanel()
        #expect(panel.contentView == nil)
    }
}
