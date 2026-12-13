import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaJumpTests: XCTestCase {
    func testClassicStepUsesTheNativeLedgeAndTheApproach() throws {
        for rise in [3, 6] {
            let width = 96, height = 64
            let solid = Data((0..<(width * height)).map {
                $0 / width >= ($0 % width < 45 ? 40 : 40 - rise) ? 1 : 0
            })
            let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                                steelMask: Data(repeating: 0, count: solid.count))
            let native = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
                requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 99, entrances: [.init(x: 20, y: 31)],
                maximumX: width - 1, maximumY: height - 1))
            func open() -> ClassicMobileSession {
                .init(simulation: native, levelIdentifier: "vision/step", levelIndex: 0)
            }
            let game = open()
            for _ in 0..<180 where game.dioramaActors.first?.action != "jumping" { game.tick() }
            let first = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(first.action, "jumping")
            XCTAssertEqual(first.jump, .stepUp(leading: .init(x: 45.5, y: Double(40 - rise)),
                                               trailing: .init(x: 44.5, y: 40)))
            XCTAssertEqual(first.foot, .init(x: 45, y: 38))
            let restored = open()
            try restored.restoreCheckpointPayload(game.checkpointPayload())
            XCTAssertEqual(restored.dioramaActors.first, first)
            for _ in 0..<4 where game.dioramaActors.first?.action == "jumping" { game.tick() }
            XCTAssertEqual(game.dioramaActors.first?.foot, .init(x: 45, y: Double(40 - rise)))
            XCTAssertNil(game.dioramaActors.first?.jump)
        }
    }

    func testNeoAscenderRetainsContactAcrossItsSingleArtworkFrame() throws {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<128 {
            for y in (x < 41 ? 64 : 58)..<96 { terrain.setSolid(true, x: x, y: y) }
        }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [], preplacedLemmings: [.init(position: .init(x: 40, y: 64))]))
        let game = neo(engine, controls: [])
        game.tick()
        for y in [62.0, 60, 58] {
            let actor = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(actor.action, "ascending")
            XCTAssertEqual(actor.animationFrame, 0)
            XCTAssertEqual(actor.foot, .init(x: 41, y: y))
            XCTAssertEqual(actor.jump, .stepUp(leading: .init(x: 41.5, y: 58), trailing: .init(x: 40.5, y: 64)))
            game.tick()
        }
        XCTAssertNil(game.dioramaActors.first?.jump)
    }

    func testNeoJumperUsesTheLastNativeVerticalDisplacement() throws {
        let initial = try neoFixture(skills: [.jumper: .finite(1)])
        let game = neo(initial, controls: [.jumper])
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertEqual(game.dioramaActors.first?.jump, .windUp(kind: .jumper, frame: 0, releaseFrame: 1))
        var previous = try XCTUnwrap(game.dioramaActors.first?.foot)
        var lifts: Set<Float> = []
        for frame in 1...12 {
            game.tick()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            let lift = Float(previous.y - actor.foot.y)
            XCTAssertEqual(actor.jump, .airborne(kind: .jumper, frame: frame, lift: lift))
            lifts.insert(lift)
            previous = actor.foot
        }
        XCTAssertTrue(lifts.contains(where: { $0 > 0 }))
        XCTAssertTrue(lifts.contains(0))
        XCTAssertTrue(lifts.contains(where: { $0 < 0 }))
        let saved = try game.checkpointPayload()
        let reopened = neo(initial, controls: [.jumper])
        try reopened.restoreCheckpointPayload(saved)
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
    }

    func testNeoGliderOpensAtTheNativeTransitionAndTakesTheUpdraft() throws {
        let initial = try neoFixture(skills: [.jumper: .finite(1)], traits: [.glider],
            zones: [.init(id: 1, effect: .updraft, bounds: .init(x: 0, y: 10, width: 127, height: 64))])
        let game = neo(initial, controls: [.jumper])
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for _ in 0..<7 { game.tick(); XCTAssertNil(game.dioramaActors.first?.flight) }
        game.tick()
        let opened = try XCTUnwrap(game.dioramaActors.first?.flight)
        XCTAssertEqual(opened.kind, .neoGlider)
        XCTAssertEqual(opened.phase, .flying)
        XCTAssertEqual(opened.frame, 0)
        XCTAssertNil(game.dioramaActors.first?.jump)
        for _ in 0..<9 { game.tick() }
        let odd = try XCTUnwrap(game.dioramaActors.first?.flight)
        XCTAssertEqual(odd.frame, 9)
        XCTAssertEqual(odd.velocity, [1, 1])
        game.tick()
        XCTAssertEqual(game.dioramaActors.first?.flight?.velocity, [1, 0])
        let saved = try game.checkpointPayload()
        let reopened = neo(initial, controls: [.jumper])
        try reopened.restoreCheckpointPayload(saved)
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertEqual(reopened.dioramaActors.first?.flight, odd)
    }

    func testTribesHopperAndDiverRetainTheirOwnLaunchClocks() throws {
        for skill in [Lemmings2Runtime.Skill.hopper, .diver, .jumper] {
            var native = try tribesFixture(skill)
            let game = Lemmings2MobileSession(runtime: native, engineFingerprint: "l2", levelIdentifier: "vision/jump",
                                             levelIndex: 0, levelFingerprint: "fixture")
            for _ in 0..<12 where native.lemmings.first?.state != .walking { native.step(); game.tick() }
            XCTAssertTrue(native.assign(slot: 0, to: 0))
            XCTAssertTrue(game.assign(control: 0, to: 0))
            let assignmentPoint = try XCTUnwrap(game.dioramaActors.first?.foot)
            var sawWindUp = false, sawAir = false
            for _ in 0..<45 {
                let actor = try XCTUnwrap(native.lemmings.first)
                let snapshot = try XCTUnwrap(game.dioramaActors.first)
                XCTAssertEqual(snapshot.foot, .init(x: Double(actor.x), y: Double(actor.y)))
                switch actor.state {
                case .hopPreparing:
                    XCTAssertEqual(snapshot.jump, .windUp(kind: .hopper, frame: actor.age, releaseFrame: 3))
                    sawWindUp = true
                case .diving where actor.age <= 3:
                    XCTAssertEqual(snapshot.jump, .windUp(kind: .diver, frame: actor.age, releaseFrame: 4))
                    XCTAssertEqual(snapshot.foot, assignmentPoint)
                    sawWindUp = true
                case .hopping, .diving, .jumping:
                    if actor.age > 0 {
                        let kind: MobileDioramaJump.Kind = skill == .hopper ? .hopper : skill == .diver ? .diver : .jumper
                        let physics = try XCTUnwrap(actor.air)
                        XCTAssertEqual(snapshot.jump, .airborne(kind: kind, frame: actor.age, lift: -Float(physics.velocityY)))
                        sawAir = true
                    }
                default: break
                }
                native.step(); game.tick()
            }
            XCTAssertTrue(sawAir)
            if skill != .jumper { XCTAssertTrue(sawWindUp) }
        }
    }

    func testChroniclesJumperKeepsItsNativeAgeAndLanding() throws {
        let width = 160, height = 90
        let native = try Lemmings3Runtime(configuration: .init(width: width, height: height,
            attributes: (0..<(width * height)).map { $0 / width >= 64 ? UInt16(0x20) : 0x1000 },
            entrance: .init(x: 22, y: 58), exits: [.init(x: 150, y: 64)], total: 1,
            releaseInterval: 1, releaseDelay: 0))
        var simulation = native
        let game = Lemmings3MobileSession(runtime: native, engineFingerprint: "l3", levelIdentifier: "vision/jump",
                                         levelIndex: 0, levelFingerprint: "fixture")
        for _ in 0..<20 where simulation.lemmings.first?.state != .walking { simulation.step(); game.tick() }
        let slot = try XCTUnwrap(Lemmings3Runtime.Action.allCases.firstIndex(of: .jumper))
        XCTAssertTrue(simulation.assign(.jumper, to: 0))
        XCTAssertTrue(game.assign(control: slot, to: 0))
        XCTAssertEqual(game.dioramaActors.first?.jump, .windUp(kind: .jumper, frame: 0, releaseFrame: 1))
        var sawLanding = false
        for _ in 0..<34 {
            simulation.step(); game.tick()
            let actor = try XCTUnwrap(simulation.lemmings.first)
            let snapshot = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(snapshot.foot, .init(x: Double(actor.x), y: Double(actor.y)))
            if actor.state == .jumping {
                XCTAssertEqual(snapshot.jump, .airborne(kind: .jumper, frame: actor.age, lift: -Float(actor.velocityY)))
            }
            if actor.state == .walking {
                XCTAssertNil(snapshot.jump)
                sawLanding = true
                break
            }
        }
        XCTAssertTrue(sawLanding)
    }

    private func neoFixture(skills: [NeoLemmixSkill: NeoLemmixSkillSupply], traits: Set<NeoLemmixTrait> = [],
                            zones: [NeoLemmixZone] = []) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 64) }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: 1, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones,
            preplacedLemmings: [.init(position: .init(x: 40, y: 64), direction: .right, traits: traits)], skills: skills))
    }

    private func neo(_ engine: NeoLemmixSimulation, controls: [NeoLemmixSkill]) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: controls, engineFingerprint: "neo", levelIdentifier: "vision/jump",
              levelIndex: 0, levelFingerprint: "fixture")
    }

    private func tribesFixture(_ skill: Lemmings2Runtime.Skill) throws -> Lemmings2Runtime {
        let width = 256, height = 96
        let solid = (0..<(width * height)).map { $0 / width >= 64 }
        let mask = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [3], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: mask, basher: Array(repeating: mask, count: 8),
            miner: Array(repeating: mask, count: 4), exploder: mask, brick: mask,
            stacker: [mask, mask], platformer: mask)
        return try .init(configuration: .init(width: width, height: height, pixels: solid.map { $0 ? 3 : 0 },
            solid: solid, palette: Array(repeating: 255, count: 1_024), entrance: .init(x: 50, y: 60, width: 1, height: 1),
            exits: [.init(x: 242, y: 60, width: 8, height: 8)], skills: [skill], supplies: [1],
            total: 2, timeLimit: 120, releaseInterval: 120, terrainMasks: masks, firstReleaseTick: 1))
    }
}
