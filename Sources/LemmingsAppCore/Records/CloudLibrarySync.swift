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
    private var wait: @MainActor @Sendable (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    private var generation: UInt64 = 0
    private var requested = false
    private var stopped = false
    private var stateReadFailed = false
    private var pendingImport: PendingImport?
    private var appliedRevision: UInt64?
    private var journalFile: URL { stateFile.deletingLastPathComponent().appendingPathComponent("pending-import-v1.json") }
    public var hasPendingImport: Bool { stateReadFailed || pendingImport != nil }
    private struct PendingImport: Codable, Sendable {
        var local: LocalState
        var restoredPrimary: Bool
        // Compare identities of local writes. Device clocks can disagree.
        var before: [String: Handover]? = nil
    }
    private struct Handover: Codable, Sendable {
        struct Queue: Codable, Equatable, Sendable {
            let id: UUID?
            let index: Int?
            let updated: Date
        }
        let savedAt: Date?
        let queue: Queue?

        init(savedAt: Date?, progress: GameProgressPreferences) {
            self.savedAt = savedAt
            if case let .journeySession(snapshot) = progress.values["LearningJourneySession"] {
                queue = .init(id: snapshot.run?.id, index: snapshot.run?.currentIndex, updated: snapshot.updatedAt)
            } else { queue = nil }
        }
    }
    private struct LocalState: Codable, Equatable, Sendable {
        var mapping: [String: String] = [:]
        var archive = CloudLibraryArchive()
        var seatRevisions: [String: String] = [:]
        var device = UUID().uuidString.lowercased()

        // A conflict can turn one cloud ID into two local sessions. Resolve it
        // before the first write so the count and byte limits include both.
        mutating func resolveSeats() throws -> [CloudLibraryArchive.Seat] {
            var result: [CloudLibraryArchive.Seat] = []
            for (id, original) in archive.seats {
                var branches = original
                if branches.count > 1, Set(branches.map { [$0.host] + $0.players.sorted() }).count == 1 {
                    branches = [try CloudLibraryArchive.Seat.merging(branches)]
                    archive.seats[id] = branches
                }
                let localRevision = seatRevisions[id]
                let chosen = branches.first(where: { branch in
                    branch.revision == localRevision || localRevision.map { branch.ancestors.contains($0) } == true
                }) ?? branches.sorted { $0.stamp > $1.stamp }.first!
                for var branch in branches {
                    if branch.revision != chosen.revision {
                        let destination = branch.branchID
                        guard archive.seats[destination] == nil else { continue }
                        branch.id = destination
                        archive.seats[destination] = [branch]
                    }
                    seatRevisions[branch.id] = branch.revision
                    result.append(branch)
                }
            }
            return result
        }
    }
    public init(store: ArcadeStore, storage: AppStorage = .current(), transport: any CloudLibraryTransport,
                identities: [CloudLibraryIdentity] = []) {
        self.store = store; defaults = storage.defaults; self.transport = transport
        self.identities = identities
        defaultEnabled = !storage.isIntegrationTestBuild
        enabledKey = storage.isPreviewBuild ? "CloudLibrary.preview.enabled" : "CloudLibrary.enabled"
        stateFile = storage.applicationSupport.appendingPathComponent("\(storage.isPreviewBuild ? "Cloud Library Preview" : "Cloud Library")/local-state-v2.json")
        func read<T: Decodable>(_ type: T.Type, at url: URL) throws -> T? {
            do { return try JSONDecoder().decode(type, from: Data(contentsOf: url)) }
            catch CocoaError.fileReadNoSuchFile { return nil }
        }
        do {
            if let value = try read(LocalState.self, at: stateFile) {
                try value.archive.validate()
                saved = value
            }
            pendingImport = try read(PendingImport.self, at: journalFile)
            try pendingImport?.local.archive.validate()
            if pendingImport != nil { state = .pending }
        } catch {
            stateReadFailed = true
            state = .failed(L10n.text("Cloud sync state could not be read. Existing saves were kept."))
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
    private var currentSeats: [ArcadeStore.SavedHotSeat] {
        // A mobile session can also have a previous import in Mac preferences.
        let mobile = captureSeats()
        let ids = Set(mobile.map(\.id))
        return store.libraryHotSeats.filter { !ids.contains($0.id) } + mobile
    }
    private var hasUnlinkedJourneys: Bool {
        let rosters = Dictionary(grouping: currentSeats, by: \.id)
        let existing = Set(store.records.profiles.map(\.id))
        let prefix = "HotSeat.", suffix = ".LearningJourneySession"
        return defaults.dictionaryRepresentation().contains { key, value in
            guard key.hasPrefix(prefix), key.hasSuffix(suffix), let data = value as? Data,
                let snapshot = try? JSONDecoder().decode(JourneySessionSnapshot.self, from: data),
                snapshot.run != nil else { return false }
            let session = String(key.dropFirst(prefix.count).dropLast(suffix.count))
            // An archived roster may still name a deleted guest. Require the
            // exported revision to carry the live queue and a usable handover.
            guard let branches = saved.archive.seats[session], let seats = rosters[session] else { return true }
            return !seats.contains { seat in
                guard seat.players.allSatisfy(existing.contains),
                      let host = saved.mapping[seat.host], let turn = saved.mapping[seat.turn ?? seat.host] else { return false }
                let players = seat.players.compactMap { saved.mapping[$0] }
                return players.count == seat.players.count && branches.contains { branch in
                    branch.host == host && branch.players == players && branch.turn == turn
                        && branch.everyLevel == (seat.policy != .atFirstFail)
                        && branch.progress.values["LearningJourneySession"] == .journeySession(snapshot)
                }
            }
        }
    }
    public var providerNames: String {
        guard let apple = transport as? AppleCloudLibraryTransport else { return "Cloud" }
        return ([apple.providers.sorted().joined(separator: " + ")] + Array(Set(apple.issues)).sorted())
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
    public func start() {
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" else { return }
        start(wait: { try await Task.sleep(nanoseconds: $0) })
    }
    func start(wait: @escaping @MainActor @Sendable (UInt64) async throws -> Void) {
        guard timer == nil else { return }
        self.wait = wait
        stopped = false
        // Sync is automatic in normal builds. Retire the old manual pause switch.
        if defaultEnabled && !enabled { enabled = true }
        requestSync(immediately: true)
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await wait(30_000_000_000) } catch { return }
                guard !Task.isCancelled, let self else { return }
                self.requestSync()
            }
        }
    }
    deinit {
        timer?.cancel()
        task?.cancel()
    }
    public func stop() {
        generation &+= 1
        stopped = true; requested = false
        timer?.cancel(); timer = nil; task?.cancel(); task = nil
        resumeIdleWaiters()
    }
    public func requestSync(immediately: Bool = false) {
        guard !stopped else { return }
        requested = true
        guard task == nil, !running else { return }
        task = Task { [weak self, wait, generation] in
            if !immediately { try? await wait(1_000_000_000) }
            guard let self, !Task.isCancelled else { return }
            // A save during import/upload gets another pass. An unchanged offline
            // provider waits for the periodic retry or next foreground activation.
            while self.requested && !Task.isCancelled {
                await self.waitUntilIdle()
                guard !Task.isCancelled else { break }
                self.requested = false; await self.syncNow()
                if self.state == .offline || { if case .failed = self.state { return true }; return false }() { break }
            }
            // A cancelled upload can return after the owner has restarted sync.
            if self.generation == generation { self.task = nil }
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
    // Keep the last committed identity map until all local stores accept this
    // revision. Replaying an import uses the original IDs, even without a network.
    private func stageImport(_ candidate: PendingImport, revision: UInt64) async throws -> Bool {
        let file = journalFile
        let temporary = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try await Task.detached(priority: .utility) {
            _ = try candidate.local.archive.encoded()
            if candidate.local.archive.seats.values.contains(where: { $0.count > 1 }) {
                var projected = candidate.local
                _ = try projected.resolveSeats()
                _ = try projected.archive.encoded()
            }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(candidate).write(to: temporary)
        }.value
        try checkSyncCancellation()
        guard enabled, revision == store.progressRevision, canImport() else {
            requested = enabled && revision != store.progressRevision
            setState(enabled ? .pending : .paused)
            return false
        }
        try FileManager.default.moveItem(at: temporary, to: file)
        pendingImport = candidate
        return true
    }
    private func reconcileRetry(_ local: inout LocalState, seats: inout [CloudLibraryArchive.Seat],
                                before: [String: Handover]) throws {
        let current = Dictionary(grouping: currentSeats, by: \.id)
        let snapshot = GameProgressPreferences.CaptureSnapshot(defaults: defaults, profileIDs: store.records.profiles.map(\.id))
        let stamp = CloudLibraryArchive.Stamp(counter: local.archive.counter + 1, device: local.device)
        let key = "LearningJourneySession"
        for index in seats.indices {
            let original = seats[index]
            guard let seat = current[original.id]?.first else { continue }
            let staged = Handover(savedAt: original.savedAt, progress: original.progress)
            let previous = before[seat.id]
            var progress = snapshot.capture(profileID: seat.host, sessionID: seat.id)
            let extra = try captureExtra(seat.host, seat.id)
            try progress.merge(extra)
            // A partial mobile write can leave the old queue in one of the two stores.
            // A third queue was saved after the journal, even if its clock is behind.
            let newer = [extra, snapshot.capture(profileID: seat.host, sessionID: seat.id)].first { value in
                let queue = Handover(savedAt: nil, progress: value).queue
                return queue != nil && queue != staged.queue && queue != previous?.queue
            }
            let moved = seat.savedAt != nil && seat.savedAt != staged.savedAt && seat.savedAt != previous?.savedAt
            var merged = original.progress
            progress.values[key] = nil
            try merged.merge(progress)
            if let newer { merged.values[key] = newer.values[key] }
            guard moved || newer != nil || merged != original.progress else { continue }
            var branch = original
            if moved || newer != nil {
                let players = seat.players.map { local.mapping[$0] ?? $0 }
                let turn = seat.turn ?? seat.host
                guard original.host == (local.mapping[seat.host] ?? seat.host), players == original.players,
                      players.contains(local.mapping[turn] ?? turn) else {
                    throw SequelDataError.invalid(L10n.text("The shared campaign players are missing."))
                }
                branch.turn = local.mapping[turn] ?? turn
                branch.everyLevel = seat.policy != .atFirstFail
                branch.savedAt = seat.savedAt ?? original.savedAt
            }
            branch.progress = merged
            guard !original.sameState(as: branch) else { continue }
            branch.ancestors.insert(original.revision)
            branch.revision = UUID().uuidString.lowercased()
            branch.stamp = stamp
            local.archive.seats[seat.id] = [branch]
            local.seatRevisions[seat.id] = branch.revision
            seats[index] = branch
        }
    }
    private func finishImport(_ candidate: PendingImport, recovering: Bool) async throws -> (LocalState, UInt64) {
        var local = candidate.local
        var seats = try local.resolveSeats()
        // Check journals from older builds before replaying them.
        if recovering {
            if let before = candidate.before { try reconcileRetry(&local, seats: &seats, before: before) }
            _ = try local.archive.encoded()
            if local != candidate.local {
                var updated = candidate
                updated.local = local
                try JSONEncoder().encode(updated).write(to: journalFile, options: .atomic)
                pendingImport = updated
            }
        }
        let changed = try apply(&local, resolvedSeats: seats)
        let revision = store.progressRevision
        try checkSyncCancellation()
        try await persist(local)
        defaults.set(true, forKey: Self.journeySplitRepairKey)
        try FileManager.default.removeItem(at: journalFile)
        pendingImport = nil
        appliedRevision = revision
        if changed || recovering || candidate.restoredPrimary { onImported?(candidate.restoredPrimary) }
        return (local, revision)
    }
    static let journeySplitRepairKey = "CloudLibrary.journeySplitRepair.v1"
    /// Older Mac builds started the Golden Path in a new session with the same host and
    /// players. Once per device, merge each such session without a journey into the one
    /// Journey session. Sessions started later with "Start new Hot Seat" stay separate.
    private func mergeJourneySplits(_ local: inout LocalState, snapshot: GameProgressPreferences.CaptureSnapshot) throws -> [String: GameProgressPreferences] {
        guard !defaults.bool(forKey: Self.journeySplitRepairKey) else { return [:] }
        var repaired: [String: GameProgressPreferences] = [:]
        func hasJourney(_ id: String) -> Bool {
            guard let data = defaults.data(forKey: "HotSeat.\(id).LearningJourneySession"),
                  let snapshot = try? JSONDecoder().decode(JourneySessionSnapshot.self, from: data) else { return false }
            return snapshot.run != nil
        }
        var merged = local.archive.mergedSeats ?? [:]
        let groups = Dictionary(grouping: store.libraryHotSeats.filter { merged[$0.id] == nil }) { [$0.host] + $0.players.sorted() }
        for group in groups.values where group.count > 1 {
            let journeys = group.filter { hasJourney($0.id) }
            guard journeys.count == 1, let target = journeys.first else { continue }
            var progress = snapshot.capture(profileID: target.host, sessionID: target.id)
            try progress.merge(captureExtra(target.host, target.id))
            for seat in group where seat.id != target.id {
                var retired = snapshot.capture(profileID: seat.host, sessionID: seat.id)
                try retired.merge(captureExtra(seat.host, seat.id))
                // The retired session has no journey. Its empty snapshot must not replace the run.
                retired.values["LearningJourneySession"] = nil
                try progress.merge(retired)
                merged[seat.id] = target.id
            }
            // Defer the write and retirement until the import journal is durable.
            repaired[target.id] = progress
        }
        if !merged.isEmpty {
            local.archive.mergedSeats = merged
            local.archive.seats = local.archive.seats.filter { merged[$0.key] == nil }
        }
        return repaired
    }
    private func capture(_ base: LocalState, snapshot: GameProgressPreferences.CaptureSnapshot,
                         repaired: [String: GameProgressPreferences]) throws -> LocalState {
        var local = base
        let next = CloudLibraryArchive.Stamp(counter: base.archive.counter + 1, device: base.device)
        let localIDs = Set(store.records.profiles.map(\.id))
        // A recovered generation can predate a mapped player. Keep their archived
        // records available for import unless the local delete committed.
        for (id, global) in local.mapping where !localIDs.contains(id) && store.records.locallyDeletedProfileIDs.contains(id) {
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
            var progress = snapshot.capture(profileID: profile.id)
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
        for seat in currentSeats where local.archive.mergedSeats?[seat.id] == nil {
            guard let host = local.mapping[seat.host], seat.players.allSatisfy({ local.mapping[$0] != nil }) else { continue }
            var progress = snapshot.capture(profileID: seat.host, sessionID: seat.id)
            try progress.merge(captureExtra(seat.host, seat.id))
            if let repair = repaired[seat.id] { try progress.merge(repair) }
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
        guard !running else { requested = true; return }
        guard !stateReadFailed else { return }
        running = true; defer { finishOperation() }
        setState(.syncing)
        var localOperation = true
        do {
            if let pendingImport {
                guard canImport() else { setState(.pending); return }
                _ = try await finishImport(pendingImport, recovering: true)
                try checkSyncCancellation()
            }
            localOperation = false
            if let apple = transport as? AppleCloudLibraryTransport, !apple.available { setState(.offline); return }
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
                    if error is DecodingError || error is SequelDataError || error is CloudLibraryArchive.CapacityError { throw error }
                }
            }
            guard !writable.isEmpty else { setState(.offline); return }
            try checkSyncCancellation()
            guard enabled, revision == store.progressRevision else { requested = enabled; setState(enabled ? .pending : .paused); return }
            localOperation = true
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
            let snapshot = GameProgressPreferences.CaptureSnapshot(defaults: defaults, profileIDs: records.profiles.map(\.id))
            if base.mapping.isEmpty, records.profiles.count == 1, !hasPlayerHistory(records),
                store.libraryHotSeats.isEmpty, captureSeats().isEmpty {
                let profile = records.activeProfile
                let localProgress = snapshot.capture(profileID: profile.id)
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
            let repaired = canImport() ? try mergeJourneySplits(&base, snapshot: snapshot) : [:]
            var local = shouldCaptureLocal ? try capture(base, snapshot: snapshot, repaired: repaired) : base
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
            // The first safe pass after a restart still checks every local store.
            if safe && (local != saved || appliedRevision != revision || restoredPrimary != nil) {
                let before = captured.archive.seats.compactMapValues { branches in
                    branches.first(where: { $0.revision == captured.seatRevisions[$0.id] })
                        .map { Handover(savedAt: $0.savedAt, progress: $0.progress) }
                }
                let candidate = PendingImport(local: local, restoredPrimary: restoredPrimary != nil, before: before)
                guard try await stageImport(candidate, revision: revision) else { return }
                (local, uploadRevision) = try await finishImport(candidate, recovering: false)
            }
            let exported = safe ? local.archive : merged
            let payload = try await Task.detached(priority: .utility) { try exported.encoded() }.value
            try checkSyncCancellation()
            if !safe {
                // Keep unimported players out of the deletion detector. Both
                // revisions must fit before changing the last local archive.
                if captured.archive != exported {
                    _ = try await Task.detached(priority: .utility) { try captured.archive.encoded() }.value
                    try checkSyncCancellation()
                }
                try await persist(captured)
                try checkSyncCancellation()
            }
            store.cloudCapacityError = exported.newSessionError(encodedBytes: payload.count)
            localOperation = false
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
        } catch let error as CloudLibraryArchive.CapacityError {
            store.cloudCapacityError = error.localizedDescription
            setState(.failed(error.localizedDescription))
        } catch {
            if error is CancellationError { setState(enabled ? .pending : .paused) }
            else if localOperation || error is SequelDataError || error is DecodingError { setState(.failed(error.localizedDescription)) }
            else { setState(.offline) }
        }
    }
    private func apply(_ local: inout LocalState, resolvedSeats: [CloudLibraryArchive.Seat]) throws -> Bool {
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
        try checkSyncCancellation()
        for (id, global) in local.mapping where local.archive.players[global] != nil {
            try local.archive.players[global]!.progress.apply(defaults: defaults, profileID: id)
        }
        var seats: [ArcadeStore.SavedHotSeat] = []
        let reverse = Dictionary(local.mapping.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        for branch in resolvedSeats {
            guard let host = reverse[branch.host], let turn = reverse[branch.turn] else { throw SequelDataError.invalid(L10n.text("The shared campaign players are missing.")) }
            try branch.progress.apply(defaults: defaults, profileID: host, sessionID: branch.id)
            seats.append(.init(id: branch.id, host: host, players: branch.players.compactMap { reverse[$0] }, turn: turn,
                active: false, savedAt: branch.savedAt, policy: branch.everyLevel ? .everyLevel : .atFirstFail))
        }
        try checkSyncCancellation()
        try store.retireLibraryHotSeats(local.archive.mergedSeats ?? [:])
        try store.importLibraryHotSeats(seats)
        try checkSyncCancellation()
        try importSeats(seats)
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
