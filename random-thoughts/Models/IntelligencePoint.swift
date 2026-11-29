import Foundation

nonisolated struct IntelligencePoint: Codable, Identifiable, Hashable, Sendable {
    private static let missingScoreAccessibilityText = "暂无"

    let id: String
    let model: String
    let effort: String
    let connection: String
    let scorePolicy: String
    let productKind: String?
    let overallScore: Double?
    let backendScore: Double?
    let frontendScore: Double?
    let knowledgeScore: Double?
    let aestheticScore: Double?
    let maintainabilityScore: Double?

    var overallScoreText: String {
        overallScore?.formatted(.number.precision(.fractionLength(2))) ?? "—"
    }

    var overallScoreAccessibilityText: String {
        overallScore == nil ? Self.missingScoreAccessibilityText : overallScoreText
    }

    func score(for axis: IntelligenceAxis) -> Double? {
        switch axis {
        case .backend: backendScore
        case .frontend: frontendScore
        case .knowledge: knowledgeScore
        case .aesthetic: aestheticScore
        case .maintainability: maintainabilityScore
        }
    }

    func scoreText(for axis: IntelligenceAxis) -> String {
        score(for: axis)?.formatted(.number.precision(.fractionLength(0...2))) ?? "—"
    }

    func scoreAccessibilityText(for axis: IntelligenceAxis) -> String {
        score(for: axis) == nil ? Self.missingScoreAccessibilityText : scoreText(for: axis)
    }

    private enum CodingKeys: String, CodingKey {
        case id = "candidate_id"
        case model = "model_id"
        case effort = "reasoning_effort"
        case connection = "connection_id"
        case scorePolicy = "score_policy"
        case productKind = "product_kind"
        case overallScore = "overall_score"
        case backendScore = "backend_score"
        case frontendScore = "frontend_score"
        case knowledgeScore = "knowledge_score"
        case aestheticScore = "aesthetic_score"
        case maintainabilityScore = "maintainability_score"
    }
}

nonisolated enum IntelligenceAxis: String, CaseIterable, Identifiable, Sendable {
    case backend
    case frontend
    case knowledge
    case aesthetic
    case maintainability

    var id: Self { self }

    var shortTitle: String {
        switch self {
        case .backend: "后端"
        case .frontend: "前端"
        case .knowledge: "知识"
        case .aesthetic: "审美"
        case .maintainability: "可维护"
        }
    }

    var title: String {
        switch self {
        case .backend: "后端工程"
        case .frontend: "前端交互"
        case .knowledge: "知识推理"
        case .aesthetic: "视觉审美"
        case .maintainability: "可维护性"
        }
    }
}

nonisolated struct IntelligenceResponse: Codable, Sendable {
    let snapshot: Snapshot
    let displayNames: [String: String]?
    let effortDisplayNames: [String: [String: String]]?
    let hiddenModelIds: [String]?
    let qualityScores: QualityScores?

    var points: [IntelligencePoint] {
        let hiddenIDs = Set(hiddenModelIds ?? [])
        return snapshot.entries.filter { point in
            point.scorePolicy == "five-axis" && point.productKind != "bot"
                && !hiddenIDs.contains(point.model) && !hiddenIDs.contains(point.id)
        }
    }

    struct Snapshot: Codable, Sendable {
        let batchID: String
        let publishedAt: String
        let entries: [IntelligencePoint]

        private enum CodingKeys: String, CodingKey {
            case batchID = "batch_id"
            case publishedAt = "published_at"
            case entries
        }
    }

    struct QualityScores: Codable, Sendable {
        let weights: [String: Int]
    }
}
