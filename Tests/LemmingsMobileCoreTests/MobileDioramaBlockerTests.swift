import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaBlockerTests: XCTestCase {
    func testClassicKeepsTheFieldEdgeAndReplaysTheTurn() throws {
        let width = 144, height = 80, floor = 60
        let solid = Data((0..<(width * height)).map { $0 / width >= floor ? 1 : 0 })
        let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                            steelMask: Data(repeating: 0, count: solid.count))
        let initial = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 25, entrances: [.init(x: 30, y: 54)],
            initialSkills: [.blocker: 1], maximumX: width - 1, maximumY: height - 1))
        func open() -> ClassicMobileSession { .init(simulation: initial, levelIdentifier: "vision/blocker", levelIndex: 0) }
        let game = open()
        for _ in 0..<160 where (game.dioramaActors.first?.foot.x ?? 0) < 60 { game.tick() }
        let post = try actor(0, in: game)
        XCTAssertTrue(game.assign(control: try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .blocker)), to: 0))
        let cue = try waitForTurn(in: game)
        XCTAssertEqual(cue.y, floor)
        XCTAssertEqual(cue.x, (Int(post.foot.x) - 4) & ~3)
        try checkRestoreAndRewind(game, copy: open(), cue: cue)
    }

    func testClassicTribeTurnsOnItsNativeGridAndRebuildsTheCueFromInputs() throws {
        let width = 144, height = 80, floor = 60
        let solid = (0..<(width * height)).map { $0 / width >= floor }
        let pixel = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [6], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: pixel, basher: Array(repeating: pixel, count: 8),
            miner: Array(repeating: pixel, count: 4), exploder: pixel, brick: pixel,
            stacker: [pixel, pixel], platformer: pixel)
        let entrances: [Lemmings2Runtime.Rect] = [
            .init(x: 60, y: floor, width: 1, height: 1), .init(x: 49, y: floor, width: 1, height: 1)
        ]
        let initial = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 6 : 0 }, solid: solid, palette: Array(repeating: 255, count: 1_024),
            entrance: entrances[0], exits: [.init(x: 126, y: 48, width: 8, height: 16)],
            skills: [.blocker], supplies: [1], total: 2,
            timeLimit: 120, releaseInterval: 6, terrainMasks: masks, firstReleaseTick: 1, entrances: entrances))
        func open() -> Lemmings2MobileSession {
            .init(runtime: initial, engineFingerprint: "tribes", levelIdentifier: "vision/blocker",
                  levelIndex: 0, levelFingerprint: "blocker-fixture")
        }
        let game = open()
        game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let cue = try waitForTurn(in: game)
        XCTAssertEqual(cue.x, 56)
        XCTAssertEqual(cue.y, floor)
        try checkRestoreAndRewind(game, copy: open(), cue: cue)
    }

    func testChroniclesTurnsBeforeTheNextStepAndRebuildsTheCueFromInputs() throws {
        let width = 144, height = 80, floor = 60
        let initial = try Lemmings3Runtime(configuration: .init(width: width, height: height,
            attributes: (0..<(width * height)).map { $0 / width >= floor ? UInt16(0x20) : 0x1000 },
            entrance: .init(x: 20, y: 46), exits: [.init(x: 128, y: 59)], total: 2, releaseDelay: 100,
            extras: [.init(x: 60, y: floor, direction: 1), .init(x: 43, y: floor, direction: 1)]))
        func open() -> Lemmings3MobileSession {
            .init(runtime: initial, engineFingerprint: "chronicles", levelIdentifier: "vision/blocker",
                  levelIndex: 0, levelFingerprint: "blocker-fixture")
        }
        let game = open()
        for _ in 0..<8 where game.dioramaActors.first?.action != "walking" { game.tick() }
        XCTAssertTrue(game.assign(control: try XCTUnwrap(Lemmings3Runtime.Action.allCases.firstIndex(of: .blocker)), to: 0))
        let cue = try waitForTurn(in: game)
        XCTAssertEqual(cue.x, Int(try actor(0, in: game).foot.x) - 9)
        XCTAssertEqual(cue.y, floor)
        try checkRestoreAndRewind(game, copy: open(), cue: cue)
    }

    func testNeoKeepsBothSimultaneousTurnsAndTheLatestFieldOwner() throws {
        let input = [(60, NeoLemmixDirection.right), (53, .right), (68, .left)]
        let initial = try neo(input)
        let game = openNeo(initial)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let cue = try waitForTurn(in: game)
        let right = try XCTUnwrap(actor(2, in: game).blocker?.turn)
        XCTAssertEqual(cue.x, 55)
        XCTAssertEqual(right.x, 66)
        XCTAssertEqual(right.facing, 1)
        XCTAssertEqual(right.tick, cue.tick)
        XCTAssertEqual(try actor(0, in: game).blocker?.right, right)
        try checkRestoreAndRewind(game, copy: openNeo(initial), cue: cue)

        let overlapping = try neo([(60, .right), (68, .right), (65, .right)])
        let pair = openNeo(overlapping)
        XCTAssertTrue(pair.assign(control: 0, to: 0))
        XCTAssertTrue(pair.assign(control: 0, to: 1))
        pair.tick()
        let selection = try XCTUnwrap(actor(2, in: pair).blocker?.turn)
        XCTAssertEqual(selection.blockerID, 1)
        XCTAssertEqual(selection.x, 66)
        XCTAssertNil(try actor(0, in: pair).blocker)
        XCTAssertEqual(try actor(1, in: pair).blocker?.left, selection)
        XCTAssertEqual(try actor(2, in: pair).direction, -1)
    }

    func testNeoFieldGadgetDoesNotSignalFromABlocker() throws {
        let forceLeft = NeoLemmixZone(id: 0, effect: .forceLeft, bounds: .init(x: 65, y: 60, width: 1, height: 1))
        let game = openNeo(try neo([(60, .right), (64, .right)], zones: [forceLeft]))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        game.tick()
        XCTAssertEqual(try actor(1, in: game).direction, -1)
        XCTAssertNil(try actor(1, in: game).blocker)
        XCTAssertNil(try actor(0, in: game).blocker)
    }

    func testNeoAirborneTurnKeepsTheFallingPositionAndExpires() throws {
        var terrain = try NeoLemmixTerrain(width: 144, height: 105)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 90) }
        for x in 60...78 { terrain.setSolid(true, x: x, y: 60) }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 1, spawnInterval: 30, entrances: [], preplacedLemmings: [
                .init(position: .init(x: 62, y: 60)), .init(position: .init(x: 58, y: 42))
            ], skills: [.blocker: .finite(1)]))
        let game = openNeo(engine)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let cue = try waitForTurn(in: game)
        XCTAssertEqual(cue.x, 58)
        XCTAssertEqual(cue.y, 54)
        XCTAssertEqual(try actor(1, in: game).action, "falling")
        try checkRestoreAndRewind(game, copy: openNeo(engine), cue: cue)
        for _ in 0..<LemmingBlockerContact.lifetime { game.tick() }
        XCTAssertEqual(try actor(1, in: game).action, "falling")
        XCTAssertNil(try actor(1, in: game).blocker)
        XCTAssertNil(try actor(0, in: game).blocker)
    }

    private func actor(_ id: Int, in game: any MobileGameSession) throws -> MobileDioramaActor {
        try XCTUnwrap(game.dioramaActors.first { $0.id == id })
    }

    private func waitForTurn(in game: any MobileGameSession) throws -> LemmingBlockerContact {
        var before: MobileDioramaActor?
        for _ in 0..<130 {
            before = game.dioramaActors.first { $0.id == 1 }
            game.tick()
            guard let follower = game.dioramaActors.first(where: { $0.id == 1 }),
                  let cue = follower.blocker?.turn, cue.tick == game.snapshot.tick else { continue }
            XCTAssertEqual(before?.direction, 1)
            XCTAssertEqual(follower.direction, -1)
            XCTAssertEqual(follower.foot, .init(x: Double(cue.x), y: Double(cue.y)))
            XCTAssertEqual(cue.blockerID, 0)
            XCTAssertEqual(cue.lemmingID, 1)
            XCTAssertEqual(cue.facing, -1)
            XCTAssertEqual(try actor(0, in: game).blocker?.left, cue)
            return cue
        }
        return try XCTUnwrap(nil, "Native Blocker turn was missing")
    }

    private func checkRestoreAndRewind(_ game: any MobileGameSession, copy: any MobileGameSession,
                                       cue: LemmingBlockerContact) throws {
        try copy.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(copy.dioramaActors, game.dioramaActors)
        XCTAssertTrue(copy.stepBackward())
        XCTAssertLessThan(copy.snapshot.tick, cue.tick)
        XCTAssertNil(try actor(cue.blockerID, in: copy).blocker)
        copy.tick()
        XCTAssertEqual(copy.dioramaActors, game.dioramaActors)
    }

    private func neo(_ starts: [(Int, NeoLemmixDirection)], zones: [NeoLemmixZone] = []) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 144, height: 80)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 60) }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: starts.count, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones,
            preplacedLemmings: starts.map { .init(position: .init(x: $0.0, y: 60), direction: $0.1) },
            skills: [.blocker: .finite(2)]))
    }

    private func openNeo(_ initial: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: initial, controls: [.blocker], engineFingerprint: "neo", levelIdentifier: "vision/blocker",
              levelIndex: 0, levelFingerprint: "blocker-fixture")
    }
}
