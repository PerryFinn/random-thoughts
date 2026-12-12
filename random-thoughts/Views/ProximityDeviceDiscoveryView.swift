import SwiftUI

struct ProximityDeviceDiscoveryView: View {
    let state: ProximityBluetoothState
    var compact = false

    var body: some View {
        let message = status
        if compact {
            Label(message.title, systemImage: message.symbol)
        } else {
            ContentUnavailableView(message.title, systemImage: message.symbol, description: message.hint)
        }
    }

    private var status: (title: LocalizedStringKey, symbol: String, hint: Text?) {
        switch state {
        case .unknown:
            ("正在准备蓝牙…", "antenna.radiowaves.left.and.right", nil)
        case .resetting:
            ("正在重置蓝牙…", "arrow.clockwise", nil)
        case .unsupported:
            ("这台 Mac 不支持低功耗蓝牙", "exclamationmark.triangle", nil)
        case .unauthorized:
            ("没有蓝牙权限", "lock", Text("请在系统设置中允许“随想”使用蓝牙。"))
        case .poweredOff:
            ("蓝牙已关闭", "antenna.radiowaves.left.and.right.slash", Text("请在控制中心打开蓝牙。"))
        case .poweredOn:
            ("正在扫描附近的设备…", "antenna.radiowaves.left.and.right", Text("请确认设备已打开蓝牙且可被发现。"))
        }
    }
}
