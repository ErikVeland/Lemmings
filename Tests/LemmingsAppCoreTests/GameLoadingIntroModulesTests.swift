import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

struct GameLoadingIntroModulesTests {
    private func put(_ root: URL, _ name: String, bytes: Int = 1084) throws -> URL {
        let file = root.appendingPathComponent("LoadingIntros/" + name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: file)
        return file.standardizedFileURL
    }

    @Test func restoredAndBundledAndSupportModulesAreAvailable() throws {
        let storage = try AppStorage.temporary(named: "loading-intros")
        defer { storage.removeTemporaryFiles() }
        let restored = storage.applicationSupport.appendingPathComponent("ResourceBundles/Versions/test/PreservationResources.bundle")
        let active = try put(restored, "restored.mod")
        let bundled = try put(storage.resources, "bundled.mod")
        let supplied = try put(storage.applicationSupport, "supplied.mod")
        let modules = GameLoadingIntroModules.urls(in: storage, activeResources: restored)
        #expect(modules == [active, bundled, supplied])
    }

    @Test func bundledModulesRemainAvailableBeforeAndAfterRestoration() throws {
        let storage = try AppStorage.temporary(named: "loading-intro-fallback")
        defer { storage.removeTemporaryFiles() }
        let bundled = try put(storage.resources, "bundled.mod")
        let before = GameLoadingIntroModules.urls(in: storage, activeResources: nil)
        let sameRoot = GameLoadingIntroModules.urls(in: storage, activeResources: storage.resources)
        let missingRestoredFolder = GameLoadingIntroModules.urls(in: storage,
            activeResources: storage.applicationSupport.appendingPathComponent("restored"))
        #expect(before == [bundled])
        #expect(sameRoot == [bundled])
        #expect(missingRestoredFolder == [bundled])
    }

    @Test func unsuitableFilesDoNotEnterThePlaybackCollection() throws {
        let storage = try AppStorage.temporary(named: "loading-intro-filter")
        defer { storage.removeTemporaryFiles() }
        let valid = try put(storage.resources, "valid.MOD")
        _ = try put(storage.resources, "empty.mod", bytes: 0)
        _ = try put(storage.resources, "oversized.mod", bytes: GameLoadingIntroModules.maximumModuleBytes + 1)
        _ = try put(storage.resources, "credits.md")
        _ = try put(storage.resources, ".hidden.mod")
        _ = try put(storage.resources, "nested/module.mod")
        try FileManager.default.createSymbolicLink(at: storage.resources.appendingPathComponent("LoadingIntros/linked.mod"),
                                                   withDestinationURL: valid)
        let modules = GameLoadingIntroModules.urls(in: storage, activeResources: nil)
        #expect(modules == [valid])
    }

    @Test func everyBundledOriginalModuleDecodesAndProducesAudioSamples() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let collection = repository.appendingPathComponent("Resources/LoadingIntros")
        let modules = try FileManager.default.contentsOfDirectory(at: collection, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "mod" }
        #expect(modules.count == 11)
        for file in modules {
            let module = try ProTrackerModule(data: Data(contentsOf: file))
            #expect(module.channelCount == 4)
            var player = ProTrackerPlayer(module: module, sampleRate: 44100)
            var audible = false
            for _ in 0..<132300 {
                if abs(player.nextSample()) > 0.00001 {
                    audible = true
                    break
                }
            }
            #expect(audible, "The original MOD produced no audio samples: \(file.lastPathComponent)")
        }
    }
}
