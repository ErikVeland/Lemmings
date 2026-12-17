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
    /// Every touch HUD action also has a focused remote action.
    func showTVControls(focusSpeed: Bool = false) {
        pausePlay(showControls: false)
        let snapshot = session.snapshot
        var commands: [(String, () -> Void)] = [
            (L10n.text("BACK"), { [weak self] in self?.pausePlay(showControls: true) }),
            (L10n.text("SKILLS"), { [weak self] in self?.showTVSkills() }),
            (L10n.text("OVERVIEW"), { [weak self] in
                self?.showOverlay(title: L10n.text("PAUSED"), actions: [
                    (L10n.text("BACK"), { [weak self] in self?.showTVControls() }),
                ])
            }),
            (L10n.text("SETTINGS"), { [weak self] in self?.showInGameSettings() }),
            (L10n.text("CONTROLS HELP"), { [weak self] in self?.onControlsHelp?() }),
            (L10n.text("CAMERA"), { [weak self] in self?.showTVCamera() }),
            (L10n.text("NEXT LEMMING"), { [weak self] in self?.tvCommand(.focusUnassigned(1), stayInPlay: true) }),
            (L10n.text("PREVIOUS LEMMING"), { [weak self] in self?.tvCommand(.focusUnassigned(-1), stayInPlay: true) }),
            (L10n.text("LAST ASSIGNMENT"), { [weak self] in self?.tvCommand(.focusLast, stayInPlay: true) }),
            (L10n.text("STEP FORWARD"), { [weak self] in self?.tvTimelineCommand(.step(1)) }),
        ]
        if session is Lemmings2MobileSession, !session.isReadOnly {
            commands.insert((fanMode ? L10n.text("SKILL MODE") : L10n.text("FAN"), { [weak self] in
                guard let self else { return }
                self.fanMode.toggle()
                self.resumePlay()
            }), at: 3)
        }
        if session.supportsRewind {
            commands += [
                (L10n.text("STEP BACK"), { [weak self] in self?.tvTimelineCommand(.step(-1)) }),
                (L10n.text("REWIND"), { [weak self] in self?.tvTimelineCommand(.rewind) }),
            ]
        }
        let speedID = String(commands.count)
        commands.append((L10n.text("Speed \(Int(inputSpeed.target))X"), { [weak self] in self?.showSpeedSelection { [weak self] in self?.showTVControls(focusSpeed: true) } }))
        commands.append((L10n.text("RESUME"), { [weak self] in self?.resumeSelectedView() }))
        if snapshot.canAdjustReleaseRate && !session.isReadOnly {
            commands += [
                (L10n.text("RATE -"), { [weak self] in self?.tvCommand(.rate(-1)) }),
                (L10n.text("RATE +"), { [weak self] in self?.tvCommand(.rate(1)) }),
                (L10n.text("MIN / MAX RATE"), { [weak self] in
                    guard let self else { return }
                    self.tvCommand(.rate(self.session.snapshot.atMaximumReleaseRate ? -99 : 99))
                }),
            ]
        }
        if !session.isReadOnly {
            commands += [
                (L10n.text("RESTART LEVEL"), { [weak self] in self?.showRestartLevel() }),
                (snapshot.isEndingRun ? L10n.text("UNDO END RUN") : L10n.text("END RUN"), { [weak self] in self?.showTVEndRun() }),
            ]
        }
        tvPage(title: L10n.text("Game controls"), actions: commands, focusedAction: focusSpeed ? speedID : nil)
    }

    private func showTVSkills() {
        let skills = session.snapshot.skills
        let actions: [(String, () -> Void)] = [(L10n.text("BACK"), { [weak self] in self?.showTVControls() })]
            + skills.enumerated().map { index, skill in
                ("\(skill.name)  \(skill.isUnlimited ? "*" : String(skill.count))", { [weak self] in
                    self?.tvCommand(.skill(index), stayInPlay: true)
                })
            }
        tvPage(title: L10n.text("Skills"), actions: actions)
        for index in skills.indices {
            overlayCanvas.page.rows[index].enabled = !session.isReadOnly && skills[index].hasSupply
            overlayCanvas.page.rows[index].selected = index == selectedControl
        }
    }

    private func showTVCamera() {
        tvPage(title: L10n.text("Camera"), actions: [
            (L10n.text("BACK"), { [weak self] in self?.showTVControls() }),
            (L10n.text("ZOOM"), { [weak self] in self?.tvCommand(.zoom(false), stayInPlay: true) }),
            (L10n.text("PRECISION"), { [weak self] in self?.tvCommand(.zoom(true), stayInPlay: true) }),
            (L10n.text("ENTRANCE"), { [weak self] in self?.tvCommand(.centre(true), stayInPlay: true) }),
            (L10n.text("EXIT"), { [weak self] in self?.tvCommand(.centre(false), stayInPlay: true) }),
            (L10n.text("MOVE CAMERA"), { [weak self] in self?.tvPlanning(); self?.tvCameraMode = true }),
        ])
    }

    private func showTVEndRun() {
        if session.snapshot.isEndingRun { tvCommand(.endRun); return }
        tvPage(title: L10n.text("End run?"), actions: [
            (L10n.text("CANCEL"), { [weak self] in self?.showTVControls() }),
            (L10n.text("END RUN"), { [weak self] in
                guard let self, self.tvPlanning() else { return }
                _ = self.session.beginEndRun()
                self.renderCurrentFrame(force: true)
                self.pausePlay(showControls: true)
                self.effects.nukeChanged(self.session)
            }),
        ])
    }

    private func tvPage(title: String, actions: [(String, () -> Void)], focusedAction: String? = nil) {
        showCustomOverlay(title: title, details: [], actions: actions)
        // Shared pages scroll their rows; the primary forward action remains in the footer.
        let resume = overlayCanvas.page.footer.first { $0.title == L10n.text("RESUME") }
        overlayCanvas.page.rows = Array(overlayCanvas.page.footer.dropFirst()).filter { $0.id != resume?.id }.map {
            .init($0.id, $0.title, enabled: $0.enabled, primary: false)
        }
        overlayCanvas.page.footer = Array(overlayCanvas.page.footer.prefix(1))
        if var resume { resume.primary = true; overlayCanvas.page.footer.append(resume) }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        if let focusedAction { overlayCanvas.focusAction(focusedAction) }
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
        if !stayInPlay && !session.snapshot.isComplete { showTVControls() }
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
