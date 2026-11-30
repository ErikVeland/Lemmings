import AppKit
import CoreGraphics
import Foundation
import LemmingsGameArt
import NxlvKit

private func imageBytes(_ image: CGImage) throws -> [UInt8] {
    guard image.bytesPerRow == image.width * 4, let data = image.dataProvider?.data else {
        throw Failure.invalid("Gameplay face pixels")
    }
    return Array(data as Data)
}

@MainActor func checkGameplayButtons(typography: GameMenuTypography, artwork: URL, output: URL) throws -> [CGImage?] {
    typealias Face = GamePlayButtonArt.Face
    let originalFaces: [Face] = [.rateDown, .rateUp] + (0..<8).map { .skill($0) } + [.pause, .endRun]
    let faces = originalFaces + [.speed, .rewind, .stepBackward, .stepForward, .hints, .rate]
    let palette: Set<UInt32> = [0x442222, 0x662222, 0x884444, 0xaa4444, 0xcc6666]
    var identities = Set<Data>()
    for (index, face) in faces.enumerated() {
        guard let image = GamePlayButtonArt.image(for: face, width: 96, height: 80),
              let wider = GamePlayButtonArt.image(for: face, width: 320, height: 120) else { throw Failure.invalid("Gameplay rock") }
        let pixels = try imageBytes(image), widePixels = try imageBytes(wider)
        try check(identities.insert(Data(pixels)).inserted, "Gameplay buttons share a repeated face")
        for y in 0..<80 {
            for x in 0..<96 {
                let p = (y * 96 + x) * 4, q = (y * 320 + x) * 4
                if pixels[p..<p + 4] != widePixels[q..<q + 4] {
                    throw Failure.invalid("Gameplay face \(index) changes on resize at \(x),\(y): \(Array(pixels[p..<p + 4])) vs \(Array(widePixels[q..<q + 4]))")
                }
                let colour = UInt32(pixels[p]) << 16 | UInt32(pixels[p + 1]) << 8 | UInt32(pixels[p + 2])
                try check(palette.contains(colour) && pixels[p + 3] == 255, "Foreign pixels remain in gameplay rock")
            }
        }
        func difference(dx: Int, dy: Int) -> Double {
            var total = 0
            for y in 4..<116 {
                for x in 36..<272 {
                    let a = (y * 320 + x) * 4
                    let b = ((y + dy) * 320 + x + dx) * 4
                    total += abs(Int(widePixels[a]) - Int(widePixels[b]))
                }
            }
            return Double(total) / (112 * 236)
        }
        let crossing = difference(dx: -3, dy: 3)
        try check(difference(dx: 3, dy: 3) + 2 < crossing, "Gameplay face \(index) has no diagonal grain")
        for distance in [16, 20, 26, 28, 32] {
            try check(difference(dx: distance, dy: 0) >= crossing - 2,
                "Gameplay face \(index) repeats across \(distance) pixels")
        }
        var stoneTones: [Double] = []
        for y in stride(from: 0, to: 112, by: 8) {
            for x in stride(from: 0, to: 312, by: 8) {
                var total = 0
                for row in y..<y + 7 {
                    for column in x..<x + 7 { total += Int(widePixels[(row * 320 + column) * 4]) }
                }
                stoneTones.append(Double(total) / 49)
            }
        }
        let brightness = stoneTones.reduce(0, +) / Double(stoneTones.count)
        let variance = stoneTones.reduce(0) { $0 + ($1 - brightness) * ($1 - brightness) } / Double(stoneTones.count)
        try check((128...150).contains(brightness) && variance >= 16 * 16,
            "Gameplay face \(index) loses its darker clusters")
        for selected in [false, true] {
            for monochrome in [false, true] {
                let size = CGSize(width: 64, height: 72), frame = CGRect(origin: .zero, size: size)
                let shared = try surface(size), native = try surface(size)
                if monochrome {
                    GameStoneArt.drawSocket(in: shared, frame: frame, selected: selected, pixel: 1, monochrome: true)
                    GameStoneArt.drawAccent(in: shared, frame: frame, selected: selected, pixel: 1, monochrome: true)
                } else {
                    GamePlayButtonArt.draw(in: shared, frame: frame, selected: selected, pixel: 1, face: face)
                }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: native, flipped: true)
                GameStoneButton.draw(frame, selected: selected, pixel: 1, monochrome: monochrome, playFace: face)
                NSGraphicsContext.restoreGraphicsState()
                try check(bytes(shared) == bytes(native), "Native gameplay face differs from shared artwork")
            }
        }
    }

    let mac = try ClassicMacArtwork(directory: artwork)
    let icons: [CGImage?] = (0..<8).map { index in
        guard let frame = mac.skillPanelIcon(index),
              let provider = CGDataProvider(data: frame.rgba as CFData),
              let image = CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: frame.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return image
    }
    let proof = try surface(CGSize(width: 1024, height: 300))
    proof.setFillColor(CGColor(gray: 0.025, alpha: 1)); proof.fill(CGRect(x: 0, y: 0, width: 1024, height: 300))
    let labels = ["-", "+", "CLIMB", "FLOAT", "BOMB", "BLOCK", "BUILD", "BASH", "MINE", "DIG", "PAUSE", "NUKE"]
    let largestWidth = CGFloat(icons.compactMap { $0?.width }.max() ?? 1)
    let largestHeight = CGFloat(icons.compactMap { $0?.height }.max() ?? 1)
    let spriteScale = max(1, floor(min(54 / largestWidth, 48 / largestHeight)))
    for row in 0..<2 {
        for (index, face) in originalFaces.enumerated() {
            let frame = CGRect(x: 16 + CGFloat(index) * 82, y: 18 + CGFloat(row) * 132, width: 74, height: 112)
            GamePlayButtonArt.draw(in: proof, frame: frame, selected: row == 1 && index == 6,
                pixel: 1, face: face, shape: row == 0 ? .square : .rounded)
            if row == 1 {
                let image: CGImage?
                if (2..<10).contains(index) { image = icons[index - 2] }
                else if index == 10 || index == 11 { image = isolatedSymbol(index == 10 ? .pause : .nuke) }
                else { image = nil }
                if let image {
                    let fit = (2..<10).contains(index) ? spriteScale
                        : max(1, floor(min(54 / CGFloat(image.width), 48 / CGFloat(image.height))))
                    let size = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
                    GameSkillSelectionArt.drawSprite(image, in: CGRect(x: floor(frame.midX - size.width / 2), y: frame.minY + 24,
                        width: size.width, height: size.height), selected: false, halo: true, context: proof)
                }
                if index < 10 {
                    GameTextLayout.draw(index < 2 ? labels[index] : "5", in: CGRect(x: frame.minX + 4, y: frame.minY + 5,
                        width: frame.width - 8, height: 16), typography: typography, context: proof)
                }
            }
            GamePixelTypography.draw(labels[index], in: CGRect(x: frame.minX + 3, y: frame.maxY - 18,
                width: frame.width - 6, height: 12), context: proof, typography: typography,
                palette: .blue, maximumScale: 1, bitmapOnly: true, halo: row == 1)
        }
    }
    try save(proof, "gameplay-mac-rock", to: output)
    print("PASS 18 distinct faces with dark clusters, diagonal grain, fixed density, original colours and no horizontal repeats, plus 72 native/state/monochrome comparisons")
    return icons
}

private func isolatedSymbol(_ glyph: PanelGlyphArt) -> CGImage? {
    let rows = glyph.rows, width = rows[0].count
    var pixels = [UInt8](repeating: 0, count: width * rows.count * 4)
    for (y, row) in rows.enumerated() {
        for (x, mark) in row.enumerated() {
            guard let colour = glyph.colour(for: mark, transparentRock: true) else { continue }
            let p = (y * width + x) * 4
            pixels[p..<p + 4] = [colour.0, colour.1, colour.2, 255]
        }
    }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
    return CGImage(width: width, height: rows.count, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}
