import Foundation

/// Saves small JSON documents with a validated backup.
///
/// Each save keeps the last good copy beside the new one. A load that finds a
/// damaged file falls back to that copy, and it keeps the damaged file for
/// inspection instead of deleting it.
public struct MobileStorage: Sendable {
    public let directory: URL
    private let defaultsKey: String?
    private let defaults: @Sendable () -> UserDefaults

    public init(directory: URL) { self.init(directory: directory, defaultsKey: nil) }

    init(directory: URL, defaultsKey: String?, defaults: @escaping @Sendable () -> UserDefaults = { .standard }) {
        self.directory = directory; self.defaultsKey = defaultsKey
        self.defaults = defaults
    }

    public static var localDirectory: FileManager.SearchPathDirectory {
        #if os(tvOS)
        .cachesDirectory
        #else
        .applicationSupportDirectory
        #endif
    }

    /// The folder for one player's collections.
    public static func standard(profile: String) -> MobileStorage {
        let base = FileManager.default.urls(for: localDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ultimate Lemmings/Mobile", isDirectory: true)
        #if os(tvOS)
        let key: String? = profile == "_players" ? "tv.mobile.players" : nil
        #else
        let key: String? = nil
        #endif
        let unsafe = profile.isEmpty || profile == "." || profile == ".." || profile.contains("/") || profile.contains("\\") || profile.contains("\0")
        let component = unsafe ? "encoded-" + Data(profile.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_") : profile
        return MobileStorage(directory: base.appendingPathComponent(component, isDirectory: true), defaultsKey: key)
    }

    private func main(_ name: String) -> URL { directory.appendingPathComponent(name + ".json") }
    private func backup(_ name: String) -> URL { directory.appendingPathComponent(name + ".json.bak") }

    private struct Document<Value> {
        let bytes: Data
        let value: Value?
    }

    private struct Header: Decodable {
        let version: Int?
        let schemaVersion: Int?
    }

    private func decode<T: Decodable>(_ type: T.Type, data: Data) throws -> Document<T> {
        let decoder = JSONDecoder()
        // A decoder can ignore new keys in an otherwise compatible document.
        if let header = try? decoder.decode(Header.self, from: data),
           (header.schemaVersion ?? 1) > 1 || (header.version ?? 1) > 1 {
            throw MobileCheckpointError.version
        }
        do { return Document(bytes: data, value: try decoder.decode(type, from: data)) }
        catch MobileCheckpointError.version { throw MobileCheckpointError.version }
        catch { return Document(bytes: data, value: nil) }
    }

    private func read<T: Decodable>(_ type: T.Type, at url: URL) throws -> Document<T>? {
        let bytes: Data
        do { bytes = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        return try decode(type, data: bytes)
    }

    private func roster<T: Decodable>(_ type: T.Type, name: String) throws -> Document<T>? {
        guard let defaultsKey, let stored = defaults().object(forKey: defaultsKey + "." + name) else { return nil }
        guard let bytes = stored as? Data else { throw CocoaError(.fileReadCorruptFile) }
        return try decode(type, data: bytes)
    }

    private func preserve(_ bytes: Data, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let evidence = directory.appendingPathComponent(name + ".invalid-" + UUID().uuidString + ".json")
        try bytes.write(to: evidence, options: .atomic)
    }

    /// Reads a saved document for a summary without recovering or changing any files.
    public func readOnly<T: Codable>(_ type: T.Type, name: String) -> T? {
        try? loadChecked(type, name: name, recover: false)
    }

    public func load<T: Codable>(_ type: T.Type, name: String) -> T? {
        try? loadChecked(type, name: name)
    }

    /// Only a missing document returns nil. Read and recovery errors stop migration.
    public func loadChecked<T: Codable>(_ type: T.Type, name: String) throws -> T? {
        try loadChecked(type, name: name, recover: true)
    }

    private func loadChecked<T: Codable>(_ type: T.Type, name: String, recover: Bool) throws -> T? {
        let stored = try roster(type, name: name)
        if let value = stored?.value { return value }
        let primary = try read(type, at: main(name))
        let source = primary?.value == nil ? try read(type, at: backup(name)) : primary
        guard let source, let value = source.value else {
            if stored != nil || primary != nil || source != nil { throw CocoaError(.fileReadCorruptFile) }
            return nil
        }
        guard recover else { return value }
        if let stored { try preserve(stored.bytes, name: name) }
        if let primary, primary.value == nil {
            try preserve(primary.bytes, name: name)
            try source.bytes.write(to: main(name), options: .atomic)
        }
        if stored != nil, let defaultsKey { defaults().set(source.bytes, forKey: defaultsKey + "." + name) }
        return value
    }

    public func save<T: Codable>(_ value: T, name: String) throws {
        let data = try JSONEncoder().encode(value)
        // Keep only the small roster/session metadata in TV defaults. Large saves stay in caches.
        if defaultsKey != nil {
            guard data.count <= 128 * 1_024 else { throw CocoaError(.fileWriteOutOfSpace) }
        }
        // Check all copies before changing any of them. A read error leaves every copy in place.
        let copies = try [roster(T.self, name: name), read(T.self, at: main(name)),
                          read(T.self, at: backup(name))].compactMap { $0 }
        let previous = copies.first { $0.value != nil }
        guard copies.isEmpty || previous != nil else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for copy in copies where copy.value == nil { try preserve(copy.bytes, name: name) }
        try (previous?.bytes ?? data).write(to: backup(name), options: .atomic)
        try data.write(to: main(name), options: .atomic)
        if let defaultsKey { defaults().set(data, forKey: defaultsKey + "." + name) }
    }

    /// Reads a document, importing an older copy from app defaults the first time.
    public func loadMigrating<T: Codable>(_ type: T.Type, name: String, defaults: UserDefaults, legacyKey: String) -> T? {
        do {
            if let value = try loadChecked(type, name: name) { return value }
        } catch { return nil }
        guard let data = defaults.data(forKey: legacyKey),
              let value = try? decode(type, data: data).value else { return nil }
        // Retain the defaults copy for older builds, including when the file save fails.
        try? save(value, name: name)
        return value
    }
}

public struct MobileProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var portrait: Int

    public init(id: String, name: String, portrait: Int = 0) {
        self.id = id; self.name = name; self.portrait = max(0, min(7, portrait))
    }

    private enum CodingKeys: String, CodingKey { case id, name, portrait }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(String.self, forKey: .id),
                  name: try values.decode(String.self, forKey: .name),
                  portrait: try values.decodeIfPresent(Int.self, forKey: .portrait) ?? 0)
    }
}

/// The players on this device. Each keeps their own collections and progress.
public struct MobileProfiles: Codable, Equatable, Sendable {
    public static let defaultID = "default"
    public static let maximum = 8

    public private(set) var players: [MobileProfile]
    public private(set) var activeID: String

    public init() {
        players = [MobileProfile(id: Self.defaultID, name: "Player 1")]
        activeID = Self.defaultID
    }

    private enum CodingKeys: String, CodingKey { case players, activeID }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        players = try values.decode([MobileProfile].self, forKey: .players)
        activeID = try values.decode(String.self, forKey: .activeID)
        guard Self.validRoster(players, active: activeID) else { throw CocoaError(.fileReadCorruptFile) }
    }

    private static func validRoster(_ players: [MobileProfile], active: String) -> Bool {
        guard (1...maximum).contains(players.count) else { return false }
        let ids = Set(players.map(\.id))
        return ids.count == players.count && !ids.contains("") && ids.contains(active)
    }

    public var active: MobileProfile { players.first { $0.id == activeID } ?? players[0] }

    /// Appended to a storage key. The first player keeps the original keys, so existing data stays theirs.
    public static func suffix(for id: String) -> String { id == defaultID ? "" : "." + id }
    public var suffix: String { Self.suffix(for: active.id) }

    private static func clean(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((trimmed.isEmpty ? "Player" : trimmed).prefix(20))
    }

    @discardableResult
    public mutating func add(name: String, id: String = UUID().uuidString.lowercased()) -> String? {
        guard !id.isEmpty, players.count < Self.maximum, !players.contains(where: { $0.id == id }) else { return nil }
        players.append(MobileProfile(id: id, name: Self.clean(name)))
        return id
    }

    public mutating func rename(_ id: String, to name: String) {
        guard let index = players.firstIndex(where: { $0.id == id }) else { return }
        players[index].name = Self.clean(name)
    }

    public mutating func setPortrait(_ id: String, to portrait: Int) {
        guard let index = players.firstIndex(where: { $0.id == id }) else { return }
        players[index].portrait = max(0, min(7, portrait))
    }

    public mutating func select(_ id: String) {
        if players.contains(where: { $0.id == id }) { activeID = id }
    }
    public mutating func importCloudProfiles(_ profiles: [MobileProfile], active: String) {
        guard Self.validRoster(profiles, active: active) else { return }
        players = profiles; activeID = active
    }

    /// Removes a player. The last player cannot be removed.
    public mutating func delete(_ id: String) {
        guard players.count > 1, let index = players.firstIndex(where: { $0.id == id }) else { return }
        players.remove(at: index)
        if activeID == id { activeID = players[0].id }
    }
}
