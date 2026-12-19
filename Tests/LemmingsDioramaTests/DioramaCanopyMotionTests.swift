import LemmingsDiorama
import XCTest

final class DioramaCanopyMotionTests: XCTestCase {
    func testDeploymentRespondsToTheActualOpeningTug() {
        let closed = air(0, descent: 0)
        let opening = air(2, descent: 3)
        let drifting = air(5, descent: 0)
        let tug = air(5, descent: -2)

        XCTAssertLessThan(closed.shape.spread, opening.shape.spread)
        XCTAssertLessThan(opening.shape.spread, drifting.shape.spread)
        XCTAssertGreaterThan(tug.shape.spread, drifting.shape.spread)
        XCTAssertGreaterThan(tug.rise, drifting.rise + 0.30)
        XCTAssertGreaterThan(air(40, descent: 1, opensAt: 1).shape.spread, 0.90)
    }

    func testDriftContinuesAcrossBothNativeFrameWraps() {
        for loop in [8...15, 9...17] {
            let frame = DioramaFlightMotion.loopFrame(from: loop.upperBound, to: loop.lowerBound, loop: loop, fraction: 1)
            let end = air(frame, descent: 2, loop: loop)
            let start = air(Float(loop.lowerBound), descent: 2, loop: loop)
            XCTAssertEqual(end.shape.spread, start.shape.spread, accuracy: 0.0001)
            XCTAssertEqual(end.rise, start.rise, accuracy: 0.0001)
            XCTAssertEqual(end.bank, start.bank, accuracy: 0.0001)
        }
    }

    func testTouchdownFoldsWithinTheContactTickAndKeepsCompressionTight() {
        let first = landing(0)
        let end = landing(1)

        XCTAssertGreaterThan(first.shape.spread, end.shape.spread)
        XCTAssertLessThan(end.shape.spread, 0.25)
        XCTAssertLessThan(end.nearGrip.y, first.nearGrip.y)
        XCTAssertEqual(first.bank, 0)
        XCTAssertGreaterThan(air(5, descent: -1).rise, abs(first.rise) * 2)
        XCTAssertGreaterThanOrEqual(first.rise, -0.25)
        XCTAssertEqual(end.rise, 0, accuracy: 0.0001)
        let early = DioramaCanopyMotion.sample(frame: 1, opensAt: 0, loop: 8...15, descent: 0,
                                             landingFraction: 0, reducedMotion: false)
        XCTAssertLessThan(early.shape.spread, first.shape.spread)
    }

    func testReduceMotionKeepsDeploymentAndTouchdownLegible() {
        let open = air(12, descent: -2, reducedMotion: true)
        let other = air(14, descent: 2, reducedMotion: true)
        XCTAssertEqual(open, other)
        XCTAssertEqual(open.rise, 0)
        XCTAssertEqual(open.bank, 0)
        XCTAssertEqual(open.shape.tilt, 0)
        XCTAssertLessThan(air(0, descent: 0, reducedMotion: true).shape.spread, open.shape.spread)
        XCTAssertEqual(landing(0, reducedMotion: true), landing(1, reducedMotion: true))
        XCTAssertLessThan(landing(0, reducedMotion: true).shape.spread, open.shape.spread)
    }

    func testTerrainFitBoundsTheWholeCanopyWithoutReshapingThePuppet() {
        let width = 24, height = 24
        var solid = [UInt8](repeating: 0, count: width * height)
        solid[7 * width + 10] = 1
        let footing = DioramaFooting(width: width, height: height, solid: solid)
        let pose = air(5, descent: -2)
        let grip = SIMD2<Float>(14, -11.6)
        let open = footing.headroom(x: grip.x, from: grip.y, radius: 1, limit: 12)
        let underLedge = footing.headroom(x: grip.x, from: grip.y, radius: pose.shape.reach, limit: 12)

        XCTAssertEqual(open, 12)
        XCTAssertEqual(underLedge, 3.6, accuracy: 0.0001)
        XCTAssertEqual(pose.shape.fitted(to: open), pose.shape)
        let fitted = pose.shape.fitted(to: underLedge)
        XCTAssertLessThan(fitted.spread, pose.shape.spread)
        XCTAssertLessThanOrEqual(fitted.height, underLedge)
        XCTAssertEqual(pose.shape.fitted(to: 0).height, 0)
    }

    private func air(_ frame: Float, descent: Float, opensAt: Int = 0, loop: ClosedRange<Int>? = nil,
                     reducedMotion: Bool = false) -> DioramaCanopyMotion {
        .sample(frame: frame, opensAt: opensAt, loop: loop, descent: descent,
                landingFraction: nil, reducedMotion: reducedMotion)
    }

    private func landing(_ fraction: Float, reducedMotion: Bool = false) -> DioramaCanopyMotion {
        .sample(frame: 13, opensAt: 0, loop: 8...15, descent: 0,
                landingFraction: fraction, reducedMotion: reducedMotion)
    }
}
