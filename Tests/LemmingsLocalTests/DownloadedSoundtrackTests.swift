import Foundation
import Testing
import NxlvKit
@testable import LemmingsAudio

struct DownloadedSoundtrackTests {
    @Test func singleDownloadHighlightsTheNextAttemptAndPreservesTheCurrentAttempt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let matching = root.appendingPathComponent("matching.m4a")
        for file in [matching, root.appendingPathComponent("other.m4a"), root.appendingPathComponent("menu.m4a")] {
            try Data([1]).write(to: file)
        }
        try makeCatalogue([("theme", "level", "matching.m4a"), ("other", "level", "other.m4a"),
                           ("menu", "menu", "menu.m4a")]).write(to: root.appendingPathComponent("catalogue.json"))

        var highlights = DownloadedSoundtrackHighlights()
        let current = UUID(), next = UUID()
        #expect(!highlights.start(attempt: current, matching: "theme", enabled: true) { _ in true })
        highlights.enqueue(root)
        #expect(!highlights.start(attempt: current, matching: "theme", enabled: true) { _ in true })
        #expect(!highlights.start(attempt: UUID(), matching: "theme", enabled: false) { _ in true })
        #expect(highlights.pending == [root])
        highlights = DownloadedSoundtrackHighlights(pending: highlights.pending)
        var selected: URL?
        #expect(highlights.start(attempt: next, matching: "theme", enabled: true) { selected = $0; return true })
        #expect(selected == matching)
        #expect(highlights.pending.isEmpty)
        #expect(highlights.start(attempt: next, matching: "other", enabled: true) { $0 == matching })
        #expect(!highlights.start(attempt: UUID(), matching: "theme", enabled: true) { _ in true })
    }

    @Test func downloadedMetadataJoinsTheCatalogueWithThePlayableFile() throws {
        let bundled = try SoundtrackCatalogue(data: makeCatalogue([("theme", "level", "source.wav")]))
        let downloaded = try SoundtrackCatalogue(data: makeCatalogue([("theme", "level", "installed.m4a"),
                                                                     ("sequel", "level", "sequel.m4a")]))
        let available: Set<String> = ["installed.m4a", "sequel.m4a"]
        let merged = try #require(SoundtrackCatalogue.merged([bundled, downloaded], availablePaths: available))
        #expect(merged.select(trackID: "theme", cycle: 0, availablePaths: available)?.path == "installed.m4a")
        #expect(merged.shuffleCandidates(currentPath: "installed.m4a", scope: .allTracks,
                                         availablePaths: available).map(\.path) == ["sequel.m4a"])
    }

    @Test func highlightSkipsUnavailableLibrariesAndReservedCues() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let demo = root.appendingPathComponent("demo.mod")
        for file in [demo, root.appendingPathComponent("victory.m4a")] { try Data([1]).write(to: file) }
        try makeCatalogue([("opening", "level", "missing.m4a"), ("win", "victory", "victory.m4a"),
                           ("demo", "demo", "demo.mod")]).write(to: root.appendingPathComponent("catalogue.json"))

        var highlights = DownloadedSoundtrackHighlights(pending: [root.appendingPathComponent("removed"), root])
        var selected: URL?
        #expect(highlights.start(attempt: UUID(), matching: "opening", enabled: true) { selected = $0; return true })
        #expect(selected == demo)
        #expect(highlights.pending.isEmpty)
    }

    private func makeCatalogue(_ entries: [(id: String, role: String, path: String)]) throws -> Data {
        let tracks: [[String: Any]] = entries.map { entry in
            ["id": entry.id, "game": "classic", "title": entry.id, "role": entry.role,
             "variants": [["id": entry.id, "path": entry.path, "port": "amiga", "quality": "chip-render",
                           "remix": "original", "confidence": "documented", "sourcePath": entry.path]]]
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "tracks": tracks])
    }
}
