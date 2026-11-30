import Foundation
import NxlvKit

public struct CreatorSpotlight: Sendable {
    public struct Level: Sendable {
        public let packID: String
        public let key: String
        public let archiveSHA256: String

        public var identity: LevelCatalogueIdentity {
            .init(engine: .classic, packID: "fan:" + packID, levelID: key)
        }

        fileprivate init(_ pack: Int, _ key: String, _ archiveSHA256: String) {
            packID = "lldb-\(pack)"
            self.key = key
            self.archiveSHA256 = archiveSHA256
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

    public static func published(at date: Date = Date()) -> [Self] {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return [] }
        return published(in: year * 100 + month)
    }

    static func published(in month: Int) -> [Self] {
        issues.filter { $0.month <= month }.sorted { $0.month > $1.month }
    }

    private static func levels(in pack: Int, sha256: String, keys: [String]) -> [Level] {
        keys.map { Level(pack, $0, sha256) }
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
    ]
}
