#if os(macOS)
import AppKit
import NxlvKit

enum MacNukeArtwork {
    private static let width = 32
    private static let height = 44
    private static let outline: UInt32 = 0x010101
    private static let fireTones: [UInt32: Int] = [0xff2222: 0, 0xcc5511: 1, 0xffff00: 2]

    static func image(from artwork: ClassicMacArtwork) -> NSImage? {
        guard let source = foreground(from: artwork) else { return nil }
        let pixels = doubledWithDither(source)
        let bytes = pixels.flatMap { colour in
            [UInt8(truncatingIfNeeded: colour >> 16), UInt8(truncatingIfNeeded: colour >> 8),
             UInt8(truncatingIfNeeded: colour), colour == 0 ? UInt8(0) : 255]
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width * 2, height: height * 2, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: width * 8, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
    }

    static func foreground(from artwork: ClassicMacArtwork) -> [UInt32]? {
        guard let bank = artwork.bank(named: "Charset2"), let sheet = artwork.frame(bank, 107),
              sheet.width == 640, sheet.height == 48 else { return nil }
        // The colour Macintosh toolbar's nuke starts at column 384.
        let source = (0..<height).map { y in
            (384..<(384 + width)).map { x -> UInt32 in
                let offset = (y * sheet.width + x) * 4
                return UInt32(sheet.rgba[offset]) << 16 | UInt32(sheet.rgba[offset + 1]) << 8
                    | UInt32(sheet.rgba[offset + 2])
            }
        }
        guard fireTones.keys.allSatisfy({ tone in source.contains { $0.contains(tone) } }) else { return nil }
        var result = [UInt32](repeating: 0, count: width * height)
        for y in 3...40 {
            let row = source[y]
            let ink = (3...30).filter { row[$0] == outline || fireTones[row[$0]] != nil }
            guard let first = ink.first, let last = ink.last else { continue }
            let columns: [Int]
            if y <= 24 || y >= 35 {
                // The crown and base retain the original shading inside their outlines.
                columns = Array(first...last)
            } else {
                // Keep the gaps between the stem and each side of the flare.
                let stem = ink.filter { (12...21).contains($0) }
                let stemFill = stem.first.map { Array(max(12, $0 - 1)...(stem.last ?? $0)) } ?? []
                columns = ink + stemFill
            }
            for x in columns { result[y * width + x] = row[x] }
        }
        return result
    }

    private static func doubledWithDither(_ source: [UInt32]) -> [UInt32] {
        let strideWidth = width * 2
        var output = (0..<(height * 2)).flatMap { y in
            (0..<strideWidth).map { x in source[(y / 2) * width + x / 2] }
        }
        func pixel(_ x: Int, _ y: Int) -> UInt32 {
            guard x >= 0, x < width, y >= 0, y < height else { return 0 }
            return source[y * width + x]
        }
        func fireEdge(_ x: Int, _ y: Int, dx: Int, dy: Int) -> Bool {
            let a = pixel(x, y), b = pixel(x + dx, y + dy)
            guard let first = fireTones[a], let second = fireTones[b], abs(first - second) == 1 else { return false }
            // Apply the checker only where each tone has a solid region behind it.
            let backsFirst = pixel(x - dx, y - dy) == a
                || (pixel(x - dy, y + dx) == a && pixel(x + dy, y - dx) == a)
            let backsSecond = pixel(x + 2 * dx, y + 2 * dy) == b
                || (pixel(x + dx - dy, y + dy + dx) == b && pixel(x + dx + dy, y + dy - dx) == b)
            return backsFirst && backsSecond
        }
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let block = y * 2 * strideWidth + x * 2
                let phase = (x + y) % 2
                if fireEdge(x, y, dx: 1, dy: 0) {
                    let left = block + phase * strideWidth + 1
                    output.swapAt(left, left + 1)
                }
                if fireEdge(x, y, dx: 0, dy: 1) {
                    let top = block + strideWidth + 1 - phase
                    output.swapAt(top, top + strideWidth)
                }
            }
        }
        return output
    }
}
#endif
