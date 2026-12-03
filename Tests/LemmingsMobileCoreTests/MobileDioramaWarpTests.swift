import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaWarpTests: XCTestCase {
    func testNeoTeleporterUsesTheKeyFrameAndGadgetUpdateOrder() throws {
        for receiverRunsAfterSender in [false, true] {
            let sender = NeoLemmixZone(id: 50, effect: .teleporter, bounds: .init(x: 29, y: 64, width: 2, height: 2),
                                       pairing: 3, flipsLemming: true, animationFrames: 5, keyFrame: 3, visualGadgetID: 5)
            let receiver = NeoLemmixZone(id: 51, effect: .receiver, bounds: .init(x: 124, y: 64, width: 5, height: 3),
                                         pairing: 3, animationFrames: 5, keyFrame: 4,
                                         visualGadgetID: receiverRunsAfterSender ? 4 : 6)
            let engine = try neoEngine([sender, receiver])
            let game = neo(engine)
            game.tick()
            XCTAssertEqual(game.dioramaWarpCues.map(\.phase), [.capture])
            XCTAssertEqual(try gadget(game, id: sender.id).state, .sending)
            XCTAssertEqual(try gadget(game, id: receiver.id).state, .waiting)
            XCTAssertFalse(try actor(game).isVisible)
            XCTAssertFalse(try actor(game).isDioramaTargetable)
            game.tick()
            XCTAssertEqual(try actor(game).foot, .init(x: 29, y: 64))
            game.tick()
            XCTAssertEqual(try actor(game).foot, .init(x: 124, y: 64))
            XCTAssertFalse(try actor(game).isVisible)
            let receiving = try gadget(game, id: receiver.id)
            XCTAssertEqual(receiving.state, .receiving)
            XCTAssertEqual(try gadget(game, id: sender.id).state, .settling)
            XCTAssertEqual(receiving.frame, receiverRunsAfterSender ? 1 : 0)
            XCTAssertEqual(receiving.anchor, .init(x: 124, y: 64))
            XCTAssertEqual(game.dioramaWarpCues.last?.tick, 3)
            XCTAssertEqual(game.dioramaWarpCues.last?.phase, .transfer)
            XCTAssertEqual(game.dioramaWarpCues.last?.gadgetID, receiver.id)
            let restored = neo(engine)
            try restored.restoreCheckpointPayload(game.checkpointPayload())
            XCTAssertEqual(restored.dioramaProps, game.dioramaProps)
            XCTAssertEqual(restored.dioramaWarpCues, game.dioramaWarpCues)
            for _ in 0..<(receiverRunsAfterSender ? 2 : 3) {
                game.tick()
                XCTAssertFalse(try actor(game).isVisible)
            }
            game.tick()
            XCTAssertEqual(try actor(game).foot, .init(x: 123, y: 64))
            XCTAssertTrue(try actor(game).isDioramaTargetable)
            let release = try XCTUnwrap(game.dioramaWarpCues.last)
            XCTAssertEqual(release.phase, .release)
            XCTAssertEqual(release.tick, receiverRunsAfterSender ? 6 : 7)
            XCTAssertEqual(release.x, 124)
            XCTAssertTrue(game.stepBackward())
            XCTAssertEqual(game.dioramaWarpCues.last?.phase, .transfer)
            XCTAssertFalse(try actor(game).isVisible)
        }
    }

    func testInstantNeoSenderKeepsBothCuesAndRecreatesThemFromAnOlderCheckpoint() throws {
        let engine = try neoEngine([
            .init(id: 71, effect: .teleporter, bounds: .init(x: 29, y: 64, width: 1, height: 1), pairing: 1),
            .init(id: 72, effect: .receiver, bounds: .init(x: 86, y: 64, width: 1, height: 1), pairing: 1)
        ])
        let game = neo(engine)
        game.tick()
        XCTAssertEqual(game.dioramaWarpCues.map(\.phase), [.capture, .transfer])
        XCTAssertEqual(game.dioramaWarpCues.map(\.tick), [1, 1])
        XCTAssertEqual(game.dioramaWarpCues.map(\.x), [29, 86])
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: game.checkpointPayload()) as? [String: Any])
        var simulation = try XCTUnwrap(archive["simulation"] as? [String: Any])
        simulation.removeValue(forKey: "warpCues")
        archive["simulation"] = simulation
        let restored = neo(engine)
        try restored.restoreCheckpointPayload(JSONSerialization.data(withJSONObject: archive))
        XCTAssertEqual(restored.dioramaWarpCues, game.dioramaWarpCues)
        restored.tick()
        XCTAssertEqual(restored.dioramaWarpCues.last?.phase, .release)
        XCTAssertEqual(try actor(restored).foot, .init(x: 87, y: 64))
    }

    func testNeoPortalKeepsOneCommittedEndpointAcrossEachHalf() throws {
        let game = neo(try neoEngine([
            .init(id: 80, effect: .portal, bounds: .init(x: 29, y: 64, width: 1, height: 1), pairing: 7),
            .init(id: 81, effect: .portal, bounds: .init(x: 36, y: 59, width: 5, height: 6), pairing: 7)
        ]))
        for elapsed in 0..<3 {
            game.tick()
            let state = try actor(game)
            XCTAssertEqual(state.foot, .init(x: 29, y: 64))
            XCTAssertEqual(state.warp?.stage, .departing)
            XCTAssertEqual(state.warp?.frame, elapsed)
            XCTAssertTrue(state.isVisible)
            XCTAssertFalse(state.isDioramaTargetable)
            XCTAssertEqual(game.targetCandidates(for: 0).first?.assignment, .unavailable)
        }
        for elapsed in 0..<3 {
            game.tick()
            let state = try actor(game)
            XCTAssertEqual(state.foot, .init(x: 38, y: 64))
            XCTAssertEqual(state.warp?.stage, .arriving)
            XCTAssertEqual(state.warp?.frame, elapsed)
            XCTAssertEqual(try gadget(game, id: 81).state, .receiving)
        }
        game.tick()
        XCTAssertTrue(try actor(game).isDioramaTargetable)
        XCTAssertNil(try actor(game).warp)
        XCTAssertEqual(game.dioramaWarpCues.map(\.tick), [1, 4, 7])
        XCTAssertEqual(game.dioramaWarpCues.map(\.gadgetID), [80, 81, 81])
    }

    func testTwoNeoPairsKeepTheirOwnGadgetPhaseAndCue() throws {
        let game = neo(try neoEngine([
            .init(id: 1, effect: .teleporter, bounds: .init(x: 29, y: 64, width: 1, height: 1), pairing: 3, animationFrames: 2),
            .init(id: 2, effect: .receiver, bounds: .init(x: 80, y: 64, width: 1, height: 1), pairing: 3, animationFrames: 3),
            .init(id: 8, effect: .teleporter, bounds: .init(x: 49, y: 64, width: 1, height: 1), pairing: 4, animationFrames: 4),
            .init(id: 9, effect: .receiver, bounds: .init(x: 140, y: 64, width: 1, height: 1), pairing: 4, animationFrames: 3)
        ], starts: [28, 48]))
        game.tick()
        XCTAssertEqual(game.dioramaWarpCues.map(\.gadgetID), [1, 8])
        game.tick()
        XCTAssertEqual(try gadget(game, id: 2).state, .receiving)
        XCTAssertEqual(try gadget(game, id: 9).state, .waiting)
        XCTAssertEqual(game.dioramaWarpCues.last?.lemmingID, 0)
        XCTAssertEqual(game.dioramaWarpCues.last?.x, 80)
        game.tick()
        game.tick()
        XCTAssertEqual(try gadget(game, id: 9).state, .receiving)
        XCTAssertEqual(game.dioramaWarpCues.last?.lemmingID, 1)
        XCTAssertEqual(game.dioramaWarpCues.last?.x, 140)
    }

    func testTribesUsesTheLinkedLandingPointOutsideItsTrigger() throws {
        let width = 146, height = 92
        let solid = (0..<(width * height)).map { $0 / width >= 60 }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        let runtime = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 6 : 0 }, solid: solid, palette: .init(repeating: 255, count: 1_024),
            entrance: .init(x: 20, y: 60, width: 1, height: 1), exits: [.init(x: 132, y: 56, width: 8, height: 9)],
            skills: [.jumper], supplies: [1], total: 1, timeLimit: 120, releaseInterval: 100,
            terrainMasks: masks, firstReleaseTick: 1, interactiveObjects: [
                .init(id: 4, kind: .teleporter, triggers: [.init(x: 20, y: 60, width: 1, height: 1)], frameCount: 1,
                      linkedID: 9, destinationX: 20, destinationY: 60),
                .init(id: 9, kind: .teleporter, triggers: [.init(x: 70, y: 60, width: 1, height: 1)], frameCount: 1,
                      linkedID: 4, destinationX: 75, destinationY: 60)
            ]))
        func session() -> Lemmings2MobileSession {
            .init(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/warp", levelIndex: 0, levelFingerprint: "test")
        }
        let game = session()
        for frame in 0..<27 {
            game.tick()
            XCTAssertEqual(try actor(game).warp?.frame, frame)
            XCTAssertEqual(try gadget(game, id: 4).state, .sending)
            XCTAssertFalse(try actor(game).isDioramaTargetable)
        }
        game.tick()
        XCTAssertEqual(try actor(game).foot, .init(x: 75, y: 60))
        XCTAssertEqual(try actor(game).warp?.stage, .arriving)
        XCTAssertEqual(try gadget(game, id: 4).state, .idle)
        XCTAssertEqual(try gadget(game, id: 9).state, .receiving)
        XCTAssertEqual(try gadget(game, id: 9).anchor, .init(x: 75, y: 60))
        let reopened = session()
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
        XCTAssertEqual(reopened.dioramaWarpCues, game.dioramaWarpCues)
        for _ in 0..<18 { game.tick() }
        XCTAssertTrue(try actor(game).isDioramaTargetable)
        XCTAssertEqual(try actor(game).foot, .init(x: 76, y: 60))
        XCTAssertEqual(game.dioramaWarpCues.map(\.tick), [1, 28, 46])
    }

    private func neoEngine(_ zones: [NeoLemmixZone], starts: [Int] = [28]) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 166, height: 92)
        for x in 0..<terrain.width { for y in 64..<terrain.height { terrain.setSolid(true, x: x, y: y) } }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: starts.count, requiredToSave: starts.count,
            spawnInterval: 30, entrances: [], zones: zones,
            preplacedLemmings: starts.map { .init(position: .init(x: $0, y: 64)) }, skills: [.builder: .finite(1)]))
    }

    private func neo(_ engine: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: [.builder], engineFingerprint: "neo", levelIdentifier: "vision/warp",
              levelIndex: 0, levelFingerprint: "test")
    }

    private func gadget(_ game: any MobileGameSession, id: Int) throws -> MobileDioramaWarpGadget {
        try XCTUnwrap(game.dioramaProps.compactMap(\.warp).first { $0.id == id })
    }

    private func actor(_ game: any MobileGameSession) throws -> MobileDioramaActor {
        try XCTUnwrap(game.dioramaActors.first)
    }
}
