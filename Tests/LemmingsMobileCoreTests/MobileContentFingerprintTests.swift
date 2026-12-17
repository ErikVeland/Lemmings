import Foundation
import Testing
@testable import LemmingsMobileCore

struct MobileContentFingerprintTests {
    @Test func linkedParentKeepsTheSameDigestAndStillRejectsLinksInside() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: folder) }
        let assets = folder.appendingPathComponent("Resources/Ports")
        let source = assets.appendingPathComponent("Game")
        let linked = folder.appendingPathComponent("Linked")
        try manager.createDirectory(at: source, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: source.appendingPathComponent("level.dat"))
        try manager.createSymbolicLink(at: linked, withDestinationURL: assets)
        let indirect = linked.appendingPathComponent("Game")
        let expected = try MobileContentFingerprint.digest(directory: source)
        #expect(try MobileContentFingerprint.digest(directory: indirect) == expected)
        #expect(throws: MobileContentStoreError.symbolicLink) {
            try MobileContentFingerprint.digest(directory: linked)
        }
        try manager.createSymbolicLink(at: source.appendingPathComponent("outside"), withDestinationURL: folder)
        #expect(throws: MobileContentStoreError.symbolicLink) {
            try MobileContentFingerprint.digest(directory: indirect)
        }
    }

    @Test func fingerprintIsStableAndChangesWhenAnImportedAssetChanges() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MobileContentFingerprint-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let nested = root.appendingPathComponent("STYLES", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("terrain-a".utf8).write(to: nested.appendingPathComponent("BEACH.DAT"))
        try Data("sprites".utf8).write(to: root.appendingPathComponent("VLEMMS.DAT"))

        let initial = try MobileContentFingerprint.digest(directory: root)
        #expect(try MobileContentFingerprint.digest(directory: root) == initial)

        try Data("terrain-b".utf8).write(to: nested.appendingPathComponent("BEACH.DAT"))
        #expect(try MobileContentFingerprint.digest(directory: root) != initial)
    }

    @Test func fingerprintRejectsSymbolicLinks() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent("MobileContentFingerprintLink-\(UUID().uuidString)", isDirectory: true)
        let outside = manager.temporaryDirectory
            .appendingPathComponent("MobileContentFingerprintOutside-\(UUID().uuidString)")
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            try? manager.removeItem(at: root)
            try? manager.removeItem(at: outside)
        }
        try Data("outside".utf8).write(to: outside)
        try manager.createSymbolicLink(at: root.appendingPathComponent("linked.dat"), withDestinationURL: outside)

        #expect(throws: MobileContentStoreError.symbolicLink) {
            try MobileContentFingerprint.digest(directory: root)
        }
    }

    @Test func checkpointFingerprintBindsTheLevelToItsImportedContent() {
        let original = MobileContentFingerprint.levelFingerprint(content: "assets-a", level: "level-a")
        #expect(MobileContentFingerprint.levelFingerprint(content: "assets-a", level: "level-a") == original)
        #expect(MobileContentFingerprint.levelFingerprint(content: "assets-b", level: "level-a") != original)
        #expect(MobileContentFingerprint.levelFingerprint(content: "assets-a", level: "level-b") != original)
    }
}
