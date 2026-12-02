import Foundation
import LemmingsAppCore
import NxlvKit

public enum MobileCommunityPlaylistContent {
    public static let neoPrefix = "community-neo/"

    public static func neoEntry(_ level: CommunityPlaylist.Level) -> MobileFavourites.Entry {
        .init(pack: neoPrefix + level.identity.packID, level: level.identity.levelID,
              title: level.levelName, sourceFingerprint: level.sourceRevision)
    }
    public static func publication(_ entries: [MobileFavourites.Entry], catalogue: MobileCatalogue) throws -> [CommunityPlaylist.Level] {
        var libraries: [String: (MobileContentPack, any MobileGameLibrary)] = [:]
        return try entries.map { entry in
            try Task.checkCancellation()
            if libraries[entry.pack] == nil, let pack = catalogue.pack(id: entry.pack) {
                libraries[entry.pack] = (pack, try catalogue.library(for: pack))
            }
            guard let (pack, library) = libraries[entry.pack],
                  let index = library.levels.indices.first(where: { library.levelKey(at: $0) == entry.level }) else {
                throw CommunityPlaylistError.contentUnavailable
            }
            let level = try publishedLevel(at: index, pack: pack, library: library, catalogue: catalogue)
            guard MobileListLibrary.matchesSource(entry, library: library) else { throw CommunityPlaylistError.contentUnavailable }
            return level
        }
    }

    public static func localEntries(_ levels: [CommunityPlaylist.Level], catalogue: MobileCatalogue) throws -> [MobileFavourites.Entry] {
        let matched = matchingEntries(levels, catalogue: catalogue).compactMap { $0 }
        try Task.checkCancellation()
        guard matched.count == levels.count else { throw CommunityPlaylistError.contentUnavailable }
        return matched
    }

    public static func matchingEntries(_ levels: [CommunityPlaylist.Level], catalogue: MobileCatalogue) -> [MobileFavourites.Entry?] {
        var libraries: [LevelCatalogueIdentity: (MobileContentPack, any MobileGameLibrary)] = [:]
        func resolve(_ level: CommunityPlaylist.Level) throws -> MobileFavourites.Entry {
            try Task.checkCancellation()
            let identity = level.identity
            guard identity.engine == .classic else { throw CommunityPlaylistError.contentUnavailable }
            let key = LevelCatalogueIdentity(engine: identity.engine, packID: identity.packID, levelID: "")
            if libraries[key] == nil {
                let pack = identity.packID == StarterPlaylistCatalogue.authoredPackID
                    ? catalogue.pack(id: "authored/" + GameStarterContent.identifier)
                    : MobileJourneyLibrary.sourcePack(for: identity, in: catalogue)
                if let pack { libraries[key] = (pack, try catalogue.library(for: pack)) }
            }
            guard let (pack, library) = libraries[key] else { throw CommunityPlaylistError.contentUnavailable }
            let index: Int?
            if let fan = library as? ClassicFanMobileLibrary {
                index = fan.entries.firstIndex { $0.key == identity.levelID }
            } else {
                index = Int(identity.levelID.prefix(while: { $0 != ":" }))
            }
            guard let index, library.levels.indices.contains(index) else { throw CommunityPlaylistError.contentUnavailable }
            let actual = try publishedLevel(at: index, pack: pack, library: library, catalogue: catalogue)
            guard actual.identity == identity, actual.sourceRevision == level.sourceRevision else {
                throw CommunityPlaylistError.contentUnavailable
            }
            let fingerprint: String
            if let fan = library as? ClassicFanMobileLibrary { fingerprint = fan.pack.fingerprint }
            else if let stock = library as? ClassicMobileLibrary { fingerprint = try MobileContentFingerprint.digest(directory: stock.directory) }
            else { throw CommunityPlaylistError.contentUnavailable }
            return .init(pack: pack.id, level: library.levelKey(at: index), title: library.levels[index].title,
                         sourceFingerprint: fingerprint)
        }
        return levels.map { try? resolve($0) }
    }

    private static func publishedLevel(at index: Int, pack: MobileContentPack, library: any MobileGameLibrary,
                                       catalogue: MobileCatalogue) throws -> CommunityPlaylist.Level {
        let identity: LevelCatalogueIdentity
        let revision: String
        if let fan = library as? ClassicFanMobileLibrary {
            identity = .init(engine: .classic, packID: "fan:" + pack.id, levelID: fan.entries[index].key)
            revision = fan.pack.fingerprint
        } else if let stock = library as? ClassicMobileLibrary {
            let dataSet = stock.dataSet
            let packID: String
            if GameStarterContent.isStarter(directory: stock.directory) {
                packID = StarterPlaylistCatalogue.authoredPackID
            } else {
                packID = ClassicSourceIdentity.canonicalAlias(for: dataSet, directory: stock.directory)?.packID ?? dataSet.identifierKey
            }
            let level = dataSet.campaign.levels[index]
            identity = .init(engine: .classic, packID: packID,
                             levelID: "\(index):\(level.rank):\(level.number):\(level.archiveFile):\(level.archiveSection)")
            let file = catalogue.portsRoot.appendingPathComponent("source-revisions.json")
            let staged = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
            let stagedTitle = dataSet.title.flatMap { staged?[$0.rawValue] }
            guard let found = staged?[packID] ?? stagedTitle
                    ?? ClassicSourceRevision.bundledCampaign(dataSet.title, root: stock.directory) else {
                throw CommunityPlaylistError.contentUnavailable
            }
            revision = found
        } else {
            throw CommunityPlaylistError.contentUnavailable
        }
        return .init(identity: identity, sourceRevision: revision, packName: pack.title, levelName: library.levels[index].title)
    }
}
