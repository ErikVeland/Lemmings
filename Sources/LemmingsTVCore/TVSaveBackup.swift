import Foundation
import LemmingsMobileCore
import NxlvKit

/// A portable off-device copy of TV saves; commercial content and credentials are excluded.
public struct TVSaveBackup: Codable, Sendable {
    public static let maximumBytes = 64 * 1_024 * 1_024
    private static let namespaces = ["Mobile", "Playlists", "Arcade", "Arcade Preview", "iOS/Checkpoints"]
    public var version = 1
    public let files: [String: Data]
    public let preferences: [String: Data]

    public init(files: [String: Data], preferences: [String: Data]) {
        self.files = files; self.preferences = preferences
    }

    private static func allowedFile(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.count <= 20 && parts.allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains(":") && !$0.contains("\0")
        } && namespaces.contains { path.hasPrefix($0 + "/") }
            && ["json", "backup", "bak"].contains(URL(fileURLWithPath: path).pathExtension)
    }

    private static func allowedPreference(_ key: String) -> Bool {
        key.hasPrefix("mobile.completed.") || [MobileSettings.defaultsKey, TVPreferences.inputDefaultsKey,
            "tv.mobile.players.players", "tv.mobile.players.hotseat", "tv.localState",
            TVFrontendMigration.metadataKey, TVFrontendMigration.checkpointKey,
            TVMobileMigration.completionKey].contains(key)
    }

    public func validated() throws -> Self {
        guard version == 1, files.count <= 2_000, preferences.count <= 10_000,
              files.keys.allSatisfy(Self.allowedFile), preferences.keys.allSatisfy(Self.allowedPreference),
              files.values.reduce(0, { $0 + $1.count }) + preferences.values.reduce(0, { $0 + $1.count }) <= Self.maximumBytes else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for (key, data) in preferences {
            guard let wrapper = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let value = wrapper["value"] else { throw CocoaError(.fileReadCorruptFile) }
            if key == "tv.mobile.players.players" {
                guard let profileData = value as? Data else { throw CocoaError(.fileReadCorruptFile) }
                try Self.validateProfiles(profileData)
            }
        }
        for path in ["Mobile/_players/players.json", "Mobile/_players/players.json.bak"] {
            if let data = files[path] { try Self.validateProfiles(data) }
        }
        return self
    }

    private static func validateProfiles(_ data: Data) throws {
        let profiles = try JSONDecoder().decode(MobileProfiles.self, from: data)
        let ids = Set(profiles.players.map(\.id))
        guard !ids.isEmpty, ids.count == profiles.players.count, ids.count <= MobileProfiles.maximum,
              ids.contains(profiles.activeID) else { throw CocoaError(.fileReadCorruptFile) }
    }

    public func encoded() throws -> Data {
        let data = try JSONEncoder().encode(validated())
        guard data.count <= Self.maximumBytes else { throw MobileCheckpointError.tooLarge }
        return data
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw MobileCheckpointError.tooLarge }
        return try JSONDecoder().decode(Self.self, from: data).validated()
    }

    @MainActor public static func capture(root: URL, defaults: UserDefaults) throws -> Self {
        try capture(root: root, preferences: capturePreferences(defaults: defaults))
    }

    @MainActor public static func capturePreferences(defaults: UserDefaults) throws -> [String: Data] {
        var preferences: [String: Data] = [:]
        for (key, value) in defaults.dictionaryRepresentation() where allowedPreference(key) {
            preferences[key] = try PropertyListSerialization.data(fromPropertyList: ["value": value], format: .binary, options: 0)
        }
        return preferences
    }

    public static func capture(root: URL, preferences: [String: Data]) throws -> Self {
        let root = root.resolvingSymlinksInPath()
        var files: [String: Data] = [:]
        let manager = FileManager.default
        for namespace in namespaces {
            let folder = root.appendingPathComponent(namespace)
            guard let enumerator = manager.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) else { continue }
            for case let url as URL in enumerator {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
                guard values.isRegularFile == true else { continue }
                // Foundation may enumerate /private/var for a root expressed as /var.
                let path = namespace + "/" + url.pathComponents.suffix(enumerator.level).joined(separator: "/")
                guard allowedFile(path) else { continue }
                guard (values.fileSize ?? maximumBytes + 1) <= maximumBytes else { throw MobileCheckpointError.tooLarge }
                files[path] = try Data(contentsOf: url)
                guard files.count <= 2_000, files.values.reduce(0, { $0 + $1.count }) <= maximumBytes else { throw MobileCheckpointError.tooLarge }
            }
        }
        return try Self(files: files, preferences: preferences).validated()
    }

    private struct RestoreJournal: Codable {
        let id: UUID
        let folders: Set<String>
        let originals: Set<String>
        let preferenceKeys: Set<String>
        let previousPreferences: [String: Data]

        static func file(in root: URL) -> URL { root.appendingPathComponent("pending-tv-restore-v1.json") }
        func staging(in root: URL) -> URL { root.appendingPathComponent("TVRestore-" + id.uuidString) }
        func backup(in root: URL) -> URL { root.appendingPathComponent("TVBeforeRestore-" + id.uuidString) }
    }

    private static func directoryExists(_ url: URL) throws -> Bool {
        do {
            let properties = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard properties.isDirectory == true, properties.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
    }

    /// An unreadable journal also blocks access to the household.
    public static func hasInterruptedRestore(root: URL) -> Bool {
        do {
            _ = try RestoreJournal.file(in: root).resourceValues(forKeys: [.isRegularFileKey])
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
        catch { return true }
    }

    /// Run before migration so the TV never opens half of a restored household.
    @MainActor public static func recoverInterruptedRestore(root: URL, defaults: UserDefaults) throws {
        try recoverInterruptedRestore(root: root, defaults: defaults, move: FileManager.default.moveItem(at:to:))
    }

    @MainActor private static func recoverInterruptedRestore(root: URL, defaults: UserDefaults,
                                                              move: (URL, URL) throws -> Void) throws {
        let file = RestoreJournal.file(in: root)
        let data: Data
        do { data = try Data(contentsOf: file) }
        catch CocoaError.fileReadNoSuchFile { return }
        let journal = try JSONDecoder().decode(RestoreJournal.self, from: data)
        guard journal.folders.isSubset(of: namespaces), journal.originals.isSubset(of: journal.folders),
              journal.preferenceKeys.allSatisfy(allowedPreference),
              journal.previousPreferences.keys.allSatisfy(journal.preferenceKeys.contains) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let manager = FileManager.default
        let backup = journal.backup(in: root), staging = journal.staging(in: root)
        do {
            _ = try directoryExists(backup)
            _ = try directoryExists(staging)
            for name in journal.folders.sorted().reversed() {
                let destination = root.appendingPathComponent(name)
                let previous = backup.appendingPathComponent(name)
                let incoming = staging.appendingPathComponent(name)
                for folder in [destination, previous, incoming] { _ = try directoryExists(folder.deletingLastPathComponent()) }
                let saved = try directoryExists(previous)
                let installed = try directoryExists(destination)
                if journal.originals.contains(name), !saved {
                    // The old folder is still live or a previous retry restored it.
                    guard installed else { throw CocoaError(.fileReadNoSuchFile) }
                    continue
                }
                if installed {
                    try manager.createDirectory(at: incoming.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try move(destination, incoming)
                }
                if saved { try move(previous, destination) }
            }
            for key in journal.preferenceKeys {
                if let value = journal.previousPreferences[key] {
                    defaults.set(try preference(value), forKey: key)
                } else { defaults.removeObject(forKey: key) }
            }
            try manager.removeItem(at: file)
            try? manager.removeItem(at: staging)
        } catch { throw BYOIntegrationError.rollbackFailed(backup.path) }
    }

    private static func preference(_ data: Data) throws -> Any {
        guard let wrapper = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let value = wrapper["value"] else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    /// Stages all files before replacing save folders, and retains the previous folders.
    @MainActor public func restore(root: URL, defaults: UserDefaults) throws {
        try restore(root: root, defaults: defaults, move: FileManager.default.moveItem(at:to:))
    }

    @MainActor func restore(root: URL, defaults: UserDefaults, move: (URL, URL) throws -> Void) throws {
        try Self.recoverInterruptedRestore(root: root, defaults: defaults)
        let archive = try validated()
        let manager = FileManager.default
        var decoded: [String: Any] = [:]
        for (key, data) in archive.preferences {
            decoded[key] = try Self.preference(data)
        }
        for name in ["players", "hotseat"] {
            let key = "tv.mobile.players." + name
            if decoded[key] == nil {
                let path = "Mobile/_players/" + name + ".json"
                for candidate in [path, path + ".bak"] {
                    guard let data = archive.files[candidate] else { continue }
                    if name == "players" {
                        guard (try? Self.validateProfiles(data)) != nil else { continue }
                    } else {
                        guard (try? JSONDecoder().decode(MobileHotSeatStore.self, from: data)) != nil else { continue }
                    }
                    decoded[key] = data
                    break
                }
            }
        }
        let affected = Set(Self.namespaces.filter { name in archive.files.keys.contains { $0.hasPrefix(name + "/") } })
        let existing = try affected.filter { name in
            let destination = root.appendingPathComponent(name)
            _ = try Self.directoryExists(destination.deletingLastPathComponent())
            return try Self.directoryExists(destination)
        }
        let journal = RestoreJournal(id: UUID(), folders: affected, originals: existing, preferenceKeys: Set(decoded.keys),
            previousPreferences: try Self.capturePreferences(defaults: defaults).filter { decoded[$0.key] != nil })
        let file = RestoreJournal.file(in: root)
        let staging = journal.staging(in: root), previous = journal.backup(in: root)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { if !manager.fileExists(atPath: file.path) { try? manager.removeItem(at: staging) } }
        for (path, data) in archive.files {
            let target = staging.appendingPathComponent(path)
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        }
        try JSONEncoder().encode(journal).write(to: file, options: .atomic)
        do {
            for namespace in affected.sorted() {
                let incoming = staging.appendingPathComponent(namespace)
                let destination = root.appendingPathComponent(namespace)
                let old = previous.appendingPathComponent(namespace)
                if existing.contains(namespace) {
                    try manager.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try move(destination, old)
                }
                try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try move(incoming, destination)
            }
            for (key, value) in decoded { defaults.set(value, forKey: key) }
            try manager.removeItem(at: file)
        } catch {
            try Self.recoverInterruptedRestore(root: root, defaults: defaults, move: move)
            throw error
        }
    }
}
