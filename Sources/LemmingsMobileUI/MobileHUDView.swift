#if os(iOS) || os(tvOS) || os(visionOS)
import NxlvKit
import LemmingsGameArt
import LemmingsMobileCore
import UIKit
import LemmingsAppCore

/// The level overview with its current camera window.
@MainActor final class MobileMinimapView: UIView {
    var image: CGImage? { didSet { if oldValue !== image { setNeedsDisplay() } } }
    var visible = CGRect.zero { didSet { if oldValue != visible { updateMap() } } }
    var levelSize = CGSize.zero { didSet { if oldValue != levelSize { updateMap() } } }
    var actors: [MobilePoint] = [] { didSet { if oldValue != actors { setNeedsDisplay() } } }
    var overlay = false { didSet { if oldValue != overlay { setNeedsDisplay() } } }
    var trailingBorder = true { didSet { if oldValue != trailingBorder { setNeedsDisplay() } } }
    var displayBounds: CGRect? { didSet { if oldValue != displayBounds { setNeedsDisplay() } } }
    var onSeek: ((CGPoint) -> Void)?
    private let thumbnail = GameMinimapThumbnail()

    /// The level, fitted whole inside the touch area.
    var content: CGRect {
        let art = GameMinimapArt.drawingFrame(in: bounds, displayBounds: displayBounds)
        return GameMinimapArt.content(in: overlay ? art.insetBy(dx: 4, dy: 4) : art, levelSize: levelSize)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityLabel = L10n.text("Level map")
        accessibilityTraits = .staticText
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        #if os(tvOS)
        let sideBorders = false
        let television = true
        #else
        let sideBorders = true
        let television = false
        #endif
        GameMinimapArt.draw(in: context, bounds: bounds, image: image, visible: visible, levelSize: levelSize, overlay: overlay,
                            thumbnail: thumbnail, displayBounds: displayBounds, sideBorders: sideBorders,
                            trailingBorder: trailingBorder, television: television)
        guard levelSize.width > 0, levelSize.height > 0 else { return }
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(srgbRed: 0.45, green: 1, blue: 0.1, alpha: 1))
        let map = content
        for actor in actors {
            let x = map.minX + CGFloat(actor.x) / levelSize.width * map.width
            let y = map.minY + CGFloat(actor.y) / levelSize.height * map.height
            context.fill(CGRect(x: floor(x), y: floor(y), width: 1, height: 1))
        }
    }
    private func updateMap() {
        let value = GameMinimapArt.adjustmentValue(in: visible, levelSize: levelSize)
        accessibilityTraits = value == nil ? .staticText : .adjustable
        accessibilityValue = value.map { String(Int($0.rounded())) }
        setNeedsDisplay()
    }
    override func accessibilityIncrement() { seek(1) }
    override func accessibilityDecrement() { seek(-1) }
    private func seek(_ direction: CGFloat) {
        guard GameMinimapArt.adjustmentAxis(in: visible, levelSize: levelSize) != nil else { return }
        onSeek?(GameMinimapArt.adjustedCentre(in: visible, levelSize: levelSize, direction: direction))
    }
}

@MainActor private final class MobileHUDContourOutline: UIView {
    var onGeometryChange: (() -> Void)?
    private var lastRadii: GameControlCornerRadii?

    override func layoutSubviews() {
        super.layoutSubviews()
        if #available(iOS 26.0, tvOS 26.0, *) {
            let radii = GameControlCornerRadii(topLeft: effectiveRadius(corner: .topLeft),
                topRight: effectiveRadius(corner: .topRight), bottomLeft: effectiveRadius(corner: .bottomLeft),
                bottomRight: effectiveRadius(corner: .bottomRight))
            if radii != lastRadii {
                lastRadii = radii
                onGeometryChange?()
            }
        }
    }
}

@MainActor final class MobileHUDView: UIView, UIGestureRecognizerDelegate {
    var onRateDoubleTap: ((Bool) -> Void)?
    var onSpeedHold: ((Bool, Bool) -> Void)?
    var onHold: ((MobileHUDAction) -> Void)?
    private typealias Item = MobileHUDRenderer.Item
    var onRewindHold: ((Bool) -> Void)?
    var onStepBatch: ((MobileHUDAction, Int) -> Void)?
    private var readOnly = false
    var playerName: String? { didSet { if oldValue != playerName { setNeedsDisplay() } } }
    var playerPortrait: CGImage? { didSet { if oldValue !== playerPortrait { setNeedsDisplay() } } }
    private let playerIdentity = UIView()
    private let statusIdentity = UIView()
    var replayLevel: MobileLevelSummary? { didSet { if oldValue != replayLevel { setNeedsDisplay() } } }
    var replayMapFrame: CGRect?
    private var mapFrame: CGRect? { replayMapFrame ?? layout?.minimapFrame }
    var statusDetails: MobileHUDRenderer.StatusDetails?
    private var drawnStatusDetails: MobileHUDRenderer.StatusDetails?
    private let toolDirectionPicker = MobileToolDirectionPickerView()
    private let rateValueTap = UITapGestureRecognizer()
    var onAction: ((MobileHUDAction) -> Void)?
    var onToolDirection: ((Lemmings3Runtime.Direction?) -> Void)?
    /// A touch on the map, as a point in level pixels.
    var onMinimap: ((CGPoint) -> Void)?
    private let minimapView = MobileMinimapView()
    private var draggingMinimap = false
    private let skillScroll = MobileSkillScrollView()
    private let skillCanvas = MobileSkillCanvas()

    private var items: [Item] = []
    private var buttons: [MobileHUDButton] = []
    #if os(tvOS)
    private let controlLight = MobileTVControlLightView()
    private var litAction: MobileHUDAction?
    #endif
    var hintButton: UIButton? {
        items.firstIndex(where: { $0.action == .hints }).map { buttons[$0] }
    }
    var endRunButton: UIButton? {
        items.firstIndex(where: { $0.action == .endRun }).map { buttons[$0] }
    }
    var speedFocusButton: UIButton? {
        for action in [MobileHUDAction.speedPicker, .speedTier(speed), .speed] {
            if let index = items.firstIndex(where: { $0.action == action }) { return buttons[index] }
        }
        return nil
    }
    private var layout: MobileHUDLayout?
    private var snapshot: MobileGameSnapshot?
    private var selectedSkill = 0
    private var paused = true
    private(set) var speed = 1.0
    private var endRunArmed = false
    private var forumDaily = false
    private var forumDailyNukeAllowed = false
    var skillIcons: [CGImage?] = [] { didSet { setNeedsDisplay(); skillCanvas.setNeedsDisplay() } }
    var authoredSkillIcons: [CGImage]? { didSet { setNeedsDisplay(); skillCanvas.setNeedsDisplay() } }
    var monochrome = false {
        didSet {
            guard oldValue != monochrome else { return }
            setNeedsDisplay()
            skillCanvas.setNeedsDisplay()
            setNeedsLayout()
        }
    }
    var counterStyle: ClassicCounterStyle = .game {
        didSet {
            guard oldValue != counterStyle else { return }
            setNeedsDisplay()
            skillCanvas.setNeedsDisplay()
        }
    }
    private var panelImage: CGImage?
    private var cachedPanel: MobilePixelFrame?
    private var pressedPanelImage: CGImage?
    private var cachedPressedPanel: MobilePixelFrame?
    private let contourOutline = MobileHUDContourOutline()
    private let contourMask = UIView()
    private struct ContourGeometry: Equatable {
        let frame: CGRect
        let header: CGRect
        let deck: CGRect
        let speedStrip: CGRect
        let radii: GameControlCornerRadii
    }
    private var contourGeometry: ContourGeometry?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isOpaque = false
        isAccessibilityElement = false
        rateValueTap.numberOfTapsRequired = 2
        rateValueTap.delegate = self
        rateValueTap.addTarget(self, action: #selector(toggleRateValue(_:)))
        addGestureRecognizer(rateValueTap)
        playerIdentity.isAccessibilityElement = true
        playerIdentity.accessibilityTraits = .staticText
        playerIdentity.isUserInteractionEnabled = false
        playerIdentity.isHidden = true
        addSubview(playerIdentity)
        statusIdentity.isAccessibilityElement = true
        statusIdentity.accessibilityTraits = .staticText
        statusIdentity.isUserInteractionEnabled = false
        statusIdentity.isHidden = true
        addSubview(statusIdentity)
        addSubview(toolDirectionPicker)
        toolDirectionPicker.onChoice = { [weak self] direction in self?.onToolDirection?(direction) }
        let touch = UILongPressGestureRecognizer(target: self, action: #selector(minimapTouched(_:)))
        touch.minimumPressDuration = 0
        minimapView.addGestureRecognizer(touch)
        addSubview(minimapView)
        minimapView.onSeek = { [weak self] point in self?.onMinimap?(point) }
        skillScroll.showsHorizontalScrollIndicator = true
        skillScroll.delaysContentTouches = false
        skillScroll.addSubview(skillCanvas)
        addSubview(skillScroll)
        #if os(tvOS)
        addSubview(controlLight)
        #endif
        skillCanvas.drawContent = { [weak self] context in
            guard let self, let skills = self.layout?.portrait?.skills else { return }
            context.translateBy(x: -skills.minX, y: -skills.minY)
            self.renderer()?.drawSkills(in: context, clipped: false)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateScreenContours()
    }

    /// The opened inner display is one surface. UIKit retains its continuous
    /// corner shape; a circular bitmap approximation does not.
    private func updateScreenContours() {
        #if os(iOS)
        guard #available(iOS 26.0, *), MobileSystemRegions.isFoldable(in: self), let layout else {
            mask = nil
            contourOutline.removeFromSuperview()
            contourGeometry = nil
            return
        }
        if contourOutline.superview == nil {
            contourOutline.isUserInteractionEnabled = false
            contourOutline.isAccessibilityElement = false
            contourOutline.backgroundColor = .clear
            contourOutline.cornerConfiguration = .corners(radius: .containerConcentric())
            contourOutline.layer.cornerCurve = .continuous
            contourOutline.layer.borderWidth = 1
            contourOutline.onGeometryChange = { [weak self] in self?.setNeedsLayout() }
            addSubview(contourOutline)
        }
        contourOutline.layer.borderColor = monochrome && layout.panel == nil
            ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: 0.56, green: 0.59, blue: 0.49, alpha: 1)
        contourOutline.frame = bounds.insetBy(dx: 2, dy: 2)
        if subviews.last !== contourOutline { bringSubviewToFront(contourOutline) }
        let header = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width,
            height: layout.interface.statusFrame.maxY - bounds.minY)
        let deck = CGRect(x: bounds.minX, y: layout.interface.controlsFrame.minY, width: bounds.width,
            height: bounds.maxY - layout.interface.controlsFrame.minY)
        let radii = GameControlCornerRadii(topLeft: contourOutline.effectiveRadius(corner: .topLeft),
            topRight: contourOutline.effectiveRadius(corner: .topRight), bottomLeft: contourOutline.effectiveRadius(corner: .bottomLeft),
            bottomRight: contourOutline.effectiveRadius(corner: .bottomRight))
        let strip = layout.speedTierFrame
        let hasEdgeStrip = !strip.isEmpty && abs(bounds.maxX - strip.maxX) <= MobileHUDLayout.displayEdgeSpeedInset + 0.01
        let speedStrip = hasEdgeStrip ? strip.intersection(deck) : .zero
        let geometry = ContourGeometry(frame: contourOutline.frame, header: header, deck: deck, speedStrip: speedStrip, radii: radii)
        guard geometry != contourGeometry else { return }
        contourGeometry = geometry
        let rows = CGMutablePath()
        func addOutline(in row: CGRect) {
            let visible = row.intersection(contourOutline.frame)
            if !visible.isEmpty { rows.addRect(visible.offsetBy(dx: -contourOutline.frame.minX, dy: -contourOutline.frame.minY)) }
        }
        addOutline(in: header)
        if speedStrip.isEmpty {
            addOutline(in: deck)
        } else {
            // The inset speed strip has its own curved end. Leave a gap in the deck outline beside it.
            addOutline(in: CGRect(x: deck.minX, y: deck.minY, width: deck.width, height: speedStrip.minY - deck.minY))
            addOutline(in: CGRect(x: deck.minX, y: speedStrip.minY, width: speedStrip.maxX - deck.minX, height: speedStrip.height))
            addOutline(in: CGRect(x: deck.minX, y: speedStrip.maxY, width: deck.width, height: deck.maxY - speedStrip.maxY))
        }
        let rowMask = CAShapeLayer()
        rowMask.frame = contourOutline.bounds
        rowMask.path = rows
        rowMask.fillColor = UIColor.white.cgColor
        contourOutline.layer.mask = rowMask
        contourMask.frame = contourOutline.frame
        contourMask.backgroundColor = .white
        contourMask.cornerConfiguration = .corners(topLeftRadius: .fixed(Double(radii.topLeft)),
            topRightRadius: .fixed(Double(radii.topRight)), bottomLeftRadius: .fixed(Double(radii.bottomLeft)),
            bottomRightRadius: .fixed(Double(radii.bottomRight)))
        contourMask.layer.cornerCurve = .continuous
        contourMask.clipsToBounds = true
        mask = contourMask
        setNeedsDisplay()
        skillCanvas.setNeedsDisplay()
        #endif
    }

    func updateMinimap(frame: MobilePixelFrame, visible: MobileRect, levelSize: MobileSize, image: CGImage? = nil, actors: [MobilePoint]? = nil) {
        minimapView.isHidden = mapFrame == nil
        guard !minimapView.isHidden else { return }
        if let actors { minimapView.actors = actors }
        minimapView.image = image ?? Self.image(frame)
        minimapView.visible = Self.cgRect(visible)
        minimapView.levelSize = CGSize(width: levelSize.width, height: levelSize.height)
    }

    @objc private func minimapTouched(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            guard let levelPoint = mapPoint(at: point) else { draggingMinimap = false; return }
            draggingMinimap = true
            onMinimap?(levelPoint)
        case .changed where draggingMinimap:
            if let levelPoint = GameMinimapArt.levelPoint(at: minimapView.convert(point, from: self),
                content: minimapView.content, levelSize: minimapView.levelSize, clamp: true) { onMinimap?(levelPoint) }
        default:
            draggingMinimap = false
        }
    }

    func mapPoint(at point: CGPoint) -> CGPoint? {
        guard isUserInteractionEnabled, !isHidden, !minimapView.isHidden,
              minimapView.frame.contains(point), !isTransportForwardDeadZone(point) else { return nil }
        return GameMinimapArt.levelPoint(at: minimapView.convert(point, from: self), content: minimapView.content,
                                         levelSize: minimapView.levelSize)
    }

    func update(
        layout: MobileHUDLayout,
        snapshot: MobileGameSnapshot,
        selectedSkill: Int,
        paused: Bool,
        speed: Double,
        endRunArmed: Bool,
        panel: MobilePixelFrame?,
        pressedPanel: MobilePixelFrame? = nil,
        readOnly: Bool = false, forumDaily: Bool = false, forumDailyNukeAllowed: Bool = false
    ) {
        let previousSnapshot = self.snapshot
        let skillsChanged = self.layout != layout || previousSnapshot?.skills != snapshot.skills
            || self.selectedSkill != selectedSkill || cachedPanel != panel || cachedPressedPanel != pressedPanel || self.readOnly != readOnly
        let presentationChanged = skillsChanged || self.paused != paused || self.speed != speed
            || self.endRunArmed != endRunArmed || self.forumDaily != forumDaily || self.forumDailyNukeAllowed != forumDailyNukeAllowed || drawnStatusDetails != statusDetails
            || previousSnapshot?.released != snapshot.released || previousSnapshot?.saved != snapshot.saved
            || (!readOnly && previousSnapshot?.attemptScore?.total != snapshot.attemptScore?.total)
            || previousSnapshot?.total != snapshot.total || previousSnapshot?.required != snapshot.required
            || previousSnapshot?.remainingSeconds != snapshot.remainingSeconds
            || previousSnapshot?.releaseRate != snapshot.releaseRate
            || previousSnapshot?.releaseRateLimit != snapshot.releaseRateLimit
            || previousSnapshot?.isComplete != snapshot.isComplete || previousSnapshot?.didWin != snapshot.didWin
            || previousSnapshot?.isEndingRun != snapshot.isEndingRun
            || (previousSnapshot?.tick == 0) != (snapshot.tick == 0)
        drawnStatusDetails = statusDetails
        self.readOnly = readOnly
        self.forumDaily = forumDaily
        self.forumDailyNukeAllowed = forumDailyNukeAllowed
        if !presentationChanged { self.snapshot = snapshot; return }
        let layoutChanged = self.layout != layout
        self.layout = layout
        #if os(tvOS)
        if layoutChanged { litAction = nil }
        #endif
        let identityFrame = MobileHUDRenderer.statusFrames(layout: layout, hasPlayer: playerName != nil && replayLevel == nil,
            displayBounds: MobileSystemRegions.isFoldable(in: self) ? bounds : nil).player
        playerIdentity.frame = identityFrame ?? .zero
        playerIdentity.isHidden = identityFrame == nil
        playerIdentity.accessibilityLabel = playerName.map { L10n.text("Current turn: \($0)") }
        statusIdentity.isHidden = false
        statusIdentity.frame = MobileHUDRenderer.statusFrames(layout: layout, hasPlayer: playerName != nil && replayLevel == nil,
            displayBounds: MobileSystemRegions.isFoldable(in: self) ? bounds : nil).counters
        let lines = MobileHUDRenderer.televisionStatusLines(snapshot: snapshot, details: statusDetails,
            engineIdentifier: statusDetails?.engineIdentifier ?? (layout.panel?.style == .lemmings3 ? "lemmings3" : "classic"),
            paused: paused, speed: speed, showsAttemptScore: !readOnly)
        statusIdentity.accessibilityLabel = GamePresentationText.display(lines.joined(separator: ". "))
            .replacingOccurrences(of: statusDetails?.deathCounter ?? "💀", with: statusDetails?.accessibility ?? "")
        if let replayLevel {
            statusIdentity.accessibilityLabel = [L10n.text("Replay, \(replayLevel.locationLabel), \(replayLevel.title)"),
                statusIdentity.accessibilityLabel ?? ""].joined(separator: ". ")
        }
        self.snapshot = snapshot
        let previousSkill = self.selectedSkill
        self.selectedSkill = selectedSkill
        self.paused = paused
        self.speed = speed
        self.endRunArmed = endRunArmed
        if cachedPanel != panel {
            cachedPanel = panel
            panelImage = panel.flatMap(Self.image)
        }
        if cachedPressedPanel != pressedPanel {
            cachedPressedPanel = pressedPanel
            pressedPanelImage = pressedPanel.flatMap(Self.image)
        }
        minimapView.frame = mapFrame ?? .zero
        minimapView.overlay = layout.portrait != nil || replayMapFrame != nil
        minimapView.isHidden = mapFrame == nil
        skillScroll.isHidden = layout.portrait == nil
        let screenEdges = MobileSystemRegions.isFoldable(in: self)
        minimapView.trailingBorder = !screenEdges || layout.speedTierFrame.isEmpty
        minimapView.displayBounds = screenEdges
            ? bounds.offsetBy(dx: -minimapView.frame.minX, dy: -minimapView.frame.minY) : nil
        if let portrait = layout.portrait {
            var skills = portrait.skills
            if screenEdges, abs(skills.maxY - layout.interface.safeFrame.maxY) < 0.01 {
                skills.size.height = bounds.maxY - skills.minY
            }
            skillScroll.frame = skills
            skillScroll.contentSize = CGSize(width: portrait.skillContentWidth, height: skills.height)
            skillCanvas.frame = CGRect(origin: .zero, size: skillScroll.contentSize)
            let maximumOffset = max(0, skillScroll.contentSize.width - skillScroll.bounds.width)
            let offset = CGPoint(x: min(maximumOffset, max(0, skillScroll.contentOffset.x)), y: 0)
            if (layoutChanged || maximumOffset == 0), offset != skillScroll.contentOffset {
                skillScroll.setContentOffset(offset, animated: false)
            }
        }

        let previousActions = items.map(\.action)
        items = MobileHUDRenderer.targets(layout: layout, snapshot: snapshot, selectedSkill: selectedSkill,
                                          paused: paused, speed: speed, endRunArmed: endRunArmed, readOnly: readOnly)
        let actions = items.map(\.action)
        var restoreSpeedFocus = false
        if previousActions != actions {
            restoreSpeedFocus = zip(previousActions, buttons).contains { action, button in
                guard !actions.contains(action), button.accessibilityElementIsFocused() else { return false }
                switch action {
                case .speedPicker, .speedTier, .speedStep, .speed: return true
                default: return false
                }
            }
            rebuildButtons(previousActions: previousActions)
        }
        for (button, item) in zip(buttons, items) {
            let inputFrame = MobileHUDRenderer.edgeInputFrame(for: item, layout: layout, displayBounds: bounds, screenEdges: screenEdges)
            button.activatesOnPress = item.action == .pause && !paused
            if case .skill = item.action, let portrait = layout.portrait {
                if button.superview !== skillCanvas { skillCanvas.addSubview(button) }
                button.frame = inputFrame.offsetBy(dx: -portrait.skills.minX, dy: -portrait.skills.minY)
            } else {
                if button.superview !== self { addSubview(button) }
                button.frame = inputFrame
            }
            button.accessibilityLabel = GamePresentationText.display(item.accessibilityLabel)
            if item.action == .hints { button.accessibilityIdentifier = "game.hints" }
            if item.action == .speedPicker { button.accessibilityValue = "\(Int(speed))×" }
            if item.action == .speed { button.accessibilityHint = speed > 1 ? L10n.text("Return to normal speed") : L10n.text("Fast-forward") }
            button.accessibilityTraits = item.action == .skill(selectedSkill) || item.action == .speedTier(speed)
                ? [.button, .selected] : .button
            button.isEnabled = isEnabled(item.action)
            if case .releaseRate = item.action { updateRateAccessibility(button) }
            button.accessibilityElementsHidden = readOnly && !button.isEnabled
        }
        if layoutChanged || previousSkill != selectedSkill, let button = buttons.first(where: { $0.accessibilityTraits.contains(.selected) }),
           button.superview === skillCanvas { skillScroll.scrollRectToVisible(button.frame, animated: false) }
        if restoreSpeedFocus, !accessibilityElementsHidden, let button = speedFocusButton {
            UIAccessibility.post(notification: .layoutChanged, argument: button)
        }
        if presentationChanged { setNeedsDisplay() }
        if layoutChanged { setNeedsLayout() }
        if skillsChanged { skillCanvas.setNeedsDisplay() }
    }

    @objc private func toggleRateValue(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, !readOnly, let snapshot, snapshot.canAdjustReleaseRate else { return }
        onRateDoubleTap?(snapshot.atMaximumReleaseRate)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === rateValueTap, !readOnly, snapshot?.canAdjustReleaseRate == true,
              let frame = layout?.portrait?.rateValue else { return false }
        return frame.contains(touch.location(in: self))
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        if !toolDirectionPicker.isHidden, toolDirectionPicker.frame.contains(point) {
            return toolDirectionPicker.hitTest(convert(point, to: toolDirectionPicker), with: event)
        }
        if !readOnly, layout?.portrait?.rateValue?.contains(point) == true { return self }
        // Each speed action has a separate target inside the shared speed socket.
        if !minimapView.isHidden, minimapView.frame.contains(point) {
            return isTransportForwardDeadZone(point) ? self : minimapView
        }
        if !skillScroll.isHidden, skillScroll.frame.contains(point) {
            return skillScroll.hitTest(convert(point, to: skillScroll), with: event)
        }
        for button in buttons.reversed() where button.superview === self && button.frame.contains(point) {
            return button.hitTest(convert(point, to: button), with: event)
        }
        if let layout, layout.interface.statusFrame.minY == layout.interface.safeFrame.minY,
           point.y <= layout.interface.statusFrame.maxY { return self }
        if let status = layout?.interface.statusFrame, Self.cgRect(status).contains(point) { return self }
        return nil
    }

    /// Keep the minimap from stealing taps aimed at the forward transport control.
    private func isTransportForwardDeadZone(_ point: CGPoint) -> Bool {
        guard let forward = items.first(where: { $0.action == .step })?.inputFrame else { return false }
        let exclusion = forward.insetBy(dx: -32, dy: -32)
        return minimapView.frame.intersects(exclusion) && exclusion.contains(point)
    }

    /// Controller activation uses the visible button bounds, including scrolled skills.
    func pointerAction(at point: CGPoint) -> MobileHUDAction? {
        pointerTarget(at: point)?.item.action
    }

    private func pointerTarget(at point: CGPoint) -> (item: Item, button: MobileHUDButton)? {
        guard bounds.contains(point), isUserInteractionEnabled, !isHidden else { return nil }
        for (button, item) in zip(buttons, items) where button.isEnabled && !button.isHidden {
            let local = button.convert(point, from: self)
            if button.bounds.contains(local) {
                if button.superview === skillCanvas && !skillScroll.frame.contains(point) { continue }
                return (item, button)
            }
        }
        return nil
    }

    #if os(tvOS)
    /// The pointer uses the same enabled target for light and activation.
    func updateTVControlLight(at point: CGPoint?, reduceMotion: Bool, reduceFlashes: Bool) -> Bool {
        guard let point, let (item, button) = pointerTarget(at: point) else {
            controlLight.isHidden = true
            return false
        }
        let input = button.convert(button.bounds, to: self)
        let dx = input.minX - item.inputFrame.minX, dy = input.minY - item.inputFrame.minY
        let artwork = item.frame.offsetBy(dx: dx, dy: dy)
        let viewport = button.superview === skillCanvas ? skillScroll.frame : bounds
        let visible = artwork.intersection(input).intersection(viewport)
        controlLight.isHidden = visible.isEmpty
        if !visible.isEmpty {
            if item.action != litAction || visible != controlLight.frame {
                litAction = item.action
                controlLight.updateContour(renderer()?.controlContour(for: item), in: visible.offsetBy(dx: -dx, dy: -dy))
            }
            controlLight.show(in: visible, aim: point, reduceMotion: reduceMotion, reduceFlashes: reduceFlashes)
        }
        return true
    }
    #endif

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        renderer()?.draw(in: context, bounds: bounds, includeSkills: layout?.portrait == nil, includeTicks: true)
    }

    private func renderer() -> MobileHUDRenderer? {
        guard let layout, let snapshot else { return nil }
        let cornerInsets = MobileSystemRegions.contentInsets(in: self)
        return MobileHUDRenderer(layout: layout, snapshot: snapshot, selectedSkill: selectedSkill,
                          paused: paused, speed: speed, endRunArmed: endRunArmed,
                          panelImage: panelImage, pressedPanelImage: pressedPanelImage, typography: MobileGameArt.typography, counterStyle: counterStyle, skillIcons: skillIcons, authoredSkillIcons: authoredSkillIcons, readOnly: readOnly, playerName: playerName, playerPortrait: playerPortrait, statusDetails: statusDetails, replayLevel: replayLevel, shape: MobileSystemRegions.controlShape(in: self),
                          duoCorners: MobileSystemRegions.isFoldable(in: self), displayBounds: bounds,
                          displayCornerRadius: max(cornerInsets.top, cornerInsets.bottom),
                          displayCornerRadii: contourGeometry?.radii.inset(by: -2), nativeScreenContour: contourGeometry != nil,
                          monochrome: monochrome)
    }

    private func rebuildButtons(previousActions: [MobileHUDAction]) {
        var existing = Dictionary(uniqueKeysWithValues: zip(previousActions, buttons))
        buttons = items.map { item in
            if let button = existing.removeValue(forKey: item.action) { return button }
            let kind: MobileHUDPress.Kind
            switch item.action {
            case .releaseRate: kind = .releaseRate
            case .speedStep: kind = .rate
            case .speed: kind = .speed
            case .rewind: kind = .rewind
            case .step, .stepBackward: kind = .step
            case .pause: kind = .pause
            case .endRun: kind = .nuke
            default: kind = .tap
            }
            let button = MobileHUDButton(kind: kind)
            button.frame = item.inputFrame
            button.backgroundColor = .clear
            button.accessibilityLabel = GamePresentationText.display(item.accessibilityLabel)
            button.accessibilityTraits = item.action == .skill(selectedSkill) || item.action == .speedTier(speed)
                ? [.button, .selected]
                : .button
            button.isEnabled = isEnabled(item.action)
            var rateStartedAtMaximum = false
            button.onEffect = { [weak self] effect in
                switch effect {
                case .activate:
                    if case .releaseRate = item.action { rateStartedAtMaximum = self?.snapshot?.atMaximumReleaseRate == true }
                    self?.onAction?(item.action)
                case let .step(count): self?.onStepBatch?(item.action, count)
                case .doubleTap: self?.onRateDoubleTap?(rateStartedAtMaximum)
                case .hold: self?.onHold?(item.action)
                case let .pedal(held, allowTap):
                    if item.action == .speed { self?.onSpeedHold?(held, allowTap) }
                    else { self?.onRewindHold?(held) }
                }
            }
            button.onAccessiblePress = { [weak self] in self?.onAction?(item.action) }
            addSubview(button)
            return button
        }
        for button in existing.values {
            button.cancelPress()
            button.removeFromSuperview()
        }
    }

    private func updateRateAccessibility(_ button: UIButton) {
        guard button.isEnabled else {
            button.accessibilityTraits.insert(.notEnabled)
            button.accessibilityHint = nil
            button.accessibilityCustomActions = nil
            return
        }
        guard button.accessibilityCustomActions == nil else { return }
        button.accessibilityHint = L10n.text("Actions include minimum or maximum release rate.")
        button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: L10n.text("Toggle minimum or maximum release rate")) { [weak self] _ in
            guard let self, !readOnly, let snapshot, snapshot.canAdjustReleaseRate, let onRateDoubleTap else { return false }
            onRateDoubleTap(snapshot.atMaximumReleaseRate)
            return true
        }]
    }

    func cancelHeldControls() {
        buttons.forEach { $0.cancelPress() }
        rateValueTap.isEnabled = false
        rateValueTap.isEnabled = true
        for recognizer in minimapView.gestureRecognizers ?? [] {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
        skillScroll.setContentOffset(skillScroll.contentOffset, animated: false)
        skillScroll.panGestureRecognizer.isEnabled = false
        skillScroll.panGestureRecognizer.isEnabled = true
    }

    @discardableResult
    func showToolDirectionPicker(frames: [MobilePixelFrame], target: CGPoint, playfield: CGRect) -> Bool {
        let bounds = MobileRect(x: playfield.minX, y: playfield.minY,
                                width: playfield.width, height: playfield.height)
        guard let frame = MobileDirectionPickerLayout.frame(
            centredAt: MobilePoint(x: target.x, y: target.y), within: bounds
        ) else { return false }
        toolDirectionPicker.present(frames: frames,
            frame: CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height))
        bringSubviewToFront(toolDirectionPicker)
        return true
    }

    func hideToolDirectionPicker() { toolDirectionPicker.dismiss() }

    /// Keeps passive notices clear of the current controls and picker.
    var noticeObstructions: [CGRect] {
        var frames = items.map(\.inputFrame)
        if let layout { frames.append(Self.cgRect(layout.interface.statusFrame)) }
        if !minimapView.isHidden { frames.append(minimapView.frame) }
        if !skillScroll.isHidden { frames.append(skillScroll.frame) }
        if !toolDirectionPicker.isHidden { frames.append(toolDirectionPicker.frame) }
        return frames
    }

    private func isEnabled(_ action: MobileHUDAction) -> Bool {
        switch action {
        case .releaseRate: return !readOnly && snapshot?.canAdjustReleaseRate == true
        case .skill(let index): return !readOnly && (!forumDaily || (snapshot?.skills.indices.contains(index) == true && snapshot!.skills[index].hasSupply))
        case .endRun: return !readOnly && (!forumDaily || (forumDailyNukeAllowed && snapshot?.isEndingRun != true))
        case .hints: return !forumDaily
        case .step: return paused
        case .rewind, .stepBackward: return !forumDaily && (snapshot?.tick ?? 0) > 0
        default: return true
        }
    }

    private static func cgRect(_ rect: MobileRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private static func image(_ frame: MobilePixelFrame) -> CGImage? {
        guard let provider = CGDataProvider(data: frame.rgba as CFData) else { return nil }
        return CGImage(
            width: frame.width,
            height: frame.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: frame.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

@MainActor private final class MobileToolDirectionPickerView: UIView {
    private struct Cell {
        let direction: Lemmings3Runtime.Direction?
        let frameIndex: Int?
        let label: String
    }

    private static var cells: [Cell] { MobileDirectionPickerLayout.gridDirections.map { direction in
        guard let direction else {
            return Cell(direction: nil, frameIndex: nil, label: L10n.text("Cancel tool direction"))
        }
        let label: String
        switch direction {
        case .upLeft: label = L10n.text("Up-left")
        case .up: label = L10n.text("Up")
        case .upRight: label = L10n.text("Up-right")
        case .left: label = L10n.text("Left")
        case .right: label = L10n.text("Right")
        case .downLeft: label = L10n.text("Down-left")
        case .down: label = L10n.text("Down")
        case .downRight: label = L10n.text("Down-right")
        }
        return Cell(direction: direction, frameIndex: MobileDirectionPickerLayout.frameIndex(for: direction), label: label)
    } }

    var onChoice: ((Lemmings3Runtime.Direction?) -> Void)?
    private var buttons: [UIButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.92)
        contentMode = .redraw
        layer.borderWidth = 2
        layer.borderColor = UIColor(red: 0.25, green: 0.9, blue: 0.35, alpha: 1).cgColor
        isHidden = true
        isAccessibilityElement = false
        accessibilityViewIsModal = false
    }

    required init?(coder: NSCoder) { nil }

    #if os(tvOS)
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        for button in buttons {
            GameStoneArt.draw(in: context, frame: button.frame, selected: false, pixel: 1)
        }
    }
    #endif

    func present(frames: [MobilePixelFrame], frame: CGRect) {
        guard frames.count == 8 else { return }
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll(keepingCapacity: true)
        let extent = CGFloat(MobileDirectionPickerLayout.cellExtent)
        self.frame = frame
        for (index, cell) in Self.cells.enumerated() {
            let button = MobileFocusButton(type: .custom)
            button.frame = CGRect(x: CGFloat(index % 3) * extent,
                                  y: CGFloat(index / 3) * extent,
                                  width: extent, height: extent)
            button.backgroundColor = .clear
            button.accessibilityLabel = GamePresentationText.display(cell.label)
            button.accessibilityTraits = .button
            button.accessibilityIdentifier = "game.l3.direction.\(cell.direction.map { $0.rawValue.lowercased() } ?? "cancel")"
            var configuration = UIButton.Configuration.plain()
            if let frameIndex = cell.frameIndex,
               let image = MobileBitmapRenderer.image(frames[frameIndex]) {
                configuration.image = UIImage(cgImage: image).withRenderingMode(.alwaysOriginal)
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
            } else {
                configuration.image = Self.cancelImage()?.withRenderingMode(.alwaysOriginal)
                configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
            }
            button.configuration = configuration
            button.imageView?.contentMode = .scaleAspectFit
            button.imageView?.layer.magnificationFilter = .nearest
            button.addAction(UIAction { [weak self] _ in self?.onChoice?(cell.direction) },
                             for: .gameActivation)
            addSubview(button)
            buttons.append(button)
        }
        accessibilityLabel = L10n.text("Choose Lemmings 3 tool direction")
        accessibilityViewIsModal = true
        isHidden = false
        setNeedsDisplay()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        UIAccessibility.post(notification: .screenChanged, argument: buttons.first)
    }

    func dismiss() {
        guard !isHidden else { return }
        isHidden = true
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll(keepingCapacity: true)
        accessibilityViewIsModal = false
    }

    private static func cancelImage() -> UIImage? {
        let size = 8
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        for point in 1...6 {
            for x in [point, size - point - 1] {
                let index = (point * size + x) * 4
                rgba[index] = 255
                rgba[index + 1] = 74
                rgba[index + 2] = 48
                rgba[index + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: size, height: size, bitsPerComponent: 8,
                  bitsPerPixel: 32, bytesPerRow: size * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false,
                  intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }
}

@MainActor private final class MobileSkillCanvas: UIView {
    var drawContent: ((CGContext) -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setShouldAntialias(false); context.interpolationQuality = .none
        drawContent?(context)
    }
}

@MainActor private final class MobileSkillScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is MobileHUDButton || super.touchesShouldCancel(in: view)
    }
}

@MainActor private final class MobileHUDButton: UIButton {
    #if os(tvOS)
    override var canBecomeFocused: Bool { false }
    #endif
    var onEffect: ((MobileHUDPress.Effect) -> Void)?
    var onAccessiblePress: (() -> Void)?
    var activatesOnPress = false
    private var press: MobileHUDPress
    private let needsRepeatTimer: Bool
    private var timer: Timer?
    init(kind: MobileHUDPress.Kind) {
        press = MobileHUDPress(kind)
        // Held rewind repeats from the gameplay frame loop, alongside controller holds.
        needsRepeatTimer = kind != .pause && kind != .tap && kind != .rewind
        super.init(frame: .zero)
        addAction(UIAction { [weak self] _ in self?.beginPress() }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.finishPress(cancelled: false) }, for: .touchUpInside)
        addAction(UIAction { [weak self] _ in self?.cancelPress() }, for: [.touchUpOutside, .touchCancel, .touchDragExit])
    }
    required init?(coder: NSCoder) { nil }
    override var isEnabled: Bool { didSet { if !isEnabled { cancelPress() } } }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { cancelPress() } }
    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        onAccessiblePress?(); return true
    }
    func cancelPress() { finishPress(cancelled: true) }
    private func beginPress() {
        let effects = press.begin(at: ProcessInfo.processInfo.systemUptime, activateOnBegin: activatesOnPress)
        timer?.invalidate()
        guard needsRepeatTimer else { deliver(effects); return }
        let timer = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.deliver(self.press.update(at: ProcessInfo.processInfo.systemUptime))
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        deliver(effects)
    }
    private func finishPress(cancelled: Bool) {
        timer?.invalidate(); timer = nil
        deliver(press.end(at: ProcessInfo.processInfo.systemUptime, cancelled: cancelled))
    }
    private func deliver(_ effects: [MobileHUDPress.Effect]) { effects.forEach { onEffect?($0) } }
}

private extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
