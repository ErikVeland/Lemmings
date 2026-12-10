import Foundation
import LemmingsAppCore
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileLevelRecordTests {
    private let summary = MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Record fixture")
    private let width = 160
    private let height = 80

    @Test func classicOfficialAndReleaseFallbackIdentifiersStayStable() throws {
        for (identifier, pack, gameID, packID, levelID) in [
            ("lemmings-dos/Fun/1", "release/lemmings", "lemmings", "lemmings-dos", "level-7"),
            ("unknown/Fun/1", "release/lemmings", "lemmings", "release/lemmings", "unknown/Fun/1"),
            ("unknown/Fun/1", "collection", "fan", "collection", "unknown/Fun/1"),
        ] {
            let session = try classic(identifier: identifier)
            let record = MobileLevelRecord(session: session, summary: summary)
            let level = record.resolved(pack: pack)
            let conditions = try #require(level.conditions)
            #expect(record.levelIdentifier == identifier)
            #expect(record.engineIdentifier == session.engineIdentifier)
            #expect(level.id == gameID + ":" + levelID)
            #expect(level.title == summary.title && level.game == pack)
            #expect(level.rules == "classic-dos-v1")
            #expect(conditions.gameID == gameID && conditions.packID == packID && conditions.levelID == levelID)
            #expect(conditions.levelFingerprint == TrolleyCapture.classicFingerprint(session.initialSimulation))
            #expect(conditions.population == 3 && conditions.rescueRequirement == 1)
        }
    }

    @Test func classicFanSectionsAndMissingArchiveNamesKeepTheirExistingIdentity() throws {
        for (identifier, archive, expectedPack, expectedLevel) in [
            ("fan/community/rank/path/LEVEL.DAT#-1", "collection.lvp", "collection.lvp", "path/LEVEL.DAT:whole-file"),
            ("fan/community/rank/LEVEL.DAT#3", "collection.lvp", "collection.lvp", "LEVEL.DAT:3"),
            ("fan/community/rank/LEVEL.DAT#3", nil, "collection", "LEVEL.DAT:3"),
            ("fan/community/rank/LEVEL.DAT", "collection.lvp", "collection.lvp", "fan/community/rank/LEVEL.DAT"),
            ("fan/community", "collection.lvp", "collection", "fan/community"),
        ] as [(String, String?, String, String)] {
            let record = MobileLevelRecord(session: try classic(identifier: identifier), summary: summary)
            let conditions = try #require(record.resolved(pack: "collection", classicFanPackName: archive).conditions)
            #expect(conditions.gameID == "fan")
            #expect(conditions.packID == expectedPack)
            #expect(conditions.levelID == expectedLevel)
        }
    }

    @Test func classicCanonicalConditionsRetainPrecedenceAndAllFields() throws {
        let record = MobileLevelRecord(session: try classic(identifier: "fan/community/rank/LEVEL.DAT#3"), summary: summary)
        let fallback = try #require(record.resolved(pack: "collection").conditions)
        let canonical = TrolleyConditions(gameID: "canonical-game", packID: "canonical-pack", levelID: "canonical-level",
            levelFingerprint: fallback.levelFingerprint, rulesetVersion: "canonical-rules", physicsMode: "canonical-physics",
            population: fallback.population, rescueRequirement: fallback.rescueRequirement,
            startingSkills: fallback.startingSkills, timeLimitSeconds: fallback.timeLimitSeconds,
            modifiers: ["retained": "value"], rewindPolicy: "canonical-rewind")
        let wrongSkills = TrolleyConditions(gameID: "wrong", packID: "wrong", levelID: "wrong",
            levelFingerprint: fallback.levelFingerprint, rulesetVersion: fallback.rulesetVersion,
            physicsMode: fallback.physicsMode, population: fallback.population, rescueRequirement: fallback.rescueRequirement,
            startingSkills: [:], timeLimitSeconds: fallback.timeLimitSeconds)
        let level = record.resolved(pack: "collection", classicFanPackName: "collection.lvp",
            canonicalClassicConditions: [wrongSkills, canonical])
        #expect(level.conditions == canonical)
        #expect(level.id == "canonical-game:canonical-level")
        #expect(level.rules == "classic-dos-v1")
        #expect(record.resolved(pack: "collection", canonicalClassicConditions: [wrongSkills]).conditions == fallback)
    }

    @Test func tribesCampaignPracticeAndFanMetadataMatchRecordingConditions() throws {
        for (identifier, practice, packID, levelID) in [
            ("tribes/native", false, "tribes", "2:3"),
            ("tribes/practice", true, "tribes", "practice-23"),
            ("sequel-fan/community/level-key/hash", false, "community", "level-key"),
            ("sequel-fan/community/level-key/hash/extra", false, "tribes", "2:3"),
        ] {
            let session = try tribes(identifier: identifier, practice: practice)
            let level = MobileLevelRecord(session: session, summary: summary).resolved(pack: "selected-pack")
            let expected = TrolleyConditions(gameID: "lemmings2", packID: packID, levelID: levelID,
                levelFingerprint: "l2-level", rulesetVersion: "l2-rules", physicsMode: "l2-rules",
                population: 3, rescueRequirement: 1, startingSkills: ["digger": 3, "builder": 4], timeLimitSeconds: 120,
                modifiers: ["practice": String(practice), "releaseInterval": "1", "firstReleaseTick": "1",
                    "practiceSkills": practice ? "17,19" : ""])
            #expect(level == ArcadeLevel(id: "l2-level", title: summary.title, game: "selected-pack",
                rules: "l2-rules", total: 3, required: 1, conditions: expected))
        }
    }

    @Test func chroniclesIncludesExtrasAndPreservesCampaignAndFanLevelNumbers() throws {
        for (identifier, packID, levelID) in [
            ("chronicles/native", "chronicles", "102"),
            ("sequel-fan/community/level-key/hash", "community", "level-key"),
        ] {
            let session = try chronicles(identifier: identifier)
            let level = MobileLevelRecord(session: session, summary: summary).resolved(pack: "selected-pack")
            let expected = TrolleyConditions(gameID: "lemmings3", packID: packID, levelID: levelID,
                levelFingerprint: "l3-level", rulesetVersion: "l3-rules", physicsMode: "l3-rules",
                population: 4, rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: 120,
                modifiers: ["releaseInterval": "1", "releaseDelay": "0", "reserves": "3", "extras": "1"])
            #expect(level == ArcadeLevel(id: "l3-level", title: summary.title, game: "selected-pack",
                rules: "l3-rules", total: 4, required: 1, conditions: expected))
        }
    }

    @Test func neoLemmixKeepsNestedPathsUnlimitedSkillsAndSelectedPackFallback() throws {
        for (identifier, packID, levelID) in [
            ("neo/community/folder/level.nxlv", "community", "folder/level.nxlv"),
            ("neo/community", "community", "neo/community"),
            ("fixture", "selected-pack", "fixture"),
        ] {
            let session = try neoLemmix(identifier: identifier)
            let level = MobileLevelRecord(session: session, summary: summary).resolved(pack: "selected-pack")
            let expected = TrolleyConditions(gameID: "neolemmix", packID: packID, levelID: levelID,
                levelFingerprint: "neo-level", rulesetVersion: "neo-rules", physicsMode: "neo-rules",
                population: 1, rescueRequirement: 1, startingSkills: ["builder": -1, "bomber": 2], timeLimitSeconds: 2,
                modifiers: ["spawnInterval": "30", "spawnIntervalLocked": "true"])
            #expect(level == ArcadeLevel(id: "neo-level", title: summary.title, game: "selected-pack",
                rules: "neo-rules", total: 1, required: 1, conditions: expected))
        }
    }

    @Test func capturedMetadataDoesNotRetainTheSessionAndCanCrossWorkers() async throws {
        var session: RecordSession? = RecordSession()
        weak var retained = session
        let record = MobileLevelRecord(session: try #require(session), summary: summary)
        session = nil
        #expect(retained == nil)
        let level = await Task.detached { record.resolved(pack: "selected-pack") }.value
        #expect(level == ArcadeLevel(id: "fixture-level", title: summary.title, game: "selected-pack",
            rules: "fixture-rules", total: 10, required: 5))
        #expect(record.levelIdentifier == "fixture/level")
        #expect(record.engineIdentifier == "fixture")
    }

    private var solid: [UInt8] {
        (0..<(width * height)).map { $0 / width >= 60 ? 1 : 0 }
    }

    private func classic(identifier: String) throws -> ClassicMobileSession {
        let simulation = try ClassicDOSSimulation(terrain: .init(width: width, height: height,
            solidMask: Data(solid), steelMask: Data(repeating: 0, count: solid.count)),
            configuration: .init(totalLemmings: 3, requiredToSave: 1, timeLimitTicks: 2_000,
                initialReleaseRate: 99, entrances: [.init(x: 40, y: 40)], initialSkills: [.builder: 4],
                maximumX: width - 1, maximumY: height - 1))
        return .init(simulation: simulation, levelIdentifier: identifier, levelIndex: 7, artworkRoot: nil)
    }

    private func tribes(identifier: String, practice: Bool) throws -> Lemmings2MobileSession {
        let frame = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: frame, basher: Array(repeating: frame, count: 8),
            miner: Array(repeating: frame, count: 4), exploder: frame, brick: frame,
            stacker: Array(repeating: frame, count: 2), platformer: frame)
        let runtime = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: solid, solid: solid.map { $0 != 0 }, palette: [UInt8](repeating: 255, count: 1_024),
            entrance: .init(x: 40, y: 40, width: 1, height: 1), exits: [.init(x: 140, y: 50, width: 16, height: 16)],
            skills: [.digger, .builder], supplies: [3, 4], total: 3, timeLimit: 120, releaseInterval: 1,
            terrainMasks: masks, firstReleaseTick: 1, isPractice: practice))
        return .init(runtime: runtime, engineFingerprint: "l2-rules", levelIdentifier: identifier,
            levelIndex: 23, levelFingerprint: "l2-level")
    }

    private func chronicles(identifier: String) throws -> Lemmings3MobileSession {
        let runtime = try Lemmings3Runtime(configuration: .init(width: width, height: height,
            attributes: solid.map { $0 == 0 ? UInt16(0x1000) : UInt16(0x20) },
            entrance: .init(x: 40, y: 40), exits: [.init(x: 140, y: 58)],
            total: 3, releaseInterval: 1, releaseDelay: 0, timeLimit: 120,
            extras: [.init(x: 80, y: 60, direction: 1)]))
        return .init(runtime: runtime, engineFingerprint: "l3-rules", levelIdentifier: identifier,
            levelIndex: 31, levelFingerprint: "l3-level")
    }

    private func neoLemmix(identifier: String) throws -> NeoLemmixMobileSession {
        let simulation = try NeoLemmixSimulation(terrain: .init(width: width, height: height), configuration: .init(
            totalLemmings: 1, requiredToSave: 1, timeLimitTicks: 34, spawnInterval: 30, spawnIntervalLocked: true,
            entrances: [], preplacedLemmings: [.init(position: .init(x: 40, y: 40))],
            skills: [.builder: .infinite, .bomber: .finite(2)]))
        return .init(simulation: simulation, controls: [.builder, .bomber], engineFingerprint: "neo-rules",
            levelIdentifier: identifier, levelIndex: 0, levelFingerprint: "neo-level")
    }
}

private final class RecordSession: MobileGameSession {
    let engineIdentifier = "fixture"
    let engineFingerprint = "fixture-rules"
    let levelIdentifier = "fixture/level"
    let levelFingerprint = "fixture-level"
    let levelIndex = 0
    let levelSize = MobileSize(width: 8, height: 8)
    let ticksPerSecond = 17.0
    var snapshot: MobileGameSnapshot {
        .init(tick: 0, released: 0, total: 10, saved: 0, required: 5, remainingSeconds: nil,
            releaseRate: 50, isComplete: false, didWin: false, isEndingRun: false, skills: [])
    }
    func tick() {}
    func applySettings(_ settings: ClassicSettings) {}
    func targetCandidates(for control: Int) -> [MobileTargetCandidate] { [] }
    func assign(control: Int, to target: Int) -> Bool { false }
    func adjustReleaseRate(by delta: Int) -> Bool { false }
    func beginEndRun() -> Bool { false }
    func undoEndRun() -> Bool { false }
    func render(highlight: MobileTargetSelection?) throws -> MobilePixelFrame { throw MobileSessionError.frameUnavailable }
    func checkpointPayload() throws -> Data { Data() }
    func restoreCheckpointPayload(_ data: Data) throws {}
}
