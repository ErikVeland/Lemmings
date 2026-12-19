import LemmingsDiorama
import XCTest
import simd

final class DioramaRideMotionTests: XCTestCase {
    func testAirborneSkiMotionIsWiderThanTheGroundedStance() {
        var groundDepth: Float = 0
        var airDepth: Float = 0
        for frame in 0..<16 {
            let floor = DioramaRideMotion.sample(.ski, frame: frame, age: frame, fraction: 0.4, velocity: [3, 1])
            let air = DioramaRideMotion.sample(.skiAir, frame: 12, age: frame, fraction: 0.4, velocity: [3, 1])
            groundDepth = max(groundDepth, abs(floor.depth))
            airDepth = max(airDepth, abs(air.depth))
            XCTAssertTrue(floor.near.planted && floor.far.planted)
            XCTAssertFalse(air.near.planted || air.far.planted)
        }
        XCTAssertLessThanOrEqual(groundDepth, 0.22)
        XCTAssertGreaterThan(airDepth, 0.8)
        XCTAssertLessThanOrEqual(airDepth, 1.25)
    }

    func testSkaterSwitchesPlantOnTheNativePushAndHoldsTheCoast() {
        let first = DioramaRideMotion.sample(.skates, frame: 4, age: 6, fraction: 0.5)
        let second = DioramaRideMotion.sample(.skates, frame: 13, age: 22, fraction: 0.5)
        XCTAssertTrue(first.far.planted)
        XCTAssertFalse(first.near.planted)
        XCTAssertTrue(second.near.planted)
        XCTAssertFalse(second.far.planted)
        let coast = DioramaRideMotion.sample(.skates, frame: 8, age: 8, fraction: 0)
        XCTAssertEqual(coast, .sample(.skates, frame: 8, age: 15, fraction: 0.98))
    }

    func testRollerUnwrapsTheNativeLoopAndReducedMotionKeepsTheTuck() {
        let before = DioramaRideMotion.sample(.roller, frame: 17, age: 5, fraction: 1)
        let between = DioramaRideMotion.sample(.roller, frame: 5, age: 6, previousFrame: 17, fraction: 0.5)
        let after = DioramaRideMotion.sample(.roller, frame: 5, age: 6, previousFrame: 17, fraction: 1)
        XCTAssertEqual(before.spin, -.pi * 1.75, accuracy: 0.001)
        XCTAssertEqual(between.spin, -.pi * 2, accuracy: 0.001)
        XCTAssertEqual(sin(after.spin), sin(-.pi / 4), accuracy: 0.001)
        let reduced = DioramaRideMotion.sample(.rollerAir, frame: 12, age: 6, fraction: 0.5, reducedMotion: true)
        XCTAssertEqual(reduced.spin, 0)
        XCTAssertEqual(reduced.depth, 0)
        XCTAssertGreaterThan(reduced.fold, 0.85)
    }

    func testHeldRecoveryAndLandingSquashUseNativeTime() {
        for frame in [4, 9] {
            let a = DioramaRideMotion.sample(.iceRecovery, frame: frame, age: 5, fraction: 0.15)
            let b = DioramaRideMotion.sample(.iceRecovery, frame: frame, age: 9, fraction: 0.94)
            XCTAssertEqual(a, b)
        }
        let impact = DioramaRideMotion.Landing(age: 0, speed: 5)
        let landed = DioramaRideMotion.sample(.ski, frame: 12, age: 0, fraction: 0, landing: impact)
        let normal = DioramaRideMotion.sample(.ski, frame: 12, age: 0, fraction: 0)
        XCTAssertGreaterThan(landed.crouch, normal.crouch + 0.38)
        XCTAssertEqual(landed.near, normal.near)
        XCTAssertEqual(landed.far, normal.far)
    }
}
