#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit
import LemmingsGameArt
import NxlvKit

/// Global destinations stay visible while the menu beneath them scrolls.
@MainActor final class MobileNavigationView: UIView {
    var onHome: (() -> Void)?
    var onBack: (() -> Void)?
    var showsBack = false { didSet { if oldValue != showsBack { rebuild() } } }
    var showsHome = true { didSet { if oldValue != showsHome { rebuild() } } }
    var backTitle = L10n.text("Back") { didSet { if oldValue != backTitle { rebuild() } } }
    var onSecondary: (() -> Void)?
    override var isUserInteractionEnabled: Bool {
        didSet { buttons.forEach { $0.isEnabled = isUserInteractionEnabled } }
    }
    var secondaryTitle: String? { didSet { if oldValue != secondaryTitle { rebuild() } } }
    private var buttons: [MobilePixelButton] = []
    var screenEdge: UIRectEdge = [] {
        didSet { if oldValue != screenEdge { setNeedsLayout() } }
    }
    private let heading = MobilePixelLabel()
    var headingTitle: String? {
        didSet {
            guard oldValue != headingTitle else { return }
            heading.text = headingTitle ?? ""
            heading.isHidden = headingTitle == nil
            setNeedsLayout()
        }
    }
    private var headingHeight: CGFloat { headingTitle == nil ? 0 : 48 }
    var focusedID: String? {
        didSet {
            #if os(iOS) || os(visionOS)
            for button in buttons { button.isSelectedState = button.accessibilityIdentifier == focusedID }
            #endif
        }
    }
    var actions: [GameFrontEnd.Action] {
        isHidden || !isUserInteractionEnabled ? [] : navigationLayout.targets.map(\.action)
    }
    func activate(_ id: String) {
        guard actions.contains(where: { $0.id == id }) else { return }
        if id == "navigation.back" { onBack?() }
        else if id == "navigation.home" { onHome?() } else { onSecondary?() }
    }
    #if os(tvOS)
    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        buttons.filter { $0.accessibilityIdentifier == focusedID }
    }
    #endif
    var shelfHeight: CGFloat { navigationLayout.size.height }
    private var visibleActions: [GameFrontEnd.Action] {
        GameNavigationArt.actions(back: showsBack, backTitle: backTitle, secondary: secondaryTitle, home: showsHome)
    }
    func height(for width: CGFloat) -> CGFloat {
        #if os(tvOS)
        return headingHeight + GameNavigationArt.layout(width: width, actions: visibleActions, television: true).size.height
        #else
        return headingHeight + GameNavigationArt.layout(width: width, actions: visibleActions).size.height
        #endif
    }
    private var navigationLayout: GameFrontEnd.Layout {
        #if os(tvOS)
        GameNavigationArt.layout(width: bounds.width, actions: visibleActions, television: true)
        #else
        GameNavigationArt.layout(width: bounds.width, actions: visibleActions)
        #endif
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        heading.palette = .green
        heading.face = .large
        heading.maximumScale = 1
        heading.isHidden = true
        heading.accessibilityTraits = [.staticText, .header]
        addSubview(heading)
        rebuild()
    }
    required init?(coder: NSCoder) { nil }
    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = visibleActions.map { action in
            let button = MobilePixelButton()
            button.title = action.title
            button.accessibilityIdentifier = action.id
            button.isEnabled = isUserInteractionEnabled
            #if os(iOS) || os(visionOS)
            button.isSelectedState = action.id == focusedID
            #endif
            button.onPress = { [weak self] in
                guard let self, self.isUserInteractionEnabled else { return }
                self.activate(action.id)
            }
            addSubview(button)
            return button
        }
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let targets = navigationLayout.targets
        heading.frame = CGRect(x: 16, y: 0, width: max(0, bounds.width - 32), height: headingHeight)
        #if os(iOS) || os(visionOS)
        if #available(iOS 26.0, visionOS 26.0, *) {
            let top = screenEdge == .top
            let bottom = screenEdge == .bottom
            let corners = UICornerConfiguration.corners(topLeftRadius: top ? .containerConcentric() : nil, topRightRadius: nil,
                bottomLeftRadius: bottom ? .containerConcentric() : nil,
                bottomRightRadius: bottom ? .containerConcentric() : nil)
            if cornerConfiguration != corners { cornerConfiguration = corners }
            layer.cornerCurve = screenEdge.isEmpty ? .circular : .continuous
        }
        #endif
        for target in targets {
            guard let button = buttons.first(where: { $0.accessibilityIdentifier == target.action.id }) else { continue }
            button.frame = target.frame.offsetBy(dx: 0, dy: headingHeight)
            #if os(iOS) || os(visionOS)
            if #available(iOS 26.0, visionOS 26.0, *) {
                let inset = targets.first?.frame.minX ?? 0
                let first = abs(target.frame.minX - inset) < 0.01
                let last = abs(target.frame.maxX - (bounds.width - inset)) < 0.01
                let top = screenEdge == .top && headingHeight == 0 && abs(target.frame.minY - inset) < 0.01
                let bottom = screenEdge == .bottom && abs(button.frame.maxY - (bounds.height - inset)) < 0.01
                let corners = UICornerConfiguration.corners(topLeftRadius: top && first ? .containerConcentric() : nil,
                    topRightRadius: nil, bottomLeftRadius: bottom && first ? .containerConcentric() : nil,
                    bottomRightRadius: bottom && last ? .containerConcentric() : nil)
                if button.cornerConfiguration != corners { button.cornerConfiguration = corners }
                let roundsToScreen = (top && first) || (bottom && (first || last))
                button.layer.cornerCurve = roundsToScreen ? .continuous : .circular
                button.clipsToBounds = roundsToScreen
            }
            #endif
        }
        var elements: [Any] = heading.isHidden ? [] : [heading]
        elements += targets.compactMap { target in buttons.first { $0.accessibilityIdentifier == target.action.id } }
        accessibilityElements = elements
    }
}
#endif
