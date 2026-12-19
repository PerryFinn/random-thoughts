import AppKit

@MainActor
final class MenuBarPresentation: NSObject {
    typealias MonitorOutsideClicks = @MainActor (@escaping @MainActor () -> Void) -> (() -> Void)?

    private let monitorOutsideClicks: MonitorOutsideClicks
    private var stopMonitoring: (() -> Void)?
    private weak var item: NSStatusItem?
    var onChange: ((Bool) -> Void)?

    var isPresented = false {
        didSet {
            guard isPresented != oldValue else { return }
            if isPresented {
                // A click in another app may leave the status item selected.
                stopMonitoring = monitorOutsideClicks { [weak self] in
                    self?.isPresented = false
                }
            } else {
                stopMonitoring?()
                stopMonitoring = nil
                if #available(macOS 27.0, *) {
                    item?.expandedInterfaceSession?.cancel()
                }
            }
            onChange?(isPresented)
        }
    }

    init(monitorOutsideClicks: @escaping MonitorOutsideClicks = MenuBarPresentation.observeOutsideClicks) {
        self.monitorOutsideClicks = monitorOutsideClicks
    }

    isolated deinit {
        stopMonitoring?()
    }

    private static func observeOutsideClicks(_ dismiss: @escaping @MainActor () -> Void) -> (() -> Void)? {
        guard let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { _ in dismiss() }
        ) else { return nil }
        return { NSEvent.removeMonitor(monitor) }
    }

    func attach(to item: NSStatusItem) {
        self.item = item
        if #available(macOS 27.0, *) {
            item.expandedInterfaceDelegate = self
        } else {
            item.button?.target = self
            item.button?.action = #selector(togglePanel)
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
