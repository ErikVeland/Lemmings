import LemmingsDiorama
import XCTest

final class DioramaLaserMotionTests: XCTestCase {
    func testBeamCrossesAPageAtTheRealDiagonal() throws {
        let first = try XCTUnwrap(DioramaLaserMotion.clip(from: [330, -110], to: [389, -51], width: 352, height: 176))
        XCTAssertEqual(first.start, [330, -110])
        XCTAssertEqual(first.end.x, 352, accuracy: 0.0001)
        XCTAssertEqual(first.end.y, -88, accuracy: 0.0001)
        XCTAssertFalse(first.reachesTarget)

        let other = try XCTUnwrap(DioramaLaserMotion.clip(from: [-12, -101], to: [47, -42], width: 352, height: 176))
        XCTAssertEqual(other.start.x, 0, accuracy: 0.0001)
        XCTAssertEqual(other.start.y, -89, accuracy: 0.0001)
        XCTAssertEqual(other.end, [47, -42])
        XCTAssertTrue(other.reachesTarget)
    }

    func testBeamRejectsAnEmptyCornerAndKeepsAnImmediateHit() throws {
        XCTAssertNil(DioramaLaserMotion.clip(from: [-8, -1], to: [2, 9], width: 352, height: 176))
        let hit = try XCTUnwrap(DioramaLaserMotion.clip(from: [18, -43], to: [18, -43], width: 352, height: 176))
        XCTAssertEqual(hit.start, hit.end)
        XCTAssertTrue(hit.reachesTarget)
    }

    func testReduceMotionKeepsAStableBeamWidth() {
        let still = DioramaLaserMotion.width(frame: 5, fraction: 0, blocked: false, reducedMotion: true)
        let later = DioramaLaserMotion.width(frame: 6, fraction: 0.7, blocked: false, reducedMotion: true)
        let animated = DioramaLaserMotion.width(frame: 5, fraction: 0, blocked: false, reducedMotion: false)
        let blocked = DioramaLaserMotion.width(frame: 5, fraction: 0, blocked: true, reducedMotion: true)
        XCTAssertEqual(still, later)
        XCTAssertNotEqual(still, animated)
        XCTAssertLessThan(blocked, still)
    }
}
