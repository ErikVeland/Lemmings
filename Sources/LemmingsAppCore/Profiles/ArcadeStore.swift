import Foundation
import CryptoKit
import NxlvKit

@MainActor public final class ArcadeStore {
    /// Platform services that follow record changes. The Mac connects Game Center,
    /// hosted rankings and the per-player zoom settings.
    public struct Hooks {
        /// A run was saved to the records.
        public var runRecorded: @MainActor (_ profileID: String, _ history: TrolleyHistory) -> Void
        /// A run, action replay or movie that rankings can use was saved.
        public var rankingEvidenceAdded: @MainActor (_ profileID: String) -> Void
        /// A player and their records were deleted.
        public var profileDeleted: @MainActor (_ profileID: String) -> Void
        /// The settings of a player who no longer exists can be removed.
        public var profileSettingsRemoved: @MainActor (_ profileID: String) -> Void

        public init(runRecorded: @escaping @MainActor (String, TrolleyHistory) -> Void = { _, _ in },
                    rankingEvidenceAdded: @escaping @MainActor (String) -> Void = { _ in },
                    profileDeleted: @escaping @MainActor (String) -> Void = { _ in },
                    profileSettingsRemoved: @escaping @MainActor (String) -> Void = { _ in }) {
            self.runRecorded = runRecorded
            self.rankingEvidenceAdded = rankingEvidenceAdded
            self.profileDeleted = profileDeleted
            self.profileSettingsRemoved = profileSettingsRemoved
        }
    }
    public private(set) var records = ArcadeRecords()
    public private(set) var storageError: String?
    private let file: URL
    private var recordFile: ArcadeRecordFile
    /// Every records write runs on this queue, in order. A synchronous save waits for
    /// earlier background saves, so it never races or overtakes them.
    private let writer = DispatchQueue(label: "academy.glasscode.lemmings.records-writer", qos: .userInitiated)
    private var saveGeneration = 0
    private let recoveryStore: RunRecoveryStore
    public private(set) var storageNotice: String?
    private var canWrite = true
    private var pendingReplayIDs: Set<UUID> = []
    private var pendingSolutionTargets = Set<String>()
    private var solutionTargets: [String: Task<Void, Never>] = [:]
    private let bundledProofs: TrolleyBundledProofs?
    private let playlistDataRemover: (String) throws -> Void
    private let hooks: Hooks
    public var profilesAreWritable: Bool { canWrite }
    public private(set) var progressRevision: UInt64 = 0
    public var onProgressChanged: (@MainActor () -> Void)?
    public func notifyProgressChanged() {
        progressRevision &+= 1
        onProgressChanged?()
    }

    public func collectionsFile(profileID: String) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("Level Collections", isDirectory: true)
            .appendingPathComponent(Self.fingerprint(Data((file.path + profileID).utf8)) + ".json")
    }

    /// The house rule and shared campaign survive app restarts.
    public enum TurnPolicy: String, CaseIterable, Codable, Sendable {
        case everyLevel = "Every level", atFirstFail = "At first fail"
        public var title: String { rawValue }
        public var detail: String {
            switch self {
            case .everyLevel: return L10n.text("The turn passes when a level ends, won or lost.")
            case .atFirstFail: return L10n.text("A player keeps going until they lose a level.")
            }
        }
    }
    /// A local display choice. Recorded turns stay available when ghosts are hidden.
    public var hotSeatGhostsVisible: Bool {
        get { defaults.object(forKey: "HotSeat.showGhosts") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "HotSeat.showGhosts") }
    }

    private static let turnPolicyKey = "HotSeat.turnPolicy"
    private let defaults: UserDefaults
    public var turnPolicy: TurnPolicy {
        get { defaults.string(forKey: Self.turnPolicyKey).flatMap(TurnPolicy.init(rawValue:)) ?? .everyLevel }
        set {
            defaults.set(newValue.rawValue, forKey: Self.turnPolicyKey)
            persistSession()
        }
    }

    public private(set) var sessionProfileIDs: [String] = []
    private var sessionTurnID: String?
    /// True only with a real roster. One player is not a hot seat.
    public var hotSeatIsActive: Bool { sessionProfileIDs.count > 1 }
    public var playingProfile: ArcadeProfile? { records.profile(playingProfileID) }
    public var playingProfileID: String { sessionTurnID ?? records.activeProfileID }
    public var sessionProfiles: [ArcadeProfile] {
        let ids = sessionProfileIDs.isEmpty ? [records.activeProfileID] : sessionProfileIDs
        return ids.compactMap { records.profile($0) }
    }
    public func toggleSessionProfile(_ id: String) {
        guard id != records.activeProfileID, records.profile(id) != nil else { return }
        guard hotSeatID != nil || newSessionError == nil else { return }
        if sessionProfileIDs.count == 2, sessionProfileIDs.contains(id) { endHotSeat(); return }
        if sessionProfileIDs.isEmpty { sessionProfileIDs = [records.activeProfileID] }
        if sessionProfileIDs.contains(id) { sessionProfileIDs.removeAll { $0 == id } }
        else { sessionProfileIDs.append(id) }
        // A player who leaves cannot still be holding the turn.
        if let turn = sessionTurnID, !sessionProfileIDs.contains(turn) { sessionTurnID = nil }
        if sessionProfileIDs.count < 2 { endHotSeat() } else { startHotSeatProgress() }
    }
    public struct SavedHotSeat: Codable, Sendable {
        public let id: String
        public let host: String
        public let players: [String]
        public let turn: String?
        public let active: Bool
        public var savedAt: Date?
        public var policy: TurnPolicy?
        public init(id: String, host: String, players: [String], turn: String?, active: Bool,
                    savedAt: Date? = nil, policy: TurnPolicy? = nil) {
            self.id = id; self.host = host; self.players = players; self.turn = turn
            self.active = active; self.savedAt = savedAt; self.policy = policy
        }
    }
    public private(set) var hotSeatID: String?
    private var hotSeatHostID: String?
    private func sessionKey(host: String) -> String {
        let fileID = SHA256.hash(data: Data(file.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return "HotSeat.saved.\(fileID).\(host)"
    }
    private func persistSession(active: Bool = true) {
        guard let id = hotSeatID, let host = hotSeatHostID else { return }
        let saved = SavedHotSeat(id: id, host: host, players: sessionProfileIDs, turn: sessionTurnID,
            active: active, savedAt: Date(), policy: turnPolicy)
        var history = savedSessionHistory(host: host).filter { $0.id != id }
        history.insert(saved, at: 0)
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: sessionKey(host: host)) }
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: sessionKey(host: host) + ".history")
        }
        notifyProgressChanged()
    }
    private func savedSessionHistory(host: String) -> [SavedHotSeat] {
        let key = sessionKey(host: host)
        var history = defaults.data(forKey: key + ".history")
            .flatMap { try? JSONDecoder().decode([SavedHotSeat].self, from: $0) } ?? []
        // Early saves kept only this pointer. Include it before a new campaign
        // replaces it, so its roster remains available locally and to sync.
        if let data = defaults.data(forKey: key),
           let seat = try? JSONDecoder().decode(SavedHotSeat.self, from: data),
           seat.host == host,
           !history.contains(where: { $0.id == seat.id }) {
            history.append(seat)
        }
        return history
    }
    public var savedHotSeats: [SavedHotSeat] {
        libraryHotSeats.filter {
            $0.id != hotSeatID
                && $0.players.count >= 2 && Set($0.players).count == $0.players.count
                && $0.players.contains($0.host) && $0.players.allSatisfy { records.profile($0) != nil }
        }.sorted {
            let left = $0.savedAt ?? .distantPast, right = $1.savedAt ?? .distantPast
            return left == right ? $0.id < $1.id : left > right
        }
    }
    public func savedGoldenPathClearCount(_ seat: SavedHotSeat) -> Int? {
        let session = GameProgressPreferences.journeySession(profileID: seat.host, sessionID: seat.id, defaults: defaults)
        let progress = GameProgressPreferences.learning(profileID: seat.host, sessionID: seat.id, defaults: defaults)
        return SavedGoldenPathProgress.cleared(run: session?.run, progress: progress)
    }
    /// Includes the current campaign without transferring the device's selected mode.
    public var libraryHotSeats: [SavedHotSeat] {
        records.profiles.flatMap { savedSessionHistory(host: $0.id) }
    }
    public internal(set) var cloudCapacityError: String?
    public var newSessionError: String? {
        cloudCapacityError ?? (Set(libraryHotSeats.map(\.id)).count >= CloudLibraryArchive.maximumSeats
            ? CloudLibraryArchive.seatLimitMessage : nil)
    }

    /// A local copy of hosted sessions. Exclude solo records, credentials and player names.
    public struct HotSeatProgress: Codable, Sendable {
        public let session: SavedHotSeat
        public let progress: GameProgressPreferences
    }

    public func exportHotSeatProgress(sessions: [SavedHotSeat]? = nil,
                                      extra: (String, String) throws -> GameProgressPreferences = { _, _ in .init() }) throws -> Data {
        let owner = records.activeProfileID
        let hosted = (sessions ?? libraryHotSeats).filter { $0.host == owner }
        guard !hosted.isEmpty else {
            throw SequelDataError.invalid(L10n.text("Select the host to export their Hot Seat progress."))
        }
        let snapshot = GameProgressPreferences.CaptureSnapshot(defaults: defaults, profileIDs: records.profiles.map(\.id))
        let exported = try hosted.map { seat in
            var progress = snapshot.capture(profileID: owner, sessionID: seat.id)
            try progress.merge(extra(owner, seat.id))
            return HotSeatProgress(session: seat, progress: progress)
        }
        return try JSONEncoder().encode(exported)
    }
    public func importLibraryHotSeats(_ incoming: [SavedHotSeat]) throws {
        guard canWrite, storageError == nil else { throw SequelDataError.invalid(L10n.text("Local saves are not writable.")) }
        guard Set(libraryHotSeats.map(\.id)).union(incoming.map(\.id)).count <= CloudLibraryArchive.maximumSeats else {
            throw SequelDataError.invalid(CloudLibraryArchive.seatLimitMessage)
        }
        let encoder = JSONEncoder()
        // Encode all histories before changing any preferences.
        let histories = try records.profiles.map { profile -> (String, Data) in
            var history = savedSessionHistory(host: profile.id)
            for seat in incoming where seat.host == profile.id {
                guard seat.players.count >= 2, Set(seat.players).count == seat.players.count,
                    seat.players.contains(seat.host), seat.players.allSatisfy({ records.profile($0) != nil }),
                    seat.turn.map({ seat.players.contains($0) }) ?? true else { throw SequelDataError.invalid("Invalid shared campaign.") }
                history.removeAll { $0.id == seat.id }; history.append(seat)
            }
            history.sort { ($0.savedAt ?? .distantPast) > ($1.savedAt ?? .distantPast) }
            return (sessionKey(host: profile.id) + ".history", try encoder.encode(history))
        }
        for (key, data) in histories { defaults.set(data, forKey: key) }
        for profile in records.profiles where hotSeatHostID != profile.id {
            let key = sessionKey(host: profile.id)
            let previous = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SavedHotSeat.self, from: $0) }
            let chosen = incoming.first(where: { $0.id == previous?.id })
                ?? (previous == nil ? incoming.filter { $0.host == profile.id }.max { ($0.savedAt ?? .distantPast) < ($1.savedAt ?? .distantPast) } : nil)
            if let chosen {
                let inactive = SavedHotSeat(id: chosen.id, host: chosen.host, players: chosen.players,
                    turn: chosen.turn, active: false, savedAt: chosen.savedAt, policy: chosen.policy)
                defaults.set(try encoder.encode(inactive), forKey: key)
            }
        }
        // The sync coordinator calls this only at a safe menu. Keep the current
        // mode, but restore its next turn before another level can start.
        if let id = hotSeatID, let seat = incoming.first(where: { $0.id == id }) {
            sessionProfileIDs = seat.players; sessionTurnID = seat.turn
            if let policy = seat.policy { defaults.set(policy.rawValue, forKey: Self.turnPolicyKey) }
            let local = SavedHotSeat(id: id, host: seat.host, players: seat.players, turn: seat.turn,
                active: true, savedAt: seat.savedAt, policy: seat.policy)
            defaults.set(try encoder.encode(local), forKey: sessionKey(host: seat.host))
        }
    }
    /// Remove sessions merged into another session. A device that was playing a retired
    /// session continues the surviving one with the same players.
    public func retireLibraryHotSeats(_ merged: [String: String]) throws {
        guard !merged.isEmpty else { return }
        guard canWrite, storageError == nil else { throw SequelDataError.invalid(L10n.text("Local saves are not writable.")) }
        let encoder = JSONEncoder()
        let all = libraryHotSeats
        for profile in records.profiles {
            let history = savedSessionHistory(host: profile.id)
            let kept = history.filter { merged[$0.id] == nil }
            if kept.count != history.count {
                defaults.set(try encoder.encode(kept), forKey: sessionKey(host: profile.id) + ".history")
            }
            let key = sessionKey(host: profile.id)
            guard let data = defaults.data(forKey: key),
                  let saved = try? JSONDecoder().decode(SavedHotSeat.self, from: data),
                  let target = merged[saved.id] else { continue }
            if let survivor = all.first(where: { $0.id == target }) {
                let moved = SavedHotSeat(id: survivor.id, host: survivor.host, players: survivor.players,
                    turn: survivor.turn, active: saved.active, savedAt: survivor.savedAt, policy: survivor.policy)
                defaults.set(try encoder.encode(moved), forKey: key)
            } else { defaults.removeObject(forKey: key) }
        }
        if let id = hotSeatID, let target = merged[id] {
            if let survivor = all.first(where: { $0.id == target }), survivor.host == hotSeatHostID {
                hotSeatID = target; sessionProfileIDs = survivor.players
                sessionTurnID = survivor.turn.flatMap { survivor.players.contains($0) ? $0 : nil }
            } else {
                // The surviving session arrives with the next import. Keep the roster and turn.
                hotSeatID = target
            }
            persistSession()
        }
    }
    @discardableResult public func resumeHotSeat(id: String) -> Bool {
        guard canWrite, storageError == nil else { return false }
        if id == hotSeatID { return true }
        guard let saved = savedHotSeats.first(where: { $0.id == id }) else { return false }
        persistSession(active: false)
        if records.activeProfileID != saved.host {
            let before = records
            records.selectProfile(saved.host); save()
            if storageError != nil { records = before; return false }
        }
        hotSeatID = saved.id; hotSeatHostID = saved.host; sessionProfileIDs = saved.players
        sessionTurnID = saved.turn.flatMap { saved.players.contains($0) ? $0 : nil }
        if let policy = saved.policy { turnPolicy = policy }
        persistSession()
        return true
    }
    private func restoreSession(activeOnly: Bool) -> Bool {
        let host = records.activeProfileID
        guard let data = defaults.data(forKey: sessionKey(host: host)),
              let saved = try? JSONDecoder().decode(SavedHotSeat.self, from: data),
              saved.host == host, !activeOnly || saved.active else { return false }
        let players = saved.players.filter { records.profile($0) != nil }
        guard Set(players).count == players.count, players.count >= 2, players.contains(host) else { return false }
        hotSeatID = saved.id; hotSeatHostID = host; sessionProfileIDs = players
        sessionTurnID = saved.turn.flatMap { players.contains($0) ? $0 : nil }
        if let policy = saved.policy { turnPolicy = policy }
        return true
    }
    public func endHotSeat() {
        persistSession(active: false)
        sessionProfileIDs = []; sessionTurnID = nil; hotSeatID = nil; hotSeatHostID = nil
    }
    private func startHotSeatProgress() {
        if hotSeatID == nil { hotSeatID = UUID().uuidString; hotSeatHostID = records.activeProfileID }
        persistSession()
    }
    /// Resume the shared campaign before offering a new roster.
    public func prepareHotSeat() {
        guard sessionProfileIDs.count < 2, records.profiles.count >= 2 else { return }
        if restoreSession(activeOnly: false) { persistSession(); return }
        if let saved = savedHotSeats.first, resumeHotSeat(id: saved.id) { return }
        guard newSessionError == nil else { return }
        let host = records.activeProfileID
        let guest = records.profiles.map(\.id).first { $0 != host }
        sessionProfileIDs = [host] + (guest.map { [$0] } ?? [])
        sessionTurnID = nil
        if sessionProfileIDs.count >= 2 { startHotSeatProgress() }
    }
    /// A fresh namespace starts every shared campaign at the beginning.
    @discardableResult public func startNewHotSeat() -> Bool {
        startNewHotSeat(players: sessionProfileIDs, policy: turnPolicy)
    }
    @discardableResult public func startNewHotSeat(players: [String], policy: TurnPolicy) -> Bool {
        guard canWrite, storageError == nil, newSessionError == nil,
              players.count >= 2, Set(players).count == players.count,
              players.contains(records.activeProfileID),
              players.allSatisfy({ records.profile($0) != nil }) else { return false }
        persistSession(active: false)
        hotSeatID = UUID().uuidString
        hotSeatHostID = records.activeProfileID
        sessionProfileIDs = players
        sessionTurnID = nil
        turnPolicy = policy
        return true
    }
    public func nextSessionProfile(after id: String) -> ArcadeProfile? {
        let players = sessionProfiles
        guard players.count > 1 else { return nil }
        let index = players.firstIndex { $0.id == id }
        return players[index.map { ($0 + 1) % players.count } ?? 0]
    }
    @discardableResult public func restoreSessionTurn(_ id: String) -> Bool {
        guard hotSeatIsActive, sessionProfileIDs.contains(id), canWrite, storageError == nil else { return false }
        if playingProfileID != id {
            sessionTurnID = id
            persistSession()
        }
        return true
    }

    @discardableResult public func passSessionTurn(after id: String) -> Bool {
        guard let next = nextSessionProfile(after: id), canWrite, storageError == nil else { return false }
        sessionTurnID = next.id
        persistSession()
        return true
    }


    /// The records file of an installation. Preview builds keep separate records.
    nonisolated public static func recordsFile(storage: AppStorage) -> URL {
        let preview = storage.isPreviewBuild ? "Arcade Preview" : "Arcade"
        return storage.applicationSupport.appendingPathComponent("\(preview)/records-v1.json")
    }

    /// Opens the records of an installation. Nil arguments use the locations of `storage`.
    public init(storage: AppStorage, file: URL? = nil, bundledProofs: TrolleyBundledProofs?,
                defaults: UserDefaults? = nil, checkpoints: RunRecoveryStore? = nil,
                playlistDataRemover: ((String) throws -> Void)? = nil, hooks: Hooks = Hooks()) {
        self.bundledProofs = bundledProofs
        self.defaults = defaults ?? storage.defaults
        self.playlistDataRemover = playlistDataRemover ?? {
            try LevelPlaylistStore.removeDataChecked(at: LevelPlaylistStore.fileURL(profileID: $0, storage: storage))
        }
        self.hooks = hooks
        recoveryStore = checkpoints ?? RunRecoveryStore(storage: storage)
        self.file = file ?? Self.recordsFile(storage: storage)
        recordFile = ArcadeRecordFile(url: self.file)
        do {
            if let loaded = try recordFile.load() { records = loaded }
            if recordFile.recovered {
                storageNotice = L10n.text("Records recovered from backup. Recent results may be missing.")
            }
        } catch {
            storageError = (error as? ArcadeRecordFile.Failure)?.errorDescription
                ?? L10n.text("Records could not be read. Existing files have been preserved.")
            canWrite = false
        }
        _ = restoreSession(activeOnly: true)
        adoptBundledProofs()
    }
    private func adoptBundledProofs() {
        records.retainBundledTrolleyMaxima(bundledProofs?.maxima ?? [:])
        for entry in bundledProofs?.catalogue.levels ?? [] {
            if let conditions = entry.conditions { acceptBundledProof(for: conditions) }
        }
    }
    /// Reads the records file again, for example after another copy of the app changed it.
    @discardableResult public func reloadRecords() -> Bool {
        flushPendingSaves()
        let reopened = ArcadeRecordFile(url: file)
        do {
            records = try reopened.load() ?? ArcadeRecords()
            recordFile = reopened; canWrite = true; storageError = nil
            storageNotice = reopened.recovered ? L10n.text("Records recovered from backup. Recent results may be missing.") : nil
            adoptBundledProofs()
            return true
        } catch {
            storageError = (error as? ArcadeRecordFile.Failure)?.errorDescription
                ?? L10n.text("Records could not be read. Existing files have been preserved.")
            return false
        }
    }
    /// The way out when records cannot be read. The unreadable files stay beside the new records.
    @discardableResult public func startNewRecords() -> Bool {
        let manager = FileManager.default
        let stamp = UUID().uuidString
        let previousProfiles = records.profiles.map(\.id)
        flushPendingSaves()
        do {
            for url in [file, recordFile.backupURL] where manager.fileExists(atPath: url.path) {
                try manager.moveItem(at: url, to: url.deletingLastPathComponent()
                    .appendingPathComponent("\(url.lastPathComponent).set-aside-\(stamp)"))
            }
        } catch {
            storageError = L10n.text("Records could not be moved aside. Check folder access.")
            return false
        }
        endHotSeat()
        recordFile = ArcadeRecordFile(url: file)
        records = ArcadeRecords(); canWrite = true; storageError = nil; storageNotice = nil
        adoptBundledProofs()
        save()
        if storageError == nil {
            for profileID in previousProfiles { hooks.profileSettingsRemoved(profileID) }
        }
        return storageError == nil
    }
    /// Players who can be removed now. A player in the current turn or run stays until it ends.
    public func canDeleteProfile(_ id: String, runInProgress: Bool) -> Bool {
        guard canWrite, storageError == nil, records.profiles.count > 1, records.profile(id) != nil else { return false }
        guard runInProgress else { return true }
        return id != records.activeProfileID && id != playingProfileID && !sessionProfileIDs.contains(id)
    }
    /// Removes a player, their records, campaign progress, saved runs and replay movies.
    @discardableResult public func deleteProfile(_ id: String, backgroundCleanup: Bool = false) -> Bool {
        guard canWrite, storageError == nil else { return false }
        let previous = records
        guard let replays = records.removeProfile(id, requestedByPlayer: true) else { return false }
        save()
        guard storageError == nil else { records = previous; return false }
        hooks.profileDeleted(id)
        if sessionProfileIDs.contains(id) {
            if hotSeatHostID == id || sessionProfileIDs.count <= 2 { endHotSeat() }
            else {
                sessionProfileIDs.removeAll { $0 == id }
                if sessionTurnID == id { sessionTurnID = nil }
                persistSession()
            }
        }
        if previous.activeProfileID == id { endHotSeat() }
        let folder = file.deletingLastPathComponent()
        let replayURLs = replays.map { folder.appendingPathComponent($0.relativePath) }
            + previous.trolley.attempts.filter { $0.run.profileID == id }.map {
                folder.appendingPathComponent("Replays/\($0.id.uuidString).actions.json")
            }
        let recoveryStore = recoveryStore
        let ghostArchive = hotSeatGhostArchive
        let cleanup: @Sendable () -> String? = {
            do {
                try recoveryStore.discard(profileID: id)
                try ghostArchive.remove(playerID: id)
                for url in replayURLs where FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                return nil
            } catch { return L10n.text("Player deleted. Some saved files could not be removed: \(error.localizedDescription)") }
        }
        if backgroundCleanup {
            Task { [weak self] in
                let notice = await Task.detached(priority: .utility, operation: cleanup).value
                if let notice { self?.storageNotice = notice }
            }
        } else if let notice = cleanup() { storageNotice = notice }
        hooks.profileSettingsRemoved(id)
        removeSavedProgress(of: id)
        do { try playlistDataRemover(id) }
        catch { storageNotice = L10n.text("Player deleted. Some playlists could not be removed: \(error.localizedDescription)") }
        do { try LevelPlaylistStore.removeDataChecked(at: collectionsFile(profileID: id)) }
        catch { storageNotice = L10n.text("Player deleted. Some collections could not be removed: \(error.localizedDescription)") }
        return true
    }
    private func removeSavedProgress(of id: String) {
        let prefix = "ArcadeProfile.\(id)."
        let cloudProgress = "GameCenterProgress.cleared.\(id)."
        for (key, value) in defaults.dictionaryRepresentation() {
            if key.hasPrefix(prefix) || key.hasPrefix(cloudProgress) || (id == ArcadeProfile.legacyID && (LegacySaveMigration.isProgress(key) || key == "LearningJourneyProgress")) {
                defaults.removeObject(forKey: key)
            } else if key.hasPrefix("GameCenter.profile."), value as? String == id {
                defaults.removeObject(forKey: key)
            }
        }
        // A shared campaign hosted by this player can no longer be resumed.
        let hosted = sessionKey(host: id)
        var sessions = savedSessionHistory(host: id)
        if let data = defaults.data(forKey: hosted), let saved = try? JSONDecoder().decode(SavedHotSeat.self, from: data) {
            sessions.append(saved)
        }
        for saved in sessions {
            let shared = "HotSeat.\(saved.id)."
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(shared) { defaults.removeObject(forKey: key) }
        }
        defaults.removeObject(forKey: hosted)
        defaults.removeObject(forKey: hosted + ".history")
    }
    public func progressKey(_ key: String) -> String {
        // A hot seat campaign is nobody's solo campaign, so it never reads or
        // writes a profile's own progress.
        if let hotSeatID { return "HotSeat.\(hotSeatID).\(key)" }
        return Self.progressKey(key, profileID: records.activeProfileID)
    }
    public static func progressKey(_ key: String, profileID: String) -> String {
        profileID == ArcadeProfile.legacyID ? key : "ArcadeProfile.\(profileID).\(key)"
    }
    public func save() {
        guard canWrite else { return }
        saveGeneration += 1
        let file = recordFile, snapshot = records
        do {
            try writer.sync { try file.save(snapshot) }
            storageError = nil
            notifyProgressChanged()
        } catch {
            saveFailed(error)
        }
    }
    /// Writes without blocking the main thread. Use it only where a later failure
    /// can be reported through `storageError` instead of rolling the change back.
    private func saveInBackground() {
        guard canWrite else { return }
        saveGeneration += 1
        let generation = saveGeneration, file = recordFile, snapshot = records
        writer.async { [weak self] in
            let failure: Error?
            do { try file.save(snapshot); failure = nil } catch { failure = error }
            Task { @MainActor in
                // A later save owns the reported state.
                guard let self, self.saveGeneration == generation else { return }
                if let failure { self.saveFailed(failure) } else { self.storageError = nil; self.notifyProgressChanged() }
            }
        }
    }
    private func saveFailed(_ error: Error) {
        storageError = (error as? ArcadeRecordFile.Failure)?.errorDescription
            ?? L10n.text("Records were not saved. Check free space and folder access.")
        if case ArcadeRecordFile.Failure.changedOnDisk = error { canWrite = false }
    }
    /// Waits for background saves. Call it before the app quits.
    public func flushPendingSaves() { writer.sync {} }
    @discardableResult public func mergeCloudRecords(_ incoming: ArcadeRecords, profileID: String) throws -> Bool {
        guard canWrite, storageError == nil else { throw SequelDataError.invalid(L10n.text("Local records are not writable.")) }
        let previous = records
        do {
            try records.mergeCloudRecords(incoming, profileID: profileID)
            guard records != previous else { return false }
            save()
            if let storageError { throw SequelDataError.invalid(storageError) }
            return true
        } catch { records = previous; throw error }
    }
    /// Commit the entire validated library once. A failed save rolls records back.
    @discardableResult public func mergeLibraryPlayers(_ incoming: [(ArcadeProfile, ArcadeRecords)], deleted: Set<String>) throws -> Bool {
        guard canWrite, storageError == nil else { throw SequelDataError.invalid(L10n.text("Local records are not writable.")) }
        let previous = records
        do {
            let active = records.activeProfileID
            let retained = records.profiles.filter { !deleted.contains($0.id) }
            var profiles = retained
            for (profile, _) in incoming {
                if let index = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[index] = profile }
                else { profiles.append(profile) }
            }
            guard !profiles.isEmpty, profiles.count <= 8 else { throw SequelDataError.invalid(L10n.text("A library can contain up to eight players.")) }
            let selected = profiles.contains(where: { $0.id == active }) ? active : profiles[0].id
            try records.importProfiles(profiles, activeID: selected, removing: deleted)
            for (profile, cloud) in incoming { try records.mergeCloudRecords(cloud, profileID: profile.id) }
            guard records != previous else { return false }
            save()
            if let storageError { throw SequelDataError.invalid(storageError) }
            return true
        } catch { records = previous; throw error }
    }
    /// Spends one of the player's skips on a level. The skip counts only when
    /// the records save, so a failed save never moves the campaign.
    @discardableResult public func spendLevelSkip(on level: ArcadeLevel, profileID: String) -> Bool {
        guard canWrite, storageError == nil else { return false }
        let previous = records
        guard records.spendLevelSkip(on: level, profileID: profileID) else { return false }
        save()
        guard storageError == nil else { records = previous; return false }
        return true
    }
    /// Return a skip when preparing the next journey lesson could not be saved.
    @discardableResult public func returnLevelSkip(on level: ArcadeLevel, profileID: String) -> Bool {
        guard canWrite, storageError == nil, records.hasSkipped(level, profileID: profileID) else { return false }
        let previous = records
        guard records.returnLevelSkip(on: level, profileID: profileID) else { return false }
        save()
        guard storageError == nil else { records = previous; return false }
        return true
    }
    /// Persist a reward charge before the simulation receives its extra use.
    @discardableResult public func spendExtraSkill(attemptID: UUID, profileID: String, skill: String,
        conditions: TrolleyConditions, existingLevelSkills: Set<String> = []) -> Bool {
        guard canWrite, storageError == nil else { return false }
        let previous = records
        guard records.spendExtraSkill(attemptID: attemptID, profileID: profileID, skill: skill,
            conditions: conditions, existingLevelSkills: existingLevelSkills) else { return false }
        save()
        guard storageError == nil else { records = previous; return false }
        return true
    }
    /// A validated checkpoint keeps its charge even before cloud records arrive.
    @discardableResult public func recoverExtraSkillUse(_ use: ExtraSkillUse, profileID: String) -> Bool {
        guard canWrite, storageError == nil else { return false }
        let previous = records
        guard records.recoverExtraSkillUse(use, profileID: profileID) else { return false }
        if records == previous { return true }
        save()
        guard storageError == nil else { records = previous; return false }
        return true
    }
    @discardableResult public func record(_ run: ArcadeRun) -> ArcadeReport? {
        guard canWrite else { return nil }
        let previous = records
        if let conditions = run.level.conditions { acceptBundledProof(for: conditions) }
        let result = records.record(run)
        if result != nil {
            save()
            guard storageError == nil else { records = previous; return nil }
            if storageError == nil { hooks.runRecorded(run.profileID, records.trolley); hooks.rankingEvidenceAdded(run.profileID) }
        }
        return result
    }
    /// Moves existing iPad player IDs into the shared records file in one save.
    @discardableResult public func importProfiles(_ profiles: [ArcadeProfile], activeID: String) -> Bool {
        guard canWrite else { return false }
        let previous = records
        do { try records.importProfiles(profiles, activeID: activeID) }
        catch { storageError = error.localizedDescription; return false }
        save()
        guard storageError == nil else { records = previous; return false }
        return true
    }
    /**
     * Builds a result report without changing player records or verified evidence.
     */
    public func previewReport(for run: ArcadeRun) -> ArcadeReport? {
        var preview = records
        return preview.record(run)
    }
    /// Validate bundled inputs on a separate simulation before using their rescue count.
    @discardableResult
    public func prepareSolutionTarget(initial: ClassicDOSSimulation, conditions: TrolleyConditions,
                               resources: URL?, buildVersion: String) -> Task<Void, Never> {
        let key = conditions.fingerprint
        if let task = solutionTargets[key] { return task }
        pendingSolutionTargets.insert(key)
        let task = Task { [weak self] in
            defer { self?.pendingSolutionTargets.remove(key) }
            let target = await Task.detached(priority: .utility) {
                VerifiedSolution.load(initial: initial, from: resources)?.rescueTarget(buildVersion: buildVersion)
            }.value
            guard let self, let target else { return }
            for assisted in [false, true] {
                let current = self.records.trolley.maximum(conditions: conditions, assisted: assisted)
                guard (target.value ?? 0) > (current.value ?? -1)
                    || ((target.value == current.value) && !current.isRescueTarget) else { continue }
                try? self.acceptMaximum(target, conditions: conditions, assisted: assisted)
            }
        }
        solutionTargets[key] = task
        return task
    }
    public func solutionTargetIsPending(for conditions: TrolleyConditions) -> Bool {
        pendingSolutionTargets.contains(conditions.fingerprint)
    }
    /// Allows play for every engine. Only levels with ranking conditions create a Trolley start.
    @discardableResult public func beginAttempt(id: UUID, profileID: String, level: ArcadeLevel, previousID: UUID?) -> Bool {
        guard canWrite else { return false }
        guard let conditions = level.conditions else { return true }
        let previous = records
        acceptBundledProof(for: conditions)
        let prior = records.trolley.starts.first { $0.id == previousID && $0.profileID == profileID && $0.conditions == conditions }
        let completed = records.trolley.attempts.first { $0.id == previousID && $0.run.profileID == profileID && $0.run.level.conditions == conditions }
        let kind: TrolleyStartKind = completed.map { $0.run.didWin ? .retryAfterSuccess : .retryAfterFailure }
            ?? (prior == nil ? .fresh : .restartDuringPlay)
        records.beginTrolleyAttempt(.init(id: id, profileID: profileID, conditions: conditions,
            parentAttemptID: completed?.id ?? prior?.id, kind: kind))
        // A start only links retries. It must not delay the level entry with a full records write.
        guard storageError == nil else {
            // After a failed write, retry synchronously so the caller still learns the result.
            save()
            guard storageError == nil else { records = previous; return false }
            return true
        }
        saveInBackground()
        return true
    }
    public func acceptMaximum(_ evidence: TrolleyMaximum, conditions: TrolleyConditions, assisted: Bool) throws {
        try records.acceptTrolleyMaximum(evidence, conditions: conditions, assisted: assisted); save()
    }
    private func acceptBundledProof(for conditions: TrolleyConditions) {
        guard let proof = bundledProofs?.maximum(for: conditions) else { return }
        for assisted in [false, true] {
            let current = records.trolley.maximum(conditions: conditions, assisted: assisted)
            guard current != proof,
                  !current.isRescueTarget || (proof.value ?? 0) > (current.value ?? -1)
                    || (proof.value == current.value && proof.status == .verified && current.status != .verified) else { continue }
            try? records.acceptTrolleyMaximum(proof, conditions: conditions, assisted: assisted)
        }
    }
    private var hotSeatGhostArchive: HotSeatGhostArchive {
        HotSeatGhostArchive(directory: file.deletingLastPathComponent().appendingPathComponent("Hot Seat Ghosts"))
    }

    public func hotSeatGhosts(initial: ActionReplayState, level: ArcadeLevel?, playerID: String,
                              sessionID: String?) -> HotSeatGhostPlayback? {
        guard let sessionID, sessionID == hotSeatID, hotSeatIsActive else { return nil }
        return hotSeatGhosts(initial: initial, level: level, playerID: playerID, sessionID: sessionID,
                             players: sessionProfileIDs)
    }

    /// iOS and tvOS keep their own Hot Seat roster, so they name the session and players.
    public func hotSeatGhosts(initial: ActionReplayState, level: ArcadeLevel?, playerID: String,
                              sessionID: String, players: [String]) -> HotSeatGhostPlayback? {
        guard players.count > 1, players.contains(playerID),
              let conditions = level?.conditions, let hash = try? initial.hash() else { return nil }
        let attempts = hotSeatGhostArchive.attempts(sessionID: sessionID, conditions: conditions.fingerprint,
            initialHash: hash, excluding: playerID, players: players)
        let rosterColours = attempts.compactMap { attempt -> HotSeatGhostAttempt? in
            guard let slot = players.firstIndex(of: attempt.playerID) else { return nil }
            return .init(playerID: attempt.playerID,
                colour: ReplayGhostColour.allCases[slot % ReplayGhostColour.allCases.count], replay: attempt.replay)
        }
        return HotSeatGhostPlayback(attempts: rosterColours, initial: initial)
    }

    public func preserveHotSeatGhost(run: ArcadeRun, sessionID: String?, initial: ActionReplayState,
                                     final: ActionReplayState, commands: [LeaderboardActionReplay.Command]) {
        guard let sessionID, sessionID == hotSeatID else { return }
        preserveHotSeatGhost(run: run, sessionID: sessionID, players: sessionProfileIDs,
                             initial: initial, final: final, commands: commands)
    }

    public func preserveHotSeatGhost(run: ArcadeRun, sessionID: String, players: [String], initial: ActionReplayState,
                                     final: ActionReplayState, commands: [LeaderboardActionReplay.Command]) {
        guard canWrite, storageError == nil, players.count > 1,
              let slot = players.firstIndex(of: run.profileID) else { return }
        do {
            let replay = try LeaderboardActionReplay.capture(run: run, initial: initial, final: final, commands: commands)
            let colour = ReplayGhostColour.allCases[slot % ReplayGhostColour.allCases.count]
            try hotSeatGhostArchive.save(.init(playerID: run.profileID, colour: colour, replay: replay),
                                         sessionID: sessionID, players: players)
        } catch { NSLog("Hot Seat ghost not retained: %@", error.localizedDescription) }
    }

    /// Action files are small sidecars keyed by an existing, immutable attempt.
    public func actionReplayURL(attemptID: UUID) -> URL? {
        guard records.trolley.attempts.contains(where: { $0.id == attemptID }) else { return nil }
        let url = file.deletingLastPathComponent().appendingPathComponent("Replays/\(attemptID.uuidString).actions.json")
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }
    @discardableResult
    public func preserveActions(run: ArcadeRun, initial: ActionReplayState, final: ActionReplayState,
                         commands: [LeaderboardActionReplay.Command]) -> Task<Void, Never>? {
        guard canWrite, records.trolley.attempts.contains(where: { $0.id == run.id }),
              actionReplayURL(attemptID: run.id) == nil else { return nil }
        let url = file.deletingLastPathComponent().appendingPathComponent("Replays/\(run.id.uuidString).actions.json")
        return Task { [self] in
            do {
                let bytes = try await Task.detached(priority: .utility) {
                    let replay = try LeaderboardActionReplay.capture(run: run, initial: initial, final: final, commands: commands)
                    _ = try replay.checked(initial: initial)
                    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                    let data = try encoder.encode(replay)
                    guard data.count <= LeaderboardActionReplay.byteLimit else { throw RunRecoveryError.invalid }
                    return data
                }.value
                guard canWrite, records.trolley.attempts.contains(where: { $0.id == run.id }) else { return }
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: url, options: .atomic)
                hooks.rankingEvidenceAdded(run.profileID)
            } catch { NSLog("Action replay not retained: %@", error.localizedDescription) }
        }
    }
    public func replayURL(attemptID: UUID) -> URL? {
        guard let reference = records.trolley.replays.first(where: { $0.attemptID == attemptID }),
              reference.relativePath == "Replays/\(attemptID.uuidString).mp4" else { return nil }
        let url = file.deletingLastPathComponent().appendingPathComponent(reference.relativePath)
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }
    /// Retain the open file before the recorder can discard its temporary path.
    /// Copying and checksumming a movie must not block a result or next level.
    @discardableResult
    public func preserveReplay(_ url: URL, attemptID: UUID) -> Task<Void, Never>? {
        guard canWrite, records.trolley.attempts.contains(where: { $0.id == attemptID }),
              !records.trolley.replays.contains(where: { $0.attemptID == attemptID }),
              !pendingReplayIDs.contains(attemptID),
              let source = try? FileHandle(forReadingFrom: url) else { return nil }
        pendingReplayIDs.insert(attemptID)
        let relative = "Replays/\(attemptID.uuidString).mp4"
        let destination = file.deletingLastPathComponent().appendingPathComponent(relative)
        return Task { [self] in
            defer { pendingReplayIDs.remove(attemptID) }
            let digest = await Task.detached(priority: .utility) { () -> String? in
                defer { try? source.close() }
                let manager = FileManager.default
                let staging = destination.appendingPathExtension(UUID().uuidString + ".pending")
                defer { try? manager.removeItem(at: staging) }
                do {
                    try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard manager.createFile(atPath: staging.path, contents: nil) else { return nil }
                    let output = try FileHandle(forWritingTo: staging)
                    defer { try? output.close() }
                    var hash = SHA256()
                    while let chunk = try source.read(upToCount: 1_048_576), !chunk.isEmpty {
                        try output.write(contentsOf: chunk)
                        hash.update(data: chunk)
                    }
                    try output.close()
                    if manager.fileExists(atPath: destination.path) {
                        // A previous interrupted retention may have left a complete file.
                        _ = try manager.replaceItemAt(destination, withItemAt: staging)
                    } else { try manager.moveItem(at: staging, to: destination) }
                    return hash.finalize().map { String(format: "%02x", $0) }.joined()
                } catch { return nil }
            }.value
            guard let digest, canWrite,
                  records.trolley.attempts.contains(where: { $0.id == attemptID }) else { return }
            records.attachTrolleyReplay(.init(attemptID: attemptID, relativePath: relative, sha256: digest))
            save()
            if storageError == nil, let run = records.trolley.attempts.first(where: { $0.id == attemptID })?.run { hooks.rankingEvidenceAdded(run.profileID) }
        }
    }
    @discardableResult public func saveProfile(id: String?, initials: String, portrait: Int, select: Bool) -> ArcadeProfile? {
        guard canWrite else { return nil }
        let previous = records
        let profileID: String
        if let id {
            guard records.profile(id) != nil else { return nil }
            records.updateProfile(id, initials: initials, portrait: portrait)
            if select { records.selectProfile(id) }
            profileID = id
        } else {
            guard let added = records.addProfile(initials: initials, portrait: portrait, select: select) else { return nil }
            profileID = added.id
        }
        save()
        guard storageError == nil else { records = previous; return nil }
        if select && previous.activeProfileID != records.activeProfileID { endHotSeat() }
        return records.profile(profileID)
    }
    @discardableResult public func updateProfile(_ id: String, initials: String, portrait: Int) -> ArcadeProfile? {
        saveProfile(id: id, initials: initials, portrait: portrait, select: false)
    }
    @discardableResult public func addProfile(initials: String, portrait: Int, select: Bool = true) -> ArcadeProfile? {
        saveProfile(id: nil, initials: initials, portrait: portrait, select: select)
    }
    public func selectProfile(_ id: String) {
        guard canWrite, let profile = records.profile(id) else { return }
        saveProfile(id: id, initials: profile.initials, portrait: profile.portrait, select: true)
    }
    nonisolated public static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
