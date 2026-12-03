import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaVaultTests: XCTestCase {
    func testVaultKeepsTheNativePathAndRestoresTheRelease() throws {
        let seed = try fixture(.poleVaulter, floor: 130) { _, y in y >= 130 }
        var native = seed
        let game = session(seed)
        for _ in 0..<2 { native.step(); game.tick() }
        XCTAssertTrue(native.assign(slot: 0, to: 0))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertEqual(game.dioramaActors.first?.vault?.phase, .carrying)
        XCTAssertEqual(game.dioramaActors.first?.vault?.points, [])
        var plantedTip: MobilePoint?
        var startRelease: Data?
        var stages: [MobileDioramaVault.Phase] = []
        for _ in 0..<57 {
            native.step(); game.tick()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            let pose = try XCTUnwrap(actor.vault)
            let raw = native.lemmings[0]
            XCTAssertEqual(actor.foot, point(raw.x, raw.y))
            stages.append(pose.phase)
            if raw.state == .poleVaulting {
                XCTAssertEqual(pose.frame, raw.age)
                XCTAssertEqual(pose.points, raw.pole.map { point($0.x, $0.y) })
                XCTAssertTrue(pose.points.indices.contains(try XCTUnwrap(pose.gripIndex)))
                if pose.phase == .planting || pose.phase == .swinging {
                    if let plantedTip { XCTAssertEqual(pose.points.last, plantedTip) }
                    plantedTip = pose.points.last
                }
            } else {
                XCTAssertEqual(pose.phase, .released)
                XCTAssertTrue(pose.points.isEmpty)
                if pose.frame == 0 {
                    XCTAssertEqual(pose.release?.tick, game.snapshot.tick)
                    XCTAssertEqual(pose.release?.velocityY, Int(try XCTUnwrap(raw.air).velocityY))
                    startRelease = try game.checkpointPayload()
                }
            }
        }
        for phase in [MobileDioramaVault.Phase.carrying, .planting, .swinging, .released] {
            XCTAssertTrue(stages.contains(phase))
        }
        let restored = session(seed)
        try restored.restoreCheckpointPayload(XCTUnwrap(startRelease))
        XCTAssertEqual(restored.dioramaActors.first?.vault?.phase, .released)
        XCTAssertTrue(restored.stepBackward())
        XCTAssertEqual(restored.dioramaActors.first?.vault?.points.last, plantedTip)
    }

    func testBlockedPoleShowsTheNativeTipThenTheShrug() throws {
        let seed = try fixture(.poleVaulter, floor: 130) { x, y in
            y >= 130 || ((60..<64).contains(x) && (112..<125).contains(y))
        }
        let game = session(seed)
        game.tick(); game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for _ in 0..<6 { game.tick() }
        let blocked = try XCTUnwrap(game.dioramaActors.first?.vault)
        XCTAssertEqual(blocked.obstruction, .init(x: 60, y: 117))
        XCTAssertEqual(blocked.obstruction, blocked.points.last)
        game.tick()
        XCTAssertEqual(game.dioramaActors.first?.vault?.phase, .recovering)
        XCTAssertEqual(game.dioramaActors.first?.vault?.points, [])
        XCTAssertNil(game.dioramaActors.first?.vault?.release)
        XCTAssertTrue(game.stepBackward())
        XCTAssertEqual(game.dioramaActors.first?.vault, blocked)
    }

    func testMagnoExportsAllEightPoseOrientationsAndTheRealContactCell() throws {
        let seed = try fixture(.magnoBooter, floor: 75) { x, y in
            (15..<60).contains(x) && (75..<93).contains(y)
        }
        let game = session(seed)
        var native = seed
        for _ in 0..<2 { native.step(); game.tick() }
        XCTAssertTrue(native.assign(slot: 0, to: 0))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        var orientations: Set<Int> = []
        var ceilingSave: Data?
        var ceilingPose: MobileDioramaMagnoBoots?
        for _ in 0..<235 {
            native.step(); game.tick()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            let boots = try XCTUnwrap(native.lemmings[0].magno)
            let display = try XCTUnwrap(actor.magnoBoots)
            XCTAssertEqual(actor.foot, point(boots.displayX, boots.displayY))
            XCTAssertEqual(display.contact, point(boots.x, boots.y))
            XCTAssertTrue(native.isSolid(boots.x, boots.y))
            XCTAssertEqual(display.orientation, boots.frame / 8)
            XCTAssertEqual(display.step, boots.frame % 8)
            if orientations.insert(display.orientation).inserted, display.orientation == 2 {
                ceilingSave = try game.checkpointPayload()
                ceilingPose = display
                XCTAssertNotEqual(actor.foot, display.contact)
            }
        }
        XCTAssertEqual(orientations, Set(0..<8))
        let restored = session(seed)
        try restored.restoreCheckpointPayload(XCTUnwrap(ceilingSave))
        XCTAssertEqual(restored.dioramaActors.first?.magnoBoots, ceilingPose)
    }

    func testMagnoEquipmentClearsWhenNativeContactEnds() throws {
        let seed = try fixture(.magnoBooter, floor: 75) { x, y in (x == 30 && y == 75) || y >= 134 }
        let game = session(seed)
        game.tick(); game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        var lostContact = false
        for _ in 0..<150 {
            game.tick()
            if let actor = game.dioramaActors.first, actor.action == "falling" {
                XCTAssertNil(actor.magnoBoots)
                lostContact = true
                break
            }
        }
        XCTAssertTrue(lostContact)
    }

    private func fixture(_ skill: Lemmings2Runtime.Skill, floor: Int,
                         solid: (Int, Int) -> Bool) throws -> Lemmings2Runtime {
        let width = 260, height = 180
        let terrain = (0..<(width * height)).map { solid($0 % width, $0 / width) }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [6], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        return try .init(configuration: .init(width: width, height: height, pixels: terrain.map { $0 ? 6 : 0 },
            solid: terrain, palette: .init(repeating: 255, count: 1024),
            entrance: .init(x: 30, y: floor - 4, width: 1, height: 1), exits: [.init(x: 244, y: 127, width: 12, height: 7)],
            skills: [skill], supplies: [1], total: 2, timeLimit: 150, releaseInterval: 120,
            terrainMasks: masks, firstReleaseTick: 1))
    }

    private func session(_ seed: Lemmings2Runtime) -> Lemmings2MobileSession {
        .init(runtime: seed, engineFingerprint: "l2", levelIdentifier: "vision/vault", levelIndex: 0, levelFingerprint: "fixture")
    }

    private func point(_ x: Int, _ y: Int) -> MobilePoint { .init(x: Double(x), y: Double(y)) }
}
