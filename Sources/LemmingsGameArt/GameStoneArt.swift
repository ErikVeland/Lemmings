import CoreGraphics
import Foundation
import LemmingsAppCore
import NxlvKit

/// Rounded contours follow Duo's display while retaining crisp bitmap edges.
/// Shape affects drawing only. Input and accessibility retain the full rectangle.
public enum GameControlShape: Sendable {
    case square, rounded

    public func path(in frame: CGRect, inset: CGFloat = 0) -> CGPath {
        let box = frame.insetBy(dx: inset, dy: inset)
        guard box.width > 0, box.height > 0 else { return CGMutablePath() }
        let radius = self == .rounded ? max(0, min(20, min(frame.width, frame.height) / 4) - inset) : 0
        return CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    public func fill(_ frame: CGRect, inset: CGFloat = 0, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.addPath(path(in: frame, inset: inset))
        context.fillPath()
    }

    public func stroke(_ frame: CGRect, inset: CGFloat = 0, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.addPath(path(in: frame, inset: inset))
        context.strokePath()
    }
}

/// The stone socket every game control shares, drawn the same way on every platform.
///
/// Colours are sRGB equivalents of the Mac app's calibrated values, so both look alike.
///
/// Rectangles use a top-left origin, so a context must already be flipped to that
/// orientation. AppKit views that return `isFlipped` and UIKit views both are.
public enum GameStoneArt {
    /// Double a bitmap silhouette while keeping its diagonal edges connected.
    public static func doubleSilhouette(_ pixels: [Bool], width: Int, height: Int) -> [Bool] {
        var result = [Bool](repeating: false, count: width * height * 4)
        func at(_ x: Int, _ y: Int) -> Bool { pixels[min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))] }
        for y in 0..<height { for x in 0..<width {
            let top = at(x, y - 1), left = at(x - 1, y), centre = at(x, y), right = at(x + 1, y), bottom = at(x, y + 1)
            let edge = top != bottom && left != right
            let index = y * 2 * width * 2 + x * 2
            result[index] = edge && left == top ? left : centre
            result[index + 1] = edge && top == right ? right : centre
            result[index + width * 2] = edge && left == bottom ? left : centre
            result[index + width * 2 + 1] = edge && bottom == right ? right : centre
        } }
        return result
    }

    private struct TextOutline: @unchecked Sendable {
        let source: CGImage
        let image: CGImage
        var bytes: Int { image.bytesPerRow * image.height }
    }
    private final class TextOutlineCache: @unchecked Sendable {
        private let lock = NSLock()
        private let limit = 8 * 1024 * 1024
        private var bytes = 0
        private var entries: [String: TextOutline] = [:]
        private var order: [String] = []

        func value(for key: String) -> TextOutline? {
            lock.lock(); defer { lock.unlock() }
            return entries[key]
        }

        func insert(_ value: TextOutline, for key: String) {
            lock.lock(); defer { lock.unlock() }
            guard value.bytes <= limit, entries[key] == nil else { return }
            while bytes + value.bytes > limit, !order.isEmpty {
                if let removed = entries.removeValue(forKey: order.removeFirst()) { bytes -= removed.bytes }
            }
            entries[key] = value; order.append(key); bytes += value.bytes
        }
    }
    private static let textOutlines = TextOutlineCache()

    private enum Outline {
        case text, halo, phosphor, monochrome

        var opacity: [UInt8] {
            switch self {
            case .text: [0, 204]
            case .halo: [0, 215, 88]
            case .phosphor: [0, 0, 0, 172, 94, 42, 14]
            case .monochrome: [0, 255]
            }
        }
    }

    /// Draw outside the bitmap. Gameplay halos add a faint outer pixel.
    public static func drawTextOutline(_ image: CGImage, in rect: CGRect, halo: Bool = false, monochrome: Bool = false, context: CGContext) {
        drawOutline(image, in: rect, style: monochrome ? .monochrome : halo ? .halo : .text, context: context)
    }

    static func drawSkillPhosphor(_ image: CGImage, in rect: CGRect, context: CGContext) {
        drawOutline(image, in: rect, style: .phosphor, context: context)
    }

    private static func drawOutline(_ image: CGImage, in rect: CGRect, style: Outline, context: CGContext) {
        let device = context.convertToDeviceSpace(CGSize(width: 1, height: 1))
        let sx = max(1, abs(device.width)), sy = max(1, abs(device.height))
        let width = max(1, Int((rect.width * sx).rounded()))
        let height = max(1, Int((rect.height * sy).rounded()))
        guard width <= 4096, height <= 4096, width * height <= 262_144 else { return }
        let falloff = style.opacity
        let radius = falloff.count - 1
        let key = "\(ObjectIdentifier(image)):\(width):\(height):\(style)"
        let cached = textOutlines.value(for: key)
        let outline: CGImage
        if let cached { outline = cached.image }
        else {
            let w = width + 2 * radius, h = height + 2 * radius
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            let success = pixels.withUnsafeMutableBytes { bytes -> Bool in
                guard let bitmap = CGContext(data: bytes.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                bitmap.interpolationQuality = .none
                bitmap.draw(image, in: CGRect(x: radius, y: radius, width: width, height: height))
                return true
            }
            guard success else { return }
            let alpha = stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
            var border = [UInt8](repeating: 0, count: pixels.count)
            for y in 0..<h { for x in 0..<w where alpha[y * w + x] == 0 {
                var nearest = radius + 1
                for dy in -radius...radius { for dx in -radius...radius {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < w, ny >= 0, ny < h, alpha[ny * w + nx] > 0 else { continue }
                    nearest = min(nearest, max(abs(dx), abs(dy)))
                } }
                guard nearest <= radius else { continue }
                let opacity = falloff[nearest]
                let offset = (y * w + x) * 4
                if style == .phosphor {
                    border[offset] = opacity / 5
                    border[offset + 1] = opacity
                    border[offset + 2] = opacity / 7
                }
                border[offset + 3] = opacity
            } }
            guard let provider = CGDataProvider(data: Data(border) as CFData),
                  let made = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                    bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
            outline = made
            textOutlines.insert(TextOutline(source: image, image: made), for: key)
        }
        context.saveGState()
        context.setBlendMode(style == .phosphor ? .plusLighter : style == .text ? .overlay : .normal)
        context.interpolationQuality = .none
        drawImage(outline, in: rect.insetBy(dx: -CGFloat(radius) / sx, dy: -CGFloat(radius) / sy), context: context)
        context.restoreGState()
    }
    private struct RockFrame: Decodable {
        let width: Int, height: Int
        let file: String
    }
    private struct RockManifest: Decodable {
        let names: [String: String]
        let banks: [String: [RockFrame?]]
    }

    /// The Macintosh background rock also supplies the original 1-bit button texture.
    /// Cache its colour pixels with restrained opacity, using the existing artwork bank.
    private struct Rock: @unchecked Sendable { let image: CGImage? }
    private static let rocks = GameAssetCache<Rock>(capacity: 2)
    private static var rock: CGImage? {
        let key = GameResources.revision
        if let cached = rocks.value(for: key) { return cached.image }
        let image = loadRock()
        rocks.insert(Rock(image: image), for: key)
        return image
    }
    private static func loadRock() -> CGImage? {
        guard let directory = GameResources.directory("MacArtwork/lemmings"),
              let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(RockManifest.self, from: data),
              let bank = manifest.names.first(where: { $0.value == "Charset2" })?.key,
              let frames = manifest.banks[bank], frames.indices.contains(95), let frame = frames[95],
              frame.width > 0, frame.height > 0, frame.width <= 4096, frame.height <= 4096,
              !frame.file.contains("/"), !frame.file.contains(".."),
              var pixels = try? Data(contentsOf: directory.appendingPathComponent(frame.file)),
              pixels.count == frame.width * frame.height * 4 else { return nil }
        // Keep the authored grain and palette. Opacity blends it into the original socket colours
        // and still respects a caller's disabled alpha.
        for offset in stride(from: 3, to: pixels.count, by: 4) {
            pixels[offset] = UInt8(Double(pixels[offset]) * 0.35)
        }
        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8,
            bitsPerPixel: 32, bytesPerRow: frame.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Grain stays at one source pixel per logical pixel, independent of button size and bevel.
    /// Continue the original background tile across large wells without enlarging its pixels.
    public static func drawDetailedRock(in context: CGContext, frame: CGRect, pixel: CGFloat, selected: Bool = false) {
        let inner = well(frame, pixel: pixel)
        guard inner.width.isFinite, inner.height.isFinite, inner.minX.isFinite, inner.minY.isFinite,
              inner.width > 0, inner.height > 0 else { return }
        if GameArtworkSkin.usesLixInterface {
            GamePlayButtonArt.drawFace(in: context, frame: frame, selected: selected, pixel: pixel, face: .hints)
            return
        }
        guard let image = rock else { return }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: inner)
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        for y in 0..<Int(ceil(inner.height / height)) {
            for x in 0..<Int(ceil(inner.width / width)) {
                drawImage(image, in: CGRect(x: inner.minX + CGFloat(x) * width,
                    y: inner.minY + CGFloat(y) * height, width: width, height: height), context: context)
            }
        }
    }

    private static let light = CGColor(srgbRed: 0.7084, green: 0.7154, blue: 0.6550, alpha: 1)
    private static let stone = CGColor(srgbRed: 0.4245, green: 0.4435, blue: 0.3937, alpha: 1)
    private static let shadow = CGColor(srgbRed: 0.1457, green: 0.1718, blue: 0.1325, alpha: 1)
    private static let wellIdle = CGColor(srgbRed: 0.0876, green: 0.1166, blue: 0.0728, alpha: 1)
    private static let wellSelected = CGColor(srgbRed: 0.2211, green: 0.3123, blue: 0.1319, alpha: 1)
    private static let selectedHighlight = CGColor(srgbRed: 0.78, green: 0.79, blue: 0.70, alpha: 1)
    private static let selectedShadow = CGColor(srgbRed: 0.24, green: 0.29, blue: 0.19, alpha: 1)

    /// The recessed area inside the bevel, where a glyph belongs.
    public static func well(_ frame: CGRect, pixel: CGFloat) -> CGRect {
        frame.insetBy(dx: 4 * pixel, dy: 4 * pixel)
    }

    /// Bevel, rim and well. A caller may paint artwork into the well before `drawAccent`.
    public static func drawSocket(in context: CGContext, frame: CGRect, selected: Bool, pixel: CGFloat, monochrome: Bool = false, shape: GameControlShape = .square) {
        let light = monochrome ? CGColor(gray: 1, alpha: 1) : Self.light
        let stone = monochrome ? CGColor(gray: 1, alpha: 1) : Self.stone
        let shadow = monochrome ? CGColor(gray: 0, alpha: 1) : Self.shadow
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        if shape == .rounded {
            let upper = selected ? shadow : light
            let lower = selected ? light : shadow
            context.setFillColor(lower)
            shape.fill(frame, inset: pixel, in: context)
            context.saveGState()
            context.move(to: CGPoint(x: frame.minX, y: frame.maxY))
            context.addLine(to: CGPoint(x: frame.minX, y: frame.minY))
            context.addLine(to: CGPoint(x: frame.maxX, y: frame.minY))
            context.closePath()
            context.clip()
            context.setFillColor(upper)
            shape.fill(frame, inset: pixel, in: context)
            context.restoreGState()
            context.setFillColor(stone)
            shape.fill(frame, inset: 2 * pixel, in: context)
            context.setFillColor(shadow)
            shape.fill(frame, inset: 3 * pixel, in: context)
            context.setFillColor(monochrome ? CGColor(gray: 0, alpha: 1) : selected ? wellSelected : wellIdle)
            shape.fill(frame, inset: 4 * pixel, in: context)
            context.addPath(shape.path(in: frame, inset: 4 * pixel))
            context.clip()
            if !monochrome { drawDetailedRock(in: context, frame: frame, pixel: pixel, selected: selected) }
            return
        }
        func fill(_ rect: CGRect, _ color: CGColor) {
            context.setFillColor(color)
            context.fill(rect)
        }
        let rim = frame.insetBy(dx: pixel, dy: pixel)
        fill(rim, stone)
        // Top and left catch the light; the selected button sinks into its socket.
        let upper = selected ? shadow : light
        let lower = selected ? light : shadow
        for step in 0..<2 {
            let edge = rim.insetBy(dx: CGFloat(step) * pixel, dy: CGFloat(step) * pixel)
            fill(CGRect(x: edge.minX, y: edge.minY, width: edge.width, height: pixel), upper)
            fill(CGRect(x: edge.minX, y: edge.minY, width: pixel, height: edge.height), upper)
            fill(CGRect(x: edge.minX, y: edge.maxY - pixel, width: edge.width, height: pixel), lower)
            fill(CGRect(x: edge.maxX - pixel, y: edge.minY, width: pixel, height: edge.height), lower)
        }
        let inner = well(frame, pixel: pixel)
        fill(inner.insetBy(dx: -pixel, dy: -pixel), shadow)
        fill(CGRect(x: inner.minX, y: inner.maxY, width: inner.width, height: pixel), light)
        fill(CGRect(x: inner.maxX, y: inner.minY, width: pixel, height: inner.height), light)
        fill(inner, monochrome ? CGColor(gray: 0, alpha: 1) : selected ? wellSelected : wellIdle)
        if !monochrome { drawDetailedRock(in: context, frame: frame, pixel: pixel, selected: selected) }
    }

    /// Draws an original panel tile at the scale that fills the whole button, cropped to the
    /// well. The tile keeps its size, and its textured edge gives way to the stone bevel.
    /// A button wider than the tile repeats it side by side.
    public static func drawTile(in context: CGContext, image: CGImage, logicalSize: CGSize,
                                frame: CGRect, pixel: CGFloat) {
        let width = logicalSize.width
        guard width > 0 else { return }
        let copies = max(1, Int(ceil(well(frame, pixel: pixel).width / width)))
        let left = floor(frame.midX - CGFloat(copies) * width / 2)
        let top = floor(frame.midY - logicalSize.height / 2)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: well(frame, pixel: pixel))
        context.interpolationQuality = .none
        for copy in 0..<copies {
            drawImage(image, in: CGRect(x: left + CGFloat(copy) * width, y: top,
                                        width: width, height: logicalSize.height), context: context)
        }
    }

    /// Draws an image into a top-left-origin context without flipping it.
    public static func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        context.restoreGState()
    }

    static func drawMonochromeRock(in frame: CGRect, inverted: Bool, context: CGContext) {
        let visible = frame.intersection(context.boundingBoxOfClipPath)
        guard !visible.isEmpty, !visible.isInfinite else { return }
        let device = context.convertToDeviceSpace(CGSize(width: 1, height: 1))
        let scale = max(1, abs(device.width))
        let pixel = max(1, floor(scale / 2)) / scale
        let bounds = CGRect(x: visible.minX / pixel, y: visible.minY / pixel,
            width: visible.width / pixel, height: visible.height / pixel).integral
        guard let image = GamePlayButtonArt.monochromeImage(x: Int(bounds.minX), y: Int(bounds.minY),
            width: Int(bounds.width), height: Int(bounds.height)) else { return }
        let destination = CGRect(x: bounds.minX * pixel, y: bounds.minY * pixel,
            width: bounds.width * pixel, height: bounds.height * pixel)

        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame)
        context.interpolationQuality = .none
        if inverted {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(frame)
            context.setBlendMode(.difference)
        }
        drawImage(image, in: destination, context: context)
    }

    /// A small raised rim marks a selected socket without adding a bright colour patch.
    public static func drawAccent(in context: CGContext, frame: CGRect, selected: Bool, pixel: CGFloat,
                                  monochrome: Bool = false) {
        guard selected else { return }
        let inner = well(frame, pixel: pixel)
        guard inner.width > 2 * pixel, inner.height > 2 * pixel else { return }
        context.saveGState()
        context.setShouldAntialias(false)
        let highlight = monochrome ? CGColor(gray: 1, alpha: 1) : selectedHighlight
        let shadow = monochrome ? CGColor(gray: 0.45, alpha: 1) : selectedShadow
        let left = inner.minX + pixel, right = inner.maxX - 2 * pixel
        context.setFillColor(highlight)
        context.fill(CGRect(x: inner.minX + pixel, y: inner.minY + pixel, width: inner.width - 2 * pixel, height: pixel))
        context.fill(CGRect(x: left, y: inner.minY + pixel, width: pixel, height: inner.height - 2 * pixel))
        context.setFillColor(shadow)
        context.fill(CGRect(x: inner.minX + pixel, y: inner.maxY - 2 * pixel, width: inner.width - 2 * pixel, height: pixel))
        context.fill(CGRect(x: right, y: inner.minY + pixel, width: pixel, height: inner.height - 2 * pixel))
        context.restoreGState()
    }

    public static func draw(in context: CGContext, frame: CGRect, selected: Bool, pixel: CGFloat,
                            shape: GameControlShape = .square, focused: Bool = false, television: Bool = false,
                            reduceFlashes: Bool = false) {
        drawSocket(in: context, frame: frame, selected: selected, pixel: pixel, shape: shape)
        drawAccent(in: context, frame: frame, selected: selected, pixel: pixel)
        if television { drawTVDepth(in: context, frame: frame, pixel: pixel, shape: shape, raised: focused) }
        if focused {
            let front = television ? tvProjection(in: frame, pixel: pixel, raised: true)?.front ?? frame : frame
            drawFocus(in: context, frame: front, pixel: pixel, shape: shape, reduceFlashes: reduceFlashes)
        }
    }

    private static let tvSocketRecess = CGColor(srgbRed: 0.035, green: 0.052, blue: 0.047, alpha: 1)
    private static let tvRightWall = CGColor(srgbRed: 0.17, green: 0.21, blue: 0.19, alpha: 1)
    private static let tvBottomWall = CGColor(srgbRed: 0.078, green: 0.115, blue: 0.098, alpha: 1)
    private static let tvFrontLip = CGColor(srgbRed: 0.52, green: 0.62, blue: 0.55, alpha: 0.55)

    private static func tvProjection(in frame: CGRect, pixel: CGFloat, raised: Bool) -> (front: CGRect, steps: Int)? {
        guard pixel.isFinite, pixel > 0, frame.width.isFinite, frame.height.isFinite,
              frame.minX.isFinite, frame.minY.isFinite, min(frame.width, frame.height) >= 12 * pixel else { return nil }
        let steps = raised ? 4 : 2
        let base = frame.insetBy(dx: pixel, dy: pixel)
        let wall = CGFloat(steps) * pixel
        let front = CGRect(x: base.minX, y: base.minY, width: base.width - wall, height: base.height - wall)
        return (front, steps)
    }

    /// Project the stone's sidewalls into its socket. Leave the centre of the authored face visible.
    public static func drawTVDepth(in context: CGContext, frame: CGRect, pixel: CGFloat = 1,
                                   shape: GameControlShape = .square, raised: Bool = false) {
        guard let projection = tvProjection(in: frame, pixel: pixel, raised: raised) else { return }
        let front = projection.front
        let face = shape.path(in: front)
        let rear = front.offsetBy(dx: CGFloat(projection.steps) * pixel, dy: CGFloat(projection.steps) * pixel)
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.addPath(shape.path(in: frame, inset: pixel))
        context.clip()

        context.saveGState()
        context.addRect(frame)
        context.addPath(face)
        context.clip(using: .evenOdd)
        context.setFillColor(tvSocketRecess)
        context.fill(frame)

        // Sweep the front contour to the rear in whole pixels. The front masks the hidden walls.
        for step in 1...projection.steps {
            let offset = CGFloat(step) * pixel
            context.addPath(shape.path(in: front.offsetBy(dx: offset, dy: offset)))
        }
        context.clip()
        context.setFillColor(tvRightWall)
        context.fill(frame)
        context.setFillColor(tvBottomWall)
        context.move(to: CGPoint(x: frame.minX, y: front.maxY))
        context.addLine(to: CGPoint(x: front.maxX, y: front.maxY))
        context.addLine(to: CGPoint(x: rear.maxX, y: rear.maxY))
        context.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
        context.addLine(to: CGPoint(x: frame.minX, y: frame.maxY))
        context.closePath()
        context.fillPath()
        context.restoreGState()

        context.setStrokeColor(tvFrontLip)
        context.setLineWidth(pixel)
        shape.stroke(front, inset: pixel / 2, in: context)
    }

    public static let focusEdge = CGColor(srgbRed: 0.81, green: 1, blue: 0.86, alpha: 1)
    private static let focusPhosphor = CGColor(srgbRed: 0.23, green: 1, blue: 0.39, alpha: 1)
    private static let focusLight: [CGColor] = [
        CGColor(srgbRed: 0.94, green: 1, blue: 0.96, alpha: 0.18),
        CGColor(srgbRed: 0.94, green: 1, blue: 0.96, alpha: 0),
    ]

    public static func drawFocus(in context: CGContext, frame: CGRect, pixel: CGFloat,
                                 shape: GameControlShape = .square, reduceFlashes: Bool = false) {
        guard !frame.isEmpty, pixel > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(shape.path(in: frame, inset: pixel))
        context.clip()
        if reduceFlashes {
            context.setStrokeColor(focusEdge.copy(alpha: 0.55) ?? focusEdge)
            context.setLineWidth(pixel)
            shape.stroke(frame, inset: 2 * pixel, in: context)
            return
        }
        context.setBlendMode(.plusLighter)
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: focusLight as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: frame.midX, y: frame.minY + pixel),
                end: CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.42), options: [])
        }
        context.setLineWidth(pixel)
        for (inset, alpha) in [(6.0, 0.07), (5.0, 0.15), (4.0, 0.28), (3.0, 0.47)] {
            context.setStrokeColor(focusPhosphor.copy(alpha: alpha) ?? focusPhosphor)
            shape.stroke(frame, inset: inset * pixel, in: context)
        }
        context.setBlendMode(.normal)
        context.setStrokeColor(focusEdge)
        context.setLineWidth(pixel)
        shape.stroke(frame, inset: 2 * pixel, in: context)
    }

    /// Light follows a point in the unit square. The relief stays inside the original stone.
    public static func drawTactileFocus(in context: CGContext, frame: CGRect, lightPosition: CGPoint,
                                        reduceFlashes: Bool = false, contour: CGPath? = nil) {
        guard frame.width > 8, frame.height > 8 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame)
        if let contour {
            context.addPath(contour)
            context.clip()
        }
        drawTVDepth(in: context, frame: frame, raised: true)
        context.setLineWidth(1)
        context.setStrokeColor(focusEdge.copy(alpha: reduceFlashes ? 0.55 : 0.78) ?? focusEdge)
        context.stroke(frame.insetBy(dx: 1.5, dy: 1.5))
        if let contour {
            context.setLineWidth(2)
            context.addPath(contour)
            context.strokePath()
            context.setLineWidth(1)
        }
        guard !reduceFlashes else { return }

        context.setFillColor(CGColor(gray: 0, alpha: 0.38))
        context.fill(CGRect(x: frame.minX + 2, y: frame.maxY - 5, width: frame.width - 4, height: 3))
        context.setStrokeColor(focusPhosphor.copy(alpha: 0.25) ?? focusPhosphor)
        context.stroke(frame.insetBy(dx: 2.5, dy: 2.5))

        let x = min(1, max(0, lightPosition.x))
        let y = min(1, max(0, lightPosition.y))
        let centre = CGPoint(x: frame.minX + frame.width * (0.15 + 0.7 * x),
                             y: frame.minY + frame.height * (0.08 + 0.17 * y))
        let radius = min(frame.width * 0.43, frame.height * 0.64)
        let light = [focusEdge.copy(alpha: 0.48) ?? focusEdge,
                     focusPhosphor.copy(alpha: 0.16) ?? focusPhosphor,
                     focusPhosphor.copy(alpha: 0) ?? focusPhosphor]
        let top = CGRect(x: frame.minX + 2, y: frame.minY + 2, width: frame.width - 4, height: frame.height * 0.4 - 2)
        context.clip(to: top)
        if let reflection = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                       colors: light as CFArray, locations: [0, 0.46, 1]) {
            context.drawRadialGradient(reflection, startCenter: centre, startRadius: 0,
                                       endCenter: centre, endRadius: radius, options: [])
        }
    }

    public static func drawProgress(_ fraction: Double, in context: CGContext, frame: CGRect,
                                    pixel: CGFloat, shape: GameControlShape = .square) {
        let inner = well(frame, pixel: pixel)
        let width = floor(inner.width * min(1, fraction) / pixel) * pixel
        guard width > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.addPath(shape.path(in: frame, inset: 4 * pixel))
        context.clip()
        context.setFillColor(CGColor(srgbRed: 0.24, green: 0.37, blue: 0.16, alpha: 0.78))
        context.fill(CGRect(x: inner.minX, y: inner.minY, width: width, height: inner.height))
    }
}
