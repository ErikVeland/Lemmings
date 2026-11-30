import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

struct WeeklyRescueTests {
    private static let start = Date(timeIntervalSince1970: 1_785_542_400)
    private static let conditions = TrolleyConditions(gameID: "lemmings", packID: "test", levelID: "level-0",
        levelFingerprint: "original", rulesetVersion: "classic-dos-v1", physicsMode: "classic-dos-v1",
        population: 10, rescueRequirement: 5, startingSkills: ["builder": 2, "digger": 2], timeLimitSeconds: 300)

    private func round() -> WeeklyRescue.Round {
        .init(start: Self.start, puzzle: .init(title: "Test", conditions: Self.conditions,
                                             rescueTarget: 7, forbiddenSkill: "builder"))
    }
    private func attempt(start: Date = Self.start, end: Date? = nil, saved: Int = 7, assisted: Bool = false,
                         skills: [String: Int] = ["digger": 1], conditions: TrolleyConditions = Self.conditions)
        -> (ArcadeRun, TrolleyStart) {
        let level = ArcadeLevel(id: "level", title: "Test", game: "Classic", rules: conditions.rulesetVersion,
            total: conditions.population, required: conditions.rescueRequirement, conditions: conditions)
        let run = ArcadeRun(profileID: "player", level: level, saved: saved, didWin: true, skills: skills, seconds: 15,
            assisted: assisted, date: end ?? start.addingTimeInterval(1),
            telemetry: .init(released: 10, rewindCount: assisted ? 1 : 0))
        return (run, .init(id: run.id, profileID: run.profileID, conditions: conditions, date: start))
    }

    @Test func ranksOnlyEligibleRunsInsideTheirOwnWeek() {
        let round = round()
        let valid = attempt()
        #expect(round.score(valid.0, start: valid.1) == 1)
        let older = attempt(start: round.start.addingTimeInterval(-1))
        #expect(round.score(older.0, start: older.1) == nil)
        let expired = attempt(end: round.end)
        #expect(round.score(expired.0, start: expired.1) == nil)
        let assisted = attempt(assisted: true)
        #expect(round.score(assisted.0, start: assisted.1) == nil)
        let short = attempt(saved: 6)
        #expect(round.score(short.0, start: short.1) == nil)
        let forbidden = attempt(skills: ["builder": 1])
        #expect(round.score(forbidden.0, start: forbidden.1) == nil)
        #expect(round.score(valid.0, start: nil) == nil)
        let changed = TrolleyConditions(gameID: "lemmings", packID: "test", levelID: "level-0",
            levelFingerprint: "edited", rulesetVersion: "classic-dos-v1", physicsMode: "classic-dos-v1",
            population: 10, rescueRequirement: 5, startingSkills: ["builder": 2, "digger": 2], timeLimitSeconds: 300)
        let different = attempt(conditions: changed)
        #expect(round.score(different.0, start: different.1) == nil)
    }

    @Test func aNewOccurrenceNeverMatchesAnOldRound() {
        let round = round()
        #expect(round.matchesOccurrence(start: round.start, duration: WeeklyRescue.interval))
        #expect(!round.matchesOccurrence(start: round.end, duration: WeeklyRescue.interval))
        #expect(!round.matchesOccurrence(start: round.start, duration: 24 * 60 * 60))
    }
}
