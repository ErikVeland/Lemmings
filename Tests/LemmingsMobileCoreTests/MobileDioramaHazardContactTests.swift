import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaHazardContactTests: XCTestCase {
    func testClassicSplashKeepsTheTriggerPointAndReopensOnTheContactTick() throws {
        let width = 144, height = 90
        let solid = Data((0..<(width * height)).map { $0 / width >= 70 ? UInt8(1) : 0 })
        let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                            steelMask: Data(repeating: 0, count: solid.count))
        let engine = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 50, entrances: [.init(x: 22, y: 64)],
            triggers: [.init(id: 1, effect: .water, bounds: .init(x1: 44, y1: 66, x2: 78, y2: 76))],
            maximumX: width - 1, maximumY: height - 1))
        let game = ClassicMobileSession(simulation: engine, levelIdentifier: "vision/hazard", levelIndex: 0)
        let contact = try advance(game, until: .waterEntry, maxTicks: 180)
        let actor = try XCTUnwrap(game.dioramaActors.first)
        XCTAssertEqual(actor.action, "drowning")
        XCTAssertEqual(contact.lemmingID, actor.id)
        XCTAssertEqual(contact.y, Int(actor.foot.y))
        XCTAssertEqual(contact.surfaceY, 66)

        let reopened = ClassicMobileSession(simulation: engine, levelIdentifier: "vision/hazard", levelIndex: 0)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaHazardContacts, [contact])
        game.tick()
        XCTAssertEqual(game.dioramaHazardContacts, [contact])
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertTrue(reopened.dioramaHazardContacts.isEmpty)
    }

    func testTribesFireRemainsInTheTraceWhenTheLemmingDisappears() throws {
        let game = tribes(try tribesRuntime(fire: true))
        let contact = try advance(game, until: .fire)
        XCTAssertEqual(contact.surfaceY, 64)
        XCTAssertEqual(contact.x, 44)
        XCTAssertFalse(game.dioramaActors.contains { $0.id == contact.lemmingID })
        XCTAssertTrue(game.stepBackward())
        XCTAssertTrue(game.dioramaHazardContacts.isEmpty)
        XCTAssertTrue(game.stepForward())
        XCTAssertEqual(game.dioramaHazardContacts, [contact])
    }

    func testTribesSwimmerUsesItsLastWetPointWhenItClimbsOut() throws {
        let game = tribes(try tribesRuntime(fire: false))
        for _ in 0..<12 where game.dioramaActors.first?.action != "walking" { game.tick() }
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let entry = try advance(game, until: .waterEntry)
        XCTAssertEqual(game.dioramaActors.first?.action, "swimming")
        XCTAssertEqual(entry.y, 70)
        XCTAssertEqual(entry.surfaceY, 64)
        let exit = try advance(game, until: .waterExit)
        XCTAssertEqual(game.dioramaActors.first?.action, "leavingWater")
        XCTAssertEqual(exit.y, 64)
        XCTAssertLessThan(exit.x, Int(try XCTUnwrap(game.dioramaActors.first?.foot.x)))
    }

    func testTribesWatercraftFollowDeploymentAndPacking() throws {
        let runtime = try tribesRuntime(fire: false, skills: [.kayaker])
        let game = tribes(runtime)
        _ = try advance(game, until: .waterEntry)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let start = try XCTUnwrap(game.dioramaActors.first?.foot)
        for frame in 0..<24 {
            let actor = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(actor.foot, start)
            XCTAssertEqual(actor.watercraft?.kind, .kayak)
            XCTAssertEqual(actor.watercraft?.phase, .launching)
            XCTAssertEqual(actor.watercraft?.frame, frame)
            game.tick()
        }
        XCTAssertEqual(game.dioramaActors.first?.watercraft?.phase, .riding)
        XCTAssertEqual(game.dioramaActors.first?.foot.x, start.x + 2)
        for _ in 0..<50 where game.dioramaActors.first?.watercraft?.phase != .packing { game.tick() }
        let atBank = try XCTUnwrap(game.dioramaActors.first)
        XCTAssertEqual(atBank.watercraft?.phase, .packing)
        let reopened = tribes(runtime)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaActors.first, atBank)
        for _ in 0..<23 { game.tick() }
        XCTAssertEqual(game.dioramaActors.first?.watercraft?.phase, .packing)
        game.tick()
        XCTAssertNil(game.dioramaActors.first?.watercraft)
        XCTAssertEqual(game.dioramaHazardContacts.last?.kind, .waterExit)
    }

    func testTribesSurfboardUsesItsNativeWindUpAndLosesTheBoardOnTimeout() throws {
        let game = tribes(try tribesRuntime(fire: false, skills: [.surfer]))
        _ = try advance(game, until: .waterEntry)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertEqual(game.dioramaActors.first?.watercraft?.kind, .surfboard)
        for frame in 0..<11 {
            XCTAssertEqual(game.dioramaActors.first?.watercraft?.phase, .launching)
            XCTAssertEqual(game.dioramaActors.first?.watercraft?.frame, frame)
            game.tick()
        }
        XCTAssertEqual(game.dioramaActors.first?.watercraft?.phase, .riding)
        XCTAssertEqual(game.dioramaActors.first?.watercraft?.pace, 0)
        for _ in 0..<45 { game.tick() }
        XCTAssertNil(game.dioramaActors.first?.watercraft)
        XCTAssertEqual(game.dioramaHazardContacts.last?.kind, .waterDistress)
    }

    func testChroniclesSwimmingAidExpiryProducesDistressWithoutAnotherEntry() throws {
        let width = 258, height = 100
        let attributes = (0..<(width * height)).map { index -> UInt16 in
            let x = index % width, y = index / width
            let water: UInt16 = (45..<214).contains(x) && (65..<76).contains(y) ? 0x0800 : 0
            return 0x1000 | water | (y >= 70 ? 0x20 : 0)
        }
        let engine = try Lemmings3Runtime(configuration: .init(width: width, height: height, attributes: attributes,
            entrance: .init(x: 22, y: 65), exits: [.init(x: 240, y: 68)], total: 1, releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 1, tool: .swimmer, x: 18, y: 62, quantity: 1)]))
        let game = Lemmings3MobileSession(runtime: engine, engineFingerprint: "l3", levelIdentifier: "vision/water",
                                         levelIndex: 0, levelFingerprint: "test")
        let entry = try advance(game, until: .waterEntry)
        XCTAssertEqual(entry.surfaceY, 65)
        XCTAssertEqual(game.dioramaActors.first?.action, "swimming")
        let changed = try advance(game, until: .waterDistress, maxTicks: 140)
        XCTAssertEqual(game.dioramaActors.first?.action, "drowning")
        XCTAssertEqual(changed.tick - entry.tick, 114)
        XCTAssertEqual(game.dioramaHazardContacts, [changed])
    }

    func testNeoLemmixFirePreservesTheSweptPointAndOpensLegacyCheckpoints() throws {
        var terrain = try NeoLemmixTerrain(width: 144, height: 90)
        for x in 0..<144 { terrain.setSolid(true, x: x, y: 70) }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [], zones: [
                .init(id: 3, effect: .fire, bounds: .init(x: 44, y: 65, width: 14, height: 11))
            ], preplacedLemmings: [.init(position: .init(x: 41, y: 70))]))
        let game = neo(engine)
        let contact = try advance(game, until: .fire)
        XCTAssertEqual(contact.surfaceY, 65)
        XCTAssertEqual(contact.x, 44)
        XCTAssertEqual(game.dioramaActors.first?.action, "vaporizing")
        XCTAssertEqual(contact.x, Int(try XCTUnwrap(game.dioramaActors.first?.foot.x)))

        let checkpoint = try JSONSerialization.jsonObject(with: game.checkpointPayload())
        let reopened = neo(engine)
        try reopened.restoreCheckpointPayload(JSONSerialization.data(withJSONObject: withoutContacts(checkpoint)))
        XCTAssertEqual(reopened.dioramaHazardContacts, [contact])
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
    }

    private func advance(_ game: any MobileGameSession, until kind: LemmingHazardContact.Kind,
                         maxTicks: Int = 100, file: StaticString = #filePath, line: UInt = #line) throws -> LemmingHazardContact {
        for _ in 0..<maxTicks where !game.dioramaHazardContacts.contains(where: { $0.kind == kind }) { game.tick() }
        let contact = try XCTUnwrap(game.dioramaHazardContacts.last { $0.kind == kind }, file: file, line: line)
        XCTAssertEqual(contact.tick, game.snapshot.tick, file: file, line: line)
        return contact
    }

    private func tribesRuntime(fire: Bool, skills: [Lemmings2Runtime.Skill] = [.swimmer]) throws -> Lemmings2Runtime {
        let width = 144, height = 90
        let solid = (0..<(width * height)).map { $0 / width >= 70 }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        let hazard = Lemmings2Runtime.Rect(x: 44, y: 64, width: 37, height: 12)
        return try .init(configuration: .init(width: width, height: height, pixels: solid.map { $0 ? 6 : 0 },
            solid: solid, palette: .init(repeating: 255, count: 1_024),
            entrance: .init(x: 22, y: 65, width: 1, height: 1), exits: [.init(x: 126, y: 66, width: 8, height: 9)],
            skills: skills, supplies: skills.map { _ in 1 }, total: 1, timeLimit: 120, releaseInterval: 100,
            terrainMasks: masks, firstReleaseTick: 1, hazards: [hazard], fireHazards: fire ? [hazard] : []))
    }

    private func tribes(_ runtime: Lemmings2Runtime) -> Lemmings2MobileSession {
        .init(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/hazard", levelIndex: 0, levelFingerprint: "test")
    }

    private func neo(_ engine: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: [], engineFingerprint: "neo", levelIdentifier: "vision/hazard",
              levelIndex: 0, levelFingerprint: "test")
    }

    private func withoutContacts(_ json: Any) -> Any {
        if let object = json as? [String: Any] { return object.filter { $0.key != "hazardContacts" }.mapValues(withoutContacts) }
        if let array = json as? [Any] { return array.map(withoutContacts) }
        return json
    }
}
