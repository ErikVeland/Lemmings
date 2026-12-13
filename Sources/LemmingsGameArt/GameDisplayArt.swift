import CoreGraphics

/// Passive content has a flat, neutral frame. Bevels belong to controls.
public enum GameDisplayArt {
    /// Fill the preview interior without stretching or smoothing the level pixels.
    public static func drawPreview(in context: CGContext, frame: CGRect, image: CGImage?, pixel: CGFloat = 2,
                                   shape: GameControlShape = .square, television: Bool = false) {
        draw(in: context, frame: frame, pixel: pixel, shape: shape)
        drawPreviewImage(in: context, frame: frame, image: image, pixel: pixel, shape: shape)
        if television { drawTVRecess(in: context, frame: frame, pixel: pixel, shape: shape) }
    }

    private static func drawPreviewImage(in context: CGContext, frame: CGRect, image: CGImage?, pixel: CGFloat,
                                         shape: GameControlShape) {
        let content = frame.insetBy(dx: pixel, dy: pixel)
        guard let image, content.width > 0, content.height > 0 else { return }
        let scale = max(content.width / CGFloat(image.width), content.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        context.saveGState()
        defer { context.restoreGState() }
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        context.addPath(shape.path(in: frame, inset: pixel))
        context.clip()
        GameStoneArt.drawImage(image, in: CGRect(x: content.midX - size.width / 2,
            y: content.midY - size.height / 2, width: size.width, height: size.height), context: context)
    }

    public static func draw(in context: CGContext, frame: CGRect, pixel: CGFloat = 1, shape: GameControlShape = .square,
                            sideBorders: Bool = true, trailingBorder: Bool = true, television: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(gray: 0.015, alpha: 1))
        shape.fill(frame, in: context)
        outline(in: context, frame: frame, color: CGColor(gray: 0.32, alpha: 1), pixel: pixel, shape: shape, sideBorders: sideBorders, trailingBorder: trailingBorder)
        if television { drawTVRecess(in: context, frame: frame, pixel: pixel, shape: shape, sideBorders: sideBorders) }
    }

    /// Join the face opening to the back of the recess inside the frame.
    public static func drawTVRecess(in context: CGContext, frame: CGRect, pixel: CGFloat = 1,
                                     shape: GameControlShape = .square, sideBorders: Bool = true) {
        guard pixel > 0, min(frame.width, frame.height) >= 12 * pixel else { return }
        let rim = frame.insetBy(dx: pixel, dy: pixel)
        let floor = rim.insetBy(dx: 2 * pixel, dy: 2 * pixel).offsetBy(dx: pixel, dy: pixel)
        let edge = [CGPoint(x: rim.minX, y: rim.minY), CGPoint(x: rim.maxX, y: rim.minY),
                    CGPoint(x: rim.maxX, y: rim.maxY), CGPoint(x: rim.minX, y: rim.maxY)]
        let back = [CGPoint(x: floor.minX, y: floor.minY), CGPoint(x: floor.maxX, y: floor.minY),
                    CGPoint(x: floor.maxX, y: floor.maxY), CGPoint(x: floor.minX, y: floor.maxY)]
        let tones: [CGFloat] = [0.06, 0.27, 0.33, 0.10]
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(shape.path(in: frame, inset: pixel))
        context.clip()
        context.setShouldAntialias(false)
        for index in 0..<4 where sideBorders || index.isMultiple(of: 2) {
            let next = (index + 1) % 4
            context.setFillColor(CGColor(gray: tones[index], alpha: 0.86))
            context.move(to: edge[index]); context.addLine(to: edge[next])
            context.addLine(to: back[next]); context.addLine(to: back[index])
            context.closePath(); context.fillPath()
        }
    }

    /// A single colour on every edge keeps selection frames flat.
    public static func outline(in context: CGContext, frame: CGRect, color: CGColor, pixel: CGFloat = 1, shape: GameControlShape = .square, sideBorders: Bool = true, trailingBorder: Bool = true) {
        guard frame.width > 0, frame.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        context.setFillColor(color)
        if shape == .rounded, sideBorders, trailingBorder {
            context.setStrokeColor(color)
            context.setLineWidth(pixel)
            shape.stroke(frame, inset: pixel / 2, in: context)
            return
        }
        context.fill(CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: pixel))
        context.fill(CGRect(x: frame.minX, y: frame.maxY - pixel, width: frame.width, height: pixel))
        guard sideBorders else { return }
        context.fill(CGRect(x: frame.minX, y: frame.minY, width: pixel, height: frame.height))
        if trailingBorder {
            context.fill(CGRect(x: frame.maxX - pixel, y: frame.minY, width: pixel, height: frame.height))
        }
    }
}
