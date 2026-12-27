import Foundation
import Testing
@testable import NxlvKit

@Suite struct ForumChallengeTests {
    private func fresh() throws -> ClassicDOSSimulation {
        let w = 256, h = 100
        var solid = Data(repeating: 0, count: w*h)
        for x in 0..<w { solid[40*w+x] = 1 }
        let terrain = try ClassicDOSTerrain(width: w,height: h,solidMask: solid,steelMask: Data(repeating: 0,count: w*h))
        let configuration = ClassicDOSConfiguration(totalLemmings: 3, requiredToSave: 1, timeLimitTicks: 2_000,
            initialReleaseRate: 50, entrances: [.init(x: 30,y: 32)],
            initialSkills: [.climber: 3,.floater: 3,.builder: 3,.blocker: 3],maximumX: w-1,maximumY: h-1)
        return try ClassicDOSSimulation(terrain: terrain,configuration: configuration)
    }
    private func walk(_ game: inout ClassicDOSSimulation, count: Int = 1) {
        for _ in 0..<200 {
            if game.lemmings.filter({ $0.action == .walking }).count >= count { return }
            _ = game.tick()
        }
    }
    @Test func oneSkillPerLemmingAndOneOfEachAreHardLimits() throws {
        var game = try #require(try fresh().startingWithChallenge(.init(maxPerLemming: 1, caps: [.climber: 1])))
        walk(&game,count:2)
        let first = try #require(game.lemmings.first)
        let second = try #require(game.lemmings.dropFirst().first)
        #expect(game.assign(.climber,to:first.id) == .assigned)
        #expect(game.assignmentResult(.floater,to:first.id) == .challengeRestricted)
        #expect(game.assign(.floater,to:first.id) == .challengeRestricted)
        #expect(game.remainingSkillCount(.floater) == 3)
        #expect(game.assign(.climber,to:second.id) == .challengeRestricted)
        #expect(game.assign(.floater,to:second.id) == .assigned)
        #expect(game.challengeUsage?.total == 2)
        #expect(game.challengeUsage?.byLemming[first.id] == 1)
    }
    @Test func budgetDirectionAndQueuedCommandsAreHardLimits() throws {
        var game = try #require(try fresh().startingWithChallenge(.init(allowedSkills:[.climber,.floater],maxTotal:1,direction:.right)))
        walk(&game,count:1)
        let id = try #require(game.lemmings.first?.id)
        #expect(game.assignmentResult(.blocker,to:id) == .challengeRestricted)
        #expect(game.assign(.climber,to:id) == .assigned)
        let scheduled = game.schedule(.init(tick:game.tickCount+1,lemmingID:id,skill:.floater))
        #expect(scheduled)
        let events = game.tick()
        #expect(events.contains(.skillAssignmentRejected(lemmingID:id,skill:.floater,result:.challengeRestricted)))
        #expect(game.remainingSkillCount(.floater)==3)
        #expect(game.challengeUsage?.total==1)
        var left = try #require(try fresh().startingWithChallenge(.init(direction:.left)))
        walk(&left)
        let lem = try #require(left.lemmings.first)
        #expect(lem.direction == .right)
        #expect(left.assignmentResult(.climber,to:lem.id) == .challengeRestricted)
        #expect(left.assign(.climber,to:lem.id) == .challengeRestricted)
        #expect(left.challengeUsage?.total == 0)
    }
    @Test func fixedRateAndNukeBonusAndRewindAreBlocked() throws {
        let original = try fresh()
        let game = try #require(original.startingWithChallenge(.init(fixedReleaseRate:99,noRewind:true)))
        var run = ClassicDOSRewind(simulation:game)
        #expect(run.simulation.releaseRate == 99)
        run.setReleaseRate(50)
        #expect(run.simulation.releaseRate == 99)
        run.beginNuke()
        #expect(!run.simulation.isNuking)
        #expect(run.commands.isEmpty)
        let granted = run.grantBonusSkill(.climber)
        #expect(!granted)
        _=run.tick()
        #expect(!run.canRewind)
        let sought = run.seek(toTick:0)
        #expect(!sought)
        #expect(run.preparedSeek(toTick:0) == nil)
        let stepped = run.stepBackward()
        #expect(!stepped)
        #expect(original.startingWithChallenge(.init(fixedReleaseRate:49)) == nil)
        #expect(original.startingWithChallenge(.init(minimumSaved:4)) == nil)
        #expect(run.simulation.startingWithChallenge(.init()) == nil)
    }
    @Test func timeAndRescueTargetAndSerialization() throws {
        var game = try #require(try fresh().startingWithChallenge(.init(maxTicks:17,minimumSaved:3)))
        for _ in 0..<30 { _=game.tick() }
        #expect(game.tickCount==17)
        #expect(game.isComplete && !game.didWin)
        let encoded=try JSONEncoder().encode(game)
        let restored=try JSONDecoder().decode(ClassicDOSSimulation.self,from:encoded)
        #expect(restored.challengeRules==game.challengeRules)
        #expect(restored.challengeUsage==game.challengeUsage)
        let normal=try fresh()
        let roundTrip=try JSONDecoder().decode(ClassicDOSSimulation.self,from:JSONEncoder().encode(normal))
        #expect(roundTrip.challengeRules == nil)
        #expect(roundTrip == normal)
    }

    @Test func distinctTypeBudgetCountsSuccessfulAssignmentsOnly() throws {
        var game=try #require(try fresh().startingWithChallenge(.init(maxTypes:1)))
        walk(&game,count:2)
        let a=try #require(game.lemmings.first?.id)
        let b=try #require(game.lemmings.dropFirst().first?.id)
        #expect(game.assign(.climber,to:10000) == .noSuchLemming)
        #expect(game.challengeUsage?.total == 0)
        #expect(game.assign(.climber,to:a) == .assigned)
        #expect(game.assign(.floater,to:b) == .challengeRestricted)
        #expect(game.assign(.climber,to:b) == .assigned)
        #expect(game.challengeUsage?.total == 2)
    }

    @Test func explicitEditedStockMatchesForumRuleWithoutChangingSource() throws {
        let original=try fresh()
        let stock=Dictionary(uniqueKeysWithValues:ClassicSkill.allCases.map{($0,1)})
        let edited=try #require(original.startingWithChallenge(.init(skillStockOverride:stock)))
        #expect(edited.skills==stock)
        #expect(original.remainingSkillCount(.digger)==0)
        #expect(edited.remainingSkillCount(.digger)==1)
        #expect(edited.levelSourceFingerprint==original.levelSourceFingerprint)
        #expect(original.startingWithChallenge(.init(skillStockOverride:[.digger:-1]))==nil)
    }

    @Test func immutableUTCIndexedDailyCalendarRejectsDuplicateAndWrongSource() throws {
        let base=try fresh(),rules=ClassicForumChallengeRules(maxTotal:1)
        let entry=ClassicForumChallengeEntry(rank:"Fun",number:1,title:"Fixture",family:"skill-budget",
            source:"https://www.lemmingsforums.net/index.php?topic=1050.0",engine:"classic-dos-original",
            levelFingerprint:base.levelSourceFingerprint,rules:rules,rulesFingerprint:rules.fingerprint,
            provenSaved:1,provenTicks:100,finalStateHash:String(repeating:"a",count:64))
        let next=ClassicForumChallengeEntry(rank:"Fun",number:2,title:"Fixture Two",family:"skill-budget",
            source:entry.source,engine:entry.engine,levelFingerprint:entry.levelFingerprint,
            rules:rules,rulesFingerprint:rules.fingerprint,provenSaved:1,provenTicks:100,finalStateHash:entry.finalStateHash)
        let calendar=try ClassicForumChallengeCalendar(edition:"fixture-1",firstUTCDay:21_000,entries:[entry,next])
        let midnight=Date(timeIntervalSince1970:Double(21_000)*86_400)
        #expect(calendar.challenge(on:midnight.addingTimeInterval(-1)) == nil)
        #expect(calendar.challenge(on:midnight) == entry)
        #expect(calendar.challenge(on:midnight.addingTimeInterval(86_399)) == entry)
        #expect(calendar.challenge(on:midnight.addingTimeInterval(86_400)) == next)
        #expect(calendar.challenge(on:midnight.addingTimeInterval(172_800)) == nil)
        #expect(calendar.eventID(on:midnight) != calendar.eventID(on:midnight.addingTimeInterval(86_400)))
        #expect(entry.start(base:base) != nil)
        #expect(entry.start(base:try #require(base.startingWithChallenge(.init()))) == nil)
        #expect(throws:ClassicForumChallengeCalendarError.invalidManifest) {
            try ClassicForumChallengeCalendar(edition:"fixture-1",firstUTCDay:21_000,entries:[entry,entry])
        }
        let a=ClassicForumChallengeRules(caps:[.climber:1,.builder:2])
        let b=ClassicForumChallengeRules(caps:[.builder:2,.climber:1])
        #expect(a.fingerprint==b.fingerprint)
        #expect(a.fingerprint != ClassicForumChallengeRules(caps:[.builder:2,.climber:2]).fingerprint)
    }
    @Test func replayCertificationNeverAcceptsIgnoredOrUnconsumedInput() throws {
        let base=try fresh(),fp=base.levelSourceFingerprint
        #expect(throws:ClassicForumChallengeVerificationError.wrongLevel) {
            try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:"wrong",rules:.init(),events:[])
        }
        #expect(throws:ClassicForumChallengeVerificationError.rejectedInput) {
            try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:fp,rules:.init(fixedReleaseRate:99),
                events:[.init(tick:1,action:.releaseRate(50))])
        }
        #expect(throws:ClassicForumChallengeVerificationError.rejectedInput) {
            try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:fp,rules:.init(),
                events:[.init(tick:1,action:.nuke)])
        }
        #expect(throws:ClassicForumChallengeVerificationError.rejectedInput) {
            try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:fp,rules:.init(maxTicks:1),
                events:[.init(tick:55,action:.assign(lemmingID:0,skill:.climber))])
        }
    }

    @Test func publishedPoolHas34RealVerifiedDescriptorsAndNoDuplicateChallenges() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url=root.appendingPathComponent("Documentation/ForumChallenges/Classic-catalogue-v1.json")
        let entries=try JSONDecoder().decode([ClassicForumChallengeEntry].self,from:Data(contentsOf:url))
        #expect(entries.count==34)
        #expect(Set(entries.map(\.family)).count==7)
        #expect(Set(entries.map(\.rank))==Set(["Fun","Tricky","Taxing","Mayhem"]))
        _=try ClassicForumChallengeCalendar(edition:"fixture-catalogue-v1",firstUTCDay:21_000,entries:entries)
    }

    @Test func oneRecipientAllowsRepeatedAssignmentsToTheSameLemming() throws {
        var game = try #require(try fresh().startingWithChallenge(.init(maxTargetLemmings: 1)))
        walk(&game,count:2)
        let a = try #require(game.lemmings.first?.id)
        let b = try #require(game.lemmings.dropFirst().first?.id)
        #expect(game.assign(.climber,to:a) == .assigned)
        #expect(game.assign(.floater,to:a) == .assigned)
        #expect(game.assign(.climber,to:b) == .challengeRestricted)
        #expect(game.challengeUsage?.byLemming.count == 1)
        #expect(game.challengeUsage?.total == 2)
    }

    @Test func terrainRulesUseOriginalProvenanceNotSkillNames() throws {
        let base = try fresh()
        var undamaged = try #require(base.startingWithChallenge(.init(skillStockOverride:[.digger:1],terrainRule:.preserveOriginal)))
        walk(&undamaged)
        let id = try #require(undamaged.lemmings.first?.id)
        #expect(undamaged.assign(.digger,to:id) == .assigned)
        for _ in 0..<100 where !undamaged.isComplete { _ = undamaged.tick() }
        #expect(undamaged.terrain.challengeDidDamageOriginal == true)
        #expect(undamaged.challengeRuleViolated)
        #expect(undamaged.isComplete && !undamaged.didWin)
        #expect(base.terrain.challengeDidDamageOriginal == nil)
        var provenance = try ClassicDOSTerrain(width:2,height:2,solidMask:Data([1,0,0,0]),steelMask:Data(count:4))
        provenance.startChallengeTerrainProvenance()
        #expect(provenance.addSolid(x:1,y:0) && provenance.challengeHasAdditions)
        #expect(provenance.removeSolid(x:1,y:0) && !provenance.challengeHasAdditions)
        #expect(provenance.challengeDidDamageOriginal == false)
        #expect(provenance.removeSolid(x:0,y:0) && provenance.addSolid(x:0,y:0))
        #expect(provenance.challengeDidDamageOriginal == true)
        #expect(!provenance.challengeHasAdditions)
        let fp = base.levelSourceFingerprint
        #expect(base.startingWithChallenge(.init(terrainRule:.removeAdditionsAtEnd))?.levelSourceFingerprint == fp)
    }

    @Test func turnLimitCountsActualSimulatedTurnsAndStopsTheAttempt() throws {
        let w = 96, h = 96
        var solid = Data((0..<(w*h)).map { $0 / w >= 64 ? UInt8(1) : UInt8(0) })
        for y in 28..<64 { solid[y*w+32] = 1; solid[y*w+64] = 1 }
        let terrain = try ClassicDOSTerrain(width:w,height:h,solidMask:solid,steelMask:Data(repeating:0,count:w*h))
        let config = ClassicDOSConfiguration(totalLemmings:1,requiredToSave:1,timeLimitTicks:1000,
            initialReleaseRate:99,entrances:[.init(x:40,y:30)],maximumX:w-1,maximumY:h-1)
        let base = try ClassicDOSSimulation(terrain:terrain,configuration:config)
        var game = try #require(base.startingWithChallenge(.init(maxTurnsPerLemming:1)))
        for _ in 0..<500 where !game.isComplete { _ = game.tick() }
        #expect(game.challengeUsage?.turnsByLemming?[0] == 2)
        #expect(game.challengeRuleViolated && !game.didWin)
        #expect(game.tickCount < 500)
    }

    @Test func editedRescueAndFallThresholdsAreExplicitAndSourcePreserving() throws {
        let w = 96, h = 112
        let terrain = try ClassicDOSTerrain(width:w,height:h,
            solidMask:Data((0..<(w*h)).map { $0 / w >= 80 ? UInt8(1) : UInt8(0) }),
            steelMask:Data(repeating:0,count:w*h))
        let config = ClassicDOSConfiguration(totalLemmings:2,requiredToSave:2,timeLimitTicks:1000,
            initialReleaseRate:99,entrances:[.init(x:16,y:30)],
            triggers:[.init(id:0,effect:.exit,bounds:.init(x1:48,y1:76,x2:64,y2:84))],maximumX:w-1,maximumY:h-1)
        let base = try ClassicDOSSimulation(terrain:terrain,configuration:config)
        let lower = try #require(base.startingWithChallenge(.init(rescueRequirementOverride:1)))
        #expect(lower.effectiveRequiredToSave == 1)
        #expect(base.effectiveRequiredToSave == 2)
        #expect(lower.levelSourceFingerprint == base.levelSourceFingerprint)
        #expect(base.startingWithChallenge(.init(maximumSafeFallDistance:61)) == nil)
        var original = base
        var reduced = try #require(base.startingWithChallenge(.init(maximumSafeFallDistance:47)))
        for _ in 0..<500 where !original.isComplete { _ = original.tick() }
        for _ in 0..<500 where !reduced.isComplete { _ = reduced.tick() }
        #expect(original.didWin && original.savedCount == 2)
        #expect(reduced.savedCount == 0 && !reduced.didWin)
        #expect(ClassicForumChallengeRules(maxTurnsPerLemming:1).fingerprint != ClassicForumChallengeRules(maxTurnsPerLemming:2).fingerprint)
    }

    private func leaderboardFixture(rules: ClassicForumChallengeRules = .init()) throws
        -> (ClassicForumChallengeCalendar, ClassicDOSSimulation) {
        let w = 96, h = 96
        let terrain = try ClassicDOSTerrain(width:w,height:h,
            solidMask:Data((0..<(w*h)).map { $0 / w >= 64 ? UInt8(1) : UInt8(0) }),
            steelMask:Data(repeating:0,count:w*h))
        let config = ClassicDOSConfiguration(totalLemmings:1,requiredToSave:1,timeLimitTicks:1000,
            initialReleaseRate:99,entrances:[.init(x:16,y:30)],
            triggers:[.init(id:0,effect:.exit,bounds:.init(x1:48,y1:60,x2:64,y2:68))],
            initialSkills:[.floater:1],maximumX:w-1,maximumY:h-1)
        let base = try ClassicDOSSimulation(terrain:terrain,configuration:config)
        let witness = try ClassicForumChallengeVerifier.certify(base:base,
            expectedLevelFingerprint:base.levelSourceFingerprint,rules:rules,events:[])
        let entry = ClassicForumChallengeEntry(rank:"Fun",number:1,title:"Walk",family:"minimum-skills",
            source:"https://www.lemmingsforums.net/index.php?topic=1018.0",engine:"classic-dos-original",
            levelFingerprint:witness.levelFingerprint,rules:rules,rulesFingerprint:witness.rulesFingerprint,
            provenSaved:witness.saved,provenTicks:witness.ticks,finalStateHash:witness.finalStateHash)
        let next = ClassicForumChallengeEntry(rank:"Fun",number:2,title:"Walk Again",family:"minimum-skills",
            source:entry.source,engine:entry.engine,levelFingerprint:entry.levelFingerprint,rules:rules,
            rulesFingerprint:entry.rulesFingerprint,provenSaved:entry.provenSaved,provenTicks:entry.provenTicks,
            finalStateHash:entry.finalStateHash)
        return (try .init(edition:"fixture-ledger-v1",firstUTCDay:21_000,entries:[entry,next]),base)
    }

    @Test func dailyLeaderboardsUseOptInAndIndependentExactReplayVerification() throws {
        let (calendar,base) = try leaderboardFixture()
        let today = try #require(calendar.scheduledEvent(onUTC:21_000))
        let tomorrow = try #require(calendar.scheduledEvent(onUTC:21_001))
        #expect(today.leaderboardID != tomorrow.leaderboardID)
        var ledger = ClassicForumChallengeLedger()
        let first = try ledger.record(calendar:calendar,onUTC:21_000,base:base,events:[],mode:.replayVerified)
        #expect(first.score.saved == 1 && first.score.totalSkills == 0)
        #expect(try ledger.record(calendar:calendar,onUTC:21_000,base:base,events:[],mode:.replayVerified) == first)
        #expect(ledger.records(for:today).count == 1)
        #expect(try ledger.submission(calendar:calendar,onUTC:21_000,base:base) == nil)
        ledger.setOptIn(true,for:today)
        let submission = try #require(try ledger.submission(calendar:calendar,onUTC:21_000,base:base))
        #expect(!ledger.isOptedIn(for:tomorrow))
        #expect(try ledger.submission(calendar:calendar,onUTC:21_001,base:base) == nil)
        let verified = try ClassicForumChallengeLeaderboardVerifier.verify(submission,calendar:calendar,base:base)
        #expect(verified.score == first.score && verified.proofDigest == first.proofDigest)
        let repeatedRate = ClassicForumChallengeSubmission(leaderboardID:today.leaderboardID,utcDay:21_000,
            participantToken:submission.participantToken,proofEvents:[.init(tick:1,action:.releaseRate(99))])
        let repeated = try ClassicForumChallengeLeaderboardVerifier.verify(repeatedRate,calendar:calendar,base:base)
        #expect(repeated.proofDigest == verified.proofDigest && repeated.score == verified.score)
        let tampered = ClassicForumChallengeSubmission(leaderboardID:tomorrow.leaderboardID,utcDay:21_000,
            participantToken:submission.participantToken,proofEvents:submission.proofEvents)
        #expect(throws:ClassicForumChallengeLeaderboardError.wrongEvent) {
            try ClassicForumChallengeLeaderboardVerifier.verify(tampered,calendar:calendar,base:base)
        }
        let forged = ClassicForumChallengeSubmission(leaderboardID:today.leaderboardID,utcDay:21_000,
            participantToken:submission.participantToken,proofEvents:[.init(tick:1,action:.nuke)])
        #expect(throws:ClassicForumChallengeVerificationError.rejectedInput) {
            try ClassicForumChallengeLeaderboardVerifier.verify(forged,calendar:calendar,base:base)
        }
        var standings = ClassicForumChallengeStandings(event:today)
        try standings.accept(verified);try standings.accept(verified)
        #expect(standings.rows.count == 1 && standings.rows.first?.rank == 1)
        var other = ClassicForumChallengeLedger()
        _ = try other.record(calendar:calendar,onUTC:21_000,base:base,events:[],mode:.replayVerified)
        other.setOptIn(true,for:today)
        let another = try #require(try other.submission(calendar:calendar,onUTC:21_000,base:base))
        #expect(another.participantToken != submission.participantToken)
        try standings.accept(ClassicForumChallengeLeaderboardVerifier.verify(another,calendar:calendar,base:base))
        #expect(standings.rows.map(\.rank) == [1,1])
        #expect(Set(standings.rows.map(\.anonymousLabel)).count == 2)
        ledger.setOptIn(false,for:today)
        #expect(try ledger.submission(calendar:calendar,onUTC:21_000,base:base) == nil)
        standings.remove(participantToken:submission.participantToken)
        #expect(standings.rows.count == 1)
        let restored = try JSONDecoder().decode(ClassicForumChallengeLedger.self,from:JSONEncoder().encode(ledger))
        #expect(restored.records(for:today) == ledger.records(for:today))
        #expect(!restored.isOptedIn(for:today))
        #expect(restored.revocationTokens(for:today) == [submission.participantToken])
        var reopt = restored
        reopt.setOptIn(true,for:today)
        #expect(try reopt.submission(calendar:calendar,onUTC:21_000,base:base) == nil)
        reopt.acknowledgeRevocation(submission.participantToken,for:today)
        let newToken = try #require(try reopt.submission(calendar:calendar,onUTC:21_000,base:base)).participantToken
        #expect(newToken != submission.participantToken)
    }

    @Test func leaderboardDoesNotRankPracticeOrSelfClaimedNoRewind() throws {
        let (calendar,base) = try leaderboardFixture(rules:.init(noRewind:true))
        let day = try #require(calendar.scheduledEvent(onUTC:21_000))
        var ledger = ClassicForumChallengeLedger()
        _ = try ledger.record(calendar:calendar,onUTC:21_000,base:base,events:[],mode:.practice)
        ledger.setOptIn(true,for:day)
        #expect(ledger.personalBest(for:day) == nil)
        #expect(try ledger.submission(calendar:calendar,onUTC:21_000,base:base) == nil)
        #expect(throws:ClassicForumChallengeLeaderboardError.unverifiableAssistance) {
            try ledger.record(calendar:calendar,onUTC:21_000,base:base,events:[],mode:.replayVerified)
        }
        let selfClaim = ClassicForumChallengeSubmission(leaderboardID:day.leaderboardID,utcDay:21_000,
            participantToken:UUID().uuidString.lowercased(),proofEvents:[])
        #expect(throws:ClassicForumChallengeLeaderboardError.unverifiableAssistance) {
            try ClassicForumChallengeLeaderboardVerifier.verify(selfClaim,calendar:calendar,base:base)
        }
    }


    @Test func rotationRepeatsOnlyAfterAllEntriesAndAppendsWithoutRewritingOldDates() throws {
        let (calendar,_) = try leaderboardFixture()
        let original = try ClassicForumChallengeRotationSeason(edition:"fixed-v1",firstUTCDay:21_000,
            endExclusiveUTCDay:21_005,entries:calendar.entries)
        let initial = try ClassicForumChallengeRotationSchedule(seasons:[original])
        let first = try #require(initial.event(onUTC:21_000))
        let second = try #require(initial.event(onUTC:21_001))
        let repeatFirst = try #require(initial.event(onUTC:21_002))
        #expect(first.entry.id != second.entry.id)
        #expect(repeatFirst.entry.id == first.entry.id)
        #expect(repeatFirst.leaderboardID != first.leaderboardID)
        #expect(initial.event(onUTC:21_004)?.entry == first.entry)
        #expect(initial.event(onUTC:21_005) == nil)
        let new = try ClassicForumChallengeRotationSeason(edition:"fixed-v2",firstUTCDay:21_005,
            endExclusiveUTCDay:21_009,entries:Array(calendar.entries.reversed()))
        let extended = try initial.appending(new)
        for day in 21_000..<21_005 { #expect(extended.event(onUTC:day) == initial.event(onUTC:day)) }
        #expect(extended.event(onUTC:21_005)?.entry == second.entry)
        #expect(extended.event(onUTC:21_005)?.leaderboardID != second.leaderboardID)
        #expect(throws:ClassicForumChallengeCalendarError.invalidManifest) { try initial.appending(original) }
    }


    @Test func nativeDailySessionRestoresExactLogAndRecordsOnlyVerifiedDailyResult() throws {
        let (calendar,base) = try leaderboardFixture()
        let event = try #require(calendar.scheduledEvent(onUTC:21_000))
        var run = try ClassicForumChallengeSession(calendar:calendar,onUTC:21_000,base:base)
        // Use a real accepted live skill assignment; the checkpoint must replay
        // it rather than trusting saved mutable state or a client score.
        while run.simulation.lemmings.first?.action != .walking && run.simulation.tickCount < 200 { _ = run.tick() }
        let lemming = try #require(run.simulation.lemmings.first?.id)
        #expect(run.assign(.floater,to:lemming) == .assigned)
        for _ in 0..<5 { _ = run.tick() }
        let captured = run.checkpoint
        var restored = try ClassicForumChallengeSession.restoring(captured,calendar:calendar,base:base)
        #expect(restored.attemptID == run.attemptID)
        #expect(restored.simulation == run.simulation)
        #expect(restored.checkpoint == captured)
        var ledger = ClassicForumChallengeLedger()
        #expect(throws:ClassicForumChallengeSessionError.incomplete) { try restored.finish(calendar:calendar,ledger:&ledger) }
        #expect(ledger.records(for:event).isEmpty)
        while !restored.simulation.isComplete { _ = restored.tick() }
        let verified = try restored.finish(calendar:calendar,ledger:&ledger)
        #expect(verified.score.totalSkills == 1)
        #expect(verified.score.saved == restored.simulation.savedCount)
        #expect(verified.finalStateHash == ClassicDOSReplayRecorder.stateHash(of:restored.simulation))
        #expect(ledger.records(for:event).count == 1)
        let priorID = restored.attemptID
        try restored.restart()
        #expect(restored.attemptID != priorID && restored.event == event)
        #expect(restored.simulation.tickCount == 0 && restored.simulation.challengeUsage?.total == 0)
        #expect(base.challengeRules == nil && base.tickCount == 0)
        let wrong = ClassicForumChallengeCheckpoint(leaderboardID:event.leaderboardID,utcDay:21_001,
            attemptID:captured.attemptID,mode:captured.mode,tick:captured.tick,events:captured.events)
        #expect(throws:ClassicForumChallengeSessionError.wrongEvent) {
            try ClassicForumChallengeSession.restoring(wrong,calendar:calendar,base:base)
        }
        let forged = ClassicForumChallengeCheckpoint(leaderboardID:event.leaderboardID,utcDay:21_000,
            attemptID:captured.attemptID,mode:captured.mode,tick:captured.tick,
            events:[.init(tick:1,action:.nuke,afterTick:true)])
        #expect(throws:ClassicForumChallengeSessionError.malformedCheckpoint) {
            try ClassicForumChallengeSession.restoring(forged,calendar:calendar,base:base)
        }
    }


    @Test func expandedPoolRetainsAllV1AndRotatesEveryCertifiedFamilyWithDistinctLeaderboards() throws {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("Documentation/ForumChallenges")
        func read(_ name: String) throws -> [ClassicForumChallengeEntry] {
            try JSONDecoder().decode([ClassicForumChallengeEntry].self,from:Data(contentsOf:folder.appendingPathComponent(name)))
        }
        let v1 = try read("Classic-catalogue-v1.json"), v2 = try read("Classic-catalogue-v2.json")
        #expect(v1.count == 34 && v2.count == 99)
        #expect(v1.allSatisfy { v2.contains($0) })
        #expect(Set(v2.map(\.family)).count == 28)
        #expect(Set(v2.prefix(28).map(\.family)).count == 28)
        #expect(Set(v2.map { $0.levelFingerprint + $0.rulesFingerprint }).count == 99)
        let calendar = try ClassicForumChallengeCalendar(edition:"expanded-proof-v2",firstUTCDay:21_000,entries:v2)
        var boards = Set<String>()
        for day in 21_000..<21_099 {
            let event = try #require(calendar.scheduledEvent(onUTC:day))
            #expect(boards.insert(event.leaderboardID).inserted)
        }
        #expect(calendar.scheduledEvent(onUTC:21_099) == nil)
        #expect(v2.filter { $0.family == "left-only" }.count == 5)
        let fixed = try #require(v2.first { $0.family == "fixed-release" })
        #expect(fixed.rank == "Taxing" && fixed.number == 23 && fixed.rules.fixedReleaseRate == 40 && fixed.provenSaved == 80)
    }

}
