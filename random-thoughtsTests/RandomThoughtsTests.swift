//
//  RandomThoughtsTests.swift
//  random-thoughtsTests
//
//  Created by 陈鹏飞 on 2026/7/26.
//

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import random_thoughts

@MainActor
struct RandomThoughtsTests {
    @Test func menuBarPanelReservesRoomForSelectedCard() throws {
        let suiteName = "com.perryfinn.random-thoughts.layout-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = Self.makeStore(defaults: defaults)
        let hostingView = NSHostingView(rootView: MenuBarPanel(store: store, showSettings: {}))
        let fittingSize = hostingView.fittingSize

        #expect(store.selectedPoints.count == 1)
        #expect(fittingSize.width == 568)
        #expect(fittingSize.height >= IntelligenceCard.minimumHeight + 80)
    }

    @Test func modelDetailOccupiesFullMenuBarPanel() throws {
        let suiteName = "com.perryfinn.random-thoughts.detail-layout-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = Self.makeStore(defaults: defaults)
        let point = try #require(store.selectedPoints.first)
        let hostingView = NSHostingView(
            rootView: MenuBarPanel(store: store, showSettings: {}, selectedPointID: point.id)
        )

        #expect(hostingView.fittingSize.width == MenuBarPanel.panelWidth)
        #expect(hostingView.fittingSize.height == IntelligenceDetailView.panelHeight)
    }

    @Test func formatsSettingsSourceDateAsYearDayMonth() throws {
        let date = try #require(
            ISO8601DateFormatter().date(from: "2026-08-09T13:04:00+08:00")
        )
        let timeZone = try #require(TimeZone(secondsFromGMT: 8 * 60 * 60))

        #expect(
            IntelligenceSettingsView.formatSourceUpdatedAt(date, timeZone: timeZone)
                == "2026-09-08 13:04"
        )
    }

    private static func makeStore(defaults: UserDefaults) -> IntelligenceStore {
        defaults.set(sampleResponseData, forKey: "cachedModelDialOverviewV2")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RejectingIntelligenceProtocol.self]
        return IntelligenceStore(
            fetchOverview: IntelligenceService(session: URLSession(configuration: configuration)).fetch,
            defaults: defaults,
            now: { Date(timeIntervalSince1970: 0) },
            sleep: { _ in throw CancellationError() }
        )
    }

    private static let sampleResponseData = Data(
        """
        {
          "snapshot": {
            "batch_id": "synthetic-batch",
            "published_at": "2026-11-10T00:19:00.046Z",
            "entries": [{
              "candidate_id": "route:synthetic:max", "connection_id": "route",
              "model_id": "synthetic", "reasoning_effort": "max", "score_policy": "five-axis",
              "backend_score": 90, "frontend_score": 96, "knowledge_score": 85,
              "aesthetic_score": 68, "maintainability_score": 72, "overall_score": 85.75
            }]
          }
        }
        """.utf8
    )
}

private final class RejectingIntelligenceProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
    }
    override func stopLoading() {}
}
