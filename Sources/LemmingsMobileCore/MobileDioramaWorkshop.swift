import Foundation
import NxlvKit

public enum MobileDioramaWorkshop {
    public static let levels = [
        MobileLevelSummary(index: 0, rank: "Workshop", number: 1, title: L10n.text("The Clay Cut")),
        MobileLevelSummary(index: 1, rank: "Workshop", number: 2, title: L10n.text("Across the Gap"))
    ]

    public static func open(index: Int) throws -> MobileLevelContent {
        guard levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let summary = levels[index]
        let dig = index == 0
        let draw = ClassicDrawProperties(isUpsideDown: false, noOverwrite: false, onlyOverwrite: false, isErase: false)
        func tile(_ id: Int, _ x: Int, _ y: Int) -> ClassicTerrainPlacement {
            .init(x: x, y: y, id: id, draw: draw)
        }
        func floor(_ range: Range<Int>, y: Int) -> [ClassicTerrainPlacement] {
            range.map { tile(0, $0 * 16, y) }
        }
        let terrain = dig
            ? [tile(2, 32, 64), tile(4, 10, 23), tile(4, 306, 65), tile(5, 9, 9), tile(3, 16, 113)]
            : floor(1..<8, y: 112) + [tile(6, 128, 112)] + floor(9..<21, y: 109)
        let level = try ClassicLevel(data: Data(repeating: 0, count: ClassicLevel.recordSize),
            propertiesOverride: .init(title: dig ? "The Clay Cut" : "Across the Gap", releaseRate: dig ? 35 : 1,
                lemmingCount: 8, saveRequirement: 8, timeLimitMinutes: 4,
                skills: [dig ? .digger : .builder: dig ? 2 : 5]),
            steelOverride: [], terrainOverride: terrain,
            objectsOverride: [
                .init(slot: 0, x: 59, y: dig ? 23 : 69, id: 1, draw: draw),
                .init(slot: 1, x: 286, y: dig ? 89 : 85, id: 0, draw: draw)
            ])
        return try ClassicMobileSession.makeContent(
            summary: summary, level: level, ground: OpenStarterContent.makeDioramaGroundSet(),
            special: nil, assets: nil, mechanics: .init(title: nil, rank: "Workshop"),
            objectSemantics: .dos, levelIdentifier: "vision/workshop/\(index)", levelIndex: index)
    }
}
