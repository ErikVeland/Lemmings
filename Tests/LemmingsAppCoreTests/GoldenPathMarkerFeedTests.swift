import Foundation
import LemmingsAppCore
import Testing

@MainActor
struct GoldenPathMarkerFeedTests {
    @Test func anonymousReadRetainsADatedOfflineMarkerAcrossReopen() async throws {
        let storage = try AppStorage.temporary(named: "golden-path-marker")
        defer { storage.removeTemporaryFiles() }
        let endpoint = try #require(URL(string: "https://example.invalid/rankings"))
        let entries = try GoldenPathProgressTests.entries(4)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        let marker = GoldenPathMarker(id: UUID(), position: route.position(for: .init()),
            publishedAt: Date(timeIntervalSince1970: 10))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(marker)
        var payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        payload["unexpectedField"] = "ignore"
        let transport = MarkerTransport(status: 200, body: try JSONSerialization.data(withJSONObject: payload))
        let feed = GoldenPathMarkerFeed(endpoint: endpoint, defaults: storage.defaults, transport: transport)

        #expect(await feed.refresh() == .current(marker))
        let request = try #require(transport.lastRequest)
        #expect(request.url?.path == "/rankings/v1/golden-path/marker")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.httpBody == nil && !request.httpShouldHandleCookies)

        transport.status = nil
        let reopened = GoldenPathMarkerFeed(endpoint: endpoint, defaults: storage.defaults, transport: transport)
        #expect(await reopened.refresh() == .cached(marker))
        #expect(reopened.cached == marker)
        let cachedKey = try #require(storage.defaults.dictionaryRepresentation().keys.first { $0.hasPrefix("GoldenPathMarker.") })
        let cachedData = try #require(storage.defaults.data(forKey: cachedKey))
        #expect(!String(decoding: cachedData, as: UTF8.self).contains("unexpectedField"))

        transport.status = 410
        #expect(await reopened.refresh() == .unavailable)
        #expect(reopened.cached == nil)
        transport.status = nil
        #expect(await feed.refresh() == .unavailable)
    }

    @Test func rejectsAnInsecureOrCredentialedEndpoint() async throws {
        let storage = try AppStorage.temporary(named: "golden-path-marker-endpoint")
        defer { storage.removeTemporaryFiles() }
        let transport = MarkerTransport(status: 500, body: Data())
        for address in ["http://example.invalid/rankings", "https://user@example.invalid/rankings"] {
            let endpoint = try #require(URL(string: address))
            let feed = GoldenPathMarkerFeed(endpoint: endpoint, defaults: storage.defaults, transport: transport)
            #expect(await feed.refresh() == .unavailable)
        }
        #expect(transport.lastRequest == nil)
    }

    @Test func anOlderOrInvalidResponseCannotReplaceTheCachedMarker() async throws {
        let storage = try AppStorage.temporary(named: "golden-path-marker-order")
        defer { storage.removeTemporaryFiles() }
        let endpoint = try #require(URL(string: "https://example.invalid/rankings"))
        let entries = try GoldenPathProgressTests.entries(4)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        let position = route.position(for: .init())
        let newer = GoldenPathMarker(id: UUID(), position: position, publishedAt: Date(timeIntervalSince1970: 20))
        let older = GoldenPathMarker(id: UUID(), position: position, publishedAt: Date(timeIntervalSince1970: 10))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let transport = MarkerTransport(status: 200, body: try encoder.encode(newer))
        let feed = GoldenPathMarkerFeed(endpoint: endpoint, defaults: storage.defaults, transport: transport)

        #expect(await feed.refresh() == .current(newer))
        transport.body = try encoder.encode(older)
        #expect(await feed.refresh() == .cached(newer))
        transport.body = Data()
        #expect(await feed.refresh() == .cached(newer))
    }
}

@MainActor private final class MarkerTransport: HostedRankingsTransport {
    var status: Int?
    var body: Data
    var lastRequest: URLRequest?

    init(status: Int, body: Data) {
        self.status = status
        self.body = body
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lastRequest = request
        guard let status else { throw URLError(.notConnectedToInternet) }
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (body, response)
    }

    func upload(for request: URLRequest, fromFile file: URL) async throws -> (Data, URLResponse) {
        throw URLError(.unsupportedURL)
    }

    func download(for request: URLRequest) async throws -> (URL, URLResponse) {
        throw URLError(.unsupportedURL)
    }
}
