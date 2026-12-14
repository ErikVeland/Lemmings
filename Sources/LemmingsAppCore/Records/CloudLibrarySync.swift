import Foundation
import NxlvKit

/// One merge coordinator for every profile and all three campaign engines.
/// Provider failures never prevent local play or replace another device's save.
@MainActor public final class CloudLibrarySync {
    public enum State: Equatable { case idle, syncing, synced, pending, offline, paused, failed(String) }
    public private(set) var state: State = .idle
    public private(set) var lastSynced: Date?
    public var onChange: (@MainActor () -> Void)?
    public var onImported: (@MainActor (_ restoredPrimary: Bool) -> Void)?
    public var canImport: @MainActor () -> Bool = { true }
    public var captureExtra: @MainActor (String, String?) throws -> GameProgressPreferences = { _, _ in .init() }
    public var captureSeats: @MainActor () -> [ArcadeStore.SavedHotSeat] = { [] }
    public var importSeats: @MainActor ([ArcadeStore.SavedHotSeat]) throws -> Void = { _ in }
    private let store: ArcadeStore
    private let defaults: UserDefaults
    private let transport: any CloudLibraryTransport
    private let stateFile: URL
    private let enabledKey: String
    private let defaultEnabled: Bool
    private var identities: [CloudLibraryIdentity]
    private var saved = LocalState()
    private var running = false
    private var idleWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var task: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var requested = false
    private var stopped = false
    private var stateReadFailed = false
    private struct LocalState: Codable, Equatable, Sendable {
        var mapping: [String: String] = [:]
        var archive = CloudLibraryArchive()
        var seatRevisions: [String: String] = [:]
        var device = UUID().uuidString.lowercased()
    }
    public init(store: ArcadeStore, storage: AppStorage = .current(), transport: any CloudLibraryTransport,
                identities: [CloudLibraryIdentity] = []) {
        self.store = store; defaults = storage.defaults; self.transport = transport
        self.identities = identities
        defaultEnabled = !storage.isIntegrationTestBuild
        enabledKey = storage.isPreviewBuild ? "CloudLibrary.preview.enabled" : "CloudLibrary.enabled"
        stateFile = storage.applicationSupport.appendingPathComponent("\(storage.isPreviewBuild ? "Cloud Library Preview" : "Cloud Library")/local-state-v2.json")
        if let data = try? Data(contentsOf: stateFile) {
            do { saved = try JSONDecoder().decode(LocalState.self, from: data); try saved.archive.validate() }
            catch { stateReadFailed = true; state = .failed(L10n.text("Cloud sync state could not be read. Existing saves were kept.")) }
        }
    }
    /// Explicit retirement records from the validated cloud archive.
    public var retiredHotSeatTargets: [String: String] { stateReadFailed ? [:] : saved.archive.mergedSeats ?? [:] }

    public var status: String {
        switch state {
        case .idle: L10n.text("Cloud saves")
        case .syncing: L10n.text("Syncing")
        case .synced: L10n.text("Synced")
        case .pending: hasUnlinkedJourneys
            ? L10n.text("A saved journey needs its players restored.") : L10n.text("Saved on this device")
        case .offline: L10n.text("Offline")
        case .paused: L10n.text("Cloud saves paused")
        case .failed(let message): message
        }
    }
    public var enabled: Bool {
        get { defaults.object(forKey: enabledKey) as? Bool ?? defaultEnabled }
        set { defaults.set(newValue, forKey: enabledKey); if newValue { requestSync() } else { setState(.paused) } }
    }
    private func hasPlayerHistory(_ records: ArcadeRecords) -> Bool {
        !records.runs.isEmpty || !records.statistics.isEmpty || !records.trolley.starts.isEmpty
            || !records.trolley.attempts.isEmpty || !records.skippedLevels.isEmpty || !records.extraSkillUses.isEmpty
    }
    private func hasStarterAppearance(_ profile: ArcadeProfile) -> Bool {
        let starter = ArcadeRecords().activeProfile
        return profile.initials == starter.initials && profile.portrait == starter.portrait
    }
    private func restorationCandidate(in archive: CloudLibraryArchive) -> CloudLibraryArchive.Player? {
        let participants = Set(archive.seats.values.flatMap { $0.flatMap(\.players) })
        let ordered = [archive.primary].compactMap { $0 } + archive.players.keys.sorted()
        return ordered.lazy.compactMap { archive.players[$0] }.first { player in
            guard !saved.archive.deleted.contains(player.profile.id) else { return false }
            return !hasStarterAppearance(player.profile) || hasPlayerHistory(player.records) || player.progress.hasRecordedProgress
                || participants.contains(player.profile.id)
        }
    }
    /// A queue without its roster cannot be offered on another device.
    /// Do not report complete sync while that recoverable local save is omitted.
    private var hasUnlinkedJourneys: Bool {
        let known = Set((store.libraryHotSeats + captureSeats()).map(\.id))
        let prefix = "HotSeat.", suffix = ".LearningJourneySession"
        return defaults.dictionaryRepresentation().contains { key, value in
            guard key.hasPrefix(prefix), key.hasSuffix(suffix), let data = value as? Data,
                let snapshot = try? JSONDecoder().decode(JourneySessionSnapshot.self, from: data),
                snapshot.run != nil else { return false }
            let session = String(key.dropFirst(prefix.count).dropLast(suffix.count))
            return !known.contains(session)
        }
    }
    public var providerNames: String {
        guard let apple = transport as? AppleCloudLibraryTransport else { return "Cloud" }
        return ([apple.providers.sorted().joined(separator: " + ")] + Array(Set(apple.issues)).sorted())
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
    public func start() {
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" else { return }
        stopped = false
        // Sync is automatic in normal builds. Retire the old manual pause switch.
        if defaultEnabled && !enabled { enabled = true }
        requestSync(immediately: true)
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled else { break }
                self?.requestSync()
            }
        }
    }
    public func stop() {
        stopped = true; requested = false
        timer?.cancel(); timer = nil; task?.cancel(); task = nil
        resumeIdleWaiters()
    }
    public func requestSync(immediately: Bool = false) {
        guard !stopped else { return }
        requested = true
        guard task == nil, !running else { return }
        task = Task { [weak self] in
            if !immediately { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            guard let self, !Task.isCancelled else { return }
            // A save during import/upload gets another pass. An unchanged offline
            // provider waits for the periodic retry or next foreground activation.
            while self.requested && !Task.isCancelled {
                await self.waitUntilIdle()
                guard !Task.isCancelled else { break }
                self.requested = false; await self.syncNow()
                if self.state == .offline || { if case .failed = self.state { return true }; return false }() { break }
            }
            self.task = nil
        }
    }
    /// Finish an active pass, then capture again so exit-time saves are included.
    /// Platform callers bound the available exit/background time.
    public func syncForLifecycle() async {
        guard !stopped, enabled else { return }
        for _ in 0..<3 {
            await waitUntilIdle()
            guard !Task.isCancelled, !stopped else { return }
            requested = false
            await syncNow()
            guard requested, state != .offline else { return }
            if case .failed = state { return }
        }
    }
    private func persist(_ value: LocalState) async throws {
        // The periodic pass usually changes nothing. Skip the rewrite of the whole archive.
        guard value != saved || !FileManager.default.fileExists(atPath: stateFile.path) else { return }
        let file = stateFile
        try await Task.detached(priority: .utility) {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: file, options: .atomic)
        }.value
        saved = value
    }
    static let journeySplitRepairKey = "CloudLibrary.journeySplitRepair.v1"
    /// Older Mac builds started the Golden Path in a new session with the same host and
    /// players. Once per device, merge each such session without a journey into the one
    /// Journey session. Sessions started later with "Start new Hot Seat" stay separate.
    private func mergeJourneySplits(_ local: inout LocalState) throws {
        guard !defaults.bool(forKey: Self.journeySplitRepairKey) else { return }
        func hasJourney(_ id: String) -> Bool {
            guard let data = defaults.data(forKey: "HotSeat.\(id).LearningJourneySession"),
                  let snapshot = try? JSONDecoder().decode(JourneySessionSnapshot.self, from: data) else { return false }
            return snapshot.run != nil
        }
        var merged = local.archive.mergedSeats ?? [:]
        let profileIDs = store.records.profiles.map(\.id)
        let groups = Dictionary(grouping: store.libraryHotSeats.filter { merged[$0.id] == nil }) { [$0.host] + $0.players.sorted() }
        for group in groups.values where group.count > 1 {
            let journeys = group.filter { hasJourney($0.id) }
            guard journeys.count == 1, let target = journeys.first else { continue }
            var progress = GameProgressPreferences.capture(defaults: defaults, profileID: target.host,
                profileIDs: profileIDs, sessionID: target.id)
            try progress.merge(captureExtra(target.host, target.id))
            for seat in group where seat.id != target.id {
                var retired = GameProgressPreferences.capture(defaults: defaults, profileID: seat.host,
                    profileIDs: profileIDs, sessionID: seat.id)
                try retired.merge(captureExtra(seat.host, seat.id))
                // The retired session has no journey. Its empty snapshot must not replace the run.
                retired.values["LearningJourneySession"] = nil
                try progress.merge(retired)
                merged[seat.id] = target.id
            }
            try progress.apply(defaults: defaults, profileID: target.host, sessionID: target.id)
        }
        if !merged.isEmpty {
            local.archive.mergedSeats = merged
            local.archive.seats = local.archive.seats.filter { merged[$0.key] == nil }
            try store.retireLibraryHotSeats(merged)
        }
        defaults.set(true, forKey: Self.journeySplitRepairKey)
    }
    private func capture(_ base: LocalState) throws -> LocalState {
        var local = base
        let next = CloudLibraryArchive.Stamp(counter: base.archive.counter + 1, device: base.device)
        let localIDs = Set(store.records.profiles.map(\.id))
        for (id, global) in local.mapping where !localIDs.contains(id) {
            local.archive.deleted.formUnion(local.archive.players[global]?.sourceProfileIDs ?? [])
            local.archive.deleted.insert(global); local.archive.players[global] = nil
        }
        for profile in store.records.profiles {
            // UUID player identities survive copied saves and new testing builds.
            // Legacy placeholders are installation-local, so they still need a mapping.
            let global = local.mapping[profile.id] ?? UUID(uuidString: profile.id)?.uuidString.lowercased()
                ?? UUID().uuidString.lowercased()
            local.mapping[profile.id] = global
            guard !local.archive.deleted.contains(global) else { continue }
            var progress = GameProgressPreferences.capture(defaults: defaults, profileID: profile.id, profileIDs: Array(localIDs))
            try progress.merge(captureExtra(profile.id, nil))
            let metadata = ArcadeProfile(id: global, initials: profile.initials, portrait: profile.portrait)
            let previous = local.archive.players[global]
            var player = CloudLibraryArchive.Player(profile: metadata, records: try store.records.cloudRecords(profileID: profile.id),
                progress: progress, stamp: previous?.profile == metadata ? previous!.stamp : next)
            var sources = previous?.sourceProfileIDs ?? []
            if let id = UUID(uuidString: profile.id)?.uuidString.lowercased() { sources.insert(id) }
            player.sourceProfileIDs = sources.isEmpty ? nil : sources
            if let previous {
                try player.records.mergeCloudRecords(previous.records, profileID: ArcadeRecords.cloudProfileID)
                player.records = try player.records.cloudRecords(profileID: ArcadeRecords.cloudProfileID)
                try player.progress.merge(previous.progress)
            }
            local.archive.players[global] = player
        }
        let seats = store.libraryHotSeats + captureSeats()
        for seat in seats where local.archive.mergedSeats?[seat.id] == nil {
            guard let host = local.mapping[seat.host], seat.players.allSatisfy({ local.mapping[$0] != nil }) else { continue }
            var progress = GameProgressPreferences.capture(defaults: defaults, profileID: seat.host, profileIDs: Array(localIDs), sessionID: seat.id)
            try progress.merge(captureExtra(seat.host, seat.id))
            var value = CloudLibraryArchive.Seat(id: seat.id, host: host, players: seat.players.compactMap { local.mapping[$0] },
                turn: local.mapping[seat.turn ?? seat.host] ?? host, everyLevel: seat.policy != .atFirstFail,
                progress: progress, stamp: next, savedAt: seat.savedAt ?? Date())
            let branches = local.archive.seats[seat.id] ?? []
            if let previous = branches.first(where: { $0.revision == local.seatRevisions[seat.id] }) ?? branches.first, previous.sameState(as: value) {
                value = previous
            } else if let previous = branches.first(where: { $0.revision == local.seatRevisions[seat.id] }) {
                value.ancestors = previous.ancestors.union([previous.revision])
            }
            local.seatRevisions[seat.id] = value.revision
            // Preserve any unrelated offline branch until it is imported under a
            // stable separate session ID. Never combine its carry-over population.
            local.archive.seats[seat.id] = branches.filter { $0.revision != value.revision && !value.ancestors.contains($0.revision) } + [value]
        }
        local.archive.seats = local.archive.seats.filter { $0.value.allSatisfy { seat in seat.players.allSatisfy { local.archive.players[$0] != nil } } }
        if local.archive.primary == nil || local.archive.players[local.archive.primary!] == nil {
            local.archive.primary = local.mapping[store.records.mainProfileID].flatMap { local.archive.players[$0] == nil ? nil : $0 }
                ?? local.archive.players.keys.sorted().first
        }
        try local.archive.validate(); return local
    }
    public func syncNow() async {
        guard !stopped, !Task.isCancelled else { return }
        guard enabled else { setState(.paused); return }
        if let apple = transport as? AppleCloudLibraryTransport, !apple.available { setState(.offline); return }
        guard !running else { requested = true; return }
        guard !stateReadFailed else { return }
        running = true; defer { finishOperation() }
        setState(.syncing)
        do {
            if identities.isEmpty, let apple = transport as? AppleCloudLibraryTransport {
                let keys = try await apple.credentials()
                try checkSyncCancellation()
                identities = try AppleCloudLibraryTransport.mergeIdentities(identities, keys)
            }
            let discovered = try await transport.discover(identities)
            try checkSyncCancellation()
            identities = try AppleCloudLibraryTransport.mergeIdentities(identities, discovered)
            if !testerSyncEnabled, identities.contains(try await Self.testerIdentity.value) {
                defaults.set(true, forKey: "CloudLibrary.testerSync.enabled")
            }
            if let apple = transport as? AppleCloudLibraryTransport {
                let keys = try await apple.storeCredentials(identities)
                try checkSyncCancellation()
                identities = try AppleCloudLibraryTransport.mergeIdentities(identities, keys)
            }
            let revision = store.progressRevision
            let uploadIdentities = identities
            var remote = CloudLibraryArchive()
            var writable: [CloudLibraryIdentity] = []
            for identity in identities {
                do {
                    let versions = try await transport.load(identity)
                    try checkSyncCancellation()
                    let previous = remote
                    remote = try await Task.detached(priority: .utility) {
                        var combined = previous
                        for data in versions { try combined.merge(CloudLibraryArchive.decode(data)) }
                        return combined
                    }.value
                    writable.append(identity)
                } catch {
                    try checkSyncCancellation()
                    // Corrupt, unknown or unauthorized saves remain untouched.
                    if error is DecodingError || error is SequelDataError { throw error }
                }
            }
            guard !writable.isEmpty else { setState(.offline); return }
            try checkSyncCancellation()
            guard enabled, revision == store.progressRevision else { requested = enabled; setState(enabled ? .pending : .paused); return }
            var base = saved
            // Recover a copied player's identity before assigning a new one. A
            // matching name is not evidence: only a portable ID or an immutable
            // saved result identifies the same player across installations.
            for profile in store.records.profiles where base.mapping[profile.id] == nil {
                let portable = UUID(uuidString: profile.id)?.uuidString.lowercased()
                if let portable, remote.players[portable] != nil || remote.deleted.contains(portable) {
                    base.mapping[profile.id] = portable
                    continue
                }
                if let portable {
                    let sources = remote.players.filter { $0.value.sourceProfileIDs?.contains(portable) == true }
                    if sources.count == 1 { base.mapping[profile.id] = sources.first!.key; continue }
                }
                let records = try store.records.cloudRecords(profileID: profile.id)
                let results = Set(records.runs.map(\.id))
                let matches = remote.players.filter { !results.isDisjoint(with: Set($0.value.records.runs.map(\.id))) }
                if matches.count == 1 { base.mapping[profile.id] = matches.first!.key }
            }
            // A fresh installation adopts the existing primary player. Existing
            // local progress gets its own identity and is never matched by initials.
            var restoredPrimary: CloudLibraryArchive.Player?
            var shouldCaptureLocal = true
            let records = store.records
            if base.mapping.isEmpty, records.profiles.count == 1, !hasPlayerHistory(records),
                store.libraryHotSeats.isEmpty, captureSeats().isEmpty {
                let profile = records.activeProfile
                let localProgress = GameProgressPreferences.capture(defaults: defaults, profileID: profile.id, profileIDs: [profile.id])
                let extra = try captureExtra(profile.id, nil)
                if !localProgress.hasRecordedProgress && !extra.hasRecordedProgress {
                    if let player = restorationCandidate(in: remote) {
                        base.mapping[profile.id] = player.profile.id
                        base.archive.players[player.profile.id] = player
                        restoredPrimary = player
                    } else if UUID(uuidString: profile.id) == nil, hasStarterAppearance(profile) {
                        // Keep older empty cloud profiles available without selecting one on this device.
                        if !remote.players.isEmpty { setState(.pending); return }
                        // A provider can report an empty library before iCloud discovers the existing one.
                        // Keep the untouched starter player unassigned until there is something to save.
                        shouldCaptureLocal = false
                    }
                }
            }
            if canImport() { try mergeJourneySplits(&base) }
            var local = shouldCaptureLocal ? try capture(base) : base
            // A copied Hot Seat can have its progress and roster but no local
            // revision file. Reuse an identical revision instead of creating a fork.
            for (id, branches) in local.archive.seats where saved.seatRevisions[id] == nil {
                if let value = branches.last, let existing = remote.seats[id]?.filter({ $0.sameState(as: value) })
                    .sorted(by: { $0.revision < $1.revision }).first {
                    local.archive.seats[id] = branches.filter { $0.revision != value.revision } + [existing]
                    local.seatRevisions[id] = existing.revision
                }
            }
            // Capture must not stamp a fresh placeholder over remote metadata.
            if let restoredPrimary {
                local.archive.players[restoredPrimary.profile.id]?.profile = restoredPrimary.profile
                local.archive.players[restoredPrimary.profile.id]?.stamp = restoredPrimary.stamp
            }
            let captured = local
            let incomingRemote = remote
            let merged = try await Task.detached(priority: .utility) {
                var archive = captured.archive; try archive.merge(incomingRemote); return archive
            }.value
            try checkSyncCancellation()
            guard enabled, revision == store.progressRevision else { requested = enabled; setState(enabled ? .pending : .paused); return }
            local.archive = merged
            let safe = canImport()
            // Keep first-player setup eligible for restoration until the import commits.
            if restoredPrimary != nil, !safe { setState(.pending); return }
            var uploadRevision = revision
            if safe {
                let changed = try apply(&local)
                uploadRevision = store.progressRevision
                // Notify while the import and its UI refresh are still one main-actor turn.
                if changed || restoredPrimary != nil { onImported?(restoredPrimary != nil) }
                try await persist(local)
            } else {
                // Retain identity mappings and lineage, but keep unimported remote
                // players out of the deletion detector until a safe-menu pass.
                try await persist(captured)
            }
            let payload = try await Task.detached(priority: .utility) { try merged.encoded() }.value
            try checkSyncCancellation()
            var uploaded = 0
            for identity in writable {
                guard enabled else { setState(.paused); return }
                do {
                    try checkSyncCancellation()
                    try await transport.save(payload, identity: identity, device: saved.device)
                    try checkSyncCancellation()
                    uploaded += 1
                } catch {
                    try checkSyncCancellation()
                    // Retry from local state on activation or the periodic pass.
                }
            }
            guard uploaded > 0 else { setState(.offline); return }
            guard enabled else { setState(.paused); return }
            let changedDuringUpload = uploadRevision != store.progressRevision || uploadIdentities != identities
            if changedDuringUpload { requested = true }
            let partial = (transport as? AppleCloudLibraryTransport)?.issues.isEmpty == false
            let complete = safe && !partial && uploaded == identities.count && !changedDuringUpload
                && !hasUnlinkedJourneys
            if complete { lastSynced = Date() }
            setState(complete ? .synced : .pending)
        } catch {
            if error is CancellationError { setState(enabled ? .pending : .paused) }
            else if error is SequelDataError || error is DecodingError { setState(.failed(error.localizedDescription)) }
            else { setState(.offline) }
        }
    }
    private func apply(_ local: inout LocalState) throws -> Bool {
        let previousRecords = store.records
        let beforeDefaults = defaults.dictionaryRepresentation() as NSDictionary
        var incoming: [(ArcadeProfile, ArcadeRecords)] = []
        for (global, player) in local.archive.players.sorted(by: { $0.key < $1.key }) {
            let id = local.mapping.first(where: { $0.value == global })?.key ?? global
            local.mapping[id] = global
            incoming.append((.init(id: id, initials: player.profile.initials, portrait: player.profile.portrait), player.records))
        }
        let deleted = Set(local.mapping.filter { local.archive.deleted.contains($0.value) }.map(\.key))
        _ = try store.mergeLibraryPlayers(incoming, deleted: deleted)
        for (id, global) in local.mapping where local.archive.players[global] != nil {
            try local.archive.players[global]!.progress.apply(defaults: defaults, profileID: id)
        }
        var seats: [ArcadeStore.SavedHotSeat] = []
        for (id, original) in local.archive.seats {
            var branches = original
            // Offline revisions of one roster are one session. Only a changed roster keeps a separate branch.
            if branches.count > 1, Set(branches.map { [$0.host] + $0.players.sorted() }).count == 1 {
                branches = [try CloudLibraryArchive.Seat.merging(branches)]
                local.archive.seats[id] = branches
            }
            let localRevision = local.seatRevisions[id]
            let chosen = branches.first(where: { branch in
                branch.revision == localRevision || localRevision.map { branch.ancestors.contains($0) } == true
            })
                ?? branches.sorted { $0.stamp > $1.stamp }.first!
            for branch in branches {
                let destination = branch.revision == chosen.revision ? id : branch.branchID
                if destination != id, local.archive.seats[destination] != nil { continue }
                let reverse = Dictionary(local.mapping.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
                guard let host = reverse[branch.host], let turn = reverse[branch.turn] else { throw SequelDataError.invalid(L10n.text("The shared campaign players are missing.")) }
                try branch.progress.apply(defaults: defaults, profileID: host, sessionID: destination)
                seats.append(.init(id: destination, host: host, players: branch.players.compactMap { reverse[$0] }, turn: turn,
                    active: false, savedAt: branch.savedAt, policy: branch.everyLevel ? .everyLevel : .atFirstFail))
                local.seatRevisions[destination] = branch.revision
                if destination != id {
                    var fork = branch; fork.id = destination
                    local.archive.seats[destination] = [fork]
                }
            }
        }
        try store.retireLibraryHotSeats(local.archive.mergedSeats ?? [:])
        try store.importLibraryHotSeats(seats); try importSeats(seats)
        return previousRecords != store.records || !(beforeDefaults.isEqual(to: defaults.dictionaryRepresentation()))
    }
    public func makeLink() async throws -> String {
        await waitUntilIdle()
        try checkSyncCancellation()
        await syncNow()
        guard enabled, state == .synced || state == .pending, let apple = transport as? AppleCloudLibraryTransport,
            apple.providers.contains("Cloud"), !apple.issues.contains(where: { $0.hasPrefix("Cloud") }) else { throw SequelDataError.invalid(L10n.text("Connect to the internet to link a device.")) }
        guard !testerSyncEnabled else { throw SequelDataError.invalid(L10n.text("Private device linking is unavailable for this library.")) }
        return try await apple.makeLink(identities)
    }
    public func join(_ code: String) async throws {
        guard canImport(), let apple = transport as? AppleCloudLibraryTransport else { throw SequelDataError.invalid(L10n.text("Return to the library before linking devices.")) }
        guard !testerSyncEnabled else { throw SequelDataError.invalid(L10n.text("Private device linking is unavailable for this library.")) }
        var combined = identities.isEmpty ? try await apple.credentials() : identities
        guard !combined.contains(try await Self.testerIdentity.value) else {
            throw SequelDataError.invalid(L10n.text("Private device linking is unavailable for this library."))
        }
        let linked = try await apple.redeemLink(code)
        guard !linked.contains(try await Self.testerIdentity.value) else {
            throw SequelDataError.invalid(L10n.text("This code belongs to the shared tester library."))
        }
        for identity in linked where !combined.contains(where: { $0.id == identity.id }) { combined.append(identity) }
        let stored = try await apple.storeCredentials(combined)
        identities = try AppleCloudLibraryTransport.mergeIdentities(identities, stored)
        requestSync()
    }
    public static let testerPassword = "test99"
    private static let testerIdentity = Task.detached(priority: .utility) {
        try CloudLibraryIdentity(password: "test99")
    }
    public var testerSyncEnabled: Bool { defaults.bool(forKey: "CloudLibrary.testerSync.enabled") }
    /// The test link covers the whole library, independent of the selected player or session.
    public func enableTesterSync() async throws {
        try await joinPassword(Self.testerPassword)
        defaults.set(true, forKey: "CloudLibrary.testerSync.enabled")
        onChange?()
    }
    /// Store the shared library identity once. Uploads and offline retries use the
    /// normal background coordinator; password setup never waits for the network.
    public func joinPassword(_ password: String) async throws {
        guard let apple = transport as? AppleCloudLibraryTransport else {
            throw SequelDataError.invalid(L10n.text("Cloud sync is unavailable in this build."))
        }
        let shared = try await Task.detached(priority: .userInitiated) { try CloudLibraryIdentity(password: password) }.value
        let keys = try await apple.storeCredentials(try AppleCloudLibraryTransport.mergeIdentities(identities, [shared]))
        identities = try AppleCloudLibraryTransport.mergeIdentities(identities, keys)
        if shared == (try await Self.testerIdentity.value) {
            defaults.set(true, forKey: "CloudLibrary.testerSync.enabled")
        }
        enabled = true
        requestSync(immediately: true)
    }
    private func checkSyncCancellation() throws {
        try Task.checkCancellation()
        if stopped { throw CancellationError() }
    }
    private func waitUntilIdle() async {
        while running && !stopped && !Task.isCancelled {
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled || stopped { continuation.resume() }
                    else { idleWaiters[id] = continuation }
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.idleWaiters.removeValue(forKey: id)?.resume()
                }
            }
        }
    }
    private func resumeIdleWaiters() {
        let waiters = idleWaiters.values
        idleWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
    private func finishOperation() {
        running = false
        resumeIdleWaiters()
        if requested && task == nil { requestSync() }
    }
    /// A portable private key restores an account-free library after losing a device.
    public func recoveryData() async throws -> Data {
        let keys = identities.isEmpty ? try await (transport as? AppleCloudLibraryTransport)?.credentials() ?? [] : identities
        guard !keys.isEmpty else { throw SequelDataError.invalid(L10n.text("Sync this library before saving its recovery key.")) }
        return try JSONEncoder().encode(keys)
    }
    public func restoreRecoveryData(_ data: Data) async throws {
        guard canImport(), let apple = transport as? AppleCloudLibraryTransport, data.count <= 16384 else {
            throw SequelDataError.invalid(L10n.text("Return to the library to restore a recovery key."))
        }
        let keys = try JSONDecoder().decode([CloudLibraryIdentity].self, from: data)
        guard !keys.isEmpty else { throw SequelDataError.invalid(L10n.text("The recovery key is empty.")) }
        var combined = identities.isEmpty ? try await apple.credentials() : identities
        for key in keys {
            try key.validate()
            if let existing = combined.first(where: { $0.id == key.id }) {
                guard existing == key else { throw SequelDataError.invalid(L10n.text("The recovery keys conflict.")) }
            } else { combined.append(key) }
        }
        let stored = try await apple.storeCredentials(combined)
        identities = try AppleCloudLibraryTransport.mergeIdentities(identities, stored)
        requestSync()
    }
    private func setState(_ value: State) { state = value; onChange?() }
}
