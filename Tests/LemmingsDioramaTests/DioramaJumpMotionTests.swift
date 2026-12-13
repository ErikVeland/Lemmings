import LemmingsDiorama
import XCTest

final class DioramaJumpMotionTests: XCTestCase {
    func testGroundedWindUpKeepsSolesDownAndLoadsBeforeLaunch() {
        let first = DioramaJumpMotion.windUp(.hopper, frame: 0, releaseFrame: 3, reducedMotion: false)
        let last = DioramaJumpMotion.windUp(.hopper, frame: 2, releaseFrame: 3, reducedMotion: false)
        XCTAssertLessThan(last.rise, first.rise)
        XCTAssertEqual(last.near.lift, 0)
        XCTAssertEqual(last.far.lift, 0)
        let crest = DioramaJumpMotion.airborne(.hopper, frame: 6, lift: 0, reducedMotion: false)
        XCTAssertGreaterThan(crest.near.lift, 1.5)
        XCTAssertGreaterThan(crest.far.lift, 1.3)
        let quiet = DioramaJumpMotion.airborne(.hopper, frame: 6, lift: 0, reducedMotion: true)
        XCTAssertLessThan(quiet.near.lift, crest.near.lift)
        XCTAssertEqual(quiet.bank, 0)
    }

    func testTheStepPoseFitsTheLedgeHeightWithoutAnAirPose() {
        let low = DioramaJumpMotion.step(remainingRise: 1, reducedMotion: false)
        let high = DioramaJumpMotion.step(remainingRise: 4, reducedMotion: false)
        XCTAssertLessThan(low.rise, high.rise)
        XCTAssertEqual(high.far.lift, 0)
        XCTAssertEqual(high.near.lift, 0)
        XCTAssertEqual(high.bank, 0)
        XCTAssertEqual(high.stretch, 0)
    }

    func testDiveKeepsItsForwardReachAndTumbleFitsTheNativeFrame() {
        let dive = DioramaJumpMotion.airborne(.diver, frame: 6, lift: -3, reducedMotion: false)
        let jump = DioramaJumpMotion.airborne(.jumper, frame: 6, lift: -3, reducedMotion: false)
        XCTAssertLessThan(dive.lean, jump.lean - 0.4)
        XCTAssertGreaterThan(dive.farGrip.x, jump.farGrip.x)
        XCTAssertLessThan(dive.near.stride, 0)
        let tumble = DioramaJumpMotion.airborne(.tumble, frame: 5, lift: -2, reducedMotion: false)
        XCTAssertEqual(tumble.spin, -.pi, accuracy: 0.0001)
        let quiet = DioramaJumpMotion.airborne(.tumble, frame: 5, lift: -2, reducedMotion: true)
        XCTAssertEqual(quiet.spin, 0)
        XCTAssertGreaterThan(quiet.near.lift, 0)
    }
}
