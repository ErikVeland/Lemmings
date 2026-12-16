#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsGameArt
import LemmingsAppCore
import NxlvKit
import UIKit

@MainActor final class MobileReplayMoveView: UIView {
    var onMove: ((Int) -> Void)?
    private var buttons: [UIButton] = []
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        for (index, title) in [L10n.text("Previous move"), L10n.text("Next move")].enumerated() {
            let button = MobileFocusButton(type: .custom)
            button.accessibilityLabel = GamePresentationText.display(title)
            button.accessibilityIdentifier = "solutionMove." + String(index)
            button.addAction(UIAction { [weak self] _ in self?.onMove?(index == 0 ? -1 : 1) }, for: .gameActivation)
            addSubview(button); buttons.append(button)
        }
        isHidden = true
    }
    required init?(coder: NSCoder) { nil }
    func update(previous: Bool, next: Bool) {
        guard buttons[0].isEnabled != previous || buttons[1].isEnabled != next else { return }
        buttons[0].isEnabled = previous; buttons[1].isEnabled = next
        setNeedsDisplay()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        for (button, frame) in zip(buttons, ReplayMoveArt.frames(in: bounds)) { button.frame = frame }
    }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01 else { return nil }
        for button in buttons where button.frame.contains(point) {
            // Disabled controls still consume their target. The map between them remains interactive.
            return button.isEnabled ? button.hitTest(convert(point, to: button), with: event) : self
        }
        return nil
    }
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        #if os(tvOS)
        let television = true
        #else
        let television = false
        #endif
        ReplayMoveArt.draw(previous: buttons[0].isEnabled, next: buttons[1].isEnabled, in: bounds,
            typography: MobileGameArt.typography, television: television, context: context)
    }
}
#endif
