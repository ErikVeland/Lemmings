import Foundation
import NxlvKit

public struct StarterPlaylistRoute: Identifiable, Sendable {
    public enum Kind: Sendable { case collection, tinyJourney }

    public let id: UUID
    public let key: String
    public let kind: Kind
    public let identities: [LevelCatalogueIdentity]
    /// Fan levels are pinned to their archive, so a changed pack cannot swap the level.
    public let sourceRevisions: [LevelCatalogueIdentity: String]

    public var poolID: String { "starter-playlist-v1:" + key }

    public var title: String {
        switch key {
        case "first-shift": L10n.text("First Shift")
        case "permit-to-build": L10n.text("Permit to Build")
        case "below-street-level": L10n.text("Below Street Level")
        case "open-starter": L10n.text("Open Starter")
        case "tame": L10n.text("The Tame Shift")
        case "holiday-fun": L10n.text("Holiday Fun")
        case "practical-jokes": L10n.text("Practical Jokes")
        default: key
        }
    }

    fileprivate init(id: String, key: String, kind: Kind, identities: [LevelCatalogueIdentity],
                     sourceRevisions: [LevelCatalogueIdentity: String] = [:]) {
        self.id = UUID(uuidString: id)!
        self.key = key
        self.kind = kind
        self.identities = identities
        self.sourceRevisions = sourceRevisions
    }

    public func matches(_ entries: [LevelPlaylistEntry]) -> Bool {
        entries.map(\.identity) == identities
    }

    public func playlist(resolving resolve: (LevelCatalogueIdentity) -> LevelPlaylistEntry?) -> LevelPlaylist? {
        resolution(resolving: resolve).playlist
    }

    /// Resolves every level and keeps the missing ones, so the route can show them greyed out.
    public func resolution(resolving resolve: (LevelCatalogueIdentity) -> LevelPlaylistEntry?) -> StarterPlaylistResolution {
        let slots = identities.map { identity -> StarterPlaylistResolution.Slot in
            guard let entry = resolve(identity), entry.identity == identity,
                  sourceRevisions[identity].map({ $0 == entry.sourceRevision }) ?? true else { return .missing(identity) }
            return .available(entry)
        }
        return StarterPlaylistResolution(route: self, slots: slots)
    }

    /// The label for a level whose source is absent: its rank and number, and the game or origin.
    public static func placeholder(for identity: LevelCatalogueIdentity) -> (title: String, source: String) {
        if identity.packID.hasPrefix("fan:") {
            let parts = identity.levelID.split(separator: "#", maxSplits: 1)
            let file = ((parts.first.map(String.init) ?? identity.levelID) as NSString).deletingPathExtension
            let section = parts.count == 2 ? Int(parts[1]) ?? -1 : -1
            return (section >= 0 ? "\(file) \(section + 1)" : file, identity.originLabel)
        }
        let fields = identity.levelID.split(separator: ":")
        let title = fields.count > 2 ? "\(fields[1]) \(fields[2])" : identity.levelID
        let release = identity.packID.split(separator: "-").first.map(String.init) ?? ""
        return (title, ClassicTitle(rawValue: release)?.displayName ?? identity.originLabel)
    }

    public func run(playlist: LevelPlaylist) throws -> LevelSequenceRun {
        guard playlist.id == id, matches(playlist.entries) else { throw LevelPlaylistError.invalidSequence }
        return try LevelSequenceRun.playlist(playlist, pool: .init(id: poolID, summary: title))
    }
}

/// A starter route with each level resolved against the installed content.
public struct StarterPlaylistResolution: Sendable {
    public enum Slot: Sendable {
        case available(LevelPlaylistEntry)
        case missing(LevelCatalogueIdentity)

        public var entry: LevelPlaylistEntry? {
            if case let .available(entry) = self { return entry }
            return nil
        }
    }

    public let route: StarterPlaylistRoute
    public let slots: [Slot]

    public var availableCount: Int { slots.count { $0.entry != nil } }
    public var isComplete: Bool { availableCount == slots.count }
    /// Official levels are missing, so the game asset download can complete the route.
    public var needsOfficialData: Bool {
        slots.contains { if case let .missing(identity) = $0 { !identity.packID.hasPrefix("fan:") } else { false } }
    }
    /// The count shown beside the route title: the total, or available/total when incomplete.
    public var countLabel: String {
        isComplete ? "\(slots.count)" : "\(availableCount)/\(slots.count)"
    }
    public var playlist: LevelPlaylist? {
        guard isComplete else { return nil }
        return try? LevelPlaylist(id: route.id, name: route.title, entries: slots.compactMap(\.entry))
    }
}

public enum StarterPlaylistCatalogue {
    /// The scanned catalogue ID for the verified project-authored levels.
    public static let authoredPackID = "scanned-LEVEL-3"

    private static let classicPackID = "lemmings-LEVEL-120"
    private static let ohNoPackID = "ohNoMoreLemmings-DLVEL-100"
    private static let fun = ClassicCampaignDefinition.originalDOSLemmings.ranks[0]
    private static let tame = ClassicCampaignDefinition.ohNoMoreLemmings.ranks[0]

    public static let routes: [StarterPlaylistRoute] = [
        .init(id: "F9811767-1383-4DDC-AA01-000000000001", key: "first-shift", kind: .tinyJourney,
            identities: classic([1, 2, 3])),
        .init(id: "F9811767-1383-4DDC-AA01-000000000002", key: "permit-to-build", kind: .tinyJourney,
            identities: classic([5, 7]) + ohNo([14])),
        .init(id: "F9811767-1383-4DDC-AA01-000000000003", key: "below-street-level", kind: .tinyJourney,
            identities: ohNo([4, 6, 10, 17])),
        .init(id: "F9811767-1383-4DDC-AA01-000000000004", key: "open-starter", kind: .tinyJourney,
            identities: (0..<3).map { identity(pack: authoredPackID, rank: "All", index: $0, archive: 0, section: $0) }),
        .init(id: "F9811767-1383-4DDC-AA01-000000000005", key: "tame", kind: .collection,
            identities: ohNo(Array(1...tame.order.count))),
        .init(id: "F9811767-1383-4DDC-AA01-000000000006", key: "holiday-fun", kind: .collection,
            identities: holidayFun),
        .init(id: "F9811767-1383-4DDC-AA01-000000000007", key: "practical-jokes", kind: .collection,
            identities: practicalJokes.map(\.identity),
            sourceRevisions: Dictionary(uniqueKeysWithValues: practicalJokes.compactMap { level in
                level.revision.map { (level.identity, $0) }
            })),
    ]

    /// Allow locked levels only in the complete ordered route from this catalogue.
    public static func permitsLocked(_ entry: LevelPlaylistEntry, in run: LevelSequenceRun) -> Bool {
        guard run.algorithm == nil, run.seed == nil,
              let route = routes.first(where: { $0.poolID == run.pool.id && run.source == .playlist($0.id) }),
              route.matches(run.entries) else { return false }
        return run.entries.contains(entry)
    }

    private static func classic(_ numbers: [Int]) -> [LevelCatalogueIdentity] {
        orderedRank(numbers, pack: classicPackID, rank: fun)
    }

    private static func ohNo(_ numbers: [Int]) -> [LevelCatalogueIdentity] {
        orderedRank(numbers, pack: ohNoPackID, rank: tame)
    }

    private static func orderedRank(_ numbers: [Int], pack: String, rank: ClassicRankDefinition) -> [LevelCatalogueIdentity] {
        numbers.map { number in
            let index = number - 1
            let reference = abs(rank.order[index])
            return identity(pack: pack, rank: rank.name, index: index, archive: reference / 10, section: reference % 10)
        }
    }

    /// Official joke levels from the Lemmings Forums thread "Joke levels in the
    /// oficial saga" (topic 7727), in release order. Compression Method 1 follows
    /// its set-up, Easy when you know how. Port-exclusive levels use the bundled
    /// fan conversions, pinned to the archive SHA-256.
    private static let practicalJokes: [(identity: LevelCatalogueIdentity, revision: String?)] =
        (campaignLevels(.originalDOSLemmings, pack: classicPackID, [("Fun", 17), ("Taxing", 6)])
            + campaignLevels(.ohNoMoreLemmings, pack: ohNoPackID, [("Crazy", 11), ("Wild", 10), ("Wild", 12)])
        ).map { ($0, nil) } + [
            (fan(492, "Genesis Present.dat#15"), "52c417ec72a99555caa15c1fb308a618759532d2059baefca16c67417d0a5c2c"),
            (.init(engine: .classic, packID: "holidayLemmings1993-MACLEVL-32", levelID: "18:Blizzard:3:6:2"), nil),
            (.init(engine: .classic, packID: "holidayLemmings1994-MACLEVL-32", levelID: "21:Hail:6:2:5"), nil),
            (fan(218, "PSP Special2.dat#1"), "ff0843de66881e067975462288b74fefcbf0f28e63b1e47e026cd8232ebfcf53"),
        ]

    private static func fan(_ pack: Int, _ key: String) -> LevelCatalogueIdentity {
        .init(engine: .classic, packID: "fan:lldb-\(pack)", levelID: key)
    }

    /// Catalogue level IDs count from the start of the campaign, not the rank.
    private static func campaignLevels(_ campaign: ClassicCampaignDefinition, pack: String,
                                       _ levels: [(rank: String, number: Int)]) -> [LevelCatalogueIdentity] {
        levels.map { rankName, number in
            let position = campaign.ranks.firstIndex { $0.name == rankName }!
            let rank = campaign.ranks[position]
            let offset = campaign.ranks[..<position].reduce(0) { $0 + $1.order.count }
            let reference = abs(rank.order[number - 1])
            return .init(engine: .classic, packID: pack,
                levelID: "\(offset + number - 1):\(rank.name):\(number):\(reference / 10):\(reference % 10)")
        }
    }

    private static let holidayFun: [LevelCatalogueIdentity] = [
        ("xmasLemmings1991-LEVEL-4", "Xmas", 0, 4),
        ("xmasLemmings1992-LEVEL-4", "Xmas", 0, 4),
        ("holidayLemmings1993-MACLEVL-32", "Flurry", 4, 16),
        ("holidayLemmings1994-MACLEVL-32", "Frost", 0, 16),
    ].flatMap { pack, rank, firstArchive, count in
        (0..<count).map { index in
            identity(pack: pack, rank: rank, index: index, archive: firstArchive + index / 8, section: index % 8)
        }
    }

    private static func identity(pack: String, rank: String, index: Int, archive: Int, section: Int) -> LevelCatalogueIdentity {
        .init(engine: .classic, packID: pack, levelID: "\(index):\(rank):\(index + 1):\(archive):\(section)")
    }
}
