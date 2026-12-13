import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaHazardTests: XCTestCase {
    func testClassicHazardsUseTheirHalfOpenTriggersWithoutSpriteArt() throws {
        let width = 92, height = 46
        let terrain = try ClassicDOSTerrain(width: width, height: height,
            solidMask: Data(repeating: 0, count: width * height), steelMask: Data(repeating: 0, count: width * height))
        let triggers: [ClassicDOSTrigger] = [
            .init(id: 2, effect: .water, bounds: .init(x1: 24, y1: 28, x2: 52, y2: 36)),
            .init(id: 1, effect: .fire, bounds: .init(x1: 64, y1: 29, x2: 85, y2: 40))
        ]
        let runtime = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 50,
            entrances: [.init(x: 8, y: 6)], triggers: triggers, maximumX: width - 1, maximumY: height - 1))
        let game: any MobileGameSession = ClassicMobileSession(simulation: runtime, levelIdentifier: "vision/hazards", levelIndex: 0)
        let regions = game.dioramaProps(in: .init(x: 0, y: 0, width: Double(width), height: Double(height)))
        XCTAssertEqual(regions.map(\.kind), [.water, .fire])
        XCTAssertEqual(regions.map(\.contact), [.init(x: 24, y: 28, width: 28, height: 8),
                                               .init(x: 64, y: 29, width: 21, height: 11)])
    }

    func testChroniclesWaterCoversExactlyTheNativeCellsInTheSection() throws {
        let width = 26, height = 19
        let attributes = (0..<(width * height)).map { index -> UInt16 in
            let x = index % width, y = index / width
            let wet = ((2..<10).contains(x) && (7..<13).contains(y))
                || ((10..<14).contains(x) && (4..<13).contains(y))
                || ((10..<14).contains(x) && (15..<17).contains(y))
            return wet ? 0x1800 : 0x1000
        }
        let runtime = try Lemmings3Runtime(configuration: .init(width: width, height: height,
            attributes: attributes, entrance: .init(x: 1, y: 2), exits: [.init(x: 17, y: 3)], total: 1))
        let game: any MobileGameSession = Lemmings3MobileSession(runtime: runtime, engineFingerprint: "chronicles",
            levelIdentifier: "vision/water", levelIndex: 0, levelFingerprint: "water")
        let view = MobileRect(x: 4, y: 6, width: 18, height: 11)
        let water = game.dioramaProps(in: view).filter { $0.kind == .water }
        XCTAssertEqual(water.map(\.bounds), [.init(x: 10, y: 6, width: 4, height: 7),
                                             .init(x: 4, y: 7, width: 6, height: 6),
                                             .init(x: 10, y: 15, width: 4, height: 2)])
        for y in 0..<height {
            for x in 0..<width {
                let point = MobilePoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                let expected = view.contains(point) && attributes[y * width + x] & 0x0800 != 0
                XCTAssertEqual(water.filter { $0.contact.contains(point) }.count, expected ? 1 : 0)
            }
        }
        XCTAssertEqual(game.dioramaProps(in: view).filter { $0.kind == .water }, water)
    }

    func testChroniclesExposesWaterOnTheCutTickAndRebuildsItAfterRestore() throws {
        let width = 56, height = 52
        var background = [UInt16](repeating: 0x1000, count: width * height)
        for y in 24..<32 {
            for x in 12..<20 { background[y * width + x] = 0x1800 }
        }
        let attributes: [UInt16] = (0..<(width * height)).map { $0 / width >= 24 ? 0x1020 : 0x1000 }
        let runtime = try Lemmings3Runtime(configuration: .init(width: width, height: height, attributes: attributes,
            entrance: .init(x: 16, y: 24), exits: [.init(x: 43, y: 23)], total: 1, releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 3, tool: .spade, x: 12, y: 16)], backgroundAttributes: background))
        let game = Lemmings3MobileSession(runtime: runtime, engineFingerprint: "chronicles",
            levelIdentifier: "vision/water-cut", levelIndex: 0, levelFingerprint: "water-cut")
        let view = MobileRect(x: 0, y: 0, width: Double(width), height: Double(height))
        game.tick()
        XCTAssertTrue(game.useTool(direction: .down, to: 0))
        XCTAssertFalse(game.dioramaProps(in: view).contains { $0.kind == .water })
        let before = try game.checkpointPayload()
        game.tick()
        let wet = game.dioramaProps(in: view).filter { $0.kind == .water }
        XCTAssertEqual(wet.map(\.bounds), [.init(x: 12, y: 24, width: 8, height: 8)])
        try game.restoreCheckpointPayload(before)
        XCTAssertFalse(game.dioramaProps(in: view).contains { $0.kind == .water })
        game.tick()
        XCTAssertEqual(game.dioramaProps(in: view).filter { $0.kind == .water }, wet)
    }
}
