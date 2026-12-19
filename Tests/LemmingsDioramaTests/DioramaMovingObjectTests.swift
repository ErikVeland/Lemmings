import LemmingsDiorama
import XCTest

final class DioramaMovingObjectTests: XCTestCase {
    func testTrackUsesOnlyAdjacentSamplesAndTurnsAcrossTheShortArc() {
        var track = DioramaMotionTrack()
        track.update(tick: 10, point: [20, 8], angle: .pi - 0.1, playing: true)
        XCTAssertEqual(track.sample(at: 0).point, [20, 8])
        track.update(tick: 11, point: [24, 10], angle: -.pi + 0.1, playing: true)
        XCTAssertEqual(track.sample(at: 0.5).point, [22, 9])
        XCTAssertEqual(cos(track.sample(at: 0.5).angle), -1, accuracy: 0.001)
        track.update(tick: 11, point: [24, 10], angle: -.pi + 0.1, playing: true)
        XCTAssertEqual(track.sample(at: 0.5).point, [22, 9], "Refreshing the same tick preserves its blend.")
        track.update(tick: 13, point: [26, 12], angle: 1, playing: true)
        XCTAssertEqual(track.sample(at: 0).point, [26, 12])
    }

    func testPauseAndNativePointerInputSetTheExactPosition() {
        var track = DioramaMotionTrack()
        track.update(tick: 9, point: [2, 6], angle: 0, playing: true)
        track.update(tick: 10, point: [4, 8], angle: 0, playing: true)
        track.update(tick: 10, point: [4, 8], angle: 0, playing: false)
        XCTAssertEqual(track.sample(at: 0).point, [4, 8])
        track.update(tick: 10, point: [5, 8], angle: 0, playing: false)
        XCTAssertEqual(track.sample(at: 0).point, [5, 8])
        track.update(tick: 8, point: [2, 5], angle: 0, playing: false)
        XCTAssertEqual(track.sample(at: 0).point, [2, 5])
    }

    func testRailRecoilStartsOnLaunchFrameAndSettlesWithinTheMechanism() {
        XCTAssertEqual(DioramaMachineMotion.recoil(frame: 4, fraction: 1), 0)
        let launch = DioramaMachineMotion.recoil(frame: 5, fraction: 0)
        XCTAssertGreaterThan(launch, 1)
        XCTAssertLessThanOrEqual(launch, 2)
        XCTAssertLessThan(abs(DioramaMachineMotion.recoil(frame: 7, fraction: 0)), launch)
        XCTAssertEqual(DioramaMachineMotion.recoil(frame: 10, fraction: 0), 0)
        XCTAssertEqual(DioramaMachineMotion.recoil(frame: 5, fraction: 0, reducedMotion: true), 0)
    }
}
