import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaTraversalTests: XCTestCase {
    func testClassicClimberUsesTheExposedWallThenTheLedgeInBothDirections() throws {
        for left in [false, true] {
            let width = 128, height = 100, edge = left ? 71 : 56
            let firstX = left ? 86 : 41
            let mask = Data((0..<(width * height)).map { index -> UInt8 in
                let x = index % width, y = index / width
                let wall = left ? x <= edge || x >= 94 : x >= edge
                return y >= 72 || (y >= 48 && wall) ? 1 : 0
            })
            let terrain = try ClassicDOSTerrain(width: width, height: height, solidMask: mask,
                                                steelMask: Data(repeating: 0, count: mask.count))
            let engine = try ClassicDOSSimulation(terrain: terrain, configuration: .init(
                totalLemmings: 1, requiredToSave: 1, timeLimitTicks: 2_000, initialReleaseRate: 50,
                entrances: [.init(x: firstX, y: 68)],
                initialSkills: [.climber: 1], maximumX: width - 1, maximumY: height - 1))
            let game = ClassicMobileSession(simulation: engine, levelIdentifier: "vision/climb", levelIndex: 0)
            let actor = try walk(game, facing: left ? -1 : 1)
            let control = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .climber))
            XCTAssertTrue(game.assign(control: control, to: actor.id))
            let climb = try advance(game, to: .climb)
            XCTAssertEqual(climb.grip?.face, left ? .right : .left)
            XCTAssertEqual(climb.grip?.point.x, Double(edge + (left ? 1 : 0)))
            XCTAssertEqual(climb.frame, game.dioramaActors.first?.animationFrame)
            verifyFaces(climb, in: game)
            let ledge = try advance(game, to: .hoist)
            XCTAssertEqual(ledge.grip?.face, .top)
            XCTAssertEqual(ledge.grip?.point.y, 48)
            verifyFaces(ledge, in: game)
            let restored = ClassicMobileSession(simulation: engine, levelIdentifier: "vision/climb", levelIndex: 0)
            try restored.restoreCheckpointPayload(game.checkpointPayload())
            XCTAssertEqual(restored.dioramaActors.first?.traversal, ledge)
            XCTAssertTrue(restored.stepBackward())
            XCTAssertEqual(restored.dioramaActors.first?.traversal?.kind, .climb)
        }
    }

    func testNeoShimmyHoldsTheUndersideAndClearsAtTheGap() throws {
        var terrain = try NeoLemmixTerrain(width: 128, height: 96)
        for x in 0..<128 { terrain.setSolid(true, x: x, y: 68) }
        for x in 25..<63 {
            for y in 48...54 { terrain.setSolid(true, x: x, y: y) }
        }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(
            totalLemmings: 1, requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 41, y: 68))], skills: [.shimmier: .finite(1)]))
        let game = neo(engine, controls: [.shimmier])
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let reach = try advance(game, to: .reach)
        XCTAssertNil(reach.grip)
        var columns = Set<Int>()
        let first = try advance(game, to: .shimmy)
        XCTAssertEqual(first.cycle, 20)
        for _ in 0..<80 {
            guard let shimmy = game.dioramaActors.first?.traversal, shimmy.kind == .shimmy else { break }
            XCTAssertEqual(shimmy.grip?.face, .underside)
            XCTAssertEqual(shimmy.grip?.point.y, 55)
            verifyFaces(shimmy, in: game)
            if let grip = shimmy.grip { columns.insert(grip.x) }
            game.tick()
        }
        XCTAssertGreaterThan(columns.count, 10)
        XCTAssertNil(game.dioramaActors.first?.traversal)
        XCTAssertEqual(game.dioramaActors.first?.action, "falling")
        XCTAssertTrue(game.stepBackward())
        XCTAssertEqual(game.dioramaActors.first?.traversal?.grip?.x, 62)
    }

    func testNeoClimberFindsTheExposedLedgeInBothDirections() throws {
        for left in [false, true] {
            var terrain = try NeoLemmixTerrain(width: 128, height: 96)
            let edge = left ? 52 : 74
            for x in 0..<128 {
                terrain.setSolid(true, x: x, y: 65)
                if left ? x <= edge : x >= edge {
                    for y in 47..<65 { terrain.setSolid(true, x: x, y: y) }
                }
            }
            let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(
                totalLemmings: 1, requiredToSave: 1, spawnInterval: 30, entrances: [],
                preplacedLemmings: [.init(position: .init(x: 63, y: 65), direction: left ? .left : .right)],
                skills: [.climber: .finite(1)]))
            let game = neo(engine, controls: [.climber])
            XCTAssertTrue(game.assign(control: 0, to: 0))
            let climb = try advance(game, to: .climb)
            XCTAssertEqual(climb.grip?.face, left ? .right : .left)
            verifyFaces(climb, in: game)
            let hoist = try advance(game, to: .hoist)
            XCTAssertEqual(hoist.grip?.point.y, 47)
            XCTAssertEqual(hoist.ledgeInward, left ? -1 : 1)
            verifyFaces(hoist, in: game)
        }
    }

    func testNeoDehoisterAndSliderUseTheUpperEdgeThenTheWall() throws {
        var terrain = try NeoLemmixTerrain(width: 128, height: 104)
        for x in 10..<55 {
            for y in 39...80 { terrain.setSolid(true, x: x, y: y) }
        }
        for x in 0..<128 { terrain.setSolid(true, x: x, y: 89) }
        let engine = try NeoLemmixSimulation(terrain: terrain, configuration: .init(
            totalLemmings: 1, requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 48, y: 39))], skills: [.slider: .finite(1)]))
        let game = neo(engine, controls: [.slider])
        XCTAssertTrue(game.assign(control: 0, to: 0))
        let lower = try advance(game, to: .lower)
        XCTAssertEqual(lower.grip?.face, .top)
        XCTAssertEqual(lower.grip?.point.y, 39)
        verifyFaces(lower, in: game)
        let slide = try advance(game, to: .slide)
        XCTAssertEqual(slide.grip?.face, .right)
        XCTAssertEqual(slide.grip?.point.x, 55)
        verifyFaces(slide, in: game)
        for _ in 0..<50 where game.dioramaActors.first?.action == "sliding" { game.tick() }
        XCTAssertNil(game.dioramaActors.first?.traversal)
    }

    func testTribesShimmierUsesTheNativeTimingAndRockClimberUsesTheWall() throws {
        let rock = try tribes([.rockClimber], entranceY: 90) { x, y in
            y >= 90 || ((58..<96).contains(x) && y >= 60)
        }
        let rockActor = try walk(rock)
        XCTAssertTrue(rock.assign(control: 0, to: rockActor.id))
        let climb = try advance(rock, to: .rock)
        XCTAssertEqual(climb.grip?.face, .left)
        XCTAssertEqual(climb.grip?.point.x, 58)
        verifyFaces(climb, in: rock)
        XCTAssertNotNil(try advance(rock, to: .hoist).grip)

        let shim = try tribes([.shimmier], entranceY: 90) { x, y in
            y >= 90 || ((16..<90).contains(x) && (57...71).contains(y))
        }
        let shimActor = try walk(shim)
        XCTAssertTrue(shim.assign(control: 0, to: shimActor.id))
        XCTAssertNil(try advance(shim, to: .reach).grip)
        let grip = try advance(shim, to: .shimmy)
        XCTAssertEqual(grip.startFrame, 5)
        XCTAssertEqual(grip.cycle, 20)
        XCTAssertGreaterThanOrEqual(grip.frame, 15)
        XCTAssertEqual(grip.grip?.point.y, 72)
        verifyFaces(grip, in: shim)
        let hanging = try advance(shim, to: .hang, limit: 260)
        XCTAssertEqual(hanging.grip?.point.y, 72)
        verifyFaces(hanging, in: shim)
    }

    func testTribesSliderUsesTheWallBehindTheDirectionOfTravel() throws {
        let game = try tribes([.slider], entranceY: 65) { x, y in
            y >= 108 || ((12..<58).contains(x) && (65...99).contains(y))
        }
        let actor = try walk(game)
        XCTAssertTrue(game.assign(control: 0, to: actor.id))
        let lower = try advance(game, to: .lower)
        XCTAssertEqual(lower.grip?.face, .top)
        XCTAssertEqual(lower.grip?.point.y, 65)
        XCTAssertEqual(lower.ledgeInward, -1)
        let slide = try advance(game, to: .slide)
        XCTAssertEqual(slide.grip?.face, .right)
        XCTAssertEqual(slide.grip?.point.x, 58)
        XCTAssertEqual(game.dioramaActors.first?.direction, 1)
        verifyFaces(slide, in: game)
        let firstY = try XCTUnwrap(game.dioramaActors.first?.foot.y)
        for _ in 0..<11 { game.tick() }
        XCTAssertGreaterThan(try XCTUnwrap(game.dioramaActors.first?.foot.y), firstY)
        XCTAssertEqual(game.dioramaActors.first?.traversal?.kind, .slide)
    }

    func testTribesTransferKeepsTheCeilingThroughTheNativeTurn() throws {
        let game = try tribes([.shimmier, .rockClimber], entranceY: 90) { x, y in
            let underside = x < 79 ? 74 : 72
            return y >= 90 || ((15..<80).contains(x) && (56...underside).contains(y))
        }
        let actor = try walk(game)
        XCTAssertTrue(game.assign(control: 1, to: actor.id))
        XCTAssertTrue(game.assign(control: 0, to: actor.id))
        let transfer = try advance(game, to: .transfer)
        XCTAssertEqual(transfer.grip?.point.y, 75)
        XCTAssertEqual(transfer.grip?.face, .underside)
        verifyFaces(transfer, in: game)
        let climb = try advance(game, to: .rock, limit: 8)
        XCTAssertEqual(climb.frame, 0)
        XCTAssertEqual(game.dioramaActors.first?.direction, -1)
        XCTAssertTrue(game.stepBackward())
        XCTAssertEqual(game.dioramaActors.first?.traversal?.kind, .transfer)
    }

    func testChroniclesUsesTheSuckerWallAndTheSixteenCellShimmyProbe() throws {
        let sucker = try chronicles(.sucker) { x, y in
            y >= 84 || ((54..<84).contains(x) && y >= 48)
        }
        let walker = try walk(sucker)
        XCTAssertTrue(sucker.useTool(direction: .right, to: walker.id))
        let grip = try advance(sucker, to: .sucker)
        XCTAssertEqual(grip.grip?.face, .left)
        XCTAssertEqual(grip.grip?.point.x, 54)
        verifyFaces(grip, in: sucker)

        let shim = try chronicles(.shimmy) { x, y in
            y >= 84 || ((16..<71).contains(x) && (48...64).contains(y))
        }
        let jumping = try walk(shim)
        XCTAssertTrue(shim.useTool(direction: .up, to: jumping.id))
        XCTAssertNil(try advance(shim, to: .hookReach).grip)
        let hook = try advance(shim, to: .hook)
        XCTAssertEqual(hook.grip?.face, .underside)
        XCTAssertEqual(hook.grip?.point.y, 65)
        XCTAssertEqual(shim.dioramaActors.first?.foot.y, 80)
        verifyFaces(hook, in: shim)
        for _ in 0..<90 where shim.dioramaActors.first?.action != "falling" { shim.tick() }
        XCTAssertNil(shim.dioramaActors.first?.traversal)
    }

    private func verifyFaces(_ pose: MobileDioramaTraversal, in game: any MobileGameSession,
                             file: StaticString = #filePath, line: UInt = #line) {
        guard let terrain = game.dioramaTerrain else { return XCTFail("Terrain is missing.", file: file, line: line) }
        func solid(_ x: Int, _ y: Int) -> Bool {
            (0..<terrain.width).contains(x) && (0..<terrain.height).contains(y) && terrain.solid[y * terrain.width + x] != 0
        }
        for contact in [pose.grip, pose.boot].compactMap({ $0 }) {
            XCTAssertTrue(solid(contact.x, contact.y), file: file, line: line)
            XCTAssertFalse(solid(contact.x + contact.face.outward.x, contact.y + contact.face.outward.y),
                           file: file, line: line)
        }
    }

    private func walk(_ game: any MobileGameSession, facing: Int = 1) throws -> MobileDioramaActor {
        for _ in 0..<140 {
            if let actor = game.dioramaActors.first, actor.action == "walking", actor.direction == facing { return actor }
            game.tick()
        }
        throw MissingPose.action("walking")
    }

    private func advance(_ game: any MobileGameSession, to kind: MobileDioramaTraversal.Kind,
                         limit: Int = 150) throws -> MobileDioramaTraversal {
        for _ in 0..<limit {
            if let pose = game.dioramaActors.first?.traversal, pose.kind == kind { return pose }
            game.tick()
        }
        throw MissingPose.action("\(kind)")
    }

    private enum MissingPose: Error { case action(String) }

    private func neo(_ engine: NeoLemmixSimulation, controls: [NeoLemmixSkill]) -> NeoLemmixMobileSession {
        .init(simulation: engine, controls: controls, engineFingerprint: "neo",
              levelIdentifier: "vision/traverse", levelIndex: 0, levelFingerprint: "fixture")
    }

    private func tribes(_ skills: [Lemmings2Runtime.Skill], entranceY: Int,
                         solid: (Int, Int) -> Bool) throws -> Lemmings2MobileSession {
        let width = 140, height = 120
        let mask = (0..<(width * height)).map { solid($0 % width, $0 / width) }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [6], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        let engine = try Lemmings2Runtime(configuration: .init(
            width: width, height: height, pixels: mask.map { $0 ? 6 : 0 }, solid: mask,
            palette: .init(repeating: 255, count: 1_024), entrance: .init(x: 30, y: entranceY - 4, width: 1, height: 1),
            exits: [.init(x: 126, y: 84, width: 8, height: 8)], skills: skills, supplies: skills.map { _ in 2 },
            total: 1, timeLimit: 150, releaseInterval: 100, terrainMasks: masks, firstReleaseTick: 1))
        return .init(runtime: engine, engineFingerprint: "l2", levelIdentifier: "vision/traverse", levelIndex: 0,
                     levelFingerprint: "fixture")
    }

    private func chronicles(_ tool: Lemmings3Runtime.Tool,
                            solid: (Int, Int) -> Bool) throws -> Lemmings3MobileSession {
        let width = 128, height = 104
        let mask = (0..<(width * height)).map { solid($0 % width, $0 / width) ? UInt16(0x1020) : 0x1000 }
        let engine = try Lemmings3Runtime(configuration: .init(width: width, height: height, attributes: mask,
            entrance: .init(x: 32, y: 84), exits: [.init(x: 116, y: 84)], total: 1, releaseDelay: 1,
            pickups: [.init(id: 4, tool: tool, x: 32, y: 84)]))
        return .init(runtime: engine, engineFingerprint: "l3", levelIdentifier: "vision/traverse", levelIndex: 0,
                     levelFingerprint: "fixture")
    }
}
