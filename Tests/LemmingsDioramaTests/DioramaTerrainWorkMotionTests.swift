import LemmingsDiorama
import XCTest
import simd

final class DioramaTerrainWorkMotionTests: XCTestCase {
    func testConstructionUsesNativePlacementFrames() {
        let builder = DioramaTerrainWorkMotion.Track(.building, engine: .classic)
        XCTAssertNotNil(builder.sample(frame: 8.9).tool)
        XCTAssertNil(builder.sample(frame: 9, contact: .place).tool)
        XCTAssertEqual(builder.sample(frame: 9, contact: .place).nearFoot.lift, 0)

        let platformer = DioramaTerrainWorkMotion.Track(.platforming, engine: .tribes)
        XCTAssertNotNil(platformer.sample(frame: 9.5).tool)
        XCTAssertNil(platformer.sample(frame: 10, contact: .place).tool)
        XCTAssertNotNil(platformer.sample(frame: 27.8).tool)
        XCTAssertNil(platformer.sample(frame: 28, contact: .place).tool)
        XCTAssertEqual(platformer.frame(from: 37, to: 22, fraction: 0.5), 37.5)
        XCTAssertEqual(platformer.frame(from: 37, to: 22, fraction: 1), 22)
        XCTAssertEqual(platformer.frame(from: 19, to: 27, fraction: 0.5), 27)
    }

    func testStackerNativeCyclesAndPlanterCarryDistinctMaterial() {
        let tribes = DioramaTerrainWorkMotion.Track(.stacking, engine: .tribes)
        let neo = DioramaTerrainWorkMotion.Track(.stacking, engine: .neoLemmix)
        XCTAssertEqual(tribes.sample(frame: 6).tool, .block)
        XCTAssertNil(tribes.sample(frame: 7, contact: .place).tool)
        XCTAssertEqual(tribes.sample(frame: 22.8).tool, .block)
        XCTAssertNil(tribes.sample(frame: 23, contact: .place).tool)
        XCTAssertEqual(neo.sample(frame: 0).tool, .block)
        XCTAssertNil(neo.sample(frame: 7, contact: .place).tool)
        let planter = DioramaTerrainWorkMotion.Track(.planting, engine: .tribes)
        XCTAssertEqual(planter.sample(frame: 21).tool, .seed)
        XCTAssertNil(planter.sample(frame: 22, contact: .place).tool)
    }

    func testCuttersHaveDistinctToolsAndSteelRecoil() {
        let expected: [(DioramaTerrainWorkMotion.Action, DioramaTerrainWorkMotion.Tool)] = [
            (.bashing, .mallet), (.mining, .pick), (.fencing, .blade),
            (.scooping, .scoop), (.clubBashing, .club), (.twisting, .auger)
        ]
        for (action, tool) in expected {
            let track = DioramaTerrainWorkMotion.Track(action, engine: .tribes)
            let cut = track.sample(frame: 8, contact: .cut, fractionAfterContact: 0.7)
            let steel = track.sample(frame: 8, contact: .steel, fractionAfterContact: 0.7)
            let reduced = track.sample(frame: 8, contact: .steel, fractionAfterContact: 0.7, reducedMotion: true)
            XCTAssertEqual(cut.tool, tool)
            XCTAssertEqual(steel.tool, tool)
            XCTAssertGreaterThan(steel.lean, cut.lean)
            XCTAssertEqual(reduced.depth, 0)
            XCTAssertLessThanOrEqual(abs(steel.depth), 0.28)
        }
        let tribesFence = DioramaTerrainWorkMotion.Track(.fencing, engine: .tribes)
        let neoFence = DioramaTerrainWorkMotion.Track(.fencing, engine: .neoLemmix)
        XCTAssertGreaterThan(tribesFence.sample(frame: 8).nearGrip.x, tribesFence.sample(frame: 2).nearGrip.x)
        XCTAssertGreaterThan(neoFence.sample(frame: 2).nearGrip.x, neoFence.sample(frame: 8).nearGrip.x)
    }

    func testStomperUsesTheNativeCutAndAVisibleWindup() {
        let stomp = DioramaTerrainWorkMotion.Track(.stomping, engine: .tribes)
        XCTAssertGreaterThan(stomp.sample(frame: 5).nearFoot.lift, 0.55)
        XCTAssertLessThanOrEqual(stomp.sample(frame: 5).nearFoot.lift, 1.1)
        let cut = stomp.sample(frame: 7, contact: .cut)
        XCTAssertNil(cut.tool)
        XCTAssertEqual(cut.nearFoot.lift, 0)
        XCTAssertEqual(cut.farFoot.lift, 0)
        XCTAssertLessThan(stomp.sample(frame: 5, reducedMotion: true).nearFoot.lift,
                          stomp.sample(frame: 5).nearFoot.lift)
    }

    func testWorkToolAimsAtTheNativeCellWithinItsReach() {
        let grip: SIMD3<Float> = [1, 2, 1]
        let target: SIMD3<Float> = [4, 1, 0.3]
        let hit = DioramaTerrainWorkMotion.ToolAim(from: grip, toward: target, restLength: 2.5, reach: 1.3...5)
        XCTAssertLessThan(simd_distance(grip + hit.direction * hit.length, target), 0.0001)
        let outOfReach = DioramaTerrainWorkMotion.ToolAim(from: grip, toward: [20, 2, 1], restLength: 2.5, reach: 1.3...5)
        XCTAssertEqual(outOfReach.length, 5)
        XCTAssertEqual(outOfReach.scale, 2)
        let samePoint = DioramaTerrainWorkMotion.ToolAim(from: grip, toward: grip, restLength: 2.5, reach: 1.3...5)
        XCTAssertEqual(samePoint.direction, [1, 0, 0])
        XCTAssertEqual(samePoint.length, 1.3)
    }
}
