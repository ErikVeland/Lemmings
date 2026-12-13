import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaRideTests: XCTestCase {
    func testSkisKeepTheirSpeedThroughTakeoffAndRestoreTheNativeLanding() throws {
        let seed = try fixture(.skier) { x, y in x < 66 ? y >= 80 : y >= 99 }
        let game = session(seed)
        var native = seed
        for _ in 0..<2 { native.step(); game.tick() }
        XCTAssertTrue(native.assign(slot: 0, to: 0))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        var airFrames = 0
        var landed: MobileDioramaRide?
        for _ in 0..<100 {
            game.tick(); native.step()
            let lemming = native.lemmings[0]
            let actor = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(actor.foot, .init(x: Double(lemming.x), y: Double(lemming.y)))
            guard let ride = actor.ride else { continue }
            XCTAssertEqual(ride.kind, .skis)
            XCTAssertEqual(ride.frame, lemming.pose)
            if lemming.state == .skiingAir {
                let air = try XCTUnwrap(lemming.air)
                XCTAssertNil(ride.support)
                XCTAssertEqual(ride.phase, .airborne)
                XCTAssertEqual(ride.velocity, [Float(air.velocityX), -Float(air.velocityY)])
                airFrames += 1
            } else if ride.phase == .grounded {
                XCTAssertEqual(ride.support, actor.foot)
            }
            if ride.contact?.outcome == .land {
                XCTAssertEqual(ride.phase, .grounded)
                XCTAssertEqual(ride.contact?.tick, game.snapshot.tick)
                XCTAssertEqual(ride.contact?.y, lemming.y)
                XCTAssertGreaterThanOrEqual(ride.contact?.velocityY ?? -1, 0)
                landed = ride
                break
            }
        }
        XCTAssertGreaterThan(airFrames, 3)
        XCTAssertNotNil(landed)
        let reopened = session(seed)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaActors.first?.ride, landed)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertEqual(reopened.dioramaActors.first?.ride?.phase, .airborne)
        XCTAssertTrue(reopened.stepForward())
        XCTAssertEqual(reopened.dioramaActors.first?.ride, landed)
    }

    func testRollerRecordsTheWallImpactAndClearsTheShortCue() throws {
        let seed = try fixture(.roller) { x, y in y >= 80 || ((28..<64).contains(x) && y >= 43) }
        let game = session(seed)
        game.tick(); game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for _ in 0..<6 where game.dioramaActors.first?.action != "stunned" { game.tick() }
        let actor = try XCTUnwrap(game.dioramaActors.first)
        let ride = try XCTUnwrap(actor.ride)
        XCTAssertEqual(actor.action, "stunned")
        XCTAssertEqual(ride.kind, .roller)
        XCTAssertEqual(ride.phase, .impact)
        XCTAssertEqual(ride.contact?.outcome, .wall)
        XCTAssertEqual(ride.contact?.tick, game.snapshot.tick)
        XCTAssertEqual(ride.contact?.x, Int(actor.foot.x))
        XCTAssertLessThan(Int(actor.foot.x), 28)
        let reopened = session(seed)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaActors.first?.ride, ride)
        for _ in 0..<9 { reopened.tick() }
        XCTAssertEqual(reopened.dioramaActors.first?.action, "stunned")
        XCTAssertNil(reopened.dioramaActors.first?.ride)
    }

    func testSlowRollerReboundsAndKeepsTheNativeHeadingOnRestore() throws {
        let seed = try fixture(.roller) { x, y in y >= 80 || ((47..<73).contains(x) && y >= 43) }
        let game = session(seed)
        game.tick(); game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for _ in 0..<12 where game.dioramaActors.first?.direction == 1 { game.tick() }
        let actor = try XCTUnwrap(game.dioramaActors.first)
        XCTAssertEqual(actor.direction, -1)
        XCTAssertEqual(actor.ride?.phase, .grounded)
        XCTAssertEqual(actor.ride?.contact?.outcome, .rebound)
        XCTAssertEqual(actor.ride?.contact?.x, Int(actor.foot.x))
        XCTAssertLessThan(actor.ride?.contact?.velocityX ?? 0, 0)
        let restored = session(seed)
        try restored.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(restored.dioramaActors.first, actor)
        XCTAssertTrue(restored.stepBackward())
        XCTAssertEqual(restored.dioramaActors.first?.direction, 1)
        XCTAssertTrue(restored.stepForward())
        XCTAssertEqual(restored.dioramaActors.first, actor)
    }

    func testIceSnapshotsFollowSkateEdgesAndBothHeldRecoveryFrames() throws {
        let seed = try fixture(.skater, ice: [.init(x: 28, y: 80, width: 161, height: 8)]) { _, y in y >= 80 }
        let skating = session(seed), slipping = session(seed)
        var nativeSkater = seed, nativeSlip = seed
        skating.tick(); slipping.tick()
        nativeSkater.step(); nativeSlip.step()
        XCTAssertTrue(skating.assign(control: 0, to: 0))
        XCTAssertTrue(nativeSkater.assign(slot: 0, to: 0))
        var frames = Set<Int>()
        var recoveries = [Int: Int]()
        for _ in 0..<140 {
            skating.tick(); slipping.tick()
            nativeSkater.step(); nativeSlip.step()
            for (game, native) in [(skating, nativeSkater), (slipping, nativeSlip)] {
                let lemming = native.lemmings[0]
                guard let actor = game.dioramaActors.first else { continue }
                let expectedSupport = native.isSolid(lemming.x, lemming.y) ? actor.foot : nil
                switch lemming.state {
                case .skating:
                    let pose = try XCTUnwrap(actor.ride)
                    XCTAssertEqual(pose.kind, .skates)
                    XCTAssertEqual(pose.support, expectedSupport)
                    XCTAssertEqual(pose.frame, lemming.age == 0 ? 0 : lemming.pose)
                    frames.insert(pose.frame)
                case .slipping:
                    XCTAssertEqual(actor.ride?.kind, .slip)
                    XCTAssertEqual(actor.ride?.support, expectedSupport)
                case .iceRecovering:
                    XCTAssertEqual(actor.ride?.kind, .slip)
                    XCTAssertEqual(actor.ride?.phase, .recovering)
                    XCTAssertEqual(actor.ride?.frame, lemming.pose)
                    recoveries[lemming.pose, default: 0] += 1
                default:
                    XCTAssertNil(actor.ride)
                }
            }
        }
        XCTAssertEqual(frames, Set(0..<18))
        XCTAssertGreaterThan(recoveries[4] ?? 0, 1)
        XCTAssertGreaterThan(recoveries[9] ?? 0, 1)
        XCTAssertEqual(skating.dioramaTerrain?.ice, [.init(x: 28, y: 80, width: 161, height: 8)])
        XCTAssertNil(skating.dioramaActors.first?.ride)
    }

    private func fixture(_ skill: Lemmings2Runtime.Skill, ice: [Lemmings2Runtime.Rect] = [],
                         solid: (Int, Int) -> Bool) throws -> Lemmings2Runtime {
        let width = 230, height = 145
        let terrain = (0..<(width * height)).map { solid($0 % width, $0 / width) }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        return try .init(configuration: .init(width: width, height: height, pixels: terrain.map { $0 ? 7 : 0 },
            solid: terrain, palette: .init(repeating: 255, count: 1_024),
            entrance: .init(x: 24, y: 76, width: 1, height: 1), exits: [.init(x: 214, y: 72, width: 7, height: 8)],
            skills: [skill], supplies: [1], total: 2, timeLimit: 120, releaseInterval: 190,
            terrainMasks: masks, firstReleaseTick: 1, ice: ice))
    }

    private func session(_ seed: Lemmings2Runtime) -> Lemmings2MobileSession {
        .init(runtime: seed, engineFingerprint: "l2", levelIdentifier: "vision/ride", levelIndex: 0, levelFingerprint: "fixture")
    }
}
