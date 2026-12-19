import LemmingsDiorama
import XCTest

final class DioramaVaultMotionTests: XCTestCase {
    func testShaftBowsBetweenItsEndpoints() {
        XCTAssertEqual(DioramaVaultMotion.shaftDepth(index: 0, count: 51, frame: 33), 0)
        XCTAssertEqual(DioramaVaultMotion.shaftDepth(index: 50, count: 51, frame: 33), 0)
        XCTAssertGreaterThan(DioramaVaultMotion.shaftDepth(index: 25, count: 51, frame: 33), 1)
        XCTAssertEqual(DioramaVaultMotion.shaftDepth(index: 25, count: 51, frame: 33, reducedMotion: true), 0)
    }

    func testRiderLoadsThenSwingsAndReleasesFromTheLastNativeFrame() {
        let load = DioramaVaultMotion.engaged(frame: 29)
        let swing = DioramaVaultMotion.engaged(frame: 54)
        XCTAssertGreaterThan(load.crouch, 0.30)
        XCTAssertGreaterThan(swing.tuck, 0.60)
        XCTAssertGreaterThan(abs(swing.tilt), 1.5)
        XCTAssertEqual(DioramaVaultMotion.release(after: 54, age: 0).tilt, swing.tilt, accuracy: 0.001)
        XCTAssertEqual(DioramaVaultMotion.release(after: 54, age: 8).tilt, 0, accuracy: 0.001)
        XCTAssertLessThan(abs(DioramaVaultMotion.engaged(frame: 54, reducedMotion: true).tilt), abs(swing.tilt))
    }

    func testMagnoBootsFollowFourSurfacesAndFourCornerFrames() {
        let diagonal: Float = 0.70710678
        let expected: [SIMD2<Float>] = [[0, 1], [1, 0], [0, -1], [-1, 0], [diagonal, diagonal],
                                       [diagonal, -diagonal], [-diagonal, -diagonal], [-diagonal, diagonal]]
        for (orientation, normal) in expected.enumerated() {
            let angle = DioramaMagnoMotion.angle(for: orientation)
            XCTAssertEqual(-sin(angle), normal.x, accuracy: 0.0001)
            XCTAssertEqual(cos(angle), normal.y, accuracy: 0.0001)
        }
        for frame in 0..<8 {
            let near = DioramaMagnoMotion.step(frame: frame, near: true)
            let far = DioramaMagnoMotion.step(frame: frame, near: false)
            XCTAssertTrue(near.lift == 0 || far.lift == 0)
            XCTAssertTrue(near.stride == 0 || far.stride == 0)
        }
        XCTAssertEqual(DioramaMagnoMotion.step(frame: 2, near: true, reducedMotion: true).lift, 0)
    }
}
