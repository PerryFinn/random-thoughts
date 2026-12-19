import AppKit
import SwiftUI

@MainActor
final class MenuBarWindow: NSPanel {
    var dismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    static func frame(for size: NSSize, anchor: NSRect, visible: NSRect) -> NSRect {
        let bounds = visible.insetBy(dx: 6, dy: 6)
        let top = min(bounds.maxY, anchor.minY - 6)
        let width = min(size.width, bounds.width)
        let height = min(size.height, max(0, top - bounds.minY))
        let left = min(max(bounds.minX, anchor.midX - width / 2), bounds.maxX - width)
        return NSRect(x: left, y: top - height, width: width, height: height)
    }

    func install(_ content: some View, anchor: NSRect, visible: NSRect) {
        let root = content
            .fixedSize()
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
                guard let self, self.isVisible, let host = self.contentView else { return }
                let frame = Self.frame(for: size, anchor: anchor, visible: visible)
                // Resizing here would lay out the hosting view again during SwiftUI's layout pass.
                DispatchQueue.main.async { [weak self, weak host] in
                    guard let self, let host, self.contentView === host,
                          self.isVisible, self.frame != frame else { return }
                    self.setFrame(frame, display: false)
                }
            }
        let host = NSHostingView(rootView: root)
        let size = host.fittingSize
        host.sizingOptions = []
        setFrame(Self.frame(for: size, anchor: anchor, visible: visible), display: false)
        contentView = host
    }

    func hidePanel() {
        orderOut(nil)
        contentView = nil
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { dismiss?() }
    }

    override func cancelOperation(_ sender: Any?) {
        dismiss?()
    }
}
