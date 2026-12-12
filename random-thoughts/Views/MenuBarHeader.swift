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
                        .help("在 Codex Resets 查看重置公告")
                    }
                }
            }
        }
    }
}

private extension CodexResetStore.Reminder {
    var title: String {
        switch self {
        case let .scheduled(type, date):
            let action = type == .regular ? "重置" : "发放备用额度"
            if let date {
                return "Codex 预计 \(timestamp(date)) \(action)"
            }
            return "Codex 已安排\(action)"
        case let .awaitingConfirmation(type):
            return type == .regular ? "Codex 重置待确认" : "Codex 备用额度待确认"
        case let .executed(type, date):
            let result = type == .regular ? "已重置" : "备用额度已发放"
            return "Codex \(result) · \(timestamp(date))"
        case let .prediction(percent):
            if let percent {
                return "Codex 重置 · AI 预测 \(percent)%"
            }
            return "Codex 或将重置 · AI 预测"
        }
    }

    private func timestamp(_ date: Date) -> String {
        date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
    }
}
