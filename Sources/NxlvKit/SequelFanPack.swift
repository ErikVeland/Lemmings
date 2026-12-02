import CryptoKit
import Foundation

public struct SequelFanPack: Sendable {
    public static let maximumSourceBytes = 8 * 1024 * 1024
    public static let maximumMembers = 2048
    private static let maximumExpandedBytes = 32 * 1024 * 1024

    public struct Level: Sendable {
        public let path: String
        public let title: String
        public let number: Int?
        public let style: Int
        public let data: Data
        public let permanentObjects: Data?
        public let temporaryObjects: Data?
        public let missingObjects: [String]
        public let fingerprint: String
        public var isAvailable: Bool { missingObjects.isEmpty }
    }

    public enum Failure: Error, LocalizedError, Equatable {
        case noLevels
        case mixedEngines
        case invalidMember(String)
        case tooLarge
        case missingObjects([String])

        public var errorDescription: String? {
            switch self {
            case .noLevels: L10n.text("No Lemmings 2 or Lemmings 3 levels found.")
            case .mixedEngines: L10n.text("Import one game's levels at a time.")
            case let .invalidMember(name): L10n.text("Invalid or duplicate pack file: \(name)")
            case .tooLarge: L10n.text("This level pack exceeds the import limit.")
            case let .missingObjects(names): L10n.text("Missing or invalid object files: \(names.joined(separator: ", "))")
            }
        }
    }

    public let id: String
    public let title: String
    public let engine: LevelSourceEngine
    public let levels: [Level]

    public init(name: String, data: Data, displayTitle: String? = nil, levelTitles: [Int: String] = [:],
                excludedSlots: Set<Int> = []) throws {
        guard data.count <= Self.maximumSourceBytes else { throw Failure.tooLarge }
        let file = name as NSString
        if file.pathExtension.lowercased() == "zip" {
            let archive = try ZipArchive(data: data)
            guard archive.members.count <= Self.maximumMembers else { throw Failure.tooLarge }
            var files: [String: Data] = [:]
            var bytes = 0
            for member in archive.members where Self.isLevelFile(member.name) {
                try Task.checkCancellation()
                guard !member.isSymbolicLink, files[member.name] == nil else { throw Failure.invalidMember(member.name) }
                guard member.uncompressedSize <= Self.maximumExpandedBytes - bytes else { throw Failure.tooLarge }
                files[member.name] = try archive.contents(of: member)
                bytes += member.uncompressedSize
            }
            try self.init(title: displayTitle ?? file.deletingPathExtension, files: files,
                          levelTitles: levelTitles, excludedSlots: excludedSlots)
        } else {
            try self.init(title: displayTitle ?? file.deletingPathExtension, files: [name: data])
        }
    }

    public init(title: String, files: [String: Data], levelTitles: [Int: String] = [:],
                excludedSlots: Set<Int> = []) throws {
        guard files.count <= Self.maximumMembers else { throw Failure.tooLarge }
        var indexed: [String: Data] = [:]
        var bytes = 0
        for (name, data) in files where Self.isLevelFile(name) {
            try Task.checkCancellation()
            let parts = name.split(separator: "/", omittingEmptySubsequences: false)
            let key = name.uppercased()
            guard !name.contains("\\"), !name.contains("\0"),
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  indexed[key] == nil else { throw Failure.invalidMember(name) }
            guard data.count <= ZipArchive.maximumMemberSize, data.count <= Self.maximumExpandedBytes - bytes else {
                throw Failure.tooLarge
            }
            indexed[key] = data
            bytes += data.count
        }

        var found: [(engine: LevelSourceEngine, level: Level)] = []
        for path in files.keys.sorted(by: { $0.uppercased() < $1.uppercased() }) {
            try Task.checkCancellation()
            let file = (path as NSString).lastPathComponent as NSString
            guard file.pathExtension.lowercased() == "dat", file.uppercased != "SAVE.DAT",
                  let data = indexed[path.uppercased()] else { continue }
            let stem = file.deletingPathExtension
            let number = stem.uppercased().hasPrefix("LEVEL") ? Int(stem.dropFirst(5)) : nil
            if data.starts(with: Data("FORM".utf8)) || data.starts(with: Data("GSCM".utf8)) {
                guard let level = try? Lemmings2Level(data: data),
                      Lemmings2Campaign.styleNames.indices.contains(level.style) else { continue }
                found.append((.lemmings2, Level(path: path, title: level.title.isEmpty ? stem : level.title,
                    number: number, style: level.style, data: data, permanentObjects: nil,
                    temporaryObjects: nil, missingObjects: [], fingerprint: level.fingerprint)))
            } else if let number, !excludedSlots.contains(number), (0...999).contains(number), (30...64).contains(data.count),
                      let level = try? Lemmings3Level(data: data), (1...3).contains(level.style),
                      [4, 5, 10].contains(level.lemmingStyle) {
                let directory = (path as NSString).deletingLastPathComponent.uppercased()
                let prefix = directory.isEmpty ? "" : directory + "/"
                let permanentName = String(format: "PERM%03d.OBS", level.permanentObjectsReference)
                let temporaryName = String(format: "TEMP%03d.OBS", level.temporaryObjectsReference)
                let permanent = Self.objectData(indexed[prefix + permanentName])
                let temporary = Self.objectData(indexed[prefix + temporaryName])
                let missing = [(permanentName, permanent), (temporaryName, temporary)].compactMap {
                    $0.1 == nil ? $0.0 : nil
                }
                found.append((.lemmings3, Level(path: path, title: levelTitles[number] ?? L10n.text("Level \(number)"),
                    number: number, style: level.style, data: data, permanentObjects: permanent,
                    temporaryObjects: temporary, missingObjects: missing,
                    fingerprint: Self.digest([data, permanent, temporary]))))
            }
        }
        guard let first = found.first else { throw Failure.noLevels }
        guard found.allSatisfy({ $0.engine == first.engine }) else { throw Failure.mixedEngines }
        engine = first.engine
        levels = found.map(\.level)
        if levels.count == 1 && engine == .lemmings2 {
            id = "fan:sequel-l2-" + first.level.fingerprint
        } else {
            let parts = levels.flatMap { [Data($0.path.uppercased().utf8), Data($0.fingerprint.utf8)] }
            id = "fan:sequel-" + engine.rawValue + "-" + Self.digest(parts)
        }
        self.title = title
    }

    private static func isLevelFile(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return ext == "dat" || ext == "obs"
    }

    private static func objectData(_ candidate: Data?) -> Data? {
        guard let candidate, (try? Lemmings3Objects(data: candidate)) != nil else { return nil }
        return candidate
    }

    private static func digest(_ parts: [Data?]) -> String {
        var hash = SHA256()
        for part in parts {
            hash.update(data: Data((part.map { String($0.count) } ?? "-").utf8))
            hash.update(data: Data([0]))
            if let part { hash.update(data: part) }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
