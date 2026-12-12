import AppKit
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct ProximityDiscoveryLayoutTests {
    @Test(arguments: [
        (ProximityBluetoothState.unknown, "正在准备蓝牙"),
        (.resetting, "正在重置蓝牙"),
        (.unsupported, "不支持低功耗蓝牙"),
        (.unauthorized, "允许“随想”使用蓝牙"),
        (.poweredOff, "控制中心"),
        (.poweredOn, "正在扫描附近的设备")
    ])
    func emptyPickerExplainsBluetoothState(state: ProximityBluetoothState, expected: String) {
        let host = NSHostingView(
            rootView: ProximityDeviceDiscoveryView(state: state).environment(\.accessibilityEnabled, true)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 240),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()

        let text = accessibleText(in: host)
        #expect(text.contains(expected))
        #expect(text.contains("可被发现") == (state == .poweredOn))
    }

    private func accessibleText(in element: AnyObject) -> String {
        let readValue: (() -> Any?)? = element.accessibilityValue
        let readChildren: (() -> [Any]?)? = element.accessibilityChildren
        if let text = readValue?() as? String { return text }
        return (readChildren?() ?? []).map { accessibleText(in: $0 as AnyObject) }.joined()
    }
}
