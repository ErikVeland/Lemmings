import Foundation
import LemmingsAppCore
import Testing
@testable import LemmingsAudio

struct InstalledMusicCreditsTests {
    private func write(_ text: String, at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test @MainActor func onlyInstalledVersionsAppearInCredits() async throws {
        let storage = try AppStorage.temporary(named: "MusicCredits")
        defer { storage.removeTemporaryFiles() }
        let main = storage.resources.appendingPathComponent("Music")
        let alternative = storage.resources.appendingPathComponent("AlternativeAssets/Music")
        let pack = storage.applicationSupport.appendingPathComponent("MusicLibraries/remixes")
        let empty = await MusicLibrary.installedCredits(in: storage, activeResources: nil)
        #expect(empty.isEmpty)

        let catalogue = """
        {"schemaVersion":1,"tracks":[
          {"id":"classic.cancan","game":"classic","title":"Can-Can","role":"level","variants":[
            {"id":"a","path":"original.mod","sourcePath":"original.mod","port":"amiga","quality":"native-module",
             "remix":"original","confidence":"documented"},
            {"id":"b","path":"remix.m4a","sourcePath":"remix.ogg","port":"dos-opl2","quality":"lossy-source",
             "remix":"mandelsoft","confidence":"documented","credits":"MandelSoft"}]},
          {"id":"lix.menulix","game":"lix","title":"Menu Lix","role":"menu","variants":[
            {"id":"c","path":"Lix/menu.mp3","sourcePath":"menu.ogg","port":"lix","quality":"lossy-source",
             "remix":"original","confidence":"documented","credits":"Mike Spanner (Rubix)","licence":"CC0-1.0"}]}
        ]}
        """
        for root in [main, alternative, pack.appendingPathComponent("Music")] {
            try write(catalogue, at: root.appendingPathComponent("catalogue.json"))
        }
        try write("module", at: main.appendingPathComponent("original.mod"))
        try write("source", at: main.appendingPathComponent("remix.ogg"))
        try write("song", at: alternative.appendingPathComponent("Lix/menu.mp3"))
        try write("song", at: pack.appendingPathComponent("Music/Lix/menu.mp3"))
        try write("song", at: pack.appendingPathComponent("Music/remix.m4a"))
        try write("intro", at: storage.resources.appendingPathComponent("LoadingIntros/4-Mat - Driving.mod"))
        var updates: [[AboutContent.Paragraph]] = []
        let task = MusicLibrary.observeCredits(in: storage, activeResources: storage.resources) { updates.append($0) }
        defer { task.cancel() }
        func nextUpdate() async throws -> [AboutContent.Paragraph] {
            for _ in 0..<200 where updates.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
            let rows = try #require(updates.first)
            updates.removeAll()
            return rows
        }
        let bundled = try await nextUpdate()
        #expect(bundled.contains { $0.heading && $0.text == "Music" })
        #expect(bundled.contains { $0.text == "Brian Johnston, Tim Wright — Can-Can" })
        #expect(bundled.contains { $0.text == "4-Mat — Driving" })
        #expect(!bundled.contains { $0.text.contains("MandelSoft") })

        try write("{}", at: pack.appendingPathComponent("installed.json"))
        NotificationCenter.default.post(name: MusicLibrary.changed, object: nil)
        let installed = try await nextUpdate()
        #expect(installed.contains { $0.text == "MandelSoft — Can-Can" })
        #expect(installed.filter { $0.text == "Mike Spanner (Rubix) · CC0-1.0 — Menu Lix" }.count == 1)
        try FileManager.default.removeItem(at: pack.appendingPathComponent("Music/remix.m4a"))
        NotificationCenter.default.post(name: MusicLibrary.changed, object: nil)
        let removed = try await nextUpdate()
        #expect(removed == bundled)
    }
}
