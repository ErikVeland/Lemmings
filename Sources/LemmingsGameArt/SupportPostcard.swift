import CoreGraphics
import Foundation

public struct SupportPostcard {
    private final class ImageCache: @unchecked Sendable {
        let images = NSCache<NSDate, CGImage>()
        init() { images.countLimit = 4 }
    }

    private static let cache = ImageCache()
    public let month: Date
    private let seed: UInt64

    public init(date: Date = .now) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = calendar.dateComponents([.year, .month], from: date)
        month = calendar.date(from: components) ?? date
        seed = UInt64(truncatingIfNeeded: (components.year ?? 0) * 12 + (components.month ?? 1))
    }

    public var title: String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = TimeZone(secondsFromGMT: 0)!
        formatter.setLocalizedDateFormatFromTemplate("MMMMy")
        return formatter.string(from: month)
    }

    public func image() -> CGImage? {
        let key = month as NSDate
        if let image = Self.cache.images.object(forKey: key) { return image }
        let width = 112, height = 64
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var state = seed
        func next(_ upperBound: Int) -> Int {
            state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
            return Int((state >> 32) % UInt64(upperBound))
        }
        func fill(_ colour: CGColor, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            context.setFillColor(colour)
            context.fill(CGRect(x: x, y: y, width: w, height: h))
        }
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
        }
        let tint = CGFloat(next(22)) / 100
        let paper = rgb(0.91, 0.83, 0.63)
        let dark = rgb(0.11, 0.19, 0.24)
        let star = rgb(0.98, 0.81, 0.49)
        let water = rgb(0.15, 0.35 + tint, 0.52)
        fill(paper, 0, 0, width, height)
        context.clip(to: CGRect(x: 3, y: 3, width: width - 6, height: height - 6))
        fill(rgb(0.16 + tint, 0.22, 0.35 + tint), 0, 0, width, height)
        fill(rgb(0.28 + tint, 0.31, 0.43), 3, 25, width - 6, 15)
        for _ in 0..<18 {
            fill(star, 5 + next(101), 40 + next(19), 1, 1)
        }
        let moonX = 14 + next(78), moonY = 44 + next(5)
        fill(star, moonX + 3, moonY, 8, 12)
        fill(star, moonX + 1, moonY + 2, 12, 8)
        fill(star, moonX, moonY + 4, 14, 4)

        let ridge = 18 + next(15), phase = next(17)
        for x in 3..<(width - 3) {
            let y = 20 + abs((x + phase) % 27 - 13) / 2 + max(0, 8 - abs(x - ridge) / 3)
            fill(dark, x, 13, 1, y - 13)
        }
        fill(water, 0, 3, width, 16)
        for _ in 0..<14 {
            fill(rgb(0.35 + tint, 0.57, 0.62), 5 + next(95), 5 + next(13), 2 + next(7), 1)
        }
        let island = 14 + next(69)
        fill(dark, island, 12, 25, 5)
        fill(dark, island + 4, 17, 16, 3)
        fill(paper, island + 10, 20, 5, 11)
        fill(dark, island + 9, 30, 7, 2)
        fill(star, island + 11, 28, 3, 2)
        guard let image = context.makeImage() else { return nil }
        Self.cache.images.setObject(image, forKey: key)
        return image
    }
}
