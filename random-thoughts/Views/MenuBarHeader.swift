import AppKit
import SwiftUI

struct MenuBarHeader: View {
    let resetStore: CodexResetStore?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "brain.head.profile.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.cyan, .indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("随想")
                .font(.headline)

            Spacer()

            if let resetStore, resetStore.settings.isEnabled {
                TimelineView(.explicit(resetStore.reminderChangeDates)) { _ in
                    if let reminder = resetStore.reminder(at: .now) {
                        Link(destination: CodexResetService.source) {
                            Text(reminder.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(.tint.opacity(0.1), in: Capsule())
                        }
                        .pointerStyle(.link)
                        .overlay { ResetLinkCursor() }
                        .help("在 Codex Resets 查看重置公告")
                    }
                }
            }
        }
    }
}

// A menu bar popover can receive mouse events without becoming the key window.
private struct ResetLinkCursor: NSViewRepresentable {
    func makeNSView(context: Context) -> CursorView {
        let view = CursorView()
        view.clipsToBounds = true
        view.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
            owner: view, userInfo: nil
        ))
        return view
    }

    func updateNSView(_ nsView: CursorView, context: Context) {}

    final class CursorView: NSView {
        private var isHovered = false {
            didSet { (isHovered ? NSCursor.pointingHand : .arrow).set() }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { isHovered = true }
        override func mouseExited(with event: NSEvent) { isHovered = false }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil && isHovered { isHovered = false }
        }
    }
}

private extension CodexResetStore.Reminder {
    var title: String {
        switch self {
        case let .scheduled(.regular, date):
            date.map { "Codex 预计 \(timestamp($0)) 重置" } ?? "Codex 已安排重置"
        case let .scheduled(.banked, date):
            date.map { "Codex 预计 \(timestamp($0)) 发放备用额度" } ?? "Codex 已安排发放备用额度"
        case .awaitingConfirmation(.regular):
            "Codex 重置待确认"
        case .awaitingConfirmation(.banked):
            "Codex 备用额度待确认"
        case let .executed(.regular, date):
            "Codex 已重置 · \(timestamp(date))"
        case let .executed(.banked, date):
            "Codex 备用额度已发放 · \(timestamp(date))"
        case let .prediction(percent?):
            "Codex 重置 · AI 预测 \(percent)%"
        case .prediction(nil):
            "Codex 或将重置 · AI 预测"
        }
    }

    private func timestamp(_ date: Date) -> String {
        date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
    }
}
