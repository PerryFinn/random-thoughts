import AppKit
import SwiftUI

@MainActor
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    private let store: IntelligenceStore
    private let resetStore: CodexResetStore
    private let proximityStore: ProximityLockStore
    private let windowCoordinator: AppWindowCoordinator
    private var menuCommands: AppMenuCommands?
    private var menuBarStatusItem: MenuBarStatusItem?

    override init() {
        let store = IntelligenceStore(
            fetchOverview: IntelligenceService(session: .shared).fetch,
            defaults: .standard,
            now: { Date() },
            sleep: { try await Task.sleep(for: .seconds($0)) }
        )
        let resetStore = CodexResetStore(
            fetchStatus: { try await CodexResetService(session: .shared).fetch() }, defaults: .standard
        )
        let proximityStore = ProximityLockStore()
        self.store = store
        self.resetStore = resetStore
        self.proximityStore = proximityStore
        windowCoordinator = AppWindowCoordinator { selection in
            SettingsView(
                selection: selection,
                intelligenceContent: AnyView(IntelligenceSettingsView(store: store)),
                codexResetContent: AnyView(CodexResetSettingsView(store: resetStore)),
                proximityContent: AnyView(ProximitySettingsView(store: proximityStore))
            )
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let app = NSApplication.shared
        let commands = AppMenuCommands(
            showSettings: windowCoordinator.showSettings,
            isSettingsKeyWindow: { [windowCoordinator] in windowCoordinator.isSettingsKeyWindow }
        )
        menuCommands = commands
        let menu = commands.makeMainMenu()
        app.mainMenu = menu
        app.windowsMenu = menu.items.last?.submenu
        app.setActivationPolicy(.accessory)
        menuBarStatusItem = MenuBarStatusItem(
            store: store,
            resetStore: resetStore,
            proximityStore: proximityStore,
            showSettings: windowCoordinator.showSettings
        )
        store.startUpdating()
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            resetStore.startUpdating()
            proximityStore.start()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowCoordinator.reopenSettingsIfOpen()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
