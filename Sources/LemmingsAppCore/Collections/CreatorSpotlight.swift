import Foundation
import NxlvKit

public struct CreatorSpotlight: Sendable {
    public struct Level: Sendable {
        public let identity: LevelCatalogueIdentity
        public let sourceRevision: String

        fileprivate init(identity: LevelCatalogueIdentity, sourceRevision: String) {
            self.identity = identity
            self.sourceRevision = sourceRevision
        }
    }

    public let month: Int
    public let creator: String
    public let levels: [Level]

    public var monthLabel: String {
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: month / 100, month: month % 100, day: 15))
        else { return String(month) }
        var format = Date.FormatStyle.dateTime.month(.wide).year().locale(L10n.interface.locale)
        format.calendar = calendar
        return date.formatted(format)
    }

    public var title: String { "\(creator) · \(monthLabel)" }

    public static var packCredits: [String: String] {
        let pairs = published().flatMap { issue in
            issue.levels.map { ($0.identity.packID, issue.creator) }
        }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }

    public static func published(at date: Date = Date()) -> [Self] {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return [] }
        return published(in: year * 100 + month)
    }

    static func published(in month: Int) -> [Self] {
        issues.filter { $0.month <= month }.sorted { $0.month > $1.month }
    }

    private static func levels(in pack: Int, sha256: String, keys: [String]) -> [Level] {
        keys.map { key in
            Level(identity: .init(engine: .classic, packID: "fan:lldb-\(pack)", levelID: key),
                  sourceRevision: sha256)
        }
    }

    private static func fiatLemLevels(_ levels: [(id: String, revision: String)]) -> [Level] {
        levels.map {
            Level(identity: .init(engine: .neolemmix, packID: "neolemmix:e860de76be406f4b83847a74", levelID: $0.id),
                  sourceRevision: $0.revision)
        }
    }

    private static let issues: [Self] = [
        .init(month: 202612, creator: "namida", levels:
            levels(in: 551, sha256: "587fa1a85d2ce0c3d0c8b50d9fa6c23a5d224c5b100e7c364088fde33e35798e", keys: [
                "Lemmings Plus DOS Project - 02 - Mild (Part 2).dat#8",
                "Lemmings Plus DOS Project - 03 - Mild (Part 3).dat#2",
            ]) +
            levels(in: 552, sha256: "8187c19df391ea59e594bf9e4779b7ec81fb0034bc4a899ae09aee7396b3c042", keys: [
                "Lemmings Plus DOS Project - 05 - Wimpy (Part 2).dat#6",
                "Lemmings Plus DOS Project - 06 - Wimpy (Part 3).dat#8",
            ]) +
            levels(in: 553, sha256: "b9b763a725cf6c717f0c0c4ce65619cddbc0deadb2aef9acb55f1dd87b9483ec", keys: [
                "Lemmings Plus DOS Project - 07 - Medi (Part 1).dat#0",
                "Lemmings Plus DOS Project - 07 - Medi (Part 1).dat#9",
                "Lemmings Plus DOS Project - 08 - Medi (Part 2).dat#0",
                "Lemmings Plus DOS Project - 08 - Medi (Part 2).dat#3",
                "Lemmings Plus DOS Project - 08 - Medi (Part 2).dat#4",
                "Lemmings Plus DOS Project - 08 - Medi (Part 2).dat#9",
                "Lemmings Plus DOS Project - 09 - Medi (Part 3).dat#7",
            ]) +
            levels(in: 554, sha256: "bc6910d89e3d4625677d173dd9289ac64e19378a58c5ae9c2f2285875fdfeede", keys: [
                "Lemmings Plus DOS Project - 11 - Danger (Part 2).dat#1",
                "Lemmings Plus DOS Project - 12 - Danger (Part 3).dat#9",
            ])
        ),
        .init(month: 202701, creator: "mobius", levels:
            levels(in: 202, sha256: "75635bedda453a25eb6cb4d566ad8e6d7d6a3ef60c70ebe1fbe8e7fba955d16d", keys: [
                "Roundabout.lvl#-1",
                "LemmingsInArms.lvl#-1",
                "hard to port!.lvl#-1",
                "PlanB.lvl#-1",
                "LemmingsInMotion.lvl#-1",
                "Jacob's Ladder.lvl#-1",
                "Askesis.lvl#-1",
                "fearfulSymmetry.lvl#-1",
                "theExitIsRightThere!.lvl#-1",
            ]) +
            levels(in: 411, sha256: "6bb5948b6af1a7cd9f6ccbee0c2d6d304cb3341e3e05072c97307856d260208c", keys: [
                "mobius05.dat#1",
            ])
        ),
        .init(month: 202702, creator: "Pieuw & Dodochacalo", levels: fiatLemLevels([
            ("x4EC853A34EC853A3", "208f48a73faf623f382f292c4b0fd39e6d3798fb8c398a704eb3bfb833c9f295"), // Haute Voltige
            ("x301654521B67F496", "c64998beb17dab7a7f3c14b17b41f83dcf3acffa6ead5acc1fece872e873bfea"), // Sandstones May Break My Bones
            ("x6B3C93A26B3C93A2", "fe5cd2db73b738991ab3b01c54212a2406b4172d3d910206cb0506a6369e6412"), // Release the Kraken
            ("x4D0C9E774D0C9E77", "fad0980a02a8573acd777d61ae60203bfda4db808b70700957208e9603d677b5"), // Paucity
            ("xB40980B4B40980B4", "d781fe3fbade2e7d0c108ee5e790fcbf35405782db61336cc75b8b2d4c1b2cb5"), // Fire & Blood
            ("xA6E8C49BA6E8C49B", "c20d48201e4ac22ae750f1abecc863f727acd2df0628aa53f1984d98119ae4b2"), // Paved With Good Intentions
            ("x33EF751253EB0A84", "af36c1cb389d9226df5fa6e97db31cc95149347af89074aa5bbd1f1fd93f8f77"), // Blood & Fire
            ("xCF960570CF960570", "31e80fea2d3ddde97d974612e865e8e5081acd3f3b2f22f490589756845191c8"), // 20,000 Lems Under the Sea
            ("x471087C3471087C3", "15d536b095dd48ee06c3f64de340d9b2b9f6b92850f362285e3819233216b306"), // Razing the Foundations
            ("x5A2819D27BF3FD86", "c1c5c86dfe373fe82a419c2d42af9d0c1c818bf32559405952b3faa2f17bda06"), // Pizza Party
            ("xD40E7BCCD40E7BCC", "8bb50e352d9ac6ee3032dd461156a495d7056cad0760f4503da6d4782187aba2"), // Forbidden Friendship
            ("x5493FF6A488DD0FC", "7a7da4c93c6f350c7b9be6940850436626418fd4ae8603432810ade5711bf7a8"), // Itinéraire Touristique
        ])),
    ]
}
