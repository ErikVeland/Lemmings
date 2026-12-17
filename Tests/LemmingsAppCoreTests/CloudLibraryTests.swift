import CryptoKit
import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

@MainActor private final class LibraryServer {
    var files: [String: [String: Data]] = [:]
}
@MainActor private final class LibraryTransport: CloudLibraryTransport {
    let server: LibraryServer
    var offline = false
    var writes = 0
    var reads = 0
    var afterLoad: (() -> Void)?
    var beforeDiscover: (() -> Void)?
    var discoveredIdentities: [CloudLibraryIdentity] = []
    var failedReads: Set<String> = []
    var failedWrites: Set<String> = []
    var afterSave: (() -> Void)?
    var beforeSave: (() async -> Void)?
    init(_ server: LibraryServer) { self.server = server }
    func discover(_ identities: [CloudLibraryIdentity]) async throws -> [CloudLibraryIdentity] {
        beforeDiscover?()
        return identities + discoveredIdentities
    }
    func load(_ identity: CloudLibraryIdentity) async throws -> [Data] {
        reads += 1
        if offline || failedReads.contains(identity.id) { throw URLError(.notConnectedToInternet) }
        let result = Array(server.files[identity.id, default: [:]].values)
        afterLoad?(); return result
    }
    func save(_ data: Data, identity: CloudLibraryIdentity, device: String) async throws {
        await beforeSave?()
        if offline || failedWrites.contains(identity.id) { throw URLError(.notConnectedToInternet) }
        writes += 1; server.files[identity.id, default: [:]][device] = data
        afterSave?()
    }
}

private final class LibraryCredentials: @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [CloudLibraryIdentity]
    init(_ keys: [CloudLibraryIdentity]) { self.keys = keys }
    func read() -> [CloudLibraryIdentity] { lock.withLock { keys } }
    func write(_ keys: [CloudLibraryIdentity]) { lock.withLock { self.keys = keys } }
    func access() -> CloudLibraryDeviceAccess {
        CloudLibraryDeviceAccess(read: { self.read() }, write: { self.write($0) })
    }
}

@MainActor struct CloudLibraryTests {
    @Test func cancelledAppleTransportStopsBeforePreparingAnUpload() async throws {
        let storage = try AppStorage.temporary(named: "cancelled-apple-transport")
        defer { storage.removeTemporaryFiles() }
        let transport = AppleCloudLibraryTransport(defaults: storage.defaults, endpoint: nil,
            deviceAccess: LibraryCredentials([]).access())
        let data = try CloudLibraryArchive().encoded()
        let upload = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await #expect(throws: CancellationError.self) {
                try await transport.save(data, identity: CloudLibraryIdentity(), device: UUID().uuidString)
            }
        }
        await upload.value
    }

    @Test func cancelledDownloadDoesNotImportOrUpload() async throws {
        let storage = try AppStorage.temporary(named: "cancelled-cloud-download")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport,
            identities: [CloudLibraryIdentity()])
        defer { sync.stop() }
        transport.afterLoad = { withUnsafeCurrentTask { $0?.cancel() } }
        await Task { await sync.syncNow() }.value
        #expect(transport.writes == 0)
        #expect(sync.state == .pending)
        #expect(sync.lastSynced == nil)
    }

    @Test func cancelledUploadCannotReportSynced() async throws {
        let storage = try AppStorage.temporary(named: "cancelled-cloud-upload")
        defer { storage.removeTemporaryFiles() }
        let transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: ArcadeStore(storage: storage, bundledProofs: nil),
            storage: storage, transport: transport, identities: [CloudLibraryIdentity()])
        defer { sync.stop() }
        transport.beforeSave = { withUnsafeCurrentTask { $0?.cancel() } }
        await Task { await sync.syncNow() }.value
        #expect(sync.state == .pending)
        #expect(sync.lastSynced == nil)
        transport.beforeSave = nil
        await sync.syncForLifecycle()
        #expect(sync.state == .synced)
    }

    @Test func journeyWithoutRosterCannotReportCompleteSync() async throws {
        let storage = try AppStorage.temporary(named: "orphaned-journey-sync")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let guest = try #require(store.addProfile(initials: "PAL", portrait: 1, select: false))
        let owner = store.records.mainProfileID, session = UUID().uuidString
        let entry = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fixture", levelID: "one"),
            catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Fixture",
            levelNameSnapshot: "Saved level", levelNumberSnapshot: 1)
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: [entry])
        let snapshot = JourneySessionSnapshot(run: run)
        try GameProgressPreferences.saveJourneySession(snapshot, profileID: owner, sessionID: session, defaults: storage.defaults)
        let transport = LibraryTransport(LibraryServer()), identity = CloudLibraryIdentity()
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [identity])
        defer { sync.stop() }
        await sync.syncNow()
        #expect(sync.state == .pending)
        #expect(sync.lastSynced == nil)
        #expect(GameProgressPreferences.journeySession(profileID: owner, sessionID: session, defaults: storage.defaults) == snapshot)
        try store.importLibraryHotSeats([.init(id: session, host: owner, players: [owner, guest.id], turn: guest.id, active: false)])
        await sync.syncNow()
        #expect(sync.state == .synced)
        let uploaded = try #require(transport.server.files[identity.id]?.values.first)
        let archive = try CloudLibraryArchive.decode(uploaded)
        #expect(archive.seats[session]?.first?.progress.values["LearningJourneySession"] == .journeySession(snapshot))
    }
    @Test func archivedJourneyWithDeletedGuestStaysPending() async throws {
        let storage = try AppStorage.temporary(named: "archived-guest")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let guest = try #require(store.addProfile(initials: "PAL", portrait: 7, select: false))
        let owner = store.records.mainProfileID, id = UUID().uuidString
        try store.importLibraryHotSeats([.init(id: id, host: owner, players: [owner, guest.id],
            turn: guest.id, active: false)])
        let snapshot = try journey(at: 1, time: 1100)
        try GameProgressPreferences.saveJourneySession(snapshot, profileID: owner, sessionID: id, defaults: storage.defaults)
        let identity = CloudLibraryIdentity(), server = LibraryServer()
        let sync = CloudLibrarySync(store: store, storage: storage, transport: LibraryTransport(server), identities: [identity])
        await sync.syncNow()
        try #require(sync.state == .synced)
        try #require(store.deleteProfile(guest.id))
        await sync.syncNow()
        #expect(sync.state == .pending)
        #expect(GameProgressPreferences.journeySession(profileID: owner, sessionID: id, defaults: storage.defaults) == snapshot)
        let reopened = ArcadeStore(storage: storage, bundledProofs: nil)
        let second = CloudLibrarySync(store: reopened, storage: storage, transport: LibraryTransport(server), identities: [identity])
        await second.syncNow()
        #expect(second.state == .pending)
        #expect(second.lastSynced == nil)
    }

    private func journey(at position: Int, time: TimeInterval) throws -> JourneySessionSnapshot {
        let entries = try (0..<3).map { index in
            try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fixture", levelID: "\(index)"),
                catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Test",
                levelNameSnapshot: "Lesson", levelNumberSnapshot: index + 1)
        }
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: entries, currentIndex: position)
        return JourneySessionSnapshot(run: run, updatedAt: Date(timeIntervalSince1970: time))
    }

    @Test func offlineMergeKeepsTurnAndJourneyFromOneRevision() throws {
        let id = UUID().uuidString, a = UUID().uuidString, b = UUID().uuidString
        func branch(_ turn: String, counter: UInt64, snapshot: JourneySessionSnapshot, win: Int) -> CloudLibraryArchive.Seat {
            var progress = GameProgressPreferences(values: ["LearningJourneySession": .journeySession(snapshot)])
            progress.addCompleted([win], pack: "release/lemmings")
            return .init(id: id, host: a, players: [a, b], turn: turn, everyLevel: turn == a,
                progress: progress, stamp: .init(counter: counter, device: turn))
        }
        let first = try journey(at: 0, time: 1000), second = try journey(at: 1, time: 1100)
        let left = branch(a, counter: 10, snapshot: first, win: 2)
        let right = branch(b, counter: 9, snapshot: second, win: 3)
        let combined = try CloudLibraryArchive.Seat.merging([left, right])
        #expect(try CloudLibraryArchive.Seat.merging([right, left]) == combined)
        #expect(combined.progress.values["cleared/release/lemmings"] == .completed([2, 3]))
        #expect(combined.progress.values["LearningJourneySession"] == .journeySession(combined.turn == a ? first : second))
        #expect(combined.everyLevel == (combined.turn == a))
    }

    @Test func replaceAtCapacityValidatesTheFinalRoster() throws {
        let storage = try AppStorage.temporary(named: "replace-at-capacity")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        for index in 1...7 { _ = try #require(store.addProfile(initials: "P\(index)", portrait: index, select: false)) }
        let original = store.records
        let removed = try #require(original.profiles.last)
        let replacement = ArcadeProfile(initials: "NEW")
        let empty = ArcadeRecords()
        let incoming = [(replacement, try empty.cloudRecords(profileID: empty.mainProfileID))]
        #expect(throws: SequelDataError.self) { try store.mergeLibraryPlayers(incoming, deleted: []) }
        #expect(store.records == original)
        try store.mergeLibraryPlayers(incoming, deleted: [removed.id])
        let reopened = ArcadeStore(storage: storage, bundledProofs: nil)
        #expect(reopened.records.profiles == Array(original.profiles.dropLast()) + [replacement])
        #expect(reopened.records.activeProfileID == original.activeProfileID)
    }

    @Test func lifecycleSyncUploadsAgainAndIncludesChangesDuringUpload() async throws {
        let storage = try AppStorage.temporary(named: "lifecycle-library")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let identity = CloudLibraryIdentity(), transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [identity])
        defer { sync.stop() }
        transport.afterSave = {
            transport.afterSave = nil
            _ = store.record(self.run(store.records.mainProfileID, index: 7))
        }
        await sync.syncForLifecycle()
        #expect(sync.state == .synced)
        let uploaded = try #require(transport.server.files[identity.id]?.values.first)
        #expect(try CloudLibraryArchive.decode(uploaded).players.values.contains { $0.records.runs.count == 1 })
        let writes = transport.writes
        await sync.syncForLifecycle()
        #expect(transport.writes > writes)
        transport.offline = true
        await sync.syncForLifecycle()
        #expect(sync.state == .offline)
        transport.offline = false
        await sync.syncForLifecycle()
        #expect(sync.state == .synced)
    }
    @Test func lifecycleWaitsForAnExistingUploadThenCapturesAgain() async throws {
        let storage = try AppStorage.temporary(named: "lifecycle-in-flight")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let identity = CloudLibraryIdentity(), transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [identity])
        defer { sync.stop() }
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        transport.beforeSave = {
            transport.beforeSave = nil
            signal.yield(())
            for await _ in release { break }
        }
        let active = Task { await sync.syncNow() }
        for await _ in started { break }
        let exit = Task { await sync.syncForLifecycle() }
        await Task.yield()
        #expect(transport.writes == 0)
        _ = store.record(run(store.records.mainProfileID, index: 7))
        resume.yield(())
        await active.value
        await exit.value
        #expect(transport.writes >= 2)
        #expect(sync.state == .synced)
        let uploaded = try #require(transport.server.files[identity.id]?.values.first)
        #expect(try CloudLibraryArchive.decode(uploaded).players.values.contains { $0.records.runs.count == 1 })
    }
    @Test func cancelledLifecycleWaitDoesNotWaitForAStalledUpload() async throws {
        let storage = try AppStorage.temporary(named: "cancelled-lifecycle-wait")
        defer { storage.removeTemporaryFiles() }
        let transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: ArcadeStore(storage: storage, bundledProofs: nil),
            storage: storage, transport: transport, identities: [CloudLibraryIdentity()])
        defer { sync.stop() }
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        transport.beforeSave = {
            transport.beforeSave = nil
            signal.yield(())
            for await _ in release { break }
        }
        let active = Task { await sync.syncNow() }
        for await _ in started { break }
        var finished = false
        let exit = Task { await sync.syncForLifecycle(); finished = true }
        await Task.yield()
        exit.cancel()
        for _ in 0..<100 where !finished { try await Task.sleep(nanoseconds: 1_000_000) }
        #expect(finished)
        #expect(transport.writes == 0)
        resume.yield(())
        await active.value
        await exit.value
        #expect(transport.writes == 1)
    }
    @Test func legacyTesterIdentityRestoresTesterStatus() async throws {
        let storage = try AppStorage.temporary(named: "legacy-tester-library")
        defer { storage.removeTemporaryFiles() }
        let sync = CloudLibrarySync(store: ArcadeStore(storage: storage, bundledProofs: nil), storage: storage,
            transport: LibraryTransport(LibraryServer()), identities: [try CloudLibraryIdentity(password: "test99")])
        defer { sync.stop() }
        #expect(!sync.testerSyncEnabled)
        await sync.syncForLifecycle()
        #expect(sync.testerSyncEnabled)
        #expect(sync.state == .synced)
    }
    @Test func mixedTesterCredentialsKeepBothLibrariesAndLocalSavesSeparate() async throws {
        let storage = try AppStorage.temporary(named: "mixed-library-recovery")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let guest = try #require(store.addProfile(initials: "PAL", portrait: 3, select: false))
        store.prepareHotSeat()
        let seat = try #require(store.hotSeatID), owner = store.records.mainProfileID
        let queue = try journey(at: 1, time: 1_100)
        try GameProgressPreferences.saveJourneySession(queue, profileID: owner,
            sessionID: seat, defaults: storage.defaults)
        let server = LibraryServer(), household = CloudLibraryIdentity()
        let tester = try CloudLibraryIdentity(password: CloudLibrarySync.testerPassword)
        let original = try CloudLibraryArchive().encoded()
        server.files = [household.id: ["home": original], tester.id: ["other": original]]
        let before = server.files
        let transport = LibraryTransport(server)
        transport.discoveredIdentities = [tester]
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [household])
        defer { sync.stop() }
        await sync.syncNow()
        #expect(sync.state == .pending && sync.lastSynced == nil)
        #expect(sync.testerSyncEnabled)
        #expect(transport.reads == 0 && transport.writes == 0)
        let recovery = try await sync.recoveryData()
        let keys = try JSONDecoder().decode([CloudLibraryIdentity].self, from: recovery)
        #expect(Set(keys.map(\.id)) == [household.id, tester.id])
        sync.stop()

        // Partial discovery after a restart must not switch a mixed library to one audience.
        for discovered in [keys, [tester], [household]] {
            let reopened = ArcadeStore(storage: storage, bundledProofs: nil)
            let client = LibraryTransport(server)
            let restored = CloudLibrarySync(store: reopened, storage: storage, transport: client, identities: discovered)
            defer { restored.stop() }
            await restored.syncNow()
            #expect(restored.state == .pending && restored.lastSynced == nil)
            #expect(client.reads == 0 && client.writes == 0)
            #expect(reopened.records.profile(guest.id) != nil)
            #expect(reopened.libraryHotSeats.contains { $0.id == seat && $0.players.contains(guest.id) })
            #expect(GameProgressPreferences.journeySession(profileID: owner, sessionID: seat,
                defaults: storage.defaults) == queue)
        }
        #expect(server.files == before)
    }

    @Test func partialLibrariesStayPendingUntilEveryLibraryRecovers() async throws {
        for failRead in [false, true] {
            let storage = try AppStorage.temporary(named: "partial-library")
            defer { storage.removeTemporaryFiles() }
            let first = CloudLibraryIdentity(), second = CloudLibraryIdentity()
            let transport = LibraryTransport(LibraryServer())
            let store = ArcadeStore(storage: storage, bundledProofs: nil)
            let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [first, second])
            defer { sync.stop() }
            if failRead { transport.failedReads = [second.id] }
            else { transport.failedWrites = [second.id] }
            await sync.syncNow()
            #expect(sync.state == .pending)
            #expect(sync.lastSynced == nil)
            transport.failedReads = []; transport.failedWrites = []
            await sync.syncNow()
            #expect(sync.state == .synced)
            #expect(sync.lastSynced != nil)
            #expect(transport.server.files[first.id] == transport.server.files[second.id])
        }
    }
    @Test func aSaveDuringUploadRemainsPendingUntilTheNewProgressUploads() async throws {
        let storage = try AppStorage.temporary(named: "save-during-upload")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let identity = CloudLibraryIdentity(), transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [identity])
        defer { sync.stop() }
        transport.afterSave = {
            transport.afterSave = nil
            _ = store.record(self.run(store.records.mainProfileID, index: 7))
        }
        await sync.syncNow()
        #expect(sync.state == .pending)
        #expect(sync.lastSynced == nil)
        await sync.syncNow()
        #expect(sync.state == .synced)
        let uploaded = try #require(transport.server.files[identity.id]?.values.first)
        let archive = try CloudLibraryArchive.decode(uploaded)
        #expect(archive.players.values.contains { $0.records.runs.count == 1 })
    }
    @Test func slowCredentialServicesLeaveTheMainActorResponsive() async throws {
        let identity = CloudLibraryIdentity()
        let (started, signal) = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        let access = CloudLibraryDeviceAccess(read: {
            #expect(!Thread.isMainThread)
            signal.yield(())
            // The UI actor must remain free to release this simulated system wait.
            #expect(release.wait(timeout: .now() + 5) == .success)
            return [identity]
        }, write: { keys in
            #expect(!Thread.isMainThread)
            #expect(keys == [identity])
        })
        let transport = AppleCloudLibraryTransport(defaults: .standard, endpoint: nil, deviceAccess: access)
        let loading = Task { try await transport.credentials() }
        for await _ in started { break }
        MainActor.assertIsolated()
        release.signal()
        let keys = try await loading.value
        #expect(keys == [identity])
        release.signal()
        try await transport.storeCredentials(keys)
    }
    @Test func syncingStateAppearsBeforeProviderDiscovery() async throws {
        let storage = try AppStorage.temporary(named: "sync-start-state")
        defer { storage.removeTemporaryFiles() }
        let transport = LibraryTransport(LibraryServer())
        let sync = CloudLibrarySync(store: ArcadeStore(storage: storage, bundledProofs: nil), storage: storage,
            transport: transport, identities: [CloudLibraryIdentity()])
        transport.beforeDiscover = { #expect(sync.state == .syncing) }
        await sync.syncNow()
        #expect(sync.state == .synced)
    }
    @Test func onePasswordPersistsOfflineDuringPlayAndDoesNotDuplicateOnRestart() async throws {
        let storage = try AppStorage.temporary(named: "password-once")
        defer { storage.removeTemporaryFiles() }
        let original = CloudLibraryIdentity()
        let memory = LibraryCredentials([original])
        let transport = AppleCloudLibraryTransport(defaults: storage.defaults, endpoint: nil, deviceAccess: memory.access())
        let sync = CloudLibrarySync(store: ArcadeStore(storage: storage, bundledProofs: nil), storage: storage, transport: transport)
        defer { sync.stop() }
        sync.canImport = { false }
        sync.enabled = false
        try await sync.joinPassword("  test99\n")
        #expect(sync.testerSyncEnabled)
        let shared = try CloudLibraryIdentity(password: "test99")
        #expect(sync.enabled)
        #expect(Set(memory.read().map(\.id)) == [original.id, shared.id])
        // No provider is available in muted tests. Configuration still succeeds.
        #expect(transport.providers.isEmpty)
        let restored = CloudLibrarySync(store: ArcadeStore(storage: storage, bundledProofs: nil), storage: storage,
            transport: AppleCloudLibraryTransport(defaults: storage.defaults, endpoint: nil, deviceAccess: memory.access()))
        defer { restored.stop() }
        #expect(restored.testerSyncEnabled)
        try await restored.enableTesterSync()
        #expect(memory.read().count == 2)
    }
    @Test func testerLibrarySyncsInactivePlayersAndEverySavedSession() async throws {
        let aa = try AppStorage.temporary(named: "tester-all-a"), bb = try AppStorage.temporary(named: "tester-all-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let uva = try #require(a.addProfile(initials: "UVA", portrait: 7, select: false))
        let other = try #require(a.addProfile(initials: "OTHER", portrait: 2, select: true))
        let firstSeat = UUID().uuidString.lowercased(), secondSeat = UUID().uuidString.lowercased()
        try a.importLibraryHotSeats([
            .init(id: firstSeat, host: a.records.mainProfileID, players: [a.records.mainProfileID, uva.id], turn: uva.id, active: false, savedAt: Date(), policy: .everyLevel),
            .init(id: secondSeat, host: uva.id, players: [uva.id, other.id], turn: other.id, active: false, savedAt: Date(), policy: .atFirstFail)])
        func progress(_ index: Int) -> GameProgressPreferences {
            .init(values: ["cleared/release/lemmings": .completed([index]),
                "FanLevelsPassed": .fanLevels(["v2|catalogue:123|Lesson \(index)"]),
                "nativeL2Campaign.v1.bundled": .tribes(.init(tribe: 0, level: 1,
                    results: [0: .init(startingPopulation: 60, saved: 20 + index, medal: .gold, levelFingerprint: "fixture")])),
                "nativeL3ClassicPreview.v1.bundled": .chronicles(.init(index: 1, population: 30 + index, completed: [0: 30 + index], tribe: .classic))])
        }
        for (index, player) in a.records.profiles.enumerated() {
            try progress(index).apply(defaults: aa.defaults, profileID: player.id)
        }
        try progress(4).apply(defaults: aa.defaults, profileID: a.records.mainProfileID, sessionID: firstSeat)
        try progress(5).apply(defaults: aa.defaults, profileID: uva.id, sessionID: secondSeat)
        let memoryA = LibraryCredentials([]), memoryB = LibraryCredentials([])
        let setupA = CloudLibrarySync(store: a, storage: aa, transport: AppleCloudLibraryTransport(defaults: aa.defaults, endpoint: nil, deviceAccess: memoryA.access()))
        let setupB = CloudLibrarySync(store: b, storage: bb, transport: AppleCloudLibraryTransport(defaults: bb.defaults, endpoint: nil, deviceAccess: memoryB.access()))
        defer { setupA.stop(); setupB.stop() }
        setupA.canImport = { false }; setupB.canImport = { false }
        try await setupA.enableTesterSync(); try await setupB.enableTesterSync()
        #expect(memoryA.read() == memoryB.read())
        #expect(a.records.activeProfileID == other.id)
        let server = LibraryServer()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: memoryA.read())
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: memoryB.read())
        defer { sa.stop(); sb.stop() }
        await sa.syncNow(); await sb.syncNow()
        #expect(b.records.profiles.count == a.records.profiles.count)
        #expect(!b.hotSeatIsActive)
        for (index, player) in a.records.profiles.enumerated() {
            let restored = try #require(b.records.profiles.first { $0.initials == player.initials })
            #expect(GameProgressPreferences.capture(defaults: bb.defaults, profileID: restored.id, profileIDs: b.records.profiles.map(\.id)) == progress(index))
        }
        for (seat, expected) in [(firstSeat, progress(4)), (secondSeat, progress(5))] {
            let saved = try #require(b.libraryHotSeats.first { $0.id == seat })
            #expect(GameProgressPreferences.capture(defaults: bb.defaults, profileID: saved.host,
                profileIDs: b.records.profiles.map(\.id), sessionID: seat) == expected)
        }
    }
    @Test func staleDiscoveryCannotReplaceThePasswordCredential() async throws {
        let original = CloudLibraryIdentity(), shared = try CloudLibraryIdentity(password: "test99")
        let memory = LibraryCredentials([original])
        let access = memory.access()
        _ = try await access.storeCredentials([shared])
        let restored = try await access.storeCredentials([original])
        #expect(Set(restored.map(\.id)) == [original.id, shared.id])
        #expect(Set(memory.read().map(\.id)) == [original.id, shared.id])
    }
    @Test func unreadableCredentialsNeverCreateReplacementKeys() async {
        let access = CloudLibraryDeviceAccess(read: {
            throw URLError(.userAuthenticationRequired)
        }, write: { _ in
            Issue.record("Unreadable credentials must not be overwritten")
        })
        await #expect(throws: URLError.self) { try await access.credentials() }
        await #expect(throws: URLError.self) { try await access.storeCredentials([CloudLibraryIdentity()]) }
    }
    private func run(_ owner: String, index: Int, saved: Int = 10) -> ArcadeRun {
        let conditions = TrolleyConditions(gameID: "lemmings", packID: "release/lemmings", levelID: "level-\(index)",
            levelFingerprint: String(repeating: "b", count: 64), rulesetVersion: "classic-dos-v1", physicsMode: "classic-dos-v1",
            population: 10, rescueRequirement: 5, startingSkills: ["digger": 1], timeLimitSeconds: 300)
        return .init(profileID: owner,
            level: .init(id: "level-\(index)", title: "Level \(index)", game: "Classic", rules: "DOS", total: 10, required: 5, conditions: conditions),
            saved: saved, didWin: true, skills: ["digger": 1], seconds: Double(15 + index), telemetry: .init(released: 10))
    }
    @Test func restoresEveryProfilePortraitRecordAndAchievementWithoutMergingNames() async throws {
        let mac = try AppStorage.temporary(named: "library-mac"), mobile = try AppStorage.temporary(named: "library-ios")
        defer { mac.removeTemporaryFiles(); mobile.removeTemporaryFiles() }
        let a = ArcadeStore(storage: mac, bundledProofs: nil), b = ArcadeStore(storage: mobile, bundledProofs: nil)
        #expect(b.importProfiles([.init(id: "default", initials: "LEM")], activeID: "default"))
        let guest = try #require(a.addProfile(initials: "LEM", portrait: 6, select: false))
        #expect(a.record(run(a.records.mainProfileID, index: 0)) != nil)
        #expect(a.record(run(guest.id, index: 1)) != nil)
        mac.defaults.set([0], forKey: GameProgressPreferences.completedKey(pack: "release/lemmings", profileID: a.records.mainProfileID))
        let identity = CloudLibraryIdentity(), server = LibraryServer()
        let sa = CloudLibrarySync(store: a, storage: mac, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: mobile, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        #expect(sa.state == .synced && sb.state == .synced)
        #expect(b.records.profiles.count == 2)
        #expect(b.records.profiles.filter { $0.initials == "LEM" }.count == 2)
        let restoredGuest = try #require(b.records.profiles.first { $0.portrait == 6 })
        #expect(b.records.runs.filter { $0.profileID == restoredGuest.id }.count == 1)
        #expect(b.records.careerAchievements(profileID: restoredGuest.id).contains(.allHome))
        #expect(b.records.runs.filter { $0.profileID == "default" }.count == 1)
        #expect(GameProgressPreferences.completed(pack: "release/lemmings", profileID: "default", defaults: mobile.defaults) == [0])
        #expect(b.records.activeProfileID == "default")
    }
    @Test func existingIndependentPlayersRemainSeparateWhenLibrariesAreLinked() async throws {
        let aa = try AppStorage.temporary(named: "existing-a"), bb = try AppStorage.temporary(named: "existing-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        #expect(a.record(run(a.records.mainProfileID, index: 0)) != nil)
        #expect(b.record(run(b.records.mainProfileID, index: 1)) != nil)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow()
        #expect(a.records.profiles.count == 2 && b.records.profiles.count == 2)
        #expect(a.records.runs.filter { $0.profileID == a.records.mainProfileID }.count == 1)
        #expect(b.records.runs.filter { $0.profileID == b.records.mainProfileID }.count == 1)
    }
    @Test func copiedPlayerIDsRestoreNewerProgressWithoutDuplicatingPlayers() async throws {
        let aa = try AppStorage.temporary(named: "copied-a"), bb = try AppStorage.temporary(named: "copied-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let player = ArcadeProfile(initials: "TEST", portrait: 4)
        #expect(a.importProfiles([player], activeID: player.id))
        #expect(b.importProfiles([player], activeID: player.id))
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        #expect(a.record(run(player.id, index: 0)) != nil)
        await sa.syncNow(); await sb.syncNow()
        #expect(b.records.profiles == [player])
        #expect(b.records.runs.count == 1)
        #expect(b.record(run(player.id, index: 1)) != nil)
        await sb.syncNow(); await sa.syncNow()
        #expect(a.records.profiles == [player] && a.records.runs.count == 2)
        await sa.syncNow(); await sb.syncNow()
        #expect(b.records.runs.count == 2)
    }
    @Test func originalPlayerUUIDFindsAnOlderCloudIdentityWithoutResultHistory() async throws {
        let storage = try AppStorage.temporary(named: "older-cloud-id")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let player = ArcadeProfile(initials: "TEST", portrait: 4)
        #expect(store.importProfiles([player], activeID: player.id))
        let global = UUID().uuidString.lowercased(), device = UUID().uuidString.lowercased()
        let progress = GameProgressPreferences(values: ["cleared/release/lemmings": .completed([0, 1, 2])])
        let cloud = CloudLibraryArchive.Player(profile: .init(id: global, initials: player.initials, portrait: player.portrait),
            records: try ArcadeRecords().cloudRecords(profileID: ArcadeProfile.legacyID), progress: progress,
            stamp: .init(counter: 9, device: device), sourceProfileIDs: [player.id.lowercased()])
        let identity = CloudLibraryIdentity(), server = LibraryServer()
        server.files[identity.id] = [device: try CloudLibraryArchive(players: [global: cloud], primary: global).encoded()]
        let sync = CloudLibrarySync(store: store, storage: storage, transport: LibraryTransport(server), identities: [identity])
        await sync.syncNow(); await sync.syncNow()
        #expect(sync.state == .synced && store.records.profiles == [player])
        #expect(GameProgressPreferences.completed(pack: "release/lemmings", profileID: player.id, defaults: storage.defaults) == [0, 1, 2])
        let versions = try server.files[identity.id]!.values.map { try CloudLibraryArchive.decode($0) }
        #expect(versions.allSatisfy { $0.players.count == 1 && $0.players[global] != nil })
    }
    @Test func copiedLegacyResultsRecoverIdentityAndIdenticalHotSeatRevision() async throws {
        let aa = try AppStorage.temporary(named: "legacy-copy-a"), bb = try AppStorage.temporary(named: "legacy-copy-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        _ = try #require(a.addProfile(initials: "GF", portrait: 7, select: false))
        #expect(a.record(run(a.records.mainProfileID, index: 0)) != nil)
        a.prepareHotSeat(); a.turnPolicy = .atFirstFail
        #expect(a.passSessionTurn(after: a.records.mainProfileID))
        let seat = try #require(a.hotSeatID)
        let progress = GameProgressPreferences(values: ["cleared/release/lemmings": .completed([0]),
            "nativeL2Campaign.v1.bundled": .tribes(.init(tribe: 0, level: 1, results: [0: .init(startingPopulation: 60, saved: 48, medal: .gold, levelFingerprint: "fixture")])),
            "nativeL3ClassicPreview.v1.bundled": .chronicles(.init(index: 1, population: 28, completed: [0: 28], tribe: .classic))])
        try progress.apply(defaults: aa.defaults, profileID: a.records.mainProfileID, sessionID: seat)
        // Copy the records and session without copying the device sync file.
        _ = try b.mergeLibraryPlayers(try a.records.profiles.map { ($0, try a.records.cloudRecords(profileID: $0.id)) }, deleted: [])
        try b.importLibraryHotSeats(a.libraryHotSeats)
        try progress.apply(defaults: bb.defaults, profileID: b.records.mainProfileID, sessionID: seat)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow()
        #expect(sa.state == .synced && sb.state == .synced)
        #expect(a.records.profiles.count == 2 && b.records.profiles.count == 2)
        #expect(b.libraryHotSeats.map(\.id) == [seat])
        // Advance the original campaign, then restore its descendant on the copy.
        var advanced = progress; advanced.addCompleted([1], pack: "release/lemmings")
        try advanced.apply(defaults: aa.defaults, profileID: a.records.mainProfileID, sessionID: seat)
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        #expect(b.libraryHotSeats.map(\.id) == [seat])
        #expect(GameProgressPreferences.capture(defaults: bb.defaults, profileID: b.records.mainProfileID,
            profileIDs: b.records.profiles.map(\.id), sessionID: seat) == advanced)
        #expect(!b.hotSeatIsActive)
        #expect(b.resumeHotSeat(id: seat))
        #expect(b.playingProfile?.portrait == 7 && b.turnPolicy == .atFirstFail)
    }
    @Test func deletingAnOlderIdentityAlsoRemovesItsOriginalUUID() throws {
        let global = UUID().uuidString.lowercased(), source = UUID().uuidString.lowercased()
        let device = UUID().uuidString.lowercased()
        let player = CloudLibraryArchive.Player(profile: .init(id: global, initials: "TEST"),
            records: try ArcadeRecords().cloudRecords(profileID: ArcadeProfile.legacyID), progress: .init(),
            stamp: .init(counter: 1, device: device), sourceProfileIDs: [source])
        var archive = CloudLibraryArchive(players: [global: player], primary: global)
        try archive.merge(.init(deleted: [global]))
        #expect(archive.deleted == [global, source] && archive.players.isEmpty)
        var copy = player; copy.profile = .init(id: source, initials: "TEST")
        try archive.merge(.init(players: [source: copy], primary: source))
        #expect(archive.players.isEmpty)
    }
    @Test func previewBuildRestoresLatestSharedLibraryByDefault() async throws {
        let aa = try AppStorage.temporary(named: "preview-source"), bb = try AppStorage.temporary(named: "preview-destination")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let preview = AppStorage(applicationSupport: bb.applicationSupport, resources: bb.resources,
            defaults: bb.defaults, isPreviewBuild: true)
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: preview, bundledProofs: nil)
        #expect(a.record(run(a.records.mainProfileID, index: 0)) != nil)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: preview, transport: LibraryTransport(server), identities: [identity])
        try GameProgressPreferences(values: ["cleared/release/lemmings": .completed([]),
            "ClassicGameProgress": .classic(.init(furthestReached: ["Fun": 0], passed: []))])
            .apply(defaults: bb.defaults, profileID: b.records.mainProfileID)
        sb.captureExtra = { _, _ in .init(values: ["LearningJourneyProgress": .learning(.init())]) }
        #expect(sb.enabled)
        await sa.syncNow(); await sb.syncNow()
        #expect(b.records.runs.count == 1 && b.records.profiles.count == 1)
        let integration = AppStorage(applicationSupport: bb.applicationSupport, resources: bb.resources,
            defaults: bb.defaults, isIntegrationTestBuild: true)
        #expect(!CloudLibrarySync(store: b, storage: integration, transport: LibraryTransport(server)).enabled)
        sb.enabled = false
        #expect(!CloudLibrarySync(store: b, storage: preview, transport: LibraryTransport(server)).enabled)
    }
    @Test func reinstallAdoptsTheExistingPlayerWhenCloudDiscoveryArrivesAfterReopen() async throws {
        let original = try AppStorage.temporary(named: "restore-source")
        let fresh = try AppStorage.temporary(named: "restore-reinstall")
        defer { original.removeTemporaryFiles(); fresh.removeTemporaryFiles() }
        let server = LibraryServer()
        let existingLibrary = CloudLibraryIdentity(), initialLibrary = CloudLibraryIdentity()
        let source = ArcadeStore(storage: original, bundledProofs: nil)
        source.updateProfile(source.records.mainProfileID, initials: "EV", portrait: 5)
        #expect(source.record(run(source.records.mainProfileID, index: 7)) != nil)
        let sender = CloudLibrarySync(store: source, storage: original, transport: LibraryTransport(server),
            identities: [existingLibrary])
        await sender.syncNow()
        let firstLaunch = CloudLibrarySync(store: ArcadeStore(storage: fresh, bundledProofs: nil),
            storage: fresh, transport: LibraryTransport(server), identities: [initialLibrary])
        await firstLaunch.syncNow()
        firstLaunch.stop()

        let reopened = ArcadeStore(storage: fresh, bundledProofs: nil)
        let receiver = LibraryTransport(server)
        receiver.discoveredIdentities = [existingLibrary]
        let sync = CloudLibrarySync(store: reopened, storage: fresh, transport: receiver, identities: [initialLibrary])
        var restoredPrimary = false
        sync.onImported = { restoredPrimary = $0 }
        receiver.offline = true
        await sync.syncNow()
        #expect(sync.state == .offline)
        #expect(reopened.records.runs.isEmpty)
        receiver.offline = false
        receiver.failedReads = [initialLibrary.id]
        sync.canImport = { false }
        await sync.syncNow()
        #expect(sync.state == .pending)
        #expect(!restoredPrimary && reopened.records.runs.isEmpty)
        sync.canImport = { true }
        await sync.syncNow()
        #expect(restoredPrimary)
        #expect(reopened.records.profiles.count == 1)
        #expect(reopened.records.activeProfile.initials == "EV")
        #expect(reopened.records.activeProfile.portrait == 5)
        #expect(reopened.records.runs.map(\.profileID) == [reopened.records.activeProfileID])
        #expect(sync.state == .pending)
        receiver.failedReads = []
        await sync.syncNow()
        #expect(sync.state == .synced)
        let restored = ArcadeStore(storage: fresh, bundledProofs: nil)
        #expect(restored.records.activeProfile.initials == "EV")
        #expect(restored.records.profiles.count == 1 && restored.records.runs.count == 1)
    }
    @Test func reinstallSelectsProgressOverAStarterProfileUploadedByAnOlderApp() async throws {
        let storage = try AppStorage.temporary(named: "restore-legacy-starter")
        defer { storage.removeTemporaryFiles() }
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let starter = "00000000-0000-0000-0000-000000000001"
        let player = "00000000-0000-0000-0000-000000000002"
        let device = UUID().uuidString.lowercased()
        let stamp = CloudLibraryArchive.Stamp(counter: 1, device: device)
        let empty = ArcadeRecords()
        var placeholder = CloudLibraryArchive.Player(profile: .init(id: starter, initials: "LEM"),
            records: try empty.cloudRecords(profileID: empty.mainProfileID), progress: .init(), stamp: stamp)
        placeholder.sourceProfileIDs = [starter]
        var played = ArcadeRecords()
        _ = played.record(run(played.mainProfileID, index: 7))
        let returning = CloudLibraryArchive.Player(profile: .init(id: player, initials: "LEM"),
            records: try played.cloudRecords(profileID: played.mainProfileID), progress: .init(), stamp: stamp)
        server.files[identity.id] = [device: try CloudLibraryArchive(players: [starter: placeholder], primary: starter).encoded()]
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let sync = CloudLibrarySync(store: store, storage: storage, transport: LibraryTransport(server), identities: [identity])
        var restoredPrimary = false
        sync.onImported = { restoredPrimary = $0 }
        await sync.syncNow()
        #expect(!restoredPrimary)

        server.files[identity.id] = [device: try CloudLibraryArchive(
            players: [starter: placeholder, player: returning], primary: starter).encoded()]
        await sync.syncNow()
        #expect(restoredPrimary)
        #expect(store.records.runs.map(\.profileID) == [store.records.activeProfileID])
        #expect(store.records.profiles.count == 2)
    }
    @Test func sharedLearningProgressUsesItsSessionAndKeepsSoloSeparate() throws {
        let storage = try AppStorage.temporary(named: "shared-learning")
        defer { storage.removeTemporaryFiles() }
        var solo = LearningJourneyProgress(), shared = LearningJourneyProgress()
        let first = LevelCatalogueIdentity(engine: .classic, packID: "release/lemmings", levelID: "level-0")
        let second = LevelCatalogueIdentity(engine: .classic, packID: "release/lemmings", levelID: "level-1")
        solo.record(first, won: true); shared.record(second, won: true)
        try GameProgressPreferences(values: ["LearningJourneyProgress": .learning(solo)])
            .apply(defaults: storage.defaults, profileID: "default")
        try GameProgressPreferences(values: ["LearningJourneyProgress": .learning(shared)])
            .apply(defaults: storage.defaults, profileID: "default", sessionID: "seat")
        #expect(GameProgressPreferences.learning(profileID: "default", defaults: storage.defaults) == solo)
        #expect(GameProgressPreferences.learning(profileID: "default", sessionID: "seat", defaults: storage.defaults) == shared)
        #expect(GameProgressPreferences.learning(profileID: "another-player", sessionID: "seat", defaults: storage.defaults) == shared)
    }
    @Test func offlineResultsMergeOnReconnectAndRepeatedReceiptDoesNotDuplicateAttempts() async throws {
        let aa = try AppStorage.temporary(named: "offline-a"), bb = try AppStorage.temporary(named: "offline-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let server = LibraryServer(), identity = CloudLibraryIdentity(), ta = LibraryTransport(server), tb = LibraryTransport(server)
        #expect(a.record(run(a.records.mainProfileID, index: 0)) != nil)
        let sa = CloudLibrarySync(store: a, storage: aa, transport: ta, identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: tb, identities: [identity])
        await sa.syncNow(); await sb.syncNow()
        ta.offline = true; tb.offline = true
        #expect(a.record(run(a.records.mainProfileID, index: 1)) != nil)
        #expect(b.record(run(b.records.mainProfileID, index: 2)) != nil)
        await sa.syncNow(); await sb.syncNow()
        #expect(sa.state == .offline && sb.state == .offline)
        ta.offline = false; tb.offline = false
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow(); await sb.syncNow(); await sa.syncNow()
        #expect(a.records.trolley.attempts.count == 3 && b.records.trolley.attempts.count == 3)
    }
    @Test func importsWaitForSafeMenuAndLocalMutationDuringFetchGetsAnotherPass() async throws {
        let aa = try AppStorage.temporary(named: "safe-a"), bb = try AppStorage.temporary(named: "safe-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let server = LibraryServer(), identity = CloudLibraryIdentity(), ta = LibraryTransport(server), tb = LibraryTransport(server)
        #expect(a.record(run(a.records.mainProfileID, index: 0)) != nil)
        let sa = CloudLibrarySync(store: a, storage: aa, transport: ta, identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: tb, identities: [identity])
        sb.canImport = { false }
        await sa.syncNow(); await sb.syncNow()
        #expect(sb.state == .pending && b.records.runs.isEmpty)
        sb.canImport = { true }; await sb.syncNow()
        #expect(b.records.runs.count == 1)
        tb.afterLoad = { b.notifyProgressChanged() }
        let writes = tb.writes
        await sb.syncNow()
        #expect(sb.state == .pending && tb.writes == writes)
        sb.stop()
    }
    @Test(arguments: [true, false])
    func olderRecordsCannotDeleteAMappedPlayer(damagedPrimary: Bool) async throws {
        let first = try AppStorage.temporary(named: "recovered-owner")
        let second = try AppStorage.temporary(named: "recovered-peer")
        defer { first.removeTemporaryFiles(); second.removeTemporaryFiles() }
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let transport = LibraryTransport(server)
        let file = ArcadeStore.recordsFile(storage: first)
        let owner = ArcadeStore(storage: first, bundledProofs: nil)
        _ = try #require(owner.updateProfile(owner.records.mainProfileID, initials: "ACE", portrait: 1))
        let older = try Data(contentsOf: file)
        let guest = try #require(owner.addProfile(initials: "PAL", portrait: 7, select: false))
        let result = run(guest.id, index: 1)
        try #require(owner.record(result) != nil)
        let seat = UUID().uuidString
        try owner.importLibraryHotSeats([.init(id: seat, host: owner.records.mainProfileID,
            players: [owner.records.mainProfileID, guest.id], turn: guest.id, active: false)])
        let peer = ArcadeStore(storage: second, bundledProofs: nil)
        let remote = CloudLibrarySync(store: peer, storage: second, transport: LibraryTransport(server), identities: [identity])
        await CloudLibrarySync(store: owner, storage: first, transport: transport, identities: [identity]).syncNow()
        await remote.syncNow()
        try #require(peer.records.runs.contains { $0.id == result.id })

        try older.write(to: file.appendingPathExtension("backup"), options: .atomic)
        try (damagedPrimary ? Data("damaged".utf8) : older).write(to: file, options: .atomic)
        let recovered = ArcadeStore(storage: first, bundledProofs: nil)
        try #require(recovered.records.profiles.count == 1)
        let sync = CloudLibrarySync(store: recovered, storage: first, transport: transport, identities: [identity])
        transport.offline = true
        await sync.syncNow()
        #expect(sync.state == .offline)
        transport.offline = false
        await sync.syncNow()
        await remote.syncNow()
        for payload in try await transport.load(identity) {
            let archive = try CloudLibraryArchive.decode(payload)
            #expect(!archive.deleted.contains(guest.id.lowercased()))
        }
        for storage in [first, second] {
            for _ in 0..<2 {
                let reopened = ArcadeStore(storage: storage, bundledProofs: nil)
                let next = CloudLibrarySync(store: reopened, storage: storage,
                    transport: LibraryTransport(server), identities: [identity])
                await next.syncNow()
                #expect(next.state == .synced)
                let pal = try #require(reopened.records.profiles.first { $0.initials == "PAL" })
                #expect(reopened.records.runs.contains { $0.profileID == pal.id && $0.id == result.id })
                #expect(reopened.savedHotSeats.first { $0.id == seat }?.turn == pal.id)
            }
        }
    }

    @Test func tombstonesPreventAnOfflineDeviceFromResurrectingADeletedPlayer() async throws {
        let aa = try AppStorage.temporary(named: "delete-a"), bb = try AppStorage.temporary(named: "delete-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let guest = try #require(a.addProfile(initials: "GF", portrait: 7, select: false))
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow()
        #expect(a.deleteProfile(guest.id))
        let reopened = ArcadeStore(storage: aa, bundledProofs: nil)
        let restored = CloudLibrarySync(store: reopened, storage: aa, transport: LibraryTransport(server), identities: [identity])
        await restored.syncNow(); await sb.syncNow(); await restored.syncNow()
        #expect(restored.state == .synced && reopened.records.profiles.count == 1)
        #expect(a.records.profiles.count == 1 && b.records.profiles.count == 1)
        #expect(b.records.profiles.allSatisfy { $0.portrait != 7 })
    }
    enum Interruption: CaseIterable { case records, mobileFiles, localState }

    @Test(arguments: [Interruption.mobileFiles, .localState])
    func retryKeepsPlayAfterInterruptedImport(at boundary: Interruption) async throws {
        let first = try AppStorage.temporary(named: "journal-before")
        let second = try AppStorage.temporary(named: "journal-after")
        defer { first.removeTemporaryFiles(); second.removeTemporaryFiles() }
        let sender = ArcadeStore(storage: first, bundledProofs: nil)
        let guest = try #require(sender.addProfile(initials: "GF", portrait: 7, select: false))
        sender.prepareHotSeat()
        #expect(sender.passSessionTurn(after: sender.records.mainProfileID))
        let id = try #require(sender.hotSeatID)
        let key = "LearningJourneySession"
        let incoming = try journey(at: 1, time: 2000)
        try GameProgressPreferences(values: [key: .journeySession(incoming)])
            .apply(defaults: first.defaults, profileID: sender.records.mainProfileID, sessionID: id)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let source = CloudLibrarySync(store: sender, storage: first, transport: LibraryTransport(server), identities: [identity])
        await source.syncNow()
        let transport = LibraryTransport(server)
        let store = ArcadeStore(storage: second, bundledProofs: nil)
        let receiver = CloudLibrarySync(store: store, storage: second, transport: transport, identities: [identity])
        let file = second.applicationSupport.appendingPathComponent("Cloud Library/local-state-v2.json")
        receiver.importSeats = { _ in
            if boundary == .mobileFiles { throw CocoaError(.fileWriteOutOfSpace) }
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        }
        await receiver.syncNow()
        #expect(receiver.hasPendingImport && transport.writes == 0)
        receiver.stop()
        if boundary == .localState { try FileManager.default.removeItem(at: file) }
        #expect(store.resumeHotSeat(id: id))
        let current = try #require(store.playingProfile)
        #expect(current.portrait == guest.portrait)
        let host = store.records.mainProfileID
        var run = try #require(incoming.run)
        let moved = run.advance()
        #expect(moved)
        let later = JourneySessionSnapshot(run: run, updatedAt: Date(timeIntervalSince1970: 1000))
        try GameProgressPreferences(values: [key: .journeySession(later)])
            .apply(defaults: second.defaults, profileID: host, sessionID: id)
        #expect(store.passSessionTurn(after: current.id))
        for offline in [true, false, false] {
            transport.offline = offline
            let local = ArcadeStore(storage: second, bundledProofs: nil)
            let retry = CloudLibrarySync(store: local, storage: second, transport: transport, identities: [identity])
            await retry.syncNow()
            #expect(!retry.hasPendingImport)
            #expect(retry.state == (offline ? .offline : .synced))
            #expect(local.libraryHotSeats.first { $0.id == id }?.turn == host)
            #expect(GameProgressPreferences.journeySession(profileID: host, sessionID: id, defaults: second.defaults) == later)
        }
        await source.syncNow()
        #expect(sender.libraryHotSeats.first { $0.id == id }?.turn == sender.records.mainProfileID)
        #expect(GameProgressPreferences.journeySession(profileID: sender.records.mainProfileID,
            sessionID: id, defaults: first.defaults) == later)
    }

    @Test(arguments: [true, false])
    func resolvedMacJourneyOverridesFasterClockOnlyForSelectedSeat(archived: Bool) throws {
        let storage = try AppStorage.temporary(named: "resolved-journey")
        defer { storage.removeTemporaryFiles() }
        let file = storage.applicationSupport.appendingPathComponent("journeys.json")
        let store = try LevelPlaylistStore(file: file)
        let seat = "seat"
        let chosen = try journey(at: 1, time: 100)
        let previous = try journey(at: 0, time: 200)
        if archived { try store.importJourneySession(try journey(at: 2, time: 300), hotSeatID: "other") }
        try store.importJourneySession(previous, hotSeatID: seat)
        #expect(try !store.importJourneySession(chosen, hotSeatID: seat))
        try store.importJourneySession(chosen, hotSeatID: seat, resolvedHandover: true)
        let reopened = try LevelPlaylistStore(file: file)
        #expect(reopened.resumableLearningJourney(hotSeatID: seat)?.run == chosen.run)
        #expect(reopened.activeRunHotSeatID == (archived ? "other" : seat))
    }

    @Test(arguments: Interruption.allCases)
    func interruptedImportFinishesBeforeOfflineDiscovery(at boundary: Interruption) async throws {
        let aa = try AppStorage.temporary(named: "journal-source"), bb = try AppStorage.temporary(named: "journal-destination")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil)
        let guest = try #require(a.addProfile(initials: "GF", portrait: 7, select: false))
        a.prepareHotSeat()
        #expect(a.passSessionTurn(after: a.records.activeProfileID))
        let seat = try #require(a.hotSeatID)
        let snapshot = try journey(at: 2, time: 987)
        try GameProgressPreferences(values: ["LearningJourneySession": .journeySession(snapshot)])
            .apply(defaults: aa.defaults, profileID: a.records.mainProfileID, sessionID: seat)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let source = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        await source.syncNow()
        let transport = LibraryTransport(server)
        let file = bb.applicationSupport.appendingPathComponent("Cloud Library/local-state-v2.json")
        let destination = ArcadeStore(storage: bb, bundledProofs: nil)
        let interrupted = CloudLibrarySync(store: destination, storage: bb, transport: transport, identities: [identity])
        var notified = false
        interrupted.onImported = { _ in notified = true }
        destination.onProgressChanged = {
            if boundary == .records { withUnsafeCurrentTask { $0?.cancel() } }
        }
        interrupted.importSeats = { _ in
            if boundary == .localState {
                try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
            } else if boundary == .mobileFiles { throw CocoaError(.fileWriteOutOfSpace) }
        }
        await Task { await interrupted.syncNow() }.value
        if boundary == .records {
            #expect(interrupted.state == .pending && destination.libraryHotSeats.isEmpty)
        } else if case .failed = interrupted.state {
            #expect(interrupted.lastSynced == nil)
        } else { Issue.record("Local write failure reported as \(interrupted.state)") }
        #expect(transport.writes == 0 && !notified && interrupted.hasPendingImport)
        if boundary == .localState { try FileManager.default.removeItem(at: file) }
        interrupted.stop()
        transport.offline = true
        let b = ArcadeStore(storage: bb, bundledProofs: nil)
        let retry = CloudLibrarySync(store: b, storage: bb, transport: transport, identities: [identity])
        var applied = 0
        retry.importSeats = { sessions in
            let restored = try #require(sessions.first { $0.id == seat })
            #expect(b.records.profile(restored.turn ?? "")?.portrait == guest.portrait)
            #expect(GameProgressPreferences.journeySession(profileID: restored.host, sessionID: seat, defaults: bb.defaults) == snapshot)
            applied += 1
        }
        retry.canImport = { false }
        await retry.syncNow()
        #expect(applied == 0 && retry.state == .pending)
        retry.canImport = { true }
        transport.beforeDiscover = { #expect(applied == 1) }
        await retry.syncNow()
        #expect(applied == 1 && retry.state == .offline)
        #expect(transport.writes == 0)
        #expect(FileManager.default.fileExists(atPath: file.path))
        transport.beforeDiscover = nil
        transport.offline = false
        await retry.syncNow()
        #expect(retry.state == .synced)
        let commits = applied
        await retry.syncNow()
        #expect(applied == commits && !retry.hasPendingImport)
        #expect(b.records.profiles.count == 2)
        #expect(b.libraryHotSeats.filter { $0.id == seat }.count == 1)
        #expect(b.resumeHotSeat(id: seat))
        #expect(b.playingProfile?.portrait == guest.portrait)
    }

    @Test func unreadableSyncMetadataBlocksReplacement() async throws {
        let storage = try AppStorage.temporary(named: "unreadable-state")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let transport = LibraryTransport(LibraryServer())
        let file = storage.applicationSupport.appendingPathComponent("Cloud Library/local-state-v2.json")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        var discovered = false
        transport.beforeDiscover = { discovered = true }
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [.init()])
        await sync.syncNow()
        if case .failed = sync.state {} else { Issue.record("Unreadable state must stop sync") }
        #expect(!discovered && transport.writes == 0)
    }

    @Test func hotSeatRestoresRosterPolicyTurnAndSharedProgressAcrossEngines() async throws {
        let aa = try AppStorage.temporary(named: "seat-a"), bb = try AppStorage.temporary(named: "seat-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let guest = try #require(a.addProfile(initials: "GF", portrait: 7, select: false))
        a.prepareHotSeat(); a.turnPolicy = .atFirstFail
        #expect(a.passSessionTurn(after: a.records.activeProfileID))
        let seat = try #require(a.hotSeatID)
        let entries = try [LevelSourceEngine.classic, .lemmings2, .lemmings3].enumerated().map { index, engine in
            try LevelPlaylistEntry(identity: .init(engine: engine, packID: "test", levelID: "\(index)"),
                catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Test", levelNameSnapshot: "Lesson \(index)", levelNumberSnapshot: index + 1)
        }
        let queue = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID), pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: entries, currentIndex: 1)
        let journeySnapshot = JourneySessionSnapshot(run: queue, l2Progress: ["fixture": Data([1, 2, 3])])
        let progress = GameProgressPreferences(values: ["LearningJourneySession": .journeySession(journeySnapshot),
            "cleared/release/lemmings": .completed([0, 1]),
            "nativeL2Campaign.v1.bundled": .tribes(.init(tribe: 0, level: 1, results: [0: .init(startingPopulation: 60, saved: 50, medal: .gold, levelFingerprint: "fixture")])),
            "nativeL3ClassicPreview.v1.bundled": .chronicles(.init(index: 1, population: 30, completed: [0: 30], tribe: .classic))])
        try progress.apply(defaults: aa.defaults, profileID: a.records.mainProfileID, sessionID: seat)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow()
        let restored = try #require(b.savedHotSeats.first { $0.id == seat })
        #expect(restored.policy == .atFirstFail)
        #expect(b.records.profile(restored.turn ?? "")?.portrait == guest.portrait)
        #expect(!b.hotSeatIsActive)
        #expect(GameProgressPreferences.journeySession(profileID: b.records.mainProfileID, defaults: bb.defaults) == nil)
        #expect(GameProgressPreferences.journeySession(profileID: b.records.mainProfileID, sessionID: seat, defaults: bb.defaults) == journeySnapshot)
        #expect(b.resumeHotSeat(id: seat))
        #expect(b.playingProfile?.portrait == 7)
        #expect(GameProgressPreferences.capture(defaults: bb.defaults, profileID: b.records.mainProfileID,
            profileIDs: b.records.profiles.map(\.id), sessionID: seat) == progress)
        b.endHotSeat()
        let girlfriend = try #require(b.records.profiles.first { $0.portrait == 7 })
        b.selectProfile(girlfriend.id)
        #expect(b.savedHotSeats.contains { $0.id == seat })
        b.prepareHotSeat()
        #expect(b.hotSeatID == seat && b.playingProfile?.portrait == 7)
        #expect(b.records.activeProfileID == restored.host)
    }
    @Test func previousSyncedHotSeatSurvivesAnotherSelectedPlayerOfflineAndReopen() async throws {
        let aa = try AppStorage.temporary(named: "previous-seat-a"), bb = try AppStorage.temporary(named: "previous-seat-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        let guest = try #require(a.addProfile(initials: "UVA", portrait: 0, select: false))
        a.prepareHotSeat(); a.turnPolicy = .atFirstFail
        #expect(a.passSessionTurn(after: a.records.activeProfileID))
        let original = try #require(a.hotSeatID)
        let entries = try [LevelSourceEngine.classic, .lemmings2, .lemmings3, .neolemmix].enumerated().map { index, engine in
            try LevelPlaylistEntry(identity: .init(engine: engine, packID: "fixture", levelID: "\(index)"),
                catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Fixture",
                levelNameSnapshot: "Level \(index)", levelNumberSnapshot: index + 1)
        }
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: entries, currentIndex: 2)
        let snapshot = JourneySessionSnapshot(run: run)
        try GameProgressPreferences.saveJourneySession(snapshot, profileID: a.records.mainProfileID,
            sessionID: original, defaults: aa.defaults)
        #expect(a.startNewHotSeat())
        let recent = try #require(a.hotSeatID)
        try GameProgressPreferences.saveJourneySession(JourneySessionSnapshot(run: run), profileID: a.records.mainProfileID,
            sessionID: recent, defaults: aa.defaults)
        let server = LibraryServer(), identity = CloudLibraryIdentity(), transport = LibraryTransport(server)
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: transport, identities: [identity])
        defer { sa.stop(); sb.stop() }
        await sa.syncNow(); await sb.syncNow()
        #expect(sb.state == .synced)
        _ = try #require(b.addProfile(initials: "NEW", portrait: 1, select: true))
        #expect(Set(b.savedHotSeats.map(\.id)) == [original, recent])
        #expect(b.resumeHotSeat(id: recent))
        #expect(b.savedHotSeats.map(\.id) == [original])
        #expect(b.resumeHotSeat(id: original))
        let restoredTurn = b.playingProfileID
        #expect(b.records.profile(restoredTurn)?.initials == guest.initials)
        #expect(b.turnPolicy == .atFirstFail)
        transport.offline = true
        await sb.syncNow()
        #expect(sb.state == .offline)
        let reopened = ArcadeStore(storage: bb, bundledProofs: nil)
        #expect(reopened.hotSeatID == original && reopened.playingProfileID == restoredTurn)
        #expect(reopened.savedHotSeats.map(\.id) == [recent])
        #expect(GameProgressPreferences.journeySession(profileID: reopened.records.activeProfileID,
            sessionID: original, defaults: bb.defaults) == snapshot)
        transport.offline = false
        await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        #expect(sb.state == .synced)
        #expect(b.hotSeatID == original && b.playingProfileID == restoredTurn)
        #expect(b.savedHotSeats.map(\.id) == [recent])
        #expect(GameProgressPreferences.journeySession(profileID: b.records.activeProfileID,
            sessionID: original, defaults: bb.defaults) == snapshot)
    }

    @Test func divergentHotSeatVersionsRetainBothBranchesAndAdvanceIndependently() throws {
        let device = UUID().uuidString.lowercased(), p = UUID().uuidString.lowercased(), q = UUID().uuidString.lowercased(), id = UUID().uuidString.lowercased()
        var archive = CloudLibraryArchive()
        for player in [p, q] {
            archive.players[player] = .init(profile: .init(id: player, initials: "LEM"), records: try ArcadeRecords().cloudRecords(profileID: ArcadeProfile.legacyID),
                progress: .init(), stamp: .init(counter: 1, device: device))
        }
        let parent = CloudLibraryArchive.Seat(id: id, host: p, players: [p, q], turn: p, everyLevel: true, progress: .init(), stamp: .init(counter: 2, device: device))
        var left = parent, right = parent
        left.revision = UUID().uuidString.lowercased(); left.ancestors = [parent.revision]; left.turn = q
        right.revision = UUID().uuidString.lowercased(); right.ancestors = [parent.revision]
        right.progress.addCompleted([0], pack: "release/lemmings")
        archive.seats[id] = [left]
        var incoming = archive; incoming.seats[id] = [right]
        try archive.merge(incoming)
        #expect(archive.seats[id]?.count == 2)
        let first = archive
        try archive.merge(incoming); #expect(archive == first)
        #expect(left.branchID != right.branchID)
        var descendant = left; descendant.revision = UUID().uuidString.lowercased(); descendant.ancestors.insert(left.revision)
        incoming.seats[id] = [descendant]
        try archive.merge(incoming)
        #expect(Set(archive.seats[id]!.map(\.revision)) == [descendant.revision, right.revision])
    }
    @Test func offlineHotSeatRevisionsMergeIntoOneSession() async throws {
        let aa = try AppStorage.temporary(named: "merge-a"), bb = try AppStorage.temporary(named: "merge-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        _ = try #require(a.addProfile(initials: "GF", portrait: 7, select: false))
        a.prepareHotSeat()
        let original = try #require(a.hotSeatID)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow()
        #expect(b.resumeHotSeat(id: original))
        try GameProgressPreferences(values: ["cleared/release/lemmings": .completed([0])])
            .apply(defaults: aa.defaults, profileID: a.records.mainProfileID, sessionID: original)
        try GameProgressPreferences(values: ["cleared/release/lemmings": .completed([1])])
            .apply(defaults: bb.defaults, profileID: b.records.mainProfileID, sessionID: original)
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow()
        func cleared(_ store: ArcadeStore, _ storage: AppStorage) -> GameProgressValue? {
            GameProgressPreferences.capture(defaults: storage.defaults, profileID: store.records.mainProfileID,
                profileIDs: store.records.profiles.map(\.id), sessionID: original).values["cleared/release/lemmings"]
        }
        // Both offline revisions continue the one session. No second session appears.
        for (store, storage) in [(a, aa), (b, bb)] {
            #expect(store.libraryHotSeats.map(\.id) == [original])
            #expect(cleared(store, storage) == .completed([0, 1]))
        }
        try GameProgressPreferences(values: ["cleared/release/lemmings": .completed([0, 1, 5])])
            .apply(defaults: bb.defaults, profileID: b.records.mainProfileID, sessionID: original)
        await sb.syncNow(); await sa.syncNow(); await sb.syncNow(); await sa.syncNow()
        #expect(cleared(a, aa) == .completed([0, 1, 5]))
        #expect(a.libraryHotSeats.map(\.id) == [original] && b.libraryHotSeats.map(\.id) == [original])
    }
    @Test(arguments: [false, true])
    func firstSyncKeepsIndependentHotSeatsWithTheSamePlayers(sameRule: Bool) async throws {
        let aa = try AppStorage.temporary(named: "independent-seats-a")
        let bb = try AppStorage.temporary(named: "independent-seats-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        _ = try #require(a.addProfile(initials: "UVA", portrait: 7, select: false))
        a.prepareHotSeat()
        let classic = try #require(a.hotSeatID), owner = a.records.mainProfileID
        let players = a.sessionProfileIDs, rule = a.turnPolicy
        let otherRule = sameRule ? rule : (rule == .everyLevel ? .atFirstFail : .everyLevel)
        let key = "cleared/release/xmasLemmings1991"
        try GameProgressPreferences(values: [key: .completed([0, 1])])
            .apply(defaults: aa.defaults, profileID: owner, sessionID: classic)
        try #require(a.startNewHotSeat(players: players, policy: otherRule))
        let next = try #require(a.hotSeatID), queue = try journey(at: 1, time: 1_100)
        try GameProgressPreferences.saveJourneySession(queue, profileID: owner, sessionID: next, defaults: aa.defaults)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        defer { sa.stop(); sb.stop() }
        await sa.syncNow(); await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        #expect(sa.state == .synced && sb.state == .synced)
        for (store, storage) in [(a, aa), (b, bb), (ArcadeStore(storage: aa, bundledProofs: nil), aa)] {
            let seats = store.libraryHotSeats
            #expect(Set(seats.map(\.id)) == [classic, next])
            #expect(seats.first { $0.id == classic }?.policy == rule)
            #expect(seats.first { $0.id == next }?.policy == otherRule)
            let host = try #require(seats.first { $0.id == next }?.host)
            let ids = store.records.profiles.map(\.id)
            #expect(GameProgressPreferences.capture(defaults: storage.defaults, profileID: host,
                profileIDs: ids, sessionID: classic).values[key] == .completed([0, 1]))
            #expect(GameProgressPreferences.capture(defaults: storage.defaults, profileID: host,
                profileIDs: ids, sessionID: next).values[key] == nil)
            #expect(GameProgressPreferences.journeySession(profileID: host,
                sessionID: next, defaults: storage.defaults) == queue)
        }
        #expect(sa.retiredHotSeatTargets.isEmpty && sb.retiredHotSeatTargets.isEmpty)
    }

    @Test func offlineJourneyEditSurvivesAFasterRemoteClock() async throws {
        let aa = try AppStorage.temporary(named: "journey-clock-a")
        let bb = try AppStorage.temporary(named: "journey-clock-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        _ = try #require(a.addProfile(initials: "PAL", portrait: 4, select: false))
        a.prepareHotSeat()
        let seat = try #require(a.hotSeatID), owner = a.records.mainProfileID
        var future = try journey(at: 0, time: Date().timeIntervalSince1970 + 3_600)
        future.l2Progress = ["carry": Data([3])]
        try GameProgressPreferences.saveJourneySession(future, profileID: owner, sessionID: seat, defaults: aa.defaults)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let transport = LibraryTransport(server)
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: transport, identities: [identity])
        defer { sa.stop(); sb.stop() }
        await sa.syncNow(); await sb.syncNow()
        let host = try #require(b.libraryHotSeats.first { $0.id == seat }?.host)
        let imported = try #require(GameProgressPreferences.journeySession(profileID: host, sessionID: seat, defaults: bb.defaults))
        let file = bb.applicationSupport.appendingPathComponent("playlist.json")
        let playlist = try LevelPlaylistStore(file: file)
        try #require(try playlist.importJourneySession(imported, hotSeatID: seat))
        transport.offline = true
        try #require(try playlist.advanceActiveRun())
        let edited = try #require(playlist.journeySessions[seat])
        #expect(edited.updatedAt > imported.updatedAt)
        #expect(edited.run?.currentIndex == 1 && edited.l2Progress == future.l2Progress)
        try GameProgressPreferences.saveJourneySession(edited, profileID: host, sessionID: seat, defaults: bb.defaults)
        await sb.syncNow()
        let reopened = try LevelPlaylistStore(file: file)
        #expect(try !reopened.importJourneySession(imported, hotSeatID: seat))
        #expect(reopened.journeySessions[seat] == edited)
        transport.offline = false
        await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        #expect(GameProgressPreferences.journeySession(profileID: owner, sessionID: seat, defaults: aa.defaults) == edited)
        try reopened.setActiveRun(nil)
        let done = try #require(reopened.journeySessions[seat])
        #expect(done.run == nil && done.updatedAt > edited.updatedAt)
        try GameProgressPreferences.saveJourneySession(done, profileID: host, sessionID: seat, defaults: bb.defaults)
        try GameProgressPreferences.saveJourneySession(edited, profileID: host, sessionID: seat, defaults: bb.defaults)
        await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        #expect(GameProgressPreferences.journeySession(profileID: owner, sessionID: seat, defaults: aa.defaults) == done)
        #expect(try LevelPlaylistStore(file: file).resumableLearningJourney(hotSeatID: seat) == nil)
    }

    @Test func recordedLegacyJourneyMergeStillAppliesOnEveryDevice() async throws {
        let aa = try AppStorage.temporary(named: "journey-split-a"), bb = try AppStorage.temporary(named: "journey-split-b")
        defer { aa.removeTemporaryFiles(); bb.removeTemporaryFiles() }
        let a = ArcadeStore(storage: aa, bundledProofs: nil), b = ArcadeStore(storage: bb, bundledProofs: nil)
        _ = try #require(a.addProfile(initials: "UVA", portrait: 7, select: false))
        a.prepareHotSeat()
        let classic = try #require(a.hotSeatID), owner = a.records.mainProfileID
        try GameProgressPreferences(values: ["cleared/release/xmasLemmings1991": .completed([0, 1, 2])])
            .apply(defaults: aa.defaults, profileID: owner, sessionID: classic)
        let server = LibraryServer(), identity = CloudLibraryIdentity()
        let sa = CloudLibrarySync(store: a, storage: aa, transport: LibraryTransport(server), identities: [identity])
        let sb = CloudLibrarySync(store: b, storage: bb, transport: LibraryTransport(server), identities: [identity])
        await sa.syncNow(); await sb.syncNow()
        #expect(b.resumeHotSeat(id: classic))
        // Older Mac builds started the Golden Path in a new session with the same players.
        #expect(a.startNewHotSeat())
        let journey = try #require(a.hotSeatID)
        let entry = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fixture", levelID: "one"),
            catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Fixture",
            levelNameSnapshot: "Pea Soup", levelNumberSnapshot: 1)
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: [entry])
        try GameProgressPreferences.saveJourneySession(JourneySessionSnapshot(run: run), profileID: owner,
            sessionID: journey, defaults: aa.defaults)
        // Model an older client that already moved the wins and recorded the exact retired ID.
        try GameProgressPreferences(values: ["cleared/release/xmasLemmings1991": .completed([0, 1, 2])])
            .apply(defaults: aa.defaults, profileID: owner, sessionID: journey)
        await sa.syncNow()
        let files = try #require(server.files[identity.id])
        var legacy = try #require(try files.values.map { try CloudLibraryArchive.decode($0) }
            .first { $0.seats[journey] != nil })
        legacy.mergedSeats = [classic: journey]
        legacy.seats[classic] = nil
        server.files[identity.id] = ["legacy": try legacy.encoded()]
        await sb.syncNow(); await sa.syncNow(); await sb.syncNow()
        for (store, storage) in [(a, aa), (b, bb)] {
            #expect(store.libraryHotSeats.map(\.id) == [journey])
            let progress = GameProgressPreferences.capture(defaults: storage.defaults, profileID: owner,
                profileIDs: store.records.profiles.map(\.id), sessionID: journey)
            #expect(progress.values["cleared/release/xmasLemmings1991"] == .completed([0, 1, 2]))
            #expect(GameProgressPreferences.journeySession(profileID: owner, sessionID: journey, defaults: storage.defaults)?.run == run)
        }
        // The device that was playing the Classic session continues the Journey session.
        #expect(b.hotSeatID == journey)
        let uploaded = try CloudLibraryArchive.decode(try #require(server.files[identity.id]?.values.first))
        #expect(uploaded.mergedSeats == [classic: journey] && uploaded.seats[classic] == nil)
    }
    @Test func encryptionRejectsWrongLibraryKeyAndTamperedBytes() throws {
        let identity = CloudLibraryIdentity(), other = CloudLibraryIdentity()
        let archive = try CloudLibraryArchive().encoded(), sealed = try identity.seal(archive)
        #expect(try identity.open(sealed) == archive)
        #expect(throws: (any Error).self) { try other.open(sealed) }
        var corrupt = sealed; corrupt[corrupt.count / 2] ^= 1
        #expect(throws: (any Error).self) { try identity.open(corrupt) }
        #expect(!String(decoding: sealed, as: UTF8.self).contains("players"))
    }
    @Test func linkLookupDoesNotRevealTheKeyThatDecryptsLibraryCredentials() throws {
        let code = "ABCDEFGH2345"
        let data = try JSONEncoder().encode([CloudLibraryIdentity()])
        let encrypted = try AES.GCM.seal(data, using: AppleCloudLibraryTransport.linkKey(code))
        #expect(try AES.GCM.open(encrypted, using: AppleCloudLibraryTransport.linkKey(code)) == data)
        #expect(throws: (any Error).self) {
            try AES.GCM.open(encrypted, using: SymmetricKey(data: AppleCloudLibraryTransport.linkLookup(code)))
        }
    }
    @Test func malformedCloudArchiveNeverImportsOrOverwritesIt() async throws {
        let storage = try AppStorage.temporary(named: "bad-library")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil), server = LibraryServer(), identity = CloudLibraryIdentity()
        server.files[identity.id] = [UUID().uuidString: Data("{\"version\":999}".utf8)]
        let transport = LibraryTransport(server)
        let sync = CloudLibrarySync(store: store, storage: storage, transport: transport, identities: [identity])
        let before = store.records
        await sync.syncNow()
        if case .failed = sync.state {} else { Issue.record("Expected a preserved malformed archive") }
        #expect(transport.writes == 0 && store.records == before)
    }
    @Test func syncPasswordGivesEveryDeviceTheSameValidVault() throws {
        let first = try CloudLibraryIdentity(password: "  Uva and Erik  ")
        let second = try CloudLibraryIdentity(password: "Uva and Erik")
        #expect(first == second)
        try first.validate()
        #expect(try CloudLibraryIdentity(password: "uva and erik") != first)
        let opened = try second.open(first.seal(Data("progress".utf8)))
        #expect(opened == Data("progress".utf8))
        #expect(throws: SequelDataError.self) { try CloudLibraryIdentity(password: " ab ") }
        try CloudLibraryIdentity(password: "test99").validate()
    }
}
