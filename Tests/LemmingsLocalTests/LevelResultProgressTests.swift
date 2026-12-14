import AppKit
import Foundation
import LemmingsAppCore
import LemmingsGameArt
@testable import LemmingsLocal
import NxlvKit
import XCTest

final class LevelResultProgressTests: XCTestCase {
    @MainActor func testResultUsesAttemptProfileOrSharedSeatAndNeverTheOtherScope() throws {
        let storage = try AppStorage.temporary(named: "result-scope")
        defer { storage.removeTemporaryFiles() }
        let entries: [LevelPlaylistEntry] = try (1...4).map {
            try .init(identity: .init(engine: .classic, packID: "fixture", levelID: "level-\($0)"),
                      catalogueRevision: "fixture", sourceRevision: "fixture", packNameSnapshot: "Fixture",
                      levelNameSnapshot: "Level \($0)", levelNumberSnapshot: $0)
        }
        let route = try XCTUnwrap(GoldenPathRoute(manifestRevision: "fixture", entries: entries,
                                                rulesRevision: "classic-dos-v1"))
        var solo = LearningJourneyProgress()
        solo.record(entries[0].identity, won: true)
        var seat = solo
        seat.record(entries[1].identity, won: true)
        // The third clear counts in the bar, but does not advance the route cursor.
        seat.record(entries[3].identity, won: true)
        try GameProgressPreferences.saveLearning(solo, profileID: "fixture-player", defaults: storage.defaults)
        try GameProgressPreferences.saveLearning(seat, profileID: "fixture-player", sessionID: "fixture-seat", defaults: storage.defaults)

        XCTAssertEqual(ArcadeWindow.scopedResultPosition(route: route, profileID: "fixture-player", hotSeatID: nil,
                                                        defaults: storage.defaults).consecutiveClears, 1)
        XCTAssertEqual(ArcadeWindow.scopedResultPosition(route: route, profileID: "fixture-partner", hotSeatID: "fixture-seat",
                                                        defaults: storage.defaults).consecutiveClears, 2)
        XCTAssertEqual(ArcadeWindow.scopedResultPosition(route: route, profileID: "fixture-player", hotSeatID: nil,
                                                        defaults: storage.defaults).totalClears, 1)
        XCTAssertEqual(ArcadeWindow.scopedResultPosition(route: route, profileID: "fixture-partner", hotSeatID: "fixture-seat",
                                                        defaults: storage.defaults).totalClears, 3)
        XCTAssertEqual(ArcadeWindow.scopedResultPosition(route: route, profileID: "fixture-player", hotSeatID: "other-seat",
                                                        defaults: storage.defaults).consecutiveClears, 0)
    }

    @MainActor func testAllMacEngineResultsRenderProgressAndKeepActionsUsableAtNarrowAndWideSizes() throws {
        _ = NSApplication.shared
        let storage = try AppStorage.temporary(named: "result-panel")
        let previous = ArcadeStore.shared
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        ArcadeStore.shared = store
        defer { ArcadeStore.shared = previous; storage.removeTemporaryFiles() }
        let fixture = "{\"manifestRevision\":\"fixture\",\"rulesRevision\":\"classic-dos-v1\",\"slotCount\":100,\"consecutiveClears\":0,\"totalClears\":17}"
        let position = try JSONDecoder().decode(GoldenPathPosition.self, from: Data(fixture.utf8))
        let available = MobileResultProgress(cleared: position,
            marker: .cached(.init(id: UUID(), position: position, publishedAt: Date(timeIntervalSince1970: 1_700_000_000))),
            hotSeat: true, counters: .init(local: 1_234, global: 8_765_432))
        let offline = MobileResultProgress(cleared: position, marker: .unavailable, hotSeat: true,
                                            counters: .init(local: 1_234, global: nil))
        let output = ProcessInfo.processInfo.environment["LEMMINGS_RESULT_RENDER_DIR"].map(URL.init(fileURLWithPath:))
        for (game, id) in [("Classic", "lemmings"), ("NeoLemmix", "neolemmix"), ("Lemmings 2", "lemmings2"), ("Lemmings 3", "lemmings3")] {
            for size in [CGSize(width: 640, height: 502), CGSize(width: 1120, height: 720)] {
                let level = ArcadeLevel(id: id, title: "Golden Path fixture", game: game, rules: "test", total: 10, required: 5)
                let report = try XCTUnwrap(store.previewReport(for: .init(profileID: store.records.activeProfileID,
                    level: level, saved: 8, didWin: true, skills: [:], seconds: 20)))
                let view = ArcadeView(frame: CGRect(origin: .zero, size: size))
                let window = NSWindow(contentRect: view.bounds, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                view.mode = .result; view.report = report; view.level = level
                view.onClose = {}; view.onMenu = {}
                var continued = false
                view.onContinue = { continued = true }
                defer { window.close() }
                func render() throws -> NSBitmapImageRep {
                    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    return bitmap
                }
                view.resultProgress = offline
                _ = try render()
                let initial = view.resultActionsY
                view.resultProgress = available
                let result = try render()
                XCTAssertEqual(view.resultActionsY, initial)
                let children = (view.accessibilityChildren() ?? []).compactMap { $0 as? GameAccessibleElement }
                let progress = try XCTUnwrap(children.first { ($0.accessibilityLabel() ?? "").contains("Golden Path.") })
                for label in ["17/100", "Erik & Uva", "1,234", "8,765,432"] {
                    XCTAssertTrue((progress.accessibilityLabel() ?? "").contains(label))
                }
                XCTAssertTrue(view.bounds.contains(progress.localFrame))
                let buttons = children.filter { $0.accessibilityRole() == .button }
                XCTAssertFalse(buttons.contains { $0.localFrame.intersects(progress.localFrame) })
                XCTAssertTrue(buttons.allSatisfy { view.bounds.contains($0.localFrame) })
                let next = try XCTUnwrap(buttons.first { $0.accessibilityLabel() == "Next level" })
                XCTAssertTrue(next.accessibilityPerformPress())
                XCTAssertTrue(continued)
                if let output {
                    try XCTUnwrap(result.representation(using: .png, properties: [:]))
                        .write(to: output.appendingPathComponent("\(id)-\(Int(size.width)).png"))
                }
            }
        }
    }
}
