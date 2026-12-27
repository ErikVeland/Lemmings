import Foundation
import Testing
@testable import NxlvKit

struct Lemmings2ForumChallengeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_L2_ROOT"] != nil && ProcessInfo.processInfo.environment["FORUM_L2_FIXTURES"] != nil))
    @MainActor func actualHighlandChallenge() throws {
        let root = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["FORUM_L2_ROOT"]))
        let fixtures = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["FORUM_L2_FIXTURES"]))
        let source = try Lemmings2ForumSource(root: root, index: 50)
        let witness = try JSONDecoder().decode(Lemmings2ReplayWitness.self,
            from: Data(contentsOf:fixtures.appendingPathComponent("highland-01.json")))
        let skill = Lemmings2Runtime.Skill.twister.rawValue
        let rules = Lemmings2ForumRules(goal:.gold,metric:.specifiedSkill,maximum:1,specifiedSkill:skill)
        let entry = try Lemmings2ForumSession.certify(source:source,rules:rules,witness:witness)
        #expect(entry.accepts(source))
        #expect(entry.proven.medal == .gold)
        #expect(entry.proven.totalSkills == 5)
        #expect(entry.proven.specifiedSkillUses == 1)
        var run = try Lemmings2ForumSession(source:source,entry:entry,utcDay:20814,edition:"l2-test")
        let bonus = run.apply(.bonusSkill(skill:skill))
        #expect(!bonus)
        let events = witness.timedEvents()
        let first = try #require(events.first(where: { if case let .assign(raw, _) = $0.event { return raw == skill }; return false }))
        let earlier = events.filter { $0.tick < first.tick }
        if first.tick > 0 {
            run = try Lemmings2ForumSession.restoring(.init(eventID:run.eventID,tick:first.tick,events:earlier),
                source:source,rules:rules,eventID:run.eventID)
        }
        // Replay any same-tick pointer commands before the actual assignment.
        for item in events.dropFirst(earlier.count).prefix(while: { $0 != first }) where item.tick == first.tick {
            let accepted = run.apply(item.event)
            #expect(accepted)
        }
        let assigned = run.apply(first.event)
        #expect(assigned)
        #expect(run.score.specifiedSkillUses == 1)
        let repeated = run.apply(first.event)
        #expect(!repeated)
        let saved = run.checkpoint
        let restored = try Lemmings2ForumSession.restoring(saved,source:source,rules:rules,eventID:run.eventID)
        #expect(restored.game.stateFingerprint == run.game.stateFingerprint)
        #expect(restored.score == run.score)
        #expect(throws:Lemmings2ForumError.invalidInput) {
            try Lemmings2ForumSession.restoring(saved,source:source,rules:rules,eventID:"different day")
        }
        let final = try Lemmings2ForumSession.restoring(.init(eventID:run.eventID,tick:witness.expectedTicks,events:events),
            source:source,rules:rules,eventID:run.eventID)
        #expect(try final.verifiedScore() == entry.proven)
        #expect(final.game.stateFingerprint == entry.finalStateHash)
        let tied = Lemmings2ForumScore(saved:59,ticks:1,medal:.gold,totalSkills:1,distinctSkills:1,specifiedSkillUses:1)
        #expect(tied.compare(to:entry.proven,metric:.specifiedSkill) == .orderedSame)
        let event = try Lemmings2ForumEvent(edition:"l2-test",utcDay:20814,entry:entry,source:source)
        let another = try Lemmings2ForumEvent(edition:"l2-test",utcDay:20815,entry:entry,source:source)
        var ledger = Lemmings2ForumLedger()
        let record = try ledger.record(final,event:event)
        #expect(ledger.personalBest(for:event) == record)
        #expect(ledger.personalBest(for:another) == nil)
        #expect(try ledger.submission(event:event,source:source) == nil)
        ledger.setOptIn(true,event:event)
        let submission = try #require(try ledger.submission(event:event,source:source))
        let verified = try Lemmings2ForumLeaderboardVerifier.verify(submission,event:event,source:source)
        #expect(verified.score == entry.proven)
        #expect(throws:Lemmings2ForumError.wrongEvent) {
            try Lemmings2ForumLeaderboardVerifier.verify(submission,event:another,source:source)
        }
        var board = Lemmings2ForumStandings(event:event)
        try board.accept(verified)
        let independent = Lemmings2ForumSubmission(eventID:event.leaderboardID,
            participantToken:UUID().uuidString.lowercased(),finalTick:submission.finalTick,events:submission.events)
        try board.accept(Lemmings2ForumLeaderboardVerifier.verify(independent,event:event,source:source))
        #expect(board.rows.map(\.rank) == [1,1])
        ledger.setOptIn(false,event:event)
        #expect(ledger.revocationTokens(for:event) == [submission.participantToken])
        #expect(try ledger.submission(event:event,source:source) == nil)
    }
}
