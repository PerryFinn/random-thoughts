import AppKit
import Observation
import SwiftUI

struct SettingsView: View {
    static let windowSize = CGSize(width: 860, height: 620)
    static let windowStyleMask: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]

    @Observable
    final class Selection {
        var route: SettingsRoute = .intelligence
    }

    @Bindable var selection: Selection
    let intelligenceContent: AnyView
    let proximityContent: AnyView

    var body: some View {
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
                case .proximityUnlock:
                    proximityContent
                }
            }
            .navigationTitle(selection.route.title)
            .background { SettingsSplitWidth().frame(width: 0, height: 0) }
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .leading)
    }
}

private struct SettingsSplitWidth: NSViewRepresentable {
    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ nsView: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        private weak var splitWidth: NSLayoutConstraint?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            splitWidth?.isActive = false
            guard window != nil, let parent = superview,
                  let split = sequence(first: parent, next: \.superview)
                    .first(where: { $0 is NSSplitView }) as? NSSplitView
            else { return }

            // The SwiftUI frame alone lets AppKit grow or shrink the split during the sidebar animation.
            let width = split.widthAnchor.constraint(equalToConstant: SettingsView.windowSize.width)
            width.isActive = true
            splitWidth = width
        }
    }
}

enum SettingsRoute: CaseIterable, Hashable, Identifiable {
    case intelligence
    case proximityUnlock

    var id: Self { self }

    var title: String {
        switch self {
        case .intelligence: "模型监控"
        case .proximityUnlock: "蓝牙解锁"
        }
    }

    var systemImage: String {
        switch self {
        case .intelligence: "brain.head.profile"
        case .proximityUnlock: "lock.open.display"
        }
    }
}
