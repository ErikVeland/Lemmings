import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaIdentityTests: XCTestCase {
    func testInfectionUsesTheRecordedSourceAndSpreadsOnTheNextTick() throws {
        let seed = try engine([actor(24, zombie: true), actor(30), actor(36), actor(120)])
        let game = session(seed)
        XCTAssertEqual(game.targetCandidates(for: 0).map(\.id), [1, 2, 3])
        XCTAssertTrue(try lemming(0, in: game).isZombie)
        XCTAssertFalse(try lemming(0, in: game).isDioramaTargetable)
        XCTAssertTrue(cues(game).isEmpty)

        game.tick()
        let first = try XCTUnwrap(cues(game).first)
        XCTAssertEqual(first.kind, .infection)
        XCTAssertEqual(first.sourceID, 0)
        XCTAssertEqual(first.actorID, 1)
        XCTAssertEqual(first.tick, game.snapshot.tick)
        XCTAssertEqual(first.source, .init(x: 25, y: 48))
        XCTAssertEqual(first.point, .init(x: 31, y: 48))
        XCTAssertTrue(try lemming(1, in: game).isZombie)
        XCTAssertFalse(try lemming(1, in: game).isDioramaTargetable)
        XCTAssertEqual(try lemming(1, in: game).identityCue, first)
        XCTAssertFalse(try lemming(2, in: game).isZombie)
        XCTAssertEqual(game.targetCandidates(for: 0).map(\.id), [2, 3])
        XCTAssertFalse(game.assign(control: 0, to: 1))

        game.tick()
        let second = try XCTUnwrap(cues(game).last)
        XCTAssertEqual(second.sourceID, 1)
        XCTAssertEqual(second.actorID, 2)
        XCTAssertEqual(second.tick, 2)
        XCTAssertTrue(try lemming(2, in: game).isZombie)
        let restored = session(seed)
        try restored.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(restored.dioramaDynamics, game.dioramaDynamics)
        XCTAssertEqual(restored.dioramaActors, game.dioramaActors)
        XCTAssertTrue(restored.stepBackward())
        XCTAssertEqual(cues(restored), [first])
        XCTAssertFalse(try lemming(2, in: restored).isZombie)
        restored.tick()
        XCTAssertEqual(cues(restored), [first, second])
        for _ in 0..<NeoLemmixIdentityCue.lifetime { restored.tick() }
        XCTAssertTrue(cues(restored).isEmpty)
        XCTAssertTrue(try lemming(2, in: restored).isZombie)
    }

    func testTwoImmediateClonesKeepTheirBirthPointAndInheritedFrame() throws {
        let seed = try engine([actor(34)], skills: [.cloner: .finite(2), .builder: .finite(1)])
        let game = session(seed)
        XCTAssertTrue(game.assign(control: 1, to: 0))
        for _ in 0..<3 { game.tick() }
        let original = try lemming(0, in: game)
        XCTAssertEqual(original.action, "building")
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertEqual(cues(game).map(\.actorID), [1, 2])
        for cue in cues(game) {
            let child = try lemming(cue.actorID, in: game)
            XCTAssertEqual(cue.kind, .clone)
            XCTAssertEqual(cue.sourceID, 0)
            XCTAssertEqual(cue.tick, game.snapshot.tick)
            XCTAssertEqual(child.foot, original.foot)
            XCTAssertEqual(child.direction, -original.direction)
            XCTAssertEqual(child.action, original.action)
            XCTAssertEqual(child.animationFrame, original.animationFrame)
            XCTAssertTrue(child.isDioramaTargetable)
            XCTAssertEqual(child.identityCue, cue)
            XCTAssertEqual(Double(cue.point.x), original.foot.x)
            XCTAssertEqual(Double(cue.point.y), original.foot.y)
        }
        let restored = session(seed)
        try restored.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(restored.dioramaActors, game.dioramaActors)
        XCTAssertEqual(cues(restored), cues(game))
        XCTAssertTrue(restored.stepBackward())
        XCTAssertEqual(restored.dioramaActors.count, 1)
        XCTAssertTrue(cues(restored).isEmpty)
    }

    func testQueuedCloneAndInfectionCanShareOneEngineTick() throws {
        var seed = try engine([actor(20, zombie: true), actor(27), actor(110)])
        seed.enqueue(.assign(lemmingID: 1, skill: .cloner), atTick: 1)
        let game = session(seed)
        game.tick()
        let contacts = cues(game)
        XCTAssertEqual(contacts.map(\.kind), [.clone, .infection])
        XCTAssertEqual(contacts.map(\.actorID), [3, 3])
        XCTAssertEqual(contacts.map(\.tick), [1, 1])
        XCTAssertEqual(contacts.map(\.point), [.init(x: 27, y: 48), .init(x: 26, y: 48)])
        let child = try lemming(3, in: game)
        XCTAssertEqual(child.direction, -1)
        XCTAssertTrue(child.isZombie)
        XCTAssertEqual(child.identityCue, contacts.last)
        XCTAssertFalse(try lemming(1, in: game).isZombie)
    }

    func testHiddenTeleporterRecipientChangesTraitWithoutAnExposedCue() throws {
        let sender = NeoLemmixZone(id: 10, effect: .teleporter, bounds: .init(x: 31, y: 48, width: 1, height: 1),
                                 pairing: 2, animationFrames: 4)
        let receiver = NeoLemmixZone(id: 11, effect: .receiver, bounds: .init(x: 100, y: 48, width: 1, height: 1),
                                   pairing: 2, animationFrames: 4)
        let seed = try engine([actor(24, zombie: true), actor(30), actor(137)], zones: [sender, receiver])
        let game = session(seed)
        game.tick()
        let hidden = try lemming(1, in: game)
        XCTAssertFalse(hidden.isVisible)
        XCTAssertTrue(hidden.isZombie)
        XCTAssertNil(hidden.identityCue)
        XCTAssertTrue(cues(game).isEmpty)
        for _ in 0..<12 where try !lemming(1, in: game).isVisible { game.tick() }
        XCTAssertTrue(try lemming(1, in: game).isVisible)
        XCTAssertTrue(try lemming(1, in: game).isZombie)
        XCTAssertFalse(try lemming(1, in: game).isDioramaTargetable)
    }

    private func actor(_ x: Int, zombie: Bool = false) -> NeoLemmixPreplacedLemming {
        .init(position: .init(x: x, y: 48), direction: .right, traits: zombie ? [.zombie] : [])
    }

    private func engine(_ lemmings: [NeoLemmixPreplacedLemming], zones: [NeoLemmixZone] = [],
                        skills: [NeoLemmixSkill: NeoLemmixSkillSupply] = [.cloner: .finite(2)]) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 168, height: 72)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 48) }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: lemmings.count, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones, preplacedLemmings: lemmings, skills: skills))
    }

    private func session(_ engine: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: [.cloner, .builder], engineFingerprint: "neo",
              levelIdentifier: "vision/identity", levelIndex: 0, levelFingerprint: "identity")
    }

    private func lemming(_ id: Int, in session: NeoLemmixMobileSession) throws -> MobileDioramaActor {
        try XCTUnwrap(session.dioramaActors.first { $0.id == id })
    }

    private func cues(_ session: NeoLemmixMobileSession) -> [NeoLemmixIdentityCue] {
        session.dioramaDynamics.objects.compactMap { object in
            if case let .identity(cue, _) = object.motion { cue } else { nil }
        }
    }
}
