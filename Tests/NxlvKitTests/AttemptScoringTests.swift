import Foundation
@testable import NxlvKit
import Testing

struct AttemptScoringTests {
    @Test func proximityPaysForNewRecordsAcrossTheFixedRoster() throws {
        let left = try #require(AttemptScoring.Exit(left: 0, top: 5, right: 2, bottom: 6))
        let right = try #require(AttemptScoring.Exit(left: 100, top: 5, right: 102, bottom: 6))
        var scoring = AttemptScoring(population: 4, ticksPerSecond: 17, exits: [left, right])
        scoring.observe(id: 0, x: 41, y: 5, tick: 0)
        scoring.observe(id: 1, x: 60, y: 5, tick: 0)
        #expect(scoring.score.total == 0)

        scoring.observe(id: 0, x: 21, y: 5, tick: 0)
        #expect(scoring.score.proximity == 5)
        scoring.observe(id: 0, x: 35, y: 5, tick: 10)
        scoring.observe(id: 0, x: 21, y: 5, tick: 20)
        scoring.observe(id: 2, x: 98, y: 5, tick: 20)
        #expect(scoring.score.proximity == 5)

        scoring.observe(id: 1, x: 76, y: 5, tick: 2_040)
        #expect(scoring.score == .init(rescue: 0, proximity: 7, solved: 0))
    }

    @Test func rescuesKeepTheirValueAndTheClearBonusLocksAtTheTarget() throws {
        var scoring = AttemptScoring(population: 5, ticksPerSecond: 17, exits: [])
        scoring.recordRescues(1, required: 3, tick: 0)
        #expect(scoring.score == .init(rescue: 100, proximity: 0, solved: 0))
        scoring.recordRescues(1, required: 3, tick: 2_040)
        #expect(scoring.score.rescue == 100)
        scoring.recordRescues(3, required: 3, tick: 2_040)
        #expect(scoring.score == .init(rescue: 200, proximity: 0, solved: 400))

        let bytes = try JSONEncoder().encode(scoring)
        var restored = try JSONDecoder().decode(AttemptScoring.self, from: bytes)
        restored.recordRescues(4, required: 3, tick: 6_120)
        #expect(restored.score == .init(rescue: 225, proximity: 0, solved: 400))
    }
}
