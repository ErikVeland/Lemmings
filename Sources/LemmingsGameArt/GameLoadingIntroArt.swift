import CoreGraphics
import Foundation
import NxlvKit

public enum GameLoadingIntroArt {
    public static let visualDelay: UInt64 = 1_500_000_000

    public static func frameElapsed(_ elapsed: TimeInterval, reduceMotion: Bool, reduceFlashes: Bool) -> TimeInterval {
        reduceMotion || reduceFlashes ? 0 : elapsed
    }

    public static func drawBackdrop(in frame: CGRect, elapsed: TimeInterval, context: CGContext) {
        draw(in: frame, title: "", message: "", elapsed: elapsed, context: context, fillsFrame: true)
    }

    public static func waitForPresentation(since startedAt: DispatchTime) async throws {
        let deadline = startedAt.uptimeNanoseconds + visualDelay
        let now = DispatchTime.now().uptimeNanoseconds
        if now < deadline { try await Task.sleep(nanoseconds: deadline - now) }
        try Task.checkCancellation()
    }

    private static func colour(_ rgb: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    private static let black = colour(0x070518)
    private static let sky = [0x0d0a27, 0x15103b, 0x21164e, 0x2f205e, 0x3c2b6e].map(colour)
    private static let stars = [0x494779, 0x7878af, 0xb9bde9].map(colour)
    private static let copper = [
        [0x242059, 0x393888, 0x535ccb, 0x8094ed, 0xaec9ff, 0x657cd9, 0x4648a1, 0x292462],
        [0x432149, 0x733263, 0xac4a82, 0xe377a4, 0xffacc4, 0xd76499, 0x913c79, 0x512152],
        [0x49304e, 0x754552, 0xa5655b, 0xda956a, 0xffcb90, 0xc38665, 0x915555, 0x56364d],
    ].map { $0.map(colour) }
    private static let floor = [0x211541, 0x372559, 0x52376d, 0x634376].map(colour)
    private static let bob = [0x231d53, 0x46468d, 0x686ec6, 0x9ea7f4, 0xdce5ff].map(colour)
    private static let statusInk = colour(0xc2d6ff)
    private static let statusWell = colour(0x100d29)
    private static let statusRim = colour(0x514587)
    private static let chrome = [0x577cc8, 0x8eb8f4, 0xcfebff, 0xf3faff,
                                 0x4e3c8d, 0x9363bc, 0xeb9ecb, 0xa05799].map(colour)
    private static let titles = GameAssetCache<CGImage>(capacity: 4)
    private static let captions = GameAssetCache<Caption>(capacity: 16)

    private struct Caption: Sendable {
        let image: CGImage
        let ink: CGRect
        let hasEllipsis: Bool
    }

    public static func draw(in frame: CGRect, title: String, message: String, elapsed: TimeInterval,
                            context: CGContext, reducesMotion: Bool = false, fillsFrame: Bool = false) {
        guard frame.width > 0, frame.height > 0 else { return }
        let time = reducesMotion ? 0 : max(0, elapsed)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame)
        context.setFillColor(black)
        context.fill(frame)

        let scale = fillsFrame ? frame.height / 200 : min(frame.width / 320, frame.height / 200)
        let origin = CGPoint(x: frame.midX - 160 * scale, y: frame.midY - 100 * scale)
        let left = floorToPixel((frame.minX - origin.x) / scale)
        let right = ceil((frame.maxX - origin.x) / scale)
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        context.setShouldAntialias(false)
        context.interpolationQuality = .none

        drawSky(left: left, right: right, time: time, fillsFrame: fillsFrame, context: context)
        drawCopperBars(left: left, right: right, time: time, context: context)
        drawFloor(left: left, right: right, time: time, fillsFrame: fillsFrame, context: context)

        // Keep the whole title and its orbit visible on narrow screens.
        if fillsFrame && !title.isEmpty && frame.width < 320 * scale {
            let fit = frame.width / (320 * scale)
            context.translateBy(x: 160, y: 81)
            context.scaleBy(x: fit, y: fit)
            context.translateBy(x: -160, y: -81)
        }
        let wordmark = CGRect(x: 12, y: 58 + (sin(time * 1.8) * 5).rounded(), width: 296, height: 46)
        drawBobs(time: time, inFront: false, context: context)
        if !title.isEmpty, let image = titleImage(title) {
            GameStoneArt.drawImage(image, in: wordmark, context: context)
        }
        drawBobs(time: time, inFront: true, context: context)
        if !message.isEmpty, let caption = captionImage(message) {
            let dots = reducesMotion ? 3 : 1 + Int((time / 0.4).truncatingRemainder(dividingBy: 3))
            drawCaption(caption, dots: dots, context: context)
        }
    }

    private static func drawSky(left: CGFloat, right: CGFloat, time: TimeInterval,
                                fillsFrame: Bool, context: CGContext) {
        for (index, band) in sky.enumerated() {
            let top = CGFloat(18 + index * 21)
            let start = index == 0 && fillsFrame ? 0 : top
            context.setFillColor(band)
            context.fill(CGRect(x: left, y: start, width: right - left, height: top + 21 - start))
        }
        let span = max(1, right - left)
        for (layer, ink) in stars.enumerated() {
            let speed = CGFloat(8 + 9 * layer)
            let drift = (time * speed).truncatingRemainder(dividingBy: span)
            context.setFillColor(ink)
            for index in 0..<18 {
                let x = left + (CGFloat(index * 79 + layer * 23) + drift).truncatingRemainder(dividingBy: span)
                let y = 9 + (index * 37 + layer * 13) % 103
                context.fill(CGRect(x: floorToPixel(x), y: CGFloat(y), width: layer == 2 ? 2 : 1, height: 1))
            }
        }
    }

    private static func drawCopperBars(left: CGFloat, right: CGFloat, time: TimeInterval, context: CGContext) {
        for (index, palette) in copper.enumerated() {
            let phase = time * 2.2 + CGFloat(index) * 1.15
            let y = (26 + 7 * CGFloat(index) + sin(phase) * 11).rounded()
            for (line, ink) in palette.enumerated() {
                context.setFillColor(ink)
                context.fill(CGRect(x: left, y: y + CGFloat(line), width: right - left, height: 1))
            }
        }
    }

    private static func drawFloor(left: CGFloat, right: CGFloat, time: TimeInterval,
                                  fillsFrame: Bool, context: CGContext) {
        let horizon: CGFloat = 122
        let bottom: CGFloat = fillsFrame ? 200 : 193
        context.setFillColor(floor[0])
        context.fill(CGRect(x: left, y: horizon, width: right - left, height: bottom - horizon))
        let travel = (time * 2.6).truncatingRemainder(dividingBy: 2)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: CGRect(x: left, y: horizon, width: right - left, height: bottom - horizon))
        for row in -8..<8 {
            let top = horizon + pow(1.5, CGFloat(row) + travel) * 4
            let next = horizon + pow(1.5, CGFloat(row + 1) + travel) * 4
            let visibleTop = top.rounded(), visibleBottom = min(bottom, next.rounded())
            guard visibleTop < visibleBottom else { continue }
            let rowInk = floor[min(3, 1 + Int((visibleTop - horizon) / 22))]
            for y in Int(visibleTop)..<Int(visibleBottom) {
                let cell = max(4, (CGFloat(y) - horizon) * 0.58)
                let stagger = row.isMultiple(of: 2) ? 0 : cell
                let start = 160 + stagger
                let first = Int(floorToPixel((left - start) / (2 * cell)))
                let last = Int(ceil((right - start) / (2 * cell)))
                context.beginPath()
                for column in first..<last {
                    let x = start + CGFloat(column) * 2 * cell
                    context.addRect(CGRect(x: x.rounded(), y: CGFloat(y),
                        width: (x + cell).rounded() - x.rounded(), height: 1))
                }
                context.setFillColor(rowInk)
                context.fillPath()
            }
        }
        context.setFillColor(copper[0][5])
        context.fill(CGRect(x: left, y: horizon, width: right - left, height: 1))
        context.setFillColor(copper[1][1])
        context.fill(CGRect(x: left, y: bottom, width: right - left, height: 1))
    }

    private static let bobRows = ["..111..", ".14221.", "1454321", "1443321", "1333221", ".12221.", "..111.."]
    private static let bobImage = bitmap(width: 7, height: 7).flatMap { context in
        for (y, row) in bobRows.enumerated() {
            for (x, pixel) in row.enumerated() {
                guard let index = pixel.wholeNumberValue else { continue }
                context.setFillColor(bob[index - 1])
                context.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return context.makeImage()
    }

    private static func drawBobs(time: TimeInterval, inFront: Bool, context: CGContext) {
        guard let bobImage else { return }
        for index in 0..<16 {
            let phase = time * 1.65 + CGFloat(index) * .pi / 8
            let depth = sin(phase)
            guard (depth >= 0) == inFront else { continue }
            let x = (160 + cos(phase) * 137).rounded()
            let y = (82 + depth * 29 + sin(phase * 2 + time) * 7).rounded()
            let size: CGFloat = depth > 0.4 ? 14 : 7
            GameStoneArt.drawImage(bobImage, in: CGRect(x: x - (size / 2).rounded(),
                y: y - (size / 2).rounded(), width: size, height: size), context: context)
        }
    }

    private static func titleImage(_ title: String) -> CGImage? {
        if let image = titles.value(for: title) { return image }
        guard let face = bitmap(width: 296, height: 46),
              let mark = bitmap(width: 296, height: 46) else { return nil }
        let box = CGRect(x: 4, y: 0, width: 280, height: 41)
        GamePixelTypography.draw(title, in: box, context: face, typography: nil, maximumScale: 5,
            face: .large, bitmapOnly: true, color: statusInk)
        let ink = inkBounds(of: face)
        face.setBlendMode(.sourceAtop)
        for (index, colour) in chrome.enumerated() {
            let top = ink.minY + (CGFloat(index) * ink.height / 8).rounded()
            let bottom = ink.minY + (CGFloat(index + 1) * ink.height / 8).rounded()
            face.setFillColor(colour)
            face.setAlpha(0.75)
            face.fill(CGRect(x: 0, y: top, width: 296, height: bottom - top))
        }
        for offset in [6, 4, 2] {
            GamePixelTypography.draw(title, in: box.offsetBy(dx: CGFloat(offset), dy: CGFloat(offset)),
                context: mark, typography: nil, maximumScale: 5, face: .large, bitmapOnly: true,
                color: offset == 4 ? copper[1][3] : copper[0][2])
        }
        guard let faceImage = face.makeImage() else { return nil }
        GameStoneArt.drawImage(faceImage, in: CGRect(x: 0, y: 0, width: 296, height: 46), context: mark)
        guard let image = mark.makeImage() else { return nil }
        titles.insert(image, for: title)
        return image
    }

    private static func captionImage(_ message: String) -> Caption? {
        if let cached = captions.value(for: message) { return cached }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = text.hasSuffix("…") ? 1 : text.hasSuffix("...") ? 3 : 0
        let body = text.dropLast(suffix).trimmingCharacters(in: .whitespaces)
        guard let context = bitmap(width: 248, height: 26) else { return nil }
        GamePixelTypography.draw(body, in: CGRect(x: 2, y: 0, width: 244, height: 26), context: context,
            typography: nil, maximumScale: 2, alignment: .left, bitmapOnly: true, color: statusInk)
        guard let image = context.makeImage() else { return nil }
        let caption = Caption(image: image, ink: inkBounds(of: context), hasEllipsis: suffix > 0)
        captions.insert(caption, for: message)
        return caption
    }

    private static func drawCaption(_ caption: Caption, dots: Int, context: CGContext) {
        let well = CGRect(x: 26, y: 156, width: 268, height: 26)
        context.setFillColor(statusWell)
        context.fill(well)
        context.setFillColor(statusRim)
        context.fill(CGRect(x: well.minX, y: well.minY, width: well.width, height: 1))
        context.fill(CGRect(x: well.minX, y: well.maxY - 1, width: well.width, height: 1))
        let suffixWidth: CGFloat = caption.hasEllipsis ? 18 : 0
        let left = floorToPixel(well.midX - (caption.ink.width + suffixWidth) / 2)
        GameStoneArt.drawImage(caption.image, in: CGRect(x: left - caption.ink.minX, y: well.minY,
            width: 248, height: 26), context: context)
        if caption.hasEllipsis {
            context.setFillColor(statusInk)
            for index in 0..<dots {
                context.fill(CGRect(x: left + caption.ink.width + 3 + CGFloat(index) * 6,
                    y: well.minY + 16, width: 3, height: 3))
            }
        }
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        guard let context = CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setShouldAntialias(false)
        context.interpolationQuality = .none
        return context
    }

    private static func inkBounds(of context: CGContext) -> CGRect {
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return .zero }
        var left = context.width, right = 0, top = context.height, bottom = 0
        for y in 0..<context.height {
            for x in 0..<context.width where data[y * context.bytesPerRow + x * 4 + 3] != 0 {
                left = min(left, x)
                right = max(right, x + 1)
                top = min(top, y)
                bottom = max(bottom, y + 1)
            }
        }
        guard right > left else { return .zero }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private static func floorToPixel(_ value: CGFloat) -> CGFloat { value.rounded(.down) }
}
