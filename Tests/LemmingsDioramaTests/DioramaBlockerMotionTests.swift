import LemmingsDiorama
import XCTest

final class DioramaBlockerMotionTests: XCTestCase {
    func testReadyPalmsAndIndependentSignals() {
        let idle = DioramaBlockerMotion.post(frame: 0, nearTurn: nil, farTurn: nil, reducedMotion: false)
        let near = DioramaBlockerMotion.post(frame: 0, nearTurn: 0, farTurn: nil, reducedMotion: false)
        let both = DioramaBlockerMotion.post(frame: 0, nearTurn: 0, farTurn: 0, reducedMotion: false)
        XCTAssertGreaterThan(idle.nearGrip.z, 2)
        XCTAssertLessThan(idle.farGrip.z, -2)
        XCTAssertGreaterThan(near.nearGrip.y - idle.nearGrip.y, 0.5)
        XCTAssertEqual(near.farGrip, idle.farGrip)
        XCTAssertGreaterThan(both.farGrip.y - idle.farGrip.y, 0.5)
        XCTAssertEqual(both.nearGrip, near.nearGrip)
        XCTAssertEqual(both.look, 0)
    }

    func testIdleHasContinuousAlternatingHandAnimationAndFrontalHeading() {
        let a = DioramaBlockerMotion.post(frame: 4, nearTurn: nil, farTurn: nil, reducedMotion: false)
        let b = DioramaBlockerMotion.post(frame: 12, nearTurn: nil, farTurn: nil, reducedMotion: false)
        XCTAssertGreaterThan(a.nearGrip.y, b.nearGrip.y)
        XCTAssertLessThan(a.farGrip.y, b.farGrip.y)
        XCTAssertGreaterThan(a.look, b.look)
        XCTAssertEqual(DioramaBlockerMotion.heading, -.pi / 2)
        let seam = DioramaBlockerMotion.post(frame: -0.5, nearTurn: nil, farTurn: nil, reducedMotion: false)
        let loop = DioramaBlockerMotion.post(frame: 15.5, nearTurn: nil, farTurn: nil, reducedMotion: false)
        XCTAssertEqual(seam.nearGrip.y, loop.nearGrip.y, accuracy: 0.001)
        XCTAssertEqual(seam.farGrip.y, loop.farGrip.y, accuracy: 0.001)
    }

    func testReboundGivesAirMoreRoomAndBracesGroundedBoots() {
        let contact = DioramaBlockerMotion.turn(age: 0, duration: 5, airborne: false, reducedMotion: false)
        let ground = DioramaBlockerMotion.turn(age: 2.5, duration: 5, airborne: false, reducedMotion: false)
        let air = DioramaBlockerMotion.turn(age: 2.5, duration: 5, airborne: true, reducedMotion: false)
        XCTAssertEqual(contact.plant, 1)
        XCTAssertLessThan(contact.rise, 0)
        XCTAssertLessThan(ground.rise, 0.11)
        XCTAssertGreaterThan(air.rise, 0.25)
        XCTAssertGreaterThan(air.depth, ground.depth * 3)
        XCTAssertGreaterThan(air.armSweep, ground.armSweep)
        XCTAssertEqual(air.plant, 0)
        XCTAssertEqual(DioramaBlockerMotion.turn(age: 5, duration: 5, airborne: false, reducedMotion: false), .rest)
    }

    func testReducedMotionRetainsTheReadyPoseAndOmitsTheRebound() {
        let still = DioramaBlockerMotion.post(frame: 0, nearTurn: nil, farTurn: nil, reducedMotion: true)
        let contact = DioramaBlockerMotion.post(frame: 7, nearTurn: 0, farTurn: 3, reducedMotion: true)
        XCTAssertEqual(still, contact)
        XCTAssertGreaterThan(still.nearGrip.z - still.farGrip.z, 4)
        XCTAssertEqual(DioramaBlockerMotion.turn(age: 0, duration: 5, airborne: false, reducedMotion: true).plant, 1)
        XCTAssertEqual(DioramaBlockerMotion.turn(age: 2.5, duration: 5, airborne: true, reducedMotion: true), .rest)
    }
}
