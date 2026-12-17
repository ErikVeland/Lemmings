import Foundation
import LemmingsAppCore
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileCloudImportTests {
    @Test(arguments: [true, false])
    func resolvedHandoverSurvivesAClockAheadOnMobile(otherRoute: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = MobileStorage(directory: root)
        let levels = try (0..<3).map { index in
            try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fixture", levelID: "\(index)"),
                catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Test",
                levelNameSnapshot: "Lesson", levelNumberSnapshot: index + 1)
        }
        var local = MobileLearningState()
        try local.start(levels, name: "Journey", poolID: LearningJourney.version)
        local.refreshJourneySession()
        let chosen = JourneySessionSnapshot(run: local.run, l2Progress: ["carry": Data([1, 2])],
                                            updatedAt: Date(timeIntervalSince1970: 100))
        local.advance()
        local.refreshJourneySession()
        if otherRoute { try local.start(levels, name: "Other", poolID: "other", playlistID: UUID()) }
        let active = local.run
        try storage.save(local, name: "learning")
        for _ in 0..<2 {
            try MobileCloudImport.saveResolvedJourney(chosen, to: storage)
            let reopened = try #require(try storage.loadChecked(MobileLearningState.self, name: "learning"))
            #expect(reopened.run == (otherRoute ? active : chosen.run))
            #expect(reopened.journeySession == chosen)
        }
    }

    @Test(arguments: ["players", "hotseat"])
    func unreadableHouseholdFileStopsBothWritesThenRetries(_ name: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = MobileStorage(directory: root)
        let profiles = MobileProfiles(), seats = MobileHotSeatStore()
        let host = profiles.activeID, guest = UUID().uuidString.lowercased()
        let session = ArcadeStore.SavedHotSeat(id: UUID().uuidString.lowercased(), host: host,
            players: [host, guest], turn: guest, active: false, savedAt: .distantPast, policy: .atFirstFail)
        let players = [MobileProfile(id: host, name: "AAA"), MobileProfile(id: guest, name: "BBB")]
        let blocked = root.appendingPathComponent(name + ".json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let other = root.appendingPathComponent(name == "players" ? "hotseat.json" : "players.json")
        func commit() throws -> MobileCloudImport {
            try MobileCloudImport.save(players: players, active: host, sessions: [session], profiles: profiles,
                hotSeats: seats, storage: storage)
        }
        #expect(throws: (any Error).self) { try commit() }
        #expect(!FileManager.default.fileExists(atPath: other.path))
        try FileManager.default.removeItem(at: blocked)
        for _ in 0..<2 {
            let imported = try commit()
            #expect(imported.profiles.players == players)
            #expect(imported.hotSeats.saved.map(\.turn) == [guest])
            #expect(imported.hotSeats.saved.first?.policy == .atFirstFail)
            #expect(try storage.loadChecked(MobileProfiles.self, name: "players") == imported.profiles)
            #expect(MobileHotSeatStore.load(from: storage) == imported.hotSeats)
        }
    }
}
