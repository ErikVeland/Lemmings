import LemmingsDiorama
import XCTest

final class DioramaUtilityMotionTests: XCTestCase {
    func testFootprintClipsOnBothAxesAndSkipsAnEmptyEdge() throws {
        let first = try XCTUnwrap(DioramaUtilityMotion.clip(origin: [335, 152], size: [45, 60], viewport: [352, 176]))
        XCTAssertEqual(first.minimum, [335, 152])
        XCTAssertEqual(first.maximum, [352, 176])
        let second = try XCTUnwrap(DioramaUtilityMotion.clip(origin: [-12, -4], size: [45, 60], viewport: [352, 176]))
        XCTAssertEqual(second.minimum, [0, 0])
        XCTAssertEqual(second.maximum, [33, 56])
        XCTAssertNil(DioramaUtilityMotion.clip(origin: [352, 4], size: [5, 20], viewport: [352, 176]))
    }

    func testReactionStartsWithTheNativeContactAndSettlesWithinItsLifetime() {
        func motion(_ age: Float) -> DioramaUtilityMotion.Reaction {
            DioramaUtilityMotion.reaction(age: age, duration: 6, reducedMotion: false)
        }
        XCTAssertEqual(motion(-0.1), .rest)
        XCTAssertEqual(motion(0).press, 1)
        XCTAssertEqual(motion(0).lift, 0)
        XCTAssertGreaterThan(motion(3).lift, 0.5)
        XCTAssertEqual(motion(6), .rest)
        XCTAssertEqual(DioramaUtilityMotion.reaction(age: 0, duration: 6, reducedMotion: true), .rest)
    }

    func testAirflowAndVanesHoldAReadableShapeInReduceMotion() {
        XCTAssertEqual(DioramaUtilityMotion.airflow(at: 2, reducedMotion: true),
                       DioramaUtilityMotion.airflow(at: 19, reducedMotion: true))
        XCTAssertEqual(DioramaUtilityMotion.airflow(at: 2, reducedMotion: false),
                       DioramaUtilityMotion.airflow(at: 18, reducedMotion: false))
        XCTAssertGreaterThan(DioramaUtilityMotion.vane(frame: 2, frames: 4, reducedMotion: false), 0.6)
        XCTAssertEqual(DioramaUtilityMotion.vane(frame: 2, frames: 4, reducedMotion: true),
                       DioramaUtilityMotion.vane(frame: 3, frames: 4, reducedMotion: true))
    }
}
