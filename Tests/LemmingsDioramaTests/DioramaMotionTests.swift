import LemmingsDiorama
import XCTest

final class DioramaMotionTests: XCTestCase {
    func testBlendTracksTheSpeedAndNeverAdvancesPastTheCommittedTick() {
        XCTAssertEqual(DioramaTickMotion.fraction(seconds: 1.0 / 34, ticksPerSecond: 17, speed: 1), 0.5)
        XCTAssertEqual(DioramaTickMotion.fraction(seconds: 1.0 / 34, ticksPerSecond: 17, speed: 2), 1)
        XCTAssertEqual(DioramaTickMotion.fraction(seconds: 0.5, ticksPerSecond: 23, speed: 5), 1)
        XCTAssertEqual(DioramaTickMotion.fraction(seconds: -1, ticksPerSecond: 17.5, speed: 1), 0)
    }

    func testOnlyConsecutiveContinuousSamplesCanBlend() {
        let origin = SIMD2<Float>(2, 3)
        let nearby = SIMD2<Float>(3, 3)
        XCTAssertTrue(DioramaTickMotion.canBlend(fromTick: 11, toTick: 12, from: origin, to: nearby))
        XCTAssertFalse(DioramaTickMotion.canBlend(fromTick: 11, toTick: 11, from: origin, to: nearby))
        XCTAssertFalse(DioramaTickMotion.canBlend(fromTick: 11, toTick: 13, from: origin, to: nearby))
        XCTAssertFalse(DioramaTickMotion.canBlend(fromTick: 11, toTick: 10, from: origin, to: nearby))
        XCTAssertFalse(DioramaTickMotion.canBlend(fromTick: 11, toTick: 12, from: origin, to: nearby, isWarp: true))
        XCTAssertFalse(DioramaTickMotion.canBlend(fromTick: 11, toTick: 12, from: origin, to: [11, 12]))
    }

    func testWrappedFramesReachTheNextKeyWithoutReplayingADiscardedSequence() {
        XCTAssertEqual(DioramaTickMotion.frame(from: 15, to: 0, cycle: 16, fraction: 0.5), -0.5)
        XCTAssertEqual(DioramaTickMotion.frame(from: 15, to: 0, cycle: 16, fraction: 1), 0)
        XCTAssertEqual(DioramaTickMotion.frame(from: 19, to: 20, cycle: nil, fraction: 0.5), 19.5)
        XCTAssertEqual(DioramaTickMotion.frame(from: 15, to: 4, cycle: nil, fraction: 0.5), 4)
        XCTAssertEqual(DioramaTickMotion.frame(from: 19, to: 20, cycle: nil, fraction: 1.4), 20)
    }

    func testExitArcScalesToTheNativeDuration() {
        let short = DioramaExitPassage.presentationFrame(nativeFrame: 3.5, duration: 8)
        let long = DioramaExitPassage.presentationFrame(nativeFrame: 15.5, duration: 32)
        XCTAssertEqual(short, long, accuracy: 0.001)
        let halfway = DioramaExitPassage.sample(frame: long, facing: 1, lateral: 2)
        XCTAssertGreaterThan(halfway.offset.y, 2.5)
        XCTAssertGreaterThan(halfway.opacity, 0)
        let finished = DioramaExitPassage.presentationFrame(nativeFrame: 31, duration: 32)
        XCTAssertEqual(DioramaExitPassage.sample(frame: finished, facing: 1, lateral: 2).opacity, 0)
    }

    func testTrapSettlesAtTheEndOfItsOwnCycle() {
        XCTAssertEqual(DioramaGadgetMotion.strikeTravel(progress: 0), 1)
        XCTAssertEqual(DioramaGadgetMotion.strikeTravel(progress: 1), 0.18, accuracy: 0.001)
        XCTAssertEqual(DioramaGadgetMotion.strikeTravel(progress: 0.2, reducedMotion: true),
                       DioramaGadgetMotion.strikeTravel(progress: 0.8, reducedMotion: true))
    }

    func testGadgetMotionLeavesRoomAtTheFirstOpenFrameAndSealsTheButton() {
        for frame in 0...12 {
            let progress = Float(frame) / 12
            XCTAssertLessThanOrEqual(abs(cos(DioramaGadgetMotion.shutterAngle(progress: progress))), 0.19)
            XCTAssertGreaterThanOrEqual(DioramaGadgetMotion.buttonDepth(progress: progress), 0.74)
        }
        XCTAssertEqual(DioramaGadgetMotion.shutterAngle(progress: 0, reducedMotion: true), .pi / 2)
        XCTAssertEqual(DioramaGadgetMotion.buttonDepth(progress: 1), 1, accuracy: 0.001)
        XCTAssertEqual(DioramaGadgetMotion.wrenchTurn(frame: 2), 0.42, accuracy: 0.001)
        XCTAssertEqual(DioramaGadgetMotion.wrenchTurn(frame: 2, reducedMotion: true), 0)
    }

    func testReducedMotionKeepsExitTimingAndRemovesTheHop() {
        let full = DioramaExitPassage.sample(frame: 3.5, facing: 1, lateral: 2)
        let reduced = DioramaExitPassage.sample(frame: 3.5, facing: 1, lateral: 2, reducedMotion: true)
        XCTAssertEqual(reduced.offset, .zero)
        XCTAssertEqual(reduced.yaw, 0)
        XCTAssertEqual(reduced.opacity, full.opacity)
    }

    func testHatchStartsAtTheNativeTickAndSettlesFromAnOverrun() {
        let opening = 35..<41
        XCTAssertEqual(DioramaLandmarkMotion.hatchProgress(frame: 34.99, opening: opening), 0)
        XCTAssertEqual(DioramaLandmarkMotion.hatchProgress(frame: 35, opening: opening), 0)
        XCTAssertGreaterThan(DioramaLandmarkMotion.hatchProgress(frame: 40, opening: opening), 1)
        XCTAssertEqual(DioramaLandmarkMotion.hatchProgress(frame: 41, opening: opening), 1, accuracy: 0.001)
        XCTAssertEqual(DioramaLandmarkMotion.hatchProgress(frame: 35, opening: opening, reducedMotion: true), 1)
    }

    func testBodyAccentAddsLocalDepthAndKeepsContactPosesAnchored() {
        let walk = DioramaPuppetAccent.sample(.gait, phase: .pi / 2, rise: 0.5, landing: 0)
        let air = DioramaPuppetAccent.sample(.air, phase: .pi / 2, rise: 0.5, landing: 0)
        XCTAssertGreaterThan(walk.depth, 0)
        XCTAssertGreaterThan(air.depth, walk.depth)
        let work = DioramaPuppetAccent.sample(.contact, phase: .pi / 2, rise: 0.5, landing: 0)
        XCTAssertEqual(work, .rest)
        XCTAssertEqual(DioramaPuppetAccent.sample(.air, phase: .pi / 2, rise: 0.5, landing: 0, reducedMotion: true), .rest)
    }

    func testSequelActionsKeepDistinctSilhouettesWithoutBorrowingTheWrongTool() throws {
        XCTAssertEqual(DioramaPuppetAction.resolve("flyingIcarus"), .soaring)
        XCTAssertEqual(DioramaPuppetAction.resolve("cannonLoading"), .bracing)
        XCTAssertEqual(DioramaPuppetAction.resolve("firingMortar"), .operating)
        XCTAssertEqual(DioramaPuppetAction.resolve("scooping"), .cutting)
        XCTAssertEqual(DioramaPuppetAction.resolve("stoneFinish"), .splatting)
        XCTAssertNil(try XCTUnwrap(DioramaPuppetAction.resolve("fencing")).tool(at: 2))
        XCTAssertNil(try XCTUnwrap(DioramaPuppetAction.resolve("platforming")).tool(at: 2))
    }
}
