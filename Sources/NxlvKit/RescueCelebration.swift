import Foundation
#if canImport(CoreGraphics)
import CoreFoundation
import CoreGraphics
#endif

/// Rescue-target feedback shared by the three engines.
public enum RescueCelebration {
    public static func requiresAll(required: Int, total: Int) -> Bool {
        total > 0 && required >= total
    }

    public static func isSecured(saved: Int, required: Int, isComplete: Bool, didWin: Bool) -> Bool {
        if isComplete { return didWin }
        return required > 0 && saved >= required
    }

    #if canImport(CoreGraphics)
    public static func draw(in rect: CGRect, amount: CGFloat, context: CGContext, haze: Bool = false) {
        let amount = min(1, max(0, amount))
        guard amount > 0, rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: rect)
        context.setShouldAntialias(false)
        context.setBlendMode(.normal)
        // Live views composite the haze as layers. Keep raster draws to small captures.
        let pixels = haze ? context.convertToDeviceSpace(rect).size : .zero
        if haze, pixels.width * pixels.height <= 1_048_576 {
            context.interpolationQuality = .low
            context.saveGState()
            context.setAlpha(amount)
            for (image, frame) in hazeStrips(in: rect) { context.draw(image, in: frame) }
            context.restoreGState()
        }
        context.setStrokeColor(CGColor(srgbRed: 1, green: 0.73, blue: 0.22, alpha: amount * 0.1))
        context.setLineWidth(1)
        context.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
    }

    public static func hazeStrips(in rect: CGRect) -> [(image: CGImage, frame: CGRect)] {
        guard rect.width > 0, rect.height > 0, let edges = hazeEdges else { return [] }
        let depth = min(24, min(rect.width, rect.height) * 0.03)
        return [
            (edges.left, CGRect(x: rect.minX, y: rect.minY, width: depth, height: rect.height)),
            (edges.right, CGRect(x: rect.maxX - depth, y: rect.minY, width: depth, height: rect.height)),
            (edges.bottom, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: depth)),
            (edges.top, CGRect(x: rect.minX, y: rect.maxY - depth, width: rect.width, height: depth))
        ]
    }

    /// The same strips serve every viewport size and scene frame.
    private static let hazeEdges: (left: CGImage, right: CGImage, bottom: CGImage, top: CGImage)? = {
        let length = 32
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let colors = [0.18, 0.09, 0.025, 0].map {
            CGColor(srgbRed: 1, green: 0.73, blue: 0.22, alpha: $0)
        }
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: [0, 0.32, 0.7, 1])
        else { return nil }

        func image(width: Int, height: Int, start: CGPoint, end: CGPoint) -> CGImage? {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.drawLinearGradient(gradient, start: start, end: end, options: [])
            return context.makeImage()
        }

        let across = CGPoint(x: length, y: 0)
        let up = CGPoint(x: 0, y: length)
        guard let left = image(width: length, height: 1, start: .zero, end: across),
              let right = image(width: length, height: 1, start: across, end: .zero),
              let bottom = image(width: 1, height: length, start: .zero, end: up),
              let top = image(width: 1, height: length, start: up, end: .zero)
        else { return nil }
        return (left, right, bottom, top)
    }()
    #endif
}

/// Changes only on entry, reset or brief expiry, using the existing game clock.
@MainActor public final class RescueCelebrationTransition {
    private var active = false
    private var brief = false
    private var startedAt: TimeInterval = 0
    public private(set) var amount: CGFloat = 0
    public var onChange: ((CGFloat) -> Void)?
    public init() {}

    public func set(active: Bool, brief: Bool = false,
                    now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard active else {
            guard self.active || amount > 0 else { return }
            self.active = false
            updateAmount(0)
            return
        }
        if !self.active {
            self.active = true; self.brief = brief; startedAt = now
        }
        advance(at: now)
    }

    public func advance(at now: TimeInterval) {
        guard active else { return }
        let elapsed = max(0, now - startedAt)
        updateAmount(brief && elapsed >= 1.5 ? 0 : 1)
    }

    private func updateAmount(_ next: CGFloat) {
        guard amount != next else { return }
        amount = next; onChange?(amount)
    }
}
