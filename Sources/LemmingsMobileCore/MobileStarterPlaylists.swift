import Foundation
import LemmingsAppCore
import NxlvKit

/// Resolves curated Classic routes against the installed release libraries.
public enum MobileStarterPlaylists {
    /// A route with one slot per level. A nil slot is a level whose source is missing or changed.
    public struct Resolution: Sendable {
        public let route: StarterPlaylistRoute
        public let entries: [MobileFavourites.Entry?]

        public var availableCount: Int { entries.count { $0 != nil } }
        public var isComplete: Bool { availableCount == entries.count }
        /// Official levels are missing, so the game asset download can complete the route.
        public var needsOfficialData: Bool {
            zip(route.identities, entries).contains { identity, entry in entry == nil && !identity.packID.hasPrefix(fanPrefix) }
        }
        public var playlist: MobilePlaylist? {
            guard isComplete else { return nil }
            return MobilePlaylist(id: route.id, name: route.title, entries: entries.compactMap { $0 })
        }
    }

    public static func hasSources(for route: StarterPlaylistRoute, in catalogue: MobileCatalogue) -> Bool {
        availableCount(for: route, in: catalogue) == route.identities.count
    }

    /// Counts levels whose source pack is installed. Opening the route checks each level fully.
    /// Fan levels also need the Classic runtime that the game data provides.
    public static func availableCount(for route: StarterPlaylistRoute, in catalogue: MobileCatalogue) -> Int {
        let runtime = ClassicFanPack.runtimeRoot(for: catalogue.portsRoot)
            .appendingPathComponent(ClassicFanMobileLibrary.engineFolder)
        let fanRuntime = FileManager.default.fileExists(atPath: runtime.path)
        var present: [String: Bool] = [:]
        return route.identities.count { identity in
            if let known = present[identity.packID] { return known }
            let found = packID(for: identity.packID).flatMap(catalogue.pack(id:)) != nil
                && (fanRuntime || !identity.packID.hasPrefix(fanPrefix))
            present[identity.packID] = found
            return found
        }
    }

    /// The route's count label: the total, or available/total when incomplete.
    public static func countLabel(for route: StarterPlaylistRoute, in catalogue: MobileCatalogue) -> String {
        let available = availableCount(for: route, in: catalogue)
        return available == route.identities.count ? "\(available)" : "\(available)/\(route.identities.count)"
    }

    public static func playlist(for route: StarterPlaylistRoute, portsRoot: URL, fanFolders: [URL] = []) throws -> MobilePlaylist {
        guard let playlist = try resolve(route, portsRoot: portsRoot, fanFolders: fanFolders).playlist else {
            throw MobileSessionError.changedLevel
        }
        return playlist
    }

    public static func resolve(_ route: StarterPlaylistRoute, portsRoot: URL, fanFolders: [URL] = []) throws -> Resolution {
        let catalogue = MobileCatalogue(portsRoot: portsRoot, fanFolders: fanFolders)
        var fans: [String: (pack: MobileContentPack, library: ClassicFanMobileLibrary)?] = [:]
        var sources: [String: (pack: MobileContentPack, library: ClassicMobileLibrary, fingerprint: String)?] = [:]
        let entries = try route.identities.map { identity -> MobileFavourites.Entry? in
            try Task.checkCancellation()
            guard identity.engine == .classic else { return nil }
            if identity.packID.hasPrefix(fanPrefix) {
                if fans[identity.packID] == nil {
                    fans[identity.packID] = packID(for: identity.packID).flatMap(catalogue.pack(id:)).flatMap { pack in
                        (try? catalogue.library(for: pack) as? ClassicFanMobileLibrary).map { (pack, $0) }
                    }
                }
                guard let (pack, library) = fans[identity.packID] ?? nil,
                      route.sourceRevisions[identity].map({ $0 == library.pack.fingerprint }) ?? true,
                      let index = library.entries.firstIndex(where: { $0.key == identity.levelID })
                else { return nil }
                return MobileFavourites.Entry(pack: pack.id, level: library.levelKey(at: index),
                    title: library.levels[index].title, sourceFingerprint: library.pack.fingerprint)
            }
            if sources[identity.packID] == nil {
                sources[identity.packID] = packID(for: identity.packID).flatMap(catalogue.pack(id:)).flatMap { pack in
                    guard let library = try? catalogue.library(for: pack) as? ClassicMobileLibrary,
                          library.dataSet.identifierKey == identity.packID,
                          let fingerprint = try? MobileContentFingerprint.digest(directory: library.directory) else { return nil }
                    return (pack, library, fingerprint)
                }
            }
            guard let source = sources[identity.packID] ?? nil,
                  let index = Int(identity.levelID.prefix(while: { $0 != ":" })),
                  source.library.levels.indices.contains(index) else { return nil }
            let level = source.library.dataSet.campaign.levels[index]
            let key = "\(index):\(level.rank):\(level.number):\(level.archiveFile):\(level.archiveSection)"
            guard key == identity.levelID else { return nil }
            return MobileFavourites.Entry(pack: source.pack.id, level: source.library.levelKey(at: index),
                title: source.library.levels[index].title, sourceFingerprint: source.fingerprint)
        }
        return Resolution(route: route, entries: entries)
    }

    private static let fanPrefix = "fan:"

    private static func packID(for sourceID: String) -> String? {
        if sourceID.hasPrefix(fanPrefix) { return String(sourceID.dropFirst(fanPrefix.count)) }
        if sourceID == StarterPlaylistCatalogue.authoredPackID { return "authored/" + GameStarterContent.identifier }
        guard let name = sourceID.split(separator: "-").first,
              let title = ClassicTitle(rawValue: String(name)) else { return nil }
        return "release/" + title.rawValue
    }
}
