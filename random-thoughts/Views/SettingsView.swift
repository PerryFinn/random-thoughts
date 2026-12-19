import AppKit
import Observation
import SwiftUI

struct SettingsView: View {
    static let defaultWindowSize = CGSize(width: 860, height: 620)
    static let minimumContentSize = CGSize(width: 720, height: 480)
    static let windowStyleMask: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView]

    @Observable
    final class Selection {
        var route: SettingsRoute = .intelligence
    }

    @Bindable var selection: Selection
    let intelligenceContent: AnyView
    let codexResetContent: AnyView
    let proximityContent: AnyView

    var body: some View {
        GeometryReader { geometry in
            NavigationSplitView {
                List(SettingsRoute.allCases, selection: $selection.route) { route in
                    Label(route.title, systemImage: route.systemImage)
                        .contentShape(Rectangle())
                        .pointerStyle(.link)
                        .tag(route)
                }
                .listStyle(.sidebar)
                .navigationSplitViewColumnWidth(min: 180, ideal: 196, max: 220)
            } detail: {
                Group {
                    switch selection.route {
                    case .intelligence:
                        intelligenceContent
                    case .codexReset:
                        codexResetContent
                    case .proximityUnlock:
                        proximityContent
                    }
                }
                .navigationTitle(selection.route.title)
                .background { SettingsSplitWidth(width: geometry.size.width).frame(width: 0, height: 0) }
            }
        }
        .frame(
            minWidth: Self.minimumContentSize.width, idealWidth: Self.defaultWindowSize.width, maxWidth: .infinity,
            minHeight: Self.minimumContentSize.height, idealHeight: Self.defaultWindowSize.height, maxHeight: .infinity,
            alignment: .leading
        )
    }
}

private struct SettingsSplitWidth: NSViewRepresentable {
    let width: CGFloat

    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ nsView: AnchorView, context: Context) { nsView.availableWidth = width }

    final class AnchorView: NSView {
        private weak var splitWidth: NSLayoutConstraint?
        var availableWidth: CGFloat = 0 {
            didSet { splitWidth?.constant = availableWidth }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            splitWidth?.isActive = false
            guard window != nil, let parent = superview,
                  let split = sequence(first: parent, next: \.superview)
                    .first(where: { $0 is NSSplitView }) as? NSSplitView
            else { return }

            // Keep the split at its container's width while AppKit animates the sidebar.
            let width = split.widthAnchor.constraint(equalToConstant: availableWidth)
            width.isActive = true
            splitWidth = width
        }
    }
}

nonisolated enum SettingsRoute: Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case intelligence
    case codexReset
    case proximityUnlock

    var id: Self { self }

    var title: String {
        switch self {
        case .intelligence: "模型监控"
        case .codexReset: "Codex Reset 提醒"
        case .proximityUnlock: "蓝牙解锁"
        }
    }

    var systemImage: String {
        switch self {
        case .intelligence: "brain.head.profile"
        case .codexReset: "arrow.clockwise.circle"
        case .proximityUnlock: "lock.open.display"
        }
    }
}
