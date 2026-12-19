import LemmingsDiorama
import XCTest

final class DioramaIdentityMotionTests: XCTestCase {
    func testAirborneChangesStretchFartherThanPlantedChanges() {
        for kind in [DioramaIdentityMotion.Kind.clone, .infection] {
            let planted = DioramaIdentityMotion.beat(kind, age: 1.5, duration: 6, airborne: false, sourceSide: 1,
                                                    reducedMotion: false)
            let airborne = DioramaIdentityMotion.beat(kind, age: 1.5, duration: 6, airborne: true, sourceSide: 1,
                                                     reducedMotion: false)
            XCTAssertEqual(planted.depth, 0)
            XCTAssertLessThan(abs(planted.rise), 0.22)
            XCTAssertGreaterThan(airborne.rise, abs(planted.rise) + 0.38)
            XCTAssertGreaterThan(airborne.depth, 0)
            XCTAssertLessThan(airborne.depth, 0.95)
            XCTAssertEqual(DioramaIdentityMotion.beat(kind, age: 6, duration: 6, airborne: true, sourceSide: 1,
                                                      reducedMotion: false), .rest)
            XCTAssertEqual(DioramaIdentityMotion.beat(kind, age: 1.5, duration: 6, airborne: true, sourceSide: 1,
                                                      reducedMotion: true), .rest)
        }
    }

    func testShambleHasOneLowStepAndAStableReducedPose() {
        let near = DioramaIdentityMotion.shamble(phase: 1, nearFootDrags: true, reducedMotion: false)
        let far = DioramaIdentityMotion.shamble(phase: 1, nearFootDrags: false, reducedMotion: false)
        XCTAssertLessThan(near.nearLift, near.farLift)
        XCTAssertLessThan(far.farLift, far.nearLift)
        XCTAssertLessThan(near.nearGrip.y, near.farGrip.y)
        let reduced = DioramaIdentityMotion.shamble(phase: 0, nearFootDrags: true, reducedMotion: true)
        XCTAssertEqual(reduced, DioramaIdentityMotion.shamble(phase: 2.4, nearFootDrags: true, reducedMotion: true))
        XCTAssertLessThan(reduced.nearLift, reduced.farLift)
    }

    func testTraceStartsAtContactAndKeepsAQuietMarker() {
        let first = DioramaIdentityMotion.trace(.clone, age: 0, duration: 6, reducedMotion: false)
        let larger = DioramaIdentityMotion.trace(.clone, age: 2.5, duration: 6, reducedMotion: false)
        XCTAssertGreaterThan(first.opacity, 0)
        XCTAssertEqual(first.lift, 0)
        XCTAssertGreaterThan(larger.radius, first.radius)
        let end = DioramaIdentityMotion.trace(.clone, age: 6, duration: 6, reducedMotion: false)
        XCTAssertEqual(end.opacity, 0)
        let quiet = DioramaIdentityMotion.trace(.infection, age: 0, duration: 6, reducedMotion: true)
        XCTAssertEqual(quiet, DioramaIdentityMotion.trace(.infection, age: 5, duration: 6, reducedMotion: true))
        XCTAssertEqual(quiet.lift, 0)
        XCTAssertEqual(quiet.turn, 0)
        XCTAssertGreaterThan(quiet.opacity, 0)
    }
}
