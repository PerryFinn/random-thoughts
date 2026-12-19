import Foundation
import Synchronization

final class SyntheticTransport: Sendable {
    let endpoint: URL
    let session: URLSession

    init(endpoint: URL = URL(string: "https://\(UUID().uuidString).fixture.invalid/points")!) {
        self.endpoint = endpoint
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SyntheticURLProtocol.self]
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        session = URLSession(configuration: configuration)
        respond(with: Self.overview)
    }

    var requests: [URLRequest] {
        SyntheticURLProtocol.routes.withLock { $0[endpoint]?.requests ?? [] }
    }

    func respond(with data: Data, statusCode: Int = 200, headers: [String: String] = [:]) {
        SyntheticURLProtocol.routes.withLock {
            let requests = $0[endpoint]?.requests ?? []
            $0[endpoint] = .init(result: .success(data), statusCode: statusCode, headers: headers, requests: requests)
        }
    }

    func enqueue(_ data: Data, statusCode: Int = 200) {
        SyntheticURLProtocol.routes.withLock { $0[endpoint]?.replies.append(.init(data: data, statusCode: statusCode)) }
    }

    func fail() {
        SyntheticURLProtocol.routes.withLock {
            let requests = $0[endpoint]?.requests ?? []
            $0[endpoint] = .init(result: .failure(URLError(.cannotConnectToHost)), requests: requests)
        }
    }

    func close() {
        session.invalidateAndCancel()
        SyntheticURLProtocol.routes.withLock { $0[endpoint] = nil }
    }

    // Synthetic scores with the public ModelDial overview schema.
    static let overview = Data(
        """
        {
          "displayNames": {"synthetic": "Synthetic"},
          "effortDisplayNames": {"synthetic": {"xhigh": "max"}},
          "hiddenModelIds": ["hidden-model", "hidden-route:synthetic:xhigh"],
          "qualityScores": {
            "weights": {"backend": 20, "frontend": 25, "knowledge": 35, "aesthetic": 10, "maintainability": 10}
          },
          "snapshot": {
            "batch_id": "synthetic-batch",
            "published_at": "2026-11-10T00:19:00.046Z",
            "entries": [
              {
                "candidate_id": "route-a:synthetic:xhigh", "connection_id": "route-a",
                "model_id": "synthetic", "reasoning_effort": "xhigh", "score_policy": "five-axis",
                "backend_score": 90, "frontend_score": null, "knowledge_score": 85,
                "aesthetic_score": null, "maintainability_score": null,
                "overall_score": null, "three_axis_overall_score": 88
              },
              {
                "candidate_id": "route-a:synthetic:high", "connection_id": "route-a",
                "model_id": "synthetic", "reasoning_effort": "high", "score_policy": "five-axis",
                "product_kind": "model", "productEvaluation": {"api_model_ranking_eligible": false},
                "backend_score": 65, "frontend_score": 68, "knowledge_score": 71,
                "aesthetic_score": 60, "maintainability_score": 55, "overall_score": 66.35
              },
              {
                "candidate_id": "route-b:synthetic:xhigh", "connection_id": "route-b",
                "model_id": "synthetic", "reasoning_effort": "xhigh", "score_policy": "five-axis",
                "backend_score": 95, "frontend_score": 94, "knowledge_score": 91,
                "aesthetic_score": 73, "maintainability_score": 61, "overall_score": 87.75
              },
              {
                "candidate_id": "synthetic-bot", "connection_id": "bot",
                "model_id": "synthetic", "reasoning_effort": "high", "score_policy": "five-axis",
                "product_kind": "bot", "productEvaluation": {"api_model_ranking_eligible": false}, "overall_score": 100
              },
              {
                "candidate_id": "hidden-route:synthetic:xhigh", "connection_id": "hidden-route",
                "model_id": "synthetic", "reasoning_effort": "xhigh", "score_policy": "five-axis",
                "backend_score": 100, "frontend_score": 100, "knowledge_score": 100,
                "aesthetic_score": 100, "maintainability_score": 100, "overall_score": 100
              },
              {
                "candidate_id": "route-a:hidden-model:high", "connection_id": "route-a",
                "model_id": "hidden-model", "reasoning_effort": "high", "score_policy": "five-axis",
                "backend_score": 100, "frontend_score": 100, "knowledge_score": 100,
                "aesthetic_score": 100, "maintainability_score": 100, "overall_score": 100
              }
            ]
          }
        }
        """.utf8
    )
}

private final class SyntheticURLProtocol: URLProtocol, @unchecked Sendable {
    struct Route: Sendable {
        struct Reply: Sendable { let data: Data; let statusCode: Int }
        var result: Result<Data, URLError>
        var statusCode = 200
        var headers: [String: String] = [:]
        var requests: [URLRequest] = []
        var replies: [Reply] = []
    }

    // URLProtocol callbacks can arrive on URLSession threads. All shared state uses this lock.
    static let routes = Mutex<[URL: Route]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let route = Self.routes.withLock { routes -> Route? in
            guard let url = request.url, routes[url] != nil else { return nil }
            routes[url]?.requests.append(request)
            if let reply = routes[url]?.replies.first {
                routes[url]?.replies.removeFirst()
                var response = routes[url]!
                response.result = .success(reply.data); response.statusCode = reply.statusCode
                return response
            }
            return routes[url]
        }
        guard let route, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        switch route.result {
        case .success(let data):
            let response = HTTPURLResponse(
                url: url, statusCode: route.statusCode, httpVersion: "HTTP/1.1", headerFields: route.headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
