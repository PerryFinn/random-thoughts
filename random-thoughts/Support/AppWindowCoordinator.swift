import AppKit
import SwiftUI

@MainActor
final class AppWindowCoordinator: NSObject, NSWindowDelegate {
    private let makeSettingsView: @MainActor (SettingsView.Selection) -> SettingsView
    private let present: @MainActor (NSWindow) -> Void
    private let settingsSelection = SettingsView.Selection()
    private var settingsWindow: NSWindow?
    var onClose: ((SettingsRoute) -> Void)?

    init(
        initialRoute: SettingsRoute = .intelligence,
        present: @escaping @MainActor (NSWindow) -> Void = AppWindowCoordinator.presentOnActiveDisplay,
        makeSettingsView: @escaping @MainActor (SettingsView.Selection) -> SettingsView
    ) {
        self.present = present
        self.makeSettingsView = makeSettingsView
        settingsSelection.route = initialRoute
    }

    var isSettingsKeyWindow: Bool {
        settingsWindow?.isKeyWindow == true
    }

    func showSettings() {
        if let settingsWindow {
            present(settingsWindow)
            return
        }

        let size = SettingsView.defaultWindowSize
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: SettingsView.windowStyleMask,
            backing: .buffered,
            defer: false
        )
        window.title = "设置"
        window.identifier = NSUserInterfaceItemIdentifier("settings")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = .fullScreenNone
        window.contentView = NSHostingView(rootView: makeSettingsView(settingsSelection))
        window.setContentSize(size)
        window.delegate = self
        settingsWindow = window
        present(window)
    }

    func reopenSettingsIfOpen() {
        if let settingsWindow {
            present(settingsWindow)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        settingsWindow = nil
        NSApplication.shared.setActivationPolicy(.accessory)
        onClose?(settingsSelection.route)
    }

    private static func presentOnActiveDisplay(_ window: NSWindow) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        centerOnActiveDisplay(window)
        app.unhide(nil)
        app.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private static func centerOnActiveDisplay(_ window: NSWindow) {
        guard let screen = NSApplication.shared.keyWindow?.screen
                ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else {
            window.center()
            return
        }
        let visible = screen.visibleFrame
        window.setFrameOrigin(NSPoint(
            x: visible.midX - window.frame.width / 2,
            y: visible.midY - window.frame.height / 2
        ))
    }
}
