import LemmingsDiorama
import XCTest

final class DioramaHazardMotionTests: XCTestCase {
    func testWaterRippleStaysCloseToTheSurfaceAndReturnsOnSeek() {
        let samples = (0..<80).map { DioramaHazardMotion.water(time: Float($0) / 23, phase: 0.7) }
        XCTAssertTrue(samples.allSatisfy { abs($0.lift) <= 0.29 && abs($0.offsetDepth) <= 0.7 })
        XCTAssertNotEqual(samples[3], samples[14])
        XCTAssertEqual(samples[3], DioramaHazardMotion.water(time: 3.0 / 23, phase: 0.7))
    }

    func testFireKeepsItsShapeWithReducedMotion() {
        let active = DioramaHazardMotion.flame(time: 0.2, phase: 1, reducedMotion: false)
        let steady = DioramaHazardMotion.flame(time: 0.2, phase: 1, reducedMotion: true)
        XCTAssertNotEqual(active, steady)
        XCTAssertEqual(steady, DioramaHazardMotion.flame(time: 1.4, phase: 3, reducedMotion: true))
        XCTAssertGreaterThan(steady.height, 0.65)
    }

    func testImpactStartsOnContactAndAHighFallThrowsWaterHigher() throws {
        let kind = DioramaHazardMotion.Impact.waterEntry
        XCTAssertNil(DioramaHazardMotion.burst(kind, age: -0.01, fallDistance: 50, reducedMotion: false))
        XCTAssertNotNil(DioramaHazardMotion.burst(kind, age: 0, fallDistance: 50, reducedMotion: false))
        XCTAssertNil(DioramaHazardMotion.burst(kind, age: kind.duration, fallDistance: 50, reducedMotion: false))
        let low = try XCTUnwrap(DioramaHazardMotion.burst(kind, age: 0.20, fallDistance: 0, reducedMotion: false))
        let high = try XCTUnwrap(DioramaHazardMotion.burst(kind, age: 0.20, fallDistance: 50, reducedMotion: false))
        XCTAssertGreaterThan(high.height, low.height * 1.5)
        XCTAssertGreaterThan(high.radius, low.radius)
        XCTAssertLessThan(high.height, 10)
    }

    func testReduceMotionKeepsAStationaryWaterMarkAndClearsExtraBodyMotion() throws {
        let early = try XCTUnwrap(DioramaHazardMotion.burst(.waterExit, age: 0.01, fallDistance: 32, reducedMotion: true))
        let later = try XCTUnwrap(DioramaHazardMotion.burst(.waterExit, age: 0.25, fallDistance: 32, reducedMotion: true))
        XCTAssertEqual(early.height, 0)
        XCTAssertEqual(early.radius, later.radius)
        XCTAssertGreaterThan(early.opacity, later.opacity)
        let pose = DioramaHazardMotion.reaction(.waterEntry, age: 0, fallDistance: 32, reducedMotion: false)
        XCTAssertLessThan(pose.lift, 0)
        XCTAssertEqual(DioramaHazardMotion.reaction(.waterEntry, age: 0, fallDistance: 32, reducedMotion: true), .rest)
    }
}
