import LemmingsDiorama
import XCTest
import simd

final class DioramaTraversalMotionTests: XCTestCase {
    func testGroundedEffortIsTightAndCeilingSwingIsWider() {
        var wallDepth: Float = 0
        var roofDepth: Float = 0
        for frame in 0..<8 {
            for fraction: Float in [0, 0.33, 0.67, 1] {
                let wall = DioramaTraversalMotion.sample(.wall, frame: frame, cycle: 8, fraction: fraction)
                let roof = DioramaTraversalMotion.sample(.ceiling, frame: frame, cycle: 8, fraction: fraction)
                wallDepth = max(wallDepth, abs(wall.depth))
                roofDepth = max(roofDepth, abs(roof.depth))
                XCTAssertLessThanOrEqual(abs(wall.lift), 0.27)
                XCTAssertLessThanOrEqual(abs(roof.lift), 0.55)
                XCTAssertEqual(wall.plantsNear, frame < 4)
                XCTAssertEqual(roof.plantsNear, frame < 4)
            }
        }
        XCTAssertGreaterThan(roofDepth, wallDepth * 2)
        XCTAssertLessThanOrEqual(roofDepth, 0.75)
    }

    func testReachHasTheBiggestTuckAndRetainsItsArmsWithReduceMotion() {
        let reach = DioramaTraversalMotion.sample(.reach, frame: 3, cycle: 8, fraction: 0.5)
        let climb = DioramaTraversalMotion.sample(.wall, frame: 3, cycle: 8, fraction: 0.5)
        let reduced = DioramaTraversalMotion.sample(.reach, frame: 3, cycle: 8, fraction: 0.5, reducedMotion: true)
        XCTAssertGreaterThan(reach.tuck, climb.tuck + 0.6)
        XCTAssertGreaterThan(reach.lift, climb.lift + 0.45)
        XCTAssertEqual(reduced.depth, 0)
        XCTAssertGreaterThan(reduced.tuck, climb.tuck)
    }

    func testHoistAndLowerUseOppositeDirectionsOnTheLedge() {
        let up = (0...7).map { DioramaTraversalMotion.sample(.hoist, frame: $0, cycle: 8, fraction: 0) }
        let down = (0...7).map { DioramaTraversalMotion.sample(.lower, frame: $0, cycle: 8, fraction: 0) }
        XCTAssertEqual(up.map(\.ledgeProgress), down.reversed().map(\.ledgeProgress))
        XCTAssertTrue(up[0].holdsLedge)
        XCTAssertFalse(up[7].holdsLedge)
        XCTAssertTrue(up[7].plantsOnTop)
        XCTAssertFalse(up[0].plantsOnTop)
    }

    func testNativePhaseOffsetAndRockSlopeAreRepresented() {
        let roof = DioramaTraversalMotion.sample(.ceiling, frame: 15, startFrame: 5, cycle: 20, fraction: 0)
        let first = DioramaTraversalMotion.sample(.ceiling, frame: 5, startFrame: 5, cycle: 20, fraction: 0)
        XCTAssertFalse(roof.plantsNear)
        XCTAssertTrue(first.plantsNear)
        let flat = DioramaTraversalMotion.sample(.rock(slope: 0), frame: 3, cycle: 8, fraction: 0)
        let slope = DioramaTraversalMotion.sample(.rock(slope: 2), frame: 3, cycle: 8, fraction: 0)
        XCTAssertNotEqual(flat.lean, slope.lean)
    }
}
