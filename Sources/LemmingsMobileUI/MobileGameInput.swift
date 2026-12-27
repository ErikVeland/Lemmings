#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsMobileCore
import LemmingsGameArt
import NxlvKit
import LemmingsTVCore
import UIKit

extension MobileGameViewController {
    var gameplayKeyCommands: [UIKeyCommand] {
        GameplayCommands.bindings.compactMap { chord, command in
            let input: String
            switch chord.key {
            case "escape": input = UIKeyCommand.inputEscape
            case "left": input = UIKeyCommand.inputLeftArrow
            case "right": input = UIKeyCommand.inputRightArrow
            case "up": input = UIKeyCommand.inputUpArrow
            case "down": input = UIKeyCommand.inputDownArrow
            case "return": input = "\r"
            case "tab": input = "\t"
            case "home", "end", "f1": return nil
            default: input = chord.key
            }
            let title: String
            switch command {
            case .pause: title = L10n.text("Pause / resume")
            case .library: title = L10n.text("Library")
            case .hints: title = L10n.text("Hints")
            case .help: title = L10n.text("Controls")
            case .settings: title = L10n.text("Settings")
            case .rewind: title = L10n.text("Rewind")
            case .retry: title = L10n.text("Retry")
            case .endRun: title = L10n.text("End run / undo")
            case .djShuffle: title = L10n.text("DJ shuffle")
            case .skill(let index): title = L10n.text("Skill \(index + 1)")
            case .step(let direction): title = direction < 0 ? L10n.text("Step back") : L10n.text("Step forward")
            case .cycle(let direction): title = direction < 0 ? L10n.text("Previous skill") : L10n.text("Next skill")
            case .focusUnassigned(let direction): title = direction < 0 ? L10n.text("Previous unassigned lemming") : L10n.text("Next unassigned lemming")
            case .focusLast: title = L10n.text("Focus last assignment")
            case .assign: title = L10n.text("Assign skill")
            case .repeatAssignment: title = L10n.text("Repeat last skill")
            case .centre(let entrance): title = entrance ? L10n.text("Entrance") : L10n.text("Exit")
            case .rate(let direction):
                guard !session.isReadOnly, session.snapshot.canAdjustReleaseRate else { return nil }
                title = direction < 0 ? L10n.text("Decrease release rate") : L10n.text("Increase release rate")
            case .speed: title = L10n.text("Fast speed")
            case .speedStep(let direction): title = direction < 0 ? L10n.text("Decrease speed") : L10n.text("Increase speed")
            case .speedReset: title = L10n.text("Reset speed")
            case .zoom(let superzoom): title = superzoom ? L10n.text("Superzoom") : L10n.text("Zoom")
            case .pan: title = L10n.text("Pan")
            }
            var modifiers: UIKeyModifierFlags = chord.shift ? .shift : []
            if chord.command { modifiers.insert(.command) }
            let key = UIKeyCommand(input: input, modifierFlags: modifiers, action: #selector(discoveredCommand(_:)))
            key.discoverabilityTitle = title
            return key
        }.sorted { ($0.discoverabilityTitle ?? "") < ($1.discoverabilityTitle ?? "") }
    }
    @objc func discoveredCommand(_ key: UIKeyCommand) {
        guard let input = key.input else { return }
        let names = [UIKeyCommand.inputEscape: "escape", UIKeyCommand.inputLeftArrow: "left",
                     UIKeyCommand.inputRightArrow: "right", UIKeyCommand.inputUpArrow: "up",
                     UIKeyCommand.inputDownArrow: "down", "\r": "return", "\t": "tab"]
        if let command = GameplayCommands.command(key: names[input] ?? input, shift: key.modifierFlags.contains(.shift),
            command: key.modifierFlags.contains(.command)) { performCommand(command) }
    }

    func makeInputAdapter() -> MobileInputAdapter {
        let adapter = MobileInputAdapter()
        adapter.settings = { [weak self] in self?.gameSettings.classic ?? ClassicSettings() }
        adapter.settingsProfileID = { [weak self] in self?.settingsProfileID ?? MobileProfiles.defaultID }
        adapter.onDJShuffle = { [weak self] in self?.shuffleMusic() }
        adapter.onPlayNextTune = { MobileMusic.shared.playNextTune() }
        #if os(iOS)
        playfieldView.djShuffle = .init(available: { MobileMusic.shared.canShuffle },
            perform: { [weak self] in self?.shuffleMusic() ?? false })
        playfieldView.cycleGraphics = .init(available: { [weak self] in (self?.graphicsChoices.count ?? 0) > 1 },
            perform: { [weak self] in self?.cycleGraphics() ?? false })
        #endif
        adapter.controllerSpeed = { [weak self] in self?.inputSpeed.target ?? 1 }
        adapter.triggerFeedbackEnabled = { [weak self] in self?.playState.phase == .running && self?.gameSettings.classic.reduceMotion != true }
        adapter.onForcedPause = { [weak self] in self?.pauseForPlanning() }
        adapter.onRewindHeld = { [weak self] in self?.setRewindHeld($0) }
        adapter.onRewindTap = { [weak self] in self?.rewindFromPress(preciseFirstTap: true) }
        #if os(tvOS)
        adapter.onControllerButtonEvent = { [weak self] process in self?.processTVControllerButtonEvent(process) }
        adapter.onTimelinePark = { [weak self] in self?.pauseForPlanning() }
        #endif
        adapter.onMenuPause = { [weak self] in
            guard let self else { return }
            if self.isChoosingToolDirection { self.performCommand(.pause); return }
            if !self.overlay.isHidden, self.overlayCanvas.page.pause != nil, self.playState.phase != .ready { self.resumeSelectedView() }
        }
        adapter.onGameMenu = { [weak self] in
            guard let self else { return }
            if self.session.isReadOnly, self.hasSolutionPair { self.selectSolutionMode(.game); return }
            if self.overlay.isHidden { self.handle(.menu) }
            else if self.overlayCanvas.page.pause != nil { self.resumeSelectedView() }
            else { self.overlayCanvas.goBack() }
        }
        #if os(tvOS)
        overlayCanvas.requiresNeutralActivation = true
        #endif
        adapter.isActive = { [weak self] in
            guard let self else { return false }
            return !self.deskClockVisible && self.lifecycle.acceptsInput(menuVisible: !self.overlay.isHidden)
        }
        adapter.isMenu = { [weak self] in self?.overlay.isHidden == false || self?.isChoosingToolDirection == true }
        adapter.onCommand = { [weak self] in self?.performCommand($0) }
        adapter.onMenuMove = { [weak self] in self?.moveSolutionMenuFocus($0) }
        adapter.onMenuActivate = { [weak self] in
            guard let self else { return }
            if !self.solutionSelector.isHidden, self.solutionSelector.focusedGhost { self.solutionSelector.activateGhost() }
            else if !self.solutionSelector.isHidden, let mode = self.solutionSelector.focusedMode { self.solutionSelector.activate(mode) }
            else { self.overlayCanvas.activateFocused() }
        }
        adapter.onMenuBack = { [weak self] in
            guard let self else { return }
            if self.session.isReadOnly, self.hasSolutionPair { self.selectSolutionMode(.game) }
            else { self.overlayCanvas.goBack() }
        }
        adapter.onAim = { [weak self] dx, dy in
            guard let self else { return }
            #if os(tvOS)
            if self.tvCameraMode { self.panInput(dx: dx, dy: dy); return }
            self.moveTVPointer(dx: dx, dy: dy)
            #else
            let centre = self.previewPoint ?? MobilePoint(x: self.playfieldView.bounds.midX, y: self.playfieldView.bounds.midY)
            self.aim(at: MobilePoint(x: min(self.playfieldView.bounds.width, max(0, centre.x + dx)),
                                   y: min(self.playfieldView.bounds.height, max(0, centre.y + dy))))
            #endif
        }
        overlayCanvas.onPageChanged = { [weak adapter] in adapter?.reset() }
        adapter.onMenuScroll = { [weak self] in self?.overlayCanvas.scrollInput(delta: $0) }
        adapter.onBoost = { [weak self] in self?.setControllerSpeedInput(held: $0) }
        adapter.onSpeedKey = { [weak self] in self?.setSpeedInput(.key, held: $0) }
        adapter.onPan = { [weak self] dx, dy in self?.panInput(dx: dx, dy: dy) }
        adapter.onAssignHeld = { [weak self] held in
            guard let self else { return }
            self.l2PrimaryHeld = held
            self.updateL2Aim(at: self.previewPoint, held: held)
        }
        playfieldView.onHover = { [weak self] in self?.aim(at: $0, hover: true) }
        return adapter
    }

    func aim(at point: MobilePoint?, hover: Bool = false) {
        guard overlay.isHidden, playState.canEdit, lifecycle.isForeground, !lifecycle.isInterrupted else { return }
        if point != nil { cancelRewindPresentationForInput() }
        focusedTargetID = nil
        hoverAimActive = hover
        previewInput = .precision
        previewPoint = point
        updateL2Aim(at: point, held: l2PrimaryHeld)
        #if os(tvOS)
        if point != nil { tvTargetLock.clear() }
        if let point { tvPointerPoint = playfieldView.convert(playfieldView.controllerOutputPoint(CGPoint(x: point.x, y: point.y)), to: view) }
        #endif
        if !pollingController { highlightedTarget = point.flatMap { self.target(at: $0) } }
        if fanMode, (session as? Lemmings2MobileSession)?.isFanActive == true { updateFan(at: point, active: true) }
        renderCurrentFrame(force: true, presentationOnly: true)
    }
    func restoreHoverAim() {
        focusedTargetID = nil
        l2PrimaryHeld = false
        updateL2Aim(at: previewPoint, held: false)
        touchSelection = nil
        browsingTouchSelection = false
        #if os(tvOS)
        hoverAimActive = false
        ensureTVPointer()
        #else
        hoverAimActive = true
        previewInput = .precision
        previewPoint = playfieldView.hoverInputPoint
        highlightedTarget = previewPoint.flatMap(target)
        #endif
    }
    func panInput(dx: Double, dy: Double) {
        cancelRewindPresentationForInput()
        #if os(tvOS)
        tvTargetLock.clear()
        #else
        if focusedTargetID != nil { previewPoint = nil; highlightedTarget = nil }
        #endif
        playfieldView.stopAutomaticFitting()
        playfieldView.gameViewport.pan(viewDelta: MobilePoint(x: -dx, y: -dy))
    }

    func performCommand(_ command: GameplayCommand) {
        if command != .rewind && command != .step(-1) { cancelSeek() }
        guard overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted else { return }
        #if os(tvOS)
        if tvCameraMode && [.assign, .pause, .speedReset].contains(command) {
            tvCameraMode = false
            if command != .pause { return }
        }
        #endif
        #if !os(tvOS)
        if command == .speedReset, session.isReadOnly, hasSolutionPair { selectSolutionMode(.game); return }
        #endif
        switch command {
        case .pause:
            handle(.pause)
        case .library: leaveToLibrary()
        case .hints: if !isForumDaily { pauseForPlanning(); showHints() }
        case .help: pauseForPlanning(); showControlsHelp()
        case .settings: pauseForPlanning(); showInGameSettings()
        case .djShuffle: shuffleMusic()
        case .rewind: handle(.rewind)
        case .step(let direction):
            pauseForPlanning(); handle(direction < 0 ? .stepBackward : .step)
        case .retry: showRestartLevel()
        case .endRun:
            guard !session.isReadOnly else { return }
            handle(.endRun)
        case .skill(let index): handle(.skill(index))
        case .cycle(let delta):
            let count = session.snapshot.skills.count
            guard count > 0 else { return }
            handle(.skill((selectedControl + delta + count) % count))
        case .rate(let delta): handle(.releaseRate(delta))
        case .speed: handle(.speed)
        case .speedStep(let delta): handle(.speedStep(delta))
        case .speedReset:
            inputSpeed.reset(at: ProcessInfo.processInfo.systemUptime)
            updateInputSpeed(at: ProcessInfo.processInfo.systemUptime)
        case .zoom(let superzoom):
            let viewport = playfieldView.gameViewport
            let requested = superzoom ? 4.0 : 2.0
            let scale = abs(viewport.zoom - requested) < 0.01 ? viewport.fittedGameplayZoom : requested
            playfieldView.gameViewport.magnify(by: scale / viewport.zoom,
                around: MobilePoint(x: playfieldView.bounds.midX, y: playfieldView.bounds.midY))
        case .pan(let x, let y): panInput(dx: Double(x) * 40, dy: Double(y) * 40)
        case .centre(let entrance):
            let point = entrance ? session.entrancePoint : session.goalPoint
            var viewport = playfieldView.gameViewport
            viewport.origin = MobilePoint(x: point.x - viewport.visibleLevelSize.width / 2,
                                          y: point.y - viewport.visibleLevelSize.height / 2)
            viewport.resize(viewport.viewSize)
            playfieldView.gameViewport = viewport
        case .focusUnassigned(let direction):
            _ = focusTarget(direction: direction)
        case .focusLast:
            _ = focusTarget(direction: nil)
        case .assign, .repeatAssignment:
            _ = performAssignment(repeating: command == .repeatAssignment)
        }
    }

    func focusTarget(direction: Int?) -> Bool {
        guard overlay.isHidden, playState.canEdit, lifecycle.isForeground, !lifecycle.isInterrupted,
              !session.snapshot.isComplete, !isChoosingToolDirection else { return false }
        cancelRewindPresentationForInput()
        let candidates = session.targetCandidates(for: selectedControl)
        var viewport = playfieldView.gameViewport
        let pick: MobileTargetSelection
        if let direction {
            #if os(tvOS)
            guard let candidate = TVTargetLock.nextEligible(candidates, after: highlightedTarget?.id,
                direction: direction) else { return false }
            pick = MobileTargetSelector.reveal(candidate, viewport: &viewport)
            #else
            guard let next = MobileTargetSelector.nextEligible(candidates, after: highlightedTarget?.id,
                direction: direction, viewport: &viewport) else { return false }
            pick = next
            #endif
        } else {
            guard let id = lastInputAssignment?.id else { return false }
            guard let live = candidates.first(where: { $0.id == id }) else {
                showAssignmentRejection(nil)
                return false
            }
            pick = MobileTargetSelector.reveal(live, viewport: &viewport)
        }
        guard viewport.visibleLevelRect.contains(pick.point) else { return false }
        if playfieldView.hasActiveTouch { playfieldView.cancelInteraction() }
        hoverAimActive = false
        previewInput = .precision
        let point = viewport.viewPoint(fromLevel: pick.point)
        previewPoint = point
        highlightedTarget = pick
        #if os(tvOS)
        tvTargetLock.select(pick.id)
        tvPointerPoint = playfieldView.convert(playfieldView.controllerOutputPoint(CGPoint(x: point.x, y: point.y)), to: view)
        #else
        focusedTargetID = pick.id
        #endif
        if viewport != playfieldView.gameViewport {
            playfieldView.stopAutomaticFitting()
            playfieldView.gameViewport = viewport
        } else {
            renderCurrentFrame(force: true, presentationOnly: true)
        }
        updateL2Aim(at: point, held: l2PrimaryHeld)
        updatePlayfieldAccessibility(candidates: candidates)
        return highlightedTarget?.id == pick.id
    }

    func performAssignment(repeating: Bool = false, requestedID: Int? = nil) -> Bool {
        guard overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted,
              playState.canEdit, !isChoosingToolDirection else { return false }
        #if os(tvOS)
        if !repeating, requestedID == nil, activateTVPointerControl() { return false }
        let explicitID = requestedID ?? tvTargetLock.id
        #else
        let explicitID = requestedID ?? focusedTargetID
        #endif
        guard !session.isReadOnly, !session.snapshot.isComplete else { return false }
        if !repeating, !fanMode, explicitID == nil, let point = previewPoint,
           let tribes = session as? Lemmings2MobileSession,
           tribes.interact(at: playfieldView.gameViewport.levelPoint(fromView: point)) {
            effects.update(session: session, viewport: playfieldView.gameViewport)
            renderCurrentFrame(force: true); updateHUD()
            return false
        }
        let control = repeating ? (lastAssignmentControl ?? selectedControl) : selectedControl
        if fanMode, let tribes = session as? Lemmings2MobileSession {
            guard requestedID == nil else { return false }
            updateFan(at: nil, active: !tribes.isFanActive)
            renderCurrentFrame(force: true); updateHUD()
            return false
        }
        if let explicitID {
            guard let live = MobileTargetSelector.focused(id: explicitID, candidates: session.targetCandidates(for: control),
                viewport: playfieldView.gameViewport) else {
                showAssignmentRejection(session.assignmentRejection(control: control, to: explicitID))
                renderCurrentFrame(force: true, presentationOnly: true); updateHUD()
                return false
            }
            highlightedTarget = live
        } else {
            #if os(tvOS)
            refreshTVTarget(control: control)
            #endif
        }
        guard let selection = highlightedTarget else { return false }
        if beginL3ToolDirectionSelection(control: control, target: selection.id, selection: selection) {
            return isChoosingToolDirection
        }
        guard session.assign(control: control, to: selection.id) else {
            showAssignmentRejection(session.assignmentRejection(control: control, to: selection.id))
            return false
        }
        clearAssignmentNotice()
        lastInputAssignment = selection; lastAssignmentControl = control
        effects.update(session: session, viewport: playfieldView.gameViewport)
        #if os(tvOS)
        tvTargetLock.clear()
        #endif
        renderCurrentFrame(force: true); updateHUD()
        return true
    }

    private func moveSolutionMenuFocus(_ delta: Int) {
        guard !solutionSelector.isHidden else { overlayCanvas.moveFocus(delta); return }
        let actions = overlayCanvas.focusableActions
        let selectorCount = solutionSelector.showsGhost ? 3 : 2
        let current = solutionSelector.focusedIndex
            ?? (actions.firstIndex(where: { $0.id == overlayCanvas.focusedID }).map { $0 + selectorCount } ?? selectorCount)
        let next = (current + delta + actions.count + selectorCount) % (actions.count + selectorCount)
        if next < selectorCount {
            solutionSelector.focusedIndex = next
            #if os(tvOS)
            setNeedsFocusUpdate(); updateFocusIfNeeded()
            #endif
            solutionSelector.setNeedsDisplay()
        } else {
            solutionSelector.focusedIndex = nil
            let index = actions.firstIndex(where: { $0.id == overlayCanvas.focusedID }) ?? 0
            overlayCanvas.moveFocus(next - selectorCount - index)
        }
    }

    func setControllerSpeedInput(held: Bool) {
        #if os(tvOS)
        if held {
            guard overlay.isHidden, playState.canEdit, lifecycle.isForeground, !lifecycle.isInterrupted else { return }
            if playState.phase == .planning {
                setRewindHeld(false)
                resumePlay()
                guard playState.phase == .running, overlay.isHidden else { return }
            }
        }
        #endif
        if held && speed > 1 {
            performCommand(.speedReset)
            controllerSpeedResetConsumed = true
            return
        }
        if controllerSpeedResetConsumed {
            if !held { controllerSpeedResetConsumed = false }
            return
        }
        setSpeedInput(.controller, held: held)
    }

    @discardableResult func cycleGraphics() -> Bool {
        guard overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted else { return false }
        let choices = graphicsChoices
        guard choices.count > 1 else { return false }
        var settings = gameSettings
        let index = choices.firstIndex(of: settings.classic.graphics) ?? -1
        settings.classic.graphics = choices[(index + 1) % choices.count]
        settings.save(to: .standard, profileID: settingsProfileID)
        applyGameSettings(settings)
        return true
    }

    @discardableResult func shuffleMusic() -> Bool {
        guard overlay.isHidden, playState.phase == .running, lifecycle.isForeground, !lifecycle.isInterrupted else { return false }
        return MobileMusic.shared.shuffle(scope: gameSettings.djShuffleScope)
    }

    func setSpeedInput(_ input: GameplaySpeed.Hold, held: Bool, allowTap: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        inputSpeed.variableEnabled = gameSettings.classic.variableSpeedEnabled
        inputSpeed.ridiculousEnabled = gameSettings.classic.ridiculousSpeedEnabled
        if held {
            guard overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted else { return }
            if input == .key && !inputSpeed.variableEnabled { inputSpeed.tap(at: now) }
            else { inputSpeed.press(input, at: now, tapEnabled: input != .controller || gameSettings.classic.controllerTapSpeed) }
        } else {
            let validRelease = allowTap && overlay.isHidden && lifecycle.isForeground && !lifecycle.isInterrupted
            inputSpeed.release(input, at: now, allowTap: validRelease,
                               retainReachedSpeed: input == .mouse && validRelease)
        }
        updateInputSpeed(at: now)
    }
    func updateInputSpeed(at now: Double) {
        inputSpeed.variableEnabled = gameSettings.classic.variableSpeedEnabled
        inputSpeed.ridiculousEnabled = gameSettings.classic.ridiculousSpeedEnabled
        if !overlay.isHidden || !lifecycle.isForeground || lifecycle.isInterrupted { inputSpeed.suspend(at: now) }
        inputSpeed.update(at: now)
        if speed <= 1, inputSpeed.multiplier > 1 { showControlTip(.speed) }
        speed = inputSpeed.multiplier; clock.speed = speed
        if hud.speed != inputSpeed.target { updateHUD() }
    }
    func showInGameSettings(_ group: MobileSettingsGroup? = nil, mappings: Bool = false, soundtrack: Bool = false, insights: Bool = false,
                            language: Bool = false, returningTo caller: (() -> Void)? = nil, preservingPosition: Bool = false) {
        let sourceGame = presentingViewController as? MobileGameViewController
        guard let library = parent as? MobileLibraryViewController
            ?? presentingViewController as? MobileLibraryViewController
            ?? sourceGame?.parent as? MobileLibraryViewController else { return }
        let back = caller ?? overlayReturnAction()
        let offset = overlay.contentOffset, focus = overlayCanvas.focusedID
        if !language { library.finishLanguageSelection(apply: false) }
        showCustomOverlay(title: L10n.text("Settings"), details: [], actions: [])
        overlayCanvas.page = language ? library.languagePage() : soundtrack ? library.soundtrackPage() : insights ? library.insightsPage() : mappings ? library.controllerMappingsPage(device: inputAdapter.controllerDevice)
            : group.map { library.settingsPage($0, inGame: true) } ?? library.settingsGroupsPage(inGame: true)
        if overlayCanvas.page.settingsTabs == nil { overlayCanvas.page.settingsTabs = [] }
        if mappings {
            refreshControllerPage = { [weak self, weak library] in
                guard let self, let library else { return }
                var page = library.controllerMappingsPage(device: self.inputAdapter.controllerDevice)
                page.settingsTabs = []
                self.overlayCanvas.page = page
                self.layoutOverlay()
            }
        }
        overlayCanvas.onAction = { [weak self, weak library] id in
            guard let self, let library else { return }
            if id == "home" || id == "settings" { back() }
            else if id.hasPrefix("settingsTab."), let next = MobileSettingsGroup(rawValue: String(id.dropFirst(12))) {
                library.selectedSettingsGroup = next
                self.showInGameSettings(next, returningTo: back)
                self.overlayCanvas.focusAction(id)
            }
            else if id.hasPrefix("settingsGroup."), let next = MobileSettingsGroup(rawValue: String(id.dropFirst(14))) { if next == group, mappings || soundtrack || insights || language { back() }
                else { self.showInGameSettings(next, returningTo: self.overlayReturnAction()) }
            }
            else if id == "setting.language" { self.showInGameSettings(.gameplay, language: true, returningTo: self.overlayReturnAction()) }
            else if id == "language.cancel" || id == "language.apply" {
                library.finishLanguageSelection(apply: id == "language.apply")
                self.updateHUD()
                back()
            }
            else if id.hasPrefix("language."), library.handleSettings(id) {
                self.showInGameSettings(.gameplay, language: true, returningTo: back, preservingPosition: true)
            }
            else if id == "controllerMappings" {
                library.controllerEditor = .init()
                self.showInGameSettings(.controller, mappings: true, returningTo: self.overlayReturnAction())
            }
            else if mappings, library.editController(id, device: self.inputAdapter.controllerDevice) {
                self.gameSettings.classic.controllerMappings = library.controllerEditor.mapping
                self.overlay.setContentOffset(.zero, animated: false)
                self.refreshControllerPage?()
                self.overlayCanvas.layoutIfNeeded()
                if let focus = library.controllerEditor.focus { self.overlayCanvas.focusAction(focus) }
            }
            else if id == "soundtrack" {
                let returnToAudio = self.overlayReturnAction()
                MobileMusicLibraries.shared.onChange = { [weak self] in
                    guard let self, !self.overlay.isHidden, self.overlayCanvas.page.title == L10n.text("Soundtrack") else { return }
                    self.showInGameSettings(.audio, soundtrack: true, returningTo: returnToAudio, preservingPosition: true)
                }
                self.showInGameSettings(.audio, soundtrack: true, returningTo: returnToAudio)
            } else if id == "playInsights" { self.showInGameSettings(.privacy, insights: true, returningTo: self.overlayReturnAction())
            } else if id.hasPrefix("lib."), let pack = MobileMusicLibraries.shared.catalogue?.packs.first(where: { $0.id == String(id.dropFirst(4)) }) {
                let libraries = MobileMusicLibraries.shared
                if libraries.progress[pack.id] != nil { libraries.cancel(pack) }
                else if libraries.isInstalled(pack) { libraries.remove(pack) }
                else { libraries.download(pack) }
                self.showInGameSettings(.audio, soundtrack: true, returningTo: back, preservingPosition: true)
            } else if library.handleSettings(id) {
                self.inputSpeed.ridiculousEnabled = library.mobileSettings.classic.ridiculousSpeedEnabled
                if id == "setting.speed" { self.inputSpeed.setCruise(Double(library.mobileSettings.fastSpeed)) }
                self.applyGameSettings(library.mobileSettings)
                self.showInGameSettings(group, mappings: mappings, language: language, returningTo: back, preservingPosition: true)
                if id == "setting.uiSize" {
                    self.overlayCanvas.layoutIfNeeded()
                    self.overlayCanvas.focusAction(id)
                }
            }
        }
        layoutOverlay()
        if preservingPosition {
            overlayCanvas.focusedID = focus
            let maximum = max(0, overlay.contentSize.height - overlay.bounds.height)
            overlay.setContentOffset(CGPoint(x: offset.x, y: min(maximum, max(0, offset.y))), animated: false)
        }
        view.setNeedsLayout()
    }

    func showControlsHelp(returningTo caller: (() -> Void)? = nil) {
        let returnToPreviousPage = caller ?? overlayReturnAction()
        #if os(tvOS)
        let help = TVControllerBindings.remoteHelp
        let television = true
        let input = GameplayControlTip.Input.remote
        #else
        let television = false
        let input = GameplayControlTip.Input.touch
        let help = GameplayCommands.help + [
            L10n.text("Hold a lemming, then slide left or right to browse the group."),
            L10n.text("While holding, drag a second finger to pan. Lift the first finger to assign."),
            L10n.text("Three-finger tap on the playfield: change graphics"),
            L10n.text("Two-finger swipe on the playfield: DJ shuffle")]
        #endif
        let topics = GameplayControlTip.allCases.filter { topic in
            switch topic {
            case .assignment: !session.isReadOnly && !session.snapshot.skills.isEmpty
            case .rewind: session.supportsRewind
            default: true
            }
        }
        var actions = [(L10n.text("BACK"), returnToPreviousPage)]
        if !session.isReadOnly {
            actions.append((controlTips.toggleTitle, { [weak self] in
                guard let self else { return }
                controlTips.enabled.toggle()
                showControlsHelp(returningTo: returnToPreviousPage)
                overlayCanvas.focusAction("1")
            }))
        }
        let general = topics.map { $0.text(for: input) } + help
        let details = { [weak self] in
            guard let self else { return general }
            return general + MobileSettingsArt.controllerHelp(self.gameSettings.classic,
                device: self.inputAdapter.controllerDevice, television: television,
                rewind: self.session.supportsRewind, hasRate: self.session.snapshot.canAdjustReleaseRate, readOnly: self.session.isReadOnly)
        }
        showCustomOverlay(title: L10n.text("Controls"), details: details(), reading: true, list: true, actions: actions)
        refreshControllerPage = { [weak self] in
            self?.overlayCanvas.page.details = details()
            self?.layoutOverlay()
        }
    }
}
#endif
