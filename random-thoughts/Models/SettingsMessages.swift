import Foundation

// Only the menu bar process owns preferences, network tasks and system services.
nonisolated enum SettingsRequest: Codable, Sendable {
    case selection(Set<String>)
    case refresh
    case reminders(CodexResetStore.Settings)
    case proximityVisible(Bool)
    case proximity(ProximitySettingsAction)
    case closing(SettingsRoute)
    case quit
}

nonisolated enum SettingsUpdate: Codable, Sendable {
    case open(SettingsRoute, ModelSettingsSnapshot, CodexResetStore.Settings)
    case bringToFront
    case models(ModelSettingsSnapshot)
    case reminderRefreshFailed(Bool)
    case proximity(ProximitySettingsSnapshot)
}

nonisolated struct ModelSettingsSnapshot: Codable, Sendable {
    let overview: IntelligenceResponse?
    let selectedPointIDs: Set<String>
    let isRefreshing: Bool
    let errorMessage: String?
}

nonisolated enum ProximitySettingsAction: Codable, Sendable {
    case configure(ProximityConfiguration)
    case select(ProximityDeviceSelection)
    case rename(String)
    case stopMonitoring
    case beginDeviceSelection
    case endDeviceSelection
    case restartDeviceDiscovery
    case refreshSystemState
    case promptForPassword
    case deletePassword
    case requestAccessibilityPermission
    case setLaunchAtLogin(Bool)
    case openApplicationScriptsFolder
    case lockNow
    case clearError
}

nonisolated struct ProximitySettingsSnapshot: Codable, Sendable {
    let configuration: ProximityConfiguration
    let bluetoothState: ProximityBluetoothState
    let latestRSSI: Int?
    let selectedDeviceName: String?
    let selectedDeviceReportedName: String?
    let hasPassword: Bool
    let accessibilityTrusted: Bool
    let launchAtLoginRequested: Bool
    let lastError: String?
    let scriptPath: String
    let statusText: String
    let statusSystemImage: String
    let availableUnlockRSSIValues: [Int]
    let availableLockRSSIValues: [Int]
    let devicePickerEntries: [ProximityDevicePickerEntry]

    var automaticUnlockPaused: Bool {
        configuration.approachAction.unlocks && (!hasPassword || !accessibilityTrusted)
    }
}
