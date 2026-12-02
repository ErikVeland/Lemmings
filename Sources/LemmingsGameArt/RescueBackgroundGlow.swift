#if canImport(QuartzCore)
import CoreGraphics
import NxlvKit
import QuartzCore

/// Composite the cached strips outside the scene renderer.
@MainActor public final class RescueBackgroundGlow {
    public let layer = CALayer()
    private var strips: [CALayer] = []
    private var lastFrame = CGRect.null
    private var lastAmount: CGFloat = 0

    public init() {
        layer.isHidden = true
        layer.allowsGroupOpacity = false
    }

    public func update(in frame: CGRect, amount: CGFloat) {
        let amount = frame.isEmpty ? 0 : min(1, max(0, amount))
        guard amount != lastAmount || (amount > 0 && frame != lastFrame) else { return }
        lastAmount = amount
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.isHidden = amount == 0
        guard amount > 0 else { return }

        layer.opacity = Float(amount)
        guard frame != lastFrame else { return }
        lastFrame = frame
        layer.frame = frame
        let art = RescueCelebration.hazeStrips(in: CGRect(origin: .zero, size: frame.size))
        if strips.isEmpty {
            strips = art.map { edge in
                let strip = CALayer()
                strip.contents = edge.image
                layer.addSublayer(strip)
                return strip
            }
        }
        for (strip, edge) in zip(strips, art) { strip.frame = edge.frame }
    }
}
#endif
