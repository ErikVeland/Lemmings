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

    private static func rockColour(x: Int, y: Int, seed: UInt64) -> UInt32 {
        func grain(_ x: Int, _ y: Int) -> Int {
            Int(mix(seed ^ (UInt64(x) &* 0xbf58476d1ce4e5b9) ^ (UInt64(y) &* 0x94d049bb133111eb)) >> 56)
        }
        // Short down-right runs and the palette balance come from the exposed toolbar rock.
        let tone = 6 * grain(x, y) + 3 * grain(x + 1, y) + 2 * grain(x + 1, y + 1)
            + grain(x + 2, y + 2) + 2 * grain(x + 3, y + 3) + grain(x + 4, y + 4)
        switch tone {
        case ..<971: return palette[0]
        case ..<1265: return palette[1]
        case ..<1756: return palette[2]
        case ..<2299: return palette[3]
        default: return palette[4]
        }
    }

    /// Grain stays at its original scale when the control grows.
    public static func image(for face: Face, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, width <= 2048, height <= 2048 else { return nil }
        let key = "\(face.seed):\(width):\(height)"
        if let hit = cache.value(for: key) { return hit.image }
        let seed = mix(face.seed &* 0x9e3779b97f4a7c15)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let colour = rockColour(x: x, y: y, seed: seed)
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

    /// Paint inside the existing socket before its selection marker and glyphs.
    public static func draw(in context: CGContext, frame: CGRect, selected: Bool,
                            pixel: CGFloat, face: Face, shape: GameControlShape = .square) {
        context.saveGState()
        defer { context.restoreGState() }
        drawBevel(in: context, pixel: pixel, selected: selected) { shape.path(in: frame, inset: $0) }
        drawFace(in: context, frame: frame, selected: selected, pixel: pixel, face: face)
        GameStoneArt.drawAccent(in: context, frame: frame, selected: selected, pixel: pixel, lightFromRight: true)
    }

    /// Light falls across inset copies of the same control contour.
    static func drawBevel(in context: CGContext, pixel: CGFloat, selected: Bool, path: (CGFloat) -> CGPath) {
        context.setShouldAntialias(false)
        context.beginPath()
        context.setFillColor(seam)
        context.addPath(path(0))
        context.fillPath()

        let rim = path(pixel)
        context.setFillColor(bevelShade)
        context.addPath(rim)
        context.fillPath()
        context.saveGState()
        context.addPath(rim)
        context.clip()
        let direction = selected ? -2 * pixel : 2 * pixel
        var offset = CGAffineTransform(translationX: -direction, y: direction)
        if let shiftedRim = rim.copy(using: &offset) {
            context.setFillColor(bevelLight)
            context.addPath(rim)
            context.addPath(shiftedRim)
            context.fillPath(using: .evenOdd)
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
