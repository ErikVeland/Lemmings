import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaFanTests: XCTestCase {
    func testPressureAndChainResponseFollowTheNativeClockThroughRestoreAndRelease() throws {
        let seed = try fixture(chains: [.init(id: 31, x: 63, y: 58, count: 5, controls: [])])
        var reference = seed
        let game = session(seed)
        let origin = MobilePoint(x: 44, y: 20)
        game.setFan(at: origin, active: true)
        reference.setFan(x: 44, y: 20, active: true)
        for age in 0...79 {
            let fan = try XCTUnwrap(game.dioramaDynamics.fan)
            XCTAssertEqual(fan.anchor, origin)
            XCTAssertEqual(fan.heldTicks, min(age, 74))
            XCTAssertEqual(fan.power, Lemmings2FanPhysics.power(heldTicks: age))
            if age < 8 { XCTAssertTrue(fan.drafts.isEmpty) }
            if age == 74 {
                let chain = try XCTUnwrap(fan.drafts.first { $0.target == .chain(31) })
                XCTAssertEqual(chain.point, .init(x: 63, y: 20))
                XCTAssertEqual(chain.visualPoint, .init(x: 70, y: 69))
                XCTAssertEqual(chain.force.x, 1)
                XCTAssertEqual(chain.force.y, 0)
                XCTAssertGreaterThan(reference.chains[0].amplitude, 4)

                let restored = session(seed)
                try restored.restoreCheckpointPayload(game.checkpointPayload())
                XCTAssertEqual(restored.dioramaDynamics, game.dioramaDynamics)
                XCTAssertTrue(restored.stepBackward())
                XCTAssertEqual(restored.dioramaDynamics.fan?.heldTicks, 73)
                restored.tick()
                XCTAssertEqual(restored.dioramaDynamics, game.dioramaDynamics)
            }
            reference.step()
            game.tick()
        }
        let cap = try XCTUnwrap(game.dioramaDynamics.fan)
        game.tick()
        XCTAssertEqual(try XCTUnwrap(game.dioramaDynamics.fan).poweredTicks - cap.poweredTicks, 1, accuracy: 0.00001)
        game.setFan(at: .init(x: 86, y: 20), active: true)
        XCTAssertEqual(game.dioramaDynamics.fan?.heldTicks, 74)
        XCTAssertEqual(game.dioramaDynamics.fan?.drafts, [])
        game.tick()
        XCTAssertEqual(game.dioramaDynamics.fan?.drafts.first?.force.x, -1)
        game.releasePointerInput()
        XCTAssertNil(game.dioramaDynamics.fan)
        game.setFan(at: origin, active: true)
        XCTAssertEqual(game.dioramaDynamics.fan?.power, 0)
        XCTAssertEqual(game.dioramaDynamics.fan?.heldTicks, 0)
        XCTAssertEqual(game.dioramaDynamics.fan?.drafts, [])
    }

    func testParachuterDraftUsesActualProbeAndDropsOutsideTheNativeRange() throws {
        let seed = try fixture(release: 79)
        var reference = seed
        let game = session(seed)
        game.setFan(at: .init(x: 28, y: 16), active: true)
        reference.setFan(x: 28, y: 16, active: true)
        for _ in 0..<79 { game.tick(); reference.step() }
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertTrue(reference.assign(slot: 0, to: 0))
        for _ in 0..<28 {
            let previous = try XCTUnwrap(reference.lemmings.first)
            game.tick(); reference.step()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            let expected = try XCTUnwrap(reference.lemmings.first)
            XCTAssertEqual(actor.foot, .init(x: Double(expected.x), y: Double(expected.y)))
            if let draft = game.dioramaDynamics.fan?.drafts.first {
                XCTAssertEqual(draft.target, .lemming(0, .parachute))
                XCTAssertEqual(previous.state, .parachuting)
                XCTAssertEqual(draft.point, .init(x: Double(previous.x), y: Double(previous.y - 16)))
                XCTAssertGreaterThan(draft.force.x, 0)
                XCTAssertEqual(draft.force.y, 0)
                game.setFan(at: .init(x: 215, y: Double(expected.y - 16)), active: true)
                XCTAssertTrue(game.dioramaDynamics.fan?.drafts.isEmpty == true)
                game.tick()
                XCTAssertTrue(game.dioramaDynamics.fan?.drafts.isEmpty == true)
                XCTAssertEqual(game.dioramaActors.first?.action, "parachuting")
                return
            }
        }
        XCTFail("The fan did not reach the Parachuter")
    }

    func testEveryFanDrivenSkillUsesItsOwnProbeAndMotionAxes() throws {
        let cases: [(Lemmings2Runtime.Skill, Lemmings2FanPhysics.Mode, Double)] = [
            (.parachuter, .parachute, 16), (.ballooner, .balloon, 20), (.icarusWings, .icarus, 6),
            (.hangGlider, .hangGlider, 2), (.jetPack, .jetPack, 5), (.twister, .twister, 5),
            (.magicCarpet, .magicCarpet, 2), (.surfer, .surfer, 8)
        ]
        XCTAssertEqual(Set(cases.map { $0.1 }), Set(Lemmings2FanPhysics.Mode.allCases))
        for (skill, mode, height) in cases {
            let game = session(try fixture(release: 79, skill: skill))
            game.setFan(at: .init(x: 4, y: 5), active: true)
            for _ in 0..<79 { game.tick() }
            XCTAssertTrue(game.assign(control: 0, to: 0), "Assignment for \(skill)")
            var sampled = false
            for _ in 0..<32 {
                let actor = try XCTUnwrap(game.dioramaActors.first)
                let probe = MobilePoint(x: actor.foot.x, y: actor.foot.y - height)
                game.setFan(at: .init(x: probe.x - 21, y: probe.y - 9), active: true)
                game.tick()
                if let draft = game.dioramaDynamics.fan?.drafts.first {
                    XCTAssertEqual(draft.target, .lemming(0, mode))
                    XCTAssertEqual(draft.point, probe)
                    XCTAssertEqual(draft.visualPoint, probe)
                    XCTAssertEqual(draft.force.x == 0, mode == .magicCarpet || mode == .hangGlider)
                    XCTAssertEqual(draft.force.y == 0, mode == .parachute || mode == .surfer)
                    sampled = true
                    break
                }
            }
            XCTAssertTrue(sampled, "Fan force for \(skill)")
        }
    }

    private func fixture(release: Int = 200, skill: Lemmings2Runtime.Skill = .parachuter,
                         chains: [Lemmings2Chain] = []) throws -> Lemmings2Runtime {
        let width = 240, height = 170, floor = 150
        let solid = (0..<(width * height)).map { $0 / width >= floor }
        let pixel = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [6], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: pixel, basher: Array(repeating: pixel, count: 8),
            miner: Array(repeating: pixel, count: 4), exploder: pixel, brick: pixel,
            stacker: [pixel, pixel], platformer: pixel, twister: pixel)
        let entranceY = skill == .parachuter ? 18 : skill == .surfer ? 120 : floor
        let water: [Lemmings2Runtime.Rect] = skill == .surfer ? [.init(x: 6, y: 117, width: 180, height: 30)] : []
        return try .init(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 6 : 0 }, solid: solid, palette: Array(repeating: 255, count: 1024),
            entrance: .init(x: 54, y: entranceY, width: 1, height: 1), exits: [.init(x: 222, y: 142, width: 10, height: 12)],
            skills: [skill], supplies: [1], total: 1, timeLimit: 120, releaseInterval: 23,
            terrainMasks: masks, firstReleaseTick: release, hazards: water, chains: chains))
    }

    private func session(_ runtime: Lemmings2Runtime) -> Lemmings2MobileSession {
        .init(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/fan", levelIndex: 0, levelFingerprint: "fan")
    }
}
