import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaChroniclesToolTests: XCTestCase {
    func testVerticalBricksUseSixteenTicksAndKeepTheirLastContactAfterRestore() throws {
        let runtime = try fixture(tool: .bricks, count: 2)
        let game = session(runtime)
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == .pickup(12) }?.anchor, .init(x: 72, y: 72))
        XCTAssertEqual(game.dioramaProps.first { $0.kind == .pickup }?.bounds, .init(x: 68, y: 64, width: 8, height: 8))
        game.tick()
        XCTAssertNil(game.dioramaDynamics.objects.first { $0.id == .pickup(12) })
        let before = try actor(in: game)
        XCTAssertEqual(before.chroniclesTool?.carried, .bricks)
        XCTAssertTrue(game.useTool(direction: .up, to: 0))
        XCTAssertEqual(try actor(in: game).chroniclesTool?.work?.cycle, 16)
        XCTAssertNil(try actor(in: game).chroniclesTool?.work?.contact)

        game.tick()
        let first = try XCTUnwrap(try actor(in: game).chroniclesTool?.work)
        XCTAssertEqual(first.direction, [0, 1])
        XCTAssertEqual(first.contact?.outcome, .terrain)
        XCTAssertEqual(first.contact?.bounds, .init(x: 72, y: before.foot.y - 4, width: 8, height: 4))
        let placed = try XCTUnwrap(game.dioramaTerrainContacts.last)
        XCTAssertEqual(placed.tick, game.snapshot.tick)
        XCTAssertEqual(placed.action, "building")
        XCTAssertEqual(placed.pixelCount, 32)
        XCTAssertEqual(try actor(in: game).chroniclesTool?.quantity, 1)
        for _ in 0..<15 {
            game.tick()
            XCTAssertNil(try actor(in: game).chroniclesTool?.work?.contact)
        }
        let beforeLast = try game.checkpointPayload()
        game.tick()
        let last = try actor(in: game)
        XCTAssertEqual(last.action, "walking")
        XCTAssertNil(last.chroniclesTool?.carried)
        XCTAssertEqual(last.chroniclesTool?.work?.contact?.bounds, .init(x: 72, y: before.foot.y - 8, width: 8, height: 4))

        let restored = session(runtime)
        try restored.restoreCheckpointPayload(beforeLast)
        restored.tick()
        XCTAssertEqual(try actor(in: restored), last)
        try restored.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(try actor(in: restored), last)
        game.tick()
        XCTAssertNil(try actor(in: game).chroniclesTool)
    }

    func testSpadeUsesTheNativeEditBoundsInAllEightDirections() throws {
        for direction in Lemmings3Runtime.Direction.allCases {
            let runtime = try fixture(tool: .spade, count: 2, wall: direction.dy <= 0)
            let game = session(runtime)
            game.tick()
            let before = try actor(in: game)
            XCTAssertTrue(game.useTool(direction: direction, to: 0))
            game.tick()
            let after = try actor(in: game)
            let work = try XCTUnwrap(after.chroniclesTool?.work)
            let x = before.foot.x
            let y = before.foot.y
            XCTAssertEqual(work.direction, [Float(direction.dx), Float(-direction.dy)])
            XCTAssertEqual(work.cycle, 8)
            XCTAssertEqual(after.foot, .init(x: x + Double(direction.dx * 8), y: y + Double(direction.dy * 8)))
            let left = x + Double(direction.dx == 0 ? -4 : direction.dx > 0 ? 1 : -8)
            let expected = direction.dy > 0 ? MobileRect(x: left, y: y, width: 8, height: 8)
                : .init(x: left, y: y + Double(direction.dy * 8 - 16), width: 8, height: 16)
            XCTAssertEqual(work.contact?.bounds, expected)
            XCTAssertEqual(work.contact?.outcome, .terrain)
            XCTAssertEqual(after.chroniclesTool?.quantity, 1)
        }
    }

    func testBricksPlaceOnTheSevenNativeDirections() throws {
        for direction in Lemmings3Runtime.Direction.allCases {
            let game = session(try fixture(tool: .bricks, count: 1, cliff: true))
            game.tick()
            let before = try actor(in: game)
            XCTAssertEqual(game.useTool(direction: direction, to: 0), direction != .down)
            game.tick()
            let after = try actor(in: game)
            guard direction != .down else {
                XCTAssertNil(after.chroniclesTool?.work)
                continue
            }
            let step = Double(direction == .up ? 4 : 8)
            let target = MobilePoint(x: before.foot.x + Double(direction.dx) * step,
                                     y: before.foot.y + Double(direction.dy) * step)
            XCTAssertEqual(after.foot, target)
            let work = try XCTUnwrap(after.chroniclesTool?.work)
            XCTAssertEqual(work.direction, [Float(direction.dx), Float(-direction.dy)])
            XCTAssertEqual(work.contact?.outcome, .terrain)
            XCTAssertEqual(work.contact?.bounds.height, step)
            XCTAssertTrue(try XCTUnwrap(work.contact?.bounds).contains(target))
        }
    }

    func testSteelContactDoesNotSpendAChargeOrChangeTerrain() throws {
        let game = session(try fixture(tool: .spade, count: 2, steel: true))
        game.tick()
        let before = try actor(in: game)
        let terrain = try XCTUnwrap(game.dioramaTerrain)
        XCTAssertTrue(game.useTool(direction: .down, to: 0))
        game.tick()
        let after = try actor(in: game)
        XCTAssertEqual(after.foot, before.foot)
        XCTAssertEqual(after.chroniclesTool?.quantity, 2)
        XCTAssertEqual(after.chroniclesTool?.work?.contact?.outcome, .steel)
        XCTAssertEqual(after.chroniclesTool?.work?.contact?.bounds, .init(x: 68, y: 72, width: 1, height: 1))
        let strike = try XCTUnwrap(game.dioramaTerrainContacts.last)
        XCTAssertEqual(strike.outcome, .steel)
        XCTAssertEqual(strike.x, 68)
        XCTAssertEqual(strike.y, 72)
        XCTAssertEqual(strike.pixelCount, 0)
        XCTAssertEqual(try XCTUnwrap(game.dioramaTerrain).solid, terrain.solid)
        XCTAssertEqual(terrain.steel[72 * terrain.width + 68], 1)
    }

    func testDropCreatesAStableWorldPickupWhenTheGloveReleasesIt() throws {
        let runtime = try fixture(tool: .spade, count: 3)
        let game = session(runtime)
        game.tick()
        let held = try actor(in: game)
        XCTAssertEqual(held.chroniclesTool?.gesture?.motion, .collect)
        let drop = try XCTUnwrap(Lemmings3Runtime.Action.allCases.firstIndex(of: .drop))
        XCTAssertTrue(game.assign(control: drop, to: 0))
        let released = try actor(in: game)
        XCTAssertNil(released.chroniclesTool?.carried)
        XCTAssertEqual(released.chroniclesTool?.gesture?.motion, .drop)
        let pickup = try XCTUnwrap(game.dioramaDynamics.objects.first { $0.id == .pickup(13) })
        XCTAssertEqual(pickup.anchor, held.foot)
        XCTAssertEqual(pickup.motion, .pickup(.spade))

        let reopened = session(runtime)
        try reopened.restoreCheckpointPayload(game.checkpointPayload())
        XCTAssertEqual(try actor(in: reopened), released)
        XCTAssertEqual(reopened.dioramaDynamics.objects.first { $0.id == pickup.id }, pickup)
        for _ in 0..<5 { game.tick() }
        XCTAssertNil(try actor(in: game).chroniclesTool?.gesture)
        XCTAssertEqual(game.dioramaDynamics.objects.first { $0.id == pickup.id }, pickup)
    }

    private func actor(in game: Lemmings3MobileSession) throws -> MobileDioramaActor {
        try XCTUnwrap(game.dioramaActors.first { $0.id == 0 })
    }

    private func fixture(tool: Lemmings3Runtime.Tool, count: Int, wall: Bool = false, steel: Bool = false,
                         cliff: Bool = false) throws
        -> Lemmings3Runtime {
        let width = 172, height = 105
        var background = [UInt16](repeating: 0x1000, count: width * height)
        if steel { background[72 * width + 68] = 0x1020 }
        var attributes = background
        for y in 0..<height {
            for x in 0..<width where (y >= 72 && (!cliff || x == 72))
                || (wall && y >= 56 && (64...80).contains(x) && x != 72) {
                attributes[y * width + x] = 0x1020
            }
        }
        return try .init(configuration: .init(width: width, height: height, attributes: attributes,
            entrance: .init(x: 72, y: 72), exits: [.init(x: 151, y: 70)], total: 1, releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 12, tool: tool, x: 68, y: 64, quantity: count)], backgroundAttributes: background))
    }

    private func session(_ runtime: Lemmings3Runtime) -> Lemmings3MobileSession {
        .init(runtime: runtime, engineFingerprint: "chronicles", levelIdentifier: "vision/chronicles-tools",
              levelIndex: 0, levelFingerprint: "tools")
    }
}
