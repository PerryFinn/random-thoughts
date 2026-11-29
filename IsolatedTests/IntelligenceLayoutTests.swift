import AppKit
import Foundation
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct IntelligenceLayoutTests {
    @Test func metricCardFitsWithoutCreatingAWindow() throws {
        let response = try JSONDecoder().decode(IntelligenceResponse.self, from: SyntheticTransport.overview)
        for point in response.points {
            let hostingView = NSHostingView(rootView: IntelligenceCard(
                point: point,
                modelName: "Synthetic",
                effortLabel: "max · cloudflare-reference"
            ).frame(width: 260))

            #expect(hostingView.fittingSize == NSSize(width: 260, height: 88))
            #expect(hostingView.window == nil)
        }
    }

    @Test func scoreDetailFitsMenuBarPanelWithoutCreatingAWindow() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let point = try #require(store.selectedPoints.first)
        let hostingView = NSHostingView(rootView: IntelligenceDetailView(
            store: store,
            point: point,
            onBack: {}
        ).frame(width: 568))

        #expect(hostingView.fittingSize == NSSize(width: 568, height: 352))
        #expect(hostingView.window == nil)
    }
}
