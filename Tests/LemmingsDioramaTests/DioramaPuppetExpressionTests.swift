import XCTest
@testable import LemmingsDiorama

final class DioramaPuppetExpressionTests: XCTestCase {
    func testCrowdPersonalityIsStableAndKeepsAlarmReadable() {
        let ids = 0..<10
        let crowd = ids.map { DioramaPuppetPersonality(id: $0) }
        XCTAssertEqual(crowd, ids.map { DioramaPuppetPersonality(id: $0) })
        XCTAssertGreaterThan(Set(crowd.map(\.bounce)).count, 8)
        XCTAssertGreaterThan(Set(crowd.map(\.yarnResponse)).count, 8)
        let resting = ids.map { DioramaPuppetExpression.sample(id: $0, time: 1, mood: .curious, fear: 0, animated: false) }
        XCTAssertGreaterThan(Set(resting.map(\.brow.height)).count, 8)
        XCTAssertGreaterThan(Set(resting.map(\.mouth)).count, 1)
        for id in ids {
            let alarm = DioramaPuppetExpression.sample(id: id, time: 1, mood: .worried, fear: 1, animated: false)
            XCTAssertEqual(alarm.pupil, 1)
            XCTAssertEqual(alarm.mouth, .gasp)
        }
    }

    func testPupilsFillTheWholeEyeAtFullAlarm() {
        let calm = DioramaPuppetExpression.sample(id: 2, time: 0, mood: .curious, fear: 0, animated: false)
        let uneasy = DioramaPuppetExpression.sample(id: 2, time: 0, mood: .curious, fear: 0.65, animated: false)
        let scared = DioramaPuppetExpression.sample(id: 2, time: 0, mood: .curious, fear: 1, animated: false)
        XCTAssertLessThan(calm.pupil, uneasy.pupil)
        XCTAssertLessThan(uneasy.pupil, scared.pupil)
        XCTAssertEqual(scared.pupil, 1)
        XCTAssertEqual(scared.gaze, .zero)
        XCTAssertGreaterThan(scared.openness, calm.openness)
        XCTAssertEqual(scared.mouth, .gasp)
    }

    func testGazeAndBlinksAreStableAndIndividual() {
        let samples = (0..<300).map { Float($0) / 60 }
        func looks(for id: Int) -> [DioramaPuppetExpression] {
            samples.map { .sample(id: id, time: $0, mood: .curious, fear: 0, animated: true) }
        }
        let first = looks(for: 1)
        XCTAssertEqual(first, looks(for: 1))
        XCTAssertNotEqual(first, looks(for: 2))
        XCTAssertTrue(first.contains { $0.openness < 0.18 })
        let work = DioramaPuppetExpression.sample(id: 1, time: 2, mood: .working, fear: 0, animated: false)
        let joy = DioramaPuppetExpression.sample(id: 1, time: 2, mood: .delighted, fear: 0, animated: false)
        XCTAssertLessThan(work.gaze.y, 0)
        XCTAssertEqual(joy.mouth, .grin)
    }

    func testBrowsAndBodySeparateFearFromRelief() {
        let calm = DioramaPuppetExpression.sample(id: 3, time: 0, mood: .curious, fear: 0, animated: false)
        let scared = DioramaPuppetExpression.sample(id: 3, time: 0, mood: .worried, fear: 1, animated: false)
        XCTAssertGreaterThan(scared.brow.height, calm.brow.height)
        XCTAssertGreaterThan(scared.brow.innerLift, calm.brow.innerLift)

        let fear = DioramaPuppetReaction.sample(alarm: 1, falling: true, reliefAge: 1, reliefStrength: 0)
        let relief = DioramaPuppetReaction.sample(alarm: 0, falling: false, reliefAge: 0.32, reliefStrength: 1)
        let reset = DioramaPuppetReaction.sample(alarm: 0, falling: false, reliefAge: 1, reliefStrength: 1)
        XCTAssertGreaterThan(fear.tuck, 0.7)
        XCTAssertLessThan(fear.height, 0)
        XCTAssertGreaterThan(fear.shoulder, 0)
        XCTAssertLessThan(relief.shoulder, 0)
        XCTAssertGreaterThan(relief.release, 0.7)
        XCTAssertEqual(reset.release, 0)
    }

    func testSocialGlancesChooseMutualNeighborsOnTheSameRoute() {
        let actors: [DioramaPuppetCompany.Member] = [
            .init(id: 9, point: [19, 10]), .init(id: 3, point: [10, 9]),
            .init(id: 7, point: [12, 22]), .init(id: 2, point: [34, 10]),
            .init(id: 8, point: [12, 10], available: false)
        ]
        let contacts = DioramaPuppetCompany.contacts(for: actors)
        XCTAssertEqual(contacts[3]?.other, 9)
        XCTAssertEqual(contacts[9]?.other, 3)
        XCTAssertNil(contacts[7])
        XCTAssertNil(contacts[2])
        XCTAssertNil(contacts[8])
        XCTAssertEqual(DioramaPuppetCompany.contacts(for: Array(actors.reversed())), contacts)
        let moments = (0..<360).map { Float($0) / 60 }
        let poses = moments.map { contacts[9]!.pose(for: 9, facing: 1, time: $0) }
        XCTAssertTrue(poses.contains { abs($0.yaw) > 1.25 })
        XCTAssertTrue(poses.contains { $0.amount == 0 })
    }

    func testLemmingsDoNotGlanceThroughRock() {
        let width = 24
        var solid = Array(repeating: UInt8(0), count: width * 24)
        for row in 6..<16 { solid[row * width + 11] = 1 }
        let footing = DioramaFooting(width: width, height: 24, solid: solid)
        let actors: [DioramaPuppetCompany.Member] = [
            .init(id: 1, point: [5, -16]), .init(id: 2, point: [17, -16])
        ]
        XCTAssertTrue(DioramaPuppetCompany.contacts(for: actors, footing: footing).isEmpty)
    }

    func testAnEvenlySpacedCrowdCanPairThroughoutTheLine() {
        let actors: [DioramaPuppetCompany.Member] = (0..<6).map {
            .init(id: $0, point: [Float($0 * 7), 0])
        }
        let contacts = DioramaPuppetCompany.contacts(for: actors)
        XCTAssertEqual(contacts.count, 6)
        for actor in actors {
            let partner = contacts[actor.id]?.other
            XCTAssertEqual(partner.flatMap { contacts[$0]?.other }, actor.id)
        }
    }

    func testDropProbeDistinguishesASolidPathFromALongFall() {
        let width = 16, height = 32
        var solid = Array(repeating: UInt8(0), count: width * height)
        for x in 0..<width { solid[27 * width + x] = 1 }
        for x in 0..<7 { solid[5 * width + x] = 1 }
        let footing = DioramaFooting(width: width, height: height, solid: solid)
        XCTAssertEqual(footing.dropDepth(x: 4, from: -5), 0)
        XCTAssertEqual(footing.dropDepth(x: 8, from: -5), 22)
        XCTAssertNil(footing.dropDepth(x: 16, from: -5))
        XCTAssertEqual(DioramaPuppetExpression.fearForDrop(0, falling: false), 0)
        XCTAssertEqual(DioramaPuppetExpression.fearForDrop(22, falling: true), 1)
        XCTAssertEqual(DioramaPuppetExpression.fearForDrop(2, falling: true, alreadyFallen: 22), 1)
        XCTAssertLessThan(DioramaPuppetExpression.fearForDrop(22, falling: false), 1)
    }
}
