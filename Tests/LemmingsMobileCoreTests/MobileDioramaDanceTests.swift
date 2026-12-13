import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaDanceTests: XCTestCase {
    func testDanceUsesNativeAgesAndArtPeriodsThroughRestoreAndClone() throws {
        let initial = try fixture(tribe: 0)
        var native = initial
        let timing = MobileDioramaDance.Timing(leader: 14, follower: 70)
        let game = session(initial, timing: timing)
        let leaders = try reachAssignment(in: game, native: &native)
        let leader = leaders[0]
        XCTAssertTrue(game.assign(control: 0, to: leader))
        XCTAssertTrue(native.assign(slot: 0, to: leader))
        XCTAssertEqual(dance(in: game, id: leader)?.role, .leader)
        XCTAssertEqual(dance(in: game, id: leader)?.age, 0)
        for _ in 0..<91 { game.tick(); native.step() }
        let follower = try XCTUnwrap(native.lemmings.first { $0.state == .dancing && $0.age > 70 })
        let exported = try XCTUnwrap(dance(in: game, id: follower.id))
        let partner = try XCTUnwrap(exported.partner)
        XCTAssertEqual(partner.id, leader)
        XCTAssertEqual(partner.foot, game.dioramaActors.first { $0.id == leader }?.foot)
        XCTAssertEqual(exported.age, follower.age)
        XCTAssertEqual(exported.frame, follower.age % 70)
        XCTAssertEqual(exported.period, 70)
        XCTAssertEqual(dance(in: game, id: leader)?.frame, 91 % 14)

        let saved = try game.checkpointPayload()
        let reopened = try XCTUnwrap(game.makeReplayClone())
        try reopened.restoreCheckpointPayload(saved)
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
        XCTAssertTrue(game.stepBackward())
        XCTAssertEqual(dance(in: game, id: follower.id)?.age, follower.age - 1)
    }

    func testOverlappingFieldsTransferAttentionAndWalkingOnNativeTicks() throws {
        var native = try fixture(tribe: 5)
        let game = session(native)
        let leaders = try reachAssignment(in: game, native: &native)
        for id in leaders {
            XCTAssertTrue(game.assign(control: 0, to: id))
            XCTAssertTrue(native.assign(slot: 0, to: id))
        }
        for _ in 0..<16 { game.tick(); native.step() }
        let follower = try XCTUnwrap(native.lemmings.first { $0.state == .dancing })
        XCTAssertEqual(dance(in: game, id: follower.id)?.partner?.id, leaders[0])
        XCTAssertEqual(dance(in: game, id: follower.id)?.period, 16)
        XCTAssertTrue(game.assign(control: 1, to: leaders[0]))
        XCTAssertNil(dance(in: game, id: leaders[0]))
        XCTAssertEqual(dance(in: game, id: follower.id)?.partner?.id, leaders[1])
        XCTAssertTrue(game.assign(control: 1, to: leaders[1]))
        XCTAssertNotNil(dance(in: game, id: follower.id))
        XCTAssertNil(dance(in: game, id: follower.id)?.partner)
        game.tick()
        XCTAssertNil(dance(in: game, id: follower.id))
        XCTAssertEqual(game.dioramaActors.first { $0.id == follower.id }?.action, "walking")
    }

    func testSessionClonesPreserveImportedPeriods() throws {
        let initial = try fixture(tribe: 10)
        var native = initial
        let game = session(initial, timing: .init(leader: 13, follower: 29))
        let leader = try reachAssignment(in: game, native: &native)[0]
        XCTAssertTrue(game.assign(control: 0, to: leader))
        for _ in 0..<40 { game.tick() }
        let leaderDance = try XCTUnwrap(dance(in: game, id: leader))
        XCTAssertEqual(leaderDance.period, 13)
        XCTAssertEqual(leaderDance.frame, 1)
        XCTAssertEqual(game.dioramaActors.first { $0.id != leader && $0.dance != nil }?.dance?.period, 29)
        let clone = try XCTUnwrap(game.makeReplayClone())
        try clone.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(dance(in: clone, id: leader), leaderDance)
    }

    private func dance(in session: any MobileGameSession, id: Int) -> MobileDioramaDance? {
        session.dioramaActors.first { $0.id == id }?.dance
    }

    private func reachAssignment(in game: Lemmings2MobileSession, native: inout Lemmings2Runtime) throws -> [Int] {
        for _ in 0..<160 {
            let ready = native.lemmings.filter { $0.state == .walking }
            if let first = ready.first, first.x >= 115, ready.count >= 4 { return Array(ready.prefix(2).map(\.id)) }
            game.tick(); native.step()
        }
        return try XCTUnwrap(nil as [Int]?, "The fixture did not reach the assignment cells.")
    }

    private func fixture(tribe: Int) throws -> Lemmings2Runtime {
        let unit = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [3], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: unit, basher: Array(repeating: unit, count: 8),
            miner: Array(repeating: unit, count: 4), exploder: unit, brick: unit, stacker: [unit, unit], platformer: unit)
        let width = 208, height = 102
        let solid = (0..<(width * height)).map { $0 / width >= 75 }
        return try .init(configuration: .init(width: width, height: height, pixels: solid.map { $0 ? 3 : 0 }, solid: solid,
            palette: Array(repeating: 255, count: 1024), entrance: .init(x: 20, y: 71, width: 1, height: 1),
            exits: [.init(x: 192, y: 73, width: 8, height: 5)], skills: [.attractor, .blocker], supplies: [4, 4],
            total: 8, timeLimit: 120, releaseInterval: 11, terrainMasks: masks, firstReleaseTick: 1, tribe: tribe))
    }

    private func session(_ runtime: Lemmings2Runtime, timing: MobileDioramaDance.Timing? = nil) -> Lemmings2MobileSession {
        .init(runtime: runtime, engineFingerprint: "tribes", levelIdentifier: "vision/dance", levelIndex: 0,
              levelFingerprint: "dance-fixture", danceTiming: timing)
    }
}
