import AppKit
import Observation

@MainActor
final class SettingsProcessController {
    static let argument = "--settings"
    private typealias Channel = SettingsChannel<SettingsRequest, SettingsUpdate>

    private let store: IntelligenceStore
    private let resetStore: CodexResetStore
    private let proximityStore: ProximityLockStore
    private var process: Process?
    private var channel: Channel?
    private var route: SettingsRoute = .intelligence
    private var modelUpdates: Task<Void, Never>?
    private var reminderUpdates: Task<Void, Never>?
    private var proximityUpdates: Task<Void, Never>?

    init(store: IntelligenceStore, resetStore: CodexResetStore, proximityStore: ProximityLockStore) {
        self.store = store
        self.resetStore = resetStore
        self.proximityStore = proximityStore
    }

    func showSettings() {
        if channel != nil {
            reopenSettingsIfOpen()
            return
        }
        guard let executable = Bundle.main.executableURL else { return }
        let requests = Pipe()
        let updates = Pipe()
        let child = Process()
        child.executableURL = executable
        child.arguments = [Self.argument]
        child.standardInput = updates
        child.standardOutput = requests
        do {
            try child.run()
        } catch {
            NSApp.presentError(error)
            return
        }
        process = child
        yieldActivation()
        let channel = Channel(input: requests.fileHandleForReading, output: updates.fileHandleForWriting)
        self.channel = channel
        channel.start { [weak self] in self?.handle($0) } disconnected: { [weak self] in
            guard let self else { return }
            self.channel = nil
            self.process = nil
            self.modelUpdates?.cancel()
            self.reminderUpdates?.cancel()
            self.proximityUpdates?.cancel()
            self.proximityStore.endDeviceSelection()
        }
        // Send the list on refresh. The editor already knows about its own selection edits.
        modelUpdates = Task { [store, resetStore, route] in
            var opening = true
            for await _ in Observations({ store.isRefreshing }) {
                if opening {
                    channel.send(.open(route, store.settingsSnapshot, resetStore.settings))
                    opening = false
                } else {
                    channel.send(.models(store.settingsSnapshot))
                }
            }
        }
        reminderUpdates = Task { [resetStore] in
            for await failed in Observations({ resetStore.refreshFailed }) {
                channel.send(.reminderRefreshFailed(failed))
            }
        }
    }

    func reopenSettingsIfOpen() {
        yieldActivation()
        channel?.send(.bringToFront)
    }

    func close() {
        channel?.stop()
    }

    private func yieldActivation() {
        if let process, let app = NSRunningApplication(processIdentifier: process.processIdentifier) {
            NSApp.yieldActivation(to: app)
        }
    }

    private func handle(_ request: SettingsRequest) {
        switch request {
        case .selection(let ids):
            store.replaceSelection(ids)
        case .refresh:
            Task { [store] in await store.refresh() }
        case .reminders(let settings):
            resetStore.settings = settings
        case .proximityVisible(let visible):
            proximityUpdates?.cancel()
            guard visible, let channel else {
                proximityStore.endDeviceSelection()
                return
            }
            proximityStore.refreshSystemState()
            proximityUpdates = Task { [proximityStore] in
                for await snapshot in Observations({ proximityStore.settingsSnapshot }) {
                    channel.send(.proximity(snapshot))
                }
            }
        case .proximity(let action):
            proximityStore.handleSettings(action)
        case .closing(let route):
            self.route = route
            close()
        case .quit:
            NSApp.terminate(nil)
        }
    }
}
