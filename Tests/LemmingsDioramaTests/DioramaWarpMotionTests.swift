import LemmingsDiorama
import XCTest

final class DioramaWarpMotionTests: XCTestCase {
    func testThePuppetFitsThroughBothEndsAndReboundsOnArrival() {
        XCTAssertEqual(DioramaWarpMotion.sample(.departing, progress: 0), .rest)
        let compressed = DioramaWarpMotion.sample(.departing, progress: 1)
        let transferred = DioramaWarpMotion.sample(.arriving, progress: 0)
        for axis in 0..<3 { XCTAssertEqual(compressed.scale[axis], transferred.scale[axis], accuracy: 0.0001) }
        XCTAssertLessThan(transferred.scale.y, 0.3)
        XCTAssertEqual(transferred.lift, 0)
        let rebound = DioramaWarpMotion.sample(.arriving, progress: 0.56)
        XCTAssertGreaterThan(rebound.lift, 1)
        XCTAssertLessThanOrEqual(rebound.lift, 1.6)
        XCTAssertEqual(DioramaWarpMotion.sample(.arriving, progress: 1), .rest)
    }

    func testReduceMotionKeepsAnUprightPuppetThroughAllVisiblePhases() {
        for phase in [DioramaWarpMotion.Stage.departing, .arriving] {
            for progress: Float in [0, 0.33, 0.66, 1] {
                XCTAssertEqual(DioramaWarpMotion.sample(phase, progress: progress, reducedMotion: true), .rest)
            }
        }
        XCTAssertEqual(DioramaWarpMotion.released(age: 0, reducedMotion: true), .rest)
        XCTAssertEqual(DioramaWarpMotion.released(age: 3), .rest)
    }
}
