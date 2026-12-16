import Foundation
import CryptoKit
import Darwin
import NxlvKit

public struct RunRecovery: Codable, Sendable {
    public var version = 1
    public let engine: String
    public let profileID: String
    public var hotSeatID: String? = nil
    public var fullQuest: Bool? = nil
    public var sequence: SequenceRunRecovery? = nil
    /// Retained when rewind removes the grant from the surviving input branch.
    public var extraSkillUse: ExtraSkillUse? = nil
    public var fanPackGraphics: Bool? = nil
    public var fanTextSteel: Bool? = nil
    public var fanLocalStyles: Bool? = nil
    public var fanHolidayStyles: Bool? = nil
    public let runID: UUID
    public let dataSetID: String
    public let levelIndex: Int
    public let levelFingerprint: String
    public let initialStateHash: String
    public let tick: Int
    public let events: [ClassicDOSReplayEvent]
    public var stateHash: String
    public let usedRewind: Bool
    public let nukeCount: Int
    public let rewindCount: Int
    public let undoCount: Int
    public let selectedSkill: Int
    public let scrollX: Double
    public let scrollY: Double
    public var l2: L2RunRecovery? = nil
    public var l3: L3RunRecovery? = nil
    public var neo: NeoRunRecovery? = nil
    public var neoPackID: String? = nil
    public var neoLevelID: String? = nil
    public var neoPackName: String? = nil
    public var fan: FanRunRecovery? = nil
    public var sequelFan: SequelFanRunRecovery? = nil
    /// The Classic engine state at `tick`. A later build restores from it
    /// when its engine no longer replays `events` to the same state, so an
    /// update never strands a saved run.
    public var classicState: ClassicDOSSimulation? = nil
    public var sourcePath: String? = nil
    public var savedAt = Date()

    /// The memberwise initializer, public for the apps. The order and defaults match the synthesized one.
    public init(version: Int = 1, engine: String, profileID: String, hotSeatID: String? = nil,
                fullQuest: Bool? = nil, fanPackGraphics: Bool? = nil, fanTextSteel: Bool? = nil,
                fanLocalStyles: Bool? = nil, fanHolidayStyles: Bool? = nil, runID: UUID, dataSetID: String,
                levelIndex: Int, levelFingerprint: String, initialStateHash: String, tick: Int,
                events: [ClassicDOSReplayEvent], stateHash: String, usedRewind: Bool, nukeCount: Int,
                rewindCount: Int, undoCount: Int, selectedSkill: Int, scrollX: Double, scrollY: Double,
                l2: L2RunRecovery? = nil, l3: L3RunRecovery? = nil, neo: NeoRunRecovery? = nil,
                neoPackID: String? = nil, neoLevelID: String? = nil, neoPackName: String? = nil,
                fan: FanRunRecovery? = nil, classicState: ClassicDOSSimulation? = nil,
                sourcePath: String? = nil, savedAt: Date = Date(), extraSkillUse: ExtraSkillUse? = nil) {
        self.version = version; self.engine = engine; self.profileID = profileID; self.hotSeatID = hotSeatID
        self.fullQuest = fullQuest; self.fanPackGraphics = fanPackGraphics; self.fanTextSteel = fanTextSteel
        self.fanLocalStyles = fanLocalStyles; self.fanHolidayStyles = fanHolidayStyles; self.runID = runID
        self.dataSetID = dataSetID; self.levelIndex = levelIndex; self.levelFingerprint = levelFingerprint
        self.initialStateHash = initialStateHash; self.tick = tick; self.events = events
        self.stateHash = stateHash; self.usedRewind = usedRewind; self.nukeCount = nukeCount
        self.rewindCount = rewindCount; self.undoCount = undoCount; self.selectedSkill = selectedSkill
        self.scrollX = scrollX; self.scrollY = scrollY; self.l2 = l2; self.l3 = l3; self.neo = neo
        self.neoPackID = neoPackID; self.neoLevelID = neoLevelID; self.neoPackName = neoPackName
        self.fan = fan; self.classicState = classicState; self.sourcePath = sourcePath; self.savedAt = savedAt
        self.extraSkillUse = extraSkillUse
    }

    public static let bundledEngine: String = {
        let bundled = engineFingerprint(resources: AppStorage.current().resources)
        guard bundled.isEmpty else { return bundled }
        // `swift test` runs inside a tool bundle without app resources. Read this checkout's file instead.
        // Shipped apps always bundle the file, and this source path does not exist on players' devices.
        return engineFingerprint(resources: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources"))
    }()
    /// Shipped engines whose recorded actions still replay on this one: 2.1.2 through 2.4.
    /// Action replays still check their final state, so a replay that diverges is rejected.
    static let earlierCompatibleEngines: Set<String> = [
        "4e3bac8f74be058c9b684907678a8a1751b7dccba156d301fe2bf6e2097c389f",
        "ccd0577faa7a3d114ed4a45edbf24fad3b2405de914e7d10f22a7a2f6ae75490",
        "f2b12cacbdfa5cc9909b3ddd517c11f7511274ce93df8abbc05bace5cdecde88",
        "99621460ad3f709160be82ab445cc0c1dd77448ffac49dcc2982ef47dcee1a8d",
    ]
    /// Whether a recording made with `fingerprint` can play on the bundled engine.
    public static func isCompatibleEngine(_ fingerprint: String) -> Bool {
        !bundledEngine.isEmpty && (fingerprint == bundledEngine || earlierCompatibleEngines.contains(fingerprint))
    }
    /// The engine fingerprint in the bundled resources, or an empty string.
    public static func engineFingerprint(resources: URL) -> String {
        (try? String(contentsOf: resources.appendingPathComponent("Trolley/engine-fingerprint.txt"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    public func validated() throws -> Self {
        guard version == 1 else { throw RunRecoveryError.version }
        guard (0...120_000).contains(tick), (0..<10_000).contains(levelIndex),
              events.count <= 100_000, !dataSetID.isEmpty, !engine.isEmpty,
              !profileID.isEmpty, !initialStateHash.isEmpty, !levelFingerprint.isEmpty, !stateHash.isEmpty,
              [nukeCount, rewindCount, undoCount].allSatisfy({ (0...1_000_000).contains($0) }),
              scrollX.isFinite, scrollY.isFinite, (0..<(neo == nil ? 8 : NeoLemmixSkill.allCases.count)).contains(selectedSkill),
              events.allSatisfy({ $0.afterTick == true && (0...120_000).contains($0.tick) }),
              zip(events, events.dropFirst()).allSatisfy({ $0.tick <= $1.tick }) else {
            throw RunRecoveryError.invalid
        }
        if let fan {
            guard l2 == nil, l3 == nil, neo == nil, dataSetID == "fan-classic",
                sourcePath?.hasPrefix("/") == true, levelIndex == fan.index else { throw RunRecoveryError.invalid }
            try fan.validate()
        }
        if let sequelFan {
            guard sequelFan.packID.hasPrefix("fan:sequel-"), sequelFan.packID.utf8.count <= 128,
                  (0..<SequelFanPack.maximumMembers).contains(sequelFan.levelIndex),
                  (1...65_535).contains(sequelFan.population),
                  l2 != nil || l3 != nil, l2?.practice == nil else { throw RunRecoveryError.invalid }
        }
        if let l2 {
            guard neo == nil, l3 == nil, events.isEmpty, sourcePath?.hasPrefix("/") == true,
                dataSetID == "lemmings2" else { throw RunRecoveryError.invalid }
            try l2.validate(tick: tick)
        }
        if let l3 {
            guard neo == nil, events.isEmpty, sourcePath?.hasPrefix("/") == true,
              dataSetID == "lemmings3", selectedSkill < 5 else { throw RunRecoveryError.invalid }
            try l3.validate(tick: tick)
        }
        if let neo {
            guard events.isEmpty, sourcePath?.hasPrefix("/") == true,
                  [neoPackID, neoLevelID, neoPackName].compactMap({ $0 })
                    .allSatisfy({ !$0.isEmpty && $0.utf8.count <= 4096 }),
                  neo.state.tickCount == tick else { throw RunRecoveryError.invalid }
            try neo.validate()
        }
        let hasGrant = classicState?.bonusSkillUsed == true || neo?.state.bonusSkillUsed == true
            || events.contains(where: { if case .bonusSkill = $0.action { return true }; return false })
            || l2?.inputs.contains(where: { if case .bonusSkill = $0.action { return true }; return false }) == true
            || l3?.inputs.contains(where: { $0.action == "bonusTool" }) == true
            || neo?.inputs.contains(where: { if case .bonusSkill = $0.action { return true }; return false }) == true
        guard !hasGrant || extraSkillUse != nil else { throw RunRecoveryError.invalid }
        if let use = extraSkillUse {
            guard use.attemptID == runID, use.originalConditions.isValid,
                  use.originalConditions.levelFingerprint == levelFingerprint,
                  use.conditions?.isValid == true, use.skill.utf8.count <= 128,
                  use.existingLevelSkills.count <= 64,
                  use.existingLevelSkills.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 128 }) else {
                throw RunRecoveryError.invalid
            }
            let gameID = use.originalConditions.gameID
            if let l2 {
                guard gameID == "lemmings2" else { throw RunRecoveryError.invalid }
                let grants = l2.inputs.filter { if case .bonusSkill = $0.action { return true }; return false }
                guard grants.count <= 1 else { throw RunRecoveryError.invalid }
            } else if let l3 {
                let grants = l3.inputs.filter { $0.action == "bonusTool" }
                guard gameID == "lemmings3", grants.count <= 1,
                      grants.allSatisfy({ input in
                          input.tool.flatMap(Lemmings3Runtime.Tool.init(rawValue:))
                              .map { String(describing: $0) == use.skill } == true
                      }) else { throw RunRecoveryError.invalid }
            } else if let neo {
                let order = NeoLemmixSkill.allCases.filter { neo.initialState.configuration.skills[$0] != nil }
                let grants = neo.inputs.compactMap { input -> Int? in
                    if case let .bonusSkill(skill) = input.action { return skill }
                    return nil
                }
                guard gameID == "neolemmix", neo.state.bonusSkill.map({ $0.rawValue == use.skill }) ?? true,
                      grants.count <= 1, grants.allSatisfy({ order.indices.contains($0) && order[$0].rawValue == use.skill }) else {
                    throw RunRecoveryError.invalid
                }
            } else {
                guard !["lemmings2", "lemmings3", "neolemmix"].contains(gameID),
                      classicState?.bonusSkill.map({ $0.rawValue == use.skill }) ?? true else {
                    throw RunRecoveryError.invalid
                }
                let grants = events.compactMap { event -> ClassicSkill? in
                    if case let .bonusSkill(skill) = event.action { return skill }
                    return nil
                }
                guard grants.count <= 1, grants.allSatisfy({ $0.rawValue == use.skill }) else { throw RunRecoveryError.invalid }
            }
        }
        return self
    }
}

/// Identifies the saved queue and exact content used by this attempt.
public struct SequenceRunRecovery: Codable, Equatable, Sendable {
    public let runID: UUID
    public let entry: LevelPlaylistEntry
    public init(runID: UUID, entry: LevelPlaylistEntry) {
        self.runID = runID; self.entry = entry
    }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.runID == rhs.runID && lhs.entry.identity == rhs.entry.identity
            && lhs.entry.sourceRevision == rhs.entry.sourceRevision
    }
}

public struct FanRunRecovery: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public let file: String
        public let section: Int?
        public let label: String
        public init(file: String, section: Int?, label: String) {
            self.file = file; self.section = section; self.label = label
        }
    }
    public let queue: [Entry]
    public let index: Int
    public var baseDataSetID: String? = nil
    public init(queue: [Entry], index: Int, baseDataSetID: String? = nil) {
        self.queue = queue; self.index = index; self.baseDataSetID = baseDataSetID
    }
    public func validate() throws {
        guard queue.count <= 10_000, queue.indices.contains(index),
            baseDataSetID.map({ !$0.isEmpty && $0.utf8.count <= 4096 }) ?? true,
            queue.allSatisfy({ !$0.file.isEmpty && $0.file.utf8.count <= 4096
                && !$0.file.hasPrefix("/") && !$0.file.split(separator: "/").contains("..")
                && ($0.section.map { (0..<10_000).contains($0) } ?? true)
                && $0.label.utf8.count <= 4096 }) else { throw RunRecoveryError.invalid }
    }
}

public enum RunRecoveryError: Error, LocalizedError {
    case version, invalid, changed, busy, differentGame, differentSession
    public var errorDescription: String? {
        switch self {
        case .version: return L10n.text("This saved run needs a different app version. Its files were preserved.")
        case .invalid: return L10n.text("The saved run could not be verified. Its files were preserved.")
        case .changed: return L10n.text("The saved run changed in another app. Reopen the game before saving again.")
        case .busy: return L10n.text("Another app is saving this run. Try again.")
        case .differentGame: return L10n.text("The saved run uses different game data or rules. Its files were preserved.")
        case .differentSession: return L10n.text("This run belongs to another player or Hot Seat. Resume that session first. Its files were preserved.")
        }
    }
}

/// Atomic checkpoints have a validated backup and never overwrite an unseen writer.
public final class RunRecoveryFile {
    private struct Document: Codable {
        var version = 1
        let payload: Data?
        let checksum: String
    }
    public let url: URL
    public var backupURL: URL { url.appendingPathExtension("backup") }
    private var expected: Data?
    public private(set) var recoveredBackup = false
    public init(url: URL) { self.url = url }
    private func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    /// The fields that choose the latest run. Decoding only these skips the engine snapshot.
    public struct Header: Decodable, Sendable, Equatable {
        fileprivate let version: Int
        public let runID: UUID
        public let profileID: String
        public let hotSeatID: String?
        public let sequence: SequenceRunRecovery?
        public let neoPackID: String?
        public let neoLevelID: String?
        public let savedAt: Date
        fileprivate let tick: Int
        fileprivate let stateHash: String
        fileprivate let levelFingerprint: String

        public init(_ run: RunRecovery) {
            version = run.version
            runID = run.runID
            profileID = run.profileID
            hotSeatID = run.hotSeatID
            sequence = run.sequence
            neoPackID = run.neoPackID
            neoLevelID = run.neoLevelID
            savedAt = run.savedAt
            tick = run.tick
            stateHash = run.stateHash
            levelFingerprint = run.levelFingerprint
        }
    }
    private func verifiedPayload(_ data: Data) throws -> Data? {
        let document = try JSONDecoder().decode(Document.self, from: data)
        guard document.version == 1 else { throw RunRecoveryError.version }
        guard document.checksum == hash(document.payload ?? Data()) else { throw RunRecoveryError.invalid }
        return document.payload
    }
    private func decode(_ data: Data) throws -> RunRecovery? {
        try verifiedPayload(data).map { try JSONDecoder().decode(RunRecovery.self, from: $0).validated() }
    }
    /// Reads the primary file's header without the lock or backup recovery. Callers fall back to `load()`.
    public func header() throws -> Header? {
        guard let payload = try verifiedPayload(read(url)) else { return nil }
        let header = try JSONDecoder().decode(Header.self, from: payload)
        guard header.version == 1 else { throw RunRecoveryError.version }
        guard (0...120_000).contains(header.tick), !header.profileID.isEmpty,
            !header.stateHash.isEmpty, !header.levelFingerprint.isEmpty else { throw RunRecoveryError.invalid }
        return header
    }
    /// Keep ownership verification and removal under the same writer lock.
    /// The lock file stays in place so another process cannot acquire a new inode.
    public func discard(profileID: String) throws -> Bool {
        try locked {
            let manager = FileManager.default
            let data = try current() ?? (manager.fileExists(atPath: backupURL.path) ? read(backupURL) : nil)
            guard let data, let payload = try verifiedPayload(data),
                  try JSONDecoder().decode(Header.self, from: payload).profileID == profileID else { return false }
            if manager.fileExists(atPath: backupURL.path) { try manager.removeItem(at: backupURL) }
            if manager.fileExists(atPath: url.path) { try manager.removeItem(at: url) }
            expected = nil
            return true
        }
    }
    private func read(_ path: URL) throws -> Data {
        var freshPath = path
        freshPath.removeAllCachedResourceValues()
        let size = try freshPath.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 64 * 1024 * 1024 else { throw RunRecoveryError.invalid }
        let bytes = try Data(contentsOf: path, options: .mappedIfSafe)
        guard bytes.count <= 64 * 1024 * 1024 else { throw RunRecoveryError.invalid }
        return bytes
    }
    private func current() throws -> Data? {
        FileManager.default.fileExists(atPath: url.path) ? try read(url) : nil
    }
    private func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.appendingPathExtension("lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw RunRecoveryError.busy }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
    public func load() throws -> RunRecovery? {
        try locked {
            recoveredBackup = false
            do {
                if let data = try current() {
                    let value = try decode(data)
                    expected = data
                    return value
                }
            } catch RunRecoveryError.version {
                throw RunRecoveryError.version
            } catch {
                guard FileManager.default.fileExists(atPath: backupURL.path) else { throw error }
            }
            guard FileManager.default.fileExists(atPath: backupURL.path) else { expected = nil; return nil }
            let backup = try read(backupURL)
            let value = try decode(backup)
            if FileManager.default.fileExists(atPath: url.path) {
                // Preserve oversized files without loading their contents into memory.
                try FileManager.default.copyItem(at: url,
                    to: url.appendingPathExtension("unreadable-\(UUID().uuidString)"))
            }
            try backup.write(to: url, options: .atomic)
            expected = backup; recoveredBackup = true
            return value
        }
    }
    public func save(_ recovery: RunRecovery?) throws {
        try locked {
            let existing = try current()
            guard existing == expected else { throw RunRecoveryError.changed }
            let payload = try recovery.map { try JSONEncoder().encode($0.validated()) }
            let bytes = try JSONEncoder().encode(Document(payload: payload, checksum: hash(payload ?? Data())))
            guard bytes.count <= 64 * 1024 * 1024 else { throw RunRecoveryError.invalid }
            // Clear both copies so a completed run cannot return through backup recovery.
            try (recovery == nil ? bytes : existing ?? bytes).write(to: backupURL, options: .atomic)
            try bytes.write(to: url, options: .atomic)
            expected = bytes
        }
    }
}

/// One serial writer keeps disk work off the game clock. Forced saves drain it on exit.
public final class RunRecoveryStore: @unchecked Sendable {
    public let directory: URL
    private let queue = DispatchQueue(label: "academy.glasscode.lemmings.checkpoints", qos: .utility)
    private var files: [UUID: RunRecoveryFile] = [:]
    private var lastSaveError: Error?
    private let saveAdmission = NSLock()
    private var pendingSaves = 0
    public init(storage: AppStorage = .current(), directory: URL? = nil) {
        if let directory { self.directory = directory }
        else if storage.isIntegrationTestBuild {
            self.directory = Self.integrationDirectory
        } else {
            self.directory = storage.applicationSupport.appendingPathComponent("Checkpoints")
        }
    }
    private static let integrationDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("RunRecovery-" + UUID().uuidString)
    private func file(_ id: UUID) throws -> RunRecoveryFile {
        if let file = files[id] { return file }
        try loadRun(id)
        return files[id]!
    }
    /// Loads a run once, including the first open that registers its file.
    @discardableResult private func loadRun(_ id: UUID) throws -> RunRecovery? {
        if let file = files[id] { return try file.load() }
        let file = RunRecoveryFile(url: directory.appendingPathComponent(id.uuidString + ".json"))
        let value = try file.load(); files[id] = file
        return value
    }
    /// Prepare the hash from captured values on the writer queue. Busy periodic saves may be skipped.
    /// Session changes and exit saves retain their order and drain the queue when requested.
    public func save(_ recovery: RunRecovery, immediately: Bool = false, coalescing: Bool = false,
              prepareStateHash: (@Sendable () throws -> String)? = nil,
              onError: @escaping @MainActor @Sendable (String) -> Void) {
        saveAdmission.lock()
        if coalescing && pendingSaves > 0 { saveAdmission.unlock(); return }
        pendingSaves += 1
        saveAdmission.unlock()
        let operation: @Sendable () -> Void = { [self] in
            defer {
                saveAdmission.lock(); pendingSaves -= 1; saveAdmission.unlock()
            }
            do {
                var captured = recovery
                if let prepareStateHash { captured.stateHash = try prepareStateHash() }
                try file(captured.runID).save(captured); lastSaveError = nil
            }
            catch {
                lastSaveError = error
                let message = error.localizedDescription
                Task { @MainActor in onError(message) }
            }
        }
        if immediately { queue.sync(execute: operation) } else { queue.async(execute: operation) }
    }
    public func checkSaveSucceeded() throws {
        try queue.sync { if let lastSaveError { throw lastSaveError } }
    }
    public func clear(_ id: UUID) throws { try queue.sync { try file(id).save(nil) } }
    /// Unrestorable runs leave Resume. Their bytes move to "Set aside" instead of being deleted.
    public var setAsideDirectory: URL { directory.appendingPathComponent("Set aside") }
    public func setAside(_ id: UUID) throws { try queue.sync { try moveAside(id) } }
    /// Sets aside every run that cannot be read. Returns how many were moved.
    @discardableResult public func setAsideUnreadable() throws -> Int {
        try queue.sync {
            var moved = 0
            for id in try runIDs() {
                do { _ = try file(id).load() }
                catch RunRecoveryError.busy { continue }
                catch { try moveAside(id); moved += 1 }
            }
            return moved
        }
    }
    /// Deletes the readable runs of a removed player. Runs that cannot be read stay untouched.
    public func discard(profileID: String) throws {
        try queue.sync {
            for id in try runIDs() {
                let candidate = RunRecoveryFile(url: directory.appendingPathComponent(id.uuidString + ".json"))
                do {
                    if try candidate.discard(profileID: profileID) {
                        files[id] = nil; summaries[id] = nil
                        if loadedRun?.id == id { loadedRun = nil }
                    }
                } catch RunRecoveryError.invalid {
                    continue
                } catch RunRecoveryError.version {
                    continue
                } catch is DecodingError {
                    // Unknown or damaged data must not be deleted on behalf of a player.
                    continue
                }
            }
        }
    }
    private func runIDs() throws -> Set<UUID> { try listing().ids }
    /// Run IDs, and a stamp for each primary file, from one directory listing.
    private func listing() throws -> (ids: Set<UUID>, stamps: [UUID: Stamp]) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return ([], [:]) }
        let keys = Stamp.keys
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        var ids = Set<UUID>(), stamps: [UUID: Stamp] = [:]
        for url in urls {
            // Include missing-primary backups after an interrupted file operation.
            let stem = url.deletingPathExtension()
            let isBackup = url.pathExtension == "backup"
            guard let id = UUID(uuidString: isBackup ? stem.deletingPathExtension().lastPathComponent : stem.lastPathComponent) else { continue }
            ids.insert(id)
            if url.pathExtension == "json", let values = try? url.resourceValues(forKeys: keys) {
                stamps[id] = Stamp(values)
            }
        }
        return (ids, stamps)
    }
    private func moveAside(_ id: UUID) throws {
        files[id] = nil
        let manager = FileManager.default
        try manager.createDirectory(at: setAsideDirectory, withIntermediateDirectories: true)
        let stamp = UUID().uuidString
        for suffix in [".json", ".json.backup"] {
            let source = directory.appendingPathComponent(id.uuidString + suffix)
            guard manager.fileExists(atPath: source.path) else { continue }
            try manager.moveItem(at: source, to: setAsideDirectory.appendingPathComponent("\(id.uuidString)-\(stamp)\(suffix)"))
        }
        try? manager.removeItem(at: directory.appendingPathComponent(id.uuidString + ".json.lock"))
    }
    /// A file's identity on disk. Any write, from this process or another, changes it.
    private struct Stamp: Equatable {
        static let keys: Set<URLResourceKey> = [.contentModificationDateKey, .attributeModificationDateKey,
                                                .fileSizeKey, .fileResourceIdentifierKey]
        let modified: Date
        let changed: Date?
        let identifier: NSObject?
        let size: Int

        init?(_ values: URLResourceValues) {
            guard let modified = values.contentModificationDate, let size = values.fileSize else { return nil }
            self.modified = modified
            self.size = size
            changed = values.attributeModificationDate
            identifier = values.fileResourceIdentifier as? NSObject
        }
    }
    private struct Summary {
        let stamp: Stamp
        let result: Result<RunRecoveryFile.Header?, Error>
    }
    private var summaries: [UUID: Summary] = [:]
    private var loadedRun: (id: UUID, stamp: Stamp, value: RunRecovery)?
    private func stamp(_ id: UUID) -> Stamp? {
        var url = directory.appendingPathComponent(id.uuidString + ".json")
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: Stamp.keys) else { return nil }
        return Stamp(values)
    }
    private final class HeaderReads: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [UUID: RunRecoveryFile.Header?] = [:]
        func record(_ header: RunRecoveryFile.Header?, for id: UUID) { lock.lock(); values[id] = .some(header); lock.unlock() }
        /// `nil` when the quick read failed; `.some(nil)` for a cleared run.
        func header(for id: UUID) -> RunRecoveryFile.Header?? { lock.lock(); defer { lock.unlock() }; return values[id] }
    }
    /// Headers of all runs. Only files that changed since the last scan are read, in parallel.
    /// A file that fails the quick read goes through the full load, which also recovers backups.
    private func headers(_ ids: Set<UUID>, stamps listed: [UUID: Stamp]) -> [UUID: Result<RunRecoveryFile.Header?, Error>] {
        let changed = ids.filter { id in listed[id].map { summaries[id]?.stamp != $0 } ?? true }
        let readable = Array(changed.filter { listed[$0] != nil })
        let reads = HeaderReads()
        let directory = directory
        DispatchQueue.concurrentPerform(iterations: readable.count) { index in
            let id = readable[index]
            do {
                let header = try RunRecoveryFile(url: directory.appendingPathComponent(id.uuidString + ".json")).header()
                reads.record(header, for: id)
            } catch {
                // The serial pass checks the backup.
            }
        }
        var result: [UUID: Result<RunRecoveryFile.Header?, Error>] = [:]
        for id in ids {
            if !changed.contains(id), let cached = summaries[id] { result[id] = cached.result; continue }
            let header: RunRecoveryFile.Header?
            if let quick = reads.header(for: id) { header = quick }
            else {
                do { header = try loadRun(id).map(RunRecoveryFile.Header.init) }
                catch { result[id] = .failure(error); continue }
            }
            if let header, header.runID != id { result[id] = .failure(RunRecoveryError.invalid); continue }
            result[id] = .success(header)
            // A write during the read leaves the entry out, so the next scan reads it again.
            if let settled = stamp(id), listed[id] == nil || settled == listed[id] {
                summaries[id] = Summary(stamp: settled, result: .success(header))
            }
        }
        return result
    }
    private func candidates(profileIDs: Set<String>, hotSeatID: String?, sequence: SequenceRunRecovery?) throws
        -> (runs: [RunRecoveryFile.Header], error: Error?) {
        var runs: [RunRecoveryFile.Header] = []
        var firstError: Error?
        let (ids, listed) = try listing()
        for read in headers(ids, stamps: listed).values {
            switch read {
            case .success(let header):
                guard let header, profileIDs.contains(header.profileID), header.hotSeatID == hotSeatID,
                      header.sequence == sequence else { continue }
                runs.append(header)
            case .failure(let error): if firstError == nil { firstError = error }
            }
        }
        runs.sort { $0.savedAt == $1.savedAt ? $0.runID.uuidString < $1.runID.uuidString : $0.savedAt > $1.savedAt }
        return (runs, firstError)
    }

    /// Home reads the owner, date and lesson identity. Check the full engine state on Resume.
    public func latestHeader(profileID: String, hotSeatID: String? = nil) throws -> RunRecoveryFile.Header? {
        try queue.sync {
            let result = try candidates(profileIDs: [profileID], hotSeatID: hotSeatID, sequence: nil)
            if let newest = result.runs.first { return newest }
            if let error = result.error { throw error }
            return nil
        }
    }

    /// Refuse a stale menu choice if another writer changed the run or its owner.
    public func load(_ header: RunRecoveryFile.Header, profileID: String, hotSeatID: String? = nil) throws -> RunRecovery? {
        guard header.profileID == profileID, header.hotSeatID == hotSeatID else { throw RunRecoveryError.differentSession }
        return try queue.sync {
            let current = stamp(header.runID)
            if let loadedRun, loadedRun.id == header.runID, let current, current == loadedRun.stamp,
               files[header.runID] != nil, RunRecoveryFile.Header(loadedRun.value) == header { return loadedRun.value }
            // Only a verified selection may update the writer's expected bytes.
            let file = RunRecoveryFile(url: directory.appendingPathComponent(header.runID.uuidString + ".json"))
            let value: RunRecovery
            do {
                guard let selected = try file.load() else { return nil }
                value = selected
            } catch {
                // A readable header can hide an invalid engine snapshot. Offer
                // older runs until this file changes. Transient errors can retry.
                if error is DecodingError || (error as? RunRecoveryError) == .invalid,
                   let current, current == stamp(header.runID) {
                    summaries[header.runID] = Summary(stamp: current, result: .failure(error))
                }
                throw error
            }
            guard RunRecoveryFile.Header(value) == header else { throw RunRecoveryError.changed }
            files[header.runID] = file
            if let current, current == stamp(header.runID) { loadedRun = (header.runID, current, value) }
            return value
        }
    }

    /// Chooses the newest run from cached headers, then fully loads only that run.
    public func latest(profileID: String, hotSeatID: String? = nil,
                       sequence: SequenceRunRecovery? = nil) throws -> RunRecovery? {
        try latest(profileIDs: [profileID], hotSeatID: hotSeatID, sequence: sequence)
    }

    public func latest(profileIDs: Set<String>, hotSeatID: String?,
                       sequence: SequenceRunRecovery?) throws -> RunRecovery? {
        try queue.sync {
            let result = try candidates(profileIDs: profileIDs, hotSeatID: hotSeatID, sequence: sequence)
            var firstError = result.error
            for candidate in result.runs {
                let current = stamp(candidate.runID)
                if let loadedRun, loadedRun.id == candidate.runID, let current, loadedRun.stamp == current,
                   files[candidate.runID] != nil {
                    if RunRecoveryFile.Header(loadedRun.value) == candidate { return loadedRun.value }
                    continue
                }
                do {
                    guard let value = try loadRun(candidate.runID), value.runID == candidate.runID,
                          profileIDs.contains(value.profileID), value.hotSeatID == hotSeatID else { continue }
                    if let settled = stamp(candidate.runID), settled == current { loadedRun = (candidate.runID, settled, value) }
                    if value.sequence == sequence { return value }
                } catch { if firstError == nil { firstError = error } }
            }
            if let firstError { throw firstError }
            return nil
        }
    }
}

public struct NeoRunRecovery: Codable, Sendable {
    public struct Input: Codable, Sendable {
        public enum Action: Codable, Sendable {
            case assign(skill: Int, lemming: Int)
            case bonusSkill(skill: Int)
            case rate(delta: Int)
            case nuke
        }
        public let tick: Int
        public let action: Action
        public init(tick: Int, action: Action) { self.tick = tick; self.action = action }
    }
    public let initialState: NeoLemmixSimulation
    public let state: NeoLemmixSimulation
    public let inputs: [Input]
    public init(initialState: NeoLemmixSimulation, state: NeoLemmixSimulation, inputs: [Input]) {
        self.initialState = initialState; self.state = state; self.inputs = inputs
    }
    public func validate() throws {
        guard initialState.tickCount == 0, (0...120_000).contains(state.tickCount),
              inputs.count <= 100_000,
              inputs.allSatisfy({ (0...state.tickCount).contains($0.tick) }),
              zip(inputs, inputs.dropFirst()).allSatisfy({ $0.tick <= $1.tick }) else {
            throw RunRecoveryError.invalid
        }
    }
}

public struct L3RunRecovery: Codable, Sendable {
    public struct RestoredRun: Sendable {
        public let initial: Lemmings3Runtime
        public let game: Lemmings3Runtime
    }
    public struct Input: Codable, Sendable {
        public let tick: Int
        public let action: String
        public let lemming: Int?
        public let direction: String?
        public let tool: Int?
        public init(tick: Int, action: String, lemming: Int?, direction: String?, tool: Int? = nil) {
            self.tick = tick; self.action = action; self.lemming = lemming; self.direction = direction
            self.tool = tool
        }
    }
    public let progress: Lemmings3ClassicCampaign.Progress
    public let inputs: [Input]
    public let skillAssignments: [String: Int]
    public let toolUses: [String: Int]
    public init(progress: Lemmings3ClassicCampaign.Progress, inputs: [Input], skillAssignments: [String: Int],
                toolUses: [String: Int]) {
        self.progress = progress; self.inputs = inputs; self.skillAssignments = skillAssignments; self.toolUses = toolUses
    }
    public func validate(tick: Int) throws {
        guard progress.version == 1, progress.tribe != nil, (0..<30).contains(progress.index),
              inputs.count <= 100_000, inputs.allSatisfy({ (0...tick).contains($0.tick) }),
              zip(inputs, inputs.dropFirst()).allSatisfy({ $0.tick <= $1.tick }),
              skillAssignments.values.allSatisfy({ (0...100_000).contains($0) }),
              toolUses.values.allSatisfy({ (0...100_000).contains($0) }) else { throw RunRecoveryError.invalid }
    }
    public func restore(initial: Lemmings3Runtime, checkpoint: RunRecovery) throws -> RestoredRun {
        _ = try checkpoint.validated()
        let replayInitial: Lemmings3Runtime
        if Self.stateHash(initial) == checkpoint.initialStateHash {
            replayInitial = initial
        } else if let previous = try Self.previousInitials(initial).first(where: {
            Self.stateHash($0) == checkpoint.initialStateHash
        }) {
            replayInitial = previous
        } else {
            throw RunRecoveryError.differentGame
        }
        let game = try Self.replay(initial: replayInitial, inputs: inputs, through: checkpoint.tick)
        guard game.tick == checkpoint.tick, !game.isComplete,
              Self.stateHash(game) == checkpoint.stateHash else { throw RunRecoveryError.invalid }
        if let use = checkpoint.extraSkillUse, let tool = game.bonusTool {
            guard String(describing: tool) == use.skill else { throw RunRecoveryError.invalid }
        }
        return RestoredRun(initial: replayInitial, game: game)
    }
    /**
     * Finds earlier Preview pickup rules by their exact saved-run identity.
     */
    private static func previousInitials(_ initial: Lemmings3Runtime) throws -> [Lemmings3Runtime] {
        var candidates: [Lemmings3Runtime] = []
        if let previous = try previousHadokenInitial(initial) { candidates.append(previous) }
        candidates.append(contentsOf: try previousToolMappingInitials(initial))
        for candidate in [initial] + candidates {
            if let previous = try previousSpadeInitial(candidate) { candidates.append(previous) }
        }
        return candidates
    }
    /**
     * Recreates the six-use Spade pickup in earlier Preview saved runs.
     */
    private static func previousSpadeInitial(_ initial: Lemmings3Runtime) throws -> Lemmings3Runtime? {
        guard initial.tick == 0 else { return nil }
        var pickups = initial.configuration.pickups
        var changed = false
        for index in pickups.indices where pickups[index].tool == .spade && pickups[index].quantity == 8 {
            pickups[index].quantity = 6
            changed = true
        }
        guard changed else { return nil }
        return try runtime(initial, pickups: pickups)
    }
    /**
     * Recreates the one-use Hadoken rule used before the eight-use Preview trial.
     */
    private static func previousHadokenInitial(_ initial: Lemmings3Runtime) throws -> Lemmings3Runtime? {
        guard initial.tick == 0 else { return nil }
        let configuration = initial.configuration
        var pickups = configuration.pickups
        var changed = false
        for index in pickups.indices where pickups[index].tool == .hadoken && pickups[index].quantity == 8 {
            pickups[index].quantity = 1
            changed = true
        }
        guard changed else { return nil }
        return try runtime(initial, pickups: pickups)
    }
    /**
     * Recreates Preview pickups from before the original tool numbers were checked.
     */
    private static func previousToolMappingInitials(_ initial: Lemmings3Runtime) throws -> [Lemmings3Runtime] {
        guard initial.tick == 0 else { return [] }
        let original = initial.configuration.pickups
        guard original.contains(where: { [.hadoken, .shimmy, .sucker].contains($0.tool) }) else { return [] }
        var candidates: [Lemmings3Runtime] = []
        for hadokenQuantity in [8, 1] {
            for suckerQuantity in [8, 1] {
                let pickups = original.map { pickup -> Lemmings3Runtime.Pickup in
                    let tool: Lemmings3Runtime.Tool
                    let quantity: Int
                    switch pickup.tool {
                    case .hadoken: tool = .shimmy; quantity = 1
                    case .shimmy: tool = .hadoken; quantity = hadokenQuantity
                    case .sucker: tool = .sucker; quantity = suckerQuantity
                    default: tool = pickup.tool; quantity = pickup.quantity
                    }
                    var previous = Lemmings3Runtime.Pickup(id: pickup.id, tool: tool, x: pickup.x,
                        y: pickup.y, quantity: quantity)
                    previous.ignoredBy = pickup.ignoredBy
                    return previous
                }
                candidates.append(try runtime(initial, pickups: pickups))
            }
        }
        return candidates
    }
    /**
     * Builds a run with the same level data and replacement pickups.
     */
    private static func runtime(_ initial: Lemmings3Runtime, pickups: [Lemmings3Runtime.Pickup]) throws -> Lemmings3Runtime {
        let configuration = initial.configuration
        let rebuilt = try Lemmings3Runtime(configuration: .init(
            width: configuration.width, height: configuration.height,
            attributes: configuration.attributes, entrance: configuration.entrance, exits: configuration.exits,
            total: configuration.total, releaseInterval: configuration.releaseInterval,
            releaseDelay: configuration.releaseDelay, timeLimit: configuration.timeLimit,
            pickups: pickups, extras: configuration.extras,
            backgroundAttributes: configuration.backgroundAttributes,
            sourceLevelReference: configuration.sourceLevelReference, traps: configuration.traps,
            creatures: configuration.creatures, additionalEntrances: configuration.additionalEntrances))
        return initial.attemptScore == nil ? rebuilt : rebuilt.withAttemptScoring()
    }
    /// Reconstructs the deterministic L3 state at a recorded tick.
    public static func replay(initial: Lemmings3Runtime, inputs: [Input], through tick: Int) throws -> Lemmings3Runtime {
        guard (0...120_000).contains(tick), inputs.count <= 100_000,
              inputs.allSatisfy({ (0...tick).contains($0.tick) }),
              zip(inputs, inputs.dropFirst()).allSatisfy({ $0.tick <= $1.tick }) else {
            throw RunRecoveryError.invalid
        }
        var game = initial
        for input in inputs {
            while game.tick < input.tick && !game.isComplete { game.step() }
            guard Self.apply(input, to: &game) else { throw RunRecoveryError.invalid }
        }
        while game.tick < tick && !game.isComplete { game.step() }
        guard game.tick == tick, !game.isComplete else { throw RunRecoveryError.invalid }
        return game
    }
    public static func stateHash(_ game: Lemmings3Runtime) -> String {
        var hash = SHA256()
        func number(_ value: Int) {
            var value = Int64(value).littleEndian
            withUnsafeBytes(of: &value) { hash.update(data: Data($0)) }
        }
        func text(_ value: String) { let data = Data(value.utf8); number(data.count); hash.update(data: data) }
        let c = game.configuration
        for value in [c.width, c.height, c.total, c.releaseInterval, c.releaseDelay, c.timeLimit,
                      c.sourceLevelReference ?? -1, game.tick, game.released, game.saved, game.lost,
                      game.reserve, game.bonusSeconds, game.isComplete ? 1 : 0] { number(value) }
        for point in [c.entrance] + c.additionalEntrances + c.exits { number(point.x); number(point.y) }
        for grid in [game.attributes, c.backgroundAttributes] {
            number(grid.count)
            var bytes = Data(capacity: grid.count * 2)
            for value in grid { bytes.append(UInt8(truncatingIfNeeded: value)); bytes.append(UInt8(value >> 8)) }
            hash.update(data: bytes)
        }
        number(game.lemmings.count)
        for lem in game.lemmings {
            text(lem.state.rawValue); text(lem.workDirection.rawValue)
            for value in [lem.id, lem.x, lem.y, lem.direction, lem.age, lem.fall, lem.velocityY,
                          lem.tool?.rawValue ?? -1, lem.quantity, lem.swimTicks, lem.trapTicks,
                          lem.mobilityTool?.rawValue ?? -1, lem.mobilityTicks, lem.charmedBy ?? -1,
                          lem.charmTicks, lem.charmImmunity] { number(value) }
        }
        number(game.pickups.count)
        for box in game.pickups {
            for value in [box.id, box.tool.rawValue, box.x, box.y, box.quantity, box.ignoredBy ?? -1] { number(value) }
        }
        number(game.explosives.count)
        for bomb in game.explosives {
            for value in [bomb.id, bomb.tool.rawValue, bomb.x, bomb.y, bomb.velocityX, bomb.velocityY, bomb.age] { number(value) }
        }
        number(game.fireballs.count)
        for ball in game.fireballs { for value in [ball.x, ball.y, ball.direction, ball.age] { number(value) } }
        number(game.creatures.count)
        for creature in game.creatures {
            text(creature.digDirection.rawValue)
            for value in [creature.id, creature.kind.rawValue, creature.x, creature.y, creature.direction,
                          creature.alive ? 1 : 0, creature.target ?? -1, creature.cooldown, creature.age,
                          creature.moleDropDelay, creature.molePatrolTick] { number(value) }
        }
        for trap in c.traps.sorted(by: { $0.id < $1.id }) { number(trap.id); number(game.trapFrame(id: trap.id)) }
        if let tool = game.bonusTool {
            text("bonus-skill-v1"); number(tool.rawValue); number(game.bonusToolLemmingID ?? -1)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    @discardableResult public static func apply(_ input: Input, to game: inout Lemmings3Runtime) -> Bool {
        guard input.tick == game.tick, !game.isComplete else { return false }
        if input.action == "abort" {
            guard input.lemming == nil, input.direction == nil else { return false }
            game.abort(); return true
        }
        guard let id = input.lemming else { return false }
        if input.action == "bonusTool" {
            guard input.direction == nil, let tool = input.tool,
                  game.lemmings.first(where: { $0.id == id })?.tool?.rawValue == tool else { return false }
            return game.grantBonusTool(to: id)
        }
        if input.action == "use" {
            guard let raw = input.direction, let direction = Lemmings3Runtime.Direction(rawValue: raw) else { return false }
            return game.useTool(to: id, direction: direction)
        }
        guard input.direction == nil, let action = Lemmings3Runtime.Action(rawValue: input.action) else { return false }
        return game.assign(action, to: id)
    }
}

/// Canonical value encoding for the native L2 runtime, including private state.
/// Checkpoints remain tied to the exact engine fingerprint and validated assets.
public enum RecoveryValueEncoding {
    public static func data(_ value: Any) throws -> Data {
        if let data = value as? Data { return data }
        if let bytes = value as? [UInt8] { return Data(bytes) }
        if let bits = value as? [Bool] { return Data(bits.map { $0 ? 1 : 0 }) }
        if let text = value as? String { return Data(text.utf8) }
        if let number = value as? Int { var n = Int64(number).littleEndian; return withUnsafeBytes(of: &n) { Data($0) } }
        if let number = value as? UInt64 { var n = number.littleEndian; return withUnsafeBytes(of: &n) { Data($0) } }
        if let number = value as? UInt32 { var n = number.littleEndian; return withUnsafeBytes(of: &n) { Data($0) } }
        if let number = value as? UInt16 { var n = number.littleEndian; return withUnsafeBytes(of: &n) { Data($0) } }
        if let number = value as? UInt8 { return Data([number]) }
        if let number = value as? Double { return try data(number.bitPattern) }
        if let number = value as? Float { return try data(number.bitPattern) }
        if let flag = value as? Bool { return Data([flag ? 1 : 0]) }
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle != .class else { throw RunRecoveryError.invalid }
        let children = mirror.children.filter { child in
            !(child.value is LemmingSkillTargetingHistory)
                && !(value is NeoLemmixSimulation && child.label == "attemptScoring")
                && !(value is NeoLemmixSimulation && child.label == "bonusSkill"
                && Mirror(reflecting: child.value).children.isEmpty)
        }
        var parts = try children.map { child -> Data in
            var bytes = Data((child.label ?? "").utf8)
            bytes.append(0); bytes.append(try data(child.value)); return bytes
        }
        if mirror.displayStyle == .dictionary || mirror.displayStyle == .set {
            // Collection position labels are not part of set or dictionary identity.
            parts = try mirror.children.map { try data($0.value) }.sorted { $0.lexicographicallyPrecedes($1) }
        }
        var result = Data(String(reflecting: type(of: value)).utf8); result.append(0)
        if parts.isEmpty { result.append(Data(String(describing: value).utf8)) }
        for part in parts {
            var size = UInt64(part.count).littleEndian
            withUnsafeBytes(of: &size) { result.append(contentsOf: $0) }
            result.append(part)
        }
        return result
    }
}

public struct L2RunRecovery: Codable, Sendable {
    public struct Practice: Codable, Sendable {
        public let choice: Int
        public let skills: [Int]
        public init(choice: Int, skills: [Int]) { self.choice = choice; self.skills = skills }
        public func validate() throws {
            guard Lemmings2Practice.tribes.indices.contains(choice), skills.count == 8,
                Set(skills).count == 8,
                skills.allSatisfy({ Lemmings2Runtime.Skill(rawValue: $0).map { $0 != .unused } == true })
                else { throw RunRecoveryError.invalid }
        }
    }
    public struct Input: Codable, Sendable {
        public enum Action: Codable, Equatable, Sendable {
            case assign(slot: Int, lemming: Int)
            case bonusSkill(slot: Int)
            case fan(x: Int, y: Int, active: Bool)
            case aim(x: Int, y: Int, held: Bool)
            case releasePointer
            case machine(x: Int, y: Int)
            case chain(x: Int, y: Int)
            case nuke
        }
        public let tick: Int
        public let action: Action
        public init(tick: Int, action: Action) { self.tick = tick; self.action = action }
    }
    public let progress: Lemmings2Campaign.Progress
    public let inputs: [Input]
    public var practice: Practice? = nil
    public init(progress: Lemmings2Campaign.Progress, inputs: [Input], practice: Practice? = nil) {
        self.progress = progress; self.inputs = inputs; self.practice = practice
    }
    public static func stateHash(_ game: Lemmings2Runtime, includeConfiguration: Bool = false) throws -> String {
        try stateHash(game, includeConfiguration: includeConfiguration, encodeFillStreams: true)
    }
    private static func stateHash(_ game: Lemmings2Runtime, includeConfiguration: Bool = false,
                                  encodeFillStreams: Bool) throws -> String {
        var digest = SHA256()
        for child in Mirror(reflecting: game).children {
            guard child.label != "soundEvents", child.label != "attemptScoring",
                  includeConfiguration || child.label != "configuration" else { continue }
            if child.label == "bonusSkillSlot", game.bonusSkillSlot == nil { continue }
            digest.update(data: Data((child.label ?? "").utf8))
            if encodeFillStreams, child.label == "fillStreams", let state = game.fillCheckpointState {
                digest.update(data: state)
            } else {
                digest.update(data: try RecoveryValueEncoding.data(child.value))
            }
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
    public func validate(tick: Int) throws {
        try practice?.validate()
        guard progress.version == 1, (0..<12).contains(progress.tribe), (0..<10).contains(progress.level),
            inputs.count <= 100_000, inputs.allSatisfy({ (0...tick).contains($0.tick) }),
            zip(inputs, inputs.dropFirst()).allSatisfy({ $0.tick <= $1.tick }) else { throw RunRecoveryError.invalid }
    }
    private static func absSafe(_ coordinate: Int) -> Bool { (-1_000_000...1_000_000).contains(coordinate) }
    public static func apply(_ input: Input, to game: inout Lemmings2Runtime) throws {
        guard game.tick == input.tick, !game.isComplete else { throw RunRecoveryError.invalid }
        switch input.action {
        case let .assign(slot, id): guard game.assign(slot: slot, to: id) else { throw RunRecoveryError.invalid }
        case let .bonusSkill(slot): guard game.grantBonusSkill(slot: slot) else { throw RunRecoveryError.invalid }
        case let .fan(x, y, active):
            guard absSafe(x), absSafe(y) else { throw RunRecoveryError.invalid }
            game.setFan(x: x, y: y, active: active)
        case let .aim(x, y, held):
            guard absSafe(x), absSafe(y) else { throw RunRecoveryError.invalid }
            game.setAim(x: x, y: y, held: held)
        case .releasePointer: game.releasePointerInput()
        case let .machine(x, y): guard absSafe(x), absSafe(y), game.moveMachine(x: x, y: y) else { throw RunRecoveryError.invalid }
        case let .chain(x, y): guard absSafe(x), absSafe(y), game.releaseChain(x: x, y: y) else { throw RunRecoveryError.invalid }
        case .nuke: guard !game.isNuking else { throw RunRecoveryError.invalid }; game.nuke()
        }
    }
    public func restore(initial: Lemmings2Runtime, checkpoint: RunRecovery) throws -> (Lemmings2Runtime, Lemmings2Runtime?, Int) {
        _ = try checkpoint.validated()
        guard try Self.stateHash(initial, includeConfiguration: true) == checkpoint.initialStateHash else { throw RunRecoveryError.differentGame }
        var game = try Self.replay(initial: initial, inputs: inputs, through: checkpoint.tick)
        if let use = checkpoint.extraSkillUse, let slot = game.bonusSkillSlot {
            guard game.configuration.skills.indices.contains(slot),
                  game.configuration.skills[slot].name.lowercased().replacingOccurrences(of: " ", with: "_") == use.skill else {
                throw RunRecoveryError.invalid
            }
        }
        var beforeNuke: Lemmings2Runtime?, beforeNukeCount = 0
        for (index, input) in inputs.enumerated() where input.tick <= checkpoint.tick {
            if case .nuke = input.action {
                beforeNuke = try Self.replay(initial: initial, inputs: Array(inputs.prefix(index)), through: input.tick)
                beforeNukeCount = index
            }
        }
        guard game.tick == checkpoint.tick, !game.isComplete else { throw RunRecoveryError.invalid }
        if try Self.stateHash(game) != checkpoint.stateHash {
            guard game.fillCheckpointState != nil,
                  try Self.stateHash(game, encodeFillStreams: false) == checkpoint.stateHash else {
                throw RunRecoveryError.invalid
            }
        }
        _ = game.drainSoundEvents()
        return (game, beforeNuke, beforeNukeCount)
    }
    /// Reconstructs the deterministic L2 state at a recorded tick.
    public static func replay(initial: Lemmings2Runtime, inputs: [Input], through tick: Int) throws -> Lemmings2Runtime {
        guard (0...120_000).contains(tick), inputs.count <= 100_000,
              inputs.allSatisfy({ (0...tick).contains($0.tick) }),
              zip(inputs, inputs.dropFirst()).allSatisfy({ $0.tick <= $1.tick }) else {
            throw RunRecoveryError.invalid
        }
        var game = initial
        for input in inputs {
            while game.tick < input.tick && !game.isComplete {
                game.step(); _ = game.drainSoundEvents()
            }
            try Self.apply(input, to: &game)
            _ = game.drainSoundEvents()
        }
        while game.tick < tick && !game.isComplete {
            game.step(); _ = game.drainSoundEvents()
        }
        guard game.tick == tick, !game.isComplete else { throw RunRecoveryError.invalid }
        _ = game.drainSoundEvents()
        return game
    }
}

public struct SequelFanRunRecovery: Codable, Sendable {
    public let packID: String
    public let levelIndex: Int
    public let population: Int

    public init(packID: String, levelIndex: Int, population: Int) {
        self.packID = packID
        self.levelIndex = levelIndex
        self.population = population
    }
}
