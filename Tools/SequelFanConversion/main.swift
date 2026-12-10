import Foundation
import NxlvKit

// Prints only decoded native levels and the object files referenced by those levels.
let args = CommandLine.arguments
guard args.count == 4 else { throw CocoaError(.fileReadInvalidFileName) }
let original = URL(fileURLWithPath: args[1])
let stockSlots = Set(args[2].split(separator: ",").compactMap { Int($0) })
let brokenPath = args[3]
let raw = try Data(contentsOf: original)
let pack = try SequelFanPack(name: original.lastPathComponent, data: raw, excludedSlots: stockSlots)
var files: [String: Data] = [:]
func keep(_ path: String, _ data: Data) throws {
    if let previous = files[path], previous != data { throw SequelFanPack.Failure.invalidMember(path) }
    files[path] = data
}
for level in pack.levels where level.path.lowercased() != brokenPath {
    try keep(level.path, level.data)
    if pack.engine == .lemmings3 {
        let header = try Lemmings3Level(data: level.data)
        guard let permanent = level.permanentObjects, let temporary = level.temporaryObjects else {
            throw SequelFanPack.Failure.missingObjects(level.missingObjects)
        }
        let folder = (level.path as NSString).deletingLastPathComponent.uppercased()
        let prefix = folder.isEmpty ? "" : (level.path as NSString).deletingLastPathComponent + "/"
        try keep(prefix + String(format: "PERM%03d.OBS", header.permanentObjectsReference), permanent)
        try keep(prefix + String(format: "TEMP%03d.OBS", header.temporaryObjectsReference), temporary)
    }
}
if original.pathExtension.lowercased() == "zip",
   let titles = try? ZipArchive(data: raw).contents(of: "CSEL3_intro.txt") {
    try keep("CSEL3_intro.txt", titles)
}
let cooked = try SequelFanPack(title: pack.title, files: files)
let result = ["id": cooked.id, "engine": cooked.engine.rawValue, "levelCount": cooked.levels.count,
              "files": files.mapValues { $0.base64EncodedString() }] as [String: Any]
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]))
