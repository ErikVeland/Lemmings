import Foundation
import Testing
import LemmingsAppCore
import NxlvKit
@testable import LemmingsMobileCore

@MainActor struct MobileCollectionsMigrationTests {
    @Test func starterPlaylistsKeepOneSourceAndPreserveOtherSessions() throws {
        let storage = try AppStorage.temporary(named: "starter-playlists")
        defer { storage.removeTemporaryFiles() }
        let mobile = MobileStorage(directory: storage.applicationSupport.appendingPathComponent("Mobile/eri"))
        let bridge = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        let route = try #require(StarterPlaylistCatalogue.routes.first)
        let entries = (1...3).map { MobileFavourites.Entry(pack: "release/lemmings", level: "Fun/\($0)", sourceFingerprint: "content") }
        let list = MobilePlaylist(id: route.id, name: route.title, entries: entries)
        var solo = bridge.playlists(hotSeatID: nil)
        let created = solo.create(name: "My levels", entries: entries)
        let personalID = try #require(created)
        let startedPersonal = solo.startRun(personalID, shuffle: true, seed: 53)
        let personal = try #require(startedPersonal)
        try bridge.save(favourites: .init(), recents: .init(), playlists: solo)
        var shared = bridge.playlists(hotSeatID: "family")
        let startedFirst = shared.startStarterRun(list)
        let first = try #require(startedFirst)
        try bridge.save(favourites: .init(), recents: .init(), playlists: shared, hotSeatID: "family")
        let startedSecond = shared.startStarterRun(list)
        let second = try #require(startedSecond)
        shared.advance(to: 1)
        try bridge.save(favourites: .init(), recents: .init(), playlists: shared, hotSeatID: "family")
        let reopened = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        let resumed = try #require(reopened.playlists(hotSeatID: "family").run)
        #expect(resumed.id == second.id && resumed.id != first.id)
        #expect(resumed.entries == entries && resumed.position == 1)
        #expect(resumed.entries.map(\.sourceFingerprint) == entries.map(\.sourceFingerprint))
        #expect(reopened.playlists(hotSeatID: nil).run?.id == personal.id)
        #expect(reopened.store.resumableRun(id: resumed.id)?.run.pool.id == route.poolID)
        #expect(reopened.playlists.playlists.map(\.id) == [personalID, route.id])
    }

    @Test func restartingTheSamePlaylistKeepsAnOlderCheckpointSeparate() throws {
        let storage = try AppStorage.temporary(named: "playlist-checkpoint-identity")
        defer { storage.removeTemporaryFiles() }
        let mobile = MobileStorage(directory: storage.applicationSupport.appendingPathComponent("Mobile/eri"))
        let bridge = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        var lists = MobilePlaylistStore()
        let created = lists.create(name: "Again", entries: [.init(pack: "release/lemmings", level: "0")])
        let id = try #require(created)
        let started = lists.startRun(id, shuffle: false, seed: 7)
        let first = try #require(started)
        try bridge.save(favourites: .init(), recents: .init(), playlists: lists)
        #expect(bridge.playlists.run?.id == first.id)
        let checkpoint = MobileCheckpointEnvelope(runID: UUID(), engine: "classic-dos", engineFingerprint: "engine",
            levelIdentifier: "level", levelIndex: 0, levelFingerprint: "fingerprint", tick: 20, selectedControl: 0,
            camera: .init(origin: .init(x: 0, y: 0), zoom: 1), payload: Data(),
            journeyContext: .init(runID: first.id, position: 0))
        #expect(checkpoint.matchesJourney(runID: first.id, position: 0, levelIdentifier: "level"))
        let restarted = lists.startRun(id, shuffle: false, seed: 7)
        let second = try #require(restarted)
        try bridge.save(favourites: .init(), recents: .init(), playlists: lists)
        let reopened = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        #expect(reopened.playlists.run?.id == second.id && second.id != first.id)
        #expect(!checkpoint.matchesJourney(runID: second.id, position: 0, levelIdentifier: "level"))
    }

    @Test func communityNeoRevisionAndHotSeatRunSurviveReopen() throws {
        let storage = try AppStorage.temporary(named: "community-neo-playlist")
        defer { storage.removeTemporaryFiles() }
        let mobile = MobileStorage(directory: storage.applicationSupport.appendingPathComponent("Mobile/eri"))
        let bridge = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        let neo = MobileCommunityPlaylistContent.neoEntry(.init(
            identity: .init(engine: .neolemmix, packID: "pack", levelID: "two"),
            sourceRevision: "exact", packName: "Pack", levelName: "Two"))
        let classic = MobileFavourites.Entry(pack: "release/lemmings", level: "Fun/1", sourceFingerprint: "original")
        var lists = MobilePlaylistStore()
        let created = lists.create(name: "Community levels", entries: [neo, classic])
        let id = try #require(created)
        let started = lists.startRun(id, shuffle: false)
        let run = try #require(started)
        lists.advance(to: 1)
        try bridge.save(favourites: .init(), recents: .init(), playlists: lists, hotSeatID: "family")

        let reopened = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        let resumed = try #require(reopened.playlists(hotSeatID: "family").run)
        #expect(reopened.playlists(hotSeatID: nil).run == nil)
        #expect(resumed.id == run.id && resumed.position == 1)
        #expect(resumed.entries == [neo, classic])
        #expect(resumed.entries.map(\.sourceFingerprint) == ["exact", "original"])
        #expect(reopened.store.activeRun?.entries.map(\.identity.engine) == [.neolemmix, .classic])
    }

    @Test func missingSequelCopySurvivesOfflineReopenAndImport() throws {
        let source = try AppStorage.temporary(named: "community-reference-source")
        let target = try AppStorage.temporary(named: "community-reference-target")
        defer { source.removeTemporaryFiles(); target.removeTemporaryFiles() }
        func bridge(_ storage: AppStorage) throws -> MobileCollectionsBridge {
            try MobileCollectionsBridge(profileID: "eri", appStorage: storage,
                mobileStorage: .init(directory: storage.applicationSupport.appendingPathComponent("Mobile/eri")))
        }
        let levels = [CommunityPlaylist.Level(identity: .init(engine: .lemmings2, packID: "tribes-1", levelID: "2:a"),
                                             sourceRevision: "exact-l2", packName: "Beach", levelName: "Sand"),
                      CommunityPlaylist.Level(identity: .init(engine: .lemmings3, packID: "chronicles-1", levelID: "3:b"),
                                             sourceRevision: "exact-l3", packName: "Classic", levelName: "Stone")]
        let sourceBridge = try bridge(source)
        var lists = sourceBridge.playlists
        let existing = lists.create(name: "Already playing", entries: [.init(pack: "release/lemmings", level: "Fun/1")])
        let existingID = try #require(existing)
        let started = lists.startRun(existingID, shuffle: false)
        let activeRun = try #require(started)
        try sourceBridge.save(favourites: .init(), recents: .init(), playlists: lists)
        let created = lists.create(name: "Missing sequels", entries: levels.map(MobileFavourites.Entry.init(communityReference:)))
        let id = try #require(created)
        try sourceBridge.save(favourites: .init(), recents: .init(), playlists: lists)

        let reopened = try bridge(source)
        #expect(reopened.playlists.run?.id == activeRun.id)
        let copy = try #require(reopened.store.playlist(id: id))
        let bytes = try JSONEncoder().encode(copy)
        let imported = try bridge(target)
        try imported.store.add(JSONDecoder().decode(LevelPlaylist.self, from: bytes), select: false)
        let received = try #require(imported.playlists.playlist(id))
        #expect(received.entries.compactMap(\.communityReference) == levels)
        #expect(imported.playlists.run == nil)
        let unavailable = MobileListLibrary(entries: received.entries, name: received.name,
                                            catalogue: MobileCatalogue(portsRoot: target.applicationSupport), lazy: true)
        #expect(unavailable.entryIndices.isEmpty)
    }

    @Test func legacyPlaylistRunGainsAPersistentIdentityWithoutChangingItsOrder() throws {
        let data = Data(#"{"name":"Old","entries":[],"position":0,"shuffled":true,"seed":42}"#.utf8)
        let decoded = try JSONDecoder().decode(MobilePlaylistRun.self, from: data)
        let reopened = try JSONDecoder().decode(MobilePlaylistRun.self, from: JSONEncoder().encode(decoded))
        #expect(reopened == decoded && reopened.seed == 42 && reopened.position == 0)
    }
    @Test func testMobileCollectionsMigrateToActiveProfile() throws {
        let storage = try AppStorage.temporary(named: "mobile-migration")
        defer { storage.removeTemporaryFiles() }
        let mobile = MobileStorage(directory: storage.applicationSupport.appendingPathComponent("Mobile/default"))
        let entries: [MobileFavourites.Entry] = [.init(pack: "release/lemmings", level: "0", title: "Just dig"),
                                               .init(pack: "fan/test", level: "rank/2", title: "A fan level")]
        storage.defaults.set(try JSONEncoder().encode(entries), forKey: MobileFavourites.defaultsKey)
        storage.defaults.set(try JSONEncoder().encode(entries.reversed().map { $0 }), forKey: MobileRecents.defaultsKey)
        var lists = MobilePlaylistStore()
        let createdID = lists.create(name: "My levels", entries: entries)
        let id = try #require(createdID)
        _ = lists.startRun(id, shuffle: true, seed: 1997)
        lists.advance(to: 1)
        let bytes = try JSONEncoder().encode(lists)
        storage.defaults.set(bytes, forKey: MobilePlaylistStore.defaultsKey)
        let bridge = try MobileCollectionsBridge(profileID: "default", appStorage: storage, mobileStorage: mobile)
        #expect(bridge.store.favourites.map(\.identity.levelID) == entries.map(\.level))
        #expect(bridge.store.recentlyPlayed.map(\.identity.levelID) == entries.reversed().map(\.level))
        #expect(bridge.store.playlists.first?.id == id)
        #expect(bridge.store.playlists.first?.entries.map(\.identity.levelID) == entries.map(\.level))
        #expect(bridge.playlists.run == lists.run)
        #expect(storage.defaults.data(forKey: MobilePlaylistStore.defaultsKey) == bytes)
        let runID = bridge.store.activeRun?.id
        try bridge.save(favourites: bridge.favourites, recents: bridge.recents, playlists: bridge.playlists)
        let reopened = try MobileCollectionsBridge(profileID: "default", appStorage: storage, mobileStorage: mobile)
        #expect(reopened.store.activeRun?.id == runID)
        #expect(reopened.playlists.run?.position == 1)
        let other = try MobileCollectionsBridge(profileID: "other", appStorage: storage,
            mobileStorage: .init(directory: storage.applicationSupport.appendingPathComponent("Mobile/other")))
        #expect(other.store.favourites.isEmpty && other.store.playlists.isEmpty)
    }

    @Test func soloAndSharedQueuesRecallTheirOwnOrderPositionAndSeed() throws {
        let storage = try AppStorage.temporary(named: "mobile-session-recall")
        defer { storage.removeTemporaryFiles() }
        let mobile = MobileStorage(directory: storage.applicationSupport.appendingPathComponent("Mobile/eri"))
        let bridge = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        let entries = (0..<4).map { MobileFavourites.Entry(pack: "release/lemmings", level: String($0), title: "Level \($0)") }
        var solo = MobilePlaylistStore()
        let created = solo.create(name: "My levels", entries: entries)
        let id = try #require(created)
        _ = solo.startRun(id, shuffle: true, seed: 1997); solo.advance(to: 2)
        try bridge.save(favourites: .init(), recents: .init(), playlists: solo)
        var shared = bridge.playlists(hotSeatID: "eri-vs-uva")
        #expect(shared.run == nil)
        _ = shared.startRun(id, shuffle: true, seed: 2026); shared.advance(to: 1)
        try bridge.save(favourites: bridge.favourites, recents: bridge.recents, playlists: shared, hotSeatID: "eri-vs-uva")
        let reopened = try MobileCollectionsBridge(profileID: "eri", appStorage: storage, mobileStorage: mobile)
        #expect(reopened.playlists(hotSeatID: nil).run == solo.run)
        #expect(reopened.playlists(hotSeatID: "eri-vs-uva").run == shared.run)
        #expect(reopened.playlists(hotSeatID: "other").run == nil)
        try reopened.save(favourites: reopened.favourites, recents: reopened.recents,
            playlists: reopened.playlists(hotSeatID: nil))
        #expect(reopened.playlists(hotSeatID: "eri-vs-uva").run == shared.run)
        #expect(reopened.store.savedRuns.count == 1)
        var finished = reopened.playlists(hotSeatID: "eri-vs-uva"); finished.endRun()
        try reopened.save(favourites: reopened.favourites, recents: reopened.recents, playlists: finished, hotSeatID: "eri-vs-uva")
        #expect(reopened.playlists(hotSeatID: nil).run == solo.run)
        #expect(reopened.playlists(hotSeatID: "eri-vs-uva").run == nil)
    }

    @Test func oldProfileDocumentKeepsItsIDAndDefaultPortrait() throws {
        let data = Data(#"{"players":[{"id":"default","name":"Player 1"},{"id":"same-initials","name":"Player 1"}],"activeID":"same-initials"}"#.utf8)
        let profiles = try JSONDecoder().decode(MobileProfiles.self, from: data)
        #expect(profiles.activeID == "same-initials")
        #expect(profiles.players.map(\.id) == ["default", "same-initials"])
        #expect(profiles.players.allSatisfy { $0.portrait == 0 })
    }
}
