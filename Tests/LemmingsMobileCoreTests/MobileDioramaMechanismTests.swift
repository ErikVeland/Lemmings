import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaMechanismTests: XCTestCase {
    func testTrampolineRecordsTheNativeContactBeforeLiftingTheRider() throws {
        let strengths = [4, 4, 5, 5, 5, 6, 6, 6, 6, 6, 6, 5, 5, 5, 4, 4]
        let pad = Lemmings2InteractiveObject(id: 7, kind: .trampoline,
            triggers: [.init(x: 32, y: 40, width: 16, height: 8)], frameCount: 6)
        for (segment, strength) in strengths.enumerated() {
            let seed = try runtime(entrances: [.init(x: 32 + segment, y: 40, width: 1, height: 1)], objects: [pad])
            var native = seed
            let game = session(seed)
            XCTAssertEqual(mechanism(game, 7)?.phase, .ready)
            native.step()
            game.tick()
            let cue = try XCTUnwrap(game.dioramaGadgetCues.last)
            XCTAssertEqual(cue.kind, .trampoline)
            XCTAssertEqual(cue.x, 32 + segment)
            XCTAssertEqual(cue.y, 43)
            XCTAssertEqual(cue.impulse?.x, strength == 4 ? 3 : 4)
            XCTAssertEqual(cue.impulse?.y, -strength)
            XCTAssertEqual(mechanism(game, 7)?.phase, .cycling)
            XCTAssertEqual(mechanism(game, 7)?.frame, 0)
            let actor = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(actor.foot.y, 42)
            XCTAssertEqual(actor.foot.y, Double(native.lemmings[0].y))
            XCTAssertEqual(actor.launch?.contact, cue)
            XCTAssertEqual(actor.launch?.age, 0)
            XCTAssertEqual(actor.launch?.velocity.y, Int(native.lemmings[0].air!.velocityY))
        }
    }

    func testOneUseLauncherWaitsForTheNativeCycleBeforeLaunchingAgain() throws {
        let device = Lemmings2InteractiveObject(id: 12, kind: .launcher,
            triggers: [.init(x: 50, y: 64, width: 1, height: 1)], frameCount: 4,
            velocityX: -8, velocityY: -5, flags: 3)
        let seed = try runtime(entrances: [.init(x: 50, y: 64, width: 1, height: 1)],
                               objects: [device], interval: 2)
        let game = session(seed)
        game.tick()
        XCTAssertEqual(mechanism(game, 12)?.phase, .cycling)
        XCTAssertEqual(mechanism(game, 12)?.direction, .left)
        XCTAssertEqual(game.dioramaGadgetCues.last?.impulse?.x, -8)
        XCTAssertEqual(game.dioramaActors.first?.action, "tumbling")
        for _ in 0..<3 { game.tick() }
        XCTAssertEqual(mechanism(game, 12)?.frame, 3)
        XCTAssertEqual(game.dioramaGadgetCues.map(\.lemmingID), [0])
        game.tick()
        XCTAssertEqual(mechanism(game, 12)?.frame, 0)
        XCTAssertEqual(game.dioramaGadgetCues.map(\.lemmingID), [0, 2])
        XCTAssertNil(game.dioramaActors.first { $0.id == 1 }?.launch)
        let reopened = session(seed)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaProps, game.dioramaProps)
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
        XCTAssertEqual(reopened.dioramaGadgetCues, game.dioramaGadgetCues)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertEqual(reopened.dioramaGadgetCues.map(\.lemmingID), [0])
        XCTAssertEqual(mechanism(reopened, 12)?.frame, 3)
    }

    func testValveChangesTheLinkedLauncherImmediatelyAndKeepsNativeWorkFrames() throws {
        let valve = Lemmings2InteractiveObject(id: 3, kind: .valve,
            triggers: [.init(x: 20, y: 64, width: 1, height: 1)], frameCount: 1, linkedID: 9)
        let launcher = Lemmings2InteractiveObject(id: 9, kind: .launcher,
            triggers: [.init(x: 155, y: 60, width: 5, height: 5), .init(x: 155, y: 80, width: 5, height: 5)],
            frameCount: 5, velocityX: 4, velocityY: -8, inactiveFrame: 4, activeFrame: 2)
        let seed = try runtime(entrances: [.init(x: 20, y: 64, width: 1, height: 1),
                                            .init(x: 155, y: 64, width: 1, height: 1)],
                               objects: [valve, launcher], interval: 12)
        let game = session(seed)
        XCTAssertEqual(mechanism(game, 9)?.phase, .off)
        XCTAssertEqual(mechanism(game, 9)?.regions, [.init(x: 155, y: 60, width: 5, height: 5),
                                                           .init(x: 155, y: 80, width: 5, height: 5)])
        game.tick()
        XCTAssertEqual(mechanism(game, 3)?.circuitID, mechanism(game, 9)?.circuitID)
        XCTAssertEqual(mechanism(game, 3)?.phase, .powered)
        XCTAssertEqual(mechanism(game, 9)?.phase, .powered)
        XCTAssertEqual(mechanism(game, 9)?.frame, 2)
        XCTAssertEqual(mechanism(game, 9)?.direction, .relative)
        XCTAssertEqual(mechanism(game, 3)?.turn?.frame, 0)
        XCTAssertEqual(mechanism(game, 3)?.turn?.actorID, 0)
        XCTAssertEqual(game.dioramaGadgetCues.last?.kind, .valveTurn)
        let point = game.dioramaActors.first?.foot
        for frame in 1...8 {
            game.tick()
            XCTAssertEqual(mechanism(game, 3)?.turn?.frame, frame)
            XCTAssertEqual(game.dioramaActors.first?.foot, point)
        }
        let reopened = session(seed)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(mechanism(reopened, 3), mechanism(game, 3))
        XCTAssertEqual(reopened.dioramaGadgetCues, game.dioramaGadgetCues)
        game.tick()
        XCTAssertNil(mechanism(game, 3)?.turn)
        for _ in 0..<3 { game.tick() }
        XCTAssertEqual(game.dioramaGadgetCues.last?.gadgetID, 9)
        XCTAssertEqual(game.dioramaGadgetCues.last?.impulse?.y, -8)
        XCTAssertEqual(mechanism(game, 9)?.regionContacts[0], game.dioramaGadgetCues.last)
        XCTAssertNil(mechanism(game, 9)?.regionContacts[1])
        for _ in 0..<12 { game.tick() }
        XCTAssertEqual(mechanism(game, 3)?.phase, .off)
        XCTAssertEqual(mechanism(game, 9)?.phase, .off)
        XCTAssertEqual(mechanism(game, 9)?.frame, 4)
        for _ in 0..<12 { game.tick() }
        XCTAssertNil(game.dioramaActors.first { $0.id == 3 }?.launch)
        XCTAssertEqual(mechanism(game, 9)?.phase, .off)
    }

    func testPoweredStripContactsStayDistinctOnTheSameTick() throws {
        let device = Lemmings2InteractiveObject(id: 15, kind: .launcher, triggers: [
            .init(x: 42, y: 30, width: 3, height: 2),
            .init(x: 42, y: 32, width: 3, height: 2),
            .init(x: 42, y: 64, width: 3, height: 2)
        ], frameCount: 6, velocityX: 7, velocityY: -7, initiallyActive: true)
        let seed = try runtime(entrances: [.init(x: 40, y: 32, width: 1, height: 1),
                                            .init(x: 43, y: 64, width: 1, height: 1)],
                               objects: [device], interval: 2, shelf: true)
        let game = session(seed)
        for _ in 0..<3 { game.tick() }
        let contacts = try XCTUnwrap(mechanism(game, 15)?.regionContacts)
        XCTAssertNil(contacts[0])
        XCTAssertEqual(contacts[1]?.lemmingID, 0)
        XCTAssertEqual(contacts[2]?.lemmingID, 1)
        XCTAssertEqual(contacts[1]?.tick, 3)
        XCTAssertEqual(contacts[2]?.tick, 3)
    }

    private func mechanism(_ game: Lemmings2MobileSession, _ id: Int) -> MobileDioramaMechanism? {
        game.dioramaProps.compactMap(\.mechanism).first { $0.id == id }
    }

    private func runtime(entrances: [Lemmings2Runtime.Rect], objects: [Lemmings2InteractiveObject],
                         interval: Int = 60, shelf: Bool = false) throws -> Lemmings2Runtime {
        let width = 210, height = 100
        let solid = (0..<(width * height)).map { index -> Bool in
            let row = index / width
            if row >= 64 { return true }
            guard shelf, row == 32 else { return false }
            return (32..<52).contains(index % width)
        }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        return try .init(configuration: .init(width: width, height: height, pixels: solid.map { $0 ? 6 : 0 },
            solid: solid, palette: .init(repeating: 255, count: 1_024), entrance: entrances[0],
            exits: [.init(x: 192, y: 63, width: 12, height: 3)], skills: [.jumper], supplies: [1],
            total: 5, timeLimit: 120, releaseInterval: interval, terrainMasks: masks, firstReleaseTick: 1,
            interactiveObjects: objects, entrances: entrances))
    }

    private func session(_ runtime: Lemmings2Runtime) -> Lemmings2MobileSession {
        .init(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/mechanism",
              levelIndex: 0, levelFingerprint: "fixture")
    }
}
