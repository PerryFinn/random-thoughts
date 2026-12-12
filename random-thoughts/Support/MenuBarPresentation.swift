import AppKit
import Observation

@MainActor
@Observable
final class MenuBarPresentation: NSObject {
    var isPresented = false

    func attach(to item: NSStatusItem) {
        if #available(macOS 27.0, *) {
            item.expandedInterfaceDelegate = self
        } else {
            item.target = self
            item.action = #selector(togglePanel)
        }
    }

    @objc private func togglePanel() {
        isPresented.toggle()
    }
}

@available(macOS 27.0, *)
extension MenuBarPresentation: NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        isPresented = true
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        isPresented = false
    }
}
