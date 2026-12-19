extension ProximityLockStore {
    var settingsSnapshot: ProximitySettingsSnapshot {
        ProximitySettingsSnapshot(
            configuration: configuration, bluetoothState: bluetoothState, latestRSSI: latestRSSI,
            selectedDeviceName: selectedDeviceName, selectedDeviceReportedName: selectedDeviceReportedName,
            hasPassword: hasPassword, accessibilityTrusted: accessibilityTrusted,
            launchAtLoginRequested: launchAtLoginRequested, lastError: lastError,
            scriptPath: scriptPath, statusText: statusText, statusSystemImage: statusSystemImage,
            availableUnlockRSSIValues: availableUnlockRSSIValues, availableLockRSSIValues: availableLockRSSIValues,
            devicePickerEntries: isScanning ? devicePickerEntries : []
        )
    }

    func handleSettings(_ action: ProximitySettingsAction) {
        switch action {
        case .configure(var value):
            // Only the device picker can change the monitored device.
            value.selectedDeviceID = configuration.selectedDeviceID
            updateConfiguration(value)
        case .select(let selection): selectDevice(selection)
        case .rename(let name): renameSelectedDevice(to: name)
        case .stopMonitoring: stopMonitoring()
        case .beginDeviceSelection: beginDeviceSelection()
        case .endDeviceSelection: endDeviceSelection()
        case .restartDeviceDiscovery: restartDeviceDiscovery()
        case .refreshSystemState: refreshSystemState()
        case .promptForPassword: promptForPassword()
        case .deletePassword: deletePassword()
        case .requestAccessibilityPermission: requestAccessibilityPermission()
        case .setLaunchAtLogin(let enabled): setLaunchAtLogin(enabled)
        case .openApplicationScriptsFolder: openApplicationScriptsFolder()
        case .lockNow: lockNow()
        case .clearError: clearError()
        }
    }
}
