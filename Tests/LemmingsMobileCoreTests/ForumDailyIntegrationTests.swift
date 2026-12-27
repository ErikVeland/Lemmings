import Foundation
import Testing
import NxlvKit
@testable import LemmingsMobileCore

struct ForumDailyIntegrationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_DOS_PATH"] != nil && ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"] != nil))
    func realDOSStartResumeFinishAndSeparateArchive() async throws {
        // The original game data is user-provided, not included in this test.
        guard let source = ProcessInfo.processInfo.environment["FORUM_DOS_PATH"],
              let manifestPath = ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"] else { return }
        let data = try Data(contentsOf: URL(fileURLWithPath: manifestPath))
        let schedule = try MobileForumDaily.schedule(data: data)
        #expect(schedule.seasons.first?.entries.count == 99)
        let day = MobileForumDaily.firstUTCDay
        let calendar = try #require(schedule.calendar(onUTC: day))
        let event = try #require(calendar.scheduledEvent(onUTC: day))
        #expect(event.entry.family == "one-each")
        #expect(event.entry.rank == "Fun")
        #expect(event.entry.number == 1)
        #expect(schedule.event(onUTC: day + 99)?.entry == event.entry)
        #expect(schedule.event(onUTC: day + 99)?.leaderboardID != event.leaderboardID)
        #expect(throws: ClassicForumChallengeCalendarError.invalidManifest) {
            try MobileForumDaily.schedule(data: data + Data([0]))
        }

        let library = try ClassicMobileLibrary(directory: URL(fileURLWithPath: source))
        let original = try library.loadLevel(at: 0)
        let session = try #require(try library.loadForumDaily(calendar: calendar, day: day).session as? ClassicMobileSession)
        #expect(original.session.levelIdentifier != session.levelIdentifier)
        #expect(session.snapshot.skills.allSatisfy { $0.count == 1 })
        #expect(session.snapshot.attemptScore == nil)
        #expect(session.extraSkillChoices.isEmpty)
        #expect(!session.beginEndRun())
        #expect(try session.replayDocument() == nil)
        #expect(session.actionReplayInitial == nil)

        for _ in 0..<60 { session.tick() }
        let digger = try #require(ClassicSkill.allCases.firstIndex(of: .digger))
        #expect(session.assign(control: digger, to: 0))
        #expect(session.snapshot.skills[digger].count == 0)
        #expect(!session.assign(control: digger, to: 0))
        for _ in 0..<60 { session.tick() }

        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let archive = MobileForumDailyArchive(directory: temporary.appendingPathComponent("forum"))
        let store = archive.checkpointStore(for: event)
        let attempt = UUID()
        let saved = try MobileCheckpointEnvelope(runID: attempt, engine: session.engineIdentifier,
            engineFingerprint: session.engineFingerprint, levelIdentifier: session.levelIdentifier,
            levelIndex: session.levelIndex, levelFingerprint: session.levelFingerprint, tick: session.snapshot.tick,
            selectedControl: digger, camera: .init(origin: .init(x: 0, y: 0), zoom: 1),
            payload: session.checkpointPayload(), owner: "fixture")
        try await store.save(saved)
        let reloaded = try #require(try await store.load(owner: "fixture", scope: nil))
        let restored = try #require(try library.loadForumDaily(calendar: calendar, day: day).session as? ClassicMobileSession)
        let otherCalendar = try #require(schedule.calendar(onUTC: day + 99))
        let other = try #require(try library.loadForumDaily(calendar: otherCalendar, day: day + 99).session as? ClassicMobileSession)
        #expect(throws: MobileSessionError.invalidCheckpoint) { try other.restoreCheckpointPayload(reloaded.payload) }
        try restored.restoreCheckpointPayload(reloaded.payload)
        #expect(restored.snapshot == session.snapshot)
        #expect(try JSONDecoder().decode(ClassicForumChallengeCheckpoint.self, from: restored.checkpointPayload()) ==
                JSONDecoder().decode(ClassicForumChallengeCheckpoint.self, from: session.checkpointPayload()))
        for _ in 0..<1000 where !restored.snapshot.isComplete { restored.tick() }
        #expect(restored.snapshot.didWin)
        let mixed = try #require(try ForumMixedSeason(edition: calendar.edition, firstUTCDay: day,
            endExclusiveUTCDay: day + 1, orderedEntries: [.classic(event.entry)]).event(onUTC:day))
        let record = try archive.recordFinish(restored, onlineEvent:mixed)
        #expect(try archive.onlineOutbox().consent == .undecided)
        #expect(try archive.onlineOutbox().pendingCount == 0)
        try archive.setOnlineConsent(true)
        #expect(try archive.onlineOutbox().pendingCount == 0) // no historical bulk
        #expect(try archive.recordFinish(restored, onlineEvent:mixed) == record)
        let reopened = MobileForumDailyArchive(directory:temporary.appendingPathComponent("forum"))
        #expect(try reopened.onlineOutbox().needsIdentity)
        #expect(try reopened.onlineOutbox().nextOperation == nil)
        #expect(throws: ForumOnlineError.invalidIdentity) { try ForumOnlineIdentity(initials:"ab") }
        #expect(throws: ForumOnlineError.invalidIdentity) { try ForumOnlineIdentity(initials:"ABCD") }
        #expect(throws: ForumOnlineError.invalidIdentity) { try ForumOnlineIdentity(initials:"AB",country:"IL") }
        #expect(ForumOnlineIdentity.countryCodes.count == 248)
        try reopened.setOnlineIdentity(.init(initials:"ABC"))
        let operation = try #require(try archive.onlineOutbox().nextOperation)
        guard case .submit(let request) = operation else { Issue.record("Expected queued submission"); return }
        #expect(request.initials == "ABC")
        #expect(request.country == nil)
        let json = try #require(try JSONSerialization.jsonObject(with:operation.body()) as? [String:Any])
        #expect(json["country"] is NSNull)
        #expect(json["claimSecret"] as? String == request.claimSecret.uuidString.lowercased())
        #expect(Set(json.keys) == Set(["proof","claimSecret","initials","country"]))
        #expect(operation.path == "/lemmings-challenges/v1/submissions")
        let proofJson = try #require(json["proof"] as? [String:Any])
        #expect(proofJson["score"] == nil)
        #expect(proofJson["profileID"] == nil)
        #expect(request.proof.canonicalChallengeID == event.leaderboardID)
        #expect(request.proof.proofDigest == record.proofDigest)
        #expect(request.proof.actionLog == .classic(record.events))
        #expect(try archive.recordFinish(restored, onlineEvent:mixed) == record)
        #expect(try archive.onlineOutbox().pendingCount == 1)
        try archive.acknowledgeOnline(operation,receipt:.init(outcome:.accepted,changed:true))
        #expect(try archive.onlineOutbox().pendingCount == 0)
        try archive.setOnlineConsent(false)
        let revoke = try #require(try reopened.onlineOutbox().nextOperation)
        guard case .withdraw(let withdrawal) = revoke else { Issue.record("Expected durable withdrawal"); return }
        #expect(withdrawal.claimSecret == request.claimSecret)
        #expect(withdrawal.challengeID == request.proof.canonicalChallengeID)
        #expect(throws: ForumOnlineError.invalidReceipt) {
            try archive.acknowledgeOnline(operation,receipt:.init(outcome:.accepted,changed:true))
        }
        #expect(try archive.recordFinish(restored, onlineEvent:mixed) == record)
        #expect(try archive.onlineOutbox().pendingCount == 1)
        try reopened.acknowledgeOnline(revoke,receipt:.init(outcome:.withdrawn,changed:true))
        #expect(try reopened.onlineOutbox().pendingCount == 0)
        #expect(try reopened.onlineOutbox().identity == nil)
        #expect(try ForumOnlineBoardQuery.worldwide(challengeID:event.leaderboardID).path().hasPrefix("/lemmings-challenges/v1/boards/"))
        #expect(try ForumOnlineBoardQuery.country(challengeID:event.leaderboardID,code:"AU").path().hasSuffix("/country/AU"))
        #expect(throws: ForumOnlineError.invalidIdentity) { try ForumOnlineBoardQuery.country(challengeID:event.leaderboardID,code:"IL").path() }
        #expect(ForumOnlinePresentation.identity("ABC",country:nil)?.country == nil)
        #expect(ForumOnlinePresentation.adding("D",to:"ABC") == "ABC")
        #expect(ForumOnlinePresentation.adding("a",to:"A") == "A")
        #expect(!ForumOnlinePresentation.countries(group:"I").contains("IL"))
        #expect(ForumOnlinePresentation.countries(group:"A").contains("AU"))
        #expect(ForumOnlineBoardState.unavailable.details(country:nil).contains { $0.contains("not connected") })
        let worldwide1=try ForumOnlinePublicRow(rank:1,boardToken:"fixture-token-a",initials:"ABC",country:nil,result:.classic(record.score))
        let worldwide2=try ForumOnlinePublicRow(rank:2,boardToken:"fixture-token-b",initials:"DEF",country:"AU",result:.classic(record.score))
        let local1=try ForumOnlinePublicRow(rank:1,boardToken:"fixture-token-b",initials:"DEF",country:"AU",result:.classic(record.score))
        let encoder=JSONEncoder()
        func response(_ rows:[ForumOnlinePublicRow])throws->ForumOnlineBoardResponse {
            let body=try JSONSerialization.jsonObject(with:encoder.encode(rows))
            return try JSONDecoder().decode(ForumOnlineBoardResponse.self,from:JSONSerialization.data(withJSONObject:["challengeID":event.leaderboardID,"standings":body]))
        }
        let world=try response([worldwide1,worldwide2]).presentation(for:.worldwide(challengeID:event.leaderboardID))
        let countryBoard=try response([local1]).presentation(for:.country(challengeID:event.leaderboardID,code:"AU"))
        #expect(world.details(country:nil).count == 2)
        #expect(countryBoard.details(country:"AU").first?.hasPrefix("1. DEF") == true)
        #expect(throws: ForumOnlineError.invalidEvidence) {
            try response([worldwide2]).presentation(for:.country(challengeID:event.leaderboardID,code:"AU"))
        }
        #expect(throws: ForumOnlineError.invalidEvidence) {
            try response([worldwide1,worldwide2]).presentation(for:.country(challengeID:event.leaderboardID,code:"AU"))
        }
        #expect(record.score.saved == 10)
        #expect(record.score.totalSkills == 1)
        #expect(record.score.ticks == event.entry.provenTicks)
        #expect(record.finalStateHash == event.entry.finalStateHash)
        #expect(try archive.loadLedger().personalBest(for:event) == record)
        #expect(try archive.loadLedger().personalBest(for: #require(schedule.event(onUTC: day + 1))) == nil)
        try await store.retire(runID: attempt)
        #expect(try await store.load(owner: "fixture", scope: nil) == nil)
        #expect(original.session.snapshot.tick == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_L2_ROOT"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_L2_FIXTURES"] != nil))
    @MainActor func realL2FrontendDailyStartResumeAndVerify() throws {
        let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_L2_ROOT"]))
        let fixtures = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_L2_FIXTURES"]))
        let source = try Lemmings2ForumSource(root: root, index: 50)
        let witness = try JSONDecoder().decode(Lemmings2ReplayWitness.self,
            from: Data(contentsOf: fixtures.appendingPathComponent("highland-01.json")))
        let raw = Lemmings2Runtime.Skill.twister.rawValue
        let rules = Lemmings2ForumRules(goal: .gold, metric: .specifiedSkill, maximum: 1, specifiedSkill: raw)
        let entry = try Lemmings2ForumSession.certify(source: source, rules: rules, witness: witness)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let library = try Lemmings2MobileLibrary(directory: root, storage: .init(directory: temporary.appendingPathComponent("campaign")))
        let ordinary = try library.loadLevel(at: 50, population: 60)
        let initialProgress = library.legacyClearedIndices
        let archive = MobileForumDailyArchive(directory: temporary.appendingPathComponent("daily"))
        let day = MobileForumDaily.firstUTCDay
        let event = try Lemmings2ForumEvent(edition: "l2-ui-test", utcDay: day, entry: entry, source: source)
        var session = try #require(try library.loadForumDaily(entry: entry, day: day, edition: event.edition).session as? Lemmings2MobileSession)
        #expect(session.levelIdentifier == event.leaderboardID)
        #expect(session.snapshot.total == 60)
        #expect(session.snapshot.required == 60 - source.level.allowedLossesForGold)
        #expect(!session.supportsRewind)
        #expect(session.extraSkillChoices.isEmpty)
        #expect(session.actionCapture() == nil)
        #expect(session.snapshot.attemptScore == nil)
        #expect(session.forumAllowsNuke)
        let twister = try #require(session.initialRuntime.configuration.skills.firstIndex(where: { $0.rawValue == raw }))
        #expect(session.snapshot.skills[twister].count == 1)
        for command in witness.timedEvents() {
            while session.snapshot.tick < command.tick { session.tick() }
            #expect(session.snapshot.tick == command.tick)
            switch command.event {
            case let .assign(skill, actor):
                let slot = try #require(session.initialRuntime.configuration.skills.firstIndex(where: { $0.rawValue == skill }))
                #expect(session.assign(control: slot, to: actor))
                if skill == raw {
                    #expect(session.snapshot.skills[slot].count == 0)
                    #expect(!session.assign(control: slot, to: actor))
                    let payload = try session.checkpointPayload()
                    let other = try #require(try library.loadForumDaily(entry: entry, day: day + 1, edition: event.edition).session as? Lemmings2MobileSession)
                    #expect(throws: Lemmings2ForumError.invalidInput) { try other.restoreCheckpointPayload(payload) }
                    let restored = try #require(try library.loadForumDaily(entry: entry, day: day, edition: event.edition).session as? Lemmings2MobileSession)
                    try restored.restoreCheckpointPayload(payload)
                    #expect(restored.snapshot == session.snapshot)
                    #expect(!restored.stepBackward())
                    #expect(!restored.undoEndRun())
                    session = restored
                }
            case let .aim(x,y,held): session.setAim(at: .init(x: Double(x), y: Double(y)), held: held)
            case let .fan(x,y,active): session.setFan(at: .init(x: Double(x), y: Double(y)), active: active)
            case let .machine(x,y), let .chain(x,y): #expect(session.interact(at: .init(x: Double(x), y: Double(y))))
            case .releasePointer: session.releasePointerInput()
            case .nuke: #expect(session.beginEndRun())
            case .bonusSkill: Issue.record("Unqualified bonus in original witness")
            }
        }
        while session.snapshot.tick < witness.expectedTicks && !session.isSimulationComplete { session.tick() }
        #expect(session.snapshot.didWin)
        #expect(session.snapshot.saved == 60)
        let mixed = try #require(try ForumMixedSeason(edition:event.edition,firstUTCDay:day,endExclusiveUTCDay:day+1,
            orderedEntries:[.lemmings2(entry)]).event(onUTC:day))
        try archive.setOnlineConsent(true)
        let record = try archive.recordFinish(session, onlineEvent:mixed)
        #expect(try archive.onlineOutbox().needsIdentity)
        try archive.setOnlineIdentity(.init(initials:"L",country:"AU"))
        guard case .submit(let request) = try archive.onlineOutbox().nextOperation else { Issue.record("Missing L2 proof"); return }
        #expect(request.proof.actionLog == .lemmings2(record.checkpoint.events))
        #expect(request.proof.sourceHash == entry.sourceFingerprint)
        #expect(request.proof.rulesHash == entry.rulesFingerprint)
        #expect(request.proof.finalTick == record.score.ticks)
        #expect(record.score == entry.proven)
        #expect(record.finalStateHash == entry.finalStateHash)
        #expect(try archive.loadL2Ledger().personalBest(for: event) == record)
        #expect(ordinary.session.snapshot.tick == 0)
        #expect(library.legacyClearedIndices == initialProgress)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_NEO_ROOT"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"] != nil))
    @MainActor func realNeoFrontendDailyStartResumeAndVerify() throws {
        let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_NEO_ROOT"]))
        let catalogue = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"]))
        let entries = try JSONDecoder().decode([NeoLemmixForumEntry].self, from: Data(contentsOf: catalogue.appendingPathComponent("Neo-catalogue-v1.json")))
        let entry = try #require(entries.first(where: { $0.rules.metric == .totalSkills && $0.title == "Just dig!" }))
        let source = try NeoLemmixForumSource(pack: entry.pack, relativePath: entry.relativePath,
            levelURL: root.appendingPathComponent("levels/Original_Lemmings/Lemmings").appendingPathComponent(entry.relativePath),
            stylesRoot: root.appendingPathComponent("styles"))
        let day = MobileForumDaily.firstUTCDay
        let event = try NeoLemmixForumEvent(edition: "neo-ui-test", utcDay: day, entry: entry, source: source)
        let controls = NeoLemmixSkill.allCases.filter { source.pristine.configuration.skills[$0] != nil }
        let digger = try #require(controls.firstIndex(of: .digger))
        func create(day: Int) throws -> NeoLemmixMobileSession {
            let e = try NeoLemmixForumEvent(edition: event.edition, utcDay: day, entry: entry, source: source)
            let session = NeoLemmixMobileSession(simulation: source.pristine, controls: controls, engineFingerprint: "test",
                levelIdentifier: e.leaderboardID, levelIndex: 0, levelFingerprint: source.fingerprint)
            try session.beginForumAttempt(source: source, event: e)
            return session
        }
        let session = try create(day: day)
        #expect(session.snapshot.skills[digger].count == 1)
        #expect(!session.beginEndRun())
        #expect(!session.supportsRewind)
        #expect(session.extraSkillChoices.isEmpty)
        #expect(session.actionCapture() == nil)
        var base = source.pristine
        while base.lemmings.first(where: { $0.isActive && $0.action == .walking }) == nil { _ = base.tick(); session.tick() }
        let actor = try #require(base.lemmings.first(where: { $0.isActive && $0.action == .walking }))
        #expect(session.assign(control: digger, to: actor.id))
        #expect(!session.assign(control: digger, to: actor.id))
        #expect(session.snapshot.skills[digger].count == 0)
        for _ in 0..<100 { session.tick() }
        let payload = try session.checkpointPayload()
        let restored = try create(day: day)
        try restored.restoreCheckpointPayload(payload)
        #expect(restored.snapshot == session.snapshot)
        let other = try create(day: day + 1)
        #expect(throws: NeoLemmixForumError.invalidInput) { try other.restoreCheckpointPayload(payload) }
        while !restored.isSimulationComplete && restored.snapshot.tick < 2000 { restored.tick() }
        #expect(restored.snapshot.didWin)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let archive = MobileForumDailyArchive(directory: tmp)
        let mixed = try #require(try ForumMixedSeason(edition:event.edition,firstUTCDay:day,endExclusiveUTCDay:day+1,
            orderedEntries:[.neoLemmix(entry)]).event(onUTC:day))
        try archive.setOnlineConsent(true)
        let record = try archive.recordFinish(restored, onlineEvent:mixed)
        try archive.setOnlineIdentity(.init(initials:"N"))
        guard case .submit(let request) = try archive.onlineOutbox().nextOperation else { Issue.record("Missing Neo proof"); return }
        #expect(request.proof.actionLog == .neoLemmix(record.checkpoint.commands))
        #expect(record.score == entry.proven)
        #expect(record.proofDigest == entry.proofDigest)
        #expect(try archive.loadNeoLemmixLedger().personalBest(for: event) == record)
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_L3_ROOT"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_L3_FIXTURES"] != nil))
    @MainActor func realChroniclesFrontendDailyStartResumeAndVerify() throws {
        let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_L3_ROOT"]))
        let fixtures = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_L3_FIXTURES"]))
        let source = try Lemmings3ForumSource(root: root, number: 2)
        let witness = try JSONDecoder().decode(Lemmings3ForumWitness.self, from: Data(contentsOf: fixtures.appendingPathComponent("002.json")))
        let rules = Lemmings3ForumRules(metric: .toolStarts, maxActions: 3, maxToolStarts: 3, minimumSaved: 12, minimumSurvivors: 22)
        let entry = try Lemmings3ForumSession.certify(source: source, rules: rules, witness: witness)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let library = try Lemmings3MobileLibrary(directory: root, storage: .init(directory: tmp.appendingPathComponent("campaign")))
        let prior = library.legacyClearedIndices
        let day = MobileForumDaily.firstUTCDay
        let event = try Lemmings3ForumEvent(edition: "chronicles-ui-test", utcDay: day, entry: entry, source: source)
        func create(day: Int) throws -> Lemmings3MobileSession {
            let content = try library.loadForumDaily(entry: entry, day: day, edition: event.edition)
            return try #require(content.session as? Lemmings3MobileSession)
        }
        var session = try create(day: day)
        #expect(session.snapshot.required == 12)
        #expect(!session.supportsRewind)
        #expect(!session.beginEndRun())
        #expect(session.actionCapture() == nil)
        for (index, input) in witness.inputs.enumerated() {
            while session.snapshot.tick < input.tick { session.tick() }
            let actor = try #require(input.lemming)
            let direction = try #require(input.direction.flatMap(Lemmings3Runtime.Direction.init(rawValue:)))
            #expect(session.useTool(direction: direction, to: actor))
            if index == 0 {
                let saved = try session.checkpointPayload()
                let other = try create(day: day + 1)
                #expect(throws: Lemmings3ForumError.invalidInput) { try other.restoreCheckpointPayload(saved) }
                let restored = try create(day: day)
                try restored.restoreCheckpointPayload(saved)
                #expect(restored.snapshot == session.snapshot)
                session = restored
            }
        }
        while !session.isSimulationComplete && session.snapshot.tick < witness.expected.ticks { session.tick() }
        #expect(session.snapshot.didWin)
        #expect(session.snapshot.saved == 12)
        #expect(session.campaignSurvivors == 22)
        let archive = MobileForumDailyArchive(directory: tmp.appendingPathComponent("daily"))
        let mixed = try #require(try ForumMixedSeason(edition:event.edition,firstUTCDay:day,endExclusiveUTCDay:day+1,
            orderedEntries:[.chronicles(entry)]).event(onUTC:day))
        try archive.setOnlineConsent(true)
        let result = try archive.recordFinish(session, onlineEvent:mixed)
        try archive.setOnlineIdentity(.init(initials:"C"))
        guard case .submit(let request) = try archive.onlineOutbox().nextOperation else { Issue.record("Missing Chronicles proof"); return }
        #expect(request.proof.actionLog == .chronicles(result.checkpoint.inputs))
        #expect(result.score == entry.proven)
        #expect(result.finalStateHash == entry.finalStateHash)
        #expect(try archive.loadLemmings3Ledger().personalBest(for: event) == result)
        #expect(library.legacyClearedIndices == prior)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"] != nil))
    func pinnedMixedScheduleMatchesAllNativeEntryIDs() throws {
        let classic = try Data(contentsOf: URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"])))
        let dir = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"]))
        let l2 = try Data(contentsOf: dir.appendingPathComponent("L2-catalogue-v1.json"))
        let neo = try Data(contentsOf: dir.appendingPathComponent("Neo-catalogue-v1.json"))
        let chronicles = try Data(contentsOf: dir.appendingPathComponent("Chronicles-app-native-v1.json"))
        let calendar = try MobileForumDaily.mixedSchedule(classic: classic, l2: l2, neo: neo, chronicles: chronicles)
        let first = MobileForumDaily.firstUTCDay
        #expect(calendar.seasons.first?.orderedEntries.count == 156)
        for (offset, engine) in ForumChallengeVariant.Engine.allCases.enumerated() {
            let event = try #require(calendar.event(onUTC: first + offset))
            #expect(event.variant.engine == engine)
            #expect(!MobileForumDaily.mixedTitle(event).isEmpty)
            #expect(!MobileForumDaily.mixedRules(event).isEmpty)
        }
        #expect(throws: ForumMixedCalendarError.invalidManifest) {
            try MobileForumDaily.mixedSchedule(classic: classic, l2: l2, neo: neo, chronicles: chronicles + Data([0]))
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let progression = temp.appendingPathComponent("Progression")
        let mixed = progression.appendingPathComponent("ForumMixed")
        try FileManager.default.createDirectory(at: mixed, withIntermediateDirectories: true)
        try classic.write(to: progression.appendingPathComponent("forum-daily-v2.json"))
        try l2.write(to: mixed.appendingPathComponent("L2-catalogue-v1.json"))
        try neo.write(to: mixed.appendingPathComponent("Neo-catalogue-v1.json"))
        try chronicles.write(to: mixed.appendingPathComponent("Chronicles-app-native-v1.json"))
        #if !FORUM_MIXED_CHALLENGES
        #expect(try MobileForumDaily.activeSchedule(resources: temp).event(onUTC: first + 1)?.variant.engine == .classic)
        #endif
        let marker = mixed.appendingPathComponent("candidate-activation-v1.txt")
        try Data((MobileForumDaily.mixedEdition + "\n").utf8).write(to: marker)
        #expect(try MobileForumDaily.activeSchedule(resources: temp).event(onUTC: first + 1)?.variant.engine == .lemmings2)
        try Data([0]).write(to: mixed.appendingPathComponent("L2-catalogue-v1.json"))
        #expect(throws: ForumMixedCalendarError.invalidManifest) { try MobileForumDaily.activeSchedule(resources: temp) }

    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_EXPANSION_ROOT"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_EXPANSION_FIXTURES"] != nil))
    func expandedCalendarPreservesAllPastIDsAndStartsExactSources() async throws {
        let env = ProcessInfo.processInfo.environment
        let dir = URL(fileURLWithPath: try #require(env["FORUM_CATALOGUE_DIR"]))
        func read(_ file: String) throws -> Data { try Data(contentsOf: dir.appendingPathComponent(file)) }
        let classic = try Data(contentsOf: URL(fileURLWithPath: try #require(env["FORUM_MANIFEST_PATH"])))
        let base = try MobileForumDaily.mixedSchedule(classic: classic, l2: read("L2-catalogue-v1.json"),
            neo: read("Neo-catalogue-v1.json"), chronicles: read("Chronicles-app-native-v1.json"))
        let expansions = try read("Classic-expansions-v1.json")
        let historical = try read("Classic-historical-v1.json")
        let entries = try JSONDecoder().decode([ClassicForumChallengeEntry].self, from: expansions)
        let historic = try JSONDecoder().decode([ClassicForumChallengeEntry].self, from: historical)
        let cutover = MobileForumDaily.firstUTCDay + 37
        let expanded = try MobileForumDaily.expandedSchedule(base: base, expansions: expansions,
            historical: historical, fromUTCDay: cutover)
        for day in MobileForumDaily.firstUTCDay..<cutover {
            #expect(expanded.event(onUTC: day) == base.event(onUTC: day))
        }
        let total = 156 + entries.count + historic.count
        let rotation = (cutover..<cutover + total).compactMap { expanded.event(onUTC: $0) }
        #expect(rotation.count == total)
        #expect(Set(rotation.map { $0.variant.id }).count == total)
        #expect(Set(rotation.map { $0.leaderboardID }).count == total)
        #expect(expanded.event(onUTC: cutover)?.edition == MobileForumDaily.expandedEdition)
        #expect(expanded.event(onUTC: cutover + total)?.variant == rotation.first?.variant)
        #expect(throws: ForumMixedCalendarError.invalidManifest) {
            try MobileForumDaily.expandedSchedule(base: base, expansions: expansions + Data([0]),
                historical: historical, fromUTCDay: cutover)
        }
        #expect(throws: ForumMixedCalendarError.invalidManifest) {
            try MobileForumDaily.expandedSchedule(base: base, expansions: expansions,
                historical: historical, fromUTCDay: MobileForumDaily.firstUTCDay)
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let progress = temp.appendingPathComponent("Progression")
        let mixed = progress.appendingPathComponent("ForumMixed")
        try FileManager.default.createDirectory(at: mixed, withIntermediateDirectories: true)
        try classic.write(to:progress.appendingPathComponent("forum-daily-v2.json"))
        for file in ["L2-catalogue-v1.json","Neo-catalogue-v1.json","Chronicles-app-native-v1.json",
                     "Classic-expansions-v1.json","Classic-historical-v1.json"] {
            try read(file).write(to:mixed.appendingPathComponent(file))
        }
        let marker = mixed.appendingPathComponent("candidate-activation-v2.txt")
        try Data((MobileForumDaily.expandedEdition + ":" + String(cutover) + "\n").utf8).write(to: marker)
        #expect(try MobileForumDaily.activeSchedule(resources: temp).event(onUTC: cutover) == rotation.first)
        try Data((MobileForumDaily.mixedEdition + "\n").utf8).write(to: mixed.appendingPathComponent("candidate-activation-v1.txt"))
        #expect(throws: ForumMixedCalendarError.invalidManifest) { try MobileForumDaily.activeSchedule(resources: temp) }

        let root = URL(fileURLWithPath: try #require(env["FORUM_EXPANSION_ROOT"]))
        let fixtureRoot = URL(fileURLWithPath: try #require(env["FORUM_EXPANSION_FIXTURES"]))
        let cases: [(String,String,String,Int)] = [
            ("classic-dos-onml","oh_no_more_lemmings_dos-1991-11-14_2232","Tame",2),
            ("classic-dos-xmas-1991","xmas_dos_XmasLemmingsV1.9","Xmas",1),
            ("classic-native-mac-holiday-1993","holiday_native_1993","Flurry",1),
            ("classic-native-mac-holiday-1994","holiday_native_1994","Frost",1)
        ]
        let archive = MobileForumDailyArchive(directory: temp.appendingPathComponent("private-ledger"))
        try archive.setOnlineConsent(true)
        let original = try ClassicMobileLibrary(directory: root.appendingPathComponent("lemmings_dos_1991-07-30"))
        for (engine,folder,rank,number) in cases {
            let match = entries.first { candidate in
                candidate.engine == engine && candidate.rank == rank && candidate.number == number && candidate.family == "speed"
            }
            let entry = try #require(match)
            let mixedEvent = try #require(rotation.first(where: { $0.variant.id == entry.id }))
            let calendar = try #require(mixedEvent.classicCalendar())
            let event = try #require(calendar.scheduledEvent(onUTC: mixedEvent.utcDay))
            let title = try #require(entry.sourceTitle)
            let library = try ClassicMobileLibrary(directory: root.appendingPathComponent(folder))
            #expect(throws: (any Error).self) { try original.loadForumDaily(calendar: calendar, day: mixedEvent.utcDay) }
            let session = try #require(try library.loadForumDaily(calendar: calendar, day: mixedEvent.utcDay).session as? ClassicMobileSession)
            let fixture = fixtureRoot.appendingPathComponent(title.rawValue)
                .appendingPathComponent(String(format: "%@-%02d.json", rank.lowercased(), number))
            let replay = try JSONDecoder().decode(ClassicDOSReplay.self, from: Data(contentsOf: fixture))
            #expect(!session.beginEndRun())
            #expect(session.extraSkillChoices.isEmpty)
            for command in replay.events {
                #expect(command.afterTick == true)
                while session.snapshot.tick < command.tick && !session.snapshot.isComplete { session.tick() }
                #expect(session.snapshot.tick == command.tick)
                switch command.action {
                case let .assign(actor,skill):
                    let control = try #require(ClassicSkill.allCases.firstIndex(of: skill))
                    #expect(session.assign(control: control, to: actor))
                case let .releaseRate(rate):
                    let current = try #require(session.snapshot.releaseRate)
                    if rate != current { #expect(session.adjustReleaseRate(by: rate-current)) }
                case .nuke,.bonusSkill: Issue.record("Forbidden command")
                }
            }
            while !session.snapshot.isComplete && session.snapshot.tick < entry.provenTicks { session.tick() }
            #expect(session.snapshot.didWin)
            let result = try archive.recordFinish(session,onlineEvent:mixedEvent)
            #expect(result.score.saved == entry.provenSaved)
            #expect(result.score.ticks == entry.provenTicks)
            #expect(result.finalStateHash == entry.finalStateHash)
            #expect(try archive.loadLedger().personalBest(for: event) == result)
        }
        #expect(try archive.onlineOutbox().pendingCount == cases.count)
        try archive.setOnlineIdentity(.init(initials:"XYZ",country:"AU"))
        var claims = Set<UUID>(), boards = Set<String>()
        while let operation = try archive.onlineOutbox().nextOperation {
            guard case .submit(let request) = operation else { Issue.record("Unanticipated withdrawal"); return }
            #expect(request.initials == "XYZ" && request.country == "AU")
            #expect(claims.insert(request.claimSecret).inserted)
            #expect(boards.insert(request.proof.canonicalChallengeID).inserted)
            try archive.acknowledgeOnline(operation,receipt:.init(outcome:.accepted,changed:true))
        }
        #expect(claims.count == cases.count)
        try archive.setOnlineConsent(false)
        #expect(try archive.onlineOutbox().pendingCount == cases.count)
        try archive.setOnlineConsent(true)
        while let operation = try archive.onlineOutbox().nextOperation {
            guard case .withdraw(let request) = operation else { Issue.record("Withdrawal must come first"); return }
            #expect(claims.remove(request.claimSecret) != nil)
            #expect(boards.remove(request.challengeID) != nil)
            try archive.acknowledgeOnline(operation,receipt:.init(outcome:.withdrawn,changed:true))
        }
        #expect(claims.isEmpty && boards.isEmpty)
        #expect(try archive.onlineOutbox().consent == .enabled)
        #expect(try archive.onlineOutbox().identity == nil)
    }
}


@Suite struct ForumOnlineTransportTests {
    @Test func endpointCapabilityRejectsUnsafeOrigins() throws {
        _=try ForumOnlineEndpoint(httpsOrigin:"https://rankings.example.com")
        for bad in ["http://rankings.example.com","https://example.com/","https://example.com/path","https://example.com?x=y","https://example.com#x","https://a@example.com","https://example.com:443","https://EXAMPLE.com","https://localhost","https://example.com.evil.net\n"] {
            #expect(throws:ForumOnlineTransportError.invalidEndpoint) {try ForumOnlineEndpoint(httpsOrigin:bad)}
        }
        #expect(ForumOnlineEndpoint.configured()==nil)
    }
    @Test(.enabled(if:ProcessInfo.processInfo.environment["FORUM_HTTP_PORT"] != nil))
    func independentNativeOriginReceiptsAndBoards() async throws {
        let env=ProcessInfo.processInfo.environment
        let rawPort=try #require(env["FORUM_HTTP_PORT"])
        let port=try #require(UInt16(rawPort))
        let fixtures=URL(fileURLWithPath:try #require(env["FORUM_HTTP_FIXTURES"]))
        let http=ForumOnlineHTTP(endpoint:try .init(loopbackTestPort:port))
        let decoder=JSONDecoder()
        for index in 0..<9 {
            let raw=try Data(contentsOf:fixtures.appendingPathComponent("\(index).json"))
            let proof=try decoder.decode(ForumOnlineSubmission.self,from:raw).proof
            // Every attempt uses a fresh generated claim and synthetic label,
            // never an actual user profile or installed local outbox.
            var outbox=ForumOnlineOutbox();outbox.setConsent(true);try outbox.capture(proof)
            try outbox.setIdentity(.init(initials:"TST",country:"AU"))
            let op=try #require(outbox.nextOperation)
            let id=proof.canonicalChallengeID
            let accepted=try await http.perform(op)
            #expect(accepted == .init(outcome:.accepted,changed:true))
            let duplicate=try await http.perform(op)
            #expect(duplicate == .init(outcome:.unchanged,changed:false))
            try outbox.acknowledge(op,receipt:accepted)
            let world=try await http.board(.worldwide(challengeID:id))
            let country=try await http.board(.country(challengeID:id,code:"AU"))
            let other=try await http.board(.country(challengeID:id,code:"NZ"))
            guard case .verified(let rows)=world,case .verified(let countryRows)=country else {Issue.record("Missing verified rows");return}
            #expect(rows.count==1 && rows.first?.initials=="TST" && rows.first?.rank==1)
            #expect(countryRows==rows && other == .verified([]))
            outbox.setConsent(false)
            let revoke=try #require(outbox.nextOperation)
            let result=try await http.perform(revoke)
            #expect(result == .init(outcome:.withdrawn,changed:true))
            try outbox.acknowledge(revoke,receipt:result)
            await #expect(throws:ForumOnlineTransportError.revoked){try await http.perform(op)}
            let empty=try await http.board(.worldwide(challengeID:id))
            #expect(empty == .verified([]))
            #expect(outbox.pendingCount==0)
        }
        // A freshly persisted synthetic outbox survives reconstruction; a
        // corrupt but structurally valid proof is rejected by the real native
        // verifier without blocking the following valid completion.
        let raw=try Data(contentsOf:fixtures.appendingPathComponent("0.json"))
        let proof=try decoder.decode(ForumOnlineSubmission.self,from:raw).proof
        var altered=try #require(JSONSerialization.jsonObject(with:raw) as? [String:Any])
        var alteredProof=try #require(altered["proof"] as? [String:Any]);alteredProof["proofDigest"]=String(repeating:"0",count:64);altered["proof"]=alteredProof
        let invalid=try decoder.decode(ForumOnlineSubmission.self,from:JSONSerialization.data(withJSONObject:altered)).proof
        var outbox=ForumOnlineOutbox();outbox.setConsent(true);try outbox.capture(invalid);try outbox.capture(proof)
        try outbox.setIdentity(.init(initials:"PMP"))
        let temporary=FileManager.default.temporaryDirectory.appendingPathComponent("forum-pump-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:temporary)}
        let folder=temporary.appendingPathComponent("private-online-rankings")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(outbox).write(to:folder.appendingPathComponent("outbox-v1.json"))
        let archive=MobileForumDailyArchive(directory:temporary),pump=ForumOnlinePump(),endpoint=try ForumOnlineEndpoint(loopbackTestPort:port)
        #expect(try archive.onlineOutbox().pendingCount==2)
        await pump.kick(archive:archive,endpoint:endpoint)
        let after=try MobileForumDailyArchive(directory:temporary).onlineOutbox()
        #expect(after.pendingCount==0 && after.rejectedSubmissionCount==1)
        let visible=try await http.board(.worldwide(challengeID:proof.canonicalChallengeID))
        guard case .verified(let rows)=visible else {Issue.record("Missing pump row");return}
        #expect(rows.count==1 && rows.first?.initials=="PMP" && rows.first?.country==nil)
        try archive.setOnlineConsent(false)
        #expect(try archive.onlineOutbox().pendingCount==1)
        await pump.kick(archive:MobileForumDailyArchive(directory:temporary),endpoint:endpoint)
        #expect(try archive.onlineOutbox().pendingCount==0)
        let withdrawn=try await http.board(.worldwide(challengeID:proof.canonicalChallengeID))
        #expect(withdrawn == .verified([]))
    }
}

@Suite struct ForumProductionReadOnlyTests {
    @Test(.enabled(if:ProcessInfo.processInfo.environment["FORUM_LIVE_READ_ONLY"] == "1"))
    func actualNativeTLSReadOnlyBoardAndAggregateCapability()async throws {
        let env=ProcessInfo.processInfo.environment
        let folder=URL(fileURLWithPath:try #require(env["FORUM_CATALOGUE_DIR"]))
        let classic=try Data(contentsOf:URL(fileURLWithPath:try #require(env["FORUM_MANIFEST_PATH"])))
        func read(_ name:String)throws->Data {try Data(contentsOf:folder.appendingPathComponent(name))}
        let base=try MobileForumDaily.mixedSchedule(classic:classic,l2:read("L2-catalogue-v1.json"),neo:read("Neo-catalogue-v1.json"),chronicles:read("Chronicles-app-native-v1.json"))
        let schedule=try MobileForumDaily.expandedSchedule(base:base,expansions:read("Classic-expansions-v1.json"),historical:read("Classic-historical-v1.json"),fromUTCDay:20815)
        let today=try #require(ClassicForumChallengeCalendar.utcDay(Date()))
        let event=try #require(schedule.event(onUTC:today))
        let origin=try ForumOnlineEndpoint(httpsOrigin:"https://glasscode.academy")
        let client=ForumOnlineHTTP(endpoint:origin)
        let world=try await client.board(.worldwide(challengeID:event.leaderboardID))
        let country=try await client.board(.country(challengeID:event.leaderboardID,code:"AU"))
        guard case .verified=world,case .verified=country else{Issue.record("Native live board response invalid");return}
        var request=URLRequest(url:URL(string:"https://glasscode.academy/lemmings-api/v3/capabilities")!)
        request.setValue("UltimateLemmingsCounts/3",forHTTPHeaderField:"User-Agent")
        let (bytes,response)=try await URLSession(configuration:.ephemeral).data(for:request)
        let http=try #require(response as? HTTPURLResponse)
        let capability=try #require(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        #expect(http.statusCode==200 && http.url==request.url)
        #expect(Set(capability.keys)==["rescueEvents"] && capability["rescueEvents"] as? Int==1)
        print("PASS actual native TLS READ ONLY current board day \(today), independent AU view, aggregate v3 capability")
    }
}
