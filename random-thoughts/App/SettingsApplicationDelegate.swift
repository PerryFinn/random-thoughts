import AppKit
import SwiftUI

/// Runs in a short-lived process. No service or status item is created here.
@MainActor
final class SettingsApplicationDelegate: NSObject, NSApplicationDelegate {
    private let channel = SettingsChannel<SettingsUpdate, SettingsRequest>(
        input: .standardInput, output: .standardOutput
    )
    private var coordinator: AppWindowCoordinator?
    private var menuCommands: AppMenuCommands?
    private var models: IntelligenceStore?
    private let editor = SettingsEditor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        channel.start { [weak self] in self?.handle($0) } disconnected: { [weak self] in
            self?.coordinator?.onClose = nil
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator?.reopenSettingsIfOpen()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Only Cmd-Q or Quit from the Dock leaves the channel open at termination.
        channel.sendBeforeExit(.quit)
    }

    private func handle(_ update: SettingsUpdate) {
        switch update {
        case let .open(route, snapshot, reminders):
            let models = IntelligenceStore(settingsCopy: snapshot, send: channel.send)
            self.models = models
            editor.reminders = reminders
            let coordinator = AppWindowCoordinator(initialRoute: route) { [editor, channel] selection in
                SettingsView(
                    selection: selection,
                    intelligenceContent: AnyView(IntelligenceSettingsView(store: models)),
                    codexResetContent: AnyView(CodexResetSettingsView(
                        settings: Binding(get: { editor.reminders }, set: {
                            editor.reminders = $0
                            channel.send(.reminders($0))
                        }),
                        refreshFailed: { editor.refreshFailed }
                    )),
                    proximityContent: AnyView(ProximityEditor(editor: editor, send: channel.send))
                )
            }
            self.coordinator = coordinator
            coordinator.onClose = { [channel] in channel.send(.closing($0)) }
            let commands = AppMenuCommands(
                showSettings: coordinator.reopenSettingsIfOpen,
                isSettingsKeyWindow: { coordinator.isSettingsKeyWindow }
            )
            menuCommands = commands
            let menu = commands.makeMainMenu()
            NSApp.mainMenu = menu
            NSApp.windowsMenu = menu.items.last?.submenu
            coordinator.showSettings()
        case .bringToFront:
            coordinator?.reopenSettingsIfOpen()
        case .models(let snapshot):
            models?.receive(snapshot)
        case .reminderRefreshFailed(let failed):
            editor.refreshFailed = failed
        case .proximity(let snapshot):
            editor.proximity = snapshot
        }
    }
}

@Observable
private final class SettingsEditor {
    var reminders = CodexResetStore.Settings()
    var refreshFailed = false
    var proximity: ProximitySettingsSnapshot?
}

private struct ProximityEditor: View {
    let editor: SettingsEditor
    let send: (SettingsRequest) -> Void

    var body: some View {
        ZStack {
            if let state = editor.proximity {
                ProximitySettingsView(store: state) { send(.proximity($0)) }
            } else {
                ProgressView()
            }
        }
        .onAppear { send(.proximityVisible(true)) }
        .onDisappear {
            send(.proximityVisible(false))
            editor.proximity = nil
        }
    }
}
