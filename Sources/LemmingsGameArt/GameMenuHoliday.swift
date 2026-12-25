import CoreGraphics
import Foundation

/// Local, recurring dates for quiet decorations. Never changes a game, song or setting.
public enum GameMenuHoliday: Sendable, Equatable {
    case christmas, newYear

    public static func current(at date: Date = Date(), timeZone: TimeZone = .current) -> Self? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day], from: date)
        if (parts.month == 12 && parts.day == 31) || (parts.month == 1 && parts.day == 1) { return .newYear }
        if parts.month == 12, let day = parts.day, (24...26).contains(day) { return .christmas }
        return nil
    }

    /// Keep the established December logo tradition on iPhone, iPad and Mac.
    /// New Year takes priority over it; TV and Vision only decorate on the holiday dates.
    static func logoFamily(at date: Date, timeZone: TimeZone = .current, decemberTradition: Bool) -> String? {
        let holiday = current(at: date, timeZone: timeZone)
        if holiday == .newYear { return "new-year" }
        guard holiday == .christmas || decemberTradition else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard parts.month == 12, let day = parts.day else { return nil }
        return day.isMultiple(of: 5) ? "holiday" : "xmas"
    }
}

/// Small, static original pixel decorations. The logo's original pixels and dimensions
/// stay intact: accents go behind the mark, so only transparent margins reveal them.
enum GameHolidayArt {
    static func decorate(_ original: CGImage, holiday: GameMenuHoliday) -> CGImage? {
        guard let context = CGContext(data: nil, width: original.width, height: original.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let width = CGFloat(original.width), height = CGFloat(original.height)
        context.interpolationQuality = .none
        context.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.setBlendMode(.destinationOver)
        let pixel = max(1, floor(height / 90))
        let anchors: [(CGFloat, CGFloat, CGFloat)] = [
            (0.06, 0.82, 1), (0.17, 0.92, 0.65), (0.65, 0.90, 0.65),
            (0.87, 0.83, 1), (0.94, 0.63, 0.65), (0.06, 0.18, 0.65)
        ]
        for (x, y, scale) in anchors {
            drawAccent(holiday, at: CGPoint(x: floor(width * x), y: floor(height * y)),
                       pixel: max(1, floor(pixel * scale)), in: context)
        }
        return context.makeImage()
    }

    /// A festive corner of the existing clock sky. No animation, sound or hit targets.
    static func drawSky(_ holiday: GameMenuHoliday, usable: CGRect, in context: CGContext) {
        guard usable.width >= 32, usable.height >= 32 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: usable)
        drawAccent(holiday, at: CGPoint(x: ceil(usable.minX) + 8, y: ceil(usable.minY) + 8), pixel: 1, in: context)
        drawAccent(holiday, at: CGPoint(x: floor(usable.maxX) - 9, y: ceil(usable.minY) + 8), pixel: 1, in: context)
    }

    private static func drawAccent(_ holiday: GameMenuHoliday, at centre: CGPoint,
                                   pixel: CGFloat, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        let white = CGColor(red: 0.96, green: 0.98, blue: 1, alpha: 1)
        let gold = CGColor(red: 0.98, green: 0.72, blue: 0.22, alpha: 1)
        let ice = CGColor(red: 0.48, green: 0.77, blue: 0.92, alpha: 1)
        func dot(_ dx: Int, _ dy: Int, _ colour: CGColor) {
            context.setFillColor(colour)
            context.fill(CGRect(x: centre.x + CGFloat(dx) * pixel, y: centre.y + CGFloat(dy) * pixel,
                                width: pixel, height: pixel))
        }
        dot(0, 0, white)
        for (x, y) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
            if holiday == .christmas {
                for length in 1...3 { dot(x * length, y * length, ice) }
                dot(3 * x - y, 3 * y + x, white)
                dot(3 * x + y, 3 * y - x, white)
            } else {
                dot(2 * x, 2 * y, gold)
                dot(3 * x, 3 * y, white)
                dot(4 * x, 4 * y, gold)
            }
        }
        for (x, y) in [(1, 1), (1, -1), (-1, 1), (-1, -1)] {
            dot(x, y, holiday == .christmas ? ice : white)
            dot(3 * x, 3 * y, holiday == .christmas ? white : gold)
        }
    }
}
