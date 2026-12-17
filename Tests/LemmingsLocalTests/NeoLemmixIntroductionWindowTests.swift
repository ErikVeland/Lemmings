#if os(macOS)
import AppKit
import Foundation
import LemmingsAppCore
import NxlvKit
import XCTest
@testable import LemmingsLocal

final class NeoLemmixIntroductionWindowTests: XCTestCase {
    @MainActor private func render(_ page: NSView, name: String) throws {
        page.window?.contentView?.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(page.bitmapImageRepForCachingDisplay(in: page.bounds))
        page.displayIgnoringOpacity(page.bounds, in: try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap)))
        if let path = ProcessInfo.processInfo.environment["LEMMINGS_INTRO_RENDER_DIR"] {
            let file = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        }
    }

    @MainActor func testFirstProfileOffersThreeAccessibleDestinationsAndPreservesThePlayer() throws {
        _ = NSApplication.shared
        let previous = ArcadeStore.shared
        defer { ArcadeStore.shared = previous }
        for (label, expected) in [("Play", ArcadeView.FirstDestination.play), ("Guided play", .guide), ("Library", .library)] {
            let storage = try AppStorage.temporary(named: "neo-profile-" + expectedLabel(label))
            defer {
                GameScreen.shared.dismissAll()
                GameScreen.shared.gameWindow = nil
                storage.removeTemporaryFiles()
            }
            ArcadeStore.shared = ArcadeStore(file: ArcadeStore.recordsFile(storage: storage))
            let telemetry = AnonymousTelemetry(storage: storage, endpoint: storage.resources)
            let consent = TelemetryConsentWindow(telemetry: telemetry)
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 720),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            var chosen: ArcadeView.FirstDestination?
            let page = AppDelegate.presentFirstProfile(in: window, storage: storage, consent: consent, worldwide: "",
                introduction: { chosen = $0 }, onPlay: { XCTFail("Lost first destination") })
            try render(page, name: "mac-profile")
            let controls = page.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement } ?? []
            let actions = try ["Play", "Guided play", "Library"].map { title in
                try XCTUnwrap(controls.first { $0.accessibilityLabel() == title })
            }
            for action in actions {
                let bounds = action.accessibilityFrame()
                XCTAssertGreaterThan(bounds.width, 44)
                XCTAssertGreaterThan(bounds.height, 44)
                XCTAssertEqual(actions.filter { $0.accessibilityFrame().intersects(bounds) }.count, 1)
            }
            try XCTUnwrap(controls.first { $0.accessibilityRole() == .textField }).setAccessibilityValue("MIX")
            XCTAssertTrue(try XCTUnwrap(actions.first { $0.accessibilityLabel() == label }).accessibilityPerformPress())
            XCTAssertEqual(chosen, expected)
            XCTAssertFalse(consent.isShowing)
            XCTAssertFalse(AppDelegate.needsFirstProfile(in: storage))
            XCTAssertEqual(ArcadeStore(file: ArcadeStore.recordsFile(storage: storage)).records.activeProfile.initials, "MIX")
        }
    }

    @MainActor func testAuthorNotesCanBeReadDismissedAndReopenedWithoutRevealingTheNextStage() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 720),
                              styleMask: [.titled], backing: .buffered, defer: false)
        defer {
            GameScreen.shared.dismissAll()
            GameScreen.shared.gameWindow = nil
        }
        let level = try XCTUnwrap(NxlvLevel(text: """
            TITLE First rescue
            AUTHOR Course author
            LEMMINGS 1
            SAVE_REQUIREMENT 1
            WIDTH 160
            HEIGHT 80
            $SKILLSET
              DIGGER 5
            $END
            $PRETEXT
              LINE Reach the exit.
              LINE
              LINE Press [HOTKEY:Pause].
            $END
            """))
        let lesson = try XCTUnwrap(NeoLemmixLesson(level: level)?.stage(for: .mouse))
        let deck = LevelHintDeck.practice(title: level.title, skills: ["digger"]).addingLesson(lesson)
        let hints = LevelHintWindow()
        var played = false, left = false
        hints.showIntroduction(deck, owner: window, play: { played = true }, library: { left = true })
        let opening = try XCTUnwrap(hints.page)
        try render(opening, name: "mac-guide")
        let play = try XCTUnwrap(opening.controllerInitialControl as? NSButton)
        XCTAssertEqual(play.title.lowercased(), "play")
        play.performClick(nil)
        XCTAssertTrue(played && !left && hints.page == nil)
        hints.showIntroduction(deck, owner: window, play: { XCTFail("Back started play") }, library: { left = true })
        try XCTUnwrap(hints.page).controllerBackButton.performClick(nil)
        XCTAssertTrue(left && hints.page == nil)
        for _ in 0..<2 {
            hints.show(deck, owner: window)
            let page = try XCTUnwrap(hints.page)
            try render(page, name: "mac-lesson")
            let spoken = page.body.subviews.compactMap { $0.accessibilityValue() as? String }.joined()
            XCTAssertTrue(spoken.contains("Course author"))
            XCTAssertTrue(spoken.contains("Shift+R"))
            XCTAssertFalse(spoken.contains("HOTKEY"))
            XCTAssertEqual(hints.revealedTier, 0)
            try XCTUnwrap(page.controllerInitialControl as? NSButton).performClick(nil)
            XCTAssertEqual(hints.revealedTier, 1)
            page.controllerBackButton.performClick(nil)
            XCTAssertNil(hints.page)
        }
    }

    private func expectedLabel(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: " ", with: "-")
    }
}
#endif
