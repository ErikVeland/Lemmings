import Foundation
import Testing
@testable import NxlvKit

struct Lemmings2ActorPoseTests {
    private func pose(_ state: Lemmings2Runtime.State, age: Int = 0, frame: Int = 0,
                      direction: Int = 1, runner: Bool = false, tribe: Int = 0,
                      count: Int = 0) -> Lemmings2ActorPose? {
        var lem = Lemmings2Runtime.Lemming(id: 1, x: 80, y: 40)
        lem.state = state
        lem.age = age
        lem.pose = frame
        lem.direction = direction
        lem.runner = runner
        return Lemmings2ActorPose.select(lem, tribe: tribe) { _ in count }
    }

    @Test func shimmyUsesTheFullSwingAfterTheJump() {
        #expect((0...7).map { pose(.shimmyJump, age: $0)?.phase } == [0, 1, 2, 2, 3, 3, 4, 4])
        #expect((0...10).map { pose(.shimmyJump, age: $0, runner: true)?.phase } == [0, 0, 1, 1, 2, 2, 2, 3, 3, 3, 4])
        for age in 5...24 {
            let right = pose(.shimming, age: age, count: 50)
            let left = pose(.shimming, age: age, direction: -1, count: 50)
            #expect(right?.name == "LM2C")
            #expect(right?.phase == age)
            #expect(left?.phase == age + 25)
            #expect(right?.offsetX == -7)
            #expect(left?.offsetX == -8)
        }
    }

    @Test func spatialActorPhaseDoesNotIncludeSpriteStripDirection() {
        let left = pose(.shimming, age: 9, direction: -1, count: 50)
        let right = pose(.shimming, age: 9, direction: 1, count: 50)
        #expect(left?.phase == 34)
        #expect(right?.phase == 9)
        #expect(left?.motionPhase == right?.motionPhase)
        #expect(left?.motionPhase == 9)
        #expect(pose(.arching, frame: 6, direction: -1, count: 71)?.motionPhase == 6)
        #expect(pose(.arching, frame: 6, direction: 1, count: 71)?.motionPhase == 6)
        #expect(pose(.blocking, age: 19, direction: -1, count: 16)?.motionPhase == 3)
        #expect(pose(.blocking, age: 19, direction: 1, count: 16)?.motionPhase == 3)
    }

    @Test func flightAndWaterKeepTheirHoldFrames() {
        #expect(pose(.jumping, age: 12, direction: -1, count: 10)?.phase == 9)
        #expect(pose(.diving, age: 18)?.phase == 8)
        #expect(pose(.floating, age: 16)?.phase == 5)
        #expect(pose(.carpetFlying, age: 28)?.phase == 16)
        #expect(pose(.ballooning, age: 17)?.phase == 9)
        #expect(pose(.kayaking, age: 40)?.phase == 24)
        #expect(pose(.kayakPacking, age: 3)?.phase == 20)
        #expect(pose(.swimming, age: 31, direction: -1, count: 32)?.phase == 31)
        #expect(pose(.leavingWater, age: 4)?.offsetY == -4)
        #expect(pose(.hangGliding, direction: -1, count: 2)?.phase == 1)
    }

    @Test func archerUsesTwoPreparationSequencesAndOneSetOfAimingFrames() {
        for frame in 0..<16 {
            let left = pose(.arching, age: frame, frame: frame, direction: -1, count: 71)
            #expect(left?.phase == frame + 16)
            #expect(left?.offsetX == -11)
        }
        for frame in 32...70 {
            let left = pose(.arching, age: 17, frame: frame, direction: -1, count: 71)
            #expect(left?.phase == frame)
            #expect(left?.offsetX == -8)
        }
    }

    @Test func constructionAndTribeAnchorsFollowTheNativeAnimation() {
        #expect(pose(.platforming, age: 37, direction: -1, count: 76)?.phase == 75)
        #expect(pose(.stacking, age: 11)?.offsetY == -9)
        #expect(pose(.stomping, age: 3)?.offsetY == -12)
        let piper = pose(.attracting, age: 33, tribe: 5, count: 16)
        #expect(piper?.name == "LM64")
        #expect(piper?.phase == 1)
        #expect(piper?.offsetY == -13)
        #expect(pose(.exiting, tribe: 9)?.name == "LM58")
        #expect(pose(.exiting, tribe: 12) == nil)
    }

    @Test func missingArtAllowsReplacementSkinsAndHiddenActorsStayHidden() {
        let walker = pose(.walking, direction: -1, count: 16)
        #expect(walker?.name == "WALKER")
        #expect(walker?.phase == Lemmings2Walker.phase(x: 80, direction: -1))
        #expect(walker?.mirrored == false)
        let fallback = pose(.walking, age: 9, direction: -1)
        #expect(fallback?.name == "LM5C")
        #expect(fallback?.phase == 7)
        #expect(fallback?.mirrored == true)
        #expect(pose(.attracting, age: 20, count: 0) != nil)
        #expect(pose(.cannonLoading, frame: 44) == nil)
        #expect(pose(.exploding, age: 15)?.phase == 15)
        #expect(pose(.exploding, age: 16) == nil)
        #expect(pose(.trapped) == nil)
    }
}
