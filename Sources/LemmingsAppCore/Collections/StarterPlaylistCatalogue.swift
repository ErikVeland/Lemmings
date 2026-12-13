import Foundation
import NxlvKit

public struct StarterPlaylistRoute: Identifiable, Sendable {
    public enum Kind: Sendable { case collection, tinyJourney }

    public let id: UUID
    public let key: String
    public let kind: Kind
    public let identities: [LevelCatalogueIdentity]
    /// A seasonal route that leads the playlist library and links to its player-supplied pack.
    public let promotion: StarterPlaylistPromotion?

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
        case "forum-favourites": L10n.text("Forum Favourites")
        case "holiday-lemmings-2024": L10n.text("Holiday Lemmings 2024")
        default: key
        }
    }

    fileprivate init(id: String, key: String, kind: Kind, identities: [LevelCatalogueIdentity],
                     promotion: StarterPlaylistPromotion? = nil) {
        self.id = UUID(uuidString: id)!
        self.key = key
        self.kind = kind
        self.identities = identities
        self.promotion = promotion
    }

    public func matches(_ entries: [LevelPlaylistEntry]) -> Bool {
        entries.map(\.identity) == identities
    }

    public func playlist(resolving resolve: (LevelCatalogueIdentity) -> LevelPlaylistEntry?) -> LevelPlaylist? {
        var entries: [LevelPlaylistEntry] = []
        for identity in identities {
            guard let entry = resolve(identity), entry.identity == identity else { return nil }
            entries.append(entry)
        }
        return try? LevelPlaylist(id: id, name: title, entries: entries)
    }

    public func run(playlist: LevelPlaylist) throws -> LevelSequenceRun {
        guard playlist.id == id, matches(playlist.entries) else { throw LevelPlaylistError.invalidSequence }
        return try LevelSequenceRun.playlist(playlist, pool: .init(id: poolID, summary: title))
    }
}

public struct StarterPlaylistPromotion: Sendable {
    /// The release thread where players download the pack.
    public let sourcePage: URL

    /// The holiday season: December through Twelfth Night, 6 January.
    public func isActive(at date: Date = Date()) -> Bool {
        let day = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        return day.month == 12 || (day.month == 1 && (day.day ?? 0) <= 6)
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
            identities: practicalJokes),
        .init(id: "F9811767-1383-4DDC-AA01-000000000008", key: "forum-favourites", kind: .collection,
            identities: forumFavourites),
        .init(id: "F9811767-1383-4DDC-AA01-000000000009", key: "holiday-lemmings-2024", kind: .collection,
            identities: holidayLemmings2024,
            promotion: .init(sourcePage: URL(string: "https://www.lemmingsforums.net/index.php?topic=6954.0")!)),
    ]

    /// The route the playlist library leads with at this date, if any.
    public static func promoted(at date: Date = Date()) -> StarterPlaylistRoute? {
        routes.first { $0.promotion?.isActive(at: date) == true }
    }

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
    /// its set-up, Easy when you know how.
    private static let practicalJokes: [LevelCatalogueIdentity] =
        campaignLevels(.originalDOSLemmings, pack: classicPackID, [("Fun", 17), ("Taxing", 6)])
        + campaignLevels(.ohNoMoreLemmings, pack: ohNoPackID, [("Crazy", 11), ("Wild", 10), ("Wild", 12)])
        + [
            .init(engine: .classic, packID: "holidayLemmings1993-MACLEVL-32", levelID: "18:Blizzard:3:6:2"),
            .init(engine: .classic, packID: "holidayLemmings1994-MACLEVL-32", levelID: "21:Hail:6:2:5"),
        ]

    /// Bundled favourites from the Lemmings Forums thread "whats your least fav
    /// and most fav level from every lemmings game" (topic 7672), in release
    /// order. The NES favourites are not bundled. Console levels come from the
    /// NeoLemmix Original Lemmings pack (ExtraLevels).
    private static let forumFavourites: [LevelCatalogueIdentity] =
        campaignLevels(.originalDOSLemmings, pack: classicPackID,
            [("Tricky", 24), ("Mayhem", 3), ("Mayhem", 5), ("Mayhem", 13), ("Mayhem", 20)])
        + campaignLevels(.ohNoMoreLemmings, pack: ohNoPackID, [("Tame", 4)])
        + [
            "xBCC8E6BDBCC8E6BD", // Genesis 35, Let's get together.
            "x9AEB532E9AEB532E", // Genesis 47, Lemmings' Ark
            "x8C558D4E8C558D4E", // Present 24, Everyone's a hard nut.
            "xA1828ED4A1828ED4", // Present 28, Which one are you trying to get?
            "xFE6702F0FE6702F0", // Present 29, Private room available
            "xAD3DAF31AD3DAF31", // Present 30, Final impediment
            "xE7E2F009E7E2F009", // Sunsoft 30, Fall and no life (Part Two)
        ].map { .init(engine: .neolemmix, packID: originalLemmingsNeoPackID, levelID: $0) }

    /// Holiday Lemmings 2024 by Bradley J (Mobiethian) and Armani, Lemmings Forums
    /// topic 6954: Night then Daytime, in pack order. Players download the pack
    /// and its community styles; the app does not bundle them.
    private static let holidayLemmings2024: [LevelCatalogueIdentity] = [
            "x460722091E134605", // Night 1, Sky Castle
            "x1A08EC1933C72CDD", // Night 2, Lems Are Playing Freeze Tag!
            "x3A3259D87BDCAF77", // Night 3, Choo Choo, Santa!
            "x742CB81533DB6EC9", // Night 4, Christmas Tree Hunting
            "x0903F95A79FC6C85", // Night 5, Lemmingland Falls
            "x5D41420C4C20450D", // Night 6, Silent Night, Holy Night
            "x783E0E1A77A744D8", // Night 7, Lighter Than a Snowflake
            "x258A4F2954F342BD", // Night 8, Uphill Sled Ride
            "x2092F3C215606F7C", // Night 9, Rocky Road
            "x77B3FC4E282EB589", // Night 10, Party Time!
            "x26742A1A2CB3C40E", // Night 11, 23:58:30 12/24
            "x5035BD18710E8007", // Night 12, Lost and Found
            "x692E3EE90FF09092", // Night 13, Claustrophobia 2
            "x481ED8F4269D085A", // Night 14, The Wacky Workshop
            "x2D8035420B2EFA51", // Night 15, Happy New Year!
            "x263C32EB3ADC355A", // Night 16, All I Want For Christmas is...
            "x27E7CBEB1B92182E", // Night 17, Living in a Fairy Tale
            "x6D33D9147245E779", // Night 18, The Lem Is Home Alone
            "x4B6DFA6A3BF4B629", // Night 19, Elfville
            "x06BFE5284F6DC7EC", // Night 20, The Christmas Cave
            "x26D2F3FF4CA61D1A", // Night 21, Azure Ice
            "x664A39E60B1534B3", // Night 22, Night of the Christmas Crystals
            "x76E6B14D18614B2F", // Night 23, Moondance
            "x5F15446E05FF1039", // Night 24, Nothing Was Stirring, Not Even a Mouse
            "x2EB3AEF01636764F", // Night 25, The Bear Necessities
            "x31CCB4E60F78E50F", // Daytime 1, Walking Bearfoot in Snow
            "path:2 daytime/wake me up when it's christmas.nxlv", // Daytime 2, Wake Me Up When It's Christmas
            "x19D452D1292E11D3", // Daytime 3, Do The Polar Plunge!
            "path:2 daytime/angels we have heard on high.nxlv", // Daytime 4, Angels We Have Heard On High
            "x740142320E55E288", // Daytime 5, Your Gifts Are Over There
            "x10DADD694F7514D3", // Daytime 6, Skating on Thin Ice
            "x4B58A23C313F844F", // Daytime 7, Bank Holiday
            "x6564468F1D72A2F9", // Daytime 8, Fluffy Snow vs Rock Hard Ice
            "x075504B24C68EB1E", // Daytime 9, Amphibious Operations
            "x76A850D71D8FBC95", // Daytime 10, Good Morning, Lovely Lemmings!
            "x17BE6E475691AC33", // Daytime 11, Oh, Snow You Didn't!
            "x62563C29100D04C7", // Daytime 12, Santa and Elf Toy Manufacturing Co.
            "x4309412E7009FA52", // Daytime 13, The Island of Misfit Toys
            "x7899B4BD1111E1A0", // Daytime 14, Sky Shield
            "x108CBC0E78F11BA3", // Daytime 15, Roller Coaster Mountain
            "x4633475B68ED7395", // Daytime 16, Mele Kalikimaka
            "x4270F7EF1F17E87B", // Daytime 17, Like a Snowman Inside a Fridge
            "x5AB413F56638CE18", // Daytime 18, INside OUT
            "x21E8342C655791CE", // Daytime 19, Louie Lemming's Candy Factory
            "x68A5A4032F9B3528", // Daytime 20, Watch Your Step!
            "x67D2823954E7BC6C", // Daytime 21, The Lem Is Lost In The City
            "x7D9E96FB1F5D6388", // Daytime 22, Warm Cozy Basement
            "x00A9D6EF0CC90C14", // Daytime 23, Constructus Interruptus
            "x79F190AE4C892061", // Daytime 24, Where Angels Dwell
            "x3D9EE5FF52FB25D3", // Daytime 25, And They Lived Happily Ever After
    ].map { .init(engine: .neolemmix, packID: holidayLemmings2024NeoPackID, levelID: $0) }

    /// NeoLemmixPackLibrary ID for "Holiday Lemmings 2024" by "by Mobiethian and Armani".
    private static let holidayLemmings2024NeoPackID = "neolemmix:a77dd848852e3d510dae7b98"

    /// NeoLemmixPackLibrary ID for "Original Lemmings" by DMA Design.
    private static let originalLemmingsNeoPackID = "neolemmix:0a3060938231e8a564672939"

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
