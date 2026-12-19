import Foundation
@testable import NxlvKit
import Testing

struct AttemptScoringTests {
    @Test func proximityPaysForNewRecordsAcrossTheFixedRoster() throws {
        let left = try #require(AttemptScoring.Exit(left: 0, top: 5, right: 2, bottom: 6))
        let right = try #require(AttemptScoring.Exit(left: 100, top: 5, right: 102, bottom: 6))
        var scoring = AttemptScoring(population: 4, ticksPerSecond: 17, exits: [left, right])
        scoring.observe(id: 0, x: 41, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 0)
        scoring.observe(id: 1, x: 60, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 0)
        #expect(scoring.score.total == 0)

        scoring.observe(id: 0, x: 21, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 0)
        #expect(scoring.score.proximity == 5)
        scoring.observe(id: 0, x: 35, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 10)
        scoring.observe(id: 0, x: 21, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 20)
        scoring.observe(id: 2, x: 98, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 20)
        #expect(scoring.score.proximity == 5)

        scoring.observe(id: 1, x: 76, y: 5)
        scoring.finishTick(saved: 0, required: 1, tick: 2_040)
        #expect(scoring.score == .init(rescue: 0, proximity: 7, solved: 0))
    }

    @Test func onlyNetProgressBeyondThePackRecordPays() throws {
        let exit = try #require(AttemptScoring.Exit(left: 0, top: 0, right: 1, bottom: 1))
        var scoring = AttemptScoring(population: 2, ticksPerSecond: 17, exits: [exit])
        scoring.observe(id: 0, x: 20, y: 0)
        scoring.observe(id: 1, x: 20, y: 0)
        scoring.finishTick(saved: 0, required: 2, tick: 0)

        scoring.observe(id: 0, x: 0, y: 0)
        scoring.observe(id: 1, x: 40, y: 0)
        scoring.finishTick(saved: 0, required: 2, tick: 1)
        #expect(scoring.score.proximity == 0)

        scoring.observe(id: 0, x: 8, y: 0)
        scoring.finishTick(saved: 0, required: 2, tick: 2)
        let data = try JSONEncoder().encode(scoring)
        var restored = try JSONDecoder().decode(AttemptScoring.self, from: data)
        restored.observe(id: 1, x: 32, y: 0)
        restored.finishTick(saved: 0, required: 2, tick: 3)
        #expect(restored.score.proximity == 0)

        restored.observe(id: 1, x: 24, y: 0)
        restored.finishTick(saved: 0, required: 2, tick: 2_040)
        #expect(restored.score.proximity == 2)
    }

    @Test func rescuesKeepTheirValueAndTheClearBonusLocksAtTheTarget() throws {
        var scoring = AttemptScoring(population: 5, ticksPerSecond: 17, exits: [])
        scoring.finishTick(saved: 1, required: 3, tick: 0)
        #expect(scoring.score == .init(rescue: 100, proximity: 0, solved: 0))
        scoring.finishTick(saved: 1, required: 3, tick: 2_040)
        #expect(scoring.score.rescue == 100)
        scoring.finishTick(saved: 3, required: 3, tick: 2_040)
        #expect(scoring.score == .init(rescue: 200, proximity: 0, solved: 400))

        let bytes = try JSONEncoder().encode(scoring)
        var restored = try JSONDecoder().decode(AttemptScoring.self, from: bytes)
        restored.finishTick(saved: 4, required: 3, tick: 6_120)
        #expect(restored.score == .init(rescue: 225, proximity: 0, solved: 400))
    }
}
