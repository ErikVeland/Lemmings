import AppKit
import LemmingsGameArt
import NxlvKit

extension GameAccessibleElement {
    func configureLevelMap(geometry: @escaping () -> (CGRect, CGSize)?, seek: @escaping (CGPoint) -> Void) {
        guard let (visible, size) = geometry(), GameMinimapArt.adjustmentAxis(in: visible, levelSize: size) != nil else {
            setAccessibilityRole(.staticText)
            readNumber = nil
            adjustValue = nil
            return
        }
        setAccessibilityRole(.slider)
        readNumber = {
            guard let (visible, size) = geometry() else { return 0 }
            return Double(GameMinimapArt.adjustmentValue(in: visible, levelSize: size) ?? 0)
        }
        adjustValue = { direction in
            guard let (visible, size) = geometry() else { return }
            seek(GameMinimapArt.adjustedCentre(in: visible, levelSize: size, direction: direction))
        }
    }
}

/// The same timeline buttons and hit regions serve all three game panels.
@MainActor final class TimelinePanelControls {
    enum Action: Int, CaseIterable {
        case rewind, backward, forward, hints
        var label: String {
            switch self {
            case .rewind: return "Rewind two seconds"
            case .backward: return "Step backward one tick"
            case .forward: return "Step forward one tick"
            case .hints: return L10n.text("Level hints")
            }
        }
        var glyph: PanelGlyph {
            switch self {
            case .rewind: return .rewind
            case .backward: return .stepBackward
            case .forward: return .stepForward
            case .hints: return .hints
            }
        }
    }
    var frame = CGRect.zero
    var groupFrame: CGRect?
    var usesFlatDeck = false
    var monochrome = false
    var rock: ((CGSize) -> NSImage?)?
    var enabled: (Action) -> Bool = { _ in false }
    var perform: (Action) -> Void = { _ in }
    private let accessibility = GameAccessibleElements()

    var speedState: () -> GameplaySpeed? = { nil }
    var canChooseSpeed: () -> Bool = { true }
    var chooseSpeed: (Double) -> Void = { _ in }
    var tierFrame = CGRect.zero
    private(set) var mapFrame = CGRect.zero
    var mapSize = CGSize.zero
    var visibleMapRect = CGRect.zero
    var onMap: ((CGPoint) -> Void)?
    private let mapThumbnail = GameMinimapThumbnail()
    private(set) var draggingMap = false

    func drawMap(image: CGImage?) {
        guard let image, !mapFrame.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        GameMinimapArt.draw(in: context, bounds: mapFrame, image: image, visible: visibleMapRect,
                            levelSize: mapSize, overlay: true, thumbnail: mapThumbnail)
    }

    func beginMapDrag(at point: CGPoint) -> Bool {
        draggingMap = false
        guard onMap != nil, mapFrame.contains(point) else { return false }
        let content = GameMinimapArt.content(in: mapFrame.insetBy(dx: 4, dy: 4), levelSize: mapSize)
        if let target = GameMinimapArt.levelPoint(at: point, content: content, levelSize: mapSize) {
            draggingMap = true
            onMap?(target)
        }
        return true
    }

    func dragMap(to point: CGPoint) {
        guard draggingMap else { return }
        let content = GameMinimapArt.content(in: mapFrame.insetBy(dx: 4, dy: 4), levelSize: mapSize)
        if let target = GameMinimapArt.levelPoint(at: point, content: content, levelSize: mapSize, clamp: true) {
            onMap?(target)
        }
    }

    func endMapDrag() { draggingMap = false }
    var tierWidth: CGFloat {
        guard let speed = speedState(), speed.variableEnabled else { return 0 }
        return CGFloat(speed.availableSteps.count) * 44
    }

    func layoutSequelFooter(in bounds: CGRect) {
        let inset: CGFloat = 8
        let width = min(260, max(0, bounds.width - 16))
        let tiers = bounds.width >= 700 ? tierWidth : 0
        let gap = tiers > 0 ? inset : 0
        frame = CGRect(x: bounds.maxX - inset - width - gap - tiers, y: bounds.maxY - 34,
                       width: width, height: 30)
        tierFrame = tiers > 0 ? CGRect(x: frame.maxX + gap, y: frame.minY, width: tiers, height: frame.height) : .zero
        let mapWidth = frame.minX - bounds.minX - inset * 2
        mapFrame = mapWidth >= 44 ? CGRect(x: bounds.minX + inset, y: frame.minY,
            width: mapWidth, height: frame.height) : .zero
    }

    private var tierButtons: [(tier: Double, rect: CGRect)] {
        guard !tierFrame.isEmpty, let speed = speedState(), speed.variableEnabled else { return [] }
        let steps = speed.availableSteps
        let width = tierFrame.width / CGFloat(steps.count)
        guard width >= 44 else { return [] }
        return steps.enumerated().map { index, tier in
            (tier, CGRect(x: tierFrame.minX + CGFloat(index) * width, y: tierFrame.minY,
                          width: width, height: tierFrame.height))
        }
    }

    func rect(for action: Action) -> CGRect {
        if usesFlatDeck {
            let width = frame.width / CGFloat(Action.allCases.count)
            return CGRect(x: frame.minX + CGFloat(action.rawValue) * width, y: frame.minY,
                          width: width, height: frame.height)
        }
        let unit = frame.width / 4.5
        return CGRect(x: frame.minX + CGFloat(action.rawValue) * unit, y: frame.minY,
                      width: (action == .hints ? unit * 1.5 : unit) - 2, height: frame.height)
    }
    func draw(interface: ClassicMacUserInterface? = nil) {
        if let context = NSGraphicsContext.current?.cgContext, let speed = speedState() {
            let lettering = interface ?? GameMenuArtwork.renderer()?.interface
            let enabled = canChooseSpeed()
            for (tier, rect) in tierButtons {
                let selected = enabled && speed.target == tier
                GameControlGroupArt.draw(in: context, frame: rect, group: tierFrame, selected: selected,
                                         face: .speed, monochrome: monochrome)
                SpeedPanelArt.drawMultiplier("\(Int(tier))×", in: rect.insetBy(dx: 3, dy: 5), interface: lettering,
                    selected: selected, monochrome: monochrome, alpha: enabled ? 1 : 0.4, context: context)
                if selected {
                    NSColor.white.setFill()
                    CGRect(x: rect.midX - 8, y: rect.maxY - 5, width: 16, height: 2).fill()
                }
            }
        }
        if usesFlatDeck {
            drawFlatActions()
            return
        }
        NSColor.black.setFill(); frame.fill()
        for action in Action.allCases {
            let box = rect(for: action)
            if LixInterfaceRenderer.shared.isEnabled {
                let control: LixInterfaceArtwork.Control
                switch action {
                case .rewind: control = .rewind
                case .backward: control = .stepBackward
                case .forward: control = .stepForward
                case .hints: control = .help
                }
                if let context = NSGraphicsContext.current?.cgContext {
                    GameControlGroupArt.draw(in: context, frame: box, group: groupFrame ?? frame,
                        selected: false, face: action == .hints ? .hints : .rewind, monochrome: monochrome)
                }
                LixInterfaceRenderer.shared.drawControl(control, in: box.insetBy(dx: 2, dy: 2), enabled: enabled(action))
                continue
            }
            if let context = NSGraphicsContext.current?.cgContext {
                let face: GamePlayButtonArt.Face = action == .rewind ? .rewind : action == .backward ? .stepBackward : .stepForward
                GameControlGroupArt.draw(in: context, frame: box, group: groupFrame ?? frame,
                    selected: false, face: face, monochrome: monochrome)
            }
            let alpha: CGFloat = enabled(action) ? 1 : 0.3
            let size = box.insetBy(dx: 4, dy: 4).size
            if let image = (monochrome ? action.glyph.monochromeImage(fitting: size) : action.glyph.image(fitting: size)) {
                image.draw(in: CGRect(x: box.midX - image.size.width / 2, y: box.midY - image.size.height / 2,
                    width: image.size.width, height: image.size.height), from: .zero, operation: .sourceOver,
                    fraction: alpha, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
            }
        }
    }

    private func drawFlatActions() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        GameControlGroupArt.draw(in: context, frame: frame, group: groupFrame ?? frame,
            selected: false, face: .rewind, monochrome: monochrome, continuous: true)
        for action in Action.allCases {
            let box = rect(for: action)
            action.glyph.drawHUDIcon(in: box, monochrome: monochrome, enabled: enabled(action))
        }
    }
    /// Consume gaps and disabled buttons so input never reaches the playfield.
    @discardableResult func click(at point: CGPoint) -> Bool {
        if let button = tierButtons.first(where: { $0.rect.contains(point) }) {
            if canChooseSpeed() { chooseSpeed(button.tier) }
            return true
        }
        guard frame.contains(point) else { return false }
        if let action = Action.allCases.first(where: { rect(for: $0).contains(point) }), enabled(action) {
            perform(action)
        }
        return true
    }
    func accessibleControls(owner: NSView, transform: (CGRect) -> CGRect = { $0 }) -> [Any] {
        let actions = Action.allCases.map { action in
            let element = accessibility.element(id: "timeline-\(action.rawValue)", owner: owner,
                label: action.label, frame: transform(rect(for: action))) { [weak self] in
                    guard let self, self.enabled(action) else { return }
                    self.perform(action)
                }
            element.setAccessibilityEnabled(enabled(action))
            return element
        }
        var controls = actions
        if !mapFrame.isEmpty, onMap != nil, mapSize.width > 0 {
            let element = accessibility.element(id: "map", owner: owner, label: L10n.text("Level map"), frame: transform(mapFrame))
            element.configureLevelMap(geometry: { [weak self] in
                self.map { ($0.visibleMapRect, $0.mapSize) }
            }, seek: { [weak self] in self?.onMap?($0) })
            controls.append(element)
        }
        return controls + tierButtons.map { tier, rect in
            let selected = canChooseSpeed() && speedState()?.target == tier
            let label = L10n.text("Game speed \(Int(tier))×") + (selected ? L10n.text(", selected") : "")
            let element = accessibility.element(id: "tier-\(Int(tier))", owner: owner, label: label,
                                         frame: transform(rect)) { [weak self] in
                guard let self, self.canChooseSpeed(), self.tierButtons.contains(where: { $0.tier == tier }) else { return }
                self.chooseSpeed(tier)
            }
            element.setAccessibilityEnabled(canChooseSpeed())
            return element
        }
    }
}
