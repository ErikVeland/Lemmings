import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaGadgetTests: XCTestCase {
    func testClassicOneFrameTrapKeepsItsStrikeAfterTheActorDisappears() throws {
        let width = 136, height = 89
        let solid = Data((0..<(width * height)).map { $0 / width >= 64 ? UInt8(1) : 0 })
        let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                            steelMask: Data(repeating: 0, count: solid.count))
        let engine = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 1, entrances: [.init(x: 22, y: 60)],
            triggers: [.init(id: 19, effect: .triggeredTrap, bounds: .init(x1: 34, y1: 62, x2: 38, y2: 67))],
            maximumX: width - 1, maximumY: height - 1))
        let game = classic(engine)
        for _ in 0..<150 where game.dioramaGadgetCues.isEmpty { game.tick() }
        let cue = try XCTUnwrap(game.dioramaGadgetCues.last)
        XCTAssertEqual(cue.kind, .trapHit)
        XCTAssertEqual(cue.gadgetID, 19)
        XCTAssertEqual(cue.tick, game.snapshot.tick)
        XCTAssertEqual(cue.x, 34)
        XCTAssertFalse(game.dioramaActors.contains { $0.id == cue.lemmingID })
        XCTAssertEqual(try trap(game, id: 19).phase, .striking)
        let reopened = classic(engine)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaGadgetCues, game.dioramaGadgetCues)
        game.tick()
        XCTAssertEqual(try trap(game, id: 19).phase, .ready)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertTrue(reopened.dioramaGadgetCues.isEmpty)
    }

    func testTribesOpeningAndReopeningAreSafeAndTheHoldIsLethal() throws {
        let width = 148, height = 94
        let solid = (0..<(width * height)).map { $0 / width >= 64 }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        let runtime = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 6 : 0 }, solid: solid, palette: .init(repeating: 255, count: 1_024),
            entrance: .init(x: 20, y: 64, width: 1, height: 1), exits: [.init(x: 132, y: 61, width: 8, height: 8)],
            skills: [.jumper], supplies: [1], total: 3, timeLimit: 120, releaseInterval: 22,
            terrainMasks: masks, firstReleaseTick: 1, interactiveObjects: [
                .init(id: 4, kind: .timedTrap, triggers: [.init(x: 20, y: 63, width: 14, height: 3)],
                      frameCount: 12, minimumFrame: 2, maximumFrame: 5)
            ]))
        let game = Lemmings2MobileSession(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/trap",
                                         levelIndex: 0, levelFingerprint: "fixture")
        XCTAssertEqual(try trap(game, id: 4).phase, .ready)
        game.tick()
        XCTAssertEqual(try trap(game, id: 4).phase, .opening)
        XCTAssertTrue(game.dioramaGadgetCues.isEmpty)
        game.tick()
        XCTAssertEqual(try trap(game, id: 4).frame, 1)
        XCTAssertTrue(game.dioramaGadgetCues.isEmpty)
        game.tick()
        XCTAssertEqual(try trap(game, id: 4).phase, .open)
        XCTAssertEqual(try trap(game, id: 4).frame, 2)
        XCTAssertEqual(game.dioramaGadgetCues.last?.kind, .trapHit)
        XCTAssertEqual(game.dioramaGadgetCues.last?.tick, 3)
        for _ in 0..<20 { game.tick() }
        XCTAssertEqual(try trap(game, id: 4).phase, .reopening)
        XCTAssertTrue(game.dioramaGadgetCues.isEmpty)
        XCTAssertNotEqual(game.dioramaActors.first { $0.id == 1 }?.action, "trapDying")
    }

    func testChroniclesExposesItsEightByTwoContactCellsAndNativeFrameHold() throws {
        let width = 132, height = 92
        var attributes = (0..<(width * height)).map { $0 / width >= 64 ? UInt16(0x1020) : 0x1000 }
        for y in 62..<64 { for x in 44..<52 { attributes[y * width + x] |= 0x4000 } }
        let runtime = try Lemmings3Runtime(configuration: .init(width: width, height: height, attributes: attributes,
            entrance: .init(x: 44, y: 64), exits: [.init(x: 118, y: 64)], total: 2, releaseInterval: 70, releaseDelay: 1,
            traps: [.init(id: 21, cells: [.init(x: 44, y: 62)], frameCount: 6, startFrame: 1, frameDelay: 2, cyclePause: 2)]))
        let game = Lemmings3MobileSession(runtime: runtime, engineFingerprint: "l3", levelIdentifier: "vision/trap",
                                         levelIndex: 0, levelFingerprint: "fixture")
        XCTAssertEqual(game.dioramaProps.first { $0.trap?.id == 21 }?.contact, .init(x: 44, y: 62, width: 8, height: 2))
        game.tick()
        XCTAssertEqual(game.dioramaGadgetCues.last?.kind, .trapHit)
        XCTAssertEqual(game.dioramaGadgetCues.last?.y, 64)
        for _ in 0..<5 {
            XCTAssertEqual(try trap(game, id: 21).phase, .striking)
            XCTAssertEqual(try trap(game, id: 21).frame, 1)
            game.tick()
        }
        XCTAssertEqual(try trap(game, id: 21).frame, 2)
        for _ in 0..<12 { game.tick() }
        XCTAssertEqual(try trap(game, id: 21).phase, .ready)
        XCTAssertEqual(try trap(game, id: 21).frame, 1)
    }

    func testNeoOneShotFinishesItsCycleAndDisarmingDisablesOnTheContactTick() throws {
        let zone = NeoLemmixZone(id: 8, effect: .oneShotTrap, bounds: .init(x: 29, y: 64, width: 2, height: 1),
                                  isDisarmable: true, animationFrames: 5)
        let engine = try neoEngine(zones: [zone])
        let game = neo(engine)
        XCTAssertEqual(try trap(game, id: 8).phase, .ready)
        game.tick()
        XCTAssertEqual(try trap(game, id: 8).phase, .striking)
        XCTAssertEqual(game.dioramaGadgetCues.last?.kind, .trapHit)
        for _ in 0..<4 { game.tick() }
        let finalBusyFrame = try trap(game, id: 8)
        XCTAssertEqual(finalBusyFrame.frame, 0)
        XCTAssertEqual(finalBusyFrame.phase, .striking)
        XCTAssertEqual(finalBusyFrame.progress, 1)
        game.tick()
        XCTAssertEqual(try trap(game, id: 8).phase, .spent)
        let disarmer = neo(try neoEngine(zones: [zone], disarmer: true))
        disarmer.tick()
        XCTAssertEqual(try trap(disarmer, id: 8).phase, .disarmed)
        XCTAssertEqual(disarmer.dioramaGadgetCues.last?.kind, .disarm)
        XCTAssertEqual(disarmer.dioramaActors.first?.disarming?.frame, 0)
        disarmer.tick()
        XCTAssertEqual(disarmer.dioramaActors.first?.disarming?.frame, 1)
        XCTAssertEqual(disarmer.dioramaActors.last?.action, "walking")
        for _ in 0..<42 { disarmer.tick() }
        XCTAssertNil(disarmer.dioramaActors.first?.disarming)
        XCTAssertEqual(try trap(disarmer, id: 8).phase, .disarmed)
    }

    func testNeoLastButtonAdmitsOnTheOpeningTickAndThenExhaustsTheExit() throws {
        let engine = try neoEngine(zones: [
            .init(id: 5, effect: .unlockButton, bounds: .init(x: 29, y: 64, width: 1, height: 1), animationFrames: 8),
            .init(id: 6, effect: .unlockButton, bounds: .init(x: 33, y: 64, width: 1, height: 1), animationFrames: 8),
            .init(id: 7, effect: .lockedExit, bounds: .init(x: 33, y: 64, width: 2, height: 1),
                  animationFrames: 8, lemmingLimit: 2)
        ])
        let game = neo(engine)
        game.tick()
        XCTAssertEqual(game.dioramaProps.first { $0.button?.id == 5 }?.button?.phase, .pressing)
        XCTAssertEqual(gate(game)?.phase, .locked)
        for _ in 0..<4 { game.tick() }
        XCTAssertEqual(gate(game)?.phase, .opening)
        XCTAssertEqual(gate(game)?.remaining, 1)
        XCTAssertEqual(game.dioramaActors.first?.action, "exiting")
        game.tick()
        XCTAssertEqual(gate(game)?.phase, .exhausted)
        XCTAssertEqual(gate(game)?.remaining, 0)
        XCTAssertEqual(game.dioramaGadgetCues.last?.kind, .exitFull)
        XCTAssertEqual(game.dioramaGadgetCues.last?.gadgetID, 7)
        let reopened = neo(engine)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaProps, game.dioramaProps)
        XCTAssertEqual(reopened.dioramaGadgetCues, game.dioramaGadgetCues)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertEqual(gate(reopened)?.phase, .opening)
        XCTAssertEqual(gate(reopened)?.remaining, 1)
    }

    private func classic(_ engine: ClassicDOSSimulation) -> ClassicMobileSession {
        .init(simulation: engine, levelIdentifier: "vision/trap", levelIndex: 0)
    }

    private func neoEngine(zones: [NeoLemmixZone], disarmer: Bool = false) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 164, height: 94)
        for x in 0..<terrain.width { for y in 64..<terrain.height { terrain.setSolid(true, x: x, y: y) } }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: 3, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones, preplacedLemmings: [
                .init(position: .init(x: 28, y: 64), traits: disarmer ? [.disarmer] : []),
                .init(position: .init(x: 27, y: 64)), .init(position: .init(x: 82, y: 64), direction: .left)
            ]))
    }

    private func neo(_ engine: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: [], engineFingerprint: "neo", levelIdentifier: "vision/trap",
              levelIndex: 0, levelFingerprint: "fixture")
    }

    private func trap(_ game: any MobileGameSession, id: Int) throws -> MobileDioramaTrap {
        try XCTUnwrap(game.dioramaProps.compactMap(\.trap).first { $0.id == id })
    }

    private func gate(_ game: any MobileGameSession) -> MobileDioramaExitGate? {
        game.dioramaProps.compactMap(\.gate).first
    }
}
