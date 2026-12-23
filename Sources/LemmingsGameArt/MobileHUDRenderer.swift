import CoreGraphics
import Foundation
import NxlvKit
import LemmingsMobileCore

public enum MobileHUDAction: Hashable, Sendable {
    case releaseRate(Int)
    case skill(Int)
    case pause
    case endRun
    case speed
    case speedStep(Int)
    case speedTier(Double)
    case speedPicker
    case rewind
    case stepBackward
    case step
    case menu
    case hints
}

/// UIKit and the audit tool draw the same pixels and route the same input rectangles.
@MainActor public final class MobileHUDRenderer {
    /// The controller supplies the Mac's shared failure decision using live engine counts.
    public struct StatusDetails: Equatable {
        public let clockLimitSeconds: Int?
        public let populationLimit: Int?
        public let lost: Int
        public let deathCounter: String
        public let accessibility: String
        public let engineIdentifier: String

        public init(lostCount: Int,
                    deathCounter: (visible: String, accessibility: String), engineIdentifier: String = "classic", clockLimitSeconds: Int? = nil, populationLimit: Int? = nil) {
            self.populationLimit = populationLimit
            self.clockLimitSeconds = clockLimitSeconds
            lost = max(0, lostCount)
            self.deathCounter = deathCounter.visible
            self.engineIdentifier = engineIdentifier
            accessibility = deathCounter.accessibility
        }
    }
    public struct Item {
        public let action: MobileHUDAction
        public let frame: CGRect
        public let sourceCell: Int?
        public let accessibilityLabel: String
        public var inputFrame: CGRect {
            if case .speed = action { return speedInputFrame ?? frame }
            return frame
        }
        let speedInputFrame: CGRect?
    }

    private let layout: MobileHUDLayout
    private let snapshot: MobileGameSnapshot
    private let selectedSkill: Int
    private let paused: Bool
    private let speed: Double
    private let endRunArmed: Bool
    private let skillIcons: [CGImage?]
    private let authoredSkillIcons: [CGImage]?
    private let monochrome: Bool
    private let readOnly: Bool
    private let playerName: String?
    private let playerPortrait: CGImage?
    private let counterStyle: ClassicCounterStyle
    private let panelImage: CGImage?
    private let pressedPanelImage: CGImage?
    private let typography: GameMenuTypography?
    private let items: [Item]
    private let controlGroups: [CGRect]
    private let rateGroup: CGRect?
    private let rateFrame: CGRect?
    private let statusDetails: StatusDetails?
    private let shape: GameControlShape
    private let replayLevel: MobileLevelSummary?
    private let displayBounds: CGRect?
    private let displayCornerRadius: CGFloat?
    private let displayCornerRadii: GameControlCornerRadii?
    private let nativeScreenContour: Bool
    private let duoCorners: Bool
    private let bottomCornerGroups: (left: CGRect, right: CGRect)?

    public init(layout: MobileHUDLayout, snapshot: MobileGameSnapshot, selectedSkill: Int,
                paused: Bool, speed: Double, endRunArmed: Bool, panelImage: CGImage?,
                pressedPanelImage: CGImage? = nil, typography: GameMenuTypography?, counterStyle: ClassicCounterStyle = .game, skillIcons: [CGImage?] = [], authoredSkillIcons: [CGImage]? = nil, readOnly: Bool = false, playerName: String? = nil, playerPortrait: CGImage? = nil, statusDetails: StatusDetails? = nil, replayLevel: MobileLevelSummary? = nil, shape: GameControlShape = .square, duoCorners: Bool = false, displayBounds: CGRect? = nil, displayCornerRadius: CGFloat? = nil, displayCornerRadii: GameControlCornerRadii? = nil, nativeScreenContour: Bool = false,
                monochrome: Bool = false) {
        self.displayBounds = duoCorners ? displayBounds : nil
        self.displayCornerRadius = displayCornerRadius
        self.displayCornerRadii = displayCornerRadii
        self.nativeScreenContour = nativeScreenContour
        self.shape = shape
        self.duoCorners = duoCorners
        self.layout = layout; self.snapshot = snapshot; self.selectedSkill = selectedSkill
        self.paused = paused; self.speed = speed; self.endRunArmed = endRunArmed
        self.skillIcons = skillIcons
        self.authoredSkillIcons = authoredSkillIcons
        self.monochrome = monochrome && layout.panel == nil
        self.readOnly = readOnly
        self.playerName = playerName
        self.playerPortrait = playerPortrait
        self.counterStyle = counterStyle
        self.statusDetails = statusDetails
        self.replayLevel = replayLevel
        self.panelImage = panelImage; self.typography = typography
        self.pressedPanelImage = pressedPanelImage
        items = Self.targets(layout: layout, snapshot: snapshot, selectedSkill: selectedSkill,
                             paused: paused, speed: speed, endRunArmed: endRunArmed, readOnly: readOnly)
        let rates = items.filter { if case .releaseRate = $0.action { return true }; return false }
        let rate = layout.portrait?.rateValue.map { value in rates.reduce(value) { $0.union($1.frame) } }
        rateFrame = rate
        let grouped = Self.groupFrames(for: items, rate: rate, separateSkills: layout.television)
        controlGroups = grouped.0
        rateGroup = grouped.1
        let currentItems = items
        if duoCorners, let portrait = layout.portrait {
            let candidates = currentItems.indices.filter { index in
                let item = currentItems[index]
                switch item.action {
                case .skill:
                    return portrait.skills.contains(CGPoint(x: item.frame.midX, y: item.frame.midY))
                case .releaseRate, .pause, .endRun, .speed: return true
                default: return false
                }
            }
            let bottom = candidates.map { currentItems[$0].frame.maxY }.max() ?? 0
            let row = candidates.filter { abs(currentItems[$0].frame.maxY - bottom) < 0.01 }
            if let left = row.min(by: { currentItems[$0].frame.minX < currentItems[$1].frame.minX }),
               let right = row.max(by: { currentItems[$0].frame.maxX < currentItems[$1].frame.maxX }) {
                bottomCornerGroups = (grouped.0[left], grouped.0[right])
            } else { bottomCornerGroups = nil }
        } else { bottomCornerGroups = nil }
    }

    private static func groupFrames(for items: [Item], rate: CGRect?, separateSkills: Bool) -> ([CGRect], CGRect?) {
        var result = items.map(\.frame)
        let controls = items.indices.filter {
            if case .speedStep = items[$0].action { return false }
            return items[$0].action != .menu
        }
        let skills = controls.filter { if case .skill = items[$0].action { return true }; return false }
        let families = separateSkills ? [skills, controls.filter { !skills.contains($0) }] : [controls]
        for family in families {
            let frames = family.map { items[$0].frame }
            for group in GameHUDControlGroup.groups(frames, maximumGap: 0.01) {
                let bounds = group.reduce(CGRect.null) { $0.union(frames[$1]) }
                for index in group { result[family[index]] = bounds }
            }
        }
        var rateGroup: CGRect?
        if let rate {
            let indices = items.indices.filter { [.pause, .speed, .endRun].contains(items[$0].action) }
            let frames = [rate] + indices.map { items[$0].frame }
            for group in GameHUDControlGroup.groups(frames, maximumGap: 0.01) where group.contains(0) {
                let bounds = group.reduce(CGRect.null) { $0.union(frames[$1]) }
                rateGroup = bounds
                for index in group where index > 0 { result[indices[index - 1]] = bounds }
                for index in items.indices { if case .releaseRate = items[index].action { result[index] = bounds } }
            }
        }
        return (result, rateGroup)
    }

    public static func targets(layout: MobileHUDLayout, snapshot: MobileGameSnapshot, selectedSkill: Int,
                               paused: Bool, speed: Double, endRunArmed: Bool, readOnly: Bool = false) -> [Item] {
        var descriptors: [(MobileHUDAction, Int?, String)] = []
        if let rate = snapshot.releaseRate {
            descriptors.append((.releaseRate(-1), 0, L10n.text("Decrease release rate, currently \(rate)")))
            descriptors.append((.releaseRate(1), 1, L10n.text("Increase release rate, currently \(rate)")))
        }
        for (index, skill) in snapshot.skills.enumerated() {
            let amount = skill.isUnlimited ? L10n.text("unlimited") : L10n.text("\(skill.count) remaining")
            let selected = index == selectedSkill ? L10n.text(", selected") : ""
            descriptors.append((.skill(index), index + 2, L10n.text("\(SkillVocabulary.title(skill.name)), \(amount)\(selected)")))
        }
        descriptors.append((.pause, 10, paused ? L10n.text("Resume") : L10n.text("Pause")))
        let endRunLabel = snapshot.isEndingRun
            ? L10n.text("Undo end run")
            : (endRunArmed ? L10n.text("Confirm end run") : L10n.text("End run"))
        descriptors.append((.endRun, 11, endRunLabel))
        descriptors.append((.speed, nil, L10n.text("Speed \(Self.speedValue(speed))X")))
        if layout.supportsRewind {
            descriptors.append((.rewind, nil, L10n.text("Rewind")))
            descriptors.append((.stepBackward, nil, L10n.text("Step backward one tick")))
        }
        descriptors.append((.step, nil, L10n.text("Step forward")))
        if layout.showsMenuButton { descriptors.append((.menu, nil, L10n.text("Menu"))) }

        var items = zip(descriptors, layout.interface.controlFrames).map { descriptor, frame in
            Item(
                action: descriptor.0,
                frame: Self.cgRect(frame),
                sourceCell: descriptor.1,
                accessibilityLabel: descriptor.2,
                speedInputFrame: descriptor.0 == .speed && layout.speedArrows.count == 2
                    ? CGRect(x: layout.speedArrows[0].maxX, y: frame.y,
                             width: layout.speedArrows[1].minX - layout.speedArrows[0].maxX, height: frame.height) : nil
            )
        }
        if let frame = layout.hintFrame, !readOnly, !snapshot.isComplete {
            items.append(Item(action: .hints, frame: frame, sourceCell: nil,
                              accessibilityLabel: L10n.text("Hints"), speedInputFrame: nil))
        }
        if layout.speedArrows.count == 2 {
            items.append(Item(action: .speedStep(-1), frame: layout.speedArrows[0], sourceCell: nil,
                              accessibilityLabel: L10n.text("Slower"), speedInputFrame: nil))
            items.append(Item(action: .speedStep(1), frame: layout.speedArrows[1], sourceCell: nil,
                              accessibilityLabel: L10n.text("Faster"), speedInputFrame: nil))
        }
        if layout.speedTiers.isEmpty, !layout.speedTierFrame.isEmpty {
            items.append(Item(action: .speedPicker, frame: layout.speedTierFrame, sourceCell: nil,
                              accessibilityLabel: L10n.text("Choose speed"), speedInputFrame: nil))
        }
        for (index, tier) in layout.speedTiers.enumerated() {
            let strip = layout.speedTierFrame
            let width = strip.width / CGFloat(layout.speedTiers.count)
            let frame = CGRect(x: strip.minX + CGFloat(index) * width, y: strip.minY, width: width, height: strip.height)
            items.append(Item(action: .speedTier(tier), frame: frame, sourceCell: nil,
                              accessibilityLabel: L10n.text("Speed \(Self.speedValue(tier))X"), speedInputFrame: nil))
        }
        return items
    }

    private static var shortNames: [String: String] { [
        "walker": L10n.text("WALK"), "jumper": L10n.text("JUMP"), "shimmier": L10n.text("SHIM"), "slider": L10n.text("SLIDE"), "climber": L10n.text("CLIMB"),
        "swimmer": L10n.text("SWIM"), "floater": L10n.text("FLOAT"), "glider": L10n.text("GLIDE"), "disarmer": L10n.text("DISARM"), "bomber": L10n.text("BOMB"),
        "stoner": L10n.text("STONE"), "blocker": L10n.text("BLOCK"), "platformer": L10n.text("PLAT"), "builder": L10n.text("BUILD"), "stacker": L10n.text("STACK"),
        "laserer": L10n.text("LASER"), "basher": L10n.text("BASH"), "fencer": L10n.text("FENCE"), "miner": L10n.text("MINE"), "digger": L10n.text("DIG"), "cloner": L10n.text("CLONE"),
    ] }

    public func draw(in context: CGContext, bounds: CGRect, includeSkills: Bool = true, includeTicks: Bool = true) {
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        let statusFrame = Self.cgRect(layout.interface.statusFrame)
        if layout.interface.statusFrame.minY == layout.interface.safeFrame.minY {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: bounds.width, height: statusFrame.maxY))
        }
        if let panel = layout.panel {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: panel.frame.minY, width: bounds.width, height: bounds.height - panel.frame.minY))
            drawPanel(panel, context: context)
        } else {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(statusFrame)
            if layout.portrait != nil {
                context.setFillColor(CGColor(gray: monochrome ? 0 : 0.06, alpha: 1))
                if duoCorners {
                    context.addPath(GameControlGroupArt.path(in: headerSurface ?? statusFrame, screenEdges: true, topLeft: true, topRight: headerSurface != nil, screenRadius: screenRadius, cornerRadii: bitmapCorners))
                    context.fillPath()
                } else { shape.fill(statusFrame, in: context) }
                if shape == .rounded && !duoCorners {
                    GameDisplayArt.outline(in: context, frame: statusFrame, color: CGColor(gray: monochrome ? 1 : 0.25, alpha: 1), shape: shape)
                } else {
                    context.setFillColor(CGColor(gray: monochrome ? 1 : 0.25, alpha: 1))
                    context.fill(CGRect(x: statusFrame.minX, y: statusFrame.maxY - 1, width: statusFrame.width, height: 1))
                }
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(Self.cgRect(layout.interface.controlsFrame))
                if let value = layout.portrait?.rateValue {
                    let rate = items.filter { if case .releaseRate = $0.action { return true }; return false }
                        .reduce(value) { $0.union($1.frame) }
                    drawStoneSocket(rate, selected: false, pixel: 1, face: .rate, context: context)
                }
                for item in items {
                    if case .skill = item.action { continue }
                    if !includeTicks && (item.action == .step || item.action == .stepBackward) { continue }
                    drawCell(item, context: context)
                }
                if includeSkills { drawSkills(in: context) }
                if let value = layout.portrait?.rateValue, let rate = snapshot.releaseRate {
                    let box = contentFrame(value)
                    if monochrome || counterStyle != .macintosh || typography?.drawCounter("\(rate)", in: box, panelScale: 2, context: context) != true {
                        drawGameLabel("\(rate)", in: box, context: context)
                    }
                }
            } else {
                for item in items { drawCell(item, context: context) }
            }
        }
        if layout.television && !monochrome { GameDisplayArt.drawTVRecess(in: context, frame: statusFrame, sideBorders: false) }
        let frames = Self.statusFrames(layout: layout, hasPlayer: playerName != nil && replayLevel == nil, displayBounds: displayBounds)
        if let playerName, let player = frames.player {
            let identity = Self.playerFrames(in: player, name: playerName, portrait: playerPortrait, typography: typography)
            if let playerPortrait, let icon = identity.portrait {
                GameStoneArt.drawImage(playerPortrait, in: icon, context: context)
            }
            GamePixelTypography.draw(playerName, in: identity.name, context: context,
                typography: typography, palette: .green, maximumScale: 1, alignment: .left, monochrome: monochrome)
        }
        if let replayLevel {
            let parts = Self.replayStatusFrames(in: frames.counters)
            MobileReplayTitleArt.draw(level: replayLevel, in: parts.title, typography: typography,
                                      television: layout.television, context: context)
            drawStatus(in: parts.counters, context: context)
        } else { drawStatus(in: frames.counters, context: context) }
    }

    public func drawSkills(in context: CGContext, clipped: Bool = true) {
        guard let portrait = layout.portrait else { return }
        context.saveGState()
        if clipped { context.clip(to: edgeFrame(portrait.skills)) }
        for item in items { if case .skill = item.action { drawCell(item, context: context) } }
        context.restoreGState()
    }

    public func drawTicks(in context: CGContext) {
        for item in items where item.action == .step || item.action == .stepBackward { drawCell(item, context: context) }
    }

    // MARK: - Classic panel

    private func drawPanel(_ panel: MobilePanelMetrics, context: CGContext) {
        if panel.style == .lemmings3 {
            drawLemmings3Panel(panel, context: context)
            return
        }
        if let panelImage {
            GameStoneArt.drawImage(panelImage, in: panel.frame, context: context)
        }
        for item in items {
            switch item.action {
            case .pause, .endRun:
                drawGlyphButton(item, context: context, pixel: panel.bevel)
            case .speed:
                drawSpeed(item.frame, bevel: panel.bevel, context: context)
            case .rewind, .stepBackward, .step, .menu, .hints:
                drawIconButton(item, context: context)
            case .speedStep, .speedTier, .speedPicker:
                break
            case let .skill(index):
                let authoredIcon = authoredSkillIcons?[safe: index]
                if let icon = authoredIcon ?? (skillIcons[safe: index] ?? nil) {
                    drawNativeSkill(item, icon: icon, hardShadow: authoredIcon == nil, context: context, pixel: panel.bevel)
                } else if readOnly || snapshot.skills[safe: index]?.hasSupply == false {
                    context.setFillColor(CGColor(gray: 0, alpha: 0.65)); context.fill(item.frame)
                }
            case .releaseRate:
                drawRateButton(item, frame: item.frame, pixel: panel.bevel, context: context)
            }
        }
        drawCounts(panel, context: context)
        drawSkillLabels(panel, context: context)
        if authoredSkillIcons?[safe: selectedSkill] == nil, (skillIcons[safe: selectedSkill] ?? nil) == nil,
           let item = items.first(where: { $0.action == .skill(selectedSkill) }) {
            SkillPointerBadge.innerGlow(in: item.frame.insetBy(dx: 3, dy: 3), context: context)
            drawPressedPanelRim(item.frame, context: context)
        }
    }

    private func drawLemmings3Panel(_ panel: MobilePanelMetrics, context: CGContext) {
        if let panelImage {
            GameStoneArt.drawImage(panelImage, in: panel.frame, context: context)
        }
        for item in items {
            switch item.action {
            case let .skill(index):
                if let icon = skillIcons[safe: index] ?? nil {
                    drawStoneSocket(item.frame, selected: index == selectedSkill, pixel: panel.bevel, face: .skill(index), context: context)
                    let box = item.frame.insetBy(dx: 3 * panel.scale, dy: 3 * panel.scale)
                    let scale = min(box.width / CGFloat(icon.width), box.height / CGFloat(icon.height))
                    let w = CGFloat(icon.width) * scale, h = CGFloat(icon.height) * scale
                    GameStoneArt.drawImage(icon, in: CGRect(x: box.midX - w/2, y: box.midY - h/2, width: w, height: h), context: context)
                }
            case .pause where paused,
                 .endRun where endRunArmed || snapshot.isEndingRun == true,
                 .speed where speed > 1:
                drawPressedPanelCell(item, panel: panel, context: context)
            case .rewind, .stepBackward, .step, .menu, .hints:
                drawIconButton(item, context: context)
            default:
                break
            }
        }
        if let remaining = snapshot.remainingSeconds {
            let minutes = remaining / 60
            let seconds = remaining % 60
            let time = String(format: "%d:%02d", minutes, seconds)
            let box = CGRect(x: panel.frame.minX + 176 * panel.scale,
                             y: panel.frame.minY + 21 * panel.scale,
                             width: 37 * panel.scale, height: 12 * panel.scale)
            drawGameLabel(time, in: box, context: context)
        }
    }

    private func drawPressedPanelCell(_ item: Item, panel: MobilePanelMetrics, context: CGContext) {
        guard !readOnly else { return }
        if let pressedPanelImage {
            context.saveGState()
            context.clip(to: item.frame)
            GameStoneArt.drawImage(pressedPanelImage, in: panel.frame, context: context)
            context.restoreGState()
        } else {
            if case .skill = item.action {
                SkillPointerBadge.innerGlow(in: item.frame.insetBy(dx: 3, dy: 3), context: context)
            }
            drawPressedPanelRim(item.frame, context: context)
        }
    }

    private func drawNativeSkill(_ item: Item, icon: CGImage, hardShadow: Bool, context: CGContext, pixel: CGFloat) {
        guard case let .skill(index) = item.action else { return }
        drawStoneSocket(item.frame, selected: selectedSkill == index, pixel: pixel, face: .skill(index), context: context)
        let well = GameStoneArt.well(item.frame, pixel: pixel)
        let labelBottom = layout.panel.map { $0.frame.minY + 15 * $0.scale } ?? well.minY
        let top = min(well.maxY, max(well.minY, labelBottom))
        let art = CGRect(x: well.minX, y: top, width: well.width, height: max(0, well.maxY - top))
        guard art.width > 0, art.height > 0 else { return }
        let fit = min(art.width / CGFloat(icon.width), art.height / CGFloat(icon.height))
        let width = CGFloat(icon.width) * fit, height = CGFloat(icon.height) * fit
        context.saveGState()
        context.setAlpha(readOnly || snapshot.skills[safe: index]?.hasSupply == false ? 0.35 : 1)
        let iconFrame = CGRect(x: floor(art.midX - width / 2),
            y: SkillArtworkAlignment.originY(for: icon, scale: fit, centredIn: art), width: width, height: height)
        GameSkillSelectionArt.drawSprite(icon, in: iconFrame, selected: !readOnly && selectedSkill == index,
            hardShadow: hardShadow, halo: true, context: context)
        context.restoreGState()
    }

    private func drawCounts(_ panel: MobilePanelMetrics, context: CGContext) {
        for item in items {
            let value: String
            switch item.action {
            case .releaseRate:
                guard let rate = snapshot.releaseRate else { continue }
                value = "\(rate)"
            case let .skill(index):
                guard let skill = snapshot.skills[safe: index] else { continue }
                value = skill.isUnlimited ? "∞" : "\(skill.count)"
            default:
                continue
            }
            // Quantities sit in their own strip above the skill artwork.
            let box = CGRect(x: item.frame.minX, y: panel.frame.minY + panel.scale,
                             width: item.frame.width, height: 9 * panel.scale)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(box)
            if counterStyle != .macintosh || typography?.drawCounter(value, in: box, panelScale: panel.scale, context: context) != true {
                drawGameLabel(value, in: box, context: context)
            }
        }
    }

    private func drawSkillLabels(_ panel: MobilePanelMetrics, context: CGContext) {
        let names = snapshot.skills.map { Self.shortNames[$0.name.lowercased()] ?? SkillVocabulary.title($0.name).uppercased() }
        for item in items {
            guard case let .skill(index) = item.action, let name = names[safe: index] else { continue }
            let box = CGRect(x: item.frame.minX, y: panel.frame.minY + 10 * panel.scale,
                             width: item.frame.width, height: 6 * panel.scale)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(box)
            drawCompactCaption(name, in: box.insetBy(dx: 1, dy: 0), context: context)
        }
    }

    private func captionHeight(for width: CGFloat) -> CGFloat {
        if width >= 80 { return layout.television ? 24 : 18 }
        return width >= 48 ? 14 : 12
    }

    private func drawCompactCaption(_ name: String, in box: CGRect, textHeight: CGFloat? = nil,
                                    fitsBitmapCaption: Bool = false, context: CGContext) {
        let height = min(box.height, textHeight ?? captionHeight(for: box.width))
        guard box.width > 0, height > 0 else { return }
        let interface = typography?.interface ?? GameArtworkResources.menuInterface
        if !monochrome, let font = interface?.font(.small) {
            let width = box.width * CGFloat(font.cellHeight) / height
            let line = GameTextLayout.truncated(name, width: width, font: font)
            if GameLemmingsTypography.draw(line, in: box, height: height, interface: interface, halo: true, context: context) { return }
        }
        let line = fitsBitmapCaption ? name : GameTextLayout.truncated(name, width: box.width)
        GamePixelTypography.draw(line, in: box, context: context, typography: nil, maximumScale: 2,
            bitmapOnly: true, halo: true, monochrome: monochrome)
    }

    private func compactSkillCaptionFrame(for name: String, in frame: CGRect, contour: CGPath?) -> CGRect {
        let width = frame.width - 4
        let textHeight = captionHeight(for: width)
        let height = max(14, textHeight)
        let box = CGRect(x: frame.minX + 2, y: frame.maxY - height - 4, width: width, height: height)
        guard let contour else { return box }
        func clearBand(at top: CGFloat) -> CGRect {
            let y = top + height - 1
            let (left, right) = clearEdges(in: box, at: y, contour: contour)
            return CGRect(x: left, y: top, width: right - left, height: height)
        }
        var caption = clearBand(at: box.minY)
        if !duoCorners {
            while caption.width < min(40, width), caption.minY - 2 >= frame.minY + 36 {
                caption = clearBand(at: caption.minY - 2)
            }
            return caption
        }
        let font = (typography?.interface ?? GameArtworkResources.menuInterface)?.font(.small)
        let bitmapWidth = CGFloat(GamePixelTypography.width(of: name))
        let measuredWidth: CGFloat
        if monochrome {
            // The monochrome HUD draws a different font. Keep a full caption at 1×
            // if the 2× bitmap (including its halo) cannot fit inside the edge.
            let bounds = GamePixelTypography.verticalBounds(of: name)
            let fitsDouble = 2 * bitmapWidth + 2 <= width && 2 * CGFloat(bounds.bottom - bounds.top) <= height
            measuredWidth = bitmapWidth * (fitsDouble ? 2 : 1)
        } else {
            measuredWidth = font.map { GameTextLayout.width(of: name, font: $0) * textHeight / CGFloat($0.cellHeight) }
                ?? bitmapWidth
        }
        let desiredWidth = min(width, ceil(measuredWidth) + 2)
        while caption.width < desiredWidth, caption.minY - 2 >= frame.minY + 36 {
            caption = clearBand(at: caption.minY - 2)
        }
        let lineWidth = min(desiredWidth, caption.width)
        let centre = max(caption.minX + lineWidth / 2, min(box.midX, caption.maxX - lineWidth / 2))
        return CGRect(x: centre - lineWidth / 2, y: caption.minY, width: lineWidth, height: height)
    }

    private func clearEdges(in box: CGRect, at y: CGFloat, contour: CGPath) -> (CGFloat, CGFloat) {
        var left = box.minX, right = box.maxX
        while left < right, !contour.contains(CGPoint(x: left, y: y)) { left = min(right, left + 1) }
        while right > left, !contour.contains(CGPoint(x: right, y: y)) { right = max(left, right - 1) }
        return (left, right)
    }

    private func drawSpeed(_ frame: CGRect, bevel: CGFloat, context: CGContext) {
        let active = speed > 1
        drawStoneSocket(frame, selected: active, pixel: bevel, face: .speed, context: context)
        let frame = contentFrame(frame)
        let pixel = SpeedPanelArt.pixel(forHeight: frame.height)
        let label: CGRect
        if layout.speedArrows.count == 2 {
            let left = layout.speedArrows[0], right = layout.speedArrows[1]
            SpeedPanelArt.drawArrow(in: context, box: left, pointsRight: false, monochrome: monochrome)
            SpeedPanelArt.drawArrow(in: context, box: right, pointsRight: true, monochrome: monochrome)
            label = CGRect(x: left.maxX, y: frame.minY, width: right.minX - left.maxX, height: frame.height)
                .insetBy(dx: frame.height >= 60 ? 4 * pixel : pixel, dy: duoCorners ? 2 : 6 * pixel)
        } else {
            label = frame.insetBy(dx: 3, dy: 2)
        }
        if duoCorners {
            drawSpeedLabel(Self.speedLabel(speed), in: label, context: context)
            SpeedPanelArt.drawForwardMark(belowCentreOf: label, in: context, monochrome: monochrome)
        } else {
            let labelBox = SpeedPanelArt.multiplierBox(in: label, context: context, monochrome: monochrome)
            drawSpeedLabel(Self.speedLabel(speed), in: labelBox, context: context)
        }
    }

    private func drawPressedPanelRim(_ frame: CGRect, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        func contour(_ inset: CGFloat) -> CGPath { shape.path(in: frame, inset: inset) }
        context.saveGState()
        context.addPath(contour(0))
        context.addPath(contour(4))
        context.clip(using: .evenOdd)
        GamePlayButtonArt.drawBevel(in: context, pixel: 1, selected: true, path: contour)
        context.restoreGState()
        context.addPath(contour(1))
        context.clip()
        GameControlGroupArt.drawSelectionGlow(along: contour(2.5), context: context)
    }

    // MARK: - Compact cells

    public func controlContour(for item: Item) -> CGPath? {
        let frame = item.frame
        if layout.portrait != nil {
            let group = item.action == .menu ? headerSurface ?? controlGroup(containing: frame) : controlGroup(containing: frame)
            let corners = cornerFlags(for: group)
            return GameControlGroupArt.path(in: group, bottomLeft: corners.left, bottomRight: corners.right,
                screenEdges: duoCorners, topLeft: duoCorners && item.action == .menu, topRight: duoCorners && item.action == .menu,
                screenRadius: screenRadius, cornerRadii: bitmapCorners)
        }
        return shape == .rounded ? shape.path(in: frame, inset: 1) : nil
    }

    private func drawCell(_ item: Item, context: CGContext) {
        let frame = item.frame
        let selected: Bool = switch item.action {
        case let .skill(index): index == selectedSkill
        case .pause: paused
        case .endRun: snapshot.isEndingRun || endRunArmed
        case .speed: speed > 1
        case let .speedTier(tier): speed == tier
        default: false
        }
        context.saveGState()
        defer {
            if layout.television && !selected && !monochrome {
                GameStoneArt.drawTVDepth(in: context, frame: frame.intersection(item.inputFrame), shape: shape)
            }
            context.restoreGState()
        }
        let contour = controlContour(for: item)
        if let contour {
            context.addPath(contour)
            context.clip()
        }
        switch item.action {
        case .releaseRate:
            let socket = layout.portrait != nil ? frame : CGRect(x: frame.minX, y: frame.minY + 18, width: frame.width, height: frame.height - 18)
            drawRateButton(item, frame: socket, pixel: 1, context: context)
            if layout.portrait == nil { drawCompactCount(item, in: frame, context: context) }
        case .skill(let index):
            drawStoneSocket(frame, selected: selected, pixel: 1, face: .skill(index), context: context)
            guard let skill = snapshot.skills[safe: index] else { return }
            let name = Self.shortNames[skill.name.lowercased()] ?? SkillVocabulary.title(skill.name).uppercased()
            let scale = layout.compactScale
            let visibleFrame = contentFrame(frame)
            let well = GameStoneArt.well(visibleFrame, pixel: 1)
            let caption = compactSkillCaptionFrame(for: name, in: visibleFrame, contour: edgeContentContour(for: visibleFrame) ?? contour)
            let chronicles = statusDetails?.engineIdentifier == "lemmings3" || layout.panel?.style == .lemmings3
            let artTop = visibleFrame.minY + (chronicles ? 4 : duoCorners ? 24 : 22)
            let artBottom = caption.minY - (duoCorners ? 3 : 1)
            let art = CGRect(x: well.minX, y: artTop, width: well.width, height: max(0, artBottom - artTop))
            let iconScale: CGFloat = duoCorners ? 0.92 : 1
            context.saveGState()
            context.clip(to: selected ? well : well.intersection(art))
            if !monochrome && (readOnly || !skill.hasSupply) { context.setAlpha(0.35) }
            let nativePanel = selected && !readOnly ? pressedPanelImage : panelImage
            let nativeGlyph = chronicles || pressedPanelImage == nil ? nil
                : nativePanel.flatMap { Lemmings3PanelArt.skillGlyph(in: $0, index: index) }
            let authoredIcon = authoredSkillIcons?[safe: index]
            if let icon = nativeGlyph ?? authoredIcon ?? (skillIcons[safe: index] ?? nil) {
                let available = min(art.width / CGFloat(icon.width), art.height / CGFloat(icon.height))
                let fit = layout.isDiorama && available > 0
                    ? (available >= 1 ? floor(available) : 1 / ceil(1 / available)) : available * iconScale
                let iconFrame = CGRect(x: floor(art.midX - CGFloat(icon.width) * fit / 2),
                    y: SkillArtworkAlignment.originY(for: icon, scale: fit, centredIn: art),
                    width: CGFloat(icon.width) * fit, height: CGFloat(icon.height) * fit)
                if monochrome {
                    GameStoneArt.drawTextOutline(icon, in: iconFrame, monochrome: true, context: context)
                    GameStoneArt.drawImage(icon, in: iconFrame, context: context)
                } else {
                    GameSkillSelectionArt.drawSprite(icon, in: iconFrame, selected: selected && nativeGlyph == nil,
                        hardShadow: authoredIcon == nil, halo: true, context: context)
                }
            } else if !monochrome, layout.panel?.style != .lemmings3, let cell = item.sourceCell,
               let image = panelImage?.cropping(to: CGRect(x: cell * 16, y: 16, width: 16, height: 24)) {
                let fit = min(scale, art.width / 16, art.height / 24) * iconScale
                let iconFrame = CGRect(x: floor(art.midX - 8 * fit), y: floor(art.midY - 12 * fit), width: 16 * fit, height: 24 * fit)
                GameStoneArt.drawImage(image, in: iconFrame, context: context)
            }
            context.restoreGState()
            if !chronicles { drawCompactCount(item, in: visibleFrame, context: context) }
            drawCompactCaption(name, in: caption,
                textHeight: duoCorners ? captionHeight(for: visibleFrame.width - 4) : nil,
                fitsBitmapCaption: monochrome && duoCorners, context: context)
        case .pause, .endRun:
            drawGlyphButton(item, context: context, pixel: 1)
        case .speed:
            drawSpeed(frame, bevel: 1, context: context)
        case .menu, .rewind, .stepBackward, .step, .hints:
            drawIconButton(item, context: context)
        case .speedPicker:
            drawSpeedTierSocket(frame, selected: false, context: context)
            drawCompactCaption(L10n.text("Speed"), in: frame.insetBy(dx: 4, dy: 6).offsetBy(dx: 0, dy: -3), context: context)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            let top = duoCorners ? min(frame.maxY - 9, floor(frame.midY) + 13) : frame.maxY - 9
            for row in 0..<3 {
                let half = CGFloat(2 - row)
                context.fill(CGRect(x: floor(frame.midX) - half, y: top + CGFloat(row), width: 2 * half + 1, height: 1))
            }
        case let .speedTier(tier):
            drawSpeedTierSocket(frame, selected: selected, context: context)
            drawSpeedLabel(Self.speedLabel(tier), in: frame.insetBy(dx: 3, dy: 6), context: context)
            if selected {
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                let top = duoCorners ? min(frame.maxY - 5, floor(frame.midY) + 16) : frame.maxY - 5
                context.fill(CGRect(x: frame.midX - 8, y: top, width: 16, height: 2))
            }
        case .speedStep:
            break
        }
    }

    private func drawSpeedTierSocket(_ frame: CGRect, selected: Bool, context: CGContext) {
        GameControlGroupArt.draw(in: context, frame: frame, group: layout.speedTierFrame,
            selected: selected, face: .speed, monochrome: monochrome, ditheredRock: true,
            bottomLeft: duoCorners, bottomRight: duoCorners,
            screenEdges: duoCorners, topLeft: duoCorners, topRight: duoCorners, screenRadius: 22)
    }

    private func drawSpeedLabel(_ text: String, in box: CGRect, context: CGContext) {
        if monochrome { drawGameLabel(text, in: box, context: context) }
        else { SpeedPanelArt.drawMultiplier(text, in: box, interface: typography?.interface, context: context) }
    }

    private func drawCompactCount(_ item: Item, in frame: CGRect, context: CGContext) {
        let value: String
        switch item.action {
        case .releaseRate:
            guard let rate = snapshot.releaseRate else { return }
            value = "\(rate)"
        case let .skill(index):
            guard let skill = snapshot.skills[safe: index] else { return }
            value = skill.isUnlimited ? "∞" : "\(skill.count)"
        default:
            return
        }
        let count = CGRect(x: frame.minX + 4, y: frame.minY + 3, width: frame.width - 8, height: 18)
        if !monochrome, counterStyle == .macintosh, typography?.drawCounter(value, in: count, panelScale: 2, context: context) == true { return }
        drawGameLabel(value, in: count, context: context)
    }

    private func drawIconButton(_ item: Item, context: CGContext) {
        let enabled = item.action == .step ? paused : (item.action == .stepBackward || item.action == .rewind ? snapshot.tick > 0 : true)
        if item.action == .menu {
            if layout.portrait != nil {
                let header = headerSurface
                let frame = header.map { CGRect(x: item.frame.minX, y: $0.minY, width: item.frame.width, height: $0.height) } ?? item.frame
                GameControlGroupArt.draw(in: context, frame: frame, group: header ?? item.frame, selected: false,
                    monochrome: monochrome, ditheredRock: true,
                    screenEdges: duoCorners, topLeft: duoCorners, topRight: duoCorners, screenRadius: screenRadius, cornerRadii: bitmapCorners)
            } else if monochrome {
                drawStoneSocket(item.frame, selected: false, pixel: 1, face: .hints, context: context)
            } else {
                GameStoneArt.draw(in: context, frame: item.frame, selected: false, pixel: 1, shape: shape)
            }
        } else {
            let face: GamePlayButtonArt.Face = switch item.action {
            case .hints: .hints
            case .rewind: .rewind
            case .stepBackward: .stepBackward
            default: .stepForward
            }
            drawStoneSocket(item.frame, selected: false, pixel: 1, face: face, context: context)
        }
        let glyph: PanelGlyphArt
        switch item.action {
        case .menu: glyph = .mobileMenu
        case .hints: glyph = .hints
        case .rewind: glyph = .rewind
        case .stepBackward: glyph = .stepBackward
        default: glyph = .stepForward
        }
        let glyphFrame: CGRect
        if item.action == .menu, let header = headerSurface {
            glyphFrame = CGRect(x: item.frame.minX, y: header.midY - item.frame.height / 2,
                                width: item.frame.width, height: item.frame.height)
        } else {
            glyphFrame = item.frame
        }
        var well = GameStoneArt.well(glyphFrame, pixel: 1)
        if item.action == .menu, let contour = edgeContentContour(for: glyphFrame) {
            let (left, right) = clearEdges(in: well, at: well.midY - 10, contour: contour)
            well = CGRect(x: left, y: well.minY, width: right - left, height: well.height)
        }
        let fittedMenu = duoCorners && item.action == .menu
        let width = fittedMenu ? min(26, well.width) : duoCorners ? well.width * 0.9 : well.width
        let height = fittedMenu ? min(20, well.height) : well.height * (duoCorners ? 0.75 : 0.85)
        guard let image = Self.glyphImage(glyph, fitting: CGSize(width: width, height: height)) else { return }
        let scale = fittedMenu ? min(width / image.size.width, height / image.size.height) : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        context.saveGState()
        let icon = CGRect(
            x: floor(well.midX - size.width / 2), y: floor(well.midY - size.height / 2),
            width: size.width, height: size.height)
        drawControlGlyph(image.image, in: icon, enabled: enabled, context: context)
        context.restoreGState()
    }

    // MARK: - Shared pieces

    private func drawRateButton(_ item: Item, frame: CGRect, pixel: CGFloat, context: CGContext) {
        guard case let .releaseRate(delta) = item.action else { return }
        if layout.portrait == nil {
            drawStoneSocket(frame, selected: false, pixel: pixel, face: delta < 0 ? .rateDown : .rateUp, context: context)
        }
        context.saveGState()
        if !snapshot.canAdjustReleaseRate || (readOnly && !monochrome) { context.setAlpha(0.35) }
        drawGameLabel(delta < 0 ? "-" : "+", in: GameStoneArt.well(contentFrame(frame), pixel: pixel), context: context)
        context.restoreGState()
    }

    public static func edgeInputFrame(for item: Item, layout: MobileHUDLayout, displayBounds: CGRect, screenEdges: Bool) -> CGRect {
        guard screenEdges, layout.portrait != nil else { return item.inputFrame }
        var frame = item.inputFrame
        if item.action == .menu {
            frame.size.height = frame.maxY - displayBounds.minY
            frame.origin.y = displayBounds.minY
        } else if abs(frame.maxY - layout.interface.safeFrame.maxY) < 0.01 {
            frame.size.height = displayBounds.maxY - frame.minY
        }
        return frame
    }

    private var screenRadius: CGFloat? {
        guard let displayBounds else { return nil }
        return max(20, displayCornerRadius ?? 0, layout.interface.safeFrame.minY - displayBounds.minY,
                   displayBounds.maxY - layout.interface.safeFrame.maxY)
    }

    private var screenCorners: GameControlCornerRadii {
        displayCornerRadii ?? GameControlCornerRadii(topLeft: screenRadius ?? 0, topRight: screenRadius ?? 0,
            bottomLeft: screenRadius ?? 0, bottomRight: screenRadius ?? 0)
    }

    private var bitmapCorners: GameControlCornerRadii {
        nativeScreenContour ? GameControlCornerRadii(topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0)
            : screenCorners.inset(by: 2)
    }

    private func edgeContentContour(for frame: CGRect) -> CGPath? {
        guard let displayBounds, duoCorners else { return nil }
        let radii = screenCorners
        let left = frame.minX < displayBounds.minX + max(radii.topLeft, radii.bottomLeft)
        let right = frame.maxX > displayBounds.maxX - max(radii.topRight, radii.bottomRight)
        guard left || right else { return nil }
        return GameControlGroupArt.path(in: displayBounds, inset: 5, bottomLeft: left, bottomRight: right,
            screenEdges: true, topLeft: left, topRight: right, cornerRadii: radii)
    }

    private func edgeGroup(_ frame: CGRect) -> CGRect {
        guard let displayBounds, let bottom = bottomCornerGroups?.right.maxY,
              abs(frame.maxY - bottom) < 0.01 else { return frame }
        return CGRect(x: frame.minX, y: frame.minY, width: frame.width,
                      height: displayBounds.maxY - frame.minY)
    }

    private func edgeFrame(_ frame: CGRect) -> CGRect { edgeGroup(frame) }

    /// Centre bottom-row artwork within the complete visible surface, including its lower clearance.
    private func contentFrame(_ frame: CGRect) -> CGRect {
        let extended = edgeFrame(frame)
        guard extended != frame else { return frame }
        var content = extended.insetBy(dx: 0, dy: 2)
        if let displayBounds {
            func clearance(_ radius: CGFloat) -> CGFloat {
                let distance = max(0, min(radius, displayBounds.maxY - content.midY))
                return max(0, radius - sqrt(max(0, radius * radius - (radius - distance) * (radius - distance)))) + 3
            }
            if abs(frame.minX - displayBounds.minX) < 0.01 {
                let inset = min(clearance(nativeScreenContour ? 0 : screenCorners.bottomLeft), content.width - 8)
                content.origin.x += inset
                content.size.width -= inset
            }
            if abs(frame.maxX - displayBounds.maxX) < 0.01 {
                content.size.width -= min(clearance(nativeScreenContour ? 0 : screenCorners.bottomRight), content.width - 8)
            }
        }
        return content
    }

    private var headerSurface: CGRect? {
        guard let displayBounds, layout.portrait != nil else { return nil }
        return CGRect(x: displayBounds.minX + 2, y: displayBounds.minY + 2,
                      width: displayBounds.width - 4, height: layout.interface.statusFrame.maxY - displayBounds.minY - 2)
    }

    private func controlGroup(containing frame: CGRect) -> CGRect {
        if frame == rateFrame { return borderGroup(edgeGroup(rateGroup ?? frame)) }
        guard let index = items.firstIndex(where: { $0.frame == frame }) else { return frame }
        return borderGroup(edgeGroup(controlGroups[index]))
    }

    private func borderGroup(_ frame: CGRect) -> CGRect {
        guard let displayBounds, bottomCornerGroups != nil,
              frame.minY >= layout.interface.controlsFrame.minY - 0.01 else { return frame }
        // A display corner can cross more than one row. Every deck cell clips
        // against this same contour, including the skill row above transport.
        let radius = nativeScreenContour ? 0 : max(screenCorners.bottomLeft, screenCorners.bottomRight)
        let top = min(layout.interface.controlsFrame.minY, displayBounds.maxY - radius - 2)
        return CGRect(x: displayBounds.minX + 2, y: top, width: displayBounds.width - 4,
                      height: displayBounds.maxY - top - 2)
    }

    private func cornerFlags(for group: CGRect) -> (left: Bool, right: Bool) {
        guard duoCorners, let displayBounds, bottomCornerGroups != nil else { return (false, false) }
        let followsDisplay = abs(group.minX - displayBounds.minX - 2) < 0.01
            && abs(group.maxX - displayBounds.maxX + 2) < 0.01
            && abs(group.maxY - displayBounds.maxY + 2) < 0.01
        return (followsDisplay, followsDisplay)
    }

    private func drawStoneSocket(_ frame: CGRect, selected: Bool, pixel: CGFloat,
                                 face: GamePlayButtonArt.Face, context: CGContext) {
        // On a 1-bit Duo the rock pattern competes with the skill, especially
        // when inverted. Let the selection rim change, not the reading surface.
        let flatSkill = if case .skill = face { monochrome && duoCorners } else { false }
        if layout.portrait != nil {
            let group = controlGroup(containing: frame)
            let corners = cornerFlags(for: group)
            GameControlGroupArt.draw(in: context, frame: edgeFrame(frame), group: group, selected: selected, face: face,
                monochrome: monochrome, ditheredRock: !flatSkill,
                bottomLeft: corners.left, bottomRight: corners.right, screenEdges: duoCorners, screenRadius: screenRadius, cornerRadii: bitmapCorners)
        } else if monochrome {
            GameStoneArt.drawSocket(in: context, frame: frame, selected: selected, pixel: pixel, monochrome: true, shape: shape)
            guard !flatSkill else { return }
            context.saveGState()
            defer { context.restoreGState() }
            context.addPath(shape.path(in: frame, inset: 4 * pixel))
            context.clip()
            let inverted = if case .skill = face { selected } else { false }
            GameStoneArt.drawMonochromeRock(in: GameStoneArt.well(frame, pixel: pixel),
                inverted: inverted, context: context)
        } else {
            GamePlayButtonArt.draw(in: context, frame: frame, selected: selected, pixel: pixel, face: face, shape: shape)
        }
    }

    private func drawGlyphButton(_ item: Item, context: CGContext, pixel: CGFloat) {
        context.saveGState()
        defer { context.restoreGState() }
        let enabled = !readOnly || item.action != .endRun
        if !enabled && !monochrome { context.setAlpha(0.35) }
        let selected = item.action == .pause ? paused : (snapshot.isEndingRun || endRunArmed)
        let glyph: PanelGlyphArt
        if item.action == .pause { glyph = paused ? .play : .pause }
        else { glyph = snapshot.isEndingRun == true ? .undo : .nuke }
        drawStoneSocket(item.frame, selected: selected, pixel: pixel,
            face: item.action == .pause ? .pause : .endRun, context: context)
        let glyphFrame = contentFrame(item.frame)
        let well = GameStoneArt.well(glyphFrame, pixel: pixel)
        if let image = Self.glyphImage(glyph,
            fitting: glyph == .undo ? glyph.fittingSize(in: glyphFrame.size)
                : item.action == .pause ? well.insetBy(dx: 4 * pixel, dy: 4 * pixel).size
                : glyph.isOriginalTile ? glyphFrame.insetBy(dx: 2, dy: 2).size : well.size,
            transparentRock: glyph.isOriginalTile) {
            let icon = CGRect(
                x: floor(well.midX - image.size.width / 2), y: floor(well.midY - image.size.height / 2),
                width: image.size.width, height: image.size.height)
            drawControlGlyph(image.image, in: icon, enabled: enabled, context: context)
        }
    }

    private func drawControlGlyph(_ image: CGImage, in frame: CGRect, enabled: Bool, context: CGContext) {
        if !monochrome {
            context.setAlpha(enabled ? 1 : 0.35)
            GameStoneArt.drawTextOutline(image, in: frame, halo: true, context: context)
            GameStoneArt.drawImage(image, in: frame, context: context)
            return
        }
        GameStoneArt.drawTextOutline(image, in: frame, monochrome: true, context: context)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: frame.minX, y: frame.maxY)
        context.scaleBy(x: 1, y: -1)
        let box = CGRect(origin: .zero, size: frame.size)
        context.clip(to: box, mask: image)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        if enabled {
            context.fill(box)
        } else {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(box)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            for y in 0..<Int(box.height) {
                for x in stride(from: y % 2, to: Int(box.width), by: 2) {
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    /// Panel text in the game font, falling back to the pixel font when it will not fit.
    private func drawGameLabel(_ text: String, in box: CGRect, context: CGContext) {
        let plain = text.replacingOccurrences(of: "∞", with: "*")
        if monochrome {
            GamePixelTypography.draw(text, in: box, context: context, typography: nil, maximumScale: 2, monochrome: true)
        } else if let font = typography?.font(.small),
           font.height(of: GameMenuTypography.menuText(plain)) <= Int(box.height), font.width(of: GameMenuTypography.menuText(plain)) <= Int(box.width) {
            GamePixelTypography.draw(plain, in: box, context: context, typography: typography, maximumScale: 1, halo: true)
        } else {
            let bounds = GamePixelTypography.verticalBounds(of: plain)
            let scale = max(1, min(3, floor(min(box.height / CGFloat(bounds.bottom - bounds.top), box.width / CGFloat(GamePixelTypography.width(of: plain))))))
            GamePixelTypography.draw(plain, in: box, context: context, typography: typography, maximumScale: scale,
                bitmapOnly: true, halo: true)
        }
    }

    /// Anchor the profile portrait and name at the leading corner.
    public static func playerFrames(in frame: CGRect, name: String, portrait: CGImage?,
                                    typography: GameMenuTypography?) -> (portrait: CGRect?, name: CGRect) {
        let row = frame.insetBy(dx: 6, dy: 0)
        let iconSize: CGSize
        if let portrait {
            let fit = min(row.height / CGFloat(portrait.height), 20 / CGFloat(portrait.width))
            let scale = fit >= 1 ? floor(fit) : 1 / ceil(1 / fit)
            iconSize = CGSize(width: CGFloat(portrait.width) * scale, height: CGFloat(portrait.height) * scale)
        } else { iconSize = .zero }
        let gap: CGFloat = portrait == nil ? 0 : 6
        let plain = GameMenuTypography.menuText(name)
        let naturalWidth = typography?.width(of: plain, face: .small, scale: 1) ?? CGFloat(GamePixelTypography.width(of: plain))
        let width = min(naturalWidth, max(0, row.width - iconSize.width - gap))
        let x = floor(row.minX)
        let icon = portrait.map { _ in CGRect(x: x, y: floor(row.midY - iconSize.height / 2),
                                              width: iconSize.width, height: iconSize.height) }
        return (icon, CGRect(x: x + iconSize.width + gap, y: row.minY, width: width, height: row.height))
    }

    /// Player identity and counters share the opaque HUD strip, away from gameplay input.
    public static func statusFrames(layout: MobileHUDLayout, hasPlayer: Bool,
                                    displayBounds: CGRect? = nil) -> (player: CGRect?, counters: CGRect) {
        var frame = cgRect(layout.interface.statusFrame)
        if let displayBounds, layout.portrait != nil {
            frame.size.height = frame.maxY - displayBounds.minY - 2
            frame.origin.y = displayBounds.minY + 2
            let band = MobileRect(x: frame.minX, y: frame.midY - 22, width: frame.width, height: 44)
            let clear = MobileDisplayRegions.clearHorizontalFrame(band, avoiding: layout.reservedRegions)
            frame.origin.x = clear.minX
            frame.size.width = clear.width
        }
        if layout.panel != nil && !layout.television {
            // The final navigation targets sit to the right of the status strip.
            // Use layout geometry because the actual skill count varies by engine.
            let navigationCount = (layout.supportsRewind ? 3 : 1) + (layout.showsMenuButton ? 1 : 0)
            if let navigation = layout.interface.controlFrames.suffix(navigationCount).first,
               navigation.minY < frame.maxY, navigation.maxY > frame.minY {
                frame.size.width = max(0, min(frame.width, navigation.minX - frame.minX - 4))
            }
        }
        let banks = layout.statusBanks.map { bank -> CGRect in
            let rect = cgRect(bank)
            return CGRect(x: rect.minX, y: frame.minY, width: rect.width, height: frame.height)
        }
        if banks.count > 1, let leading = banks.first, let trailing = banks.last {
            let player = hasPlayer ? CGRect(x: leading.minX, y: leading.minY,
                width: min(200, leading.width), height: leading.height) : nil
            return (player, trailing)
        }
        guard hasPlayer else { return (nil, frame) }
        let minimumPlayerWidth: CGFloat = layout.hintFrame == nil ? 90 : 72
        let playerWidth = min(200, max(minimumPlayerWidth, floor(frame.width * 0.28)))
        return (CGRect(x: frame.minX, y: frame.minY, width: playerWidth, height: frame.height),
                CGRect(x: frame.minX + playerWidth + 8, y: frame.minY,
                       width: max(0, frame.width - playerWidth - 8), height: frame.height))
    }

    public static func replayStatusFrames(in frame: CGRect) -> (title: CGRect, counters: CGRect) {
        let counters = min(240, floor(frame.width * 0.4))
        return (CGRect(x: frame.minX, y: frame.minY, width: frame.width - counters - 4, height: frame.height),
                CGRect(x: frame.maxX - counters, y: frame.minY, width: counters, height: frame.height))
    }

    public struct StatusField {
        public let id: String
        public let text: String
        public let frame: CGRect
        public let palette: GamePixelTypography.Palette
        public let bitmapOnly: Bool
        public let scale: CGFloat
        public let face: GameMenuTypography.Face
    }

    /// Prioritise rescue progress and the clock. Extra statistics use available horizontal space.
    /// Each statistic owns a fixed slot sized for its widest possible value, and its text stays
    /// left aligned in that slot. Changing digits, states or speeds never moves another statistic.
    public static func statusFields(in frame: CGRect, snapshot: MobileGameSnapshot, details: StatusDetails?,
                                    engineIdentifier: String, paused: Bool, speed: Double,
                                    typography: GameMenuTypography?, enlargesText: Bool = false,
                                    showsAttemptScore: Bool = true) -> [StatusField] {
        guard frame.width >= 24, frame.height >= 8 else { return [] }
        let compact = frame.width < 440
        let gap: CGFloat = compact || enlargesText ? 8 : 20
        let row = frame.insetBy(dx: 6, dy: 2)
        let percent = snapshot.saved * 100 / max(1, snapshot.total)
        let minutes = max(0, details?.clockLimitSeconds ?? 5999) / 60
        let time = snapshot.remainingSeconds.map { String(format: "%d:%02d", max(0, $0) / 60, max(0, $0) % 60) } ?? "--:--"
        // Narrow bars abbreviate labels, but retain the regular game lettering.
        let bitmap = typography == nil || row.height < 12
        func width(_ text: String, face: GameMenuTypography.Face = .small) -> CGFloat {
            if bitmap { return CGFloat(GamePixelTypography.width(of: text) + (enlargesText ? 1 : 0)) }
            return typography?.width(of: GameMenuTypography.menuText(text), face: face, scale: 1) ?? 0
        }
        // Slot templates use the widest digit at the largest digit count a value can reach.
        let digit = bitmap ? Self.pixelDigit : typography?.smallNumericDigit ?? "8"
        func wide(_ bound: Int) -> String { String(repeating: digit, count: String(max(0, bound)).count) }
        let population = details?.populationLimit ?? snapshot.total
        let count = wide(population)
        let clockTemplate = "\(wide(max(10, minutes))):\(digit)\(digit)"
        let clock = compact ? time : L10n.text("TIME \(time)")
        let clockSlot = max(width(compact ? "--:--" : L10n.text("TIME --:--")), width(compact ? clockTemplate : L10n.text("TIME \(clockTemplate)")))
        let scoreFace: GameMenuTypography.Face = !bitmap && !enlargesText && frame.width >= 1200 ? .large : .small
        func scoreText(_ saved: String, _ percent: String, full: Bool) -> String {
            guard full else { return "\(saved)/\(snapshot.required)" }
            return compact ? "\(saved)/\(snapshot.required) \(percent)%"
                : L10n.text("HOME \(saved)/\(snapshot.required)") + " (\(percent)%)"
        }
        let scoreDigit = scoreFace == .large ? typography?.largeNumericDigit ?? digit : digit
        let scoreCount = String(repeating: scoreDigit, count: count.count)
        let percentBound = String(repeating: scoreDigit, count: 3)
        let fullScoreWidth = width(scoreText(scoreCount, percentBound, full: true), face: scoreFace)
        let compactScoreWidth = width(scoreText(scoreCount, percentBound, full: false), face: scoreFace)
        let points = showsAttemptScore ? snapshot.attemptScore?.total : nil
        let pointsWidth = points.map { width(AttemptScoreText.hud(wide(max(999_999, $0)))) } ?? 0
        // The state slot is reserved even while empty so a pause never shifts its neighbours.
        let states = [L10n.text("COMPLETE"), L10n.text("FAILED"), L10n.text("NUKING"), L10n.text("PAUSED")]
        let state = snapshot.isComplete ? (snapshot.didWin ? states[0] : states[1])
            : snapshot.isEndingRun ? states[2] : paused ? states[3] : ""
        let speedWidth = width(L10n.text("SPEED \(digit)\(digit).\(digit)X"))
        var candidates: [(id: String, text: String, slot: CGFloat)] = [("time", clock, clockSlot),
            ("state", state, states.map { width($0) }.max() ?? 0)]
        if let details {
            let allowance = wide(max(0, min(Int.max - 1, population) - snapshot.required + 1))
            candidates.append(("allowance", details.deathCounter, max(width("SAFE"), width("\(allowance)/\(allowance) 💀"))))
        }
        candidates.append(("out", L10n.text("OUT \(snapshot.released)/\(snapshot.total)"),
                           width(L10n.text("OUT \(count)/\(count)"))))
        if let details { candidates.append(("lost", L10n.text("LOST \(details.lost)"), width(L10n.text("LOST \(count)")))) }
        if engineIdentifier == "lemmings3" {
            candidates.append(("reserve", L10n.text("LEFT \(max(0, snapshot.total - snapshot.released))"),
                               width(L10n.text("LEFT \(count)"))))
        }
        if let rate = snapshot.releaseRate {
            let interval = engineIdentifier == "neo-interval"
            let title = interval ? L10n.text("Interval") : L10n.text("Rate")
            candidates.append(("rate", "\(title) \(rate)", width("\(title) \(wide(interval ? 999 : 100))")))
        }
        let speedText = L10n.text("SPEED \(speedLabel(speed))")
        candidates.append(("speed", speedText, speedWidth))
        var scale: CGFloat = 1
        if enlargesText {
            scale = bitmap ? 2 : 1
            let largerScale = scale + 1
            let fullWidth = candidates.reduce(fullScoreWidth + pointsWidth) { $0 + $1.slot }
            let cellHeight = bitmap ? 7 : typography?.height(face: .small, scale: 1) ?? 18
            if fullWidth * largerScale + gap * CGFloat(candidates.count + (points == nil ? 0 : 1)) <= row.width,
               cellHeight * largerScale <= row.height {
                scale = largerScale
            }
        }
        let scoreScale = bitmap ? max(2, scale) : scale
        let clockWidth = clockSlot * scale
        let pointsSlot = pointsWidth * scale
        let inlinePoints = points != nil && compactScoreWidth * scoreScale + clockWidth + pointsSlot + gap * 2 <= row.width
        let lineHeight = bitmap ? 7 * scoreScale : (typography?.height(face: .small, scale: 1) ?? 18) * scale
        let stackedPoints = points != nil && !inlinePoints && row.height >= 2 * lineHeight
        let primaryHeight = stackedPoints ? floor(row.height / 2) : row.height
        let reservedPoints = inlinePoints ? pointsSlot + gap : 0
        let full = fullScoreWidth * scoreScale + clockWidth + gap + reservedPoints <= row.width
        let score = scoreText("\(snapshot.saved)", "\(percent)", full: full)
        let scoreWidth = full ? fullScoreWidth : compactScoreWidth
        let scoreSlot = min(row.width, scoreWidth * scoreScale)
        let scoreFrame = CGRect(x: row.maxX - scoreSlot, y: row.minY, width: scoreSlot, height: primaryHeight)
        var fields = [StatusField(id: "score", text: score, frame: scoreFrame,
                                  palette: .green, bitmapOnly: bitmap, scale: scoreScale, face: scoreFace)]
        if let points, inlinePoints || stackedPoints {
            let frame = stackedPoints
                ? CGRect(x: row.minX, y: row.minY + primaryHeight, width: row.width, height: row.height - primaryHeight)
                : CGRect(x: scoreFrame.minX - reservedPoints, y: row.minY, width: pointsSlot, height: primaryHeight)
            let compactDigits = bitmap || (stackedPoints && pointsSlot > frame.width)
            fields.append(StatusField(id: "points", text: AttemptScoreText.hud(String(points)), frame: frame,
                                      palette: .blue, bitmapOnly: compactDigits, scale: scale, face: .small))
        }
        let available = max(0, scoreFrame.minX - reservedPoints - gap - row.minX)
        guard available >= clockWidth else { return fields }
        var selected: [(id: String, text: String, slot: CGFloat)] = []
        var used: CGFloat = 0
        for (id, text, slot) in candidates {
            let needed = slot * scale + (selected.isEmpty ? 0 : gap)
            if used + needed <= available { selected.append((id, text, slot * scale)); used += needed }
        }
        // Stable groups read left to right, with the clock nearest the rescue score.
        selected = selected.filter { $0.id != "time" } + selected.filter { $0.id == "time" }
        let spacing = selected.count > 1 ? (available - selected.reduce(0) { $0 + $1.slot }) / CGFloat(selected.count - 1) : 0
        var x = selected.count == 1 ? row.minX + available - clockWidth : row.minX
        for candidate in selected {
            let slot = CGRect(x: floor(x), y: row.minY, width: candidate.slot, height: primaryHeight)
            if !candidate.text.isEmpty {
                fields.append(StatusField(id: candidate.id, text: candidate.text, frame: slot,
                    palette: .blue, bitmapOnly: bitmap, scale: scale, face: .small))
            }
            x += candidate.slot + spacing
        }
        return fields
    }

    private func drawStatus(in frame: CGRect, context: CGContext) {
        let fields = Self.statusFields(in: frame, snapshot: snapshot, details: statusDetails,
            engineIdentifier: statusDetails?.engineIdentifier ?? (layout.panel?.style == .lemmings3 ? "lemmings3" : "classic"),
            paused: paused, speed: speed, typography: typography, enlargesText: layout.television,
            showsAttemptScore: !readOnly)
        for field in fields {
            if monochrome {
                GamePixelTypography.draw(field.text, in: field.frame, context: context, typography: nil,
                    maximumScale: field.scale, alignment: .left, monochrome: true)
            } else if field.bitmapOnly {
                GamePixelTypography.draw(field.text, in: field.frame, context: context, typography: nil,
                    palette: field.palette, maximumScale: field.scale, alignment: .left, bitmapOnly: true)
            } else if field.scale > 1, let typography {
                let scale = Int(field.scale)
                let height = typography.height(of: field.text, face: field.face, scale: scale)
                let row = CGRect(x: field.frame.minX, y: floor(field.frame.midY - height / 2), width: field.frame.width, height: height)
                typography.menuLine(field.text, in: row, context: context, face: field.face, scale: scale,
                    alignment: .left, palette: field.palette.menu)
            } else { drawStatusLabel(field.text, in: field.frame, palette: field.palette, face: field.face, context: context) }
            if field.id == "score", snapshot.didWin {
                context.setFillColor(monochrome ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: 0.45, green: 1, blue: 0.10, alpha: 1))
                context.fill(CGRect(x: field.frame.minX, y: field.frame.maxY - 2, width: field.frame.width, height: 2))
            }
        }
    }

    private func drawStatusLabel(_ text: String, in row: CGRect, palette: GamePixelTypography.Palette, face: GameMenuTypography.Face, context: CGContext) {
        guard text.contains("💀"), let typography, let font = typography.font(.small), !font.covers("💀") else {
            GamePixelTypography.draw(text, in: row, context: context, typography: typography,
                palette: palette, maximumScale: 1, alignment: .left, face: face)
            return
        }
        var x = row.minX
        let parts = text.components(separatedBy: "💀")
        for (index, part) in parts.enumerated() {
            let partWidth = typography.width(of: GameMenuTypography.menuText(part), face: .small, scale: 1)
            GamePixelTypography.draw(part, in: CGRect(x: x, y: row.minY, width: partWidth, height: row.height),
                context: context, typography: typography, palette: palette, maximumScale: 1, alignment: .left)
            x += partWidth
            if index < parts.count - 1 {
                GamePixelTypography.draw("💀", in: CGRect(x: x, y: row.minY, width: CGFloat(font.cellWidth), height: row.height),
                    context: context, typography: nil, palette: palette, maximumScale: 2, bitmapOnly: true)
                x += CGFloat(font.cellWidth)
            }
        }
    }

    public static func televisionStatusLines(snapshot: MobileGameSnapshot, details: StatusDetails?,
                                            engineIdentifier: String, paused: Bool, speed: Double,
                                            showsAttemptScore: Bool = true) -> [String] {
        let percent = snapshot.saved * 100 / max(1, snapshot.total)
        let time = snapshot.remainingSeconds.map { String(format: "%d:%02d", max(0, $0) / 60, max(0, $0) % 60) } ?? "--:--"
        var counts = [L10n.text("OUT \(snapshot.released)/\(snapshot.total)"),
                      L10n.text("HOME \(snapshot.saved)/\(snapshot.required)") + " (\(percent)%)"]
        if showsAttemptScore, let score = snapshot.attemptScore { counts.append(AttemptScoreText.total(score)) }
        if engineIdentifier == "lemmings3" { counts.append(L10n.text("LEFT \(max(0, snapshot.total - snapshot.released))")) }
        counts.append(L10n.text("TIME \(time)"))
        var state: [String] = []
        if let details { state += [L10n.text("LOST \(details.lost)"), details.deathCounter] }
        if let rate = snapshot.releaseRate { state.append(L10n.text("RATE \(rate)")) }
        state.append(L10n.text("SPEED \(speedLabel(speed))"))
        if snapshot.isComplete { state.append(snapshot.didWin ? L10n.text("COMPLETE") : L10n.text("FAILED")) }
        else if paused { state.append(L10n.text("PAUSED")) }
        if snapshot.isEndingRun { state.append(L10n.text("NUKING")) }
        return [counts.joined(separator: "   "), state.joined(separator: "   ")]
    }

    private static func speedLabel(_ speed: Double) -> String {
        speedValue(speed) + "X"
    }

    private static func speedValue(_ speed: Double) -> String {
        speed.rounded() == speed ? "\(Int(speed))" : String(format: "%.1f", speed)
    }

    private static func cgRect(_ rect: MobileRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private static let pixelDigit = (0...9).map(String.init).max { GamePixelTypography.width(of: $0) < GamePixelTypography.width(of: $1) } ?? "8"
    private static var glyphCache: [String: (image: CGImage, size: CGSize)] = [:]

    private static func glyphImage(_ glyph: PanelGlyphArt, fitting box: CGSize, transparentRock: Bool = false) -> (image: CGImage, size: CGSize)? {
        let steps = glyph.scale(fitting: box)
        guard steps >= 1 else { return nil }
        let key = "\(GameArtworkResources.revision)-\(GameArtworkSkin.usesLixInterface)-\(glyph.rawValue)-\(steps)-\(transparentRock)"
        if let hit = glyphCache[key] { return hit }
        guard let image = glyph.cgImage(scale: steps, transparentRock: transparentRock) else { return nil }
        let size = CGSize(width: CGFloat(image.width) / (glyph.isOriginalTile ? 2 : 1), height: CGFloat(image.height))
        glyphCache[key] = (image, size)
        return (image, size)
    }

}

private extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
