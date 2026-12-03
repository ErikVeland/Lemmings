import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaDynamicsTests: XCTestCase {
    func testRailControlsAndLoadingUseTheNativeMachineState() throws {
        let machine = Lemmings2RailMachine(id: 8, kind: .cannon, x: 32, y: 44, minimumX: 28, maximumX: 42,
            leftControls: [.init(x: 8, y: 12, width: 8, height: 6)],
            rightControls: [.init(x: 98, y: 12, width: 8, height: 6)],
            triggers: [.init(x: 36, y: 62, width: 12, height: 11)], frameCount: 14)
        let runtime = try tribesRuntime(machines: [machine])
        let game = tribes(runtime)
        XCTAssertEqual(game.dioramaDynamics.controls.first { $0.kind == .railRight }?.bounds,
                       MobileRect(x: 98, y: 12, width: 8, height: 6))
        XCTAssertTrue(game.interact(at: .init(x: 101, y: 14)))
        XCTAssertEqual(game.snapshot.tick, 0)
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == .machine(8) }?.anchor, .init(x: 33, y: 44))

        for _ in 0..<100 where !game.dioramaActors.contains(where: { $0.action == "cannonLoading" }) { game.tick() }
        let rider = try XCTUnwrap(game.dioramaActors.first { $0.action == "cannonLoading" })
        XCTAssertEqual(rider.foot, .init(x: 41, y: 68))
        let loaded = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.id == .machine(8) })
        XCTAssertEqual(loaded.motion, .machine(frame: 0, delay: 46, rider: rider.foot))
        let checkpoint = try game.checkpointPayload()
        for _ in 0..<51 { game.tick() }
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == .machine(8) }?.motion,
                       .machine(frame: 5, delay: 0, rider: nil))
        XCTAssertTrue(game.dioramaActors.contains { $0.id == rider.id && $0.action == "cannonFlying" })

        let reopened = tribes(runtime)
        try reopened.restoreCheckpointPayload(checkpoint)
        XCTAssertEqual(reopened.dioramaDynamics.objects.first { $0.id == .machine(8) }, loaded)
    }

    func testChainLinksFollowNativeFanMotionAndRestoreTheirPhase() throws {
        let chain = Lemmings2Chain(id: 7, x: 80, y: 7, count: 3,
            controls: [.init(x: 74, y: 27, width: 6, height: 8)])
        var reference = try tribesRuntime(chains: [chain])
        let game = tribes(reference)
        XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.id == .chainLink(chain: 7, link: 0) })
        XCTAssertEqual(game.dioramaDynamics.controls.first { $0.kind == .chainRelease }?.bounds,
                       .init(x: 74, y: 27, width: 6, height: 8))
        game.setFan(at: .init(x: 86, y: 17), active: true)
        reference.setFan(x: 86, y: 17, active: true)
        for _ in 0..<60 { reference.step(); game.tick() }
        let link = reference.chains[0].links[2]
        let anchor = MobilePoint(x: Double(link.x + 7), y: Double(link.y + 12))
        let moving = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.id == .chainLink(chain: 7, link: 2) })
        XCTAssertEqual(moving.anchor, anchor)
        XCTAssertEqual(moving.motion, .chainLink(frame: link.frame, alternating: false))
        let saved = try game.checkpointPayload()
        game.tick()
        try game.restoreCheckpointPayload(saved)
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == moving.id }, moving)
    }

    func testCatapultExportsItsLastSeatPositionOnLaunch() throws {
        let machine = Lemmings2RailMachine(id: 4, kind: .catapult, x: 32, y: 60, minimumX: 28, maximumX: 42,
            leftControls: [], rightControls: [], triggers: [.init(x: 38, y: 62, width: 40, height: 12)], frameCount: 14)
        let game = try tribes(tribesRuntime(machines: [machine]))
        for _ in 0..<100 where !game.dioramaActors.contains(where: { $0.action == "catapultLoading" }) { game.tick() }
        let rider = try XCTUnwrap(game.dioramaActors.first { $0.action == "catapultLoading" })
        for _ in 0..<57 { game.tick() }
        let released = try XCTUnwrap(game.dioramaActors.first { $0.id == rider.id })
        XCTAssertEqual(released.action, "tumbling")
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == .machine(4) }?.motion,
                       .machine(frame: 5, delay: 0, rider: nil, releaseOffset: .init(x: 14, y: -32)))
        XCTAssertEqual(released.foot, .init(x: 46, y: 28))
    }

    func testShotsKeepTheirIdentityWhenAnEarlierShotLeavesTheRun() throws {
        let runtime = try tribesRuntime(skills: [.thrower], total: 2, releaseInterval: 5)
        let game = tribes(runtime)
        var assigned: Set<Int> = []
        var both: [MobileDioramaMovingObject] = []
        for _ in 0..<100 where both.isEmpty {
            for candidate in game.targetCandidates(for: 0) where candidate.assignment == .eligible && !assigned.contains(candidate.id) {
                if game.assign(control: 0, to: candidate.id) { assigned.insert(candidate.id) }
            }
            game.tick()
            let stones = game.dioramaDynamics.objects.filter { $0.kind == .stone }
            if stones.count == 2 { both = stones }
        }
        let first = try XCTUnwrap(both.first)
        let second = try XCTUnwrap(both.last)
        XCTAssertNotEqual(first.id, second.id)
        let checkpoint = try game.checkpointPayload()
        let reopened = tribes(runtime)
        try reopened.restoreCheckpointPayload(checkpoint)
        XCTAssertEqual(reopened.dioramaDynamics.objects.filter { $0.kind == .stone }, both)
        for _ in 0..<70 where game.dioramaDynamics.objects.contains(where: { $0.id == first.id }) { game.tick() }
        XCTAssertEqual(game.dioramaDynamics.objects.filter { $0.kind == .stone }.map(\.id), [second.id])
    }

    func testChroniclesRemovesABoltAndItsCreatureOnTheContactTick() throws {
        let width = 196, height = 88
        let attributes = (0..<(width * height)).map { $0 / width >= 64 ? UInt16(0x20) : 0x1000 }
        let config = Lemmings3Runtime.Configuration(width: width, height: height, attributes: attributes,
            entrance: .init(x: 16, y: 55), exits: [.init(x: 173, y: 62)], total: 1, releaseDelay: 0,
            pickups: [.init(id: 12, tool: .hadoken, x: 16, y: 55)],
            creatures: [.init(id: 5, kind: .potato, x: 72, y: 64), .init(id: 4, kind: .mole, x: 145, y: 64)])
        let game = chronicles(try .init(configuration: config))
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == .creature(5) }?.anchor, .init(x: 72, y: 64))
        let use = try XCTUnwrap(Lemmings3Runtime.Action.allCases.firstIndex(of: .use))
        for _ in 0..<50 where !game.targetCandidates(for: use).contains(where: { $0.assignment == .eligible }) { game.tick() }
        let target = try XCTUnwrap(game.targetCandidates(for: use).first { $0.assignment == .eligible })
        let actor = try XCTUnwrap(game.dioramaActors.first { $0.id == target.id })
        XCTAssertTrue(game.useTool(direction: .right, to: actor.id))
        let gear = try XCTUnwrap(game.dioramaActors.first { $0.id == actor.id }?.chroniclesTool)
        XCTAssertNil(gear.carried)
        XCTAssertEqual(gear.gesture?.motion, .release(facing: actor.direction))
        XCTAssertEqual(gear.gesture?.age, 0)
        let bolt = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.kind == .fireball })
        XCTAssertEqual(bolt.anchor.x, actor.foot.x)
        XCTAssertEqual(bolt.anchor.y, actor.foot.y - 8)
        game.tick()
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == bolt.id }?.anchor.x, bolt.anchor.x + 4)
        let live = game.dioramaDynamics
        let saved = try game.checkpointPayload()
        for _ in 0..<40 where game.dioramaDynamics.objects.contains(where: { $0.id == bolt.id }) { game.tick() }
        XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.id == bolt.id || $0.id == .creature(5) })
        XCTAssertTrue(game.dioramaDynamics.objects.contains { $0.id == .creature(4) })
        try game.restoreCheckpointPayload(saved)
        XCTAssertEqual(game.dioramaDynamics, live)
    }

    func testThrownPropsPassFromGloveToFlightOnTheNativeTick() throws {
        for kind in [MobileDioramaSkill.Thrown.stone, .spear] {
            for running in [false, true] {
                let skill: Lemmings2Runtime.Skill = kind == .stone ? .thrower : .spearer
                let skills: [Lemmings2Runtime.Skill] = running ? [.runner, skill] : [skill]
                let game = try tribes(tribesRuntime(skills: skills))
                for _ in 0..<20 where game.dioramaActors.first?.action != "walking" { game.tick() }
                if running { XCTAssertTrue(game.assign(control: 0, to: 0)) }
                XCTAssertTrue(game.assign(control: skills.count - 1, to: 0))

                let flight: MobileDioramaMovingObject.Kind = kind == .stone ? .stone : .spear
                let release = running ? (kind == .stone ? 25 : 26) : 13
                var frames: [Int] = []
                for _ in 0..<20 {
                    guard case let .thrown(item, frame, moving, held)? = game.dioramaActors.first?.skill,
                          held else { break }
                    XCTAssertEqual(item, kind)
                    XCTAssertEqual(moving, running)
                    XCTAssertLessThan(frame, release)
                    XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == flight })
                    frames.append(frame)
                    game.tick()
                }
                XCTAssertEqual(frames.last, release - 1)
                if running { XCTAssertEqual(frames.filter { $0 == 21 }.count, 3) }
                XCTAssertEqual(game.dioramaActors.first?.skill, .thrown(kind, frame: release, running: running, held: false))
                XCTAssertTrue(game.dioramaDynamics.objects.contains { $0.kind == flight })
            }
        }
    }

    func testBowFollowsCommittedAimAndKeepsItsHeadingAfterRelease() throws {
        let runtime = try tribesRuntime(skills: [.archer])
        let game = tribes(runtime)
        for _ in 0..<20 where game.dioramaActors.first?.action != "walking" { game.tick() }
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertEqual(game.dioramaActors.first?.skill, .bow(.draw(frame: 0)))
        let target = MobilePoint(x: 100, y: 15)
        game.setAim(at: target, held: false)
        for _ in 0..<18 { game.tick() }
        guard case let .bow(.aim(heading))? = game.dioramaActors.first?.skill else {
            return XCTFail("The Archer did not finish drawing the bow.")
        }
        XCTAssertGreaterThan(sin(heading), 0)
        XCTAssertGreaterThan(cos(heading), 0)
        XCTAssertTrue(game.dioramaDynamics.objects.isEmpty)
        game.setAim(at: target, held: true)
        game.tick()
        XCTAssertEqual(game.dioramaActors.first?.skill, .bow(.release(heading: heading, frame: 0)))
        XCTAssertEqual(game.dioramaDynamics.objects.map(\.kind), [.arrow])

        game.setAim(at: .init(x: 0, y: 60), held: false)
        game.tick()
        XCTAssertEqual(game.dioramaActors.first?.skill, .bow(.release(heading: heading, frame: 1)))
        let reopened = tribes(runtime)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
    }

    func testRopeLeavesTheHandAndBecomesTerrainOnTheNativeTicks() throws {
        let runtime = try tribesRuntime(skills: [.roper], wall: 58)
        let game = tribes(runtime)
        for _ in 0..<20 where game.dioramaActors.first?.action != "walking" { game.tick() }
        XCTAssertTrue(game.assign(control: 0, to: 0))
        XCTAssertEqual(game.dioramaActors.first?.skill, .rope(.windUp(frame: 0)))
        for _ in 0..<22 { game.tick() }
        let foot = try XCTUnwrap(game.dioramaActors.first?.foot)
        XCTAssertEqual(game.dioramaActors.first?.skill, .rope(.ready))
        XCTAssertNil(game.dioramaDynamics.rope)

        game.setAim(at: .init(x: 86, y: 40), held: true)
        game.tick()
        let first = try XCTUnwrap(game.dioramaDynamics.rope)
        XCTAssertEqual(game.dioramaActors.first?.skill, .rope(.cast(frame: 0)))
        XCTAssertEqual(first.owner, 0)
        XCTAssertEqual(first.points.first, .init(x: foot.x, y: foot.y - 1))
        XCTAssertGreaterThan(first.tip.x, first.points.last?.x ?? .infinity)
        game.setAim(at: .init(x: 86, y: 40), held: false)
        let checkpoint = try game.checkpointPayload()
        let reopened = tribes(runtime)
        try reopened.restoreCheckpointPayload(checkpoint)
        XCTAssertEqual(reopened.dioramaDynamics.rope, first)
        let before = try XCTUnwrap(game.dioramaTerrain)
        let origin = Int(foot.y - 1) * before.width + Int(foot.x)
        XCTAssertEqual(before.solid[origin], 0)
        for _ in 0..<16 where game.dioramaDynamics.rope != nil {
            game.tick()
            reopened.tick()
            XCTAssertEqual(game.dioramaDynamics.rope, reopened.dioramaDynamics.rope)
        }
        XCTAssertNil(game.dioramaDynamics.rope)
        XCTAssertEqual(try XCTUnwrap(game.dioramaTerrain).solid[origin], 1)
    }

    func testBalloonInflatesBeforeLiftAndClearsOnRoofContact() throws {
        let runtime = try tribesRuntime(skills: [.ballooner], ceiling: 26)
        let game = tribes(runtime)
        for _ in 0..<20 where game.dioramaActors.first?.action != "walking" { game.tick() }
        let foot = try XCTUnwrap(game.dioramaActors.first?.foot)
        XCTAssertTrue(game.assign(control: 0, to: 0))
        for frame in 0..<8 {
            let actor = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(actor.foot, foot)
            XCTAssertEqual(actor.flight?.kind, .balloon)
            XCTAssertEqual(actor.flight?.phase, .preparing)
            XCTAssertEqual(actor.flight?.frame, frame)
            game.tick()
        }
        XCTAssertEqual(game.dioramaActors.first?.flight?.phase, .flying)
        XCTAssertLessThan(try XCTUnwrap(game.dioramaActors.first?.foot.y), foot.y)
        let reopened = tribes(runtime)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
        for _ in 0..<30 where game.dioramaActors.first?.flight != nil { game.tick() }
        XCTAssertEqual(game.dioramaActors.first?.action, "falling")
        XCTAssertNil(game.dioramaActors.first?.flight)
    }

    func testCarpetAndSuperlemUseTheirNativeDepartureFrames() throws {
        for skill in [Lemmings2Runtime.Skill.magicCarpet, .superlem] {
            let runtime = try tribesRuntime(skills: [skill])
            let game = tribes(runtime)
            for _ in 0..<20 where game.dioramaActors.first?.action != "walking" { game.tick() }
            let foot = try XCTUnwrap(game.dioramaActors.first?.foot)
            game.setAim(at: .init(x: 130, y: 36), held: false)
            XCTAssertTrue(game.assign(control: 0, to: 0))
            let departure = skill == .magicCarpet ? 16 : 20
            for _ in 0..<departure {
                XCTAssertEqual(game.dioramaActors.first?.foot, foot)
                XCTAssertEqual(game.dioramaActors.first?.flight?.phase, .preparing)
                game.tick()
            }
            let actor = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertNotEqual(actor.foot, foot)
            XCTAssertEqual(actor.flight?.phase, .flying)
            XCTAssertEqual(actor.flight?.kind, skill == .magicCarpet ? .carpet : .superlem)
        }
    }

    func testChroniclesChargeAndBlastMeetAtTheNativeFuseTick() throws {
        let width = 236, height = 88
        let attributes = (0..<(width * height)).map { $0 / width >= 64 ? UInt16(0x20) : 0x1000 }
        let config = Lemmings3Runtime.Configuration(width: width, height: height, attributes: attributes,
            entrance: .init(x: 16, y: 55), exits: [.init(x: 215, y: 62)], total: 1, releaseDelay: 0,
            pickups: [.init(id: 12, tool: .bomb, x: 16, y: 55)])
        let game = chronicles(try .init(configuration: config))
        let use = try XCTUnwrap(Lemmings3Runtime.Action.allCases.firstIndex(of: .use))
        for _ in 0..<50 where !game.targetCandidates(for: use).contains(where: { $0.assignment == .eligible }) { game.tick() }
        let actor = try XCTUnwrap(game.targetCandidates(for: use).first { $0.assignment == .eligible })
        XCTAssertTrue(game.useTool(direction: .right, to: actor.id))
        let placed = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.kind == .bomb })
        XCTAssertEqual(placed.motion, .fuse(age: 0, duration: 115))
        for _ in 0..<114 { game.tick() }
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == placed.id }?.motion, .fuse(age: 114, duration: 115))
        XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.kind == .blast })
        let saved = try game.checkpointPayload()
        game.tick()
        let blast = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.kind == .blast })
        XCTAssertEqual(blast.anchor, placed.anchor)
        XCTAssertEqual(blast.motion, .blast(age: 0, duration: 8))
        XCTAssertFalse(game.dioramaDynamics.objects.contains { $0.id == placed.id })
        try game.restoreCheckpointPayload(saved)
        game.tick()
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.kind == .blast }, blast)
    }

    private func tribesRuntime(machines: [Lemmings2RailMachine] = [], chains: [Lemmings2Chain] = [],
                               skills: [Lemmings2Runtime.Skill] = [], total: Int = 1, releaseInterval: Int = 100,
                               wall: Int? = nil, ceiling: Int? = nil) throws
        -> Lemmings2Runtime {
        let width = 224, height = 90
        let solid = (0..<(width * height)).map { $0 / width >= 68 || $0 % width == wall || $0 / width == ceiling }
        let pixels: [UInt8] = solid.map { $0 ? 6 : 0 }
        let frame = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: frame, basher: Array(repeating: frame, count: 8),
            miner: Array(repeating: frame, count: 4), exploder: frame, brick: frame,
            stacker: Array(repeating: frame, count: 2), platformer: frame, stone: Array(repeating: frame, count: 4),
            spear: Array(repeating: frame, count: 16), arrow: Array(repeating: frame, count: 32),
            ropeHook: Array(repeating: frame, count: 32))
        return try .init(configuration: .init(width: width, height: height, pixels: pixels, solid: solid,
            palette: [UInt8](repeating: 255, count: 1_024), entrance: .init(x: 20, y: 60, width: 1, height: 1),
            exits: [.init(x: 192, y: 62, width: 16, height: 15)], skills: skills,
            supplies: skills.map { _ in 4 }, total: total, timeLimit: 120, releaseInterval: releaseInterval,
            terrainMasks: masks, firstReleaseTick: 1, chains: chains, machines: machines))
    }

    private func tribes(_ runtime: Lemmings2Runtime) -> Lemmings2MobileSession {
        Lemmings2MobileSession(runtime: runtime, engineFingerprint: "tribes", levelIdentifier: "vision/tribes-motion",
            levelIndex: 0, levelFingerprint: "fixture")
    }

    private func chronicles(_ runtime: Lemmings3Runtime) -> Lemmings3MobileSession {
        Lemmings3MobileSession(runtime: runtime, engineFingerprint: "chronicles", levelIdentifier: "vision/chronicles-motion",
            levelIndex: 0, levelFingerprint: "fixture")
    }
}
