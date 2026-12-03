import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaLaserTests: XCTestCase {
    func testBeamUsesTheNativeOriginAndTargetOnTheCutTick() throws {
        for facing in [NeoLemmixDirection.right, .left] {
            let seed = try fixture(.clay, facing: facing)
            var native = seed
            let game = open(seed)
            XCTAssertTrue(native.assign(skill: .laserer, to: 0).wasAssigned)
            XCTAssertTrue(game.assign(control: 0, to: 0))
            XCTAssertEqual(equipment(in: game)?.kind, .neoLaser)
            XCTAssertEqual(equipment(in: game)?.output, .idle)
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)

            let initial = native.terrain.solidMask
            native.tick(); game.tick()
            let worker = try XCTUnwrap(native.lemmings.first)
            let tip = try XCTUnwrap(worker.laserHitPoint)
            let object = try XCTUnwrap(game.dioramaDynamics.objects.first)
            let beam = try XCTUnwrap(beam(from: object))
            XCTAssertEqual(object.id, .emission(0))
            XCTAssertEqual(object.kind, .neoLaser)
            XCTAssertEqual(object.anchor, .init(x: Double(50 + 2 * facing.rawValue), y: 69))
            XCTAssertEqual(beam.target, .init(x: Double(tip.x), y: Double(tip.y)))
            XCTAssertEqual(beam.facing, facing.rawValue)
            XCTAssertEqual(beam.frame, worker.animationFrame)
            XCTAssertEqual(beam.outcome, .cut)
            XCTAssertEqual(equipment(in: game)?.output, .laser(beam))
            XCTAssertEqual(game.dioramaTerrain?.solid, native.terrain.solidMask)
            let removed = zip(initial, native.terrain.solidMask).count { $0 != $1 }
            XCTAssertGreaterThan(removed, 0)
            XCTAssertEqual(game.dioramaTerrainContacts.last?.pixelCount, removed)
            XCTAssertEqual(game.dioramaTerrainContacts.last?.tick, game.snapshot.tick)

            let payload = try game.checkpointPayload()
            var checkpoint = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
            var state = try XCTUnwrap(checkpoint["simulation"] as? [String: Any])
            state.removeValue(forKey: "laserCues")
            checkpoint["simulation"] = state
            let reopened = open(seed)
            try reopened.restoreCheckpointPayload(JSONSerialization.data(withJSONObject: checkpoint))
            XCTAssertEqual(reopened.dioramaDynamics.objects, [object])
            XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
            XCTAssertTrue(reopened.stepBackward())
            XCTAssertTrue(reopened.dioramaDynamics.objects.isEmpty)
            XCTAssertEqual(equipment(in: reopened)?.output, .idle)

            checkpoint.removeValue(forKey: "inputs")
            let raw = open(seed)
            try raw.restoreCheckpointPayload(JSONSerialization.data(withJSONObject: checkpoint))
            let rawBeam = try XCTUnwrap(raw.dioramaDynamics.objects.compactMap(self.beam).first)
            XCTAssertEqual(rawBeam.origin, beam.origin)
            XCTAssertEqual(rawBeam.target, beam.target)
            XCTAssertEqual(rawBeam.outcome, .touch)
        }
    }

    func testSteelAndOneWayTerrainKeepTheLastBlockedHit() throws {
        for barrier in [Target.steel, .oneWay] {
            let seed = try fixture(barrier)
            let game = open(seed)
            XCTAssertTrue(game.assign(control: 0, to: 0))
            for frame in 1...10 {
                game.tick()
                let object = try XCTUnwrap(game.dioramaDynamics.objects.first)
                let shot = try XCTUnwrap(beam(from: object))
                XCTAssertEqual(shot.outcome, .blocked)
                XCTAssertEqual(shot.frame, frame)
                XCTAssertEqual(equipment(in: game)?.output, .laser(shot))
                XCTAssertEqual(game.dioramaActors.first?.action, frame < 10 ? "lasering" : "walking")
                XCTAssertEqual(game.dioramaTerrain?.solid, seed.terrain.solidMask)
                XCTAssertTrue(game.dioramaTerrainContacts.isEmpty)
            }
            let final = game.dioramaDynamics.objects
            let saved = try game.checkpointPayload()
            game.tick()
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
            XCTAssertNil(equipment(in: game))
            try game.restoreCheckpointPayload(saved)
            XCTAssertEqual(game.dioramaDynamics.objects, final)
        }
    }

    func testOpenAirRetainsTheHeldToolUntilTheNativeTimeout() throws {
        let game = try open(fixture(.none))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for _ in 0..<9 {
            game.tick()
            XCTAssertEqual(equipment(in: game)?.output, .idle)
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        }
        game.tick()
        XCTAssertNil(equipment(in: game))
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        XCTAssertEqual(game.dioramaActors.first?.action, "walking")
    }

    func testCloneWaitsForItsOwnSweepAndThenFiresInTheOppositeDirection() throws {
        let seed = try fixture(.steel, bothSides: true)
        let game = open(seed)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        game.tick()
        XCTAssertTrue(game.assign(control: 1, to: 0))
        XCTAssertEqual(game.dioramaActors.map(\.direction), [1, -1])
        XCTAssertEqual(game.dioramaDynamics.objects.filter { $0.kind == .neoLaser }.map(\.id), [.emission(0)])
        XCTAssertEqual(equipment(in: game, id: 1)?.output, .idle)

        game.tick()
        let beams = game.dioramaDynamics.objects.compactMap(beam)
        XCTAssertEqual(game.dioramaDynamics.objects.filter { $0.kind == .neoLaser }.map(\.id), [.emission(0), .emission(1)])
        XCTAssertEqual(beams.map(\.facing), [1, -1])
        XCTAssertTrue(beams.allSatisfy { $0.outcome == .blocked })
        XCTAssertGreaterThan(try XCTUnwrap(beams.first).target.x, 50)
        XCTAssertLessThan(try XCTUnwrap(beams.last).target.x, 50)
        let resumed = open(seed)
        try resumed.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(resumed.dioramaDynamics, game.dioramaDynamics)
        XCTAssertEqual(resumed.dioramaActors, game.dioramaActors)
    }

    func testForceFieldTurnsTheNextBeam() throws {
        let forceLeft = NeoLemmixZone(id: 0, effect: .forceLeft, bounds: .init(x: 50, y: 74, width: 1, height: 1))
        let game = try open(fixture(.steel, bothSides: true, zones: [forceLeft]))
        XCTAssertTrue(game.assign(control: 0, to: 0))

        game.tick()
        let first = try XCTUnwrap(game.dioramaDynamics.objects.compactMap(beam).first)
        XCTAssertEqual(game.dioramaActors.first?.direction, -1)
        XCTAssertEqual(first.facing, 1)
        XCTAssertEqual(first.origin.x, 52)
        XCTAssertGreaterThan(first.target.x, 52)
        XCTAssertEqual(equipment(in: game)?.output, .laser(first))

        game.tick()
        let next = try XCTUnwrap(game.dioramaDynamics.objects.compactMap(beam).first)
        XCTAssertEqual(next.facing, -1)
        XCTAssertEqual(next.origin.x, 48)
        XCTAssertLessThan(next.target.x, 48)
        XCTAssertEqual(equipment(in: game)?.output, .laser(next))
    }

    private enum Target { case clay, steel, oneWay, none }

    private func fixture(_ target: Target, facing: NeoLemmixDirection = .right,
                         bothSides: Bool = false, zones: [NeoLemmixZone] = []) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 74) }
        if target != .none {
            for x in 22...78 where (14...27).contains(bothSides ? abs(x - 50) : (x - 50) * facing.rawValue) {
                for y in 47...61 {
                    terrain.setSolid(true, x: x, y: y)
                    if target == .steel { terrain.setSteel(true, x: x, y: y) }
                    if target == .oneWay { terrain.setOneWay(.left, x: x, y: y) }
                }
            }
        }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: 1, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones,
            preplacedLemmings: [.init(position: .init(x: 50, y: 74), direction: facing)],
            skills: [.laserer: .finite(1), .cloner: .finite(1)]))
    }

    private func open(_ seed: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: seed, controls: [.laserer, .cloner], engineFingerprint: "neo", levelIdentifier: "vision/laser",
              levelIndex: 0, levelFingerprint: "laser-fixture")
    }

    private func equipment(in game: NeoLemmixMobileSession, id: Int = 0) -> MobileDioramaSkill.Equipment? {
        guard case let .equipment(tool) = game.dioramaActors.first(where: { $0.id == id })?.skill else { return nil }
        return tool
    }

    private func beam(from item: MobileDioramaMovingObject) -> MobileDioramaLaser? {
        guard case let .neoLaser(shot) = item.motion else { return nil }
        return shot
    }
}
