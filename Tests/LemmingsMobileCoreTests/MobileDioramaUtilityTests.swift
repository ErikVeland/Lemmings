import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaUtilityTests: XCTestCase {
    func testSplitterKeepsBothOutputsAndShowsTheNextDirection() throws {
        let splitter = zone(1, .splitter, x: 41, direction: .left)
        let seed = try level(zones: [splitter], actors: [actor(40), actor(42, direction: .left)])
        let game = open(seed)
        let before = try marker(1, in: game)
        XCTAssertEqual(before.utility?.direction, -1)
        game.tick()
        let after = try marker(1, in: game)
        XCTAssertTrue(before.hasSamePlacement(as: after))
        XCTAssertEqual(after.utility?.direction, -1)
        XCTAssertEqual(contacts(1, in: game).map(\.direction), [.left, .right])
        XCTAssertEqual(contacts(1, in: game).map(\.lemmingID), [0, 1])
        XCTAssertEqual(contacts(1, in: game).map(\.position), [.init(x: 41, y: 90), .init(x: 41, y: 90)])
        XCTAssertEqual(game.dioramaActors.map(\.direction), [-1, 1])
        try verifyRestore(game, seed: seed)

        let slow = open(try level(zones: [splitter], actors: [actor(40), actor(37)]))
        slow.tick()
        XCTAssertEqual(try marker(1, in: slow).utility?.direction, 1)
        XCTAssertEqual(contacts(1, in: slow).map(\.direction), [.left])
        for _ in 0..<3 { slow.tick() }
        XCTAssertEqual(contacts(1, in: slow).map(\.direction), [.right])
        XCTAssertEqual(try marker(1, in: slow).utility?.direction, -1)
    }

    func testForceReportsOnlyTheDirectionThatTheEngineApplied() throws {
        let zones = [zone(1, .forceRight, x: 23), zone(2, .forceLeft, x: 23), zone(3, .forceRight, x: 40)]
        let game = open(try level(zones: zones, actors: [actor(22), actor(39)]))
        game.tick()
        XCTAssertEqual(game.dioramaActors.map(\.direction), [-1, 1])
        XCTAssertTrue(contacts(1, in: game).isEmpty)
        XCTAssertTrue(contacts(3, in: game).isEmpty)
        XCTAssertEqual(contacts(2, in: game).first?.direction, .left)
        XCTAssertEqual(contacts(2, in: game).first?.position, .init(x: 23, y: 90))
        XCTAssertEqual(try marker(1, in: game).utility?.direction, 1)
    }

    func testTraitGatesReportActualChangesAndThePickupKeepsItsBase() throws {
        let seed = try level(zones: [zone(1, .neutralizer, x: 20, width: 3), zone(2, .deneutralizer, x: 23),
            zone(3, .addSkill, x: 24, skill: .floater), zone(4, .addSkill, x: 25, skill: .glider),
            zone(5, .removeSkills, x: 26, width: 2), zone(6, .pickupSkill, x: 28, skill: .builder, count: 3)],
            actors: [actor(19)], skills: [.builder: .finite(0)])
        var native = seed
        let game = open(seed)
        let original = try marker(6, in: game)
        var changed: [Int] = []
        for _ in 0..<10 {
            game.tick()
            native.tick()
            changed += game.dioramaProps.compactMap(\.utility).flatMap { utility in
                utility.contacts.filter { $0.tick == game.snapshot.tick }.map(\.zoneID)
            }
            XCTAssertEqual(game.dioramaActors.first?.isNeutral, native.lemmings.first?.traits.contains(.neutral))
        }
        XCTAssertEqual(changed, [1, 2, 3, 5, 6])
        let used = try marker(6, in: game)
        XCTAssertTrue(original.hasSamePlacement(as: used))
        XCTAssertEqual(used.utility?.phase, .spent)
        XCTAssertEqual(used.utility?.skill, .builder)
        XCTAssertEqual(used.utility?.skillCount, 3)
        XCTAssertEqual(native.skills[.builder], .finite(3))
        try verifyRestore(game, seed: seed)
    }

    func testTriggeredAndOneShotGadgetsUseTheirNativeCycle() throws {
        let seed = try level(zones: [zone(1, .animation, x: 27, width: 12, frames: 4),
            zone(2, .animationOnce, x: 52, width: 12, frames: 4)], actors: [actor(26), actor(51)])
        let game = open(seed)
        XCTAssertEqual(try marker(1, in: game).utility?.phase, .ready)
        XCTAssertEqual(try marker(2, in: game).utility?.phase, .ready)
        game.tick()
        for id in [1, 2] {
            let state = try XCTUnwrap(marker(id, in: game).utility)
            XCTAssertEqual(state.phase, .cycling)
            XCTAssertEqual(state.frame, id == 1 ? 1 : 2)
            XCTAssertEqual(state.frames, 4)
            XCTAssertEqual(contacts(id, in: game).count, 1)
        }
        try verifyRestore(game, seed: seed)
        game.tick(); game.tick()
        XCTAssertEqual(try marker(1, in: game).utility?.frame, 3)
        XCTAssertEqual(try marker(2, in: game).utility?.phase, .spent)
        game.tick()
        XCTAssertEqual(try marker(1, in: game).utility?.phase, .ready)
        game.tick()
        XCTAssertEqual(contacts(1, in: game).count, 1)
        XCTAssertTrue(contacts(2, in: game).isEmpty)
    }

    func testUpdraftUsageBeginsAtTheNativeCellAndShowsRealDescent() throws {
        let draft = NeoLemmixZone(id: 1, effect: .updraft, bounds: .init(x: 57, y: 35, width: 6, height: 28))
        let seed = try level(zones: [draft], actors: [actor(60, y: 32), actor(61, y: 32), actor(70, y: 32)])
        let game = open(seed)
        game.tick()
        let arrival = try XCTUnwrap(contacts(1, in: game).first)
        XCTAssertEqual(arrival.position, .init(x: 60, y: 35))
        XCTAssertEqual(contacts(1, in: game).count, 1)
        game.tick()
        XCTAssertEqual(game.dioramaActors.map(\.foot.y), [37, 37, 38])
        XCTAssertEqual(contacts(1, in: game).first?.position.y, 35)
        try verifyRestore(game, seed: seed)
    }

    func testPadRecordsTheNativeLandingAndHonoursProtectionAndWater() throws {
        let hard = zone(1, .splatPad, x: 41)
        let soft = zone(2, .antiSplatPad, x: 41)
        let water = zone(3, .water, x: 41)
        for (zones, action, pad) in [([hard], "splatting", 1), ([hard, soft], "walking", 2),
                                     ([hard, water], "drowning", 0)] {
            let seed = try level(zones: zones, actors: [actor(41, y: 85)])
            let game = open(seed)
            for _ in 0..<8 where game.dioramaActors.first?.action == "falling" { game.tick() }
            XCTAssertEqual(game.dioramaActors.first?.action, action)
            let hits = game.dioramaProps.compactMap(\.utility).flatMap(\.contacts)
            XCTAssertEqual(hits.map(\.zoneID), pad == 0 ? [] : [pad])
            if let hit = hits.first {
                XCTAssertEqual(hit.position, .init(x: 41, y: 90))
                XCTAssertEqual(hit.tick, game.snapshot.tick)
            }
            try verifyRestore(game, seed: seed)
        }
    }

    private func zone(_ id: Int, _ effect: NeoLemmixZoneEffect, x: Int, width: Int = 1,
                      direction: NeoLemmixDirection? = nil, skill: NeoLemmixSkill? = nil,
                      count: Int? = nil, frames: Int? = nil) -> NeoLemmixZone {
        .init(id: id, effect: effect, bounds: .init(x: x, y: 90, width: width, height: 1),
              skill: skill, skillCount: count, direction: direction, animationFrames: frames ?? 1)
    }

    private func actor(_ x: Int, y: Int = 90, direction: NeoLemmixDirection = .right) -> NeoLemmixPreplacedLemming {
        .init(position: .init(x: x, y: y), direction: direction)
    }

    private func level(zones: [NeoLemmixZone], actors: [NeoLemmixPreplacedLemming],
                       skills: [NeoLemmixSkill: NeoLemmixSkillSupply] = [:]) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 144, height: 120)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 90) }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: actors.count, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones, preplacedLemmings: actors, skills: skills))
    }

    private func open(_ seed: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: seed, controls: [.builder], engineFingerprint: "neo", levelIdentifier: "vision/utility",
              levelIndex: 0, levelFingerprint: "utility-fixture")
    }

    private func marker(_ id: Int, in game: NeoLemmixMobileSession) throws -> MobileDioramaProp {
        try XCTUnwrap(game.dioramaProps.first { $0.utility?.id == id })
    }

    private func contacts(_ id: Int, in game: NeoLemmixMobileSession) -> [NeoLemmixUtilityCue] {
        game.dioramaProps.compactMap(\.utility).first { $0.id == id }?.contacts.filter { $0.tick == game.snapshot.tick } ?? []
    }

    private func verifyRestore(_ game: NeoLemmixMobileSession, seed: NeoLemmixSimulation) throws {
        let restored = open(seed)
        try restored.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(restored.dioramaProps, game.dioramaProps)
        XCTAssertEqual(restored.dioramaActors, game.dioramaActors)
        XCTAssertTrue(restored.stepBackward())
        restored.tick()
        XCTAssertEqual(restored.dioramaProps, game.dioramaProps)
        XCTAssertEqual(restored.dioramaActors, game.dioramaActors)
    }
}
