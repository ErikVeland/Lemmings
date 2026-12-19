import LemmingsDiorama
import XCTest

final class DioramaSkillPoseTests: XCTestCase {
    func testThrowDrawsBackBeforeItFollowsThrough() {
        for spear in [false, true] {
            for running in [false, true] {
                let release = running ? (spear ? 26 : 25) : 13
                let windUp = DioramaSkillPose.thrower(frame: release - 1, running: running, spear: spear,
                                                        held: true, reducedMotion: false)
                let cast = DioramaSkillPose.thrower(frame: release, running: running, spear: spear,
                                                      held: false, reducedMotion: false)
                let settled = DioramaSkillPose.thrower(frame: release + 12, running: running, spear: spear,
                                                         held: false, reducedMotion: false)
                XCTAssertLessThan(windUp.near.x, 0)
                XCTAssertGreaterThan(cast.near.x, 1.5)
                XCTAssertLessThan(settled.near.x, cast.near.x)
                XCTAssertEqual(settled.crouch, 0)
            }
        }
    }

    func testBowLetsGoImmediatelyAndItsSubframesStayBetweenPoses() {
        let ready = DioramaSkillPose.bow(draw: 1, elevation: .pi / 6, releaseFrame: nil, reducedMotion: false)
        let released = DioramaSkillPose.bow(draw: 1, elevation: .pi / 6, releaseFrame: 0, reducedMotion: false)
        let recovering = DioramaSkillPose.bow(draw: 1, elevation: .pi / 6, releaseFrame: 1, reducedMotion: false)
        XCTAssertEqual(ready.bowTension, 1)
        XCTAssertEqual(released.bowTension, 0)
        XCTAssertEqual(released.interpolated(to: recovering, fraction: -1), released)
        XCTAssertEqual(released.interpolated(to: recovering, fraction: 2), recovering)
        let midpoint = released.interpolated(to: recovering, fraction: 0.5)
        XCTAssertEqual(midpoint.bowTension, 0)
        XCTAssertLessThan(midpoint.crouch, released.crouch)
        XCTAssertGreaterThan(midpoint.crouch, recovering.crouch)
    }

    func testReduceMotionKeepsTheCastAndLowersCrouch() {
        let regular = DioramaSkillPose.rope(windUp: 1, castFrame: 0, reducedMotion: false)
        let reduced = DioramaSkillPose.rope(windUp: 1, castFrame: 0, reducedMotion: true)
        XCTAssertEqual(reduced.near, regular.near)
        XCTAssertEqual(reduced.far, regular.far)
        XCTAssertLessThan(reduced.crouch, regular.crouch)
    }

    func testHeavyEquipmentReactsToTheShotAndKeepsDistinctStances() {
        let ready = DioramaSkillPose.tool(.bazooka, frame: 9, streaming: false, shotAge: nil, reducedMotion: false)
        let released = DioramaSkillPose.tool(.bazooka, frame: 10, streaming: false, shotAge: 0, reducedMotion: false)
        let recovered = DioramaSkillPose.tool(.bazooka, frame: 16, streaming: false, shotAge: 6, reducedMotion: false)
        let reduced = DioramaSkillPose.tool(.bazooka, frame: 10, streaming: false, shotAge: 0, reducedMotion: true)
        let mortar = DioramaSkillPose.tool(.mortar, frame: 12, streaming: false, shotAge: 0, reducedMotion: false)
        XCTAssertGreaterThan(released.lean, ready.lean)
        XCTAssertGreaterThan(released.crouch, recovered.crouch)
        XCTAssertLessThan(reduced.crouch, released.crouch)
        XCTAssertLessThan(mortar.near.y, released.near.y)
        XCTAssertGreaterThan(mortar.toolPitch, released.toolPitch)
    }

    func testPourMaintainsTheTiltThroughTheNativeHoldAndPacksAtTheEnd() {
        let lifting = DioramaSkillPose.tool(.sand, frame: 1, streaming: false, shotAge: nil, reducedMotion: false)
        let held = DioramaSkillPose.tool(.sand, frame: 4, streaming: true, shotAge: nil, reducedMotion: false)
        let packed = DioramaSkillPose.tool(.sand, frame: 10, streaming: false, shotAge: nil, reducedMotion: false)
        let laser = DioramaSkillPose.tool(.laser, frame: 19, streaming: true, shotAge: nil, reducedMotion: true)
        let flame = DioramaSkillPose.tool(.flame, frame: 4, streaming: true, shotAge: nil, reducedMotion: true)
        XCTAssertGreaterThan(held.near.y, lifting.near.y)
        XCTAssertLessThan(packed.near.y, held.near.y)
        XCTAssertGreaterThan(laser.toolPitch, flame.toolPitch)
        XCTAssertEqual(laser.twist, 0)
        XCTAssertEqual(flame.twist, 0)
    }
}
