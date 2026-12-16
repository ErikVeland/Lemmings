#if os(iOS) || os(tvOS)
import LemmingsAppCore
import Foundation
import Testing
import UIKit
import GameController
import NxlvKit
import LemmingsGameArt
import LemmingsMobileCore
@testable import LemmingsMobileUI

#if os(iOS)
@MainActor private final class PointerFixtureHover: UIHoverGestureRecognizer {
    var fixtureState: UIGestureRecognizer.State = .changed
    override var state: UIGestureRecognizer.State { get { fixtureState } set { fixtureState = newValue } }
    override func location(in view: UIView?) -> CGPoint { CGPoint(x: 80, y: 60) }
}
#endif

@MainActor struct MobileNavigationRecoveryTests {
    private func withGame(turn: MobileGameTurn? = nil, sessionOverride: (any MobileGameSession)? = nil,
                          rendered: @escaping () -> Void = {},
                          _ body: @MainActor (MobileGameViewController) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let previous = UserDefaults.standard.object(forKey: MobileSettings.activeProfileKey)
        let runtime = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
            attributes: [UInt16](repeating: 0, count: 128 * 64), entrance: .init(x: 20, y: 20),
            exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 20, releaseDelay: 0))
        let session = Lemmings3MobileSession(runtime: runtime, engineFingerprint: "fixture", levelIdentifier: "fixture",
            levelIndex: 0, levelFingerprint: "fixture", renderer: { _, _ in
                rendered()
                return try MobilePixelFrame(width: 128, height: 64, rgba: Data(repeating: 0, count: 128 * 64 * 4))
            })
        let controller = MobileGameViewController(summary: .init(index: 0, rank: "Classic", number: 1, title: "Fixture"),
            session: sessionOverride ?? session, checkpointStore: .init(url: root.appendingPathComponent("current.json")),
            restoredCheckpoint: nil, turn: turn, settingsProfileID: "navigation-test")
        defer {
            controller.viewDidDisappear(false)
            UserDefaults.standard.set(previous, forKey: MobileSettings.activeProfileKey)
            try? FileManager.default.removeItem(at: root)
        }
        controller.loadViewIfNeeded()
        _ = controller.inputAdapter
        controller.view.frame = CGRect(x: 0, y: 0, width: 834, height: 1194)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        try await body(controller)
    }

    #if os(tvOS)
    @Test func modalCoversGameplayAndOwnsTheTopView() async throws {
        try await withGame { game in
            game.showOverlay(title: "Pause", actions: [("Resume", {}), ("Cancel", {})])
            game.view.layoutIfNeeded()
            #expect(game.overlay.frame == game.view.bounds)
            #expect(game.view.subviews.last === game.overlay)
            let point = CGPoint(x: 10, y: game.view.bounds.maxY - 10)
            let hit = game.view.hitTest(point, with: nil)
            #expect(hit === game.overlay || hit?.isDescendant(of: game.overlay) == true)
        }
    }

    @Test func controllerSkillBurstsDrawOnceWithoutWaitingForPhysics() async throws {
        var renders = 0
        try await withGame(rendered: { renders += 1 }) { game in
            game.gameSettings.pauseToAssign = false
            let resumed = game.playState.resume(isForeground: true, isInterrupted: false)
            let planning = game.playState.pauseForPlanning()
            #expect(resumed && planning)
            game.overlay.isHidden = true
            let tick = game.session.snapshot.tick
            let before = renders
            for skill in [1, 2, 0, 1, 2] {
                game.processTVControllerButtonEvent { game.performCommand(.skill(skill)) }
                #expect(game.selectedControl == skill)
                #expect(renders == before)
                #expect(!game.pollingController)
            }
            game.flushControllerFrameUpdates()
            #expect(renders == before + 1)
            #expect(game.playfieldView.cursorSkillName == game.session.snapshot.skills[2].name)
            #expect(game.session.snapshot.tick == tick)
            game.flushControllerFrameUpdates()
            #expect(renders == before + 1)
        }
    }

    @Test func controllerBatchCannotSelectThroughReadyOrSuspension() async throws {
        try await withGame { game in
            let selected = game.selectedControl
            game.processTVControllerButtonEvent { game.performCommand(.skill(1)) }
            #expect(game.selectedControl == selected && game.playState.phase == .ready)
            let resumed = game.playState.resume(isForeground: true, isInterrupted: false)
            #expect(resumed)
            game.overlay.isHidden = true
            _ = game.lifecycle.handle(.becameInactive)
            game.processTVControllerButtonEvent { game.performCommand(.skill(1)) }
            #expect(game.selectedControl == selected)
            #expect(!game.pollingController)
        }
    }
    #endif

    #if os(iOS)
    @Test func shortcutsSurviveTargetRefreshAndRejectStaleActions() async throws {
        try await withGame { game in
            game.resumePlay()
            var shuffles = 0, graphics = 0
            let field = game.playfieldView
            field.djShuffle = .init(available: { true }, perform: { shuffles += 1; return true })
            field.cycleGraphics = .init(available: { true }, perform: { graphics += 1; return true })
            game.updateHUD(candidates: [])
            let dj = try #require(game.targetActions[.shuffle])
            let change = try #require(game.targetActions[.graphics])
            let first = MobileTargetCandidate(id: 1, point: .init(x: 20, y: 20), direction: 1, assignment: .eligible)
            let second = MobileTargetCandidate(id: 2, point: .init(x: 60, y: 20), direction: -1, assignment: .eligible)
            for targets in [[], [first], [first, second], [second], []] {
                game.highlightedTarget = targets.first.map { .init(id: $0.id, point: $0.point, state: .eligible) }
                game.updateHUD(candidates: targets)
                game.updateHUD(candidates: targets)
                let actions = try #require(field.accessibilityCustomActions)
                #expect(actions.count == (targets.isEmpty ? 2 : 5))
                #expect(actions.suffix(2).first === dj && actions.last === change)
                if !targets.isEmpty {
                    #expect(actions.first === game.targetActions[.previous])
                    #expect(actions.dropFirst().first === game.targetActions[.next])
                    #expect(actions.dropFirst(2).first === game.targetActions[.assign])
                }
                #expect(dj.actionHandler?(dj) == true)
                #expect(change.actionHandler?(change) == true)
            }
            game.pauseForPlanning()
            game.updateHUD(candidates: [])
            #expect(field.accessibilityCustomActions?.count == 1)
            #expect(field.accessibilityCustomActions?.first === change)
            #expect(dj.actionHandler?(dj) == false)
            field.cycleGraphics = nil
            game.updateHUD(candidates: [])
            #expect(field.accessibilityCustomActions == nil)
            #expect(change.actionHandler?(change) == false)
            #expect(graphics == 5 && shuffles == 5)
        }
    }

    @Test func endRunWaitsForSlowConfirmationAndPreservesThePlanningPause() async throws {
        let turn = MobileGameTurn(scope: "test", owner: "ANN", ownerName: "ANN", ownerPortrait: 0, choices: { _ in [] })
        try await withGame(turn: turn) { game in
            game.resumePlay()
            game.pauseForPlanning()
            let before = game.session.snapshot
            let button = try #require(game.hud.endRunButton)
            #expect(button.accessibilityActivate())
            #expect(game.overlayCanvas.focusedID == "navigation.back")
            #expect(game.overlayCanvas.page.backAction?.id == "0")
            game.overlayCanvas.layoutIfNeeded()
            let confirm = try #require(game.overlayCanvas.subviews.first { $0.accessibilityIdentifier == "menu.1" })
            let centre = CGPoint(x: confirm.frame.midX, y: confirm.frame.midY)
            #expect(game.overlayCanvas.hitTest(centre, with: nil) === confirm)
            #expect(confirm.frame.width >= 44 && confirm.frame.height >= 44)
            game.overlayCanvas.activateFocused()
            #expect(game.overlay.isHidden && game.playState.phase == .planning)
            #expect(game.session.snapshot == before)
            #expect(game.hud.endRunButton?.accessibilityActivate() == true)
            try await Task.sleep(for: .seconds(2))
            #expect(!game.overlay.isHidden && game.playState.phase == .planning)
            #expect(game.session.snapshot == before)
            game.overlayCanvas.focusAction("1")
            game.overlayCanvas.activateFocused()
            #expect(game.session.snapshot.isComplete)
        }
    }

    @Test func endRunCancelResumesRunningPlayAndNeoCanUndoImmediately() async throws {
        var terrain = try NeoLemmixTerrain(width: 64, height: 32)
        for x in 0..<64 { terrain.setSolid(true, x: x, y: 20) }
        let simulation = try NeoLemmixSimulation(terrain: terrain, configuration: .init(
            totalLemmings: 1, requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 20, y: 20))], skills: [.builder: .infinite]))
        let session = NeoLemmixMobileSession(simulation: simulation, controls: [.builder], engineFingerprint: "fixture",
            levelIdentifier: "neo/1", levelIndex: 0, levelFingerprint: "fixture", renderer: { _, _ in
                try MobilePixelFrame(width: 64, height: 32, rgba: Data(repeating: 0, count: 64 * 32 * 4))
            })
        try await withGame(sessionOverride: session) { game in
            game.resumePlay()
            let before = session.snapshot
            #expect(game.hud.endRunButton?.accessibilityActivate() == true)
            #expect(!game.overlay.isHidden && game.playState.phase == .planning)
            game.overlayCanvas.goBack()
            #expect(game.overlay.isHidden && game.playState.phase == .running)
            game.pauseForPlanning()
            #expect(game.hud.endRunButton?.accessibilityActivate() == true)
            game.overlayCanvas.focusAction("1")
            game.overlayCanvas.activateFocused()
            #expect(game.overlay.isHidden && session.snapshot.isEndingRun)
            #expect(game.playState.phase == .planning)
            #expect(game.hud.endRunButton?.accessibilityLabel == GameLocalisation.text("Undo end run"))
            #expect(game.hud.endRunButton?.accessibilityActivate() == true)
            #expect(game.overlay.isHidden && game.playState.phase == .planning)
            #expect(session.snapshot == before)
        }
    }

    @Test func deskClockSuspendsPlayAndPreservesReadyAndMenuPages() async throws {
        try await withGame { game in
            let ready = game.overlayCanvas.page
            game.setDeskClockVisible(true)
            #expect(game.playState.phase == .ready)
            #expect(game.isDisplayLinkPaused && !game.inputAdapter.isActive())
            #expect(!game.view.isUserInteractionEnabled && game.view.accessibilityElementsHidden)
            game.resumePlay()
            #expect(game.playState.phase == .ready)
            game.setDeskClockVisible(false)
            #expect(game.overlayCanvas.page.title == ready.title)
            #expect(game.view.isUserInteractionEnabled && !game.view.accessibilityElementsHidden)
            game.resumePlay()
            game.setDeskClockVisible(true)
            #expect(game.paused && !game.overlay.isHidden)
            game.setDeskClockVisible(false)
            #expect(game.paused)
            game.showRestartLevel()
            let restart = game.overlayCanvas.page
            game.setDeskClockVisible(true)
            game.setDeskClockVisible(false)
            #expect(game.overlayCanvas.page.title == restart.title)
            #expect(game.overlayCanvas.page.footer.map(\.id) == restart.footer.map(\.id))
        }
    }

    @Test func pauseTargetStopsOnTouchDownAndPlayWaitsForRelease() async throws {
        try await withGame { game in
            game.resumePlay()
            game.pauseForPlanning()
            game.resumePlay()
            let layout = MobileHUDLayout.make(container: .init(width: game.view.bounds.width, height: game.view.bounds.height),
                safeArea: .init(), hasRate: game.session.snapshot.releaseRate != nil,
                skillCount: game.session.snapshot.skills.count, supportsRewind: game.session.supportsRewind,
                hasPlayer: true, engineIdentifier: game.session.engineIdentifier)
            let target = try #require(MobileHUDRenderer.targets(layout: layout, snapshot: game.session.snapshot,
                selectedSkill: game.selectedControl, paused: false, speed: 1, endRunArmed: false).first { $0.action == .pause })
            let point = CGPoint(x: target.inputFrame.midX, y: target.inputFrame.midY)
            let button = try #require(game.hud.hitTest(point, with: nil) as? UIControl)
            #expect(button.accessibilityLabel == GameLocalisation.text("Pause"))
            @MainActor func renderedButton(_ name: String) throws -> Data {
                game.hud.layer.displayIfNeeded()
                let image = UIGraphicsImageRenderer(size: target.inputFrame.size).image { context in
                    context.cgContext.translateBy(x: -target.inputFrame.minX, y: -target.inputFrame.minY)
                    game.hud.layer.render(in: context.cgContext)
                }
                let data = try #require(image.pngData())
                if let path = ProcessInfo.processInfo.environment["LEMMINGS_PAUSE_RENDER_DIR"] {
                    let directory = URL(fileURLWithPath: path)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try data.write(to: directory.appendingPathComponent(name + ".png"))
                }
                return data
            }
            let runningImage = try renderedButton("running")
            let snapshot = game.session.snapshot
            button.sendActions(for: .touchDown)
            #expect(game.paused && game.session.snapshot == snapshot)
            #expect(button.accessibilityLabel == GameLocalisation.text("Resume"))
            let pausedImage = try renderedButton("paused")
            #expect(pausedImage != runningImage)
            #expect(game.hud.hitTest(point, with: nil) === button)
            button.sendActions(for: .touchUpInside)
            #expect(game.paused)
            button.sendActions(for: .touchDown)
            #expect(game.paused)
            button.sendActions(for: .touchUpInside)
            #expect(!game.paused && game.session.snapshot == snapshot)
            #expect(button.accessibilityLabel == GameLocalisation.text("Pause"))
            #expect(try renderedButton("resumed") == runningImage)
        }
    }

    @Test(arguments: [MobileTargetInput.touch, .precision])
    func releasedContactClearsAimWithoutHover(input: MobileTargetInput) async throws {
        try await withGame { game in
            _ = game.lifecycle.handle(.becameActive)
            _ = game.playState.resume(isForeground: true, isInterrupted: false)
            game.overlay.isHidden = true
            let point = MobilePoint(x: 80, y: 60)
            game.handle([.preview(point)], input: input)
            #expect(game.previewPoint == point)
            #expect(game.playfieldView.cursorPoint != nil)
            game.handle([.commit(point)], input: input)
            #expect(game.previewPoint == nil)
            #expect(game.highlightedTarget == nil)
            #expect(game.playfieldView.cursorPoint == nil)
            game.handle([.preview(point), .cancelPreview], input: input)
            #expect(game.previewPoint == nil && game.playfieldView.cursorPoint == nil)
        }
    }

    @Test func releasedClickReturnsToHoverAndHoverExitClearsAim() async throws {
        try await withGame { game in
            _ = game.lifecycle.handle(.becameActive)
            _ = game.playState.resume(isForeground: true, isInterrupted: false)
            game.overlay.isHidden = true
            let hover = PointerFixtureHover(target: nil, action: nil)
            game.playfieldView.perform(NSSelectorFromString("handleHover:"), with: hover)
            let click = MobilePoint(x: 40, y: 30)
            game.handle([.preview(click), .commit(click)], input: .precision)
            #expect(game.previewPoint == .init(x: 80, y: 60))
            hover.fixtureState = .ended
            game.playfieldView.perform(NSSelectorFromString("handleHover:"), with: hover)
            #expect(game.previewPoint == nil && game.playfieldView.cursorPoint == nil)
        }
    }
    #endif

    @Test func helpReturnsToReadyWithoutStartingTheAttempt() async throws {
        try await withGame { game in
            game.pausePlay(showControls: false)
            game.showControlsHelp()
            game.overlayCanvas.goBack()
            #expect(game.playState.phase == .ready)
            #expect(game.overlayCanvas.page.footer.contains { $0.title == GameLocalisation.text("START") })
            #expect(game.session.snapshot.tick == 0)
        }
    }

    @Test(arguments: [false, true])
    func restoringPlayableSizeKeepsTheStartBoundary(shared: Bool) async throws {
        let turn: MobileGameTurn? = shared ? .init(scope: "hotseat.pose", owner: "guest", ownerName: "GUEST",
            ownerPortrait: 0, choices: { _ in [] }) : nil
        try await withGame(turn: turn) { game in
            game.viewDidLayoutSubviews()
            let snapshot = game.session.snapshot
            game.view.frame.size = CGSize(width: 100, height: 100)
            game.viewDidLayoutSubviews()
            game.view.frame.size = CGSize(width: 834, height: 1194)
            game.viewDidLayoutSubviews()
            #expect(game.playState.phase == .ready)
            #expect(game.session.snapshot == snapshot)
            #expect(game.overlayCanvas.page.footer.contains { $0.title == GameLocalisation.text(shared ? "READY" : "START") })
            #expect(!game.overlayCanvas.page.footer.contains { $0.title == GameLocalisation.text("RESUME") })
        }
    }

    @Test func suspensionStopsFramesUntilThePlayerResumes() async throws {
        var renders = 0
        try await withGame(rendered: { renders += 1 }) { game in
            game.viewWillAppear(false)
            #expect(game.isDisplayLinkPaused == GCController.controllers().isEmpty)
            game.resumePlay()
            #expect(!game.isDisplayLinkPaused)
            _ = game.clock.advance(at: 1)
            game.applyLifecycle(.becameInactive)
            #expect(game.isDisplayLinkPaused && game.paused)
            let snapshot = game.session.snapshot
            let before = renders
            let target = MobileDisplayLinkTarget { _ in }
            let frame = CADisplayLink(target: target, selector: #selector(MobileDisplayLinkTarget.frame(_:)))
            defer { frame.invalidate() }
            for _ in 0..<10 { game.displayFrame(frame) }
            #expect(renders == before && game.session.snapshot == snapshot)
            game.applyLifecycle(.enteredBackground)
            game.applyLifecycle(.becameActive)
            #expect(game.paused && !game.overlay.isHidden)
            #expect(game.isDisplayLinkPaused == GCController.controllers().isEmpty)
            #expect(game.overlayCanvas.page.footer.contains { $0.title == GameLocalisation.text("RESUME") })
            game.resumePlay()
            #expect(!game.paused && !game.isDisplayLinkPaused)
            #expect(game.clock.advance(at: 1000) == 0)
        }
    }

    @Test func firstResumeFrameRetainsTheFrozenTickAndDiscardsOldDisplayTime() async throws {
        try await withGame { game in
            game.viewWillAppear(false)
            game.resumePlay()
            game.pauseForPlanning()
            for menu in [false, true] {
                if menu { game.pausePlay(showControls: true) }
                let snapshot = game.session.snapshot
                game.resumePlay()
                let target = MobileDisplayLinkTarget { _ in }
                let frame = CADisplayLink(target: target, selector: #selector(MobileDisplayLinkTarget.frame(_:)))
                game.displayFrame(frame)
                frame.invalidate()
                #expect(game.session.snapshot == snapshot)
                #expect(game.clock.advance(at: frame.timestamp) == 0)
                #expect(game.clock.advance(at: CACurrentMediaTime()) == 0)
                game.pauseForPlanning()
            }
        }
    }

    @Test func hiddenGameCannotRenderOrRestartItsFrameLoop() async throws {
        var renders = 0
        try await withGame(rendered: { renders += 1 }) { game in
            game.viewWillAppear(false)
            game.resumePlay()
            game.viewWillDisappear(false)
            #expect(game.isDisplayLinkPaused && game.paused)
            let before = renders
            let snapshot = game.session.snapshot
            game.applyLifecycle(.becameInactive)
            game.applyLifecycle(.becameActive)
            #expect(game.isDisplayLinkPaused && game.paused)
            #expect(renders == before && game.session.snapshot == snapshot)
        }
    }

    @Test func settingsRefreshThePausedPlayfieldImmediately() async throws {
        try await withGame { game in
            game.pausePlay(showControls: false)
            let state = game.session.snapshot
            for display in ClassicDisplayMode.allCases {
                var settings = game.gameSettings
                settings.classic.display = display
                settings.classic.graphics = .macintoshMonochrome
                settings.classic.hdEffectsEnabled.toggle()
                game.applyGameSettings(settings)
                #expect(game.playfieldView.displaySettings == settings.classic)
                #expect(game.gameSettings == settings)
                #expect(game.playState.phase == .ready)
                #expect(game.session.snapshot == state)
            }
        }
    }

    @Test func anImmediateEndShowsResultsAndSubpageBackRestoresThem() async throws {
        try await withGame { game in
            #expect(game.session.beginEndRun())
            game.pausePlay(showControls: true)
            #expect(game.overlayCanvas.page.result)
            game.showControlsHelp()
            game.overlayCanvas.goBack()
            #expect(game.overlayCanvas.page.result)
            #expect(!game.overlayCanvas.page.footer.contains { $0.title == GameLocalisation.text("RESUME") })
            game.showRecoveryOverlay(title: "Fixture", retry: {})
            game.overlayCanvas.goBack()
            #expect(game.overlayCanvas.page.result)
        }
    }

    @Test func singlePaneResultsOpenThirdStarDetailsThroughAwards() async throws {
        try await withGame { game in
            let run = ArcadeRun(profileID: "fixture", level: .init(id: "fixture", title: "Fixture",
                game: "lemmings3", rules: "fixture", total: 10, required: 1),
                saved: 0, didWin: false, skills: [:], seconds: 0)
            game.onResultAchievements = {
                MobileResultAchievementsArt.goals(.init(run: run, maximum: .init(value: 8, status: .record)))
            }
            #expect(game.session.beginEndRun())
            game.pausePlay(showControls: true)
            #expect(game.overlayCanvas.page.rows.contains { $0.id == "resultAward" })
            game.overlayCanvas.onAction?("resultAward")
            for _ in 0..<2 {
                let next = try #require(game.overlayCanvas.page.footer.first { $0.title == GameLocalisation.text("NEXT AWARD") })
                game.overlayCanvas.onAction?(next.id)
            }
            #expect(game.overlayCanvas.page.title == GameLocalisation.text("Three-star rescue"))
            #expect(game.overlayCanvas.page.details.first?.hasPrefix(GameLocalisation.text("Best-known rescue") + "\n") == true)
            let back = try #require(game.overlayCanvas.page.footer.first)
            game.overlayCanvas.onAction?(back.id)
            #expect(game.overlayCanvas.page.result)
        }
    }

    @Test func recordSaveErrorsCanLeaveWithoutRetiringTheCheckpoint() async throws {
        try await withGame { game in
            var exit: MobileGameExitAction?
            game.onExit = { exit = $0 }
            game.onRecordCompletion = { _ in ([], "Fixture save failure") }
            #expect(game.session.beginEndRun())
            game.pausePlay(showControls: true)
            let menu = try #require(game.overlayCanvas.page.footer.first { $0.title == GameLocalisation.text("MENU") })
            game.overlayCanvas.onAction?(menu.id)
            #expect(exit == .menu)
        }
    }

    @Test func cancellingASaveDoesNotExitAfterTheWriterFinishes() async throws {
        try await withGame { game in
            var exited = false
            game.onExit = { _ in exited = true }
            game.leaveToLibrary()
            #expect(game.overlayCanvas.page.backAction?.title == GameLocalisation.text("CANCEL"))
            game.overlayCanvas.goBack()
            for _ in 0..<20 { await Task.yield() }
            #expect(!exited)
            #expect(game.playState.phase == .ready)
        }
    }

    @Test func leavingHintsInvalidatesThePendingResponse() async throws {
        try await withGame { game in
            game.showHints()
            let request = game.hintRequestID
            game.overlayCanvas.goBack()
            #expect(game.hintRequestID != request)
            let page = game.overlayCanvas.page
            for _ in 0..<20 { await Task.yield() }
            #expect(game.overlayCanvas.page == page)
        }
    }
}
#endif
