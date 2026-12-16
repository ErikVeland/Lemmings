#if os(macOS)
import AppKit
import LemmingsAppCore
import XCTest
@testable import LemmingsLocal

final class NewHotSeatWindowTests: XCTestCase {
    @MainActor private func openSetup(in window: NSWindow) throws -> ArcadeView {
        let picker = try XCTUnwrap(GameScreen.shared.controllerPage(in: window) as? GameMenuPage)
        let buttons = picker.controllerBackButton.superview?.subviews.compactMap { $0 as? NSButton }
        let fresh = try XCTUnwrap(buttons?.first { $0.title == L10n.text("New Hot Seat") })
        fresh.performClick(nil)
        return try XCTUnwrap(GameScreen.shared.controllerPage(in: window) as? ArcadeView)
    }

    @MainActor private func controls(_ page: ArcadeView, capture: String? = nil) throws -> [GameAccessibleElement] {
        page.window?.contentView?.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(page.bitmapImageRepForCachingDisplay(in: page.bounds))
        page.displayIgnoringOpacity(page.bounds, in: try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap)))
        if let capture, let path = ProcessInfo.processInfo.environment["LEMMINGS_HOT_SEAT_RENDER_DIR"] {
            let file = URL(fileURLWithPath: path).appendingPathComponent(capture + ".png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        }
        return page.accessibilityChildren()?.compactMap { $0 as? GameAccessibleElement }
            .filter { $0.accessibilityRole() == .button } ?? []
    }

    @MainActor func testNewHotSeatStagesEditsAndCommitsOnceForTheSamePlayers() throws {
        _ = NSApplication.shared
        let storage = try AppStorage.temporary(named: "new-hot-seat-setup")
        let original = ArcadeStore.shared
        let store = ArcadeStore(storage: storage, bundledProofs: nil)
        ArcadeStore.shared = store
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 720),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            GameScreen.shared.dismissAll()
            GameScreen.shared.gameWindow = nil
            window.close()
            ArcadeStore.shared = original
            storage.removeTemporaryFiles()
        }
        let host = store.records.activeProfileID
        let guest = try XCTUnwrap(store.addProfile(initials: "UVA", portrait: 0, select: false))
        store.prepareHotSeat()
        let archive = try XCTUnwrap(store.hotSeatID)
        XCTAssertTrue(store.startNewHotSeat())
        let active = try XCTUnwrap(store.hotSeatID)
        XCTAssertTrue(store.passSessionTurn(after: host))
        ArcadeWindow.shared.showSavedSessions(owner: window)
        let page = try openSetup(in: window)
        let initial = try controls(page, capture: "mac-new")
        let rule = ArcadeStore.TurnPolicy.atFirstFail.title
        XCTAssertFalse(initial.contains { $0.accessibilityLabel() == L10n.text("New Hot Seat") })
        XCTAssertTrue(try XCTUnwrap(initial.first { $0.accessibilityLabel() == rule }).accessibilityPerformPress())
        XCTAssertTrue(try XCTUnwrap(initial.first { $0.accessibilityLabel()?.contains(guest.initials) == true }).accessibilityPerformPress())
        let incomplete = try controls(page, capture: "mac-single")
        XCTAssertFalse(incomplete.contains { $0.accessibilityLabel() == L10n.text("Choose a game") })
        XCTAssertTrue(try XCTUnwrap(incomplete.first { $0.accessibilityLabel() == L10n.text("Back") }).accessibilityPerformPress())
        XCTAssertEqual(store.hotSeatID, active)
        XCTAssertEqual(store.sessionProfileIDs, [host, guest.id])
        XCTAssertEqual(store.playingProfileID, guest.id)
        XCTAssertEqual(store.turnPolicy, .everyLevel)
        XCTAssertEqual(store.savedHotSeats.map(\.id), [archive])

        let second = try controls(openSetup(in: window))
        XCTAssertTrue(try XCTUnwrap(second.first { $0.accessibilityLabel() == rule }).accessibilityPerformPress())
        let choice = try XCTUnwrap(second.first { $0.accessibilityLabel() == L10n.text("Choose a game") })
        XCTAssertGreaterThanOrEqual(choice.accessibilityFrame().height, 44)
        XCTAssertTrue(choice.accessibilityPerformPress())
        let reopened = ArcadeStore(storage: storage, bundledProofs: nil)
        XCTAssertNotEqual(try XCTUnwrap(reopened.hotSeatID), active)
        XCTAssertEqual(reopened.playingProfileID, host)
        XCTAssertEqual(reopened.turnPolicy, .atFirstFail)
        XCTAssertEqual(Set(reopened.savedHotSeats.map(\.id)), [archive, active])
        XCTAssertTrue(reopened.resumeHotSeat(id: active))
        XCTAssertEqual(reopened.playingProfileID, guest.id)
        XCTAssertEqual(reopened.turnPolicy, .everyLevel)

        store.endHotSeat()
        ArcadeWindow.shared.showSavedSessions(owner: window)
        let solo = try openSetup(in: window)
        XCTAssertNil(store.hotSeatID)
        solo.back()
        XCTAssertNil(store.hotSeatID)
        XCTAssertEqual(store.savedHotSeats.count, 3)
    }
}
#endif
