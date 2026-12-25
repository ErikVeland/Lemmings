import CoreGraphics
import Foundation
import LemmingsAppCore
import ImageIO
import NxlvKit

/// Places the Ultimate badge across the original logo's upper-left L.
public enum GameMenuLogo {
    public static var usesRestoredArtwork: Bool {
        GameResources.hasRestoredOriginalAssets && GameArtworkResources.interface?.logo != nil
    }

    public static var productImage: CGImage? { usesRestoredArtwork ? nil : bundledProductImage }

    private static let bundledProductImage: CGImage? = {
        guard Bundle.main.object(forInfoDictionaryKey: "UltimateLemmixStore") as? Bool == true,
              let url = Bundle.main.resourceURL?.appendingPathComponent("MenuArtwork/ultimate-lemmix.png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }()

    public struct Mark {
        public let image: CGImage
        public let originalWidth: CGFloat
    }

    static func decemberFamily(at date: Date, timeZone: TimeZone = .current) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard parts.month == 12, let day = parts.day else { return nil }
        // Keep the Top Shelf mix stable across redraws and devices.
        return day.isMultiple(of: 5) ? "holiday" : "xmas"
    }

    private final class SeasonalCache: @unchecked Sendable {
        private let lock = NSLock()
        private var key = ""
        private var value: Mark?

        func mark(family: String, allowsChristmasFallback: Bool) -> Mark? {
            lock.lock()
            defer { lock.unlock() }
            let next = GameResources.revision + "/" + family + (allowsChristmasFallback ? "/christmas" : "")
            if key != next {
                key = next
                if family == "new-year" {
                    // New Year keeps the normal product logo, not the Christmas hat.
                    value = decoratedStandard(.newYear)
                } else if let productImage {
                    value = decoratedProduct.map { Mark(image: $0, originalWidth: logicalSize(of: productImage).width) }
                } else {
                    value = seasonalArtwork(family) ?? seasonalArtwork(family == "xmas" ? "holiday" : "xmas")
                        ?? (allowsChristmasFallback ? decoratedStandard(.christmas) : nil)
                }
            }
            return value
        }
    }
    private static let seasonal = SeasonalCache()

    static func seasonalArtwork(_ family: String) -> Mark? {
        guard let directory = GameResources.directory("MacArtwork/" + family),
              let artwork = try? ClassicMacArtwork(directory: directory),
              let logo = ClassicMacUserInterface(artwork: artwork)?.logo,
              let rendered = image(for: logo, layer: .combined, seasonal: true) else { return nil }
        return Mark(image: rendered, originalWidth: logicalSize(of: rendered).width)
    }

    public static func menuMark(at date: Date = Date()) -> Mark? {
        #if os(macOS) || os(iOS)
        let decemberTradition = true
        #else
        let decemberTradition = false
        #endif
        guard let family = GameMenuHoliday.logoFamily(at: date, decemberTradition: decemberTradition) else { return nil }
        return seasonal.mark(family: family, allowsChristmasFallback: GameMenuHoliday.current(at: date) == .christmas)
    }

    private static func decoratedStandard(_ holiday: GameMenuHoliday) -> Mark? {
        if let product = productImage {
            return GameHolidayArt.decorate(product, holiday: holiday).map {
                Mark(image: $0, originalWidth: logicalSize(of: product).width)
            }
        }
        guard let logo = GameArtworkResources.menuInterface?.logo,
              let rendered = image(for: logo),
              let decorated = GameHolidayArt.decorate(rendered, holiday: holiday) else { return nil }
        return Mark(image: decorated, originalWidth: CGFloat(logo.width))
    }

    private static let decoratedProduct = bundledProductImage.flatMap(winterMark)

    // Keep the Store wordmark independent of imported artwork.
    static func winterMark(_ original: CGImage) -> CGImage? {
        guard let context = CGContext(data: nil, width: original.width, height: original.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))
        context.translateBy(x: 0, y: CGFloat(original.height))
        context.scaleBy(x: CGFloat(original.width) / 2172, y: -CGFloat(original.height) / 724)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for (x, y, radius): (CGFloat, CGFloat, CGFloat) in [(911, 155, 48), (1254, 90, 33), (1997, 133, 49)] {
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.scaleBy(x: radius, y: radius)
            for _ in 0..<6 {
                context.move(to: .zero)
                context.addLine(to: CGPoint(x: 0, y: -1))
                context.move(to: CGPoint(x: -0.26, y: -0.77))
                context.addLine(to: CGPoint(x: 0, y: -0.52))
                context.addLine(to: CGPoint(x: 0.26, y: -0.77))
                context.rotate(by: .pi / 3)
            }
            context.setStrokeColor(red: 0.89, green: 0.98, blue: 1, alpha: 1)
            context.setLineWidth(0.15)
            context.strokePath()
            context.restoreGState()
        }
        context.move(to: CGPoint(x: 1516, y: 240))
        context.addCurve(to: CGPoint(x: 1744, y: 135), control1: CGPoint(x: 1556, y: 46), control2: CGPoint(x: 1664, y: 14))
        context.addQuadCurve(to: CGPoint(x: 1660, y: 116), control: CGPoint(x: 1694, y: 119))
        context.addLine(to: CGPoint(x: 1696, y: 194))
        context.closePath()
        context.setFillColor(red: 0.92, green: 0.06, blue: 0.09, alpha: 1)
        context.setStrokeColor(red: 0.31, green: 0.02, blue: 0.05, alpha: 1)
        context.setLineWidth(10)
        context.drawPath(using: .fillStroke)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.setStrokeColor(red: 0.45, green: 0.68, blue: 0.79, alpha: 1)
        context.setLineWidth(7)
        context.addEllipse(in: CGRect(x: 1711, y: 105, width: 64, height: 64))
        context.translateBy(x: 1605, y: 216)
        context.rotate(by: -0.25)
        context.addPath(CGPath(roundedRect: CGRect(x: -110, y: -23, width: 220, height: 52),
            cornerWidth: 24, cornerHeight: 24, transform: nil))
        context.drawPath(using: .fillStroke)
        return context.makeImage()
    }

    public static let resolutionScale: CGFloat = 2
    public enum Layer { case combined, lemmings, ultimate }

    public static func logicalSize(of image: CGImage) -> CGSize {
        CGSize(width: CGFloat(image.width) / resolutionScale, height: CGFloat(image.height) / resolutionScale)
    }

    /// Reserve enough height to fill the header width with the shipped 629 × 190 mark.
    public static func preferredHeight(width: CGFloat) -> CGFloat {
        ceil(width * 190 / 629)
    }

    /// Centres the original mark while allowing the badge to extend left.
    public static func frame(canvasSize: CGSize, originalWidth: CGFloat, in box: CGRect,
                             topAligned: Bool = false, wholeNumberScale: Bool = true) -> CGRect {
        let baseWidth = productImage == nil ? originalWidth : canvasSize.width
        let overhang = max(0, canvasSize.width - baseWidth)
        let fit = min(box.width / (canvasSize.width + overhang), box.height / canvasSize.height)
        let scale = wholeNumberScale && fit >= 1 ? floor(fit) : fit
        return CGRect(x: floor(box.midX - (overhang + baseWidth / 2) * scale),
            y: topAligned ? box.minY : floor(box.midY - canvasSize.height * scale / 2),
            width: canvasSize.width * scale, height: canvasSize.height * scale)
    }

    public static func image(for logo: ClassicMacArtwork.Frame, letteringURL: URL? = nil) -> CGImage? {
        image(for: logo, letteringURL: letteringURL, layer: .combined)
    }

    /// Export aligned transparent surfaces for platforms with layered app icons.
    public static func image(for logo: ClassicMacArtwork.Frame, letteringURL: URL? = nil,
                             layer: Layer, seasonal: Bool = false) -> CGImage? {
        guard let provider = CGDataProvider(data: logo.rgba as CFData),
              let original = CGImage(width: logo.width, height: logo.height,
                bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: logo.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let url = letteringURL ?? GameResources.file("MenuArtwork/ultimate.png")
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let lettering = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            guard layer != .ultimate else { return nil }
            guard let context = canvas(width: logo.width, height: logo.height) else { return nil }
            context.interpolationQuality = .none
            context.draw(original, in: CGRect(x: 0, y: 0, width: logo.width, height: logo.height))
            return context.makeImage()
        }
        let scale = CGFloat(logo.width) / 629
        let width = (242 * scale).rounded()
        let wordHeight = (width * CGFloat(lettering.height) / CGFloat(lettering.width)).rounded()
        let angle = 4 * CGFloat.pi / 180
        let anchor = CGPoint(x: ((seasonal ? -35 : 55) * scale).rounded(), y: CGFloat(logo.height) - (50 * scale).rounded())
        // The visual centre of “ima” crosses the L stalk, independent of badge size.
        let wordRect = CGRect(x: -width * 0.59, y: -wordHeight / 2, width: width, height: wordHeight)
        let badgeBounds = wordRect.applying(CGAffineTransform(rotationAngle: angle))
            .offsetBy(dx: anchor.x, dy: anchor.y)
        let leftPadding = Int(ceil(max(0, -badgeBounds.minX)))
        let topPadding = Int(ceil(max(0, badgeBounds.maxY - CGFloat(logo.height))))
        let canvasWidth = logo.width + leftPadding
        let height = logo.height + topPadding
        guard let context = canvas(width: canvasWidth, height: height)
        else { return nil }
        // Draw original pixels at their native size. Only the new lettering is sampled.
        context.interpolationQuality = .none
        if layer != .ultimate {
            context.draw(original, in: CGRect(x: leftPadding, y: 0, width: logo.width, height: logo.height))
        }
        context.interpolationQuality = .high
        context.translateBy(x: CGFloat(leftPadding) + anchor.x, y: anchor.y)
        context.rotate(by: angle)
        if layer != .lemmings { context.draw(lettering, in: wordRect) }
        return context.makeImage()
    }

    private static func canvas(width: Int, height: Int) -> CGContext? {
        let pixelsWide = width * Int(resolutionScale)
        let pixelsHigh = height * Int(resolutionScale)
        guard let context = CGContext(data: nil, width: pixelsWide, height: pixelsHigh,
            bitsPerComponent: 8, bytesPerRow: pixelsWide * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: resolutionScale, y: resolutionScale)
        return context
    }
}
