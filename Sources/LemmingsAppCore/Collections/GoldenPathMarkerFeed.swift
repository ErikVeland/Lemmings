import Foundation

/// Fetches the published marker without a player credential or a progress upload.
@MainActor public final class GoldenPathMarkerFeed {
    public enum Snapshot: Equatable, Sendable {
        case current(GoldenPathMarker), cached(GoldenPathMarker), unavailable
    }

    private let url: URL
    private let defaults: UserDefaults
    private let transport: any HostedRankingsTransport
    private let networkEnabled: Bool
    private var latestRequestID: UUID?

    public init(endpoint: URL, defaults: UserDefaults, transport: (any HostedRankingsTransport)? = nil) {
        url = endpoint.appendingPathComponent("v1/golden-path/marker")
        self.defaults = defaults
        self.transport = transport ?? HostedURLTransport(session: URLSession(configuration: .ephemeral))
        networkEnabled = transport != nil || ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted"
    }

    private var cacheKey: String { "GoldenPathMarker.\(url.absoluteString)" }

    public var cached: GoldenPathMarker? {
        defaults.data(forKey: cacheKey).flatMap(Self.decode)
    }

    public func refresh() async -> Snapshot {
        guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { return .unavailable }
        guard networkEnabled else { return cached.map(Snapshot.cached) ?? .unavailable }
        let requestID = UUID()
        latestRequestID = requestID
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        guard let (body, response) = try? await transport.data(for: request),
              latestRequestID == requestID, let response = response as? HTTPURLResponse else {
            return cached.map(Snapshot.cached) ?? .unavailable
        }
        if response.statusCode == 410 {
            defaults.removeObject(forKey: cacheKey)
            return .unavailable
        }
        let previous = cached
        guard response.statusCode == 200, let marker = Self.decode(body),
              previous.map({ marker == $0 || marker.publishedAt > $0.publishedAt }) ?? true else {
            return previous.map(Snapshot.cached) ?? .unavailable
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(marker) { defaults.set(data, forKey: cacheKey) }
        return .current(marker)
    }

    private static func decode(_ data: Data) -> GoldenPathMarker? {
        guard data.count <= 8_192 else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(GoldenPathMarker.self, from: data)
    }
}
