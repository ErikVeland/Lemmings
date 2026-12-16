import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileContentRollbackTests {
    private enum Failure: Error { case activation, restoration }

    @Test(arguments: MobileGameDataKind.allCases)
    func failedReplacementKeepsThePreviousCatalogueAcrossLaunches(_ kind: MobileGameDataKind) throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        let source = root.appendingPathComponent("Incoming")
        let installed = root.appendingPathComponent("Installed")
        let store = MobileContentStore(root: installed, validators: [kind: { _ in }])
        let destination = store.dataDirectory(for: kind)
        try manager.createDirectory(at: source, withIntermediateDirectories: true)
        let file = source.appendingPathComponent("catalogue")
        try Data("old".utf8).write(to: file)
        try store.install(directory: source, for: kind)
        let previous = try MobileContentFingerprint.digest(directory: destination)
        try Data("new".utf8).write(to: file)
        let replacement = try MobileContentFingerprint.digest(directory: source)
        #expect(previous != replacement)

        for failRestore in [false, true] {
            var retained: URL?
            do {
                try store.install(directory: source, for: kind) { from, to in
                    if from == destination {
                        retained = to
                        try manager.moveItem(at: from, to: to)
                    } else if from == retained {
                        if failRestore { throw Failure.restoration }
                        try manager.moveItem(at: from, to: to)
                    } else { throw Failure.activation }
                }
                Issue.record("The failed replacement reported success.")
            } catch Failure.activation {
                #expect(!failRestore)
                #expect(try MobileContentFingerprint.digest(directory: destination) == previous)
            } catch BYOIntegrationError.rollbackFailed(let path) {
                #expect(failRestore)
                #expect(retained?.path == path)
                #expect(try MobileContentFingerprint.digest(directory: URL(fileURLWithPath: path)) == previous)
            }
            let reopened = MobileContentStore(root: installed)
            let directory = try #require(reopened.resolvedDataDirectory(for: kind, bundledResources: nil))
            #expect(directory == destination)
            #expect(try MobileContentFingerprint.digest(directory: directory) == previous)
            try reopened.recoverInstallation(for: kind)
        }

        try store.install(directory: source, for: kind)
        #expect(try MobileContentFingerprint.digest(directory: destination) == replacement)
    }
}
