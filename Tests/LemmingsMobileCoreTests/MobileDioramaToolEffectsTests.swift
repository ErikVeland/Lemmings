import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaToolEffectsTests: XCTestCase {
    func testBazookaAndMortarKeepTheNativeReleaseThroughRestore() throws {
        let cases: [(Lemmings2Runtime.Skill, MobileDioramaSkill.Equipment.Kind, MobileDioramaMovingObject.Kind, Int)] = [
            (.bazooka, .bazooka, .rocket, 10), (.mortar, .mortar, .mortar, 12)
        ]
        for (skill, tool, shot, release) in cases {
            var native = try fixture(for: skill)
            let game = session(native)
            let worker = try assign(game, native: &native)
            for _ in 0..<(release - 1) { game.tick(); native.step() }
            XCTAssertEqual(toolState(in: game, worker)?.kind, tool)
            XCTAssertEqual(toolState(in: game, worker)?.output, .idle)
            XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == shot })

            game.tick(); native.step()
            let projectile = try XCTUnwrap(native.projectiles.first)
            let moving = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.kind == shot })
            XCTAssertEqual(toolState(in: game, worker)?.output, .shot(age: 0))
            XCTAssertEqual(moving.id, .projectile(projectile.launchID))
            XCTAssertEqual(moving.anchor, .init(x: Double(projectile.tip.x), y: Double(projectile.tip.y)))

            let saved = try game.checkpointPayload()
            game.tick(); game.tick()
            XCTAssertEqual(toolState(in: game, worker)?.output, .shot(age: 2))
            try game.restoreCheckpointPayload(saved)
            XCTAssertEqual(toolState(in: game, worker)?.output, .shot(age: 0))
            XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == moving.id }, moving)
            XCTAssertTrue(game.rewind(seconds: 1 / game.ticksPerSecond))
            XCTAssertEqual(toolState(in: game, worker)?.output, .idle)
        }
    }

    func testLaserFollowsTheLiveNativeSegmentCount() throws {
        var native = try fixture(for: .laserBlaster, terrain: { _, y in (26...32).contains(y) })
        let game = session(native)
        let worker = try assign(game, native: &native)
        XCTAssertEqual(toolState(in: game, worker)?.output, .idle)
        XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == .laser })

        var ends: Set<Double> = []
        for _ in 0..<65 {
            game.tick(); native.step()
            let actor = try XCTUnwrap(native.lemmings.first)
            let beam = game.dioramaDynamics.objects.first { $0.id == .emission(worker) }
            if actor.state != .lasering || actor.work < 0 {
                XCTAssertNil(beam)
                continue
            }
            let origin = MobilePoint(x: Double(actor.x + 2 * actor.direction), y: Double(actor.y - 9))
            let end = MobilePoint(x: origin.x, y: Double(actor.y - 17 - 8 * actor.work))
            XCTAssertEqual(beam?.anchor, origin)
            XCTAssertEqual(beam?.motion, .emission(end: end, span: 6, frame: actor.age))
            XCTAssertEqual(toolState(in: game, worker)?.output, .stream(outlet: origin))
            ends.insert(end.y)
        }
        XCTAssertGreaterThan(ends.count, 1)
        XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == .laser })
    }

    func testFlameCommitsTheDirectedPlumeAndCutTogether() throws {
        for facing in [1, -1] {
            var native = try fixture(for: .flameThrower, facing: facing, terrain: { x, y in
                (54...67).contains(y) && (facing > 0 ? (67...86).contains(x) : (26...42).contains(x))
            })
            let game = session(native)
            let worker = try assign(game, native: &native)
            XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == .flame })
            game.tick(); native.step()
            let actor = try XCTUnwrap(native.lemmings.first)
            let outlet = MobilePoint(x: Double(actor.x) + 2.5 * Double(facing), y: Double(actor.y - 4))
            let end = MobilePoint(x: Double(actor.x + 32 * facing), y: outlet.y)
            XCTAssertEqual(toolState(in: game, worker)?.output, .stream(outlet: outlet))
            let flame = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.kind == .flame })
            XCTAssertEqual(flame.motion, .emission(end: end, span: 16, frame: 1))
            XCTAssertTrue(game.dioramaTerrainContacts.contains { $0.tick == game.snapshot.tick && $0.outcome == .cut })
            let saved = try game.checkpointPayload()
            for _ in 0..<15 { game.tick() }
            XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == .flame })
            try game.restoreCheckpointPayload(saved)
            XCTAssertEqual(game.dioramaDynamics.objects.first { $0.kind == .flame }, flame)
        }
    }

    func testAllPourersShowNativeParticlesUntilTheCellsSettle() throws {
        let cases: [(Lemmings2Runtime.Skill, MobileDioramaMovingObject.Kind)] = [
            (.filler, .fillGrain), (.sandPourer, .sandGrain), (.gluePourer, .glueDrop)
        ]
        for (skill, particle) in cases {
            var native = try fixture(for: skill, floor: { (58..<94).contains($0) ? 97 : 68 })
            let game = session(native)
            let worker = try assign(game, native: &native)
            for _ in 0..<4 { game.tick(); native.step() }
            XCTAssertEqual(toolState(in: game, worker)?.output, .idle)
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)

            game.tick(); native.step()
            let actor = try XCTUnwrap(native.lemmings.first)
            XCTAssertEqual(toolState(in: game, worker)?.output,
                           .stream(outlet: .init(x: Double(actor.x + 4 * actor.direction), y: Double(actor.y) - 8.5)))
            let first = try XCTUnwrap(game.dioramaDynamics.objects.first)
            XCTAssertEqual(first.kind, particle)
            let firstTick = try game.checkpointPayload()
            var sawSettledCell = false
            var sawDrain = false
            for _ in 0..<115 {
                let previous = game.dioramaDynamics.objects
                let revision = native.terrainRevision
                game.tick(); native.step()
                let live = game.dioramaDynamics.objects
                XCTAssertEqual(live.map(\.anchor), native.fillParticles.map { .init(x: Double($0.x), y: Double($0.y)) })
                XCTAssertEqual(Set(live.map(\.id)).count, live.count)
                if revision != native.terrainRevision {
                    let liveIDs = Set(live.map(\.id))
                    XCTAssertTrue(previous.contains { !liveIDs.contains($0.id) }, skill.name)
                    sawSettledCell = true
                }
                if toolState(in: game, worker) == nil && !live.isEmpty { sawDrain = true }
            }
            XCTAssertTrue(sawSettledCell, skill.name)
            XCTAssertTrue(sawDrain, skill.name)
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty, skill.name)
            try game.restoreCheckpointPayload(firstTick)
            XCTAssertEqual(game.dioramaDynamics.objects.first, first)
        }
    }

    func testBlockedPouringSpoutStaysDry() throws {
        var native = try fixture(for: .gluePourer, terrain: { x, y in x == 59 && (59...60).contains(y) })
        let game = session(native)
        let worker = try assign(game, native: &native, x: 55)
        for _ in 0..<11 {
            game.tick()
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
            if let tool = toolState(in: game, worker) { XCTAssertEqual(tool.output, .idle) }
        }
    }

    func testSimultaneousPourersKeepSeparateGrainIdentitiesAfterRestore() throws {
        var native = try fixture(for: .sandPourer, floor: { (58..<94).contains($0) ? 97 : 68 }, releaseInterval: 11)
        let game = session(native)
        let first = try assign(game, native: &native)
        let second = try assign(game, native: &native, excluding: first)
        for _ in 0..<12 { game.tick(); native.step() }
        let actual = game.dioramaDynamics.objects
        let expectedOwners = Set([first, second])
        let owners = actual.compactMap { item -> Int? in
            if case let .fill(owner, _, _) = item.id { return owner }
            return nil
        }
        XCTAssertEqual(Set(owners), expectedOwners)
        XCTAssertEqual(Set(actual.map(\.id)).count, actual.count)
        XCTAssertEqual(actual.map(\.anchor), native.fillParticles.map { .init(x: Double($0.x), y: Double($0.y)) })
        let saved = try game.checkpointPayload()
        game.tick()
        try game.restoreCheckpointPayload(saved)
        XCTAssertEqual(game.dioramaDynamics.objects, actual)
    }

    private func fixture(for skill: Lemmings2Runtime.Skill, facing: Int = 1, floor: (Int) -> Int = { _ in 68 },
                         releaseInterval: Int = 211, terrain: (Int, Int) -> Bool = { _, _ in false }) throws -> Lemmings2Runtime {
        let width = 256, height = 105
        let solid = (0..<(width * height)).map { cell in
            let x = cell % width, y = cell / width
            return y >= floor(x) || (facing < 0 && (75...106).contains(x) && y >= 43) || terrain(x, y)
        }
        let unit = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [3], opaque: [true])
        let laser = Lemmings2SpriteFrame(x: 5, y: 0, width: 11, height: 8, pixels: Array(repeating: 3, count: 88),
                                        opaque: (0..<88).map { $0 % 11 < 6 })
        let flame = Lemmings2SpriteFrame(x: 0, y: 0, width: 32, height: 16,
                                        pixels: Array(repeating: 3, count: 512), opaque: Array(repeating: true, count: 512))
        let masks = try Lemmings2TerrainMasks(digger: unit, basher: Array(repeating: unit, count: 8),
            miner: Array(repeating: unit, count: 4), exploder: unit, brick: unit, stacker: [unit, unit],
            platformer: unit, laser: [laser], flame: [flame, flame], blast: unit)
        return try .init(configuration: .init(width: width, height: height, pixels: solid.map { $0 ? 3 : 0 }, solid: solid,
            palette: Array(repeating: 255, count: 1_024), entrance: .init(x: facing < 0 ? 62 : 20, y: 63, width: 1, height: 1),
            exits: [.init(x: 239, y: 66, width: 8, height: 8)], skills: [skill, .bomber], supplies: [4, 4],
            total: 2, timeLimit: 200, releaseInterval: releaseInterval, terrainMasks: masks, firstReleaseTick: 1))
    }

    private func session(_ native: Lemmings2Runtime) -> Lemmings2MobileSession {
        .init(runtime: native, engineFingerprint: "l2", levelIdentifier: "vision/tools",
              levelIndex: 0, levelFingerprint: "tool-effects-fixture")
    }

    private func assign(_ game: Lemmings2MobileSession, native: inout Lemmings2Runtime, x: Int = 55,
                        excluding earlier: Int? = nil) throws -> Int {
        let left = native.isSolid(75, 52)
        for _ in 0..<140 {
            if let actor = native.lemmings.first(where: { $0.id != earlier && $0.state == .walking
                && $0.direction == (left ? -1 : 1) && $0.x == x }) {
                let id = actor.id
                XCTAssertTrue(native.assign(slot: 0, to: id))
                XCTAssertTrue(game.assign(control: 0, to: id))
                return id
            }
            native.step(); game.tick()
        }
        return try XCTUnwrap(nil as Int?, "The worker did not reach the assignment position.")
    }

    private func toolState(in game: Lemmings2MobileSession, _ id: Int) -> MobileDioramaSkill.Equipment? {
        guard case let .equipment(tool) = game.dioramaActors.first(where: { $0.id == id })?.skill else { return nil }
        return tool
    }
}
