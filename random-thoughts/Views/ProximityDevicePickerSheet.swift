import SwiftUI

enum ProximityDevicePickerAction {
    case select(ProximityDeviceSelection)
    case stopMonitoring
}

struct ProximityDevicePickerSheet: View {
    static let windowSize = CGSize(width: 500, height: 420)

    let store: ProximitySettingsSnapshot
    let send: (ProximitySettingsAction) -> Void
    let onCommit: (ProximityDevicePickerAction) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            deviceList
            Divider()
            controls
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .background(alignment: .topLeading) {
            ProximityDevicePickerFocusBridge {
                searchFieldFocused = true
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onAppear {
            send(.beginDeviceSelection)
        }
        .onDisappear {
            send(.endDeviceSelection)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("选择监控设备")
                .font(.title2.bold())
            Text("扫描期间设备顺序保持不变，新发现的设备会添加到列表末尾。")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            searchField
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("搜索设备名称或标识符", text: $searchText)
                .textFieldStyle(.plain)
                .focused($searchFieldFocused)
                .accessibilityLabel("搜索设备")

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .help("清除搜索")
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }

    private var deviceSearch: ProximityDevicePickerSearch {
        ProximityDevicePickerSearch(searchText)
    }

    private var filteredEntries: [ProximityDevicePickerEntry] {
        deviceSearch.filter(store.devicePickerEntries)
    }

    @ViewBuilder
    private var deviceList: some View {
        if store.devicePickerEntries.isEmpty {
            ProximityDeviceDiscoveryView(state: store.bluetoothState)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredEntries.isEmpty {
            ContentUnavailableView {
                Label("未找到设备", systemImage: "magnifyingglass")
            } description: {
                Text("没有与“\(deviceSearch.query)”匹配的设备。")
            } actions: {
                Button("清除搜索") {
                    searchText = ""
                }
                .pointerStyle(.link)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                List(filteredEntries) { entry in
                    deviceButton(entry, at: context.date)
                }
                .listStyle(.inset)
            }
        }
    }

    private func deviceButton(
        _ entry: ProximityDevicePickerEntry,
        at date: Date
    ) -> some View {
        let signal = entry.signal(
            at: date,
            bluetoothPoweredOn: store.bluetoothState == .poweredOn
        )
        return Button {
            onCommit(.select(entry.selection))
            dismiss()
        } label: {
            deviceRow(entry, signal: signal)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(
            signal.isAvailable
                ? "最近信号：\(entry.rssi.map(String.init) ?? "--") dBm"
                : "当前没有收到设备信号"
        )
    }

    private func deviceRow(
        _ entry: ProximityDevicePickerEntry,
        signal: ProximityDeviceSignal
    ) -> some View {
        HStack(spacing: 12) {
            Image(
                systemName: entry.id == store.configuration.selectedDeviceID
                    ? "checkmark.circle.fill"
                    : "circle"
            )
            .foregroundStyle(
                entry.id == store.configuration.selectedDeviceID
                    ? Color.accentColor
                    : Color.secondary
            )
            .font(.title3)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayName)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(signal.isAvailable ? Color.green : Color.secondary)
                        .frame(width: 6, height: 6)
                    Text(signal.description)
                    if signal.isAvailable, let rssi = entry.rssi {
                        Text("\(rssi) dBm")
                            .monospacedDigit()
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if entry.id == store.configuration.selectedDeviceID {
                Text("当前设备")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if store.configuration.selectedDeviceID != nil {
                Button("停止监控", role: .destructive) {
                    onCommit(.stopMonitoring)
                    dismiss()
                }
                .pointerStyle(.link)
            }

            Spacer()

            if !store.devicePickerEntries.isEmpty {
                ProximityDeviceDiscoveryView(state: store.bluetoothState, compact: true)
            }

            Button("重新扫描") {
                send(.restartDeviceDiscovery)
            }
            .disabled(store.bluetoothState != .poweredOn)
            .pointerStyle(store.bluetoothState == .poweredOn ? .link : .default)

            Button("取消") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .pointerStyle(.link)
        }
        .padding(16)
    }
}
