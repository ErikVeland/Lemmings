import Foundation
import LemmingsGameArt
import LemmingsMobileCore
@testable import LemmingsMobileUI
import NxlvKit
import Testing

struct CataloguePersonalProgressTests {
    private let archive = URL(fileURLWithPath: "/fixtures/123-personal-progress.zip")
    private let entries = [
        ClassicFanPack.Entry(file: "Fun/LEVEL000.DAT", section: 2, label: "First"),
        ClassicFanPack.Entry(file: "Fun/second.lvl", section: nil, label: "Second")
    ]
    private let levels = [
        MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "First", origin: .fanMade, packName: "Fixture"),
        MobileLevelSummary(index: 1, rank: "Fun", number: 2, title: "Second", origin: .fanMade, packName: "Fixture")
    ]

    @Test func guestFiltersDoNotBorrowAnotherPlayersClearAndKeepPersonalClearsAcrossSessions() throws {
        var records = ArcadeRecords()
        let host = records.activeProfileID
        let guest = try #require(records.addProfile(initials: "TWO", portrait: 1, select: false)?.id)
        let source = MobileCataloguePersonalProgress.Source.classicFan(archive: archive, entries: entries, archiveRevisionPrefix: "revision")
        let first = conditions(game: "fan", pack: archive.lastPathComponent, level: "Fun/LEVEL000.DAT:2")
        let second = conditions(game: "fan", pack: archive.lastPathComponent, level: "Fun/second.lvl:whole-file")
        try record(first, in: &records, owner: host, saved: 10, didWin: true)
        try record(second, in: &records, owner: guest, saved: 0, didWin: false)
        let freshGuest = MobileCataloguePersonalProgress.clearedIndices(records: records, profileID: guest, source: source)
        #expect(freshGuest.isEmpty)
        #expect(CatalogueLevelArt.matchingLevels(packs: [levels], cleared: freshGuest, query: "", filter: .cleared).isEmpty)
        #expect(CatalogueLevelArt.matchingLevels(packs: [levels], cleared: freshGuest, query: "", filter: .incomplete).map(\.index) == [0, 1])
        #expect(page(cleared: freshGuest).rows.allSatisfy { !$0.title.contains("(" + CatalogueProgressFilter.cleared.title + ")") })
        #expect(records.personalProgress(profileID: guest) { $0 == second } == .attempted)

        try record(second, in: &records, owner: guest, saved: 10, didWin: true)
        let reopened = try JSONDecoder().decode(ArcadeRecords.self, from: JSONEncoder().encode(records))
        let personal = MobileCataloguePersonalProgress.clearedIndices(records: reopened, profileID: guest, source: source)
        #expect(personal == [1])
        #expect(MobileCataloguePersonalProgress.clearedIndices(records: reopened, profileID: host, source: source) == [0])
        #expect(CatalogueLevelArt.matchingLevels(packs: [levels], cleared: personal, query: "", filter: .cleared).map(\.index) == [1])
        #expect(CatalogueLevelArt.matchingLevels(packs: [levels], cleared: personal, query: "", filter: .incomplete).map(\.index) == [0])
        #expect(page(cleared: personal).rows.first { $0.id == "catalogue.level.1" }?.title
            == "2  Second  (" + CatalogueProgressFilter.cleared.title + ")")
        #expect(reopened.personalProgress(profileID: guest) { $0 == second } == .finished)
    }

    @Test func classicFanAddressesAcceptRecordedAliasesWithoutBorrowingAnEngineOrPack() throws {
        var records = ArcadeRecords()
        let owner = records.activeProfileID
        let source = MobileCataloguePersonalProgress.Source.classicFan(archive: archive, entries: entries, archiveRevisionPrefix: "revision")
        for address in [
            conditions(game: "fan", pack: "456-other.zip", level: "Fun/LEVEL000.DAT:2"),
            conditions(game: "lemmings", pack: archive.lastPathComponent, level: "Fun/LEVEL000.DAT:2"),
            conditions(game: "fan", pack: archive.lastPathComponent, level: "Fun/LEVEL000.DAT:3"),
            conditions(game: "fan", pack: "lldb-123", level: "fan/lldb-456/revision/Fun/LEVEL000.DAT#2")
        ] {
            try record(address, in: &records, owner: owner, saved: 10, didWin: true)
        }
        #expect(MobileCataloguePersonalProgress.clearedIndices(records: records, profileID: owner, source: source).isEmpty)
        try record(conditions(game: "fan", pack: "lldb-123", level: "fan/lldb-123/revision/Fun/second.lvl#-1"),
            in: &records, owner: owner, saved: 10, didWin: true)
        #expect(MobileCataloguePersonalProgress.clearedIndices(records: records, profileID: owner, source: source) == [1])
        try record(conditions(game: "fan", pack: "lldb-123", level: "Fun/LEVEL000.DAT#2"),
            in: &records, owner: owner, saved: 10, didWin: true)
        #expect(MobileCataloguePersonalProgress.clearedIndices(records: records, profileID: owner, source: source) == [0, 1])
    }

    @Test func sequelFanFiltersUsePersonalNativeAddressesAndRetainedHistory() throws {
        for engine in [LevelSourceEngine.lemmings2, .lemmings3] {
            var records = ArcadeRecords()
            let owner = records.activeProfileID
            let guest = try #require(records.addProfile(initials: "TWO", portrait: 1, select: false)?.id)
            let addresses = (0..<2).map { index in
                FanProgressAddress.Sequel(engine: engine, packID: "fan:sequel-fixture", path: "LEVEL\(index).DAT",
                    entryFingerprint: "file-\(index)", index: index,
                    mobileFingerprint: engine.rawValue + "fan:sequel-fixture" + String(index))
            }
            let source = MobileCataloguePersonalProgress.Source.sequelFan(addresses: addresses)
            let otherEngine = engine == .lemmings2 ? "lemmings3" : "lemmings2"
            for address in [
                conditions(game: otherEngine, pack: "fan:sequel-fixture", level: "0"),
                conditions(game: engine.rawValue, pack: "fan:sequel-other", level: "0"),
                conditions(game: engine.rawValue, pack: "fan:sequel-fixture", level: "2"),
                conditions(game: engine.rawValue, pack: "fan:sequel-fixture", level: "0:0")
            ] {
                try record(address, in: &records, owner: owner, saved: 10, didWin: true)
            }
            try record(conditions(game: engine.rawValue, pack: "fan:sequel-fixture", level: "0"),
                in: &records, owner: guest, saved: 10, didWin: true)
            #expect(MobileCataloguePersonalProgress.clearedIndices(records: records, profileID: owner, source: source).isEmpty)
            try record(conditions(game: engine.rawValue, pack: "fan:sequel-fixture", level: "1"),
                in: &records, owner: owner, saved: 10, didWin: true)
            var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(records)) as? [String: Any])
            saved["runs"] = []
            let retained = try JSONDecoder().decode(ArcadeRecords.self, from: JSONSerialization.data(withJSONObject: saved))
            #expect(retained.runs.isEmpty && !retained.trolley.attempts.isEmpty)
            let personal = MobileCataloguePersonalProgress.clearedIndices(records: retained, profileID: owner, source: source)
            #expect(personal == [1])
            #expect(CatalogueLevelArt.matchingLevels(packs: [levels], cleared: personal, query: "", filter: .cleared).map(\.index) == [1])
            #expect(CatalogueLevelArt.matchingLevels(packs: [levels], cleared: personal, query: "", filter: .incomplete).map(\.index) == [0])
            #expect(MobileCataloguePersonalProgress.clearedIndices(records: retained, profileID: owner, source: source,
                soloLegacyCleared: [0]) == [0, 1])
        }
    }

    private func conditions(game: String, pack: String, level: String) -> TrolleyConditions {
        .init(gameID: game, packID: pack, levelID: level, levelFingerprint: game + pack + level,
            rulesetVersion: "fixture", physicsMode: "fixture", population: 10, rescueRequirement: 5,
            startingSkills: [:], timeLimitSeconds: 60)
    }

    private func record(_ conditions: TrolleyConditions, in records: inout ArcadeRecords, owner: String,
                        saved: Int, didWin: Bool) throws {
        let level = ArcadeLevel(id: conditions.levelID, title: "Fixture", game: conditions.gameID,
            rules: "fixture", total: conditions.population, required: conditions.rescueRequirement, conditions: conditions)
        let run = ArcadeRun(profileID: owner, level: level, saved: saved, didWin: didWin, skills: [:], seconds: 10,
            telemetry: .init(released: conditions.population))
        let recorded = records.record(run)
        _ = try #require(recorded)
    }

    private func page(cleared: Set<Int>) -> GameFrontEnd.Page {
        CatalogueLevelArt.page(title: "Fixture", packs: [levels], cleared: cleared, unavailable: [], query: "",
            filter: .all, editing: false, pageIndex: 0, status: "")
    }
}
