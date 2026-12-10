import CoreGraphics
import Foundation
import NxlvKit

/// Distinct gameplay faces, based on the Macintosh panel rather than the quiet menu texture.
public enum GamePlayButtonArt {
    public enum Face: Hashable, Sendable {
        case skill(Int), rateDown, rateUp, rate, pause, endRun, speed
        case rewind, stepBackward, stepForward, hints

        var seed: UInt64 {
            switch self {
            case .rateDown: 1
            case .rateUp: 2
            case .skill(let index): UInt64(max(0, index)) &+ 0x1_0000
            case .pause: 128
            case .endRun: 129
            case .rate: 130
            case .speed: 131
            case .rewind: 132
            case .stepBackward: 133
            case .stepForward: 134
            case .hints: 135
            }
        }
    }

    private struct Raster: @unchecked Sendable { let image: CGImage }
    private static let cache = GameAssetCache<Raster>(capacity: 96)
    // These are the original Macintosh panel rock colours, darkest first.
    private static let palette: [UInt32] = [0x442222, 0x662222, 0x884444, 0xaa4444, 0xcc6666]
    static let seam = CGColor(srgbRed: 0.40, green: 0, blue: 0.067, alpha: 1)
    static let bevelLight = CGColor(srgbRed: 0.80, green: 0.40, blue: 0.40, alpha: 1)
    private static let bevelShade = CGColor(srgbRed: 0.40, green: 0.133, blue: 0.133, alpha: 1)
    private static let facetSpacing = 11

    private struct Facet {
        let x: Int, y: Int, tone: Int, angle: Int
    }

    private static func sample(_ x: Int, _ y: Int, seed: UInt64) -> Int {
        Int(mix(seed ^ (UInt64(truncatingIfNeeded: x) &* 0xbf58476d1ce4e5b9)
            ^ (UInt64(truncatingIfNeeded: y) &* 0x94d049bb133111eb)) >> 56)
    }

    private static func facetShade(x: Int, y: Int, facets: [Facet], columns: Int, spacing: Int) -> Int {
        let start = y / spacing * columns + x / spacing
        var nearest = start, next = start
        var distance = Int.max, nextDistance = Int.max
        for row in 0..<3 {
            for column in 0..<3 {
                let index = start + row * columns + column
                let facet = facets[index]
                let dx = x - facet.x, dy = y - facet.y
                let candidate = dx * dx + dy * dy
                if candidate < distance {
                    next = nearest
                    nextDistance = distance
                    nearest = index
                    distance = candidate
                } else if candidate < nextDistance {
                    next = index
                    nextDistance = candidate
                }
            }
        }
        let facet = facets[nearest], neighbour = facets[next]
        let dx = x - facet.x, dy = y - facet.y
        let plane = facet.angle < 2 ? dx - dy : 2 * dx + dy
        let shade = 4 * (facet.tone - 128) + (plane > 0 ? 180 : -180)
        // Darken one side of occasional joins to leave broken fissures.
        if facet.tone < neighbour.tone, (facet.angle ^ neighbour.angle) == 1,
           nextDistance - distance <= 14 {
            return shade - 360
        }
        return shade
    }

    private static func rockTone(x: Int, y: Int, seed: UInt64, shade: Int) -> Int {
        func grain(_ x: Int, _ y: Int) -> Int { sample(x, y, seed: seed) }
        // Fine down-right runs cross the surfaces of the facets.
        let detail = 6 * grain(x, y) + 3 * grain(x + 1, y) + 2 * grain(x + 1, y + 1)
            + grain(x + 2, y + 2) + 2 * grain(x + 3, y + 3) + grain(x + 4, y + 4)
        return 1672 + (detail - 1912) * 2 / 3 + shade
    }

    private static func rockColour(_ tone: Int) -> UInt32 {
        switch tone {
        case ..<971: return palette[0]
        case ..<1265: return palette[1]
        case ..<1756: return palette[2]
        case ..<2299: return palette[3]
        default: return palette[4]
        }
    }

    private static func makeFacets(columns: Int, rows: Int, columnOffset: Int = 0, rowOffset: Int = 0,
                                   spacing: Int, seed: UInt64) -> [Facet] {
        (0..<rows).flatMap { row in
            (0..<columns).map { column in
                let x = UInt64(truncatingIfNeeded: column + columnOffset)
                let y = UInt64(truncatingIfNeeded: row + rowOffset)
                let bits = mix(seed ^ 0x243f6a8885a308d3 ^ (x &* 0xbf58476d1ce4e5b9) ^ (y &* 0x94d049bb133111eb))
                return Facet(x: (column - 1) * spacing + 1 + Int(bits & 255) % (spacing - 2),
                    y: (row - 1) * spacing + 1 + Int((bits >> 8) & 255) % (spacing - 2),
                    tone: Int((bits >> 16) & 255), angle: Int((bits >> 24) & 3))
            }
        }
    }

    /// Grain stays at its original scale when the control grows.
    public static func image(for face: Face, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, width <= 2048, height <= 2048 else { return nil }
        let key = "\(face.seed):\(width):\(height)"
        if let hit = cache.value(for: key) { return hit.image }
        let seed = mix(face.seed &* 0x9e3779b97f4a7c15)
        let columns = (width - 1) / facetSpacing + 3
        let rows = (height - 1) / facetSpacing + 3
        let facets = makeFacets(columns: columns, rows: rows, spacing: facetSpacing, seed: seed)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let shade = facetShade(x: x, y: y, facets: facets, columns: columns, spacing: facetSpacing)
                let colour = rockColour(rockTone(x: x, y: y, seed: seed, shade: shade))
                let p = (y * width + x) * 4
                rgba[p] = UInt8((colour >> 16) & 255)
                rgba[p + 1] = UInt8((colour >> 8) & 255)
                rgba[p + 2] = UInt8(colour & 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        cache.insert(Raster(image: image), for: key)
        return image
    }

    static func monochromeImage(x: Int, y: Int, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, width <= 4096, height <= 4096 else { return nil }
        let key = "1-bit:\(x):\(y):\(width):\(height)"
        if let hit = cache.value(for: key) { return hit.image }

        // Sample one surface in HUD coordinates, including across control joins.
        let spacing = 23
        let seed: UInt64 = 0x19f354b1d415ec87
        let ditherSeed: UInt64 = 0x4c2bac783e119325
        let columnOffset = Int(floor(Double(x) / Double(spacing)))
        let rowOffset = Int(floor(Double(y) / Double(spacing)))
        let localX = x - columnOffset * spacing
        let localY = y - rowOffset * spacing
        let columns = (localX + width - 1) / spacing + 3
        let rows = (localY + height - 1) / spacing + 3
        let facets = makeFacets(columns: columns, rows: rows, columnOffset: columnOffset,
            rowOffset: rowOffset, spacing: spacing, seed: seed)

        let stride = (width + 7) / 8
        var pixels = [UInt8](repeating: 0, count: stride * height)
        for row in 0..<height {
            for column in 0..<width {
                let shade = facetShade(x: localX + column, y: localY + row, facets: facets, columns: columns, spacing: spacing)
                let tone = rockTone(x: x + column, y: y + row, seed: seed, shade: shade * 2)
                let coverage = min(112, max(2, (tone - 1200) / 20))
                if sample(x + column, y + row, seed: ditherSeed) < coverage {
                    pixels[row * stride + column / 8] |= UInt8(0x80) >> (column % 8)
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 1, bitsPerPixel: 1,
                bytesPerRow: stride, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        cache.insert(Raster(image: image), for: key)
        return image
    }

    /// Paint inside the existing socket before its selection marker and glyphs.
    public static func draw(in context: CGContext, frame: CGRect, selected: Bool,
                            pixel: CGFloat, face: Face, shape: GameControlShape = .square) {
        context.saveGState()
        defer { context.restoreGState() }
        context.saveGState()
        drawBevel(in: context, pixel: pixel, selected: selected) { shape.path(in: frame, inset: $0) }
        drawFace(in: context, frame: frame, selected: selected, pixel: pixel, face: face)
        context.restoreGState()
        if selected {
            context.addPath(shape.path(in: frame, inset: pixel))
            context.clip()
            GameControlGroupArt.drawSelectionGlow(along: shape.path(in: frame, inset: 2.5 * pixel), pixel: pixel, context: context)
        }
    }

    /// Light falls across inset copies of the same control contour.
    static func drawBevel(in context: CGContext, pixel: CGFloat, selected: Bool, path: (CGFloat) -> CGPath) {
        context.setShouldAntialias(false)
        context.beginPath()
        context.setFillColor(seam)
        context.addPath(path(0))
        context.fillPath()

        let rim = path(pixel)
        context.setFillColor(bevelLight)
        context.addPath(rim)
        context.fillPath()
        context.saveGState()
        context.addPath(rim)
        context.clip()
        let direction = selected ? -2 * pixel : 2 * pixel
        var offset = CGAffineTransform(translationX: -direction, y: direction)
        if let shiftedRim = rim.copy(using: &offset) {
            context.setFillColor(bevelShade)
            context.addPath(shiftedRim)
            context.fillPath()
        }
        context.restoreGState()

        let well = path(4 * pixel)
        context.setFillColor(CGColor(srgbRed: 0.53, green: 0.267, blue: 0.267, alpha: 1))
        context.addPath(well)
        context.fillPath()
        context.addPath(well)
        context.clip()
    }

    /// Paint inside the existing socket before its selection marker and glyphs.
    public static func drawFace(in context: CGContext, frame: CGRect, selected: Bool,
                                pixel: CGFloat, face: Face) {
        let well = GameStoneArt.well(frame, pixel: pixel)
        guard well.width.isFinite, well.height.isFinite, well.width > 0, well.height > 0,
              well.width <= 2048, well.height <= 2048,
              let image = image(for: face, width: Int(ceil(well.width)), height: Int(ceil(well.height))) else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: well)
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        GameStoneArt.drawImage(image, in: CGRect(x: well.minX, y: well.minY,
            width: CGFloat(image.width), height: CGFloat(image.height)), context: context)
        if selected {
            context.setFillColor(CGColor(srgbRed: 0.18, green: 0.32, blue: 0.06, alpha: 0.22))
            context.fill(well)
        }
    }

    private static func mix(_ value: UInt64) -> UInt64 {
        var n = value
        n = (n ^ (n >> 30)) &* 0xbf58476d1ce4e5b9
        n = (n ^ (n >> 27)) &* 0x94d049bb133111eb
        return n ^ (n >> 31)
    }
}
