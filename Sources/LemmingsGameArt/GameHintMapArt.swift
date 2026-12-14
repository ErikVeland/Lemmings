import CoreGraphics
import LemmingsAppCore

public enum GameHintMapArt {
    public static func image(_ source: CGImage, stage: LevelHintDeck.Stage) -> CGImage? {
        guard let first = stage.moves.first, stage.width > 0, stage.height > 0 else { return nil }
        let points = stage.moves.reduce(CGRect(x: first.x, y: first.y, width: 1, height: 1)) { bounds, move in
            bounds.union(CGRect(x: move.x, y: move.y, width: 1, height: 1))
        }
        let crop = points.insetBy(dx: -100, dy: -50).intersection(CGRect(x: 0, y: 0, width: stage.width, height: stage.height))
        guard !crop.isEmpty else { return nil }
        let sourceCrop = crop.applying(CGAffineTransform(scaleX: CGFloat(source.width) / CGFloat(stage.width),
                                                         y: CGFloat(source.height) / CGFloat(stage.height)))
        guard let terrain = source.cropping(to: sourceCrop.integral),
              let context = CGContext(data: nil, width: Int(crop.width), height: Int(crop.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }

        context.translateBy(x: 0, y: crop.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        let area = CGRect(origin: .zero, size: crop.size)
        context.fill(area)
        GameStoneArt.drawImage(terrain, in: area, context: context)

        let gold = CGColor(srgbRed: 1, green: 0.79, blue: 0.28, alpha: 1)
        var labels: [CGRect] = []
        for (index, move) in stage.moves.enumerated() {
            let point = CGPoint(x: CGFloat(move.x) - crop.minX, y: CGFloat(move.y) - crop.minY)
            let labelY = point.y >= 26 ? point.y - 25 : point.y + 9
            let origin = min(max(0, point.x - 8), crop.width - 16)
            let preferred = CGRect(x: origin, y: labelY, width: 16, height: 16)
            let label = [CGFloat(0), 18, -18, 36, -36].lazy.map { preferred.offsetBy(dx: $0, dy: 0) }.first { candidate in
                area.contains(candidate) && !labels.contains { $0.intersects(candidate) }
            } ?? preferred
            labels.append(label)
            context.setStrokeColor(gold)
            context.setLineWidth(2)
            context.move(to: CGPoint(x: label.midX, y: label.midY))
            context.addLine(to: CGPoint(x: point.x + 0.5, y: point.y + 0.5))
            context.strokePath()
            context.setFillColor(gold)
            context.fill(label)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(label.insetBy(dx: 2, dy: 2))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: point.x - 1, y: point.y - 1, width: 3, height: 3))
            GamePixelTypography.draw(String(index + 1), in: label.insetBy(dx: 2, dy: 2),
                                     context: context, typography: nil, maximumScale: 1, bitmapOnly: true,
                                     color: CGColor(gray: 1, alpha: 1))
        }
        return context.makeImage()
    }
}
