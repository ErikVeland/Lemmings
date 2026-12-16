import Foundation
import NxlvKit
import Testing
@testable import LemmingsTVCore

@MainActor struct TVRestoreRollbackTests {
    private enum Failure: Error { case activate, restore }

    @Test(arguments: [1, 2, 3, 4, 5])
    func interruptedRestoreReopensThePreviousHousehold(afterFailingMove failure: Int) throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "TVRestoreRollback." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? manager.removeItem(at: root)
        }
        let original = ["Arcade/history.json", "iOS/Checkpoints/current.json"]
        for path in original {
            let url = root.appendingPathComponent(path)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("old".utf8).write(to: url)
        }
        let key = "mobile.completed.fixture"
        defaults.set([1], forKey: key)
        let incoming = try PropertyListSerialization.data(fromPropertyList: ["value": [2]], format: .binary, options: 0)
        let extra = "Playlists/queue.json"
        let backup = TVSaveBackup(files: Dictionary(uniqueKeysWithValues: (original + [extra]).map { ($0, Data("new".utf8)) }),
                                  preferences: [key: incoming])
        var moves = 0
        do {
            try backup.restore(root: root, defaults: defaults) { from, to in
                moves += 1
                if moves == failure { throw Failure.activate }
                if moves > failure { throw Failure.restore }
                try manager.moveItem(at: from, to: to)
            }
            Issue.record("The interrupted restore reported success.")
        } catch Failure.activate {
            #expect(failure == 1)
            #expect(!TVSaveBackup.hasInterruptedRestore(root: root))
        } catch BYOIntegrationError.rollbackFailed(let path) {
            #expect(failure > 1)
            #expect(manager.fileExists(atPath: path))
            #expect(TVSaveBackup.hasInterruptedRestore(root: root))
            // A second launch must also undo an interrupted preference write.
            defaults.set([2], forKey: key)
        }
        try TVSaveBackup.recoverInterruptedRestore(root: root, defaults: defaults)
        #expect(!TVSaveBackup.hasInterruptedRestore(root: root))
        try TVSaveBackup.recoverInterruptedRestore(root: root, defaults: defaults)
        for path in original {
            #expect(try Data(contentsOf: root.appendingPathComponent(path)) == Data("old".utf8))
        }
        #expect(!manager.fileExists(atPath: root.appendingPathComponent(extra).path))
        #expect(defaults.array(forKey: key) as? [Int] == [1])
        try backup.restore(root: root, defaults: defaults)
        try TVSaveBackup.recoverInterruptedRestore(root: root, defaults: defaults)
        for path in original + [extra] {
            #expect(try Data(contentsOf: root.appendingPathComponent(path)) == Data("new".utf8))
        }
        #expect(defaults.array(forKey: key) as? [Int] == [2])
    }
}
