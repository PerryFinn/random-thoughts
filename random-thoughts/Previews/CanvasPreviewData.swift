#if DEBUG
import Combine
import SwiftUI

@MainActor
final class CanvasPreviewData: ObservableObject {
    let models: IntelligenceStore
    let proximity: ProximityLockStore
    private let selection = SettingsView.Selection()

    init(_ name: String, route: SettingsRoute = .intelligence) {
        let suite = "com.perryfinn.random-thoughts.canvas.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        models = IntelligenceStore(previewing: Self.overview, defaults: defaults)
        proximity = ProximityLockStore(previewing: PreviewBluetoothController(), defaults: defaults)
        selection.route = route
    }

    var settings: SettingsView {
        SettingsView(
            selection: selection,
            intelligenceContent: AnyView(IntelligenceSettingsView(store: models)),
            proximityContent: AnyView(ProximitySettingsView(store: proximity))
        )
    }

    private static let overview = IntelligenceResponse(
        snapshot: .init(
            batchID: "canvas-sample",
            publishedAt: "2026-12-02T00:00:00Z",
            entries: [
                point("gpt-6.2-astra", "max", score: 72),
                point("gpt-6.2-astra", "high", connection: "渠道 A", score: 69.9),
                point("gpt-6.2-astra", "high", connection: "渠道 B", score: 65),
                point("gpt-6.2-sol", "high", score: 67.8),
                point("gpt-6.2-sol", "low", score: 62.5),
                point("claude-opus-5.5", "max", score: 70)
            ]
        ),
        displayNames: [
            "gpt-6.2-astra": "GPT-6.2 Astra",
            "gpt-6.2-sol": "GPT-6.2 Sol",
            "claude-opus-5.5": "Claude Opus 5.5"
        ],
        effortDisplayNames: nil,
        hiddenModelIds: nil,
        qualityScores: .init(
            weights: Dictionary(uniqueKeysWithValues: IntelligenceAxis.allCases.map { ($0.rawValue, 20) })
        )
    )

    private static func point(
        _ model: String, _ effort: String, connection: String = "preview", score: Double
    ) -> IntelligencePoint {
        IntelligencePoint(
            id: "preview:\(model):\(effort):\(connection)",
            model: model,
            effort: effort,
            connection: connection,
            scorePolicy: "five-axis",
            productKind: "model",
            overallScore: score,
            backendScore: score + 4,
            frontendScore: score - 3,
            knowledgeScore: score + 1,
            aestheticScore: score - 4,
            maintainabilityScore: score + 2
        )
    }
}
#endif
