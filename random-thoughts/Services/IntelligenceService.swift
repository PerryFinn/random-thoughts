import Foundation

nonisolated struct IntelligenceService: Sendable {
    enum Update: Sendable {
        case modified(IntelligenceResponse, eTag: String?)
        case notModified
    }

    static let endpoint = URL(string: "https://modeldial.com/data/overview.json")!

    private let endpoint: URL
    private let download: @Sendable (URLRequest) async throws -> (URL, URLResponse)

    init(session: URLSession, endpoint: URL = Self.endpoint) {
        self.init(endpoint: endpoint) { try await session.download(for: $0) }
    }

    // The service owns the temporary file returned by download.
    init(
        endpoint: URL,
        download: @escaping @Sendable (URLRequest) async throws -> (URL, URLResponse)
    ) {
        self.endpoint = endpoint
        self.download = download
    }

    func fetch(ifNoneMatch eTag: String?) async throws -> Update {
        var request = URLRequest(
            url: endpoint,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 30
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(eTag, forHTTPHeaderField: "If-None-Match")

        let (file, response) = try await download(request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw IntelligenceServiceError.invalidResponse
        }
        if httpResponse.statusCode == 304, eTag != nil {
            return .notModified
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw IntelligenceServiceError.invalidResponse
        }

        // Map the overview when possible to avoid a full-size heap buffer during decoding.
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        do {
            let overview = try JSONDecoder().decode(IntelligenceResponse.self, from: data)
            return .modified(overview, eTag: httpResponse.value(forHTTPHeaderField: "ETag"))
        } catch {
            throw IntelligenceServiceError.invalidData(error)
        }
    }
}

enum IntelligenceServiceError: LocalizedError {
    case invalidResponse
    case invalidData(Error)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "服务器返回了无效响应"
        case .invalidData:
            "无法解析服务器数据"
        }
    }
}
