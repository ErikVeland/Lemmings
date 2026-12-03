import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaCanopyTests: XCTestCase {
    func testClassicUsesItsFallTableThroughTheOpeningTugAndLoop() throws {
        let width = 112, height = 158, floor = 129
        let solid = Data((0..<(width * height)).map { $0 / width >= floor ? 1 : 0 })
        let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: solid,
                                            steelMask: Data(repeating: 0, count: solid.count))
        let seed = try ClassicDOSSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 99, entrances: [.init(x: 48, y: 21)],
            initialSkills: [.floater: 1], maximumX: width - 1, maximumY: height - 1))
        func open() -> ClassicMobileSession { .init(simulation: seed, levelIdentifier: "vision/canopy", levelIndex: 0) }
        let game = open()
        for _ in 0..<145 where game.dioramaActors.isEmpty { game.tick() }
        let slot = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .floater))
        XCTAssertTrue(game.assign(control: slot, to: 0))
        let air = try run(game, copy: open(), kind: .classic, floor: floor)
        XCTAssertEqual(air.first?.frame, 0)
        XCTAssertEqual(air.first?.descent, 0)
        XCTAssertTrue(air.contains { $0.frame == 5 && $0.descent == -1 })
        XCTAssertTrue(zip(air, air.dropFirst()).contains { $0.frame == 15 && $1.frame == 8 })
    }

    func testClassicTribeUsesFloaterAgeAndTheNativeTug() throws {
        let width = 144, height = 152, floor = 120
        let solid = (0..<(width * height)).map { $0 / width >= floor }
        let pixel = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [6], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: pixel, basher: Array(repeating: pixel, count: 8),
            miner: Array(repeating: pixel, count: 4), exploder: pixel, brick: pixel,
            stacker: [pixel, pixel], platformer: pixel)
        let seed = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid.map { $0 ? 6 : 0 }, solid: solid, palette: Array(repeating: 255, count: 1_024),
            entrance: .init(x: 52, y: 21, width: 1, height: 1), exits: [.init(x: 125, y: 109, width: 8, height: 14)],
            skills: [.floater], supplies: [1], total: 1, timeLimit: 120, releaseInterval: 30,
            terrainMasks: masks, firstReleaseTick: 1))
        func open() -> Lemmings2MobileSession {
            .init(runtime: seed, engineFingerprint: "l2", levelIdentifier: "vision/canopy",
                  levelIndex: 0, levelFingerprint: "canopy")
        }
        let game = open()
        game.tick()
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let air = try run(game, copy: open(), kind: .tribes, floor: floor)
        XCTAssertEqual(air.first?.descent, 3)
        XCTAssertTrue(air.contains { $0.frame == 5 && $0.descent == -1 })
        XCTAssertTrue(air.contains { $0.frame >= 17 && $0.phase == .drifting && $0.descent == 2 })
    }

    func testNeoUsesTheCommittedUpdraftMotionAndFloaterLoop() throws {
        let draft = NeoLemmixZone(id: 0, effect: .updraft, bounds: .init(x: 48, y: 27, width: 9, height: 34))
        let seed = try neo([draft])
        let game = openNeo(seed)
        let air = try run(game, copy: openNeo(seed), kind: .neo, floor: 127)
        XCTAssertEqual(air.first?.frame, 0)
        XCTAssertEqual(air.first?.descent, 0)
        XCTAssertTrue(air.contains { $0.frame == 5 && $0.descent == -2 })
        XCTAssertTrue(zip(air, air.dropFirst()).contains { $0.frame == 17 && $1.frame == 9 })
    }

    func testChroniclesHandsOffThePickupAndConsumesAChargeOnLanding() throws {
        let width = 144, height = 139, floor = 112
        for quantity in [1, 2] {
            let seed = try Lemmings3Runtime(configuration: .init(width: width, height: height,
                attributes: (0..<(width * height)).map { $0 / width >= floor ? UInt16(0x20) : 0x1000 },
                entrance: .init(x: 52, y: 39), exits: [.init(x: 131, y: floor - 1)], total: 1,
                releaseInterval: 23, releaseDelay: 1, pickups: [.init(id: 0, tool: .umbrella, x: 48, y: 37, quantity: quantity)]))
            func open() -> Lemmings3MobileSession {
                .init(runtime: seed, engineFingerprint: "l3", levelIdentifier: "vision/canopy",
                      levelIndex: 0, levelFingerprint: "umbrella-\(quantity)")
            }
            let game = open()
            game.tick()
            let carrier = try XCTUnwrap(game.dioramaActors.first)
            XCTAssertEqual(carrier.chroniclesTool?.carried, .umbrella)
            XCTAssertNil(carrier.canopy)
            let air = try run(game, copy: open(), kind: .chronicles, floor: floor) { actor in
                XCTAssertEqual(actor.chroniclesTool?.quantity ?? 0, quantity - 1)
                XCTAssertEqual(actor.chroniclesTool?.carried, quantity == 2 ? .umbrella : nil)
            }
            XCTAssertTrue(air.allSatisfy { $0.descent == 1 })
        }
    }

    func testWaterInterruptsADeployingNeoUmbrella() throws {
        let water = NeoLemmixZone(id: 0, effect: .water, bounds: .init(x: 48, y: 32, width: 9, height: 5))
        let game = openNeo(try neo([water]))
        var opened = false
        for _ in 0..<45 {
            game.tick()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            if actor.canopy?.phase == .opening { opened = true }
            if actor.action == "drowning" {
                XCTAssertTrue(opened)
                XCTAssertNil(actor.canopy)
                return
            }
        }
        XCTFail("The native water entry did not occur")
    }

    func testNeoTouchdownCanInterruptTheFirstOpeningStep() throws {
        let game = openNeo(try neo([], floor: 29))
        for _ in 0..<25 {
            game.tick()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            if let canopy = actor.canopy, canopy.phase == .touchdown {
                XCTAssertEqual(canopy.frame, 1)
                XCTAssertEqual(actor.foot.y, 29)
                XCTAssertEqual(actor.action, "walking")
                return
            }
        }
        XCTFail("The native opening did not touch down")
    }

    func testNeoTeleporterResumesTheCanopyWithoutCountingTheTransferAsDescent() throws {
        let sender = NeoLemmixZone(id: 0, effect: .teleporter, bounds: .init(x: 52, y: 32, width: 1, height: 2), pairing: 1)
        let receiver = NeoLemmixZone(id: 1, effect: .receiver, bounds: .init(x: 99, y: 65, width: 1, height: 1), pairing: 1)
        let game = openNeo(try neo([sender, receiver]))
        var entered = false
        for _ in 0..<30 {
            game.tick()
            let actor = try XCTUnwrap(game.dioramaActors.first)
            if actor.action == "teleporting" {
                entered = true
                XCTAssertNil(actor.canopy)
            }
            if let release = game.dioramaWarpCues.last, release.phase == .release, release.tick == game.snapshot.tick {
                XCTAssertTrue(entered)
                let canopy = try XCTUnwrap(actor.canopy)
                XCTAssertEqual(canopy.frame, 3)
                XCTAssertEqual(canopy.descent, 3)
                XCTAssertEqual(actor.foot, .init(x: Double(release.x), y: Double(release.y + canopy.descent)))
                return
            }
        }
        XCTFail("The teleporter did not release the Floater")
    }

    private func run(_ game: any MobileGameSession, copy: any MobileGameSession, kind: MobileDioramaCanopy.Kind,
                     floor: Int, atLanding: (MobileDioramaActor) -> Void = { _ in }) throws -> [MobileDioramaCanopy] {
        var previousY = game.dioramaActors.first?.foot.y
        var air: [MobileDioramaCanopy] = []
        for _ in 0..<155 {
            game.tick()
            guard let actor = game.dioramaActors.first else { continue }
            defer { previousY = actor.foot.y }
            guard let canopy = actor.canopy else { continue }
            XCTAssertEqual(canopy.kind, kind)
            if canopy.phase != .touchdown {
                XCTAssertEqual(Double(canopy.descent), actor.foot.y - (previousY ?? actor.foot.y))
                air.append(canopy)
                continue
            }
            XCTAssertEqual(actor.action, "walking")
            XCTAssertEqual(actor.foot.y, Double(floor))
            atLanding(actor)
            XCTAssertTrue(air.contains { $0.phase == .opening })
            XCTAssertTrue(air.contains { $0.phase == .drifting })
            try copy.restoreCheckpointPayload(game.checkpointPayload())
            XCTAssertEqual(copy.dioramaActors, game.dioramaActors)
            XCTAssertTrue(copy.stepBackward())
            XCTAssertEqual(copy.dioramaActors.first?.canopy?.phase, .drifting)
            copy.tick()
            XCTAssertEqual(copy.dioramaActors, game.dioramaActors)
            game.tick()
            XCTAssertNil(game.dioramaActors.first?.canopy)
            return air
        }
        XCTFail("No native canopy landing for \(kind)")
        return air
    }

    private func neo(_ zones: [NeoLemmixZone], floor: Int = 127) throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 144, height: 157)
        for x in 0..<144 { terrain.setSolid(true, x: x, y: floor) }
        return try .init(terrain: terrain, configuration: .init(totalLemmings: 1, requiredToSave: 1,
            spawnInterval: 30, entrances: [], zones: zones,
            preplacedLemmings: [.init(position: .init(x: 52, y: 10), traits: [.floater])]))
    }

    private func openNeo(_ seed: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        .init(simulation: seed, controls: [], engineFingerprint: "neo", levelIdentifier: "vision/canopy",
              levelIndex: 0, levelFingerprint: "canopy")
    }
}
