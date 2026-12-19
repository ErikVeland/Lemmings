import LemmingsDiorama
import XCTest

final class DioramaChargeMotionTests: XCTestCase {
    func testAirborneLeadInCanTuckWhereGroundedLeadInKeepsItsStance() {
        let ground = DioramaChargeMotion.brace(.bomber, frame: 15, releaseFrame: 16,
                                               grounded: true, reducedMotion: false)
        let air = DioramaChargeMotion.brace(.bomber, frame: 15, releaseFrame: 16,
                                            grounded: false, reducedMotion: false)
        XCTAssertEqual(ground.tuck, 0)
        XCTAssertGreaterThan(air.tuck, 0.95)
        XCTAssertGreaterThan(air.rise, ground.rise)
        let reduced = DioramaChargeMotion.brace(.bomber, frame: 15, releaseFrame: 16,
                                                grounded: false, reducedMotion: true)
        XCTAssertLessThan(reduced.tuck, air.tuck)
        XCTAssertLessThan(abs(reduced.twist), abs(air.twist))
    }

    func testStonerSettlesUprightWhileBlastBomberHoldsTheCrouch() {
        let stone = DioramaChargeMotion.brace(.stoner, frame: 16, releaseFrame: 17,
                                              grounded: true, reducedMotion: false)
        let bomber = DioramaChargeMotion.brace(.blastBomber, frame: 9, releaseFrame: 10,
                                               grounded: true, reducedMotion: false)
        XCTAssertEqual(stone.lean, 0, accuracy: 0.001)
        XCTAssertGreaterThan(stone.rise, bomber.rise + 0.45)
        XCTAssertLessThan(stone.nearGrip.x, bomber.nearGrip.x)
        XCTAssertGreaterThan(bomber.stance, stone.stance)
    }

    func testBurstPopsAtTheNativeTickAndReducedMotionHoldsTheSilhouette() {
        func burst(_ age: Float, reduced: Bool = false) -> DioramaChargeMotion.Burst {
            DioramaChargeMotion.burst(age: age, duration: 16, petrifying: false, reducedMotion: reduced)
        }
        XCTAssertEqual(burst(-0.01).opacity, 0)
        XCTAssertGreaterThan(burst(0).opacity, 0.7)
        let pop = burst(3)
        let fade = burst(13)
        XCTAssertGreaterThan(pop.spread, burst(0).spread)
        XCTAssertGreaterThan(pop.height, fade.height)
        XCTAssertGreaterThan(fade.travel, pop.travel)
        XCTAssertEqual(burst(16).opacity, 0)
        let quiet = burst(0, reduced: true)
        XCTAssertEqual(quiet.spread, burst(9, reduced: true).spread)
        XCTAssertEqual(quiet.fleckOpacity, 0)
        XCTAssertGreaterThan(quiet.opacity, 0)
    }
}
