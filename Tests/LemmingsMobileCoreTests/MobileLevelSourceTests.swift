import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileLevelSourceTests {
    @Test func preparationFailureRemainsVisibleUntilTheNextRequest() {
        let level = MobileLevelSummary(index: 0, rank: "Classic", number: 1, title: "Level",
                                       origin: .official, packName: "Lemmings 2")
        let error = "The attempt was not saved."
        let progress: [LevelPersonalProgress?] = [nil, .notPlayed, .attempted, .finished]
        let verification: [LevelContentStatus?] = [nil, .complete, .playable, .preview, .beta, .unverified]
        for personal in progress {
            for engine in verification {
                for status in ["Loading...", error] {
                    #expect(level.selectionSubtitle(rankCount: 10, status: status,
                        personalProgress: personal, verificationStatus: engine) == status)
                }
            }
        }
        #expect(level.selectionSubtitle(rankCount: 10) == "Official / Lemmings 2\nClassic  1/10  Not played yet")
    }

    @Test func personalProgressAndEngineVerificationRemainIndependent() {
        let level = MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Just dig!",
                                       origin: .official, packName: "Lemmings")
        let progress: [(LevelPersonalProgress, String)] = [
            (.notPlayed, "Not played yet"), (.attempted, "Attempted"), (.finished, "Finished")
        ]
        let verification: [(LevelContentStatus, String)] = [
            (.complete, ""), (.playable, "\nEngine: Playable"), (.preview, "\nEngine: Preview"),
            (.beta, "\nEngine: Beta"), (.unverified, "\nEngine: Unverified")
        ]
        for (personal, label) in progress {
            #expect(personal.label == label)
            for (engine, warning) in verification {
                let subtitle = level.selectionSubtitle(rankCount: 30, personalProgress: personal,
                                                       verificationStatus: engine)
                let detail = level.selectionDetail(rankCount: 30, personalProgress: personal,
                                                   verificationStatus: engine)
                #expect(detail == "Fun  1/30  \(label)\(warning)")
                #expect(subtitle == "Official / Lemmings\n\(detail)")
                #expect(!subtitle.contains("Complete"))
            }
        }
    }

    @Test func unknownProgressDoesNotClaimTheLevelHasNeverBeenPlayed() {
        let level = MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Just dig!",
                                       origin: .official, packName: "Lemmings")
        #expect(level.selectionSubtitle(rankCount: 30, personalProgress: nil,
            verificationStatus: .complete) == "Official / Lemmings\nFun  1/30")
        #expect(level.selectionSubtitle(rankCount: 30, personalProgress: nil,
            verificationStatus: .unverified) == "Official / Lemmings\nFun  1/30\nEngine: Unverified")
        #expect(level.selectionDetail(rankCount: 30, personalProgress: .finished) == "Fun  1/30  Finished")
    }

    @Test func packSubtitlesHideCompleteVerificationAcrossEveryEngine() {
        let engines: [(LevelSourceEngine, String)] = [
            (.classic, "Classic"), (.neolemmix, "NeoLemmix"),
            (.lemmings2, "Lemmings 2"), (.lemmings3, "Lemmings 3")
        ]
        let verification: [(LevelContentStatus, String?)] = [
            (.complete, nil), (.playable, "Engine: Playable"), (.preview, "Engine: Preview"),
            (.beta, "Engine: Beta"), (.unverified, "Engine: Unverified")
        ]
        for (engine, name) in engines {
            for (status, warning) in verification {
                let pack = LevelCataloguePack(engine: engine, id: "original", name: "Lemmings",
                                              status: status, levels: [])
                let expected = warning.map { "\(name) / \($0)" } ?? name
                #expect(status.engineWarning == warning)
                #expect(pack.selectionSubtitle == expected)
                #expect(!pack.selectionSubtitle.contains("Complete"))
            }
        }
    }

    @Test func oldSummariesRemainReadableWithoutInventingAnOrigin() throws {
        let data = Data(#"{"index":0,"rank":"Fun","number":1,"title":"Just dig!"}"#.utf8)
        let level = try JSONDecoder().decode(MobileLevelSummary.self, from: data)
        #expect(level.origin == .unspecified)
        #expect(level.sourceLabel.isEmpty)
        #expect(level.title == "Just dig!")
        #expect(level.selectionSubtitle(rankCount: 30) == "Fun  1/30  Not played yet")
        #expect(level.selectionSubtitle(rankCount: 30, personalProgress: .finished,
            verificationStatus: .complete) == "Fun  1/30  Finished")
    }

    @Test func savedSourceSurvivesACollectionChangingItsRankAndPosition() throws {
        let level = MobileLevelSummary(index: 31, rank: "Journey", number: 32,
            title: "An official-sounding fan level", origin: .fanMade, packName: "Community pack")
        let encoded = try JSONEncoder().encode(level)
        let restored = try JSONDecoder().decode(MobileLevelSummary.self, from: encoded)
        #expect(restored == level)
        #expect(restored.caption == "Fan-made / Community pack\nJourney 32")
        #expect(restored.selectionSubtitle(rankCount: 100, personalProgress: .attempted,
            verificationStatus: .playable) == "Fan-made / Community pack\nJourney  32/100  Attempted\nEngine: Playable")
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(Set(object.keys) == Set(["index", "rank", "number", "title", "origin", "packName"]))
    }

    @Test func aPackNamedRankKeepsItsLevelPosition() {
        let level = MobileLevelSummary(index: 4, rank: "Community pack", number: 5, title: "Level",
                                       origin: .fanMade, packName: "Community pack")
        #expect(level.selectionSubtitle(rankCount: 12, personalProgress: .finished,
            verificationStatus: .complete) == "Fan-made / Community pack\nLevel  5/12  Finished")
    }

    @Test func engineDoesNotMakeOfficialSequelsFanMade() {
        for engine in [LevelSourceEngine.classic, .lemmings2, .lemmings3] {
            #expect(LevelCatalogueIdentity(engine: engine, packID: "release", levelID: "0").originLabel == "Official")
            #expect(LevelCatalogueIdentity(engine: engine, packID: "fan:pack", levelID: "0").originLabel == "Fan-made")
        }
        #expect(LevelCatalogueIdentity(engine: .classic, packID: "lldb-123", levelID: "0").originLabel == "Fan-made")
        #expect(LevelCatalogueIdentity(engine: .neolemmix, packID: "pack", levelID: "0").originLabel == "Fan-made")
    }

    @Test func aStartedAttemptCountsBeforeAnyResultIsRecorded() throws {
        var records = ArcadeRecords()
        let owner = records.activeProfileID
        let level = conditions()
        #expect(progress(records, profileID: owner, level: level) == .notPlayed)
        records.beginTrolleyAttempt(.init(id: UUID(), profileID: owner, conditions: level))
        #expect(records.runs.isEmpty)
        #expect(records.trolley.attempts.isEmpty)
        #expect(records.trolley.starts.count == 1)
        #expect(progress(records, profileID: owner, level: level) == .attempted)
        let restored = try JSONDecoder().decode(ArcadeRecords.self, from: JSONEncoder().encode(records))
        #expect(progress(restored, profileID: owner, level: level) == .attempted)
    }

    @Test func failedThenFinishedThenFailedRemainsFinishedAfterRestoringRecords() throws {
        for assisted in [false, true] {
            var records = ArcadeRecords()
            let owner = records.activeProfileID
            let level = conditions()
            let outcomes: [(Int, Bool, LevelPersonalProgress)] = [
                (2, false, .attempted), (7, true, .finished), (0, false, .finished)
            ]
            for (saved, didWin, expected) in outcomes {
                let attempt = run(level, profileID: owner, saved: saved, didWin: didWin, assisted: assisted)
                records.beginTrolleyAttempt(.init(id: attempt.id, profileID: owner, conditions: level))
                let report = records.record(attempt)
                _ = try #require(report)
                #expect(progress(records, profileID: owner, level: level) == expected)
            }
            #expect(records.trolley.attempts.count == 3)
            let restored = try JSONDecoder().decode(ArcadeRecords.self, from: JSONEncoder().encode(records))
            #expect(progress(restored, profileID: owner, level: level) == .finished)
            #expect(try restored.validated() == restored)
        }
    }

    @Test func finishingRequiresAWinAndTheRescueRequirement() throws {
        for (saved, didWin) in [(7, false), (2, true)] {
            var records = ArcadeRecords()
            let owner = records.activeProfileID
            let level = conditions()
            let report = records.record(run(level, profileID: owner, saved: saved, didWin: didWin))
            _ = try #require(report)
            #expect(progress(records, profileID: owner, level: level) == .attempted)
        }
    }

    @Test func progressIsScopedToTheProfileEnginePackAndLevel() throws {
        var records = ArcadeRecords()
        let owner = records.activeProfileID
        let added = records.addProfile(initials: "LEM", portrait: 0, select: false)
        let guest = try #require(added)
        let selected = conditions()
        let otherLevels = [
            conditions(gameID: "lemmings2"), conditions(packID: "fan:other"), conditions(levelID: "1")
        ]
        let guestReport = records.record(run(selected, profileID: guest.id, saved: 10, didWin: true))
        _ = try #require(guestReport)
        for level in otherLevels {
            records.beginTrolleyAttempt(.init(id: UUID(), profileID: owner, conditions: level))
            let report = records.record(run(level, profileID: owner, saved: 10, didWin: true))
            _ = try #require(report)
        }
        #expect(progress(records, profileID: owner, level: selected) == .notPlayed)
        #expect(progress(records, profileID: guest.id, level: selected) == .finished)
        records.beginTrolleyAttempt(.init(id: UUID(), profileID: owner, conditions: selected))
        #expect(progress(records, profileID: owner, level: selected) == .attempted)
        #expect(progress(records, profileID: guest.id, level: selected) == .finished)
    }

    @Test func anotherProfilesStartDoesNotCountAsAPersonalAttempt() throws {
        var records = ArcadeRecords()
        let owner = records.activeProfileID
        let added = records.addProfile(initials: "GST", portrait: 1, select: false)
        let guest = try #require(added)
        let level = conditions()
        records.beginTrolleyAttempt(.init(id: UUID(), profileID: guest.id, conditions: level))
        #expect(progress(records, profileID: owner, level: level) == .notPlayed)
        #expect(progress(records, profileID: guest.id, level: level) == .attempted)
    }

    @Test func anIdentifiedLegacyRunCountsWithoutSynthesisingATrolleyAttempt() throws {
        for didWin in [false, true] {
            var records = ArcadeRecords()
            let owner = records.activeProfileID
            let level = conditions()
            let report = records.record(run(level, profileID: owner, saved: 7, didWin: didWin,
                                            telemetry: false))
            _ = try #require(report)
            #expect(records.trolley.starts.isEmpty)
            #expect(records.trolley.attempts.isEmpty)
            #expect(progress(records, profileID: owner, level: level) == (didWin ? .finished : .attempted))
        }
    }

    @Test func anUnidentifiedLegacyRunDoesNotBorrowTheSelectedLevelsIdentity() throws {
        var records = ArcadeRecords()
        let owner = records.activeProfileID
        let selected = conditions()
        let legacy = ArcadeLevel(id: selected.levelID, title: "Fixture", game: selected.gameID,
                                 rules: "fixture", total: 10, required: 5)
        let report = records.record(.init(profileID: owner, level: legacy, saved: 10, didWin: true,
                                          skills: [:], seconds: 10))
        _ = try #require(report)
        #expect(progress(records, profileID: owner, level: selected) == .notPlayed)
    }

    @Test func publicAndBundledProofsNeverCountAsPersonalPlay() throws {
        let proofs: [(TrolleyMaximumStatus, String)] = [
            (.verified, "Public replay fixture"),
            (.verified, TrolleyProofCatalogue.sourcePrefix + String(repeating: "a", count: 64)),
            (.record, TrolleyProofCatalogue.recordPrefix + String(repeating: "b", count: 64))
        ]
        for (status, source) in proofs {
            var records = ArcadeRecords()
            let owner = records.activeProfileID
            let level = conditions()
            let evidence = TrolleyMaximum(value: 10, status: status, source: source,
                                          date: Date(timeIntervalSince1970: 1), buildVersion: "fixture")
            try records.acceptTrolleyMaximum(evidence, conditions: level, assisted: false)
            #expect(records.trolley.maximum(conditions: level, assisted: false) == evidence)
            #expect(records.runs.isEmpty)
            #expect(records.trolley.starts.isEmpty)
            #expect(records.trolley.attempts.isEmpty)
            #expect(progress(records, profileID: owner, level: level) == .notPlayed)
            records.beginTrolleyAttempt(.init(id: UUID(), profileID: owner, conditions: level))
            #expect(progress(records, profileID: owner, level: level) == .attempted)
        }
    }

    private func conditions(gameID: String = "classic", packID: String = "original",
                            levelID: String = "0") -> TrolleyConditions {
        .init(gameID: gameID, packID: packID, levelID: levelID, levelFingerprint: "fixture",
              rulesetVersion: "fixture", physicsMode: "fixture", population: 10, rescueRequirement: 5,
              startingSkills: ["digger": 1], timeLimitSeconds: 60)
    }

    private func run(_ conditions: TrolleyConditions, profileID: String, saved: Int, didWin: Bool,
                     assisted: Bool = false, telemetry: Bool = true) -> ArcadeRun {
        let level = ArcadeLevel(id: conditions.levelID, title: "Fixture", game: conditions.gameID,
                                rules: "fixture", total: conditions.population,
                                required: conditions.rescueRequirement, conditions: conditions)
        return .init(profileID: profileID, level: level, saved: saved, didWin: didWin, skills: [:],
                     seconds: 10, assisted: assisted, date: Date(timeIntervalSince1970: 1),
                     telemetry: telemetry ? .init(released: conditions.population, rewindCount: assisted ? 1 : 0) : nil)
    }

    private func progress(_ records: ArcadeRecords, profileID: String,
                          level: TrolleyConditions) -> LevelPersonalProgress {
        records.personalProgress(profileID: profileID) {
            $0.gameID == level.gameID && $0.packID == level.packID && $0.levelID == level.levelID
        }
    }
}
