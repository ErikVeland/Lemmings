import LemmingsDiorama
import XCTest

final class DioramaFlightMotionTests: XCTestCase {
    func testGliderOpensAndBlendsThroughTheNativeLoop() {
        let loop = 9...17
        let middle = DioramaFlightMotion.loopFrame(from: 17, to: 9, loop: loop, fraction: 0.5)
        XCTAssertEqual(middle, 17.5)
        let committed = DioramaFlightMotion.loopFrame(from: 17, to: 9, loop: loop, fraction: 1)
        func sample(_ frame: Float, reduced: Bool = false) -> DioramaFlightMotion {
            .sample(frame: frame, deploymentTicks: 8, velocity: [1, 1], flying: true,
                    reducedMotion: reduced, pulseOrigin: loop.lowerBound, pulsePeriod: loop.count)
        }
        XCTAssertEqual(sample(0).deployment, 0)
        XCTAssertEqual(sample(8).deployment, 1)
        XCTAssertEqual(sample(committed).pulse, sample(9).pulse, accuracy: 0.0001)
        XCTAssertGreaterThan(sample(middle).pulse, sample(17).pulse)
        XCTAssertEqual(sample(middle, reduced: true).pulse, 0)
        XCTAssertEqual(DioramaFlightMotion.loopFrame(from: 15, to: 9, loop: loop, fraction: 0), 9)
    }

    func testAirborneSweepIsWiderThanPreparationAndReduceMotion() {
        let velocity: SIMD2<Float> = [4, 6]
        let preparing = DioramaFlightMotion.sample(frame: 4, deploymentTicks: 8, velocity: velocity,
                                                  flying: false, reducedMotion: false)
        let flying = DioramaFlightMotion.sample(frame: 4, deploymentTicks: 8, velocity: velocity,
                                               flying: true, reducedMotion: false)
        let calmer = DioramaFlightMotion.sample(frame: 4, deploymentTicks: 8, velocity: velocity,
                                               flying: true, reducedMotion: true)
        XCTAssertEqual(preparing.deployment, 0.5)
        XCTAssertEqual(flying.deployment, calmer.deployment)
        XCTAssertEqual(flying.pitch, calmer.pitch)
        XCTAssertGreaterThan(flying.sweep - preparing.sweep, 0.7)
        XCTAssertGreaterThan(flying.bank, calmer.bank)
        XCTAssertEqual(calmer.sweep, preparing.sweep)
    }
}
