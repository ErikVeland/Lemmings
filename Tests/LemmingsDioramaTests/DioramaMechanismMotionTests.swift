import LemmingsDiorama
import XCTest

final class DioramaMechanismMotionTests: XCTestCase {
    func testPadFlexesOnTheContactAndSettlesWithinTheNativeCycle() {
        let edge = DioramaMechanismMotion.padFlex(frame: 0, frames: 6, impactDepth: 1, impulse: 4)
        let centre = DioramaMechanismMotion.padFlex(frame: 0, frames: 6, impactDepth: 1, impulse: 6)
        XCTAssertGreaterThan(centre, edge)
        XCTAssertGreaterThan(centre, 1)
        XCTAssertLessThan(DioramaMechanismMotion.padFlex(frame: 3, frames: 6, impactDepth: 1, impulse: 6), 0)
        XCTAssertEqual(DioramaMechanismMotion.padFlex(frame: 6, frames: 6, impactDepth: 1, impulse: 6), 0)
        XCTAssertGreaterThanOrEqual(DioramaMechanismMotion.padFlex(frame: 0, frames: 1, impactDepth: 0, impulse: 6), 0.5)
        let steady = DioramaMechanismMotion.padFlex(frame: 2, frames: 6, impactDepth: 1, impulse: 6, reducedMotion: true)
        XCTAssertEqual(steady, DioramaMechanismMotion.padFlex(frame: 4, frames: 6, impactDepth: 1, impulse: 6, reducedMotion: true))
    }

    func testValvePositionUsesTheNativeWorkAndCanRestAtEitherStop() {
        let on = DioramaMechanismMotion.valveAngle(powered: true, frame: nil)
        let off = DioramaMechanismMotion.valveAngle(powered: false, frame: nil)
        XCTAssertEqual(DioramaMechanismMotion.valveAngle(powered: true, frame: 0), off)
        XCTAssertEqual(DioramaMechanismMotion.valveAngle(powered: false, frame: 0), on)
        XCTAssertEqual(DioramaMechanismMotion.valveAngle(powered: true, frame: 8), on, accuracy: 0.001)
        XCTAssertEqual(DioramaMechanismMotion.valveAngle(powered: true, frame: 1, reducedMotion: true), on)
    }

    func testLaunchStretchesTheTorsoAfterContactWithABoundedFade() {
        let impact = DioramaMechanismMotion.rider(age: 0, impulse: 6, rising: true, tumbles: false)
        let bounce = DioramaMechanismMotion.rider(age: 2, impulse: 6, rising: true, tumbles: false)
        XCTAssertLessThan(impact.stretch, -0.1)
        XCTAssertGreaterThan(bounce.stretch, 0.1)
        XCTAssertGreaterThan(bounce.lift, 0.3)
        XCTAssertEqual(DioramaMechanismMotion.rider(age: 8, impulse: 6, rising: true, tumbles: false), .rest)
        XCTAssertEqual(DioramaMechanismMotion.rider(age: 2, impulse: 6, rising: true, tumbles: true, reducedMotion: true), .rest)
    }
}
