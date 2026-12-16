import Foundation
import LemmingsMobileCore
import NxlvKit
import XCTest

final class MobileDioramaWorkshopTests: XCTestCase {
    func testDiggerRemovesTerrainAndExistingCheckpointRestoresTheCut() throws {
        let content = try MobileDioramaWorkshop.open(index: 0)
        let game = content.session
        let initial = try XCTUnwrap(game.dioramaTerrain)
        let skill = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .digger))
        try assignFirstWalker(game, skill: skill, at: 158)
        for _ in 0..<130 { game.tick() }
        let cut = try XCTUnwrap(game.dioramaTerrain)
        let removed = cut.solid.indices.filter { cut.solid[$0] == 0 && initial.solid[$0] != 0 }
        XCTAssertFalse(removed.isEmpty)
        XCTAssertTrue(removed.allSatisfy { $0 / initial.width >= 64 && $0 / initial.width < 113 })
        let checkpoint = try game.checkpointPayload()
        let reopened = try MobileDioramaWorkshop.open(index: 0).session
        try reopened.restoreCheckpointPayload(checkpoint)
        XCTAssertEqual(reopened.dioramaTerrain?.solid, cut.solid)
        XCTAssertEqual(reopened.dioramaActors, game.dioramaActors)
        for _ in 0..<1800 where !game.isSimulationComplete { game.tick() }
        XCTAssertTrue(game.snapshot.didWin, "Saved \(game.snapshot.saved)/\(game.snapshot.required); released \(game.snapshot.released), lost \(game.lostLemmingCount), tick \(game.snapshot.tick), actors \(game.dioramaActors)")
        XCTAssertEqual(game.snapshot.saved, 8)
    }

    func testBuilderTerrainIsReportedAsNewSolids() throws {
        let game = try MobileDioramaWorkshop.open(index: 1).session
        let initial = try XCTUnwrap(game.dioramaTerrain)
        let skill = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .builder))
        try assignFirstWalker(game, skill: skill, at: 133)
        for _ in 0..<100 { game.tick() }
        let built = try XCTUnwrap(game.dioramaTerrain)
        XCTAssertTrue(built.solid.indices.contains { built.solid[$0] != 0 && initial.solid[$0] == 0 })
        XCTAssertEqual(built.initialSolid, initial.solid)
        for _ in 0..<1800 where !game.isSimulationComplete { game.tick() }
        XCTAssertTrue(game.snapshot.didWin, "Saved \(game.snapshot.saved)/\(game.snapshot.required); released \(game.snapshot.released), lost \(game.lostLemmingCount), tick \(game.snapshot.tick), actors \(game.dioramaActors)")
    }

    func testClassicDioramaReportsCanopyOpeningBeforeFloating() throws {
        let width = 100, height = 100
        let terrain = try ClassicDOSTerrain(width: width, height: height,
            solidMask: Data(repeating: 0, count: width * height),
            steelMask: Data(repeating: 0, count: width * height))
        let config = ClassicDOSConfiguration(totalLemmings: 1, requiredToSave: 1, timeLimitTicks: nil,
            initialReleaseRate: 50, entrances: [.init(x: 40, y: 12)], initialSkills: [.floater: 1],
            maximumX: width - 1, maximumY: height - 1)
        let game = ClassicMobileSession(simulation: try ClassicDOSSimulation(terrain: terrain, configuration: config),
                                        levelIdentifier: "vision/workshop/floater-test", levelIndex: 0)
        let skill = try XCTUnwrap(ClassicSkill.allCases.firstIndex(of: .floater))
        for _ in 0..<150 where game.dioramaActors.isEmpty { game.tick() }
        let actor = try XCTUnwrap(game.dioramaActors.first)
        XCTAssertTrue(game.assign(control: skill, to: actor.id))

        var opening: [Int] = []
        for _ in 0..<60 {
            game.tick()
            guard let falling = game.dioramaActors.first else { break }
            if falling.action == ClassicLemmingPose.umbrellaOpening.rawValue {
                opening.append(falling.animationFrame)
            }
            if falling.action == ClassicLemmingPose.floating.rawValue {
                XCTAssertEqual(opening, [0, 1, 2, 3])
                return
            }
        }
        XCTFail("The canopy did not reach its floating pose.")
    }

    func testNeoDioramaUsesTheNativeLockStateAfterRestore() throws {
        var terrain = try NeoLemmixTerrain(width: 96, height: 64)
        for x in 0..<96 { terrain.setSolid(true, x: x, y: 40) }
        let zones: [NeoLemmixZone] = [
            .init(id: 1, effect: .unlockButton, bounds: .init(x: 17, y: 34, width: 4, height: 8), animationFrames: 5),
            .init(id: 2, effect: .lockedExit, bounds: .init(x: 52, y: 33, width: 7, height: 8), animationFrames: 6),
        ]
        let config = try NeoLemmixConfiguration(totalLemmings: 1, requiredToSave: 1, spawnInterval: 30,
            entrances: [], zones: zones, preplacedLemmings: [.init(position: .init(x: 12, y: 40))])
        func open() throws -> NeoLemmixMobileSession {
            NeoLemmixMobileSession(simulation: try NeoLemmixSimulation(terrain: terrain, configuration: config),
                controls: [], engineFingerprint: "fixture", levelIdentifier: "vision/locks",
                levelIndex: 0, levelFingerprint: "fixture")
        }
        let game = try open()
        let closed = game.dioramaProps
        let initial = try game.checkpointPayload()
        XCTAssertEqual(closed.first { $0.kind == .exit }?.gate?.phase, .locked)
        for _ in 0..<12 { game.tick() }
        let opened = game.dioramaProps
        XCTAssertEqual(opened.first { $0.kind == .exit }?.gate?.phase, .open)
        XCTAssertEqual(opened.first { $0.kind == .button }?.button?.phase, .pressed)
        let capture = try XCTUnwrap(game.actionCapture())
        let document = try JSONEncoder().encode(MobileActionReplayDocument(session: game, capture: capture))
        let replay = try MobileActionReplaySession(document: document, source: try open())
        XCTAssertTrue(replay.isReadOnly)
        XCTAssertEqual(replay.dioramaProps, closed)
        XCTAssertTrue(replay.seekReplay(to: game.snapshot.tick))
        XCTAssertEqual(replay.dioramaProps, opened)
        XCTAssertEqual(replay.dioramaActors, game.dioramaActors)
        XCTAssertEqual(replay.dioramaTerrain?.solid, game.dioramaTerrain?.solid)

        let checkpoint = try game.checkpointPayload()
        let restored = try open()
        try restored.restoreCheckpointPayload(checkpoint)
        XCTAssertEqual(restored.dioramaProps, opened)
        try restored.restoreCheckpointPayload(initial)
        XCTAssertEqual(restored.dioramaProps, closed)

        for _ in 0..<50 where !game.dioramaActors.contains(where: { $0.action == "exiting" }) { game.tick() }
        XCTAssertEqual(game.dioramaActors.first { $0.action == "exiting" }?.exitFrames, 8)
    }

    private func assignFirstWalker(_ game: any MobileGameSession, skill: Int, at x: Double) throws {
        for _ in 0..<400 {
            if let actor = game.dioramaActors.first, actor.foot.x >= x,
               game.targetCandidates(for: skill).contains(where: { $0.id == actor.id && $0.assignment == .eligible }) {
                XCTAssertTrue(game.assign(control: skill, to: actor.id))
                return
            }
            game.tick()
        }
        XCTFail("No eligible actor reached the intended assignment position.")
    }
}
