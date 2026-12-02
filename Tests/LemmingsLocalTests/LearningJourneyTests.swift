#if os(macOS)
import AppKit
import XCTest
@testable import LemmingsAppCore
import NxlvKit
@testable import LemmingsLocal

final class LearningJourneyDesktopTests: XCTestCase {
    func entry(_ index: Int) throws -> LevelPlaylistEntry {
        try .init(identity: .init(engine: .classic, packID: "test", levelID: "\(index)"),
            catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Test",
            levelNameSnapshot: "Lesson \(index)", levelNumberSnapshot: index + 1)
    }

    @MainActor func testJourneyProgressAndSyncedQueueBelongOnlyToTheirSession() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try LevelPlaylistStore(file: folder.appendingPathComponent("a.json"))
        let playlist = try LevelPlaylist(id: LearningJourney.playlistID, name: LearningJourney.title, entries: [entry(0), entry(1)])
        try source.add(playlist)
        let run = try LevelSequenceRun(source: .playlist(playlist.id), pool: .init(id: LearningJourney.version, summary: playlist.name), entries: playlist.entries)
        try source.startRun(run, hotSeatID: "Golden", l2Progress: ["fixture": Data([1, 2, 3])])
        try source.recordLearningWin(runID: run.id, level: run.currentEntry.identity)
        XCTAssertTrue(try source.advanceLearningJourney(runID: run.id, won: true))
        XCTAssertTrue(source.learningProgress.completed.isEmpty)
        XCTAssertEqual(source.learningProgress(hotSeatID: "Golden").completed, [playlist.entries[0].identity])
        XCTAssertTrue(source.learningProgress(hotSeatID: "Christmas").completed.isEmpty)
        let snapshot = try XCTUnwrap(source.journeySessions["Golden"])
        let target = try LevelPlaylistStore(file: folder.appendingPathComponent("b.json"))
        try target.add(playlist)
        let old = try LevelSequenceRun(source: .playlist(playlist.id), pool: run.pool, entries: run.entries)
        try target.startRun(old, hotSeatID: "Golden")
        var incoming = snapshot; incoming.updatedAt = Date().addingTimeInterval(1)
        try target.importJourneySession(incoming, hotSeatID: "Golden")
        XCTAssertEqual(target.resumableLearningJourney(hotSeatID: "Golden")?.run.currentIndex, 1)
        XCTAssertEqual(target.activeRunL2Progress, ["fixture": Data([1, 2, 3])])
        XCTAssertNil(target.resumableLearningJourney(hotSeatID: nil))
        XCTAssertNil(target.resumableLearningJourney(hotSeatID: "Christmas"))
        let ended = JourneySessionSnapshot(run: nil, updatedAt: incoming.updatedAt.addingTimeInterval(1))
        try target.importJourneySession(ended, hotSeatID: "Golden")
        try target.importJourneySession(snapshot, hotSeatID: "Golden")
        try target.ensureJourneySnapshots()
        XCTAssertNil(target.resumableLearningJourney(hotSeatID: "Golden"))
        XCTAssertNotNil(target.resumableRun(id: old.id))
    }

    func testOhYesRevisionIgnoresUnrelatedPorts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = ["amiga_extracted/lemmings", "amiga_extracted/ohno",
            PortExclusivePack.sunsoftFolder,
            ClassicStyleResolver.Release.lemmings.folders[0],
            ClassicStyleResolver.Release.ohNoMore.folders[0]]
        for folder in folders {
            let directory = root.appendingPathComponent(folder)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("original".utf8).write(to: directory.appendingPathComponent("game.dat"))
        }
        let original = try XCTUnwrap(FanLevelLibrary.classicSourceRevision(
            for: .ohYesMoreLemmings, root: root))
        let unrelated = root.appendingPathComponent("Lemm2/new.dat")
        try FileManager.default.createDirectory(at: unrelated.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try Data("other game".utf8).write(to: unrelated)
        XCTAssertEqual(FanLevelLibrary.classicSourceRevision(for: .ohYesMoreLemmings, root: root), original)
        for folder in folders {
            let file = root.appendingPathComponent(folder).appendingPathComponent("game.dat")
            try Data("changed".utf8).write(to: file)
            XCTAssertNotEqual(FanLevelLibrary.classicSourceRevision(for: .ohYesMoreLemmings, root: root), original,
                "Changing \(folder) must invalidate the source revision")
            try Data("original".utf8).write(to: file)
            XCTAssertEqual(FanLevelLibrary.classicSourceRevision(for: .ohYesMoreLemmings, root: root), original)
        }
    }

    @MainActor func testVisitsPersistAtomicallyAndOldDocumentsMigrate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("playlists.json")
        try Data(#"{"version":2,"playlists":[]}"#.utf8).write(to: file)
        let store = try LevelPlaylistStore(file: file)
        let playlist = try LevelPlaylist(id: LearningJourney.playlistID, name: LearningJourney.title, entries: [entry(0), entry(1)])
        try store.add(playlist)
        let run = try LevelSequenceRun.playlist(playlist, pool: .init(id: "test", summary: "Test"))
        try store.startRun(run, hotSeatID: nil)
        let stale = try LevelPlaylistStore(file: file)
        XCTAssertThrowsError(try store.advanceLearningJourney(runID: UUID(), won: true))
        XCTAssertTrue(try store.advanceLearningJourney(runID: run.id, won: false))
        XCTAssertTrue(store.learningProgress.completed.isEmpty)
        XCTAssertEqual(store.learningProgress.later, [playlist.entries[0].identity])
        XCTAssertThrowsError(try stale.advanceLearningJourney(runID: run.id, won: true))
        XCTAssertTrue(stale.learningProgress.completed.isEmpty)
        let reloaded = try LevelPlaylistStore(file: file)
        XCTAssertEqual(reloaded.activeRun?.currentIndex, 1)
        XCTAssertEqual(reloaded.learningProgress, store.learningProgress)
        XCTAssertFalse(try reloaded.advanceLearningJourney(runID: run.id, won: true))
        XCTAssertEqual(reloaded.learningProgress.completed, [playlist.entries[1].identity])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(json["version"] as? Int, 3)
    }


    @MainActor func testSavedJourneyResumesAfterAnotherEngineSessionWithoutLosingEitherQueue() throws {
        for engine in [LevelSourceEngine.classic, .lemmings2, .lemmings3] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("playlists.json")
            let store = try LevelPlaylistStore(file: file)
            let journey = try LevelPlaylist(id: LearningJourney.playlistID, name: LearningJourney.title,
                entries: [entry(0), entry(1)])
            try store.add(journey)
            let golden = try LevelSequenceRun(source: .playlist(journey.id),
                pool: .init(id: LearningJourney.version, summary: journey.name),
                entries: journey.entries, currentIndex: 1)
            try store.startRun(golden, hotSeatID: "golden")
            let other = try LevelPlaylist(name: "Other campaign", entries: [
                .init(identity: .init(engine: engine, packID: "test", levelID: "campaign"),
                    catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Campaign",
                    levelNameSnapshot: "Campaign level", levelNumberSnapshot: 1)])
            try store.add(other)
            let campaign = try LevelSequenceRun.playlist(other, pool: .init(id: "campaign", summary: other.name))
            let nativeProgress = ["native": Data([1, 2, 3])]
            try store.startRun(campaign, hotSeatID: "other", l2Progress: nativeProgress)
            XCTAssertNil(store.resumableLearningJourney(hotSeatID: "other"))
            let saved = try XCTUnwrap(store.resumableLearningJourney(hotSeatID: "golden"))
            XCTAssertEqual(saved.run, golden)
            XCTAssertEqual(saved.hotSeatID, "golden")
            XCTAssertEqual(store.activeRun, campaign, "Opening the hub must not switch sessions")
            XCTAssertNil(store.resumableRun(id: UUID()))
            try store.resumeRun(id: saved.run.id)
            let reopened = try LevelPlaylistStore(file: file)
            XCTAssertEqual(reopened.activeRun, golden)
            XCTAssertEqual(reopened.activeRunHotSeatID, "golden")
            let prior = try XCTUnwrap(reopened.savedRuns.first { $0.run.id == campaign.id })
            XCTAssertEqual(prior.run, campaign)
            XCTAssertEqual(prior.hotSeatID, "other")
            XCTAssertEqual(prior.l2Progress, nativeProgress)
        }
    }

    @MainActor func testJourneyHubNeverFallsBackToAnotherSession() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LevelPlaylistStore(file: folder.appendingPathComponent("playlists.json"))
        XCTAssertNil(store.resumableLearningJourney(hotSeatID: "Christmas"))
        let playlist = try LevelPlaylist(id: LearningJourney.playlistID, name: LearningJourney.title,
            entries: [entry(0), entry(1)])
        try store.add(playlist)
        func run(_ index: Int) throws -> LevelSequenceRun {
            try .init(source: .playlist(playlist.id), pool: .init(id: LearningJourney.version, summary: playlist.name),
                entries: playlist.entries, currentIndex: index)
        }
        let hotSeat = try run(1), solo = try run(0)
        try store.startRun(hotSeat, hotSeatID: "Golden")
        try store.startRun(solo, hotSeatID: nil)
        XCTAssertEqual(store.resumableLearningJourney(hotSeatID: "Golden")?.run, hotSeat)
        XCTAssertEqual(store.resumableLearningJourney(hotSeatID: nil)?.run, solo)
        XCTAssertNil(store.resumableLearningJourney(hotSeatID: "Christmas"))
        XCTAssertEqual(store.activeRun, solo)
        let secondHotSeat = try run(0)
        try store.startRun(secondHotSeat, hotSeatID: "Christmas")
        XCTAssertEqual(store.resumableLearningJourney(hotSeatID: nil)?.run, solo)
        XCTAssertEqual(store.resumableLearningJourney(hotSeatID: "Golden")?.run, hotSeat)
        XCTAssertEqual(store.activeRun, secondHotSeat)
    }

    @MainActor func testLearningFailureActionsAndSharedEngineDefaults() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = ArcadeStore.shared
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        ArcadeStore.shared = ArcadeStore(file: folder.appendingPathComponent("records.json"), bundledProofs: nil, defaults: defaults)
        defer { ArcadeStore.shared = original; try? FileManager.default.removeItem(at: folder) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 720), styleMask: [.titled], backing: .buffered, defer: false)
        let view = ArcadeView(frame: NSRect(x: 0, y: 0, width: 1120, height: 720))
        window.contentView = view
        var action = ""
        for engine in ["Classic", "Lemmings 2", "Lemmings 3"] {
            var records = ArcadeRecords()
            let level = ArcadeLevel(id: engine, title: "Just dig!", game: engine, rules: "test", total: 10, required: 5)
            let run = ArcadeRun(profileID: records.activeProfileID, level: level, saved: 0, didWin: false, skills: [:], seconds: 1)
            view.report = try XCTUnwrap(records.record(run)); view.level = level; view.mode = .result
            view.onRetry = { action = "retry" }
            view.onLater = engine == "Classic" ? { action = "later" } : nil
            view.onHints = engine == "Classic" ? { action = "hints" } : nil
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext(bitmapImageRep: bitmap)!)
            let buttons = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }.filter { $0.press != nil }
            for button in buttons { XCTAssertTrue(view.bounds.contains(button.localFrame), button.accessibilityLabel() ?? "") }
            let later = buttons.first { $0.accessibilityLabel() == "Try later" }
            if engine == "Classic" {
                XCTAssertTrue(try XCTUnwrap(later).accessibilityPerformPress()); XCTAssertEqual(action, "later")
                XCTAssertTrue(try XCTUnwrap(buttons.first { $0.accessibilityLabel() == "Hints" }).accessibilityPerformPress())
                XCTAssertEqual(action, "hints")
                if let path = ProcessInfo.processInfo.environment["LEMMINGS_LEARNING_SCREENSHOTS"] {
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path).appendingPathComponent("failure.png"))
                }
            } else { XCTAssertNil(later); XCTAssertFalse(buttons.contains { $0.accessibilityLabel() == "Hints" }) }
            XCTAssertTrue(try XCTUnwrap(buttons.first { $0.accessibilityLabel() == "Try again" }).accessibilityPerformPress())
            XCTAssertEqual(action, "retry")
        }
    }

    @MainActor func testJourneyPagesRenderWithUsableTargets() throws {
        _ = NSApplication.shared
        let value = try entry(0)
        let profile = DifficultyProfile(key: .init(identity: value.identity, levelRevision: "v1"),
            confidence: .medium, components: .init(), detectedTechniques: ["digger"])
        let journey = try LearningJourney.generate([.init(entry: value, profile: profile, isOfficial: true)])
        var action = ""
        let pages: [(String, GameMenuPage)] = [
            ("start", LearningJourneyMenu.hub(next: journey.lessons[0], solved: 0, total: 362, later: 0, resume: false, play: { action = "play" }, revisit: {})),
            ("resume", LearningJourneyMenu.hub(next: journey.lessons[0], solved: 4, total: 362, later: 2,
                resume: true, allCompleted: 812, comparison: "2 behind Erik & Uva\n2 Dec 2026", play: {}, revisit: {})),
            ("explored", LearningJourneyMenu.hub(next: nil, solved: 360, total: 362, later: 2, resume: false, play: {}, revisit: {})),
            ("complete", LearningJourneyMenu.hub(next: nil, solved: 362, total: 362, later: 0, resume: false, play: {}, revisit: {})),
            ("pause", LearningJourneyMenu.pause(title: "Just dig!", resume: {}, hints: {}, later: { action = "later" }, leave: {}))
        ]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 720), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1120, height: 720))
        GameScreen.shared.gameWindow = window
        defer { GameScreen.shared.dismissAll(); GameScreen.shared.gameWindow = nil }
        func controls(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(controls) }
        func containsComparison(_ view: NSView) -> Bool {
            view.accessibilityLabel()?.contains("Erik & Uva") == true || view.subviews.contains(where: containsComparison)
        }
        for (name, page) in pages {
            GameScreen.shared.present(page, owner: window)
            window.contentView?.layoutSubtreeIfNeeded(); page.layoutSubtreeIfNeeded()
            for button in controls(page) where button.isEnabled && !button.isHidden {
                let rect = button.convert(button.bounds, to: page)
                XCTAssertTrue(page.bounds.contains(rect), "\(name): \(button.title)")
                let hit = page.hitTest(NSPoint(x: rect.midX, y: rect.midY))
                XCTAssertTrue(hit === button || hit?.isDescendant(of: button) == true)
                XCTAssertTrue(window.makeFirstResponder(button))
            }
            if name == "resume" { XCTAssertTrue(containsComparison(page)) }
            if name == "start" {
                controls(page).first { $0.accessibilityLabel() == LearningJourney.startTitle }?.performClick(nil)
                XCTAssertEqual(action, "play")
            }
            if name == "pause" {
                controls(page).first { $0.accessibilityLabel() == GameLocalisation.text("Try later") }?.performClick(nil)
                XCTAssertEqual(action, "later")
            }
            if let folder = ProcessInfo.processInfo.environment["LEMMINGS_LEARNING_SCREENSHOTS"] {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                let bitmap = try XCTUnwrap(page.bitmapImageRepForCachingDisplay(in: page.bounds))
                page.cacheDisplay(in: page.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
            }
            GameScreen.shared.dismiss(page)
        }
    }
}
#endif
