import Foundation
import NxlvKit

// Writes the decoded data of every bundled Classic level as JSON, keyed by the
// same catalogue identity as Artifacts/ClassicProgression/audit.json.
// It mirrors FanLevelLibrary's member rules but needs only NxlvKit.
// Nothing is simulated and no progress is recorded.

struct ExportedLevel: Encodable {
    let packID: String
    let levelID: String
    let pack: String
    let official: Bool
    let rank: String?
    let level: ClassicLevel
}

enum Zip {
    static func run(_ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
    static func names(_ pack: URL) -> [String] {
        guard let data = run(["-Z1", pack.path]) else { return [] }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
    }
    static func member(_ name: String, in pack: URL, names: [String]) -> Data? {
        // unzip treats members as patterns; duplicates would concatenate records.
        guard names.filter({ $0 == name }).count == 1 else { return nil }
        let literal = name.reduce(into: "") { out, c in
            if "*?[]\\".contains(c) { out.append("\\") }
            out.append(c)
        }
        return run(["-p", pack.path, literal])
    }
}

func catalogueID(_ pack: URL) -> String {
    let name = pack.lastPathComponent
    let prefix = name.prefix { $0.isNumber }
    if name.dropFirst(prefix.count).first == "-", let id = Int(prefix) { return "lldb-\(id)" }
    return "file-" + name.lowercased()
}

func displayName(_ pack: URL) -> String {
    let stem = pack.deletingPathExtension().lastPathComponent
    return String(stem.drop { $0.isNumber }.drop { $0 == "-" }).replacingOccurrences(of: "-", with: " ")
}

func singleLevel(_ raw: Data, name: String) throws -> ClassicLevel {
    if name.lowercased().hasSuffix(".lvl") || (raw.count == ClassicLevel.recordSize && raw.prefix(32).contains(0)) {
        return try FanLevelReader.level(fromLVL: raw)
    }
    let text = String(data: raw, encoding: .utf8) ?? (String(data: raw, encoding: .isoLatin1) ?? String(decoding: raw, as: UTF8.self))
    return try FanLevelReader.level(fromINI: text, includeSteel: true,
                                    preserveTerrainCoordinates: false, preserveObjectCoordinates: false)
}

@main struct ExportClassicLevels {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else {
            print("Usage: ExportClassicLevels RESOURCES OUTPUT_JSON")
            return
        }
        let resources = URL(fileURLWithPath: args[1]).standardizedFileURL
        let ports = resources.appendingPathComponent("Ports")
        var rows: [ExportedLevel] = []
        var problems: [String] = []

        var seen: Set<String> = []
        let roots = (try? FileManager.default.contentsOfDirectory(at: ports, includingPropertiesForKeys: nil)) ?? []
        for root in roots.sorted(by: { $0.path < $1.path }) {
            guard let set = try? ClassicDataSet.detect(directory: root), set.kind != .scanned,
                  set.title != nil, seen.insert(set.identifierKey).inserted else { continue }
            for (index, item) in set.campaign.levels.enumerated() {
                rows.append(.init(packID: set.identifierKey,
                    levelID: "\(index):\(item.rank):\(item.number):\(item.archiveFile):\(item.archiveSection)",
                    pack: set.name, official: true, rank: item.rank, level: item.level))
            }
        }

        let folder = resources.appendingPathComponent("LevelPacks")
        let packs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "zip" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for pack in packs {
            let names = Zip.names(pack)
            let packID = "fan:" + catalogueID(pack)
            var slotMap: [String: [Int]] = [:]
            if names.contains("classic-section-slots.json"),
               let raw = Zip.member("classic-section-slots.json", in: pack, names: names) {
                slotMap = (try? JSONDecoder().decode([String: [Int]].self, from: raw)) ?? [:]
            }
            for name in names {
                let lower = name.lowercased()
                let base = (name as NSString).lastPathComponent.lowercased()
                if lower.hasSuffix(".lvl") || (lower.hasSuffix(".ini") && !lower.hasSuffix("levelpack.ini")) {
                    guard let raw = Zip.member(name, in: pack, names: names),
                          let level = try? singleLevel(raw, name: name) else { continue }
                    rows.append(.init(packID: packID, levelID: name + "#-1", pack: displayName(pack),
                                      official: false, rank: nil, level: level))
                } else if lower.hasSuffix(".dat") {
                    guard !base.hasPrefix("vgaspec"), !base.hasPrefix("vgagr"), !base.hasPrefix("ground"),
                          let raw = Zip.member(name, in: pack, names: names),
                          let sections = try? ClassicDATArchive.decode(raw) else { continue }
                    let slots = slotMap[name] ?? Array(0..<sections.count)
                    guard slots.count == sections.count else { problems.append("\(pack.lastPathComponent) / \(name): slot map"); continue }
                    for (index, section) in sections.enumerated() {
                        guard section.data.count >= ClassicLevel.recordSize,
                              let level = try? ClassicLevel(data: section.data.prefix(ClassicLevel.recordSize)) else { continue }
                        rows.append(.init(packID: packID, levelID: name + "#\(slots[index])", pack: displayName(pack),
                                          official: false, rank: nil, level: level))
                    }
                }
            }
        }

        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(rows).write(to: URL(fileURLWithPath: args[2]), options: .atomic)
        print("Exported \(rows.count) levels, \(problems.count) problems")
        for problem in problems.prefix(20) { print("  " + problem) }
    }
}
