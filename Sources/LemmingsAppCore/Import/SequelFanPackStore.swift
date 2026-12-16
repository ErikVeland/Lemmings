import CryptoKit
import Foundation
import NxlvKit

/// Reads shipped and restored packs in place. Only player imports use local storage.
public struct SequelFanPackStore: Sendable {
    public struct Listing: Codable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let engine: LevelSourceEngine
        public let levelCount: Int
        public let creator: String?
        public let sourcePage: URL?
    }

    private enum Source: Codable {
        case file(name: String, data: Data)
        case folder(title: String, files: [String: Data])

        var known: SequelFanSource? {
            guard case let .file(_, data) = self else { return nil }
            return SequelFanSource.matching(data: data)
        }

        func decode(known: SequelFanSource?) throws -> SequelFanPack {
            switch self {
            case let .file(name, data):
                try SequelFanPack(name: name, data: data, displayTitle: known?.title,
                                 levelTitles: known?.levelTitles(in: data) ?? [:], excludedSlots: known?.stockSlots ?? [])
            case let .folder(title, files): try SequelFanPack(title: title, files: files)
            }
        }
    }

    private struct RestorationCatalogue: Decodable {
        let schemaVersion: Int
        let packs: [RestorationEntry]
    }

    private struct RestorationEntry: Decodable {
        let file: String
        let sha256: String
        let sourceSHA256: String
        let id: String
        let levelCount: Int

        var source: SequelFanSource? { SequelFanSource.catalogue.first { $0.sourceHash == sourceSHA256 } }
        var listing: Listing? {
            guard let source, file == sourceSHA256 + ".zip", sha256.count == 64, levelCount > 0,
                  levelCount <= SequelFanPack.maximumMembers, Self.safeID(id) else { return nil }
            return .init(id: id, title: source.title, engine: source.engine, levelCount: levelCount,
                         creator: source.creator, sourcePage: source.page)
        }

        private static func safeID(_ value: String) -> Bool {
            value.hasPrefix("fan:sequel-") && value.count <= 120 && value.utf8.allSatisfy {
                (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 58
            }
        }
    }

    public static let restorationFolder = "SequelFanPacks"
    public let directory: URL
    private let catalogues: [URL]

    public init(directory: URL, restoration: URL? = nil, bundled: URL? = nil) {
        self.directory = directory
        catalogues = [bundled, restoration].compactMap { $0 }
    }

    private func restoredEntries(in restoration: URL) throws -> [RestorationEntry] {
        let index = restoration.appendingPathComponent("catalogue.json")
        let data = try Self.read(index, maximum: 128 * 1024)
        let catalogue = try JSONDecoder().decode(RestorationCatalogue.self, from: data)
        guard catalogue.schemaVersion == 1, !catalogue.packs.isEmpty,
              catalogue.packs.count <= SequelFanSource.catalogue.count,
              Set(catalogue.packs.map(\.id)).count == catalogue.packs.count,
              Set(catalogue.packs.map(\.file)).count == catalogue.packs.count,
              catalogue.packs.allSatisfy({ $0.listing != nil }) else { throw SequelFanPack.Failure.noLevels }
        return catalogue.packs
    }

    /// Validate a conversion payload before activating its original game data.
    static func validateRestoration(in restoration: URL) throws -> Int {
        let store = Self(directory: restoration, restoration: restoration)
        let entries = try store.restoredEntries(in: restoration)
        let actual = try FileManager.default.contentsOfDirectory(atPath: restoration.path)
        guard Set(actual) == Set(entries.map(\.file) + ["catalogue.json"]) else {
            throw SequelFanPack.Failure.noLevels
        }
        for entry in entries { _ = try store.restoredPack(entry, in: restoration) }
        return actual.count
    }

    private func restoredPack(_ entry: RestorationEntry, in restoration: URL) throws -> SequelFanPack {
        guard let source = entry.source, let listing = entry.listing else {
            throw SequelFanPack.Failure.noLevels
        }
        let file = restoration.appendingPathComponent(entry.file)
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw SequelFanPack.Failure.noLevels }
        let data = try Self.read(file, maximum: SequelFanPack.maximumSourceBytes)
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == entry.sha256 else {
            throw SequelFanPack.Failure.noLevels
        }
        let pack = try SequelFanPack(name: entry.file, data: data, displayTitle: source.title,
            levelTitles: source.levelTitles(in: data), excludedSlots: source.stockSlots)
        guard pack.id == listing.id, pack.engine == listing.engine, pack.levels.count == listing.levelCount else {
            throw SequelFanPack.Failure.noLevels
        }
        return pack
    }

    public static func standard() -> Self {
        Self(directory: AppStorage.current().applicationSupport.appendingPathComponent("Sequel Fan Packs", isDirectory: true),
             restoration: GameResources.hasRestoredOriginalAssets ? GameResources.directory(restorationFolder) : nil,
             bundled: Bundle.main.resourceURL?.appendingPathComponent(restorationFolder, isDirectory: true))
    }

    public func listings() -> [Listing] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let local = folders.compactMap { folder -> Listing? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("pack.json")),
                  let listing = try? JSONDecoder().decode(Listing.self, from: data),
                  listing.id == folder.lastPathComponent else { return nil }
            return listing
        }
        var seen = Set(local.map(\.id))
        var result = local
        for folder in catalogues {
            guard let entries = try? restoredEntries(in: folder) else { continue }
            result += entries.compactMap(\.listing).filter { seen.insert($0.id).inserted }
        }
        return result.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func pack(id: String) throws -> SequelFanPack {
        guard id.hasPrefix("fan:sequel-"), id.utf8.allSatisfy({
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 58
        }) else { throw SequelFanPack.Failure.noLevels }
        let local = directory.appendingPathComponent(id).appendingPathComponent("source.plist")
        do {
            let data = try Data(contentsOf: local)
            let source = try PropertyListDecoder().decode(Source.self, from: data)
            let pack = try source.decode(known: source.known)
            guard pack.id == id else { throw SequelFanPack.Failure.noLevels }
            return pack
        } catch {
            var failure = error
            for folder in catalogues {
                guard let entry = try? restoredEntries(in: folder).first(where: { $0.id == id }) else { continue }
                do { return try restoredPack(entry, in: folder) }
                catch { failure = error }
            }
            throw failure
        }
    }

    @discardableResult
    public func install(from url: URL) throws -> Listing {
        let manager = FileManager.default
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
        guard values.isSymbolicLink != true else { throw SequelFanPack.Failure.invalidMember(url.lastPathComponent) }
        let source: Source
        if values.isDirectory == true {
            guard let walker = manager.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                   options: .skipsHiddenFiles) else { throw CocoaError(.fileReadUnknown) }
            var files: [String: Data] = [:]
            var entries = 0
            var remaining = SequelFanPack.maximumSourceBytes * 4
            let rootDepth = url.standardizedFileURL.pathComponents.count
            for case let item as URL in walker {
                try Task.checkCancellation()
                entries += 1
                guard entries <= SequelFanPack.maximumMembers else { throw SequelFanPack.Failure.tooLarge }
                let itemValues = try item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard itemValues.isSymbolicLink != true else { throw SequelFanPack.Failure.invalidMember(item.lastPathComponent) }
                guard itemValues.isRegularFile == true,
                      ["dat", "obs"].contains(item.pathExtension.lowercased()) else { continue }
                let bytes = try Self.read(item, maximum: min(remaining, ZipArchive.maximumMemberSize))
                let path = item.standardizedFileURL.pathComponents.dropFirst(rootDepth).joined(separator: "/")
                files[path] = bytes
                remaining -= bytes.count
            }
            source = .folder(title: url.lastPathComponent, files: files)
        } else {
            guard values.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
            source = .file(name: url.lastPathComponent, data: try Self.read(url, maximum: SequelFanPack.maximumSourceBytes))
        }
        let known = source.known
        let pack = try source.decode(known: known)
        let listing = Listing(id: pack.id, title: pack.title, engine: pack.engine, levelCount: pack.levels.count,
                              creator: known?.creator, sourcePage: known?.page)
        let installed = directory.appendingPathComponent(pack.id, isDirectory: true)
        if let existing = self.listings().first(where: { $0.id == pack.id }), (try? self.pack(id: pack.id)) != nil {
            return existing
        }

        let stage = directory.appendingPathComponent("." + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: stage) }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(source).write(to: stage.appendingPathComponent("source.plist"))
        try JSONEncoder().encode(listing).write(to: stage.appendingPathComponent("pack.json"))
        do {
            try manager.moveItem(at: stage, to: installed)
        } catch {
            if let existing = self.listings().first(where: { $0.id == pack.id }),
               (try? self.pack(id: pack.id)) != nil { return existing }
            throw error
        }
        return listing
    }

    private static func read(_ url: URL, maximum: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximum + 1) ?? Data()
        guard data.count <= maximum else { throw SequelFanPack.Failure.tooLarge }
        return data
    }
}
