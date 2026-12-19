// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "RandomThoughtsIsolation",
    platforms: [.macOS("26.5")],
    products: [
        .library(name: "random_thoughts", targets: ["random_thoughts"])
    ],
    targets: [
        .target(
            name: "random_thoughts",
            path: "random-thoughts",
            exclude: [
                "App", "Assets.xcassets", "Previews",
                "Services/ProximityBluetoothController.swift",
                "Services/ProximitySystemController.swift", "Stores/ProximityLockStore.swift",
                "Support/AppleDeviceNames.swift",
                "Support/AppLifecycleDelegate.swift", "Support/ProximityDeviceNameResolver.swift",
                "Support/ProximityDevicePickerFocusBridge.swift",
                "Support/SystemBridge.c", "Support/SystemBridge.h",
                "Views/MenuBarPanel.swift",
                "Views/ProximityDevicePickerSheet.swift", "Views/ProximitySettingsView.swift"
            ],
            sources: [
                "Models/CodexResetStatus.swift",
                "Models/IntelligencePoint.swift",
                "Models/ProximityModels.swift",
                "Models/SettingsMessages.swift",
                "Services/CodexResetService.swift",
                "Services/IntelligenceService.swift",
                "Services/ProximityMetadataScan.swift",
                "Services/ProximityPasswordItem.swift",
                "Services/ProximityPresenceDetector.swift",
                "Stores/CodexResetStore.swift",
                "Stores/IntelligenceStore.swift",
                "Stores/ProximityDevicePickerState.swift",
                "Support/AppMenuCommands.swift",
                "Support/AppTelemetry.swift",
                "Support/AppWindowCoordinator.swift",
                "Support/MenuBarPresentation.swift",
                "Support/MenuBarWindow.swift",
                "Support/SettingsChannel.swift",
                "Views/CodexResetSettingsView.swift",
                "Views/IntelligenceCard.swift",
                "Views/IntelligenceDetailView.swift",
                "Views/IntelligenceSettingsView.swift",
                "Views/MenuBarEmptySelectionView.swift",
                "Views/MenuBarHeader.swift",
                "Views/MenuBarModelStatusView.swift",
                "Views/ModelEffortTable.swift",
                "Views/ProximityDeviceControls.swift",
                "Views/ProximityDeviceDiscoveryView.swift",
                "Views/SettingsView.swift"
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "IsolatedTests",
            dependencies: ["random_thoughts"],
            path: "IsolatedTests"
        )
    ]
)
