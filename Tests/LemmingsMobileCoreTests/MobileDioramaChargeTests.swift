import Foundation
@testable import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaChargeTests: XCTestCase {
    func testClassicBlastReplacesTheBodyOnTheCutTick() throws {
        let width = 256, height = 96
        let solid = Data((0..<(width * height)).map { $0 / width >= 64 ? UInt8(1) : 0 })
        let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                            steelMask: Data(repeating: 0, count: solid.count))
        func mask(_ height: Int) throws -> ClassicDOSMask {
            try .init(width: 16, height: height, offsetX: -8, offsetY: -14,
                      pixels: Data(repeating: 1, count: 16 * height))
        }
        let bash = Array(repeating: try mask(10), count: 4)
        let mine = Array(repeating: try mask(13), count: 2)
        let masks = try ClassicDOSDestructionMaskSet(explosion: mask(22), bashRight: bash, bashLeft: bash,
                                                     mineRight: mine, mineLeft: mine)
        let engine = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 50, entrances: [.init(x: 42, y: 60)],
            initialSkills: [.bomber: 1], maximumX: width - 1, maximumY: height - 1), destructionMasks: masks)
        let game = ClassicMobileSession(simulation: engine, levelIdentifier: "vision/charge", levelIndex: 0)
        for _ in 0..<140 where actor(game)?.action != "walking" { game.tick() }
        let worker = try XCTUnwrap(actor(game))
        let slot = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .bomber))
        XCTAssertTrue(game.assign(control: slot, to: worker.id))
        XCTAssertEqual(actor(game)?.charge?.fuseSeconds, 5)
        for _ in 0..<79 { game.tick() }
        XCTAssertEqual(actor(game)?.charge?.brace, .init(kind: .bomber, frame: 0, releaseFrame: 17, grounded: true))
        for _ in 0..<16 { game.tick() }
        let lastBody = try XCTUnwrap(actor(game))
        XCTAssertEqual(lastBody.action, "exploding")
        XCTAssertEqual(lastBody.animationFrame, 0)
        XCTAssertTrue(lastBody.isVisible)
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        game.tick()

        let burst = try XCTUnwrap(game.dioramaDynamics.objects.first)
        XCTAssertEqual(burst.kind, .blast)
        XCTAssertEqual(burst.anchor, lastBody.foot)
        XCTAssertEqual(burst.motion, .blast(age: 0, duration: 16))
        XCTAssertEqual(game.dioramaTerrainContacts.last?.tick, game.snapshot.tick)
        XCTAssertEqual(actor(game)?.isVisible, false)
        XCTAssertEqual(actor(game)?.isDioramaTargetable, false)
        let saved = try game.checkpointPayload()
        for _ in 0..<16 { game.tick() }
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        try game.restoreCheckpointPayload(saved)
        XCTAssertEqual(game.dioramaDynamics.objects, [burst])
        XCTAssertTrue(game.stepBackward())
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        XCTAssertEqual(actor(game)?.isVisible, true)
    }

    func testTribesUsesItsOwnFuseAndClassicTribeHasASeparateBrace() throws {
        for tribe in [0, 1] {
            let game = try tribes(.bomber, tribe: tribe)
            for _ in 0..<18 where actor(game)?.action != "walking" { game.tick() }
            XCTAssertTrue(game.assign(control: 0, to: 0))
            XCTAssertEqual(actor(game)?.charge?.fuseSeconds, 5)
            for _ in 0..<12 { game.tick() }
            XCTAssertEqual(actor(game)?.charge?.fuseSeconds, 4)
            for _ in 0..<62 { game.tick() }
            XCTAssertEqual(actor(game)?.charge?.fuseSeconds, 1)
            XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
            game.tick()
            if tribe == 0 {
                let first = try XCTUnwrap(actor(game))
                XCTAssertEqual(first.charge?.brace, .init(kind: .bomber, frame: first.animationFrame,
                                                        releaseFrame: 16, grounded: true))
                for _ in first.animationFrame..<15 { game.tick() }
                XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
                XCTAssertEqual(actor(game)?.isVisible, true)
                game.tick()
                XCTAssertEqual(actor(game)?.isVisible, false)
            } else {
                XCTAssertNil(actor(game))
            }
            let burst = try XCTUnwrap(game.dioramaDynamics.objects.first)
            XCTAssertEqual(burst.kind, .blast)
            XCTAssertEqual(burst.motion, .blast(age: 0, duration: 16))
            XCTAssertEqual(game.dioramaTerrainContacts.last?.tick, game.snapshot.tick)
            let saved = try game.checkpointPayload()
            for _ in 0..<3 { game.tick() }
            XCTAssertEqual(game.dioramaDynamics.objects.first?.id, burst.id)
            XCTAssertEqual(game.dioramaDynamics.objects.first?.motion, .blast(age: 3, duration: 16))
            try game.restoreCheckpointPayload(saved)
            XCTAssertEqual(game.dioramaDynamics.objects.first, burst)
        }
    }

    func testTribesBlastBomberReboundsAndKeepsItsSeparateFuse() throws {
        let game = try tribes(.blastBomber, tribe: 1)
        for _ in 0..<18 where actor(game)?.action != "walking" { game.tick() }
        XCTAssertTrue(game.assign(control: 1, to: 0))
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for _ in 0..<9 { game.tick() }
        let lastBody = try XCTUnwrap(actor(game))
        XCTAssertEqual(lastBody.charge?.brace, .init(kind: .blastBomber, frame: 9, releaseFrame: 10, grounded: true))
        XCTAssertEqual(lastBody.charge?.fuseSeconds, 5)
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        game.tick()
        XCTAssertEqual(game.dioramaDynamics.objects.first?.anchor, lastBody.foot)
        XCTAssertEqual(game.dioramaDynamics.objects.first?.motion, .blast(age: 0, duration: 16))
        XCTAssertEqual(actor(game)?.action, "tumbling")
        XCTAssertEqual(actor(game)?.jump, .airborne(kind: .tumble, frame: 0, lift: 5))
        XCTAssertEqual(actor(game)?.isVisible, true)
        XCTAssertNil(actor(game)?.charge?.brace)
        XCTAssertEqual(actor(game)?.charge?.fuseSeconds, 5)
        XCTAssertLessThan(try XCTUnwrap(actor(game)).foot.y, lastBody.foot.y)
    }

    func testNeoStonerKeepsOnlyTheNativeStoneCellsThroughAnOlderCheckpoint() throws {
        let game = try neo(.stoner, y: 64)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        game.tick()
        XCTAssertEqual(actor(game)?.charge?.brace, .init(kind: .stoner, frame: 0, releaseFrame: 17, grounded: true))
        for _ in 0..<16 { game.tick() }
        let lastBody = try XCTUnwrap(actor(game))
        let before = try XCTUnwrap(game.dioramaTerrain)
        XCTAssertEqual(lastBody.action, "stoneFinish")
        XCTAssertEqual(lastBody.charge?.brace, .init(kind: .stoner, frame: 16, releaseFrame: 17, grounded: true))
        XCTAssertNil(before.stonerOwners)
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        game.tick()

        XCTAssertNil(actor(game))
        let effect = try XCTUnwrap(game.dioramaDynamics.objects.first)
        XCTAssertEqual(effect.kind, .petrify)
        XCTAssertEqual(effect.anchor, lastBody.foot)
        XCTAssertEqual(effect.motion, .blast(age: 0, duration: 8))
        let after = try XCTUnwrap(game.dioramaTerrain)
        let owners = try XCTUnwrap(after.stonerOwners)
        let stone = owners.indices.filter { owners[$0] == 1 }
        XCTAssertGreaterThan(stone.count, 0)
        XCTAssertEqual(stone, owners.indices.filter { before.solid[$0] == 0 && after.solid[$0] != 0 })
        XCTAssertEqual(game.dioramaTerrainContacts.last?.tick, game.snapshot.tick)

        let data = try game.checkpointPayload()
        var checkpoint = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var state = try XCTUnwrap(checkpoint["simulation"] as? [String: Any])
        state.removeValue(forKey: "burstCues")
        checkpoint["simulation"] = state
        let reopened = try neo(.stoner, y: 64)
        try reopened.restoreCheckpointPayload(JSONSerialization.data(withJSONObject: checkpoint))
        XCTAssertEqual(reopened.dioramaDynamics.objects, [effect])
        XCTAssertEqual(reopened.dioramaTerrain?.stonerOwners, owners)
        XCTAssertTrue(reopened.stepBackward())
        XCTAssertTrue(reopened.dioramaDynamics.objects.isEmpty)
        XCTAssertNil(reopened.dioramaTerrain?.stonerOwners)
    }

    func testNeoAirborneBomberHasABurstWhenNoCellChanges() throws {
        let game = try neo(.bomber, y: 25)
        game.tick()
        XCTAssertEqual(actor(game)?.action, "falling")
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertNil(actor(game)?.charge)
        game.tick()
        let lastBody = try XCTUnwrap(actor(game))
        XCTAssertEqual(lastBody.charge?.brace, .init(kind: .bomber, frame: 16, releaseFrame: 17, grounded: false))
        game.tick()
        XCTAssertNil(actor(game))
        XCTAssertEqual(game.dioramaDynamics.objects.first?.anchor, lastBody.foot)
        XCTAssertEqual(game.dioramaDynamics.objects.first?.motion, .blast(age: 0, duration: 16))
        XCTAssertTrue(game.dioramaTerrainContacts.isEmpty)
    }

    private func actor(_ game: any MobileGameSession) -> MobileDioramaActor? {
        game.dioramaActors.first { $0.id == 0 }
    }

    private func tribes(_ skill: Lemmings2Runtime.Skill, tribe: Int) throws -> Lemmings2MobileSession {
        let width = 256, height = 96
        let solid = (0..<(width * height)).map { $0 / width >= 64 }
        let mask = Lemmings2SpriteFrame(x: 0, y: 0, width: 22, height: 24,
                        pixels: Array(repeating: 3, count: 22 * 24), opaque: Array(repeating: true, count: 22 * 24))
        let masks = try Lemmings2TerrainMasks(digger: mask, basher: Array(repeating: mask, count: 8),
            miner: Array(repeating: mask, count: 4), exploder: mask, brick: mask,
            stacker: [mask, mask], platformer: mask, blast: mask)
        let skills: [Lemmings2Runtime.Skill] = skill == .blastBomber ? [skill, .bomber] : [skill]
        let runtime = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 3 : 0 }, solid: solid, palette: Array(repeating: 255, count: 1_024),
            entrance: .init(x: 42, y: 60, width: 1, height: 1), exits: [.init(x: 243, y: 60, width: 8, height: 8)],
            skills: skills, supplies: skills.map { _ in 1 }, total: 2, timeLimit: 200, releaseInterval: 150,
            terrainMasks: masks, firstReleaseTick: 1, tribe: tribe))
        return .init(runtime: runtime, engineFingerprint: "l2", levelIdentifier: "vision/charge",
                     levelIndex: 0, levelFingerprint: "charge-fixture")
    }

    private func neo(_ skill: NeoLemmixSkill, y: Int) throws -> NeoLemmixMobileSession {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 64) }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 35, y: y)), .init(position: .init(x: 85, y: 64))],
            skills: [skill: .finite(1)]))
        return .init(simulation: engine, controls: [skill], engineFingerprint: "neo",
                     levelIdentifier: "vision/charge", levelIndex: 0, levelFingerprint: "charge-fixture")
    }
}
