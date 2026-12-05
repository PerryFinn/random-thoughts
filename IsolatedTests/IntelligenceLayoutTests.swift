import AppKit
import Foundation
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct IntelligenceLayoutTests {
    @Test func emptyModelSelectionIsShorterThanOneCard() {
        let hostingView = NSHostingView(rootView: MenuBarEmptySelectionView().frame(width: 540))

        #expect(hostingView.fittingSize.height < IntelligenceCard.minimumHeight)
    }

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
        let detail = try await makeDetail(in: environment)
        let hostingView = NSHostingView(rootView: detail)

        #expect(hostingView.fittingSize == NSSize(width: 568, height: 352))
        #expect(hostingView.window == nil)
    }

    @Test func exposesReleaseBatchAsDescriptiveAccessibilityText() async throws {
        let environment = try IsolatedTestEnvironment()
        defer { environment.close() }
        let detail = try await makeDetail(in: environment)
        let hostingView = NSHostingView(rootView: detail.environment(\.accessibilityEnabled, true))
        // Attaching the view builds its accessibility tree without showing the window.
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: hostingView.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView = hostingView
        defer { window.contentView = nil }
        hostingView.layoutSubtreeIfNeeded()

        #expect(containsAccessibleText("发布批次 synthetic-batch", in: hostingView))
    }

    private func containsAccessibleText(_ text: String, in element: AnyObject) -> Bool {
        let readValue: (() -> Any?)? = element.accessibilityValue
        if readValue?() as? String == text { return true }
        let readChildren: (() -> [Any]?)? = element.accessibilityChildren
        return (readChildren?() ?? []).contains { containsAccessibleText(text, in: $0 as AnyObject) }
    }

    private func makeDetail(in environment: IsolatedTestEnvironment) async throws -> some View {
        let store = environment.makeIntelligenceStore()
        await store.refresh()
        let point = try #require(store.selectedPoints.first)
        return IntelligenceDetailView(store: store, point: point, onBack: {}).frame(width: 568)
    }
}
