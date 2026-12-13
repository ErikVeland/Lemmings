#if os(iOS) || os(tvOS)
import LemmingsAppCore
import Foundation
import Testing
import UIKit
import LemmingsGameArt
import NxlvKit
import LemmingsMobileCore
@testable import LemmingsMobileUI

#if os(iOS)
@MainActor private final class MenuBackFixtureGesture: UIScreenEdgePanGestureRecognizer {
    override var state: UIGestureRecognizer.State { get { .ended } set {} }
    override func translation(in view: UIView?) -> CGPoint { CGPoint(x: 90, y: 0) }
    override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: 0, y: 0) }
}
#elseif os(tvOS)
@MainActor private final class MenuBackFixturePress: UIPress {
    override var type: UIPress.PressType { .menu }
}
#endif

private final class DeferredRewindSession: MobileGameSession {
    let engineIdentifier: String
    let engineFingerprint = "deferred-rewind"
    let levelIdentifier = "deferred-rewind"
    let levelIndex = 0
    let levelFingerprint = "deferred-rewind"
    let levelSize = MobileSize(width: 128, height: 64)
    let ticksPerSecond = 25.0
    let supportsRewind = true
    var currentTick = 500
    var allowCommit = false
    private(set) var seeks: [Int] = []

    init(engineIdentifier: String) {
        self.engineIdentifier = engineIdentifier
    }

    var snapshot: MobileGameSnapshot {
        .init(tick: currentTick, released: 1, total: 1, saved: 0, required: 1,
              remainingSeconds: 100, releaseRate: nil, isComplete: false, didWin: false,
              isEndingRun: false, skills: [])
    }

    func prepareSeek(to tick: Int, backwardSteps: Int) -> MobileSeekOperation? {
        seeks.append(tick)
        return MobileSeekOperation { [weak self] _ in
            guard let self, allowCommit else { return false }
            currentTick = tick
            return true
        }
    }

    func tick() { currentTick += 1 }
    func targetCandidates(for control: Int) -> [MobileTargetCandidate] { [] }
    func assign(control: Int, to target: Int) -> Bool { false }
    func adjustReleaseRate(by delta: Int) -> Bool { false }
    func beginEndRun() -> Bool { false }
    func undoEndRun() -> Bool { false }
    func checkpointPayload() throws -> Data { Data() }
    func restoreCheckpointPayload(_ data: Data) throws {}
    func render(highlight: MobileTargetSelection?) throws -> MobilePixelFrame {
        try .init(width: 128, height: 64, rgba: Data(repeating: 0, count: 128 * 64 * 4))
    }
}

@MainActor struct MobileOverlayReturnTests {
    #if os(tvOS)
    @Test func tvBackFromPauseReturnsToPlanning() async throws {
        let session = DeferredRewindSession(engineIdentifier: "fixture")
        try await withGame(session: session) { game in
            let started = game.playState.resume(isForeground: true, isInterrupted: false)
            #expect(started)
            game.pressesBegan([MenuBackFixturePress()], with: nil)
            #expect(game.overlayCanvas.page.pause != nil)
            #expect(game.overlayCanvas.page.footer.prefix(3).map(\.id) == ["0", "1", "2"])
            game.overlayCanvas.layoutIfNeeded()
            let actions = game.overlayCanvas.accessibilityElements?.compactMap { $0 as? UIButton } ?? []
            #expect(actions.contains { $0.accessibilityIdentifier == "menu.0" })
            #expect(!actions.contains { $0.accessibilityIdentifier == "menu.preview.play" })
            game.pressesBegan([MenuBackFixturePress()], with: nil)
            #expect(game.overlay.isHidden)
            #expect(game.playState.phase == .planning)
            #expect(game.session.snapshot.tick == 500)
        }
    }
    #endif

    private func withGame(session suppliedSession: (any MobileGameSession)? = nil,
                          _ body: @MainActor (MobileGameViewController) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let previous = UserDefaults.standard.object(forKey: MobileSettings.activeProfileKey)
        let runtime = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
            attributes: [UInt16](repeating: 0, count: 128 * 64), entrance: .init(x: 20, y: 20),
            exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 20, releaseDelay: 0))
        let session = Lemmings3MobileSession(runtime: runtime, engineFingerprint: "fixture", levelIdentifier: "fixture",
            levelIndex: 0, levelFingerprint: "fixture", renderer: { _, _ in
                try MobilePixelFrame(width: 128, height: 64, rgba: Data(repeating: 0, count: 128 * 64 * 4))
            })
        let game = MobileGameViewController(summary: .init(index: 0, rank: "Tribe", number: 1, title: "Fixture"),
            session: suppliedSession ?? session, checkpointStore: .init(url: directory.appendingPathComponent("current.json")),
            restoredCheckpoint: nil, settingsProfileID: "overlay-return-test")
        defer {
            game.viewDidDisappear(false)
            UserDefaults.standard.set(previous, forKey: MobileSettings.activeProfileKey)
            try? FileManager.default.removeItem(at: directory)
        }
        game.loadViewIfNeeded()
        game.view.frame = CGRect(x: 0, y: 0, width: 834, height: 1194)
        game.view.layoutIfNeeded()
        try await body(game)
    }

    @Test func helpAndRestartCancelRestoreTheCallerAndItsActions() async throws {
        try await withGame { game in
            var presses = 0
            game.showCustomOverlay(title: "Game controls", details: ["Fixture"], actions: [
                ("Back", { presses += 1 }), ("Selected action", { presses += 10 }),
            ])
            game.overlayCanvas.focusedID = "1"
            let source = game.overlayCanvas.page
            let overlays: [() -> Void] = [{ game.showControlsHelp() }, game.showRestartLevel]
            for open in overlays {
                open()
                game.overlayCanvas.goBack()
                #expect(game.overlayCanvas.page == source)
                #expect(game.overlayCanvas.focusedID == "1")
                #expect(game.playState.phase == .ready && game.session.snapshot.tick == 0)
                game.overlayCanvas.onAction?("1")
            }
            #expect(presses == 20)
        }
    }

    @Test func hintStagesReturnToTheOriginalCallerWithoutStartingReady() async throws {
        try await withGame { game in
            var presses = 0
            game.showCustomOverlay(title: "Game controls", details: ["Fixture"], actions: [
                ("Back", {}), ("Selected action", { presses += 1 }),
            ])
            game.overlayCanvas.focusedID = "1"
            let source = game.overlayCanvas.page
            game.showHints(stage: 1)
            for _ in 0..<200 where game.overlayCanvas.page.details.contains(GameLocalisation.text("Loading...")) {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(!game.overlayCanvas.page.details.contains(GameLocalisation.text("Loading...")))
            game.overlayCanvas.goBack()
            #expect(game.overlayCanvas.page == source)
            #expect(game.overlayCanvas.focusedID == "1")
            #expect(game.playState.phase == .ready && game.session.snapshot.tick == 0)
            game.overlayCanvas.onAction?("1")
            #expect(presses == 1)
        }
    }

    @Test func gameplayHintTargetReturnsToPlanningAndCancelsPendingLoad() async throws {
        try await withGame { game in
            game.resumePlay(offerSkillSelectionChoice: false)
            let tick = game.session.snapshot.tick
            let hint = try #require(game.hud.hintButton)
            let centre = CGPoint(x: hint.frame.midX, y: hint.frame.midY)
            #expect(game.hud.hitTest(centre, with: nil) === hint)
            #if os(tvOS)
            game.tvPointerPoint = game.hud.convert(centre, to: game.view)
            #expect(game.activateTVPointerControl())
            #else
            hint.sendActions(for: .touchDown)
            hint.sendActions(for: .touchUpInside)
            #endif
            #expect(game.playState.phase == .planning)
            #expect(!game.overlay.isHidden)
            game.overlayCanvas.goBack()
            try await Task.sleep(for: .milliseconds(100))
            #expect(game.overlay.isHidden)
            #expect(game.hud.isUserInteractionEnabled)
            #expect(game.playState.phase == .planning)
            #expect(game.session.snapshot.tick == tick)
        }
    }

    @Test func landscapeSettingsTabsReturnToTheOriginalPausedCaller() async throws {
        try await withGame { game in
            let library = MobileLibraryViewController()
            library.view.frame = CGRect(x: 0, y: 0, width: 1194, height: 834)
            library.addChild(game)
            defer { game.willMove(toParent: nil); game.removeFromParent() }
            game.view.frame = library.view.bounds
            game.showCustomOverlay(title: "Caller", details: [], actions: [("Back", {})])
            let caller = game.overlayCanvas.page
            let snapshot = game.session.snapshot
            game.showInGameSettings()
            #expect(game.overlayCanvas.page.settingsTabs?.first(where: { $0.selected })?.id == "settingsTab.gameplay")
            for id in ["settingsTab.audio", "settingsTab.privacy", "settingsTab.controller"] {
                game.settingsTabs.activate(id)
                #expect(game.overlayCanvas.page.settingsTabs?.first(where: { $0.selected })?.id == id)
                #expect(game.playState.phase == .ready && game.session.snapshot == snapshot)
                #expect(game.globalNavigation.frame.minY >= game.overlay.frame.maxY)
            }
            game.overlayCanvas.goBack()
            #expect(game.overlayCanvas.page == caller)
            #expect(game.playState.phase == .ready && game.session.snapshot == snapshot)
        }
    }

    @Test func settingsBackRetracesTheGroupAndCaller() async throws {
        try await withGame { game in
            let library = MobileLibraryViewController()
            library.addChild(game)
            defer { game.willMove(toParent: nil); game.removeFromParent() }
            game.showCustomOverlay(title: "Caller", details: [], actions: [("Back", {})])
            let caller = game.overlayCanvas.page
            game.showInGameSettings()
            let settings = game.overlayCanvas.page
            game.overlayCanvas.onAction?("settingsGroup.gameplay")
            #expect(game.overlayCanvas.page != settings)
            game.overlayCanvas.goBack()
            #expect(game.overlayCanvas.page == settings)
            game.overlayCanvas.goBack()
            #expect(game.overlayCanvas.page == caller)
            #expect(game.playState.phase == .ready)
        }
    }

    @Test func saveCancelRestoresTheCallerWithoutExitingLater() async throws {
        try await withGame { game in
            var exits = 0
            game.onExit = { _ in exits += 1 }
            game.showCustomOverlay(title: "Game controls", details: ["Fixture"], actions: [("Back", {})])
            let source = game.overlayCanvas.page
            game.leaveToLibrary()
            game.overlayCanvas.goBack()
            for _ in 0..<20 { await Task.yield() }
            #expect(game.overlayCanvas.page == source)
            #expect(game.playState.phase == .ready && exits == 0)
        }
    }

    @Test func mainMenuSaveCanBeCancelledWithoutExitingLater() async throws {
        try await withGame { game in
            var exits = 0
            game.onExit = { _ in exits += 1 }
            game.showCustomOverlay(title: "Settings", details: ["Fixture"], actions: [("Back", {})])
            let source = game.overlayCanvas.page
            game.leaveToMainMenu()
            game.overlayCanvas.goBack()
            for _ in 0..<20 { await Task.yield() }
            #expect(game.overlayCanvas.page == source)
            #expect(game.playState.phase == .ready && exits == 0)
            #expect(game.globalNavigation.isUserInteractionEnabled)
        }
    }

    #if os(iOS)
    @Test(arguments: ["classic-dos", "lemmings2", "lemmings3", "neolemmix"])
    func playResumesFromFastRewindInOnePress(engine: String) async throws {
        let session = DeferredRewindSession(engineIdentifier: engine)
        session.allowCommit = true
        try await withGame(session: session) { game in
            game.gameSettings.classic.reduceMotion = true
            game.inputSpeed = GameplaySpeed(legacyMultiplier: 3)
            game.resumePlay(offerSkillSelectionChoice: false)
            let now = ProcessInfo.processInfo.systemUptime
            game.inputSpeed.setFast(true, at: now)
            game.updateInputSpeed(at: now)
            #expect(game.speed == 3 && !game.paused)

            game.hud.onAction?(.pause)
            #expect(game.speed == 1 && !game.paused)
            game.inputSpeed.setFast(true, at: now)
            game.updateInputSpeed(at: now)

            game.hud.onAction?(.rewind)
            #expect(game.paused && game.speed == 3)
            #expect(session.seeks.count == 1)
            game.hud.onAction?(.pause)
            #expect(game.speed == 1 && !game.paused)
        }
    }
    #endif

    #if os(tvOS)
    @Test(arguments: ["classic-dos", "lemmings2", "lemmings3", "neolemmix"])
    func gameControlsKeepFocusAndFinishQueuedRewind(engine: String) async throws {
        let session = DeferredRewindSession(engineIdentifier: engine)
        try await withGame(session: session) { game in
            game.gameSettings.classic.reduceMotion = true
            game.resumePlay()
            game.showTVControls()
            let page = game.overlayCanvas.page
            let rewind = try #require(page.rows.first { $0.title == GameLocalisation.text("REWIND") })
            let initialTick = session.currentTick
            game.overlayCanvas.focusAction(rewind.id)

            for _ in 0..<2 {
                let button = try #require(game.overlayCanvas.preferredFocusEnvironments.first as? UIButton)
                #expect(button.accessibilityIdentifier == "menu." + rewind.id)
                #expect(button.accessibilityActivate())
                #expect(game.overlayCanvas.page == page && !game.overlay.isHidden)
                #expect(game.overlayCanvas.focusedID == rewind.id && game.paused)
                #expect(session.currentTick == initialTick)
            }
            #expect(session.seeks.count == 1)

            session.allowCommit = true
            for _ in 0..<200 where session.seeks.count < 2 || session.currentTick != session.seeks.last {
                try await Task.sleep(for: .milliseconds(5))
            }
            let firstTarget = try #require(session.seeks.first)
            let lastTarget = try #require(session.seeks.last)
            #expect(lastTarget < firstTarget && firstTarget < initialTick)
            #expect(session.currentTick == lastTarget)

            let step = try #require(page.rows.first { $0.title == GameLocalisation.text("STEP FORWARD") })
            game.overlayCanvas.focusAction(step.id)
            game.overlayCanvas.activateFocused()
            #expect(session.currentTick == lastTarget + 1)
            #expect(game.overlayCanvas.focusedID == step.id && game.paused)
        }
    }

    @Test func speedChoicesReturnRemoteFocusToSpeedAfterSelectionOrBack() async throws {
        try await withGame { game in
            game.resumePlay()
            game.inputSpeed.variableEnabled = true
            game.showTVControls()
            let speed = try #require(game.overlayCanvas.page.rows.first { $0.title == GameLocalisation.text("Speed 1X") })
            for id in ["5", "back"] {
                game.overlayCanvas.focusAction(speed.id)
                game.overlayCanvas.activateFocused()
                let selected = game.overlayCanvas.page.rows.first(where: \.selected)
                let current = try #require(selected)
                #expect(current.id == game.overlayCanvas.focusedID)
                game.overlayCanvas.onAction?(id)
                #expect(game.inputSpeed.target == 5)
                #expect(game.overlayCanvas.focusedID == speed.id)
                let button = try #require(game.overlayCanvas.preferredFocusEnvironments.first as? UIButton)
                #expect(button.accessibilityIdentifier == "menu." + speed.id)
                #expect(game.paused)
            }
        }
    }
    #endif

    #if os(iOS)
    @Test func unfoldingWhileChoosingSpeedKeepsThePageAndRestoresThePriorPlayState() async throws {
        try await withGame { game in
            game.gameSettings.classic.variableSpeedEnabled = true
            game.inputSpeed.variableEnabled = true
            game.gameSettings.pauseToAssign = false
            game.resumePlay()
            game.handle(.skill(2))
            for wasRunning in [true, false] {
                if !wasRunning { game.pauseForPlanning() }
                game.view.frame.size = CGSize(width: 495, height: 720)
                game.view.layoutIfNeeded()
                game.handle(.speedPicker)
                game.overlayCanvas.focusAction("5")
                let page = game.overlayCanvas.page
                let snapshot = game.session.snapshot
                for size in [CGSize(width: 100, height: 100), CGSize(width: 834, height: 1194)] {
                    game.view.frame.size = size
                    game.view.layoutIfNeeded()
                    #expect(game.overlayCanvas.page == page)
                    #expect(game.overlayCanvas.focusedID == "5")
                    #expect(game.paused && game.session.snapshot == snapshot)
                }
                game.overlayCanvas.activateFocused()
                #expect(game.overlay.isHidden && game.paused != wasRunning)
                #expect(game.inputSpeed.target == 5 && game.selectedControl == 2)
                let speed = try #require(game.hud.speedFocusButton)
                #expect(speed.accessibilityTraits.contains(.selected))
            }
        }
    }
    #endif

    #if os(iOS)
    @Test func edgeBackUsesTheVisibleMenusReturnActionAndIsDisabledDuringPlay() async throws {
        try await withGame { game in
            var backs = 0
            game.showCustomOverlay(title: "Controls", details: [], actions: [("Back", { backs += 1 })])
            let gesture = try #require(game.view.gestureRecognizers?.first { $0 is UIScreenEdgePanGestureRecognizer })
            #expect(gesture.isEnabled)
            game.perform(NSSelectorFromString("menuEdgeBack:"), with: MenuBackFixtureGesture())
            #expect(backs == 1)
            game.overlay.isHidden = true
            #expect(!gesture.isEnabled && game.globalNavigation.isHidden)
            game.perform(NSSelectorFromString("menuEdgeBack:"), with: MenuBackFixtureGesture())
            #expect(backs == 1 && game.session.snapshot.tick == 0)
        }
    }
    #endif
}
#endif
