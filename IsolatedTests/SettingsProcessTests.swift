import AppKit
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct SettingsProcessTests {
    @Test func panelDropsItsViewTreeWhenDismissed() throws {
        _ = NSApplication.shared
        let panel = MenuBarWindow()
        panel.install(
            Text("测试").frame(width: 568, height: 352),
            anchor: NSRect(x: 450, y: 900, width: 24, height: 24),
            visible: NSRect(x: 0, y: 0, width: 1200, height: 900)
        )
        #expect(!panel.isVisible)
        #expect(panel.frame.size == NSSize(width: 568, height: 352))
        #expect(panel.animationBehavior == .none)
        #expect(panel.contentView != nil)
        panel.hidePanel()
        #expect(panel.contentView == nil)
    }
}
