import Foundation

nonisolated struct CodexResetService: Sendable {
    static let source = URL(string: "https://codex-resets.com/zh-CN")!

    private let session: URLSession
    private let endpoint: URL

    init(session: URLSession, endpoint: URL = URL(string: "https://codex-resets.com/api/v1/status")!) {
        self.session = session
        self.endpoint = endpoint
    }

    func fetch() async throws -> CodexResetStatus {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Response.self, from: data).data
    }

    private struct Response: Decodable {
        let data: CodexResetStatus
    }
}
