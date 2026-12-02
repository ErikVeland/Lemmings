import Foundation
import NxlvKit

/// Stores each validated pack revision as a local, immutable import.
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
            guard case let .file(name, data) = self, (name as NSString).pathExtension.lowercased() == "zip" else { return nil }
            return SequelFanSource.matching(archive: data)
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

    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public static func standard() -> Self {
        Self(directory: AppStorage.current().applicationSupport.appendingPathComponent("Sequel Fan Packs", isDirectory: true))
    }

    public func listings() -> [Listing] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return folders.compactMap { folder -> Listing? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("pack.json")),
                  let listing = try? JSONDecoder().decode(Listing.self, from: data),
                  listing.id == folder.lastPathComponent else { return nil }
            return listing
        }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func pack(id: String) throws -> SequelFanPack {
        guard id.hasPrefix("fan:sequel-"), id.utf8.allSatisfy({
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 58
        }) else { throw SequelFanPack.Failure.noLevels }
        let data = try Data(contentsOf: directory.appendingPathComponent(id).appendingPathComponent("source.plist"))
        let source = try PropertyListDecoder().decode(Source.self, from: data)
        let pack = try source.decode(known: source.known)
        guard pack.id == id else { throw SequelFanPack.Failure.noLevels }
        return pack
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
