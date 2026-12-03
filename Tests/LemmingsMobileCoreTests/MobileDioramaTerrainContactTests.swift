import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaTerrainContactTests: XCTestCase {
    func testNeoLemmixKeepsStaggeredBuildersSeparateThroughCheckpointReplay() throws {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 64) }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 2, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 50, y: 64), direction: .left),
                                .init(position: .init(x: 56, y: 64))], skills: [.builder: .finite(2)]))
        let game = neo(engine)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 1))

        for _ in 0..<7 { game.tick() }
        let before = try XCTUnwrap(game.dioramaTerrain)
        game.tick()
        let first = try changed(game, from: before, worker: 0, action: "building")
        XCTAssertEqual(first.facing, -1)
        XCTAssertEqual(first.frame, 9)
        XCTAssertEqual(game.dioramaActors.first { $0.id == 1 }?.action, "building")
        let afterFirst = try XCTUnwrap(game.dioramaTerrain)
        game.tick()
        let second = try changed(game, from: afterFirst, worker: 1, action: "building")
        XCTAssertLessThan(first.x, second.x)
        let data = try game.checkpointPayload()
        let reopened = neo(engine)
        try reopened.restoreCheckpointPayload(data)
        XCTAssertEqual(reopened.dioramaTerrainContacts, game.dioramaTerrainContacts)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertEqual(reopened.dioramaTerrainContacts.last, first)

        var checkpoint = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var savedState = try XCTUnwrap(checkpoint["simulation"] as? [String: Any])
        savedState.removeValue(forKey: "terrainContacts")
        checkpoint["simulation"] = savedState
        try reopened.restoreCheckpointPayload(JSONSerialization.data(withJSONObject: checkpoint))
        XCTAssertEqual(reopened.dioramaTerrainContacts, game.dioramaTerrainContacts)

        let together = neo(engine)
        XCTAssertTrue(together.assign(control: 0, to: 0))
        XCTAssertTrue(together.assign(control: 0, to: 1))
        for _ in 0..<9 { together.tick() }
        XCTAssertEqual(together.dioramaTerrainContacts.map(\.lemmingID), [0, 1])
        XCTAssertTrue(together.dioramaTerrainContacts.allSatisfy { $0.tick == together.snapshot.tick })
    }

    func testNeoLemmixDiggerReportsTheSteelCellAfterItsLastCut() throws {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<terrain.width {
            terrain.setSolid(true, x: x, y: 64)
            terrain.setSolid(true, x: x, y: 65)
            terrain.setSteel(true, x: x, y: 65)
        }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 50, y: 64))], skills: [.digger: .finite(1)]))
        let game = NeoLemmixMobileSession(simulation: engine, controls: [.digger], engineFingerprint: "neo",
                                         levelIdentifier: "vision/cut", levelIndex: 0, levelFingerprint: "fixture")
        XCTAssertTrue(game.assign(control: 0, to: 0))
        game.tick()
        XCTAssertEqual(game.dioramaActors.first?.action, "walking")
        XCTAssertEqual(game.dioramaTerrainContacts.map(\.outcome), [.cut, .steel])
        let strike = try XCTUnwrap(game.dioramaTerrainContacts.last)
        XCTAssertEqual(strike.action, "digging")
        XCTAssertEqual(strike.x, 50)
        XCTAssertEqual(strike.y, 65)
        XCTAssertEqual(strike.pixelCount, 0)
        XCTAssertEqual(game.dioramaTerrain?.solid[65 * terrain.width + 50], 1)
    }

    func testClassicDigStaysOnTheCommittedCellAfterAnInputAndRestore() throws {
        let width = 128, height = 96
        let solid = Data((0..<(width * height)).map { $0 / width >= 64 ? UInt8(1) : 0 })
        let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                            steelMask: Data(repeating: 0, count: solid.count))
        let engine = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 50, entrances: [.init(x: 50, y: 60)],
            initialSkills: [.digger: 1], maximumX: width - 1, maximumY: height - 1))
        let game = classic(engine)
        for _ in 0..<120 where game.dioramaActors.first?.action != "walking" { game.tick() }
        let id = try XCTUnwrap(game.dioramaActors.first?.id)
        let slot = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .digger))
        XCTAssertTrue(game.assign(control: slot, to: id))
        let before = try XCTUnwrap(game.dioramaTerrain)
        game.tick()
        let contact = try changed(game, from: before, worker: id, action: "digging")
        XCTAssertEqual(contact.outcome, .cut)
        XCTAssertTrue(game.adjustReleaseRate(by: 1))
        XCTAssertEqual(game.dioramaTerrainContacts.last, contact)
        let reopened = classic(engine)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaTerrainContacts.last, contact)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertTrue(reopened.dioramaTerrainContacts.isEmpty)
    }

    func testTribesKeepsTheDiggerStrokeOnTheTickItStartsFalling() throws {
        let width = 128, height = 96
        let solid = (0..<(width * height)).map { $0 / width == 64 }
        let tile = Lemmings2SpriteFrame(x: 4, y: 2, width: 9, height: 1,
                                       pixels: Array(repeating: 7, count: 9), opaque: Array(repeating: true, count: 9))
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        let runtime = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 6 : 0 }, solid: solid, palette: .init(repeating: 255, count: 1_024),
            entrance: .init(x: 50, y: 60, width: 1, height: 1), exits: [.init(x: 115, y: 60, width: 8, height: 9)],
            skills: [.digger], supplies: [1], total: 1, timeLimit: 120, releaseInterval: 100,
            terrainMasks: masks, firstReleaseTick: 1))
        let game = Lemmings2MobileSession(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/cut",
                                         levelIndex: 0, levelFingerprint: "fixture")
        for _ in 0..<14 where game.dioramaActors.first?.action != "walking" { game.tick() }
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let before = try XCTUnwrap(game.dioramaTerrain)
        for _ in 0..<7 {
            game.tick()
            XCTAssertTrue(game.dioramaTerrainContacts.isEmpty)
        }
        game.tick()
        XCTAssertEqual(game.dioramaActors.first?.action, "falling")
        let contact = try changed(game, from: before, worker: 0, action: "digging")
        XCTAssertEqual(contact.frame, 8)
        XCTAssertEqual(contact.pixelCount, 9)
        XCTAssertTrue(game.stepBackward())
        XCTAssertTrue(game.dioramaTerrainContacts.isEmpty)
        XCTAssertTrue(game.stepForward())
        XCTAssertEqual(game.dioramaTerrainContacts.last, contact)
    }

    private func changed(_ game: any MobileGameSession, from before: MobileDioramaTerrain,
                         worker: Int, action: String, file: StaticString = #filePath, line: UInt = #line
    ) throws -> LemmingTerrainContact {
        let reports = game.dioramaTerrainContacts.filter { $0.tick == game.snapshot.tick }
        XCTAssertEqual(Set(reports.map(\.lemmingID)), [worker], file: file, line: line)
        let contact = try XCTUnwrap(reports.last, file: file, line: line)
        XCTAssertEqual(contact.action, action, file: file, line: line)
        let after = try XCTUnwrap(game.dioramaTerrain, file: file, line: line)
        let diff = before.solid.indices.filter { before.solid[$0] != after.solid[$0] }
        XCTAssertEqual(reports.reduce(0) { $0 + $1.pixelCount }, diff.count, file: file, line: line)
        XCTAssertTrue(diff.contains(contact.y * after.width + contact.x), file: file, line: line)
        return contact
    }

    func testTribesPlatformerExportsTheLeadInAndTheNativeRepeat() throws {
        let width = 136, height = 96
        let solid = (0..<(width * height)).map { $0 / width >= 64 }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let brick = Lemmings2SpriteFrame(x: 5, y: 6, width: 5, height: 2,
                                      pixels: Array(repeating: 7, count: 10), opaque: Array(repeating: true, count: 10))
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: brick)
        let seed = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 7 : 0 }, solid: solid, palette: .init(repeating: 255, count: 1_024),
            entrance: .init(x: 39, y: 60, width: 1, height: 1), exits: [.init(x: 125, y: 63, width: 7, height: 8)],
            skills: [.platformer], supplies: [1], total: 1, timeLimit: 150, releaseInterval: 100,
            terrainMasks: masks, firstReleaseTick: 1))
        func open() -> Lemmings2MobileSession {
            .init(runtime: seed, engineFingerprint: "l2", levelIdentifier: "vision/platformer",
                  levelIndex: 0, levelFingerprint: "fixture")
        }
        let game = open()
        game.tick()
        game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        var frames: [Int] = []
        var saved: Data?
        var placements: [Int] = []
        for _ in 0..<47 {
            let before = try XCTUnwrap(game.dioramaTerrain)
            game.tick()
            let state = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(state.action, "platforming")
            frames.append(state.animationFrame)
            if state.animationFrame == 27 && saved == nil { saved = try game.checkpointPayload() }
            if game.dioramaTerrainContacts.contains(where: { $0.tick == game.snapshot.tick }) {
                let contact = try changed(game, from: before, worker: 0, action: "platforming")
                XCTAssertEqual(contact.outcome, .place)
                placements.append(contact.frame)
            }
        }
        XCTAssertNotNil(frames.firstIndex(of: 37))
        if let end = frames.firstIndex(of: 37) { XCTAssertEqual(frames[end + 1], 22) }
        XCTAssertEqual(placements, [10, 28, 28])
        let restored = open()
        try restored.restoreCheckpointPayload(XCTUnwrap(saved))
        XCTAssertEqual(restored.dioramaActors.first?.animationFrame, 27)
        restored.tick()
        XCTAssertEqual(restored.dioramaActors.first?.animationFrame, 28)
        XCTAssertEqual(restored.dioramaTerrainContacts.last?.frame, 28)
    }

    private func classic(_ engine: ClassicDOSSimulation) -> ClassicMobileSession {
        .init(simulation: engine, levelIdentifier: "vision/cut", levelIndex: 0)
    }

    private func neo(_ engine: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: [.builder], engineFingerprint: "neo", levelIdentifier: "vision/cut",
              levelIndex: 0, levelFingerprint: "fixture")
    }
}
