#if os(tvOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit
import GameController

extension MobileGameViewController {
    /// Apply every button edge now. Draw once on the next display frame.
    func processTVControllerButtonEvent(_ process: () -> Void) {
        let wasPolling = pollingController
        pollingController = true
        defer { pollingController = wasPolling }
        process()
    }

    /// Gameplay owns controller buttons. Menus and the L3 picker use native focus.
    func updateTVInputRouting() {
        let usesUIKit = !overlay.isHidden || isChoosingToolDirection || !lifecycle.isForeground
            || lifecycle.isInterrupted || !GCController.controllers().contains {
                $0.microGamepad != nil || ($0.extendedGamepad != nil && gameSettings.classic.controllerEnabled)
            }
        if controllerUserInteractionEnabled != usesUIKit {
            if usesUIKit { inputAdapter.reset() }
            controllerUserInteractionEnabled = usesUIKit
        }
        // Game Controller routing requires a first responder inside this controller's view hierarchy.
        if !usesUIKit, view.window != nil, !playfieldView.isFirstResponder { playfieldView.becomeFirstResponder() }
    }
    func refreshTVTarget(control: Int) {
        if tvTargetLock.id != nil {
            highlightedTarget = tvTargetLock.resolve(candidates: session.targetCandidates(for: control),
                visible: playfieldView.gameViewport.visibleLevelRect)
        } else { highlightedTarget = previewPoint.flatMap { target(at: $0, control: control) } }
    }

    func tvBack() {
        if overlayCanvas.page.pause != nil { showPausedTVPlayfield() }
        else { overlayCanvas.goBack() }
    }
    private struct TVMenuCommand {
        let action: GameFrontEnd.Action
        let perform: () -> Void

        init(_ action: GameFrontEnd.Action, _ perform: @escaping () -> Void) {
            self.action = action
            self.perform = perform
        }
    }

    func showTVControls(returningTo caller: (() -> Void)? = nil, focus: String? = nil) {
        let back = caller ?? overlayReturnAction()
        pausePlay(showControls: false)
        let snapshot = session.snapshot
        let live = !snapshot.isComplete
        var level: [TVMenuCommand] = []
        if !session.isReadOnly {
            level.append(.init(.init("skills", L10n.text("Skills"), enabled: live && !snapshot.skills.isEmpty)) { [weak self] in
                self?.showTVSkills()
            })
            if session is Lemmings2MobileSession {
                level.append(.init(.init("fan", fanMode ? L10n.text("SKILL MODE") : L10n.text("FAN"), enabled: live)) { [weak self] in
                    guard let self else { return }
                    self.fanMode.toggle()
                    self.resumePlay()
                })
            }
        }
        level.append(.init(.init("camera", L10n.text("Camera"), enabled: live)) { [weak self] in self?.showTVCamera() })

        var playback: [TVMenuCommand] = [
            .init(.init("speed", L10n.text("Speed \(Int(inputSpeed.target))X"))) { [weak self] in
                self?.showSpeedSelection { [weak self] in self?.showTVControls(returningTo: back, focus: "speed") }
            },
            .init(.init("stepForward", L10n.text("STEP FORWARD"), enabled: live)) { [weak self] in
                self?.tvTimelineCommand(.step(1))
            },
        ]
        if session.supportsRewind {
            playback += [
                .init(.init("stepBack", L10n.text("STEP BACK"), enabled: live)) { [weak self] in
                    self?.tvTimelineCommand(.step(-1))
                },
                .init(.init("rewind", L10n.text("REWIND"), enabled: live)) { [weak self] in
                    self?.tvTimelineCommand(.rewind)
                },
            ]
        }
        let inspect: [TVMenuCommand] = [
            .init(.init("nextActor", L10n.text("NEXT LEMMING"), enabled: live)) { [weak self] in
                self?.tvCommand(.focusUnassigned(1), stayInPlay: true)
            },
            .init(.init("previousActor", L10n.text("PREVIOUS LEMMING"), enabled: live)) { [weak self] in
                self?.tvCommand(.focusUnassigned(-1), stayInPlay: true)
            },
            .init(.init("lastAssignment", L10n.text("LAST ASSIGNMENT"), enabled: live)) { [weak self] in
                self?.tvCommand(.focusLast, stayInPlay: true)
            },
        ]

        var rate: [TVMenuCommand] = []
        if let releaseRate = snapshot.releaseRate, !session.isReadOnly {
            let slow: Int
            let fast: Int
            if let neo = session as? NeoLemmixMobileSession {
                let interval = neo.adjustableSpawnInterval
                slow = interval.map { $0.current - $0.limits.upperBound } ?? 0
                fast = interval.map { $0.current - $0.limits.lowerBound } ?? 0
            } else {
                let initial = (session as? ClassicMobileSession)?.initialSimulation.configuration.initialReleaseRate ?? 0
                slow = live ? min(99, max(0, initial)) - releaseRate : 0
                fast = live ? 99 - releaseRate : 0
            }
            let refresh: (String, Int) -> Void = { [weak self] id, delta in
                guard let self, self.tvPlanning() else { return }
                self.performCommand(.rate(delta))
                self.showTVControls(returningTo: back, focus: id)
            }
            rate = [
                .init(.init("rateDown", L10n.text("RATE -"), enabled: slow < 0)) { refresh("rateDown", -1) },
                .init(.init("rateUp", L10n.text("RATE +"), enabled: fast > 0)) { refresh("rateUp", 1) },
                .init(.init("rateLimit", L10n.text("MIN / MAX RATE"), enabled: slow < 0 || fast > 0)) {
                    refresh("rateLimit", fast > 0 ? fast : slow)
                },
            ]
        }
        var footer: [TVMenuCommand] = [
            .init(.init("back", L10n.text("Back")), back),
            .init(.init("resume", session.isReadOnly ? (live ? L10n.text("PLAY") : L10n.text("REPLAY")) : L10n.text("RESUME"), primary: true)) { [weak self] in
                self?.resumeSelectedView()
            },
        ]
        if !session.isReadOnly, session.engineIdentifier != "lemmings3" {
            footer.insert(.init(.init("endRun", snapshot.isEndingRun ? L10n.text("UNDO END RUN") : L10n.text("END RUN"), enabled: live)) { [weak self] in
                self?.showTVEndRun()
            }, at: 1)
        }
        let target = [level, playback, inspect, rate].joined().first { $0.action.id == focus && $0.action.enabled }?.action.id
            ?? (focus?.hasPrefix("rate") == true ? "rateLimit" : nil)
        tvPage(title: L10n.text("Game controls"), sections: [(L10n.text("Level"), level),
            (L10n.text("Playback"), playback), (L10n.text("Inspect"), inspect), (L10n.text("Release rate"), rate)],
            footer: footer, focus: target ?? level.first(where: { $0.action.enabled })?.action.id ?? "speed")
    }

    private func showTVSkills() {
        let back = overlayReturnAction()
        let skills = session.snapshot.skills.enumerated().map { index, skill in
            TVMenuCommand(.init("skill.\(index)", "\(skill.name)  \(skill.isUnlimited ? "*" : String(skill.count))",
                enabled: skill.hasSupply, selected: index == selectedControl)) { [weak self] in
                self?.tvCommand(.skill(index), stayInPlay: true)
            }
        }
        tvPage(title: L10n.text("Skills"), sections: [("", skills)], footer: [.init(.init("back", L10n.text("Back")), back)],
            focus: skills.first(where: { $0.action.selected && $0.action.enabled })?.action.id)
    }

    private func showTVCamera() {
        let back = overlayReturnAction()
        let actions: [TVMenuCommand] = [
            .init(.init("entrance", L10n.text("ENTRANCE"))) { [weak self] in self?.tvCommand(.centre(true), stayInPlay: true) },
            .init(.init("exit", L10n.text("EXIT"))) { [weak self] in self?.tvCommand(.centre(false), stayInPlay: true) },
            .init(.init("zoom", L10n.text("ZOOM"))) { [weak self] in self?.tvCommand(.zoom(false), stayInPlay: true) },
            .init(.init("precision", L10n.text("PRECISION"))) { [weak self] in self?.tvCommand(.zoom(true), stayInPlay: true) },
            .init(.init("moveCamera", L10n.text("MOVE CAMERA"))) { [weak self] in self?.tvPlanning(); self?.tvCameraMode = true },
        ]
        tvPage(title: L10n.text("Camera"), sections: [("", actions)], footer: [.init(.init("back", L10n.text("Back")), back)])
    }

    private func showTVEndRun() {
        if session.snapshot.isEndingRun { tvCommand(.endRun); return }
        let back = overlayReturnAction()
        tvPage(title: L10n.text("End run?"), footer: [
            .init(.init("cancel", L10n.text("CANCEL")), back),
            .init(.init("endRun", L10n.text("END RUN"), primary: true)) { [weak self] in
                guard let self, self.tvPlanning() else { return }
                _ = self.session.beginEndRun()
                self.renderCurrentFrame(force: true)
                self.pausePlay(showControls: true)
            },
        ], focus: "cancel")
    }

    private func tvPage(title: String, sections: [(String, [TVMenuCommand])] = [], footer: [TVMenuCommand], focus: String? = nil) {
        let rows = sections.flatMap { $0.1 }
        var page = GameFrontEnd.Page(title: title, rows: rows.map(\.action), footer: footer.map(\.action))
        for (title, commands) in sections {
            if !title.isEmpty, let first = commands.first { page.rowHeadings[first.action.id] = title }
        }
        let commands = rows + footer
        showOverlay(title: title, actions: [], customPage: page)
        overlayCanvas.onAction = { id in commands.first { $0.action.id == id && $0.action.enabled }?.perform() }
        if let focus { overlayCanvas.focusAction(focus) }
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    @discardableResult private func tvPlanning() -> Bool {
        guard lifecycle.isForeground, !lifecycle.isInterrupted, !session.snapshot.isComplete else { return false }
        guard playState.resume(isForeground: true, isInterrupted: false), playState.pauseForPlanning() else { return false }
        overlay.isHidden = true
        overlay.accessibilityViewIsModal = false
        playfieldView.accessibilityElementsHidden = false
        hud.accessibilityElementsHidden = false
        playfieldView.isUserInteractionEnabled = true
        hud.isUserInteractionEnabled = true
        clock.suspend()
        inputAdapter.reset()
        updateHUD()
        return true
    }

    private func tvCommand(_ command: GameplayCommand, stayInPlay: Bool = false) {
        guard tvPlanning() else { return }
        performCommand(command)
        if !stayInPlay && !session.snapshot.isComplete { pausePlay(showControls: true) }
    }

    private func tvTimelineCommand(_ command: GameplayCommand) {
        let returnToControls = overlayReturnAction()
        guard tvPlanning() else { return }
        performCommand(command)
        guard !session.snapshot.isComplete else { return }
        // Keep the caller's focus and let queued rewind reconstruction finish.
        // Reopening Game controls through pausePlay cancels the pending seek.
        playState.suspend()
        returnToControls()
    }
}
#endif
