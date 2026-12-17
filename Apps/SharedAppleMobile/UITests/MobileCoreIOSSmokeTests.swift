import LemmingsMobileCore
import XCTest
import notify

final class MobileCoreIOSSmokeTests: XCTestCase {
    // Allow for floating-point error when XCTest converts screen coordinates to points.
    private let minimumHitSize = CGFloat(MobileLayoutEngine.minimumControlExtent) - 1e-9

    func testProductionPortraitHUDOnOriginalIPadPro() {
        for size in [MobileSize(width: 768, height: 1024), .init(width: 1024, height: 1366)] {
            let layout = MobileHUDLayout.make(container: size, safeArea: MobileInsets(top: 20),
                hasRate: true, skillCount: 8, supportsRewind: true)
            XCTAssertNotNil(layout.portrait)
            XCTAssertEqual(layout.interface.controlsFrame.height, 176)
            XCTAssertEqual(layout.interface.statusFrame.height, 44)
            XCTAssertEqual(layout.interface.playfieldFrame.minY, 64)
            XCTAssertEqual(layout.interface.playfieldFrame.height, size.height - 240)
            XCTAssertEqual(layout.interface.playfieldFrame.maxY, layout.interface.controlsFrame.minY)
            XCTAssertEqual(layout.interface.controlsFrame.maxY, size.height)
            XCTAssertEqual(layout.portrait?.skills.height, 80)
            XCTAssertEqual(layout.portrait?.minimap.height, 44)
            XCTAssertTrue(layout.interface.controlFrames.allSatisfy {
                $0.width >= 44 && $0.height >= 44
                    && $0.minX >= 0 && $0.maxX <= size.width
                    && $0.minY >= 20 && $0.maxY <= size.height
            })
            XCTAssertEqual(layout.interface.controlFrames.last?.width, 44)
        }
    }

    func testLayoutTouchAndLifecycleContractsOnIOS() {
        let layout = MobileLayoutEngine.make(
            container: MobileSize(width: 390, height: 844),
            safeArea: MobileInsets(top: 47, bottom: 34),
            controlCount: 13
        )
        XCTAssertEqual(layout.controlFrames.count, 13)
        XCTAssertTrue(layout.controlFrames.allSatisfy {
            $0.width >= MobileLayoutEngine.minimumControlExtent
                && $0.height >= MobileLayoutEngine.minimumControlExtent
        })

        let duoClosed = MobileLayoutEngine.make(
            container: MobileSize(width: 330, height: 460),
            safeArea: MobileInsets(top: 12, bottom: 12),
            controlCount: 16
        )
        let duoOpen = MobileLayoutEngine.make(
            container: MobileSize(width: 650, height: 465),
            safeArea: MobileInsets(top: 12, bottom: 12),
            controlCount: 16
        )
        XCTAssertEqual(duoClosed.controlsPlacement, .trailingRail)
        XCTAssertEqual(duoOpen.controlsPlacement, .trailingRail)
        XCTAssertGreaterThan(duoOpen.playfieldFrame.width, duoClosed.playfieldFrame.width)

        var touch = MobileTouchRouter(movementThreshold: 8)
        _ = touch.began(id: 1, at: MobilePoint(x: 10, y: 10), time: 1)
        XCTAssertTrue(touch.moved(id: 1, to: MobilePoint(x: 30, y: 10)).contains(.cancelPreview))
        XCTAssertEqual(
            touch.ended(id: 1, at: MobilePoint(x: 30, y: 10), time: 1.2),
            [.cancelPreview]
        )

        var lifecycle = MobileLifecycleState()
        XCTAssertTrue(lifecycle.handle(.becameInactive).contains(.saveCheckpoint(.suspension)))
        XCTAssertTrue(lifecycle.handle(.becameActive).contains(.showResumeControl))
        XCTAssertTrue(lifecycle.isPaused)
    }

    @MainActor func testGameDataOffersSeparateImportRoutes() {
        let app = XCUIApplication()
        app.launchEnvironment["LEMMINGS_TEST_AUDIO"] = "muted"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-FirstLaunchProfileCompleteV1", "YES"]
        app.launch()

        let settings = app.buttons["menu.settings"]
        let classicImport = app.buttons["menu.import.classic"]
        let welcomeAction = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND label IN %@", "navigation.back", ["Continue", "Not now"]
        )).firstMatch
        for _ in 0..<3 {
            let ready = NSPredicate { _, _ in
                settings.exists || classicImport.exists || welcomeAction.exists
            }
            guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: app)], timeout: 15) == .completed else {
                XCTFail("Startup must show the main menu, import routes or a welcome action")
                return
            }
            if settings.exists || classicImport.exists { break }
            welcomeAction.tap()
        }

        if !classicImport.waitForExistence(timeout: 2) {
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            let data = app.buttons.matching(NSPredicate(
                format: "identifier IN %@", ["menu.data", "data"]
            )).firstMatch
            XCTAssertTrue(data.waitForExistence(timeout: 5))
            data.tap()
        }

        for game in ["classic", "lemmings2", "lemmings3", "neoLemmix"] {
            let button = app.buttons["menu.import.\(game)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing import route for \(game)")
            XCTAssertTrue(button.isHittable, "Import route for \(game) must be reachable")
            XCTAssertGreaterThanOrEqual(button.frame.width, minimumHitSize)
            XCTAssertGreaterThanOrEqual(button.frame.height, minimumHitSize)
        }
    }

    @MainActor func testLemmings3DirectionPickerHasReachableAccessibleTargets() {
        let app = XCUIApplication()
        app.launchEnvironment["LEMMINGS_TEST_AUDIO"] = "muted"
        app.launchArguments.append("--ui-test-l3-direction-picker")
        app.launch()

        let directions = [
            ("upleft", "Up-left"), ("up", "Up"), ("upright", "Up-right"),
            ("left", "Left"), ("right", "Right"),
            ("downleft", "Down-left"), ("down", "Down"), ("downright", "Down-right"),
            ("cancel", "Cancel tool direction")
        ]
        for (identifier, label) in directions {
            let button = app.buttons["game.l3.direction.\(identifier)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing L3 direction target \(identifier)")
            XCTAssertTrue(button.isHittable, "L3 direction target \(identifier) must be reachable")
            XCTAssertGreaterThanOrEqual(button.frame.width, minimumHitSize)
            XCTAssertGreaterThanOrEqual(button.frame.height, minimumHitSize)
            XCTAssertEqual(button.label, label)
        }

        let down = app.buttons["game.l3.direction.down"]
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "L3 Direction Picker"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        down.tap()
        XCTAssertTrue(down.waitForExistence(timeout: 2), "An invalid tool direction must keep the picker open")

        let cancel = app.buttons["game.l3.direction.cancel"]
        cancel.tap()
        XCTAssertFalse(cancel.waitForExistence(timeout: 1), "Cancel must close the direction picker")

        app.terminate()
        app.launch()
        let up = app.buttons["game.l3.direction.up"]
        XCTAssertTrue(up.waitForExistence(timeout: 5))
        up.tap()
        XCTAssertFalse(up.waitForExistence(timeout: 1), "An accepted tool direction must close the picker")
    }

    @MainActor func testLemmings3PlayfieldExposesAccessibleTargetAndSkillState() {
        let app = XCUIApplication()
        app.launchEnvironment["LEMMINGS_TEST_AUDIO"] = "muted"
        app.launchEnvironment["LEMMINGS_TEST_LANGUAGE"] = "en"
        app.launchArguments.append("--ui-test-accessible-targeting")
        app.launch()

        let playfield = app.descendants(matching: .any).matching(identifier: "game.playfield").firstMatch
        XCTAssertTrue(playfield.waitForExistence(timeout: 5))
        XCTAssertEqual(playfield.label, "Game playfield")
        let isLemmix = Bundle(for: Self.self).bundleIdentifier?.contains("ultimatelemmix") == true
        let target = isLemmix ? "Eligible Lemmix 1 of 1" : "Eligible lemming 1 of 1"
        let selected = NSPredicate(format: "value CONTAINS %@ AND value CONTAINS %@", target, "Skill: Use")
        let selection = XCTNSPredicateExpectation(predicate: selected, object: playfield)
        XCTAssertEqual(XCTWaiter.wait(for: [selection], timeout: 5), .completed, playfield.value as? String ?? "")
    }

    @MainActor func testLemmings3AccessibleAssignmentOpensNativeDirectionPicker() {
        let app = XCUIApplication()
        app.launchEnvironment["LEMMINGS_TEST_AUDIO"] = "muted"
        app.launchEnvironment["LEMMINGS_TEST_LANGUAGE"] = "en"
        app.launchArguments.append("--ui-test-accessible-assignment")
        app.launch()

        let up = app.buttons["game.l3.direction.up"]
        XCTAssertTrue(up.waitForExistence(timeout: 5))
        XCTAssertTrue(up.isHittable)
        XCTAssertGreaterThanOrEqual(up.frame.width, minimumHitSize)
        XCTAssertGreaterThanOrEqual(up.frame.height, minimumHitSize)
    }

    @MainActor func testLemmings3DirectionPickerCancelsAfterRotation() {
        let device = XCUIDevice.shared
        let originalOrientation = device.orientation
        defer { device.orientation = originalOrientation == .unknown ? .portrait : originalOrientation }
        device.orientation = .portrait

        let app = XCUIApplication()
        app.launchEnvironment["LEMMINGS_TEST_AUDIO"] = "muted"
        app.launchArguments.append("--ui-test-l3-direction-picker")
        let landscape = "academy.glasscode.uitest.landscape." + UUID().uuidString
        app.launchEnvironment["LEMMINGS_TEST_LANDSCAPE"] = landscape
        app.launch()

        let up = app.buttons["game.l3.direction.up"]
        XCTAssertTrue(up.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        let rotated = NSPredicate { _, _ in window.frame.width > window.frame.height }
        XCTAssertFalse(rotated.evaluate(with: window), "Fixture must begin in portrait")
        device.orientation = .landscapeLeft
        if !rotated.evaluate(with: window) { notify_post(landscape) }
        guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: rotated, object: window)], timeout: 5) == .completed else {
            XCTFail("The game window stayed in portrait. Its frame is \(window.frame).")
            return
        }
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: up)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 2), .completed,
                       "The direction picker stayed open after the playfield rotated.")
    }
}
