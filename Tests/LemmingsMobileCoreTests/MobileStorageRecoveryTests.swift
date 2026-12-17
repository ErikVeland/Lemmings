import Foundation
import Testing
@testable import LemmingsMobileCore

struct MobileStorageRecoveryTests {
    private struct Document: Codable, Equatable { var value: Int }

    @Test(arguments: [true, false])
    func readErrorCannotTriggerMigrationOrReplacement(withBackup: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "storage-recovery-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let storage = MobileStorage(directory: root)
        let primary = root.appendingPathComponent("doc.json")
        let backup = root.appendingPathComponent("doc.json.bak")
        try storage.save(Document(value: 1), name: "doc")
        try storage.save(Document(value: 2), name: "doc")
        let good = try Data(contentsOf: primary)
        let older = try Data(contentsOf: backup)
        if !withBackup { try FileManager.default.removeItem(at: backup) }
        defaults.set(try JSONEncoder().encode(Document(value: 9)), forKey: "legacy")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: primary.path)
        for _ in 0..<2 {
            let opened = MobileStorage(directory: root)
            #expect(throws: CocoaError.self) { try opened.loadChecked(Document.self, name: "doc") }
            #expect(opened.loadMigrating(Document.self, name: "doc", defaults: defaults, legacyKey: "legacy") == nil)
            #expect(throws: (any Error).self) { try opened.save(Document(value: 3), name: "doc") }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: primary.path)
        #expect(try Data(contentsOf: primary) == good)
        #expect(storage.load(Document.self, name: "doc") == Document(value: 2))
        if withBackup { #expect(try Data(contentsOf: backup) == older) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == (withBackup ? 2 : 1))
    }

    @Test(arguments: ["schemaVersion", "version"])
    func futureDocumentWithKnownFieldsIsProtected(key: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = MobileStorage(directory: root)
        try storage.save(Document(value: 1), name: "doc")
        let primary = root.appendingPathComponent("doc.json")
        let backup = root.appendingPathComponent("doc.json.bak")
        let good = try Data(contentsOf: backup)
        let future = try JSONSerialization.data(withJSONObject: [key: 99, "value": 2, "extra": 3])
        try future.write(to: primary)
        for _ in 0..<2 {
            let opened = MobileStorage(directory: root)
            #expect(throws: MobileCheckpointError.version) { try opened.loadChecked(Document.self, name: "doc") }
            #expect(opened.load(Document.self, name: "doc") == nil)
            #expect(throws: MobileCheckpointError.version) { try opened.save(Document(value: 4), name: "doc") }
            #expect(try Data(contentsOf: primary) == future)
            #expect(try Data(contentsOf: backup) == good)
        }
    }

    @Test func malformedBytesArePreservedOnceBeforeRecovery() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let storage = MobileStorage(directory: root)
        #expect(try storage.loadChecked(Document.self, name: "doc") == nil)
        try storage.save(Document(value: 1), name: "doc")
        let primary = root.appendingPathComponent("doc.json")
        let backup = root.appendingPathComponent("doc.json.bak")
        let corrupt = Data("{broken".utf8)
        try corrupt.write(to: primary)
        #expect(storage.readOnly(Document.self, name: "doc") == Document(value: 1))
        #expect(try Data(contentsOf: primary) == corrupt)
        for _ in 0..<2 {
            let opened = MobileStorage(directory: root)
            #expect(try opened.loadChecked(Document.self, name: "doc") == Document(value: 1))
            #expect(try Data(contentsOf: primary) == Data(contentsOf: backup))
            let copies = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("doc.invalid-") }
            #expect(copies.count == 1)
            let evidence = try #require(copies.first)
            #expect(try Data(contentsOf: evidence) == corrupt)
        }
        try corrupt.write(to: primary)
        try corrupt.write(to: backup)
        #expect(throws: CocoaError.self) { try storage.loadChecked(Document.self, name: "doc") }
        #expect(throws: CocoaError.self) { try storage.save(Document(value: 2), name: "doc") }
        #expect(try Data(contentsOf: primary) == corrupt && Data(contentsOf: backup) == corrupt)
    }

    @Test(arguments: [
        [], ["host", ""], ["host", "host"], ["other"],
        ["host"] + (1...MobileProfiles.maximum).map { "guest-\($0)" }
    ], [true, false])
    func invalidRosterCannotReplaceTheLastValidPlayers(ids: [String], withBackup: Bool) throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        let primary = root.appendingPathComponent("players.json")
        let backup = root.appendingPathComponent("players.json.bak")
        func roster(_ ids: [String], active: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "players": ids.map { ["id": $0, "name": "Player"] },
                "activeID": active
            ])
        }
        let invalid = try roster(ids, active: "host")
        try invalid.write(to: primary)
        let previousIDs = ["default"] + (1..<MobileProfiles.maximum).map { "legacy-\($0)" }
        let previous = try roster(previousIDs, active: "legacy-1")
        if withBackup { try previous.write(to: backup) }
        for _ in 0..<2 {
            let storage = MobileStorage(directory: root)
            if withBackup {
                let recovered = try #require(try storage.loadChecked(MobileProfiles.self, name: "players"))
                #expect(recovered.players.map(\.id) == previousIDs)
                #expect(recovered.activeID == "legacy-1")
                #expect(recovered.players.allSatisfy { $0.portrait == 0 })
                #expect(try Data(contentsOf: primary) == previous)
                #expect(try Data(contentsOf: backup) == previous)
                let evidence = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                    .filter { $0.lastPathComponent.hasPrefix("players.invalid-") }
                #expect(evidence.count == 1)
                let copy = try #require(evidence.first)
                #expect(try Data(contentsOf: copy) == invalid)
            } else {
                #expect(throws: CocoaError.self) { try storage.loadChecked(MobileProfiles.self, name: "players") }
                #expect(throws: CocoaError.self) { try storage.save(MobileProfiles(), name: "players") }
                #expect(try Data(contentsOf: primary) == invalid)
                #expect(!files.fileExists(atPath: backup.path))
            }
        }
    }

    @Test(arguments: [Data("bad defaults".utf8), Data(#"{"players":[],"activeID":"default"}"#.utf8)])
    func tvRosterProtectsDefaultsAndCachesSeparately(corrupt: Data) throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "tv-storage-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? files.removeItem(at: root)
        }
        let key = "tv.mobile.players"
        func reopen() -> MobileStorage {
            MobileStorage(directory: root, defaultsKey: key, defaults: { UserDefaults(suiteName: suite)! })
        }
        let profiles = MobileProfiles()
        try reopen().save(profiles, name: "players")
        let primary = root.appendingPathComponent("players.json")
        let backup = root.appendingPathComponent("players.json.bak")
        let original = try Data(contentsOf: primary)
        let future = Data(#"{"schemaVersion":99}"#.utf8)
        defaults.set(future, forKey: key + ".players")
        for _ in 0..<2 {
            #expect(throws: MobileCheckpointError.version) { try reopen().loadChecked(MobileProfiles.self, name: "players") }
            #expect(throws: MobileCheckpointError.version) { try reopen().save(profiles, name: "players") }
            #expect(try Data(contentsOf: primary) == original)
            #expect(defaults.data(forKey: key + ".players") == future)
        }
        defaults.set(corrupt, forKey: key + ".players")
        #expect(try reopen().loadChecked(MobileProfiles.self, name: "players") == profiles)
        #expect(defaults.data(forKey: key + ".players") == original)
        let evidence = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .first { $0.lastPathComponent.hasPrefix("players.invalid-") }
        let copy = try #require(evidence)
        #expect(try Data(contentsOf: copy) == corrupt)
        try future.write(to: backup)
        #expect(throws: MobileCheckpointError.version) { try reopen().save(profiles, name: "players") }
        #expect(try Data(contentsOf: backup) == future)
        #expect(defaults.data(forKey: key + ".players") == original)
        try files.removeItem(at: root)
        #expect(try reopen().loadChecked(MobileProfiles.self, name: "players") == profiles)
    }
}
