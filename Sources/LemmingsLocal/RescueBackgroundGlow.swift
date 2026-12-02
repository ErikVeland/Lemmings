#if os(macOS)
import AppKit
import LemmingsGameArt
import NxlvKit

@MainActor final class MacRescueDecoration: NSView {
    private lazy var haze = RescueBackgroundGlow()

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func showsHaze(amount: CGFloat, enabled: Bool) -> Bool {
        amount > 0 && enabled && MacFXPerformance.shared.rescueHazeAllowed
    }

    func hideHaze() {
        if superview != nil { haze.update(in: bounds, amount: 0) }
    }

    func drawCue(in playfield: NSView, rect: CGRect, amount: CGFloat, context: CGContext, showsHaze: Bool) {
        let live = playfield.window != nil
        if showsHaze && live {
            if superview == nil {
                wantsLayer = true
                layer?.addSublayer(haze.layer)
                playfield.addSubview(self, positioned: .below, relativeTo: nil)
            }
            if frame != rect { frame = rect }
            haze.update(in: bounds, amount: amount)
        } else {
            hideHaze()
        }
        RescueCelebration.draw(in: rect, amount: amount, context: context, haze: showsHaze && !live)
    }
}
#endif
