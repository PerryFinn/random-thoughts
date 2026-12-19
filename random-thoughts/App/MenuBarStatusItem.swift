import AppKit
import Observation

@MainActor
final class MenuBarStatusItem {
    private let item: NSStatusItem
    private let presentation = MenuBarPresentation()
    private lazy var panel = MenuBarWindow()
    private let proximityStore: ProximityLockStore
    private var iconShowsSignal: Bool?

    init(
        store: IntelligenceStore,
        resetStore: CodexResetStore,
        proximityStore: ProximityLockStore,
        showSettings: @escaping () -> Void
    ) {
        self.proximityStore = proximityStore
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.behavior = .terminationOnRemoval
        updateIcon()
        presentation.attach(to: item)
        presentation.onChange = { [weak self] isPresented in
            guard let self else { return }
            guard isPresented else {
                self.panel.hidePanel()
                return
            }
            let button = self.item.button
            let pointer = NSEvent.mouseLocation
            guard let screen = button?.window?.screen
                    ?? NSScreen.screens.first(where: { $0.frame.contains(pointer) })
                    ?? NSScreen.main else {
                self.presentation.isPresented = false
                return
            }
            let visible = screen.visibleFrame
            let anchor: NSRect
            if let button, let window = button.window, window.screen != nil {
                anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            } else {
                // The system-hosted menu bar can leave an offscreen button window.
                anchor = NSRect(x: pointer.x, y: visible.maxY, width: 0, height: 0)
            }
            let dismiss: () -> Void = { [weak presentation = self.presentation] in presentation?.isPresented = false }
            self.panel.dismiss = dismiss
            let content = MenuBarPanel(
                store: store,
                showSettings: {
                    AppMenuCommands.openSettingsFromMenuBarPanel(dismissPanel: dismiss, showSettings: showSettings)
                },
                resetStore: resetStore, proximityStore: proximityStore,
                maximumCardHeight: max(80, visible.height - 164)
            )
            self.panel.install(content, anchor: anchor, visible: visible)
            self.panel.makeKeyAndOrderFront(nil)
        }
    }

    private func updateIcon() {
        let hasSignal = withObservationTracking {
            proximityStore.latestRSSI != nil
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.updateIcon() }
        }
        guard hasSignal != iconShowsSignal else { return }
        iconShowsSignal = hasSignal
        let symbol = hasSignal ? "brain.head.profile.fill" : "brain.head.profile"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "随想")
    }
}
