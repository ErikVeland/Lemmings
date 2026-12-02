import Foundation
import NxlvKit

public struct CommunityPlaylist: Codable, Equatable, Identifiable, Sendable {
    public static let maximumLevels = 100

    public struct Level: Codable, Equatable, Sendable {
        private static let savedReferenceRevision = "community-reference-v1"
        public let identity: LevelCatalogueIdentity
        public let sourceRevision: String
        public let packName: String
        public let levelName: String

        public init(identity: LevelCatalogueIdentity, sourceRevision: String, packName: String, levelName: String) {
            self.identity = identity
            self.sourceRevision = sourceRevision
            self.packName = packName
            self.levelName = levelName
        }

        public init?(savedEntry: LevelPlaylistEntry) {
            guard savedEntry.catalogueRevision == Self.savedReferenceRevision else { return nil }
            self.init(identity: savedEntry.identity, sourceRevision: savedEntry.sourceRevision,
                      packName: savedEntry.packNameSnapshot, levelName: savedEntry.levelNameSnapshot)
        }

        public func savedEntry(number: Int) throws -> LevelPlaylistEntry {
            try localEntry(catalogueRevision: Self.savedReferenceRevision, sourceRevision: sourceRevision, number: number)
        }

        public func localEntry(catalogueRevision: String, sourceRevision actual: String, number: Int) throws -> LevelPlaylistEntry {
            guard actual == sourceRevision else { throw CommunityPlaylistError.contentUnavailable }
            return try LevelPlaylistEntry(identity: identity, catalogueRevision: catalogueRevision,
                sourceRevision: actual, packNameSnapshot: packName, levelNameSnapshot: levelName, levelNumberSnapshot: number)
        }
    }

    public struct Summary: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let revision: Int
        public let name: String
        public let creator: String
        public let levelCount: Int

        public var label: String { "\(name)  ·  \(creator)  ·  \(levelCount)" }
    }

    public struct Page: Decodable, Sendable {
        public let playlists: [Summary]
        public let hasMore: Bool
    }

    public let id: UUID
    public let revision: Int
    public let name: String
    public let creator: String
    public let entries: [Level]

    public init(id: UUID, revision: Int, name: String, creator: String, entries: [Level]) {
        self.id = id
        self.revision = revision
        self.name = name
        self.creator = creator
        self.entries = entries
    }

    public var summary: Summary { .init(id: id, revision: revision, name: name, creator: creator, levelCount: entries.count) }

    public func makeCopy(resolve: (Level) throws -> LevelPlaylistEntry) throws -> LevelPlaylist {
        try LevelPlaylist(name: name, entries: entries.map(resolve))
    }

    public func makeRecoverableCopy() throws -> LevelPlaylist {
        try LevelPlaylist(name: name, entries: entries.enumerated().map { index, entry in
            try entry.savedEntry(number: index + 1)
        })
    }

    public static func link(_ id: UUID, endpoint: URL) -> URL {
        endpoint.appendingPathComponent("p").appendingPathComponent(id.uuidString.lowercased())
    }

    public static func appLinkID(_ url: URL, schemes: Set<String>) -> UUID? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), schemes.contains(scheme), parts.host == "playlist",
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path.hasPrefix("/") else { return nil }
        return UUID(uuidString: String(parts.path.dropFirst()))
    }

    public static func linkID(_ value: String, endpoint: URL) -> UUID? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: value) { return id }
        guard let url = URL(string: value), let id = UUID(uuidString: url.lastPathComponent),
              url == link(id, endpoint: endpoint) else { return nil }
        return id
    }
}

public enum CommunityPlaylistError: LocalizedError {
    case unavailable, contentUnavailable, invalidLink, unsupported, conflict, forbidden

    public var errorDescription: String? {
        switch self {
        case .unavailable: L10n.text("Community playlist unavailable")
        case .contentUnavailable: L10n.text("Matching game data unavailable")
        case .invalidLink: L10n.text("Invalid playlist link or code")
        case .unsupported: L10n.text("This playlist cannot be published")
        case .conflict: L10n.text("This playlist has a newer revision. Refresh and try again.")
        case .forbidden: L10n.text("You cannot change this publication")
        }
    }
}

@MainActor public final class CommunityPlaylists {
    private struct Publication: Encodable {
        let name: String
        let creator: String
        let entries: [CommunityPlaylist.Level]
        let expectedRevision: Int
    }

    private struct Revision: Codable { let revision: Int }
    private struct Withdrawal: Encodable { let expectedRevision: Int }

    private unowned let service: HostedRankingsService
    init(service: HostedRankingsService) { self.service = service }
    public var available: Bool { service.endpoint != nil }
    private var removingProfiles = false
    private var pendingProfileRemovals: Set<String> {
        get { Set(service.defaults.stringArray(forKey: "CommunityPlaylists.pendingRemoval") ?? []) }
        set { service.defaults.set(Array(newValue), forKey: "CommunityPlaylists.pendingRemoval") }
    }

    public func profileDeleted(_ profile: String) {
        guard service.defaults.bool(forKey: key("participated", profile)) else { return }
        pendingProfileRemovals.insert(profile)
        retryProfileRemovals()
    }

    func retryProfileRemovals() {
        guard !removingProfiles, available, service.networkEnabled, !pendingProfileRemovals.isEmpty else { return }
        removingProfiles = true
        Task { [weak self, service] in
            guard let self else { return }
            defer { removingProfiles = false }
            for profile in pendingProfileRemovals {
                do {
                    _ = try await request("/v1/playlists/owned", method: "DELETE", profile: profile)
                    for key in service.defaults.dictionaryRepresentation().keys
                    where key.hasPrefix("CommunityPlaylists." + profile + ".") {
                        service.defaults.removeObject(forKey: key)
                    }
                    pendingProfileRemovals.remove(profile)
                } catch { continue }
            }
        }
    }

    public func link(_ id: UUID) -> URL? { service.endpoint.map { CommunityPlaylist.link(id, endpoint: $0) } }
    public func linkID(_ value: String) -> UUID? { service.endpoint.flatMap { CommunityPlaylist.linkID(value, endpoint: $0) } }

    public func browse(query: String = "", page: Int = 0) async throws -> CommunityPlaylist.Page {
        retryProfileRemovals()
        var terms = URLComponents()
        terms.queryItems = [URLQueryItem(name: "page", value: String(page))]
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            guard query.utf8.count <= 128 else { throw CommunityPlaylistError.unsupported }
            terms.queryItems?.append(.init(name: "q", value: query))
            terms.percentEncodedQuery = terms.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        let data = try await request("/v1/playlists?" + (terms.percentEncodedQuery ?? ""))
        return try JSONDecoder().decode(CommunityPlaylist.Page.self, from: data)
    }

    public func open(_ id: UUID) async throws -> CommunityPlaylist {
        let data = try await request(path(id))
        return try decode(data, id: id)
    }

    public func publish(id: UUID, name: String, creator: String, entries: [CommunityPlaylist.Level], profile: String) async throws -> CommunityPlaylist {
        guard (1...CommunityPlaylist.maximumLevels).contains(entries.count), (1...128).contains(name.utf8.count),
              Set(entries.map(\.identity)).count == entries.count else { throw CommunityPlaylistError.unsupported }
        service.defaults.set(true, forKey: key("participated", profile))
        let revision = abs(service.defaults.integer(forKey: key("revision." + id.uuidString, profile)))
        let payload = Publication(name: name, creator: creator, entries: entries, expectedRevision: revision)
        let data = try await request(path(id), method: "PUT", profile: profile, body: JSONEncoder().encode(payload))
        let value = try decode(data, id: id)
        service.defaults.set(value.revision, forKey: key("revision." + id.uuidString, profile))
        return value
    }

    public func isPublished(_ id: UUID, profile: String) -> Bool {
        service.defaults.integer(forKey: key("revision." + id.uuidString, profile)) > 0
    }

    public func withdraw(_ id: UUID, profile: String) async throws {
        let storage = key("revision." + id.uuidString, profile)
        let revision = service.defaults.integer(forKey: storage)
        guard revision > 0 else { return }
        let body = try JSONEncoder().encode(Withdrawal(expectedRevision: revision))
        let data = try await request(path(id), method: "DELETE", profile: profile, body: body)
        let result = try JSONDecoder().decode(Revision.self, from: data)
        service.defaults.set(-result.revision, forKey: storage)
    }

    public func following(_ profile: String) -> [CommunityPlaylist.Summary] {
        let data = service.defaults.data(forKey: key("follows", profile)) ?? Data()
        return (try? JSONDecoder().decode([CommunityPlaylist.Summary].self, from: data)) ?? []
    }

    public func toggleFollow(_ item: CommunityPlaylist.Summary, profile: String) {
        var items = following(profile)
        if let index = items.firstIndex(where: { $0.id == item.id }) { items.remove(at: index) }
        else { items.insert(item, at: 0) }
        service.defaults.set(try? JSONEncoder().encode(Array(items.prefix(200))), forKey: key("follows", profile))
    }

    public func refreshFollow(_ item: CommunityPlaylist.Summary, profile: String) {
        var items = following(profile)
        guard let index = items.firstIndex(where: { $0.id == item.id }), items[index] != item else { return }
        items[index] = item
        service.defaults.set(try? JSONEncoder().encode(items), forKey: key("follows", profile))
    }

    public func isHidden(_ id: UUID, profile: String) -> Bool {
        service.defaults.stringArray(forKey: key("hidden", profile))?.contains(id.uuidString) == true
    }

    public func hide(_ id: UUID, profile: String) {
        let storage = key("hidden", profile)
        let ids = service.defaults.stringArray(forKey: storage) ?? []
        service.defaults.set(Array(([id.uuidString] + ids.filter { $0 != id.uuidString }).prefix(500)), forKey: storage)
        if let item = following(profile).first(where: { $0.id == id }) { toggleFollow(item, profile: profile) }
    }

    public func report(_ id: UUID, profile: String) async throws {
        service.defaults.set(true, forKey: key("participated", profile))
        _ = try await request(path(id) + "/report", method: "POST", profile: profile)
        hide(id, profile: profile)
    }

    public func copyID(_ item: CommunityPlaylist, profile: String) -> UUID? {
        service.defaults.string(forKey: key("copy.\(item.id.uuidString).\(item.revision)", profile)).flatMap(UUID.init(uuidString:))
    }

    public func rememberCopy(_ id: UUID, of item: CommunityPlaylist, profile: String) {
        service.defaults.set(id.uuidString, forKey: key("copy.\(item.id.uuidString).\(item.revision)", profile))
    }

    private func key(_ suffix: String, _ profile: String) -> String { "CommunityPlaylists.\(profile).\(suffix)" }
    private func path(_ id: UUID) -> String { "/v1/playlists/" + id.uuidString.lowercased() }

    private func decode(_ data: Data, id: UUID) throws -> CommunityPlaylist {
        let value = try JSONDecoder().decode(CommunityPlaylist.self, from: data)
        guard value.id == id, value.revision > 0, (1...CommunityPlaylist.maximumLevels).contains(value.entries.count),
              Set(value.entries.map(\.identity)).count == value.entries.count else { throw CommunityPlaylistError.unavailable }
        return value
    }

    private func request(_ path: String, method: String = "GET", profile: String? = nil, body: Data? = nil) async throws -> Data {
        let token = try profile.map { try service.credential($0, namespace: "academy.glasscode.lemmings.playlists") }
        let request = try service.request(path, method: method, token: token, data: body)
        let (data, response) = try await service.transport.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 403: throw CommunityPlaylistError.forbidden
        case 404: throw CommunityPlaylistError.unavailable
        case 409: throw CommunityPlaylistError.conflict
        default: try service.checked(response)
        }
        return data
    }
}
