import CoreGraphics
import LemmingsMobileCore

/// Independent display corners, including a foldable's tighter hinge-side corners.
public struct GameControlCornerRadii: Equatable {
    public let topLeft: CGFloat
    public let topRight: CGFloat
    public let bottomLeft: CGFloat
    public let bottomRight: CGFloat

    public init(topLeft: CGFloat, topRight: CGFloat, bottomLeft: CGFloat, bottomRight: CGFloat) {
        self.topLeft = max(0, topLeft)
        self.topRight = max(0, topRight)
        self.bottomLeft = max(0, bottomLeft)
        self.bottomRight = max(0, bottomRight)
    }

    public func inset(by amount: CGFloat) -> Self {
        Self(topLeft: topLeft - amount, topRight: topRight - amount,
             bottomLeft: bottomLeft - amount, bottomRight: bottomRight - amount)
    }
}

/// One pixel outline, rounded ends and a single divider per joined control.
public enum GameControlGroupArt {
    private static let selectionGlow = CGColor(srgbRed: 0.22, green: 0.95, blue: 0.40, alpha: 1)

    static func drawSelectionGlow(along path: CGPath, pixel: CGFloat = 1, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setBlendMode(.plusLighter)
        context.setShouldAntialias(true)
        for (width, opacity) in [(8.0, 0.055), (5.0, 0.10), (3.0, 0.145), (1.0, 0.24)] {
            guard let colour = selectionGlow.copy(alpha: opacity) else { continue }
            context.setStrokeColor(colour)
            context.setLineWidth(width * pixel)
            context.setLineJoin(.round)
            context.addPath(path)
            context.strokePath()
        }
    }

    public static func path(in frame: CGRect, inset: CGFloat = 0,
                            bottomLeft: Bool = false, bottomRight: Bool = false,
                            screenEdges: Bool = false, topLeft: Bool = false, topRight: Bool = false, screenRadius: CGFloat? = nil, cornerRadii: GameControlCornerRadii? = nil) -> CGPath {
        let box = frame.insetBy(dx: inset, dy: inset)
        guard box.width > 0, box.height > 0 else { return CGMutablePath() }
        if screenEdges {
            let fallback = screenRadius ?? min(frame.width, frame.height) / 2
            let corners = cornerRadii ?? GameControlCornerRadii(topLeft: fallback, topRight: fallback,
                bottomLeft: fallback, bottomRight: fallback)
            let topL = topLeft ? max(0, corners.topLeft - inset) : 0
            let topR = topRight ? max(0, corners.topRight - inset) : 0
            let bottomL = bottomLeft ? max(0, corners.bottomLeft - inset) : 0
            let bottomR = bottomRight ? max(0, corners.bottomRight - inset) : 0
            let factor = min(1, box.width / max(1, topL + topR), box.width / max(1, bottomL + bottomR),
                             box.height / max(1, topL + bottomL), box.height / max(1, topR + bottomR))
            let tl = topL * factor, tr = topR * factor
            let bl = bottomL * factor, br = bottomR * factor
            let curve: CGFloat = 0.5522847498
            let path = CGMutablePath()
            path.move(to: CGPoint(x: box.minX + tl, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX - tr, y: box.minY))
            path.addCurve(to: CGPoint(x: box.maxX, y: box.minY + tr),
                          control1: CGPoint(x: box.maxX - tr * (1 - curve), y: box.minY),
                          control2: CGPoint(x: box.maxX, y: box.minY + tr * (1 - curve)))
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - br))
            path.addCurve(to: CGPoint(x: box.maxX - br, y: box.maxY),
                          control1: CGPoint(x: box.maxX, y: box.maxY - br * (1 - curve)),
                          control2: CGPoint(x: box.maxX - br * (1 - curve), y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX + bl, y: box.maxY))
            path.addCurve(to: CGPoint(x: box.minX, y: box.maxY - bl),
                          control1: CGPoint(x: box.minX + bl * (1 - curve), y: box.maxY),
                          control2: CGPoint(x: box.minX, y: box.maxY - bl * (1 - curve)))
            path.addLine(to: CGPoint(x: box.minX, y: box.minY + tl))
            path.addCurve(to: CGPoint(x: box.minX + tl, y: box.minY),
                          control1: CGPoint(x: box.minX, y: box.minY + tl * (1 - curve)),
                          control2: CGPoint(x: box.minX + tl * (1 - curve), y: box.minY))
            path.closeSubpath()
            return path
        }
        let radius = max(0, min(frame.width, frame.height) / 2 - inset)
        guard bottomLeft || bottomRight else {
            return CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        let bottomY = min(box.height - 1, radius * 1.8)
        let leftBottom = bottomLeft ? bottomY : radius
        let rightBottom = bottomRight ? bottomY : radius
        let leftTop = min(radius, box.height - leftBottom)
        let rightTop = min(radius, box.height - rightBottom)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.minX + radius, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX - radius, y: box.minY))
        path.addQuadCurve(to: CGPoint(x: box.maxX, y: box.minY + rightTop),
                          control: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - rightBottom))
        path.addQuadCurve(to: CGPoint(x: box.maxX - radius, y: box.maxY),
                          control: CGPoint(x: box.maxX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.minX + radius, y: box.maxY))
        path.addQuadCurve(to: CGPoint(x: box.minX, y: box.maxY - leftBottom),
                          control: CGPoint(x: box.minX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.minX, y: box.minY + leftTop))
        path.addQuadCurve(to: CGPoint(x: box.minX + radius, y: box.minY),
                          control: CGPoint(x: box.minX, y: box.minY))
        path.closeSubpath()
        return path
    }

    public static func draw(in context: CGContext, frame: CGRect, group: CGRect,
                            selected: Bool, face: GamePlayButtonArt.Face? = nil,
                            monochrome: Bool = false, ditheredRock: Bool = false, continuous: Bool = false, highlighted: Bool = false,
                            bottomLeft: Bool = false, bottomRight: Bool = false,
                            screenEdges: Bool = false, topLeft: Bool = false, topRight: Bool = false, screenRadius: CGFloat? = nil, cornerRadii: GameControlCornerRadii? = nil) {
        let pixel = GameHUDControlGroup.border
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.clip(to: frame)
        func contour(_ inset: CGFloat) -> CGPath {
            path(in: group, inset: inset, bottomLeft: bottomLeft, bottomRight: bottomRight,
                screenEdges: screenEdges, topLeft: topLeft, topRight: topRight, screenRadius: screenRadius, cornerRadii: cornerRadii)
        }
        let divider = monochrome ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: 0.56, green: 0.59, blue: 0.49, alpha: 1)
        let macStone = !monochrome && face != nil
        let joinedLeft = frame.minX > group.minX + 0.01
        let joinedRight = frame.maxX < group.maxX - 0.01
        let joinedTop = frame.minY > group.minY + 0.01
        let joinedBottom = frame.maxY < group.maxY - 0.01
        context.saveGState()
        if !monochrome, let face {
            GamePlayButtonArt.drawBevel(in: context, pixel: pixel, selected: selected, path: contour)
            if selected && (joinedLeft || joinedRight || joinedTop || joinedBottom) {
                // Keep the shared contour at the outer edges and add a bevel at each join.
                let depth = 4 * pixel
                let left = frame.minX - (joinedLeft ? 0 : depth)
                let top = frame.minY - (joinedTop ? 0 : depth)
                let right = frame.maxX + (joinedRight ? pixel : depth)
                let bottom = frame.maxY + (joinedBottom ? pixel : depth)
                let cell = CGRect(x: left, y: top, width: right - left, height: bottom - top)
                GamePlayButtonArt.drawBevel(in: context, pixel: pixel, selected: true) {
                    GameControlShape.square.path(in: cell, inset: $0)
                }
            }
            let texture = continuous ? group : frame
            GamePlayButtonArt.drawFace(in: context, frame: texture.insetBy(dx: -3, dy: -3),
                selected: selected, pixel: pixel, face: face)
        } else {
            context.setFillColor(divider)
            context.addPath(contour(0))
            context.fillPath()
            context.addPath(contour(pixel))
            context.clip()
            context.setFillColor(monochrome ? CGColor(gray: 0, alpha: 1)
                : CGColor(srgbRed: 0.09, green: 0.12, blue: 0.07, alpha: 1))
            context.fill(group)
            if monochrome && ditheredRock {
                let inverted = if case .skill? = face { selected } else { false }
                GameStoneArt.drawMonochromeRock(in: frame, inverted: inverted, context: context)
            }
        }
        if selected && monochrome {
            let rim = frame.insetBy(dx: pixel, dy: pixel)
            let weight = if case .skill? = face, !ditheredRock, screenEdges { 2 * pixel } else { pixel }
            context.setFillColor(divider)
            context.fill([
                CGRect(x: rim.minX, y: rim.minY, width: weight, height: rim.height),
                CGRect(x: rim.minX, y: rim.maxY - weight, width: rim.width, height: weight)
            ])
        }
        if !continuous && !(macStone && selected) {
            let seam = macStone ? GamePlayButtonArt.seam : divider
            context.setFillColor(seam)
            if joinedLeft {
                context.fill(CGRect(x: frame.minX, y: group.minY, width: pixel, height: group.height))
            }
            if macStone && joinedRight {
                context.setFillColor(GamePlayButtonArt.bevelLight)
                context.fill(CGRect(x: frame.maxX - pixel, y: group.minY, width: pixel, height: group.height))
                context.setFillColor(seam)
            }
            if joinedTop {
                context.fill(CGRect(x: group.minX, y: frame.minY, width: group.width, height: pixel))
                if macStone {
                    context.setFillColor(GamePlayButtonArt.bevelLight)
                    context.fill(CGRect(x: group.minX, y: frame.minY + pixel, width: group.width, height: pixel))
                }
            }
        }
        context.restoreGState()
        guard (selected || highlighted) && !monochrome else { return }
        let glow = CGMutablePath()
        let inset = 2.5 * pixel
        glow.addPath(contour(inset))
        for x in [joinedLeft ? frame.minX + inset : nil, joinedRight ? frame.maxX - inset : nil].compactMap({ $0 }) {
            glow.move(to: CGPoint(x: x, y: frame.minY + inset))
            glow.addLine(to: CGPoint(x: x, y: frame.maxY - inset))
        }
        for y in [joinedTop ? frame.minY + inset : nil, joinedBottom ? frame.maxY - inset : nil].compactMap({ $0 }) {
            glow.move(to: CGPoint(x: frame.minX + inset, y: y))
            glow.addLine(to: CGPoint(x: frame.maxX - inset, y: y))
        }
        context.addPath(contour(pixel))
        context.clip()
        drawSelectionGlow(along: glow, pixel: pixel, context: context)
    }
}

/// Shared count contrast and sprite feedback for selected skill controls.
public enum GameSkillSelectionArt {
    public static func drawSprite(_ image: CGImage, in frame: CGRect, selected: Bool,
                                  hardShadow: Bool = false, halo: Bool = false, context: CGContext) {
        guard !frame.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.interpolationQuality = .none
        if halo { GameStoneArt.drawTextOutline(image, in: frame, halo: true, context: context) }
        if selected { GameStoneArt.drawSkillPhosphor(image, in: frame, context: context) }
        if hardShadow {
            drawWithHardShadow(image, in: frame, context: context)
        } else {
            GameStoneArt.drawImage(image, in: frame, context: context)
        }
        if selected {
            context.setBlendMode(.plusLighter)
            context.setAlpha(0.45)
            GameStoneArt.drawImage(image, in: frame, context: context)
        }
    }

    private static func drawWithHardShadow(_ image: CGImage, in frame: CGRect, context: CGContext) {
        let pixel = context.convertToUserSpace(CGSize(width: 1, height: 1))
        let dx = abs(pixel.width), dy = abs(pixel.height)
        let field = frame.insetBy(dx: -dx, dy: -dy)
        context.beginTransparencyLayer(in: field, auxiliaryInfo: nil)
        // Offset the silhouette by one device pixel in each direction without blur.
        for y in [-dy, 0, dy] {
            for x in [-dx, 0, dx] {
                GameStoneArt.drawImage(image, in: frame.offsetBy(dx: x, dy: y), context: context)
            }
        }
        context.setBlendMode(.sourceIn)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(field)
        context.setBlendMode(.normal)
        GameStoneArt.drawImage(image, in: frame, context: context)
        context.endTransparencyLayer()
    }
}
/// Geometry shared by the AppKit HUD and the spatial attachment.
public struct GameDesktopHUDLayout {
    public static let inset: CGFloat = 8
    public static let statusHeight: CGFloat = 48
    private static let inlineTransportWidth: CGFloat = 544
    public let panel: CGRect
    public let minimap: CGRect
    public let tiers: CGRect
    public let skills: [CGRect]
    public let timeline: CGRect
    public let timelineGroup: CGRect?
    public let endRun: CGRect
    public let rateDown: CGRect
    public let rateValue: CGRect
    public let rateUp: CGRect
    public let speed: CGRect
    public let pause: CGRect

    public static func height(width: CGFloat, skills: Int) -> CGFloat {
        let grid = metrics(width: width, skills: skills)
        return 60 + CGFloat(grid.rows) * 104 + (grid.inline ? 0 : 64) + statusHeight
    }

    private static func metrics(width: CGFloat, skills: Int) -> (available: CGFloat, inline: Bool, rows: Int, columns: Int) {
        let available = max(1, width - inset * 2)
        let inline = (1...8).contains(skills) && available - inlineTransportWidth >= CGFloat(skills) * 58
        let columns = inline ? skills : max(1, Int(available / 64))
        return (available, inline, inline ? 1 : max(1, (skills + columns - 1) / columns), columns)
    }

    public init(width: CGFloat, originX: CGFloat = 0, skillCount: Int, sizingSkillCount: Int? = nil,
                tierWidth: CGFloat, timelineCount: Int = 4) {
        let metrics = Self.metrics(width: width, skills: sizingSkillCount ?? skillCount)
        let available = metrics.available
        let left = originX + Self.inset
        let timelineInRow = available >= 504
        let cellWidth: CGFloat = 44
        let timelineWidth = CGFloat(timelineCount) * cellWidth
        let transportGap: CGFloat = 8
        let tierWidth = width >= 700 ? tierWidth : 0
        let mapWidth = max(0, available - (tierWidth > 0 ? tierWidth + 8 : 0)
                            - (timelineInRow ? 0 : timelineWidth + transportGap))
        panel = CGRect(x: left, y: 0, width: available,
                       height: Self.height(width: width, skills: sizingSkillCount ?? skillCount) - Self.statusHeight)
        minimap = CGRect(x: left, y: 4, width: mapWidth, height: 44)
        tiers = tierWidth > 0 ? CGRect(x: left + mapWidth + 8, y: 4, width: tierWidth, height: 44) : .zero
        let bank = metrics.inline ? available - Self.inlineTransportWidth : available
        skills = (0..<skillCount).map { index in
            let row = index / metrics.columns, column = index % metrics.columns
            let rowCount = min(metrics.columns, skillCount - row * metrics.columns)
            let cell = bank / CGFloat(max(1, rowCount))
            let x = floor(left + CGFloat(column) * cell)
            let right = column == rowCount - 1 ? left + bank : floor(left + CGFloat(column + 1) * cell)
            return CGRect(x: x, y: 60 + CGFloat(row) * 104, width: right - x, height: 104)
        }
        let transportY: CGFloat = metrics.inline ? 60 : 60 + CGFloat(metrics.rows) * 104
        let transportHeight: CGFloat = metrics.inline ? 104 : 64
        let nukeWidth: CGFloat = metrics.inline ? 104 : 64
        let nominalRateWidth: CGFloat = 32, nominalSpeedWidth: CGFloat = 92
        let contentWidth = nominalRateWidth * 3 + nominalSpeedWidth + cellWidth + (timelineInRow ? timelineWidth : 0)
        let factor = min(1, max(0, (available - nukeWidth - 24 - transportGap) / contentWidth))
        let pauseWidth = floor(cellWidth * factor)
        pause = CGRect(x: left + available - pauseWidth, y: transportY, width: pauseWidth, height: transportHeight)
        timeline = timelineInRow
            ? CGRect(x: pause.minX - pauseWidth * CGFloat(timelineCount), y: transportY,
                     width: pauseWidth * CGFloat(timelineCount), height: transportHeight)
            : CGRect(x: max(left, left + available - timelineWidth), y: 4, width: min(available, timelineWidth), height: 44)
        timelineGroup = timelineInRow ? timeline.union(pause) : nil
        func before(_ edge: CGFloat, _ width: CGFloat) -> CGRect {
            CGRect(x: edge - width, y: transportY, width: width, height: transportHeight)
        }
        speed = before((timelineInRow ? timeline.minX : pause.minX) - transportGap, floor(nominalSpeedWidth * factor))
        let rateWidth = floor(nominalRateWidth * factor)
        rateUp = before(speed.minX, rateWidth)
        rateValue = before(rateUp.minX, rateWidth)
        rateDown = before(rateValue.minX, rateWidth)
        endRun = before(rateDown.minX - 12, nukeWidth)
    }

    public func timelineCell(_ index: Int, count: Int = 4) -> CGRect {
        let width = timeline.width / CGFloat(count)
        return CGRect(x: timeline.minX + CGFloat(index) * width, y: timeline.minY, width: width, height: timeline.height)
    }

    public static func skillArtworkFrame(_ frame: CGRect, wide: Bool, panelScale: CGFloat) -> CGRect {
        let top: CGFloat = wide ? 26 : 20
        let bottom: CGFloat = wide ? 26 : panelScale >= 2 ? 14 : 4
        return CGRect(x: frame.minX + 4, y: frame.minY + top, width: max(0, frame.width - 8),
                      height: max(1, frame.height - top - bottom))
    }

    public static func spriteFrame(size: CGSize, in box: CGRect, scale: CGFloat) -> CGRect {
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: floor(box.midX - width / 2), y: floor(box.midY - height / 2), width: width, height: height)
    }
}
