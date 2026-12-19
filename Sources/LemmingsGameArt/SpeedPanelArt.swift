import CoreGraphics
import NxlvKit

/// Geometry and arrows of the speed control that sits beside the skill sockets.
public enum SpeedPanelArt {
    public static func selectionPage(_ speed: GameplaySpeed) -> GameFrontEnd.Page {
        let rows = speed.selectableSteps.map { tier in
            GameFrontEnd.Action(String(Int(tier)), "\(Int(tier))×", selected: tier == speed.target)
        }
        return .init(title: L10n.text("Speed"), rows: rows, footer: [.init("back", L10n.text("Back"))])
    }

    /// -1 for the left arrow, 1 for the right arrow and 0 for the label between them.
    public static func part(at point: CGPoint, in rect: CGRect) -> Int? {
        guard rect.contains(point) else { return nil }
        if point.x < rect.minX + rect.width * 0.22 { return -1 }
        if point.x >= rect.maxX - rect.width * 0.22 { return 1 }
        return 0
    }

    /// The left arrow, label and right arrow boxes.
    public static func boxes(in rect: CGRect) -> [CGRect] {
        let side = rect.width * 0.22
        return [CGRect(x: rect.minX, y: rect.minY, width: side, height: rect.height),
                CGRect(x: rect.minX + side, y: rect.minY, width: rect.width - 2 * side, height: rect.height),
                CGRect(x: rect.maxX - side, y: rect.minY, width: side, height: rect.height)]
    }

    /// The pixel size of the stone bevel and the label inset for a given box height.
    public static func pixel(forHeight height: CGFloat) -> CGFloat { max(1, floor(height / 24)) }

    public static func drawMultiplier(_ label: String, in box: CGRect, interface: ClassicMacUserInterface? = nil,
                                      selected: Bool = false, monochrome: Bool = false, alpha: CGFloat = 1,
                                      context: CGContext) {
        if GameLemmingsTypography.draw(label, in: box, height: 16, interface: interface, face: .small,
            palette: monochrome ? .monochrome : selected ? .green : .blue, alpha: alpha, halo: !monochrome,
            context: context) { return }
        GamePixelTypography.draw(label, in: box, context: context, typography: nil,
            palette: selected ? .green : .blue, maximumScale: 2, alpha: alpha, bitmapOnly: true,
            color: monochrome ? CGColor(gray: 1, alpha: 1) : nil, halo: !monochrome)
    }

    public static func drawDesktopControls(_ label: String, in rect: CGRect, inset: CGFloat, arrows: Bool,
                                           interface: ClassicMacUserInterface?, monochrome: Bool = false,
                                           context: CGContext) {
        let boxes = boxes(in: rect)
        let area = (arrows ? boxes[1] : rect).insetBy(dx: inset, dy: inset)
        drawMultiplier(label, in: area, interface: interface, monochrome: monochrome, context: context)
        let height = max(0, min(15, area.height / 2 - 12))
        let top = min(area.midY + 20, area.maxY - height)
        let mark = CGRect(x: area.minX, y: top, width: area.width, height: height)
        drawForwardMark(centredIn: mark, in: context, monochrome: monochrome, halo: !monochrome)
        if arrows {
            drawArrow(in: context, box: boxes[0], pointsRight: false, monochrome: monochrome, fineGrid: true)
            drawArrow(in: context, box: boxes[2], pointsRight: true, monochrome: monochrome, fineGrid: true)
        }
    }

    public static func drawDesktopTier(_ tier: Double, in frame: CGRect, group: CGRect, selected: Bool, enabled: Bool,
                                       interface: ClassicMacUserInterface?, monochrome: Bool = false, context: CGContext) {
        let selected = enabled && selected
        GameControlGroupArt.draw(in: context, frame: frame, group: group, selected: selected,
                                 face: .speed, monochrome: monochrome)
        drawMultiplier("\(Int(tier))×", in: frame.insetBy(dx: 3, dy: 5), interface: interface,
                       selected: selected, monochrome: monochrome, alpha: enabled ? 1 : 0.4, context: context)
        if selected {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: frame.midX - 8, y: frame.maxY - 5, width: 16, height: 2))
        }
    }

    /// Leave space above the multiplier for the forward transport mark on tall sockets.
    public static func multiplierBox(in box: CGRect, context: CGContext, monochrome: Bool = false) -> CGRect {
        guard box.height >= 28, box.width >= 18 else { return box }
        let pixel = max(1, floor(min(box.width / 20, box.height / 25)))
        let top = floor(box.minY + 2 * pixel)
        drawForwardMark(in: context, origin: CGPoint(x: floor(box.midX - 4 * pixel), y: top),
            pixel: pixel, monochrome: monochrome, halo: !monochrome)
        let labelY = top + 6 * pixel
        return CGRect(x: box.minX, y: labelY, width: box.width, height: box.maxY - labelY)
    }

    public static func drawForwardMark(belowCentreOf box: CGRect, in context: CGContext, monochrome: Bool = false) {
        let top = floor(box.midY) + 11
        let pixel = min(2, floor((box.maxY - top - 2) / 5))
        guard pixel >= 1, box.width >= 8 * pixel else { return }
        // The solid edges of the chevrons carry more weight than their points.
        let left = floor(box.midX - 3 * pixel)
        drawForwardMark(in: context, origin: CGPoint(x: left, y: top), pixel: pixel,
            monochrome: monochrome, halo: !monochrome)
    }

    public static func drawForwardMark(centredIn box: CGRect, in context: CGContext, monochrome: Bool = false, halo: Bool = false) {
        let pixel = floor(min(box.width / 7, box.height / 5))
        guard pixel >= 1 else { return }
        let origin = CGPoint(x: floor(box.midX - 3.5 * pixel), y: floor(box.midY - 2.5 * pixel))
        drawForwardMark(in: context, origin: origin, pixel: pixel, monochrome: monochrome, fineGrid: true, halo: halo)
    }

    private static func drawForwardMark(in context: CGContext, origin: CGPoint, pixel: CGFloat,
                                        monochrome: Bool = false, fineGrid: Bool = false, halo: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        if halo { context.setShadow(offset: .zero, blur: 2, color: CGColor(gray: 0, alpha: 0.95)) }
        context.setFillColor(monochrome ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: 0.8, green: 0.9, blue: 0.68, alpha: 1))
        let density = fineGrid ? 2 : 1
        let step = pixel / CGFloat(density)
        let rows = 5 * density
        context.beginPath()
        for row in 0..<rows {
            let width = CGFloat(density + min(row, rows - 1 - row)) * step
            for offset in [CGFloat(0), 4 * pixel] {
                context.addRect(CGRect(x: origin.x + offset, y: origin.y + CGFloat(row) * step, width: width, height: step))
            }
        }
        context.fillPath()
    }

    public static func drawArrow(in context: CGContext, box: CGRect, pointsRight: Bool, monochrome: Bool = false,
                                 fineGrid: Bool = false) {
        let rows = fineGrid
            ? ["##....", ".##...", "..##..", "...##.", "....##", "....##", "...##.", "..##..", ".##...", "##...."]
            : ["#..", ".#.", "..#", ".#.", "#.."]
        let columns = rows[0].count
        let step = fineGrid ? (box.width >= 8 ? 1.0 : 0.5) : max(1, floor(min(box.width / 8, box.height / 12)))
        let grid: CGFloat = fineGrid ? 2 : 1
        let origin = CGPoint(x: floor((box.midX - CGFloat(columns) * step / 2) * grid) / grid,
                             y: floor((box.midY - CGFloat(rows.count) * step / 2) * grid) / grid)
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        if !monochrome { context.setShadow(offset: .zero, blur: 2, color: CGColor(gray: 0, alpha: 0.95)) }
        context.setFillColor(monochrome ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: 0.8007, green: 0.8956, blue: 0.6815, alpha: 1))
        context.beginPath()
        for (y, row) in rows.enumerated() {
            for (x, mark) in row.enumerated() where mark == "#" {
                let column = pointsRight ? x : columns - 1 - x
                context.addRect(CGRect(x: origin.x + CGFloat(column) * step, y: origin.y + CGFloat(y) * step,
                                    width: step, height: step))
            }
        }
        context.fillPath()
    }
}
