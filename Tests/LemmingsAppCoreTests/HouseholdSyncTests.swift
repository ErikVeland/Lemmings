import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

@MainActor private final class HouseholdTransport: CloudLibraryTransport {
    var offline = false
    var requests = 0
    var uploads: [Data] = []
    var remote: Data?

    func discover(_ identities: [CloudLibraryIdentity]) async throws -> [CloudLibraryIdentity] {
        requests += 1
        if offline { throw URLError(.notConnectedToInternet) }
        return identities
    }
    func load(_ identity: CloudLibraryIdentity) async throws -> [Data] { remote.map { [$0] } ?? [] }
    func save(_ data: Data, identity: CloudLibraryIdentity, device: String) async throws {
        uploads.append(data)
        remote = data
    }
}

@MainActor private final class SyncClock {
    private var sleepers: [UUID: CheckedContinuation<Void, Error>] = [:]
    var waiting: Int { sleepers.count }

    func wait(_ nanoseconds: UInt64) async throws {
        if nanoseconds == 1_000_000_000 { return }
        #expect(nanoseconds == 30_000_000_000)
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in sleepers[id] = continuation }
        } onCancel: {
            Task { @MainActor in self.sleepers.removeValue(forKey: id)?.resume(throwing: CancellationError()) }
        }
    }

    func advance() {
        let current = sleepers.values
        sleepers.removeAll()
        for waiter in current { waiter.resume() }
    }
}

@MainActor struct HouseholdSyncTests {
    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while !condition(), ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        try #require(condition())
    }

    @Test func onePeriodicPassPerRootAndNoneAfterDisposal() async throws {
        let storage = try AppStorage.temporary(named: "periodic-owner")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let transport = HouseholdTransport(), identity = CloudLibraryIdentity(), clock = SyncClock()
        transport.offline = true
        for replacement in 0...3 {
            var owner: CloudLibrarySync? = CloudLibrarySync(store: store, storage: storage,
                transport: transport, identities: [identity])
            let released = { [weak owner] in owner == nil }
            owner?.start(wait: clock.wait)
            owner?.start(wait: clock.wait)
            try await waitFor { transport.requests == replacement * 2 + 1 && clock.waiting == 1 }
            clock.advance()
            try await waitFor { transport.requests == replacement * 2 + 2 && clock.waiting == 1 }
            if replacement.isMultiple(of: 2) { owner?.stop() }
            owner = nil
            try await waitFor { released() && clock.waiting == 0 }
            clock.advance()
            await Task.yield()
            #expect(transport.requests == replacement * 2 + 2)
        }
    }

    @Test func oneSnapshotKeepsMacAndMobileProgressInTheCorrectSession() throws {
        let storage = try AppStorage.temporary(named: "household-index")
        defer { storage.removeTemporaryFiles() }
        let profiles = ["default", ArcadeProfile.legacyID] + (0..<6).map { _ in UUID().uuidString }
        let seats = (0..<200).map { _ in UUID().uuidString }
        for (index, seat) in seats.enumerated() {
            storage.defaults.set([index], forKey: "mobile.completed.Lemmings.hotseat." + seat)
            storage.defaults.set([index + 1], forKey: "GameCenterProgress.cleared.hotseat." + seat + ".release/lemmings")
            storage.defaults.set(["fixture-\(index)"], forKey: "HotSeat." + seat + ".FanLevelsPassed")
        }
        for (index, profile) in profiles.enumerated() {
            let suffix = profile == "default" ? "" : "." + profile
            storage.defaults.set([index], forKey: "mobile.completed.solo" + suffix)
            storage.defaults.set(["solo-\(index)"], forKey: ArcadeStore.progressKey("FanLevelsPassed", profileID: profile))
        }
        let snapshot = GameProgressPreferences.CaptureSnapshot(defaults: storage.defaults, profileIDs: profiles)
        for profile in profiles {
            #expect(snapshot.capture(profileID: profile) == GameProgressPreferences.capture(
                defaults: storage.defaults, profileID: profile, profileIDs: profiles))
        }
        for (index, seat) in seats.enumerated() {
            let host = profiles[index % profiles.count]
            let original = GameProgressPreferences.capture(defaults: storage.defaults, profileID: host,
                profileIDs: profiles, sessionID: seat)
            storage.defaults.set([9999], forKey: "mobile.completed.Lemmings.hotseat." + seat)
            let captured = snapshot.capture(profileID: host, sessionID: seat)
            #expect(captured == original)
            #expect(captured.values["cleared/release/lemmings"] == .completed([index, index + 1]))
        }
    }

    @Test func fullHouseholdReopensAndTransfersAfterReconnect() async throws {
        let first = try AppStorage.temporary(named: "full-household-source")
        let second = try AppStorage.temporary(named: "full-household-destination")
        defer { first.removeTemporaryFiles(); second.removeTemporaryFiles() }
        let store = ArcadeStore(storage: first, bundledProofs: nil)
        let host = store.records.activeProfileID
        let guest = try #require(store.addProfile(initials: "PAL", portrait: 1, select: false))
        let seats = (0..<199).map { index in
            ArcadeStore.SavedHotSeat(id: UUID().uuidString, host: host, players: [host, guest.id],
                turn: guest.id, active: false, savedAt: Date(timeIntervalSinceReferenceDate: Double(index)),
                policy: .atFirstFail)
        }
        try store.importLibraryHotSeats(seats)
        #expect(store.resumeHotSeat(id: seats[0].id))
        #expect(store.startNewHotSeat())
        let last = try #require(store.hotSeatID)
        let all = Set(seats.map(\.id)).union([last])
        #expect(store.newSessionError != nil)
        #expect(!store.startNewHotSeat())
        #expect(store.hotSeatID == last)
        #expect(throws: (any Error).self) {
            try store.importLibraryHotSeats([.init(id: UUID().uuidString, host: host, players: [host, guest.id],
                                                    turn: host, active: false)])
        }
        #expect(Set(store.libraryHotSeats.map(\.id)) == all)
        try GameProgressPreferences(values: ["cleared/shared": .completed([13])])
            .apply(defaults: first.defaults, profileID: host, sessionID: seats[0].id)
        let transport = HouseholdTransport(), identity = CloudLibraryIdentity()
        let sync = CloudLibrarySync(store: store, storage: first, transport: transport, identities: [identity])
        defer { sync.stop() }
        transport.offline = true
        await sync.syncNow()
        #expect(sync.state == .offline)
        transport.offline = false
        await sync.syncNow()
        try #require(sync.state == .synced)
        let receiving = ArcadeStore(storage: second, bundledProofs: nil)
        let incoming = CloudLibrarySync(store: receiving, storage: second, transport: transport, identities: [identity])
        defer { incoming.stop() }
        await incoming.syncNow()
        try #require(incoming.state == .synced)
        let reopened = ArcadeStore(storage: second, bundledProofs: nil)
        #expect(Set(reopened.libraryHotSeats.map(\.id)) == all)
        #expect(reopened.resumeHotSeat(id: seats[0].id))
        #expect(reopened.playingProfile?.initials == "PAL" && reopened.turnPolicy == .atFirstFail)
        let exported = try JSONDecoder().decode([ArcadeStore.HotSeatProgress].self, from: reopened.exportHotSeatProgress())
        #expect(Set(exported.map(\.session.id)) == all)
        #expect(exported.first { $0.session.id == seats[0].id }?.progress.values["cleared/shared"] == .completed([13]))
    }

    @Test func exportContainsOnlyTheCurrentHostsSharedProgress() throws {
        let storage = try AppStorage.temporary(named: "hot-seat-export")
        defer { storage.removeTemporaryFiles() }
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let host = store.records.activeProfileID
        let guest = try #require(store.addProfile(initials: "PAL", portrait: 1, select: false))
        let included = UUID().uuidString, excluded = UUID().uuidString
        try store.importLibraryHotSeats([
            .init(id: included, host: host, players: [host, guest.id], turn: guest.id, active: false),
            .init(id: excluded, host: guest.id, players: [guest.id, host], turn: host, active: false)
        ])
        try GameProgressPreferences(values: ["cleared/solo": .completed([15])]).apply(defaults: storage.defaults, profileID: host)
        storage.defaults.set("secret", forKey: "private-library-key")
        let data = try store.exportHotSeatProgress { owner, id in
            #expect(owner == host && id == included)
            return .init(values: ["cleared/extra": .completed([1])])
        }
        let sessions = try JSONDecoder().decode([ArcadeStore.HotSeatProgress].self, from: data)
        #expect(sessions.map(\.session.id) == [included])
        #expect(sessions.first?.session.turn == guest.id)
        #expect(sessions.first?.progress.values == ["cleared/extra": .completed([1])])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("secret") && !text.contains("PAL") && !text.contains(excluded))
    }

    private func archive(seatCount: Int) throws -> CloudLibraryArchive {
        var archive = CloudLibraryArchive()
        let ids = (0..<3).map { _ in UUID().uuidString.lowercased() }
        let stamp = CloudLibraryArchive.Stamp(counter: 1, device: UUID().uuidString)
        for player in ids {
            archive.players[player] = .init(profile: .init(id: player, initials: "PAL"),
                records: try ArcadeRecords().cloudRecords(profileID: ArcadeProfile.legacyID), progress: .init(), stamp: stamp)
        }
        archive.primary = ids[0]
        for _ in 0..<seatCount {
            let id = UUID().uuidString
            archive.seats[id] = [.init(id: id, host: ids[0], players: ids, turn: ids[1],
                everyLevel: false, progress: .init(), stamp: stamp)]
        }
        return archive
    }

    @Test func aRosterForkCannotCreateSession201DuringCommit() async throws {
        let storage = try AppStorage.temporary(named: "session-fork-limit")
        defer { storage.removeTemporaryFiles() }
        var remote = try archive(seatCount: 200)
        let id = try #require(remote.seats.keys.first)
        var branch = try #require(remote.seats[id]?.first)
        branch.revision = UUID().uuidString
        branch.players.removeLast()
        remote.seats[id]?.append(branch)
        let server = HouseholdTransport()
        server.remote = try remote.encoded()
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        store.save()
        let initial = store.records
        let sync = CloudLibrarySync(store: store, storage: storage, transport: server, identities: [.init()])
        defer { sync.stop() }
        await sync.syncNow()
        #expect(sync.state == .failed(CloudLibraryArchive.seatLimitMessage))
        #expect(server.uploads.isEmpty && !sync.hasPendingImport)
        #expect(store.records == initial && store.libraryHotSeats.isEmpty)
        #expect(ArcadeStore(storage: storage, bundledProofs: nil).records == initial)
    }

    @Test func aOneByteOverflowStopsBeforeAnyLocalOrCloudCommit() async throws {
        let storage = try AppStorage.temporary(named: "cloud-byte-limit")
        defer { storage.removeTemporaryFiles() }
        var remote = try archive(seatCount: 1)
        let id = try #require(remote.seats.keys.first)
        var chunks = Dictionary(uniqueKeysWithValues: (0..<6).map { (String($0), Data(repeating: 0, count: 1_000_000)) })
        let time = Date(timeIntervalSinceReferenceDate: 100)
        remote.seats[id]?[0].progress.values["FanLevelsPassed"] = .fanLevels(["x"])
        func fill(_ count: Int) throws -> Data {
            chunks["tail"] = Data(repeating: 0, count: count)
            remote.seats[id]?[0].progress.values["LearningJourneySession"] = .journeySession(
                JourneySessionSnapshot(run: nil, l2Progress: chunks, updatedAt: time))
            return try remote.encoded()
        }
        let empty = try fill(0)
        let tail = (CloudLibraryArchive.maximumBytes - empty.count) / 4 * 3
        let padding = CloudLibraryArchive.maximumBytes - (try fill(tail)).count
        let level = String(repeating: "x", count: padding + 1)
        remote.seats[id]?[0].progress.values["FanLevelsPassed"] = .fanLevels([level])
        let nearLimit = try remote.encoded()
        #expect(nearLimit.count == CloudLibraryArchive.maximumBytes)
        #expect(remote.newSessionError(encodedBytes: nearLimit.count) != nil)
        #expect(remote.newSessionError(encodedBytes: nearLimit.count - 2_048) == nil)
        remote.seats[id]?[0].progress.values["FanLevelsPassed"] = .fanLevels([level + "x"])
        #expect(throws: CloudLibraryArchive.CapacityError.bytes) { _ = try remote.encoded() }
        let server = HouseholdTransport()
        server.remote = nearLimit
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        let initial = store.records
        let sync = CloudLibrarySync(store: store, storage: storage, transport: server, identities: [.init()])
        defer { sync.stop() }
        sync.captureExtra = { _, _ in .init(values: ["cleared/extra": .completed([13])]) }
        for safe in [false, true] {
            sync.canImport = { safe }
            await sync.syncNow()
            #expect(sync.state == .failed(CloudLibraryArchive.CapacityError.bytes.localizedDescription))
            #expect(server.uploads.isEmpty && !sync.hasPendingImport)
            #expect(store.records == initial && store.libraryHotSeats.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: storage.applicationSupport.appendingPathComponent("Cloud Library/local-state-v2.json").path))
        }
    }
}
