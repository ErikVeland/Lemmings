import XCTest
import simd
@testable import LemmingsDiorama

final class DioramaPuppetPhysicsTests: XCTestCase {
    func testStanceBootStaysPlantedWhileBodyTravels() {
        let first = DioramaPuppetGait.feet(distance: 0)
        let next = DioramaPuppetGait.feet(distance: 0.7)

        XCTAssertEqual(first.near.offset, next.near.offset + 0.7, accuracy: 0.0001)
        XCTAssertEqual(first.near.lift, 0)
        XCTAssertGreaterThan(next.far.lift, first.far.lift)
    }

    func testMacWalkHasEightFramesAndTwoDistinctContacts() {
        XCTAssertEqual(DioramaPuppetGait.cycle, 8)
        let crossing = DioramaPuppetGait.motion(distance: DioramaPuppetGait.distance(forFrame: 0))
        let kick = DioramaPuppetGait.motion(distance: DioramaPuppetGait.distance(forFrame: 1))
        let contact = DioramaPuppetGait.motion(distance: DioramaPuppetGait.distance(forFrame: 2))
        let otherContact = DioramaPuppetGait.motion(distance: DioramaPuppetGait.distance(forFrame: 6))

        XCTAssertGreaterThan(kick.hair, crossing.hair)
        XCTAssertGreaterThan(kick.feet.near.lift, contact.feet.near.lift)
        XCTAssertEqual(contact.feet.near.lift, 0)
        XCTAssertEqual(otherContact.feet.far.lift, 0)
        XCTAssertEqual(contact.feet.near.offset, otherContact.feet.far.offset, accuracy: 0.0001)
    }

    func testMacWorkAndFallUseTheirOwnFrames() {
        let reaching = DioramaPuppetAction.digging.pose(at: 2)
        let scooping = DioramaPuppetAction.digging.pose(at: 6)
        let otherHand = DioramaPuppetAction.digging.pose(at: 10)
        XCTAssertGreaterThan(reaching.nearArm, reaching.farArm)
        XCTAssertLessThan(scooping.height, reaching.height)
        XCTAssertLessThan(otherHand.nearArm, otherHand.farArm)
        XCTAssertNotEqual(DioramaPuppetAction.falling.pose(at: 0).flare,
                          DioramaPuppetAction.falling.pose(at: 1).flare)
    }

    func testWoodlandToolsFollowMacintoshWorkBeats() {
        let builder = DioramaPuppetAction.building
        XCTAssertEqual(builder.tool(at: 8)?.kind, .brick)
        XCTAssertNil(builder.tool(at: 9))
        XCTAssertEqual(builder.tool(at: 16)?.kind, .brick)

        let miner = DioramaPuppetAction.mining
        XCTAssertEqual(miner.tool(at: 1)?.kind, .pick)
        XCTAssertLessThan(miner.tool(at: 1)!.pitch, miner.tool(at: 23)!.pitch)

        let digger = DioramaPuppetAction.digging
        XCTAssertEqual(digger.tool(at: 0)?.kind, .trowel)
        XCTAssertGreaterThan(digger.tool(at: 6)!.pitch, digger.tool(at: 8)!.pitch)
        XCTAssertNil(DioramaPuppetAction.climbing.tool(at: 2))
    }

    func testCanopyOpensDuringTheOpeningFrames() {
        let opening = DioramaPuppetAction.umbrellaopening
        XCTAssertEqual(opening.tool(at: 0)?.kind, .canopy)
        XCTAssertLessThan(opening.tool(at: 0)!.deployment, opening.tool(at: 3)!.deployment)
        XCTAssertEqual(DioramaPuppetAction.floating.tool(at: 0)?.deployment, 1)
    }

    func testArmCanReachTheGripOnEitherSide() {
        for side: Float in [-1, 1] {
            let target: SIMD3<Float> = [0.82, -0.62, side * 0.57]
            let reach = DioramaPuppetReach(toward: target)
            let elbow = simd_quatf(angle: reach.bend, axis: [0, 0, 1])
            let shoulder = simd_quatf(angle: reach.swing, axis: [0, 0, 1])
                * simd_quatf(angle: reach.flare, axis: [1, 0, 0])
            let grip = shoulder.act([0, -DioramaPuppetReach.upperArm, 0]
                + elbow.act([0, -DioramaPuppetReach.forearm, 0]))
            XCTAssertLessThan(simd_length(grip - target), 0.001)
        }
    }

    func testYarnSpringBouncesAndDifferentLocksSettleIndependently() {
        var yarn = DioramaYarnMotion()
        yarn.impulse([7, 2])
        yarn.advance(1 / 60, pitch: 0)
        XCTAssertGreaterThan(yarn.crest.x, 0)
        XCTAssertNotEqual(yarn.crest, yarn.nape)
        var overshot = false
        for _ in 0..<180 {
            yarn.advance(1 / 60, pitch: 0)
            overshot = overshot || yarn.crest.x < -0.01
        }
        XCTAssertTrue(overshot)
        XCTAssertEqual(yarn.crest.x, 0, accuracy: 0.003)
        XCTAssertEqual(yarn.nape.x, 0, accuracy: 0.003)
    }

    func testFootingTracksAStairAndDisappearsWhenDugOut() {
        var solid = Array(repeating: UInt8(0), count: 48)
        solid[4 * 8 + 2] = 1
        solid[3 * 8 + 3] = 1
        let floor = DioramaFooting(width: 8, height: 6, solid: solid)
        XCTAssertEqual(floor.surface(x: 2.4, near: -4), -4)
        XCTAssertEqual(floor.surface(x: 3.4, near: -4), -3)
        XCTAssertNil(floor.surface(x: 4.4, near: -4))
        solid[3 * 8 + 3] = 0
        XCTAssertNil(DioramaFooting(width: 8, height: 6, solid: solid).surface(x: 3.4, near: -4))
    }

    func testClothTrailsAnImpulseAndSettlesWithPinnedShoulders() {
        var cloth = DioramaCloth()
        cloth.impulse([-10, 6])
        XCTAssertEqual(cloth.displacement, .zero)
        cloth.advance(1 / 60, load: .zero)
        XCTAssertLessThan(cloth.displacement.x, 0)
        XCTAssertGreaterThan(cloth.displacement.y, 0)
        XCTAssertEqual(cloth.offset(at: [0, 2.7, 0]), .zero)
        XCTAssertLessThan(cloth.offset(at: [0, 0, 1]).x, -0.05)
        for _ in 0..<120 { cloth.advance(1 / 60, load: .zero) }
        XCTAssertEqual(cloth.displacement.x, 0, accuracy: 0.002)
        XCTAssertEqual(cloth.displacement.y, 0, accuracy: 0.002)
    }
}
