import AppKit

@MainActor
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    private let store: IntelligenceStore
    private let resetStore: CodexResetStore
    private let proximityStore: ProximityLockStore
    private let settings: SettingsProcessController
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
        let proximityStore = ProximityLockStore(systemController: ProximitySystemController())
        self.store = store
        self.resetStore = resetStore
        self.proximityStore = proximityStore
        settings = SettingsProcessController(store: store, resetStore: resetStore, proximityStore: proximityStore)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let app = NSApplication.shared
        let commands = AppMenuCommands(
            showSettings: settings.showSettings,
            isSettingsKeyWindow: { false }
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
            showSettings: settings.showSettings
        )
        store.startUpdating()
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            resetStore.startUpdating()
            proximityStore.start()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.reopenSettingsIfOpen()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        settings.close()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
