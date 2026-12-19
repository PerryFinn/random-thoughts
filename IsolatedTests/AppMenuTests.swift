import AppKit
import Testing
@testable import random_thoughts

@MainActor
struct AppMenuTests {
    @Test func panelStaysBelowItsAnchorWhenSwitchingBetweenOverviewAndDetails() {
        let visible = NSRect(x: -1440, y: 40, width: 1440, height: 860)
        let anchor = NSRect(x: -70, y: 900, width: 28, height: 28)
        let overview = MenuBarWindow.frame(for: NSSize(width: 568, height: 716), anchor: anchor, visible: visible)
        let detail = MenuBarWindow.frame(for: NSSize(width: 568, height: 352), anchor: anchor, visible: visible)
        #expect(visible.contains(overview))
        #expect(overview.maxY < anchor.minY)
        #expect(overview.maxY == detail.maxY)
        #expect(overview.midX == detail.midX)
        #expect(detail.height == 352)
    }

    @Test func compactScreenLimitsPanelSizeAndKeepsLeftEdgeVisible() {
        let visible = NSRect(x: 0, y: 80, width: 1024, height: 640)
        let frame = MenuBarWindow.frame(
            for: NSSize(width: 568, height: 716),
            anchor: NSRect(x: 8, y: 720, width: 24, height: 24),
            visible: visible
        )
        #expect(visible.contains(frame))
        #expect(frame.width == 568)
        #expect(frame.height > 600)
    }

    @Test func windowFollowsPresentationOncePerChange() {
        let presentation = MenuBarPresentation { _ in nil }
        var events: [Bool] = []
        presentation.onChange = { events.append($0) }
        presentation.isPresented = true
        presentation.isPresented = true
        presentation.isPresented = false
        #expect(events == [true, false])
    }

    @Test func menuOffersSettingsAndQuitAndClosesOnlyTheKeySettingsWindow() throws {
        var didShowSettings = false
        var settingsIsKey = true
        let commands = AppMenuCommands(
            showSettings: { didShowSettings = true },
            isSettingsKeyWindow: { settingsIsKey }
        )
        let menu = commands.makeMainMenu()
        let application = try #require(menu.item(withTitle: "随想")?.submenu)
        let window = try #require(menu.item(withTitle: "窗口")?.submenu)
        #expect(application.items.map(\.keyEquivalent).filter { !$0.isEmpty }.sorted() == [",", "h", "h", "q"])
        #expect(window.items.map(\.keyEquivalent) == ["w"])

        let items = application.items + window.items
        for key in [",", "w", "q"] {
            let item = try #require(items.first { $0.keyEquivalent == key })
            #expect(item.keyEquivalentModifierMask == .command)
            #expect(item.target === commands)
        }
        let close = try #require(items.first { $0.keyEquivalent == "w" })
        #expect(commands.validateMenuItem(close))

        settingsIsKey = false
        #expect(!commands.validateMenuItem(close))

        let settingsIndex = try #require(application.items.firstIndex { $0.keyEquivalent == "," })
        // The hostless runner needs an AppKit application for menu action dispatch.
        _ = NSApplication.shared
        application.performActionForItem(at: settingsIndex)
        #expect(didShowSettings)
    }

    @Test
    @available(macOS 27.0, *)
    func menuBarPanelClosesWhenTheSystemEndsTrackingAndCanReopen() throws {
        let item = NSStatusItem()
        let presentation = MenuBarPresentation { _ in nil }
        presentation.attach(to: item)
        let delegate = try #require(item.expandedInterfaceDelegate)

        #expect(!presentation.isPresented)
        delegate.statusItem(item, didBegin: NSStatusItemExpandedInterfaceSession())
        #expect(presentation.isPresented)
        delegate.statusItemDidEndExpandedInterfaceSession(item, animated: false)
        #expect(!presentation.isPresented)
        delegate.statusItem(item, didBegin: NSStatusItemExpandedInterfaceSession())
        #expect(presentation.isPresented)
        delegate.statusItemDidEndExpandedInterfaceSession(item, animated: true)
        #expect(!presentation.isPresented)
    }

    @Test func outsideClickDismissesPanelWithoutWaitingForMenuBarDeselection() throws {
        var outsideClick: (@MainActor () -> Void)?
        let presentation = MenuBarPresentation { dismiss in
            outsideClick = dismiss
            return { outsideClick = nil }
        }

        #expect(outsideClick == nil)
        presentation.isPresented = true
        let click = try #require(outsideClick)
        click()
        #expect(!presentation.isPresented)
        #expect(outsideClick == nil)

        presentation.isPresented = true
        #expect(outsideClick != nil)
        presentation.isPresented = false
        #expect(outsideClick == nil)
    }

    @Test func openingSettingsFromMenuBarPanelDismissesThePanelFirst() {
        var panelIsVisible = true
        var panelWasVisibleWhenSettingsOpened: Bool?

        AppMenuCommands.openSettingsFromMenuBarPanel(
            dismissPanel: { panelIsVisible = false },
            showSettings: { panelWasVisibleWhenSettingsOpened = panelIsVisible }
        )

        #expect(panelWasVisibleWhenSettingsOpened == false)
    }

    @Test func settingsOffersCodexResetRemindersBetweenModelMonitoringAndBluetoothUnlock() {
        #expect(SettingsRoute.allCases == [.intelligence, .codexReset, .proximityUnlock])
        #expect(SettingsRoute.allCases.map(\.title) == ["模型监控", "Codex Reset 提醒", "蓝牙解锁"])
        #expect(SettingsView.Selection().route == .intelligence)
    }
}
