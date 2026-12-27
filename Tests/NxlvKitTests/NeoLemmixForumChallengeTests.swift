import Foundation
import Testing
@testable import NxlvKit

struct NeoLemmixForumChallengeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_NEO_ROOT"] != nil))
    @MainActor func exactOriginalNeoLevelAndNativeProof() throws {
        let root=URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["FORUM_NEO_ROOT"]))
        let relative="Fun/01_Just_dig!.nxlv"
        let levels=root.appendingPathComponent("levels/Original_Lemmings/Lemmings")
        let source=try NeoLemmixForumSource(pack:"Original Lemmings / Lemmings",relativePath:relative,
            levelURL:levels.appendingPathComponent(relative),stylesRoot:root.appendingPathComponent("styles"))
        let rules=NeoLemmixForumRules(metric:.totalSkills,topic:5199,maxTotal:1,allowsNuke:false)
        var run=try NeoLemmixForumSession(source:source,rules:rules,eventID:"neo-test-day-1")
        while run.game.lemmings.first(where:{$0.isActive&&$0.action == .walking}) == nil && run.game.tickCount<150 { run.step() }
        let lemming=try #require(run.game.lemmings.first(where:{$0.isActive&&$0.action == .walking}))
        let accepted=run.apply(.assign(lemmingID:lemming.id,skill:.digger))
        #expect(accepted)
        #expect(run.score.totalSkills==1)
        let rejected=run.apply(.assign(lemmingID:lemming.id,skill:.digger))
        #expect(!rejected)
        let nuke=run.apply(.nuke)
        #expect(!nuke)
        for _ in 0..<100 { run.step() }
        let saved=run.checkpoint
        var restored=try NeoLemmixForumSession.restoring(saved,source:source,rules:rules,eventID:run.eventID)
        #expect(restored.game==run.game)
        #expect(throws:NeoLemmixForumError.invalidInput) { try NeoLemmixForumSession.restoring(saved,source:source,rules:rules,eventID:"other-day") }
        while !restored.game.isComplete && restored.game.tickCount<2000 { restored.step() }
        let entry=try restored.certifiedEntry()
        #expect(entry.accepts(source))
        #expect(entry.proven.saved==10)
        #expect(entry.proven.totalSkills==1)
        #expect(entry.proven.ticks==660)
        #expect(source.pristine.tickCount==0)
        let otherRelative="Fun/02_Only_floaters_can_survive_this.nxlv"
        let other=try NeoLemmixForumSource(pack:source.pack,relativePath:otherRelative,
            levelURL:levels.appendingPathComponent(otherRelative),stylesRoot:root.appendingPathComponent("styles"))
        #expect(!entry.accepts(other))
        let edited=NeoLemmixForumRules(metric:.repeatThenLoss,topic:4516,
            allowedSkills:[.glider],editedStock:[.glider:1],allowsNuke:false)
        let changed=try NeoLemmixForumSession(source:other,rules:edited,eventID:"edited-native-test")
        #expect(changed.game.skills[.floater] == nil)
        #expect(changed.game.skills[.glider] == .finite(1))
        #expect(other.pristine.skills[.floater] == .finite(10))
        let event=try NeoLemmixForumEvent(edition:"neo-test",utcDay:20814,entry:entry,source:source)
        let another=try NeoLemmixForumEvent(edition:"neo-test",utcDay:20815,entry:entry,source:source)
        let final=try NeoLemmixForumSession.restoring(.init(eventID:event.leaderboardID,tick:restored.game.tickCount,commands:restored.commands),
            source:source,rules:rules,eventID:event.leaderboardID)
        var ledger=NeoLemmixForumLedger()
        let record=try ledger.record(final,event:event)
        #expect(ledger.personalBest(for:event)==record)
        #expect(ledger.personalBest(for:another)==nil)
        #expect(try ledger.submission(event:event,source:source)==nil)
        ledger.setOptIn(true,event:event)
        let request=try #require(try ledger.submission(event:event,source:source))
        let checked=try NeoLemmixForumLeaderboardVerifier.verify(request,event:event,source:source)
        #expect(checked.score==entry.proven)
        #expect(throws:NeoLemmixForumError.wrongEvent){try NeoLemmixForumLeaderboardVerifier.verify(request,event:another,source:source)}
        var board=NeoLemmixForumStandings(event:event)
        try board.accept(checked)
        let second=NeoLemmixForumSubmission(eventID:event.leaderboardID,participantToken:UUID().uuidString.lowercased(),
            finalTick:request.finalTick,commands:request.commands)
        try board.accept(NeoLemmixForumLeaderboardVerifier.verify(second,event:event,source:source))
        #expect(board.rows.map(\.rank)==[1,1])
        ledger.setOptIn(false,event:event)
        #expect(ledger.revocationTokens(for:event)==[request.participantToken])
        #expect(try ledger.submission(event:event,source:source)==nil)
    }
}
