#if os(macOS)
import AppKit
import LemmingsMobileCore
import NxlvKit
import XCTest
@testable import LemmingsLocal

final class MacCatalogueReviewTests: XCTestCase {
    @MainActor func testLevelProgressReachesVisibleCardsAndAccessibilityAfterRefresh() throws {
        _ = NSApplication.shared
        let summary = MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Just dig!",
            origin: .official, packName: "Lemmings")
        let carousel = LevelCoverFlowView(frame: CGRect(x: 0, y: 0, width: 900, height: 500))
        for progress in [LevelPersonalProgress.notPlayed, .attempted, .finished] {
            let item = LevelCoverFlowItem(id: "one", title: summary.title, subtitle: summary.sourceLabel,
                detail: summary.selectionDetail(rankCount: 30, personalProgress: progress))
            carousel.configure(items: [item], selectedID: "one", reduceMotion: true)
            let card = try XCTUnwrap(carousel.subviews.compactMap { $0 as? NSButton }.first)
            XCTAssertEqual(carousel.selectedItem?.id, "one")
            XCTAssertTrue(item.detail.contains(progress.label))
            XCTAssertTrue(item.detail.contains("1/30"))
            XCTAssertEqual(card.accessibilityLabel(), item.accessibilityName)
            XCTAssertTrue(try XCTUnwrap(card.accessibilityLabel()).contains(progress.label))
            XCTAssertEqual(item.detail, summary.selectionDetail(rankCount: 30, personalProgress: progress))
            if progress != .notPlayed {
                XCTAssertFalse(try XCTUnwrap(card.accessibilityLabel()).contains(LevelPersonalProgress.notPlayed.label))
            }
        }
    }

    @MainActor func testAvailabilityAndProgressExcludeVerificationRatings() throws {
        _ = NSApplication.shared
        let summary = MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Just dig!",
            origin: .official, packName: "Lemmings")
        for availability in [LevelAvailability.locked, .unavailable] {
            for status in LevelContentStatus.allCases {
                let pack = LevelCataloguePack(engine: .classic, id: "one", name: "Lemmings", status: status, levels: [])
                let item = LevelCoverFlowItem(id: "one", title: summary.title, subtitle: pack.selectionSubtitle,
                    detail: summary.selectionDetail(rankCount: 30, personalProgress: .finished),
                    availability: availability)
                let carousel = LevelCoverFlowView(frame: CGRect(x: 0, y: 0, width: 900, height: 500))
                carousel.configure(items: [item], selectedID: "one", reduceMotion: true)
                let card = try XCTUnwrap(carousel.subviews.compactMap { $0 as? NSButton }.first)
                let label = try XCTUnwrap(card.accessibilityLabel())
                XCTAssertEqual(label, item.accessibilityName)
                XCTAssertTrue(label.contains(LevelPersonalProgress.finished.label))
                XCTAssertFalse(label.contains(status.displayName))
                XCTAssertTrue(label.contains(availability.displayName))
                var launched = false
                carousel.onStart = { _ in launched = true }
                carousel.startSelectedItem()
                XCTAssertFalse(launched)
            }
        }
    }

    @MainActor func testLegacyTribesCompletionUsesValidatedCampaignProgressWithoutRetainingAnotherSave() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let campaign = try tribesCampaign(root: root)
        let metadata = (0..<2).map { index in
            Lemmings2PlayWindow.BrowserLevel(selection: .init(tribe: 0, level: index),
                levelID: campaign.levels[index].fingerprint, sourceRevision: "fixture", title: "Fixture",
                isAvailable: index == 0, isCompleted: false)
        }
        let result = Lemmings2Campaign.Result(startingPopulation: 60, saved: 60, medal: .gold,
            levelFingerprint: campaign.levels[0].fingerprint)
        let saved = Lemmings2Campaign.Progress(tribe: 0, level: 1, results: [0: result])
        let finished = Lemmings2PlayWindow.applyingBrowserProgress(try JSONEncoder().encode(saved),
            to: metadata, campaign: campaign)
        XCTAssertEqual(finished.map(\.isCompleted), [true, false])
        XCTAssertEqual(finished.map(\.isAvailable), [true, true])
        XCTAssertTrue(campaign.results.isEmpty)
        let nextResult = Lemmings2Campaign.Result(startingPopulation: 60, saved: 60, medal: .gold,
            levelFingerprint: campaign.levels[1].fingerprint)
        let later = Lemmings2Campaign.Progress(tribe: 0, level: 2, results: [0: result, 1: nextResult])
        let refreshed = Lemmings2PlayWindow.applyingBrowserProgress(try JSONEncoder().encode(later),
            to: finished, campaign: campaign)
        XCTAssertEqual(refreshed.map(\.isCompleted), [true, true])
        let empty = Lemmings2PlayWindow.applyingBrowserProgress(nil, to: finished, campaign: campaign)
        XCTAssertEqual(empty.map(\.isCompleted), [false, false])
        XCTAssertEqual(empty.map(\.isAvailable), [true, false])
        let skipped = Lemmings2Campaign.Progress(tribe: 0, level: 1, results: [:], skipped: [0: 60])
        let skippedLevels = Lemmings2PlayWindow.applyingBrowserProgress(try JSONEncoder().encode(skipped),
            to: metadata, campaign: campaign)
        XCTAssertEqual(skippedLevels.map(\.isCompleted), [false, false])
        XCTAssertEqual(skippedLevels.map(\.isAvailable), [true, true])
        let impossible = Lemmings2Campaign.Result(startingPopulation: 60, saved: 100, medal: .gold,
            levelFingerprint: campaign.levels[0].fingerprint)
        let wrongLevel = Lemmings2Campaign.Result(startingPopulation: 60, saved: 60, medal: .gold,
            levelFingerprint: "different-level")
        let rejected = [
            Data("invalid campaign".utf8),
            try JSONEncoder().encode(Lemmings2Campaign.Progress(version: 2, tribe: 0, level: 1, results: [0: result])),
            try JSONEncoder().encode(Lemmings2Campaign.Progress(tribe: 0, level: 1, results: [0: impossible])),
            try JSONEncoder().encode(Lemmings2Campaign.Progress(tribe: 0, level: 1, results: [0: wrongLevel]))
        ]
        for data in rejected {
            let levels = Lemmings2PlayWindow.applyingBrowserProgress(data, to: finished, campaign: campaign)
            XCTAssertEqual(levels.map(\.isCompleted), [false, false])
            XCTAssertEqual(levels.map(\.isAvailable), [true, false])
        }
    }

    @MainActor func testLegacyChroniclesCompletionUsesValidatedProgressOnEveryMetadataReuse() throws {
        let bytes = Data([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 40, 0, 40, 0]
            + [UInt8](repeating: 0, count: 14))
        let campaign = Lemmings3ClassicCampaign(fanLevel: try Lemmings3Level(data: bytes), tribe: .classic)
        let campaigns = [1: campaign]
        let metadata = [Lemmings3PlayWindow.BrowserLevel(selection: .init(tribe: .classic, level: 0),
            levelID: "fixture", sourceRevision: "fixture", isAvailable: false, isCompleted: false)]
        let saved = Lemmings3ClassicCampaign.Progress(index: 0, population: 20, completed: [0: 20], tribe: .classic)
        let finished = Lemmings3PlayWindow.applyingBrowserProgress([1: try JSONEncoder().encode(saved)],
            to: metadata, campaigns: campaigns)
        XCTAssertEqual(finished.map(\.isCompleted), [true])
        XCTAssertEqual(finished.map(\.isAvailable), [false])
        XCTAssertTrue(campaign.completed.isEmpty)
        let empty = Lemmings3PlayWindow.applyingBrowserProgress([:], to: finished, campaigns: campaigns)
        XCTAssertEqual(empty.map(\.isCompleted), [false])
        var future = saved
        future.version = 2
        let rejected = [
            Data("invalid campaign".utf8),
            try JSONEncoder().encode(future),
            try JSONEncoder().encode(Lemmings3ClassicCampaign.Progress(index: 0, population: 20,
                completed: [0: 100], tribe: .classic)),
            try JSONEncoder().encode(Lemmings3ClassicCampaign.Progress(index: 0, population: 20,
                completed: [0: 20], tribe: .shadow))
        ]
        for data in rejected {
            let levels = Lemmings3PlayWindow.applyingBrowserProgress([1: data], to: finished, campaigns: campaigns)
            XCTAssertEqual(levels.map(\.isCompleted), [false])
        }
    }

    @MainActor func testLegacyNativeCompletionSnapshotsCannotCrossPlayersSessionsSourcesOrSaves() {
        func snapshot(profileID: String = "owner", sessionID: String? = nil,
                      tribesPath: String = "/fixture/tribes", tribesSave: Data? = Data("tribes".utf8),
                      chroniclesPath: String = "/fixture/chronicles", chroniclesSave: Data = Data("chronicles".utf8))
            -> AppDelegate.NativeBrowserProgressSnapshot {
            .init(profileID: profileID, hotSeatID: sessionID,
                lemmings2Root: URL(fileURLWithPath: tribesPath), lemmings2Progress: tribesSave,
                lemmings3Root: URL(fileURLWithPath: chroniclesPath), lemmings3Progress: [1: chroniclesSave])
        }
        let saved = snapshot()
        XCTAssertTrue(saved.matchesPersonalScope(for: "owner", current: saved))
        XCTAssertFalse(saved.matchesPersonalScope(for: "guest", current: saved))
        let otherScopes = [
            snapshot(profileID: "guest"), snapshot(sessionID: "shared"),
            snapshot(tribesPath: "/different/tribes"), snapshot(chroniclesPath: "/different/chronicles")
        ]
        for current in otherScopes {
            XCTAssertFalse(saved.matchesPersonalScope(for: "owner", current: current))
        }
        let changedSaves = [
            snapshot(tribesSave: nil), snapshot(tribesSave: Data("new tribes save".utf8)),
            snapshot(chroniclesSave: Data("new chronicles save".utf8))
        ]
        for current in changedSaves {
            XCTAssertTrue(saved.matchesPersonalScope(for: "owner", current: current))
            XCTAssertNotEqual(saved, current)
        }
        let shared = snapshot(sessionID: "shared")
        XCTAssertFalse(shared.matchesPersonalScope(for: "owner", current: shared))
    }

    @MainActor func testPackSearchResetAndLevelFilterTargets() throws {
        _ = NSApplication.shared
        let packs = [FanLevelOrganisation.Pack(id: "one", title: "First Steps"), .init(id: "two", title: "Second Steps")]
        let page = FanLevelGroupPage(root: FanLevelOrganisation.library(packs), path: [])
        page.onSearch = { [weak page] query in page?.reload(FanLevelOrganisation.library(packs, query: query)) }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 620),
                              styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = page
        page.layoutSubtreeIfNeeded()
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let output = root.appendingPathComponent(".build/catalogue-review")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let artwork = try ClassicMacArtwork(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings"))
        let renderer = MacInterfaceRenderer(interface: try XCTUnwrap(ClassicMacUserInterface(artwork: artwork)))
        func capture(_ name: String) throws {
            page.layoutSubtreeIfNeeded()
            try GameMenuArtwork.withRenderer(renderer) {
                let bitmap = try XCTUnwrap(page.bitmapImageRepForCachingDisplay(in: page.bounds))
                @MainActor func invalidate(_ view: NSView) {
                    view.needsDisplay = true
                    view.subviews.forEach(invalidate)
                }
                invalidate(page)
                if let context = NSGraphicsContext(bitmapImageRep: bitmap) { page.displayIgnoringOpacity(page.bounds, in: context) }
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent(name + ".png"))
            }
        }
        try capture("mac-fan-packs")
        let bar = page.searchBar
        bar.search.stringValue = "missing"
        bar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        XCTAssertTrue(page.groupButtons.isEmpty)
        XCTAssertTrue(bar.clear.isEnabled)
        try capture("mac-empty-packs")
        bar.clear.performClick(nil)
        XCTAssertEqual(page.groups.flatMap(\.packIDs).count, 2)
        page.layoutSubtreeIfNeeded()
        bar.layoutSubtreeIfNeeded()
        let point = bar.search.convert(CGPoint(x: bar.search.bounds.midX, y: bar.search.bounds.midY), to: page.superview)
        XCTAssertTrue(page.hitTest(point) === bar.search)
        for button in page.groupButtons {
            let centre = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: page.superview)
            XCTAssertTrue(page.hitTest(centre) === button)
        }
        let levels = CatalogueFilterBar(searchTitle: "Search levels", progressEnabled: true)
        levels.frame = CGRect(x: 0, y: 0, width: 760, height: 48)
        window.contentView = levels
        levels.layoutSubtreeIfNeeded()
        var filters: [CatalogueProgressFilter] = []
        levels.onChange = { _, filter in filters.append(filter) }
        for _ in 0..<3 { levels.filter.performClick(nil) }
        XCTAssertEqual(filters, [.incomplete, .cleared, .all])
        for control in [levels.search, levels.filter, levels.clear] as [NSControl] {
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            XCTAssertTrue(levels.hitTest(CGPoint(x: control.frame.midX, y: control.frame.midY)) === control)
        }
    }

    private func tribesCampaign(root: URL) throws -> Lemmings2Campaign {
        let levels = root.appendingPathComponent("LEVELS", isDirectory: true)
        try FileManager.default.createDirectory(at: levels, withIntermediateDirectories: true)
        for index in 0..<120 {
            let header = [UInt8](repeating: 0, count: 74)
            var chunks = Data("L2LV".utf8)
            for (tag, body) in [("L2LH", header), ("L2MH", [UInt8(index / 10), 0, 0, 0]),
                                ("L2MP", []), ("L2BO", [])] {
                chunks.append(contentsOf: tag.utf8)
                chunks.append(contentsOf: [0, 0, 0, UInt8(body.count)])
                chunks.append(contentsOf: body)
            }
            let data = Data("FORM".utf8) + Data([0, 0, 0, UInt8(chunks.count)]) + chunks
            try data.write(to: levels.appendingPathComponent(String(format: "LEVEL%03d.DAT", index)))
        }
        return try Lemmings2Campaign(root: root)
    }
}
#endif
