#if os(tvOS)
import GameController
import NxlvKit
import LemmingsAppCore
import LemmingsTVCore
import UIKit

/// UIKit handles menu focus; only the owning controller can edit a running attempt.
@MainActor final class MobileTVControllerInput {
    private weak var adapter: MobileInputAdapter?
    private var owner: GCController?
    private var lastMenuDevice: GCController?
    var usesGamepad: Bool { (owner ?? lastMenuDevice ?? GCController.current)?.extendedGamepad != nil }
    private var bindings = TVControllerBindings()
    private var timeline = TVTimelineTransport()
    private var rewindHeld = false
    private var menuPressed = false
    private var remotePausePressed = false
    private var touchpadClick = ControllerButtonEdge()
    private var preferenceKey: String?
    private var feedbackPad: GCDualSenseGamepad?
    private var feedbackTier: Double?
    private var lastTime = 0.0
    private var wasMenu = true
    private var inputPreferences = TVPreferences()
    private var preferenceBytes: Data?
    private let buttonEvents = TVControllerButtonEvents()

    init(adapter: MobileInputAdapter) { self.adapter = adapter }
    func reset() {
        adapter?.updateAssignmentHeld(false)
        buttonEvents.stop()
        applyTimeline(timeline.reset())
        bindings.reset(); lastTime = 0
        touchpadClick.reset(); adapter?.stepFeedback.reset()
        if rewindHeld { rewindHeld = false; adapter?.onRewindHeld?(false) }
        clearFeedback()
    }
    private func clearFeedback() {
        feedbackPad?.rightTrigger.setModeOff()
        feedbackPad = nil; feedbackTier = nil
    }

    func poll(at time: Double, buttonState: Set<ControllerBindings.Button>? = nil) {
        guard let adapter else { return }
        let settings = adapter.settings()
        let profileID = adapter.settingsProfileID()
        let key = TVPreferences.inputKey(profileID)
        let bytes = UserDefaults.standard.data(forKey: key)
        if key != preferenceKey || bytes != preferenceBytes {
            preferenceKey = key
            preferenceBytes = bytes
            inputPreferences = TVPreferences.inputPreferences(from: .standard, profileID: profileID)
        }
        guard adapter.isActive() else { reset(); return }
        let connected = GCController.controllers()
        let devices = connected.filter {
            $0.microGamepad != nil || ($0.extendedGamepad != nil && (adapter.isMenu() || settings.controllerEnabled))
        }
        for device in devices {
            if let pad = device.microGamepad, device.extendedGamepad == nil, pad.dpad.isAnalog {
                if pad.allowsRotation { pad.allowsRotation = false }
                if pad.reportsAbsoluteDpadValues { pad.reportsAbsoluteDpadValues = false }
            }
        }
        if !adapter.isMenu(), !settings.controllerEnabled, devices.isEmpty {
            let menu = connected.contains {
                $0.extendedGamepad?.buttonMenu.isPressed == true || $0.extendedGamepad?.buttonOptions?.isPressed == true
            }
            if menu && !menuPressed { adapter.onGameMenu?() }
            menuPressed = menu
            owner = nil
            reset()
            return
        }
        if let owner, !devices.contains(where: { $0 === owner }) {
            self.owner = nil
            reset()
            if !adapter.isMenu() { adapter.onForcedPause?() }
            return
        }
        if adapter.isMenu() {
            let remotePause = devices.contains { $0.microGamepad?.buttonX.isPressed == true }
            if remotePause && !remotePausePressed { adapter.onMenuPause?() }
            remotePausePressed = remotePause
            let menu = devices.contains { $0.extendedGamepad?.buttonMenu.isPressed == true }
            if menu && !menuPressed { adapter.onGameMenu?() }
            menuPressed = menu
            if let active = devices.first(where: { !pressed($0).isEmpty || moving($0) }) { lastMenuDevice = active }
            // UIKit owns menu Select presses. Its native targets arm their own activation gates.
            reset()
            wasMenu = true
            return
        }
        if wasMenu {
            if owner == nil {
                if let lastMenuDevice, devices.contains(where: { $0 === lastMenuDevice }) { owner = lastMenuDevice }
                else if let current = GCController.current, devices.contains(where: { $0 === current }) { owner = current }
            }
            wasMenu = false
            reset()
        }
        if owner == nil {
            owner = devices.first(where: { !pressed($0).isEmpty || moving($0) })
            reset()
        }
        guard let owner else { return }
        buttonEvents.observe(owner) { [weak self, weak owner] state in
            guard let self, let owner, self.owner === owner else { return }
            let process = { self.poll(at: ProcessInfo.processInfo.systemUptime, buttonState: state) }
            if let processEvent = self.adapter?.onControllerButtonEvent { processEvent(process) }
            else { process() }
        }
        remotePausePressed = owner.microGamepad?.buttonX.isPressed == true
        menuPressed = owner.extendedGamepad?.buttonMenu.isPressed == true
        let shuffleTouchpad = touchpadClick.update(pressed: MobileInputAdapter.touchpadPressed(on: owner), active: true)
        let elapsed = buttonState == nil ? min(0.05, max(0, lastTime == 0 ? 0 : time - lastTime)) : 0
        if buttonState == nil { lastTime = time }
        let buttons = buttonState ?? buttonEvents.pressedButtons
        let roles = owner.extendedGamepad == nil ? buttons
            : ControllerBindings.remap(buttons, using: settings.controllerMappings)
        adapter.updateAssignmentHeld(roles.contains(.a))
        let actions = bindings.update(pressed: roles, at: time)
        applyTimeline(timeline.update(pressed: roles, at: time, speed: adapter.controllerSpeed()))
        if bindings.menuRequested { adapter.onGameMenu?(); reset(); return }
        if bindings.shuffleRequested || shuffleTouchpad { adapter.onDJShuffle?() }
        for action in actions {
            if action == .pause { applyTimeline(timeline.reset()) }
            adapter.perform(action)
            if case .step(let direction) = action { adapter.stepFeedback.tick(direction, on: owner, at: time) }
            if adapter.isMenu() { reset(); return }
        }
        guard buttonState == nil else { return }
        let jog = adapter.stepFeedback.jogSteps(on: owner, active: true)
        if jog != 0 {
            for _ in 0..<abs(jog) where !adapter.isMenu() { adapter.onCommand?(.step(jog < 0 ? -1 : 1)) }
            adapter.stepFeedback.tick(jog, on: owner, at: time)
            if adapter.isMenu() { reset(); return }
        }
        if let pad = owner.extendedGamepad {
            updateFeedback(pad: pad, settings: settings)
            let aim = settings.controllerSwapSticks ? pad.rightThumbstick : pad.leftThumbstick
            let pan = settings.controllerSwapSticks ? pad.leftThumbstick : pad.rightThumbstick
            if abs(aim.xAxis.value) > Float(inputPreferences.deadZone) || abs(aim.yAxis.value) > Float(inputPreferences.deadZone) {
                adapter.onAim?(velocity(aim.xAxis.value) * elapsed, -velocity(aim.yAxis.value) * elapsed)
            }
            if abs(pan.xAxis.value) > Float(inputPreferences.deadZone) || abs(pan.yAxis.value) > Float(inputPreferences.deadZone) {
                adapter.onPan?(velocity(pan.xAxis.value) * elapsed, -velocity(pan.yAxis.value) * elapsed)
            }
        } else if let direction = remoteDirection(owner) {
            let movement = inputPreferences.remoteVelocity(x: direction.x, y: direction.y, clicked: direction.clicked)
            if movement.x != 0 || movement.y != 0 {
                adapter.onAim?(movement.x * elapsed, movement.y * elapsed)
            }
        }
    }

    private func applyTimeline(_ events: [TVTimelineTransport.Event]) {
        for event in events {
            switch event {
            case .resetSpeed: adapter?.onCommand?(.speedReset)
            case .park: adapter?.onTimelinePark?()
            case .step(let direction):
                if direction < 0 { adapter?.onRewindTap?() }
                else { adapter?.onCommand?(.step(direction)) }
                adapter?.stepFeedback.tick(direction, on: owner)
            case .scrub(let direction, let held):
                if direction < 0 { rewindHeld = held; adapter?.onRewindHeld?(held) }
            }
        }
    }

    private func updateFeedback(pad: GCExtendedGamepad, settings: ClassicSettings) {
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted",
              adapter?.triggerFeedbackEnabled() == true, inputPreferences.triggerFeedback != false,
              (settings.controllerMappings[ControllerBindings.Button.rightTrigger.rawValue] ?? "rightTrigger") == "rightTrigger",
              let dual = pad as? GCDualSenseGamepad else { clearFeedback(); return }
        let tier = adapter?.controllerSpeed() ?? 1
        guard feedbackPad !== dual || feedbackTier != tier else { return }
        feedbackPad = dual; feedbackTier = tier
        dual.rightTrigger.setModeFeedbackWithStartPosition(0.2, resistiveStrength: Float(0.15 + min(9, max(0, tier - 1)) / 9 * 0.55))
    }

    private func velocity(_ input: Float) -> Double {
        inputPreferences.stickVelocity(Double(input))
    }

    private func pressed(_ controller: GCController) -> Set<ControllerBindings.Button> {
        TVControllerButtonEvents.pressed(controller)
    }

    private func moving(_ controller: GCController) -> Bool {
        if let pad = controller.extendedGamepad {
            return [pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value,
                    pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value].contains { abs($0) > Float(inputPreferences.deadZone) }
        }
        guard let direction = remoteDirection(controller) else { return false }
        let movement = inputPreferences.remoteVelocity(x: direction.x, y: direction.y, clicked: direction.clicked)
        return movement.x != 0 || movement.y != 0
    }

    private func remoteDirection(_ controller: GCController) -> (x: Double, y: Double, clicked: Bool)? {
        guard let pad = controller.microGamepad else { return nil }
        let ring = controller.physicalInputProfile.dpads[GCInputDirectionalCardinalDpad]
        if let ring, ring.xAxis.value != 0 || ring.yAxis.value != 0 {
            return (Double(ring.xAxis.value), Double(ring.yAxis.value), true)
        }
        return (Double(pad.dpad.xAxis.value), Double(pad.dpad.yAxis.value), !pad.dpad.isAnalog)
    }
}
#endif
