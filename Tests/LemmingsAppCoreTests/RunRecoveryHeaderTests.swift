import CryptoKit
import Darwin
import Foundation
import Testing
@testable import LemmingsAppCore

struct RunRecoveryHeaderTests {
    private func recovery(id: UUID = UUID(), owner: String = "owner", seat: String? = nil, tick: Int = 10) -> RunRecovery {
        .init(engine: "test", profileID: owner, hotSeatID: seat, runID: id, dataSetID: "classic", levelIndex: 0,
              levelFingerprint: "level", initialStateHash: "initial", tick: tick, events: [], stateHash: "state-\(tick)",
              usedRewind: false, nukeCount: 0, rewindCount: 0, undoCount: 0, selectedSkill: 0, scrollX: 0, scrollY: 0,
              savedAt: Date(timeIntervalSinceReferenceDate: Double(tick)))
    }

    @Test func menuReadsOnlyTheVerifiedHeaderAndActivationTakesTheWriterLock() throws {
        let storage = try AppStorage.temporary(named: "header-lock")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(storage: storage)
        var run = recovery(seat: "seat")
        run.neoPackID = "intro"
        run.neoLevelID = "lesson-two"
        let url = store.directory.appendingPathComponent(run.runID.uuidString + ".json")
        let file = RunRecoveryFile(url: url)
        try file.save(run)
        let descriptor = open(url.appendingPathExtension("lock").path, O_RDWR)
        try #require(descriptor >= 0)
        defer { close(descriptor) }
        try #require(flock(descriptor, LOCK_EX | LOCK_NB) == 0)
        let header = try #require(try store.latestHeader(profileID: run.profileID, hotSeatID: "seat"))
        #expect(header == RunRecoveryFile.Header(run))
        #expect(header.neoPackID == "intro" && header.neoLevelID == "lesson-two")
        #expect(try store.latestHeader(profileID: run.profileID) == nil)
        #expect(try store.latestHeader(profileID: "other", hotSeatID: "seat") == nil)
        #expect(throws: RunRecoveryError.busy) { try store.load(header, profileID: "owner", hotSeatID: "seat") }
        try #require(flock(descriptor, LOCK_UN) == 0)
        #expect(try store.load(header, profileID: "owner", hotSeatID: "seat")?.tick == run.tick)
        #expect(throws: RunRecoveryError.differentSession) { try store.load(header, profileID: "owner") }
        #expect(throws: RunRecoveryError.differentSession) { try store.load(header, profileID: "other", hotSeatID: "seat") }
    }

    @Test func replacementWithSameSizeAndDateCannotReuseAPreviousOwner() throws {
        let storage = try AppStorage.temporary(named: "header-replaced")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(storage: storage)
        let run = recovery()
        let url = store.directory.appendingPathComponent(run.runID.uuidString + ".json")
        let file = RunRecoveryFile(url: url)
        try file.save(run)
        let original = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let date = try #require(original.contentModificationDate)
        let header = try #require(try store.latestHeader(profileID: "owner"))
        #expect(try store.load(header, profileID: "owner")?.runID == run.runID)
        try file.save(recovery(id: run.runID, owner: "guest"))
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        #expect(try Data(contentsOf: url).count == original.fileSize)
        #expect(throws: RunRecoveryError.changed) { try store.load(header, profileID: "owner") }
        #expect(try store.latestHeader(profileID: "owner") == nil)
        #expect(try store.latestHeader(profileID: "guest")?.runID == run.runID)
        try file.save(nil)
        #expect(try store.latestHeader(profileID: "guest") == nil)
    }

    @Test func aDamagedPrimaryUsesTheBackupAndAChangedSelectionCannotResumeIt() throws {
        let storage = try AppStorage.temporary(named: "header-backup")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(storage: storage)
        let run = recovery(), other = recovery(tick: 20)
        let file = RunRecoveryFile(url: store.directory.appendingPathComponent(run.runID.uuidString + ".json"))
        try file.save(run)
        try file.save(recovery(id: run.runID, tick: 30))
        try RunRecoveryFile(url: store.directory.appendingPathComponent(other.runID.uuidString + ".json")).save(other)
        let selected = try #require(try store.latestHeader(profileID: "owner"))
        #expect(selected.runID == run.runID)
        try Data("corrupt".utf8).write(to: file.url, options: .atomic)
        #expect(throws: RunRecoveryError.changed) { try store.load(selected, profileID: "owner") }
        #expect(try store.latestHeader(profileID: "owner")?.runID == other.runID)
        #expect(try file.load()?.tick == run.tick)
        let evidence = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        #expect(evidence.contains { $0.contains(".unreadable-") })
        try Data("corrupt".utf8).write(to: file.url, options: .atomic)
        #expect(try RunRecoveryStore(storage: storage).latestHeader(profileID: "owner")?.runID == other.runID)
        #expect(try file.load()?.tick == run.tick)
    }

    @Test func aValidChecksumCannotAuthoriseADamagedEngineState() throws {
        let storage = try AppStorage.temporary(named: "header-corruption")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(storage: storage)
        let run = recovery()
        let url = store.directory.appendingPathComponent(run.runID.uuidString + ".json")
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        var body = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any])
        body["classicState"] = "invalid snapshot"
        let payload = try JSONSerialization.data(withJSONObject: body)
        let checksum = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let bytes = try JSONSerialization.data(withJSONObject: ["version": 1, "payload": payload.base64EncodedString(),
                                                               "checksum": checksum])
        try bytes.write(to: url, options: .atomic)
        let header = try #require(try store.latestHeader(profileID: "owner"))
        #expect(throws: DecodingError.self) { try store.load(header, profileID: "owner") }
        #expect(try Data(contentsOf: url) == bytes)
        let earlier = recovery(tick: 1)
        try RunRecoveryFile(url: store.directory.appendingPathComponent(earlier.runID.uuidString + ".json")).save(earlier)
        #expect(try store.latestHeader(profileID: "owner")?.runID == earlier.runID)
    }
}
