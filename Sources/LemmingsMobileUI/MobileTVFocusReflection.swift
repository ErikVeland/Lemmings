#if os(tvOS)
import LemmingsMobileCore
import UIKit

/// Moves only the specular layer. The bitmap face and the focus target stay fixed.
@MainActor public final class MobileTVFocusReflection: UIView {
    private let glint = UIView()
    private let gradient = CAGradientLayer()
    private let observers = MobileNotificationObserverBag()

    public static var reduceFlashes: Bool { MobileSettings.current(from: .standard).classic.reduceFlashes }
    private static var allowsMotion: Bool {
        let settings = MobileSettings.current(from: .standard).classic
        return !UIAccessibility.isReduceMotionEnabled && !settings.reduceMotion && !settings.reduceFlashes
    }

    private override init(frame: CGRect) {
        super.init(frame: frame)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        clipsToBounds = true
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        addSubview(glint)
        gradient.type = .radial
        gradient.startPoint = CGPoint(x: 0.5, y: 0.12)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        gradient.colors = [UIColor(red: 0.85, green: 1, blue: 0.88, alpha: 0.24).cgColor,
                           UIColor(red: 0.48, green: 1, blue: 0.58, alpha: 0.08).cgColor,
                           UIColor.clear.cgColor]
        gradient.locations = [0, 0.5, 1]
        glint.layer.addSublayer(gradient)
        let centre = NotificationCenter.default
        for name in [UIAccessibility.reduceMotionStatusDidChangeNotification, UserDefaults.didChangeNotification] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if !Self.allowsMotion { self?.removeFromSuperview() }
                }
            })
        }
    }

    required init?(coder: NSCoder) { nil }

    static func clear(on target: UIView) {
        target.subviews.first { $0 is MobileTVFocusReflection }?.removeFromSuperview()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = min(216, bounds.width * 0.55)
        let height = min(22, bounds.height * 0.20)
        glint.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        glint.center = CGPoint(x: bounds.midX, y: max(3, height / 2 + 3))
        gradient.frame = glint.bounds
    }

    public static func update(in host: UIView, target: UIView?, context: UIFocusUpdateContext,
                              coordinator: UIFocusAnimationCoordinator) {
        if let previous = context.previouslyFocusedView, previous === host || previous.isDescendant(of: host) {
            clear(on: previous)
        }
        guard let target, !target.bounds.isEmpty, !target.isHidden, (target as? UIControl)?.isEnabled != false,
              allowsMotion, !target.subviews.contains(where: { $0 is MobileTVFocusReflection }) else { return }

        let reflection = MobileTVFocusReflection(frame: target.bounds.insetBy(dx: 3, dy: 2))
        let horizontal = min(36, target.bounds.width * 0.15)
        let heading = context.focusHeading
        let dx = heading.contains(.left) ? horizontal : heading.contains(.right) ? -horizontal : 0
        let dy: CGFloat = heading.contains(.up) ? 3 : -3
        target.addSubview(reflection)
        reflection.layoutIfNeeded()
        reflection.glint.transform = CGAffineTransform(translationX: dx, y: dy)
        reflection.glint.alpha = 0.42
        coordinator.addCoordinatedFocusingAnimations { _ in
            reflection.glint.transform = .identity
            reflection.glint.alpha = 1
        }
    }
}
#endif
