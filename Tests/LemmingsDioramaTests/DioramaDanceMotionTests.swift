import LemmingsDiorama
import XCTest

final class DioramaDanceMotionTests: XCTestCase {
    func testEachTribeAndRoleHasItsOwnSequence() {
        var sequences = Set<[SIMD3<Float>]>()
        for tribe in DioramaDanceMotion.Tribe.allCases {
            for role in [DioramaDanceMotion.Role.leader, .follower] {
                let points = (0..<16).flatMap { frame in
                    let pose = DioramaDanceMotion.sample(tribe: tribe, role: role, frame: Float(frame + 16), period: 16)
                    return [pose.nearGrip, pose.farGrip]
                }
                XCTAssertTrue(sequences.insert(points).inserted, "\(tribe) \(role)")
            }
        }
        XCTAssertEqual(sequences.count, 24)
    }

    func testDanceUsesTheFullNativePeriodAndKeepsOneBootPlanted() {
        for period in [8, 14, 16, 24, 32, 70] {
            for tribe in DioramaDanceMotion.Tribe.allCases {
                for role in [DioramaDanceMotion.Role.leader, .follower] {
                    for i in 0..<(period * 2) {
                        let time = Float(i) * 0.5 + Float(period)
                        let pose = DioramaDanceMotion.sample(tribe: tribe, role: role, frame: time, period: period)
                        let loop = DioramaDanceMotion.sample(tribe: tribe, role: role, frame: time + Float(period), period: period)
                        let hands = pose.nearGrip - loop.nearGrip
                        XCTAssertLessThan(abs(hands.x) + abs(hands.y) + abs(hands.z), 0.0001)
                        XCTAssertEqual(min(pose.nearFoot.lift, pose.farFoot.lift), 0)
                        XCTAssertLessThanOrEqual(max(pose.nearFoot.lift, pose.farFoot.lift), 0.86)
                        XCTAssertLessThanOrEqual(pose.rise, 0.34)
                        XCTAssertLessThanOrEqual(abs(pose.depth), 0.24)
                    }
                }
            }
        }
        let first = DioramaDanceMotion.sample(tribe: .classic, role: .follower, frame: 72, period: 70)
        let nextPhrase = DioramaDanceMotion.sample(tribe: .classic, role: .follower, frame: 86, period: 70)
        XCTAssertNotEqual(first.nearGrip, nextPhrase.nearGrip)
    }

    func testReducedMotionKeepsRolesReadableWithBothBootsDown() {
        let leader = DioramaDanceMotion.sample(tribe: .circus, role: .leader, frame: 9, period: 8, reducedMotion: true)
        let follower = DioramaDanceMotion.sample(tribe: .circus, role: .follower, frame: 19, period: 32, reducedMotion: true)
        XCTAssertNotEqual(leader.nearGrip, follower.nearGrip)
        for pose in [leader, follower] {
            XCTAssertEqual(pose.nearFoot.lift, 0)
            XCTAssertEqual(pose.farFoot.lift, 0)
            XCTAssertEqual(pose.depth, 0)
            XCTAssertEqual(pose.bank, 0)
        }
    }
}
