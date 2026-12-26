#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsGameArt
import NxlvKit
import LemmingsMobileCore
import LemmingsTVCore
import UIKit
import LemmingsAppCore

@MainActor private final class MobileMenuTextElement: UIAccessibilityElement {
    var onFocus: (() -> Void)?
    override func accessibilityElementDidBecomeFocused() {
        super.accessibilityElementDidBecomeFocused()
        onFocus?()
    }
}

#if os(tvOS)
@MainActor private final class MobileMenuReadingStop: UIView {
    private let marker = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        marker.backgroundColor = GameStoneArt.focusEdge
        marker.isHidden = true
        layer.addSublayer(marker)
    }

    required init?(coder: NSCoder) { nil }
    override var canBecomeFocused: Bool { !isHidden && !bounds.isEmpty }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        marker.isHidden = !isFocused
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        marker.frame = CGRect(x: 0, y: 2, width: 3, height: max(0, bounds.height - 4))
    }
}
#endif

/// The artwork and UIKit targets share one layout, including disabled controls.
@MainActor final class MobileMenuCanvas: UIView {
    var page = GameFrontEnd.Page(title: L10n.text("Lemmings")) {
        didSet {
            guard oldValue != page else { return }
            pendingReflowAnchor = nil
            if oldValue.title != page.title { focusedID = nil }
            globalNavigation?.showsBack = page.backAction != nil
            globalNavigation?.backTitle = page.backAction?.title ?? L10n.text("Back")
            rebuild()
        }
    }
    var playerName: String? { didSet { if oldValue != playerName { rebuild() } } }
    var playerRole = MobileTurnArt.Role.current { didSet { if oldValue != playerRole { rebuild() } } }
    var sessionName: String? { didSet { if oldValue != sessionName { rebuild() } } }
    private var measuredViewport = CGSize.zero
    private var pendingReflowAnchor: (id: String, offset: CGFloat)?
    #if os(tvOS)
    private var readingStops: [MobileMenuReadingStop] = []
    private var readingFrames: [CGRect] = []
    private var televisionScaleCache: (page: GameFrontEnd.Page, width: CGFloat, height: CGFloat, preferred: CGFloat, scale: CGFloat)?
    #endif
    private var displayedPage: GameFrontEnd.Page {
        var result = page.home && boxesHome ? page
            : MobileTurnArt.page(page, playerName: playerName, role: playerRole, sessionName: sessionName)
        if usesBottomSettingsNavigation {
            result.footer.removeAll { $0.isBackNavigation }
        }
        if !result.listTools.isEmpty, globalNavigation?.isHidden == false, globalNavigation?.showsBack == true {
            result.footer.removeAll { $0.isBackNavigation }
        }
        if globalNavigation?.isHidden == false, globalNavigation?.showsBack == true,
           let back = result.backAction {
            result.footer.removeAll { $0.id == back.id }
        }
        #if os(tvOS)
        if result.home { result = TVMenuPresentation.homePage(result) }
        #endif
        return result
    }
    var usesMenuBackdrop = false {
        didSet { if oldValue != usesMenuBackdrop { setNeedsDisplay() } }
    }
    var menuBackdropGeometry: (frame: CGRect, radius: CGFloat) {
        guard let measurement else { return (GameMenuBackdropArt.frame(in: bounds), 20) }
        return GameMenuBackdropArt.geometry(in: bounds, layout: measurement.layout,
            scale: measurement.scale, shape: MobileSystemRegions.controlShape(in: self))
    }
    var showsStaticHeading = false {
        didSet { if showsStaticHeading != oldValue { setNeedsLayout(); setNeedsDisplay() } }
    }
    var staticHeadingTitle: String { displayedPage.title }
    var splitResult = false
    var fitsSupportPage = false {
        didSet { if fitsSupportPage != oldValue { rebuild() } }
    }
    var boxesHome = false {
        didSet { if boxesHome != oldValue { setNeedsLayout(); setNeedsDisplay() } }
    }
    var homeObstructions: [CGRect] = [] {
        didSet {
            guard homeObstructions != oldValue else { return }
            measurement = nil
            pageLayout = nil
            setNeedsLayout()
            setNeedsDisplay()
        }
    }
    weak var obstructionReferenceView: UIView?
    var viewportObstructions: [CGRect] = [] {
        didSet {
            guard viewportObstructions != oldValue else { return }
            pageLayout = nil
            setNeedsLayout()
            setNeedsDisplay()
        }
    }
    func viewportDidScroll() {
        guard !viewportObstructions.isEmpty else { return }
        pageLayout = nil
        setNeedsLayout()
        setNeedsDisplay()
    }
    var homeLayoutClearsObstructions: Bool {
        guard let measurement else { return homeObstructions.isEmpty }
        return measurement.layout.targets.allSatisfy { target in
            let frame = target.frame.applying(CGAffineTransform(scaleX: measurement.scale, y: measurement.scale))
            return homeObstructions.allSatisfy { !$0.intersects(frame) }
        }
    }
    var bookHomePanes: [CGRect] = [] {
        didSet {
            guard bookHomePanes != oldValue else { return }
            (superview as? MobileMenuScrollView)?.cancelInteraction()
            pageLayout = nil
            setNeedsLayout()
            setNeedsDisplay()
        }
    }
    private func layoutPage(_ page: GameFrontEnd.Page, width: CGFloat, minimumHeight: CGFloat, scale: CGFloat) -> GameFrontEnd.Layout {
        #if os(tvOS)
        if page.home || page.gameLibrary { return TVMenuPresentation.homeLayout(page, width: width, height: minimumHeight) }
        if page.pause != nil {
            return MobilePauseArt.layout(page, width: width, minimumHeight: minimumHeight, television: true)
        }
        #endif
        let panes = bookHomePanes.map { $0.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)) }
        let layout = GameFrontEnd.layout(page, width: width, minimumHeight: minimumHeight,
                                         boxedHome: boxesHome, bookHomePanes: panes, fillsResultPane: splitResult)
        guard page.home, !homeObstructions.isEmpty else { return layout }
        return GameFrontEnd.avoidingObstructions(layout, obstacles: homeObstructions.map {
            $0.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        })
    }
    var preview: CGImage? { didSet { setNeedsDisplay() } }
    var resultStars: Int? { didSet { setNeedsDisplay() } }
    var revealedStars = 3 { didSet { setNeedsDisplay() } }
    var stampedStar: Int? { didSet { setNeedsDisplay() } }
    var previewSource: CGRect? { didSet { setNeedsDisplay() } }
    var onAction: ((String) -> Void)?
    var onHoldAction: ((String) -> Void)?
    /// A long press here reveals owner tools. It stays unannounced, so players never meet it.
    static let ownerToolsHoldID = "playInsights"
    var actionHelp: [String: String] = [:] {
        didSet {
            for button in targets {
                let id = button.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "") ?? ""
                button.accessibilityHint = actionHelp[id]
            }
            if actionHelp[hoveredActionID ?? ""] == nil { hoveredActionID = nil }
            setNeedsDisplay()
        }
    }
    private(set) var hoveredActionID: String?
    var onPageChanged: (() -> Void)?
    private var targets: [UIButton] = []
    private lazy var previewButton: UIButton = {
        let button = MobileFocusButton(type: .custom)
        button.accessibilityIdentifier = "menu.preview.play"
        button.onAccessibilityFocus = { [weak self] in self?.focusMenuButton($0) }
        #if os(tvOS)
        button.drawsFocus = false
        button.onSelectBegan = { [weak self] in self?.tvActivation.observeSelectBegan() }
        #endif
        button.addAction(UIAction { [weak self] _ in
            guard let self, let action = self.displayedPage.previewAction, action.enabled else { return }
            #if os(tvOS)
            guard !self.requiresNeutralActivation || self.tvActivation.consume() else { return }
            #endif
            self.dispatch(action.id)
        }, for: .gameActivation)
        addSubview(button)
        return button
    }()
    private var highlighted: String?
    weak var globalNavigation: MobileNavigationView?
    weak var settingsTabs: MobileSettingsTabsView?
    var usesBottomSettingsNavigation = false {
        didSet { if usesBottomSettingsNavigation != oldValue { rebuild() } }
    }
    weak var listTools: MobileListToolsView?
    var focusableActions: [GameFrontEnd.Action] {
        let tabs = settingsTabs?.actions ?? []
        let content = (listTools?.isHidden == false ? listTools?.actions ?? [] : [])
            + (pageLayout?.targets.map(\.action) ?? (displayedPage.rows + displayedPage.orderedFooter))
        let navigation = globalNavigation?.actions ?? []
        return (tabs.isEmpty ? navigation + content : tabs + content + navigation).filter(\.enabled)
    }
    var focusedID: String? {
        didSet { globalNavigation?.focusedID = focusedID; listTools?.focusedID = focusedID; settingsTabs?.focusedID = focusedID }
    }
    private var pageLayout: GameFrontEnd.Layout?
    private struct Measurement {
        let page: GameFrontEnd.Page
        let viewport: CGSize
        let scale: CGFloat
        let boxesHome: Bool
        let splitResult: Bool
        let panes: [CGRect]
        let layout: GameFrontEnd.Layout
    }
    private var measurement: Measurement?
    private struct PresentationKey: Equatable {
        let page: GameFrontEnd.Page
        let bounds: CGRect
        let viewport: CGSize
        let scale: CGFloat
        let boxesHome: Bool
        let splitResult: Bool
        let panes: [CGRect]
        let staticHeading: Bool
        let footerViewport: CGRect?
    }
    private var presentationKey: PresentationKey?
    private var renderedBounds = CGRect.zero
    private var renderedScale: CGFloat = 1

    private func measuredLayout(page: GameFrontEnd.Page, viewport: CGSize, scale: CGFloat) -> GameFrontEnd.Layout {
        if let cached = measurement, cached.page == page, cached.viewport == viewport,
           cached.scale == scale, cached.boxesHome == boxesHome, cached.splitResult == splitResult,
           cached.panes == bookHomePanes { return cached.layout }
        let layout = layoutPage(page, width: viewport.width / scale,
            minimumHeight: viewport.height / scale, scale: scale)
        measurement = Measurement(page: page, viewport: viewport, scale: scale,
            boxesHome: boxesHome, splitResult: splitResult, panes: bookHomePanes, layout: layout)
        return layout
    }
    private let pauseShelfShield = UIView()
    var requiresNeutralActivation = false
    private var tvActivation = TVActivationGate()
    private static var portraits: GamePortraitArt? { MobileGameArt.portraits }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        contentMode = .redraw
        pauseShelfShield.backgroundColor = .clear
        pauseShelfShield.isHidden = true
        addSubview(pauseShelfShield)
        #if os(iOS) || os(visionOS)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hoverHelp(_:))))
        #endif
    }
    required init?(coder: NSCoder) { nil }

    #if os(iOS) || os(visionOS)
    @objc private func hoverHelp(_ gesture: UIHoverGestureRecognizer) {
        let point = gesture.location(in: self)
        hoveredActionID = [.began, .changed].contains(gesture.state) ? targets.first {
            $0.isEnabled && $0.frame.contains(point)
        }?.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "") : nil
        setNeedsDisplay()
    }
    #endif

    #if os(tvOS)
    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if globalNavigation?.actions.contains(where: { $0.id == focusedID }) == true, let globalNavigation { return [globalNavigation] }
        if settingsTabs?.actions.contains(where: { $0.id == focusedID }) == true, let settingsTabs { return [settingsTabs] }
        if listTools?.isHidden == false, listTools?.actions.contains(where: { $0.id == focusedID }) == true, let listTools { return [listTools] }
        let preferred = targets.first { $0.isEnabled && $0.accessibilityIdentifier == "menu." + (focusedID ?? "") }
        if let stop = readingStops.first(where: { $0.accessibilityIdentifier == focusedID }) { return [stop] }
        if let preferred, !shouldStartWithReading(preferred) { return [preferred] }
        if let first = readingStops.first, preferred != nil || targets.first(where: \.isEnabled) == nil { return [first] }
        if let first = targets.first(where: \.isEnabled) { return [first] }
        if !previewButton.isHidden && previewButton.isEnabled { return [previewButton] }
        if let globalNavigation, !globalNavigation.actions.isEmpty { return [globalNavigation] }
        return []
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let command = (context.nextFocusedView as? UIButton).flatMap {
            targets.contains($0) || $0 === previewButton ? $0 : nil
        }
        MobileTVFocusReflection.update(in: self, target: command, context: context, coordinator: coordinator)
        if let button = command {
            focusMenuButton(button)
        } else if let stop = context.nextFocusedView as? MobileMenuReadingStop, readingStops.contains(stop) {
            focusedID = stop.accessibilityIdentifier
            highlighted = nil
            // Keep the adjacent passage visible so a directional step can find it.
            coordinator.addCoordinatedAnimations({ [weak self, weak stop] in
                guard let self, let stop else { return }
                self.revealContent(stop.frame.insetBy(dx: 0, dy: -self.measuredViewport.height / 9))
            }, completion: nil)
            setNeedsDisplay()
        } else {
            highlighted = nil
            setNeedsDisplay()
        }
    }

    private func shouldStartWithReading(_ button: UIButton) -> Bool {
        guard let first = readingStops.first, let scroll = superview as? UIScrollView else { return false }
        return scroll.contentOffset.y <= 1 && first.frame.minY < button.frame.minY
            && button.frame.maxY > scroll.bounds.height
    }

    private func layoutReadingStops(_ layout: GameFrontEnd.Layout, viewport: CGSize, scale: CGFloat) {
        guard !isAccessibilityElement else { return }
        let footer = page.pause == nil ? [] : layout.targets.filter { target in page.footer.contains { $0.id == target.action.id } }
        let pinnedHeight = (footer.last?.frame.maxY ?? 0) - (footer.first?.frame.minY ?? 0) + (footer.isEmpty ? 0 : 16)
        let frames = TVMenuPresentation.readingStops(in: layout, viewportHeight: viewport.height / scale, pinnedHeight: pinnedHeight)
            .map { $0.applying(CGAffineTransform(scaleX: scale, y: scale)).insetBy(dx: -8, dy: 0) }
        guard frames != readingFrames else { return }
        readingFrames = frames
        while readingStops.count > frames.count { readingStops.removeLast().removeFromSuperview() }
        for (index, frame) in frames.enumerated() {
            if index == readingStops.count {
                let stop = MobileMenuReadingStop()
                stop.accessibilityIdentifier = "reading.\(index)"
                addSubview(stop)
                readingStops.append(stop)
            }
            readingStops[index].frame = frame
        }
    }
    #endif

    private func interfaceScale(width: CGFloat, viewportHeight: CGFloat? = nil) -> CGFloat {
        let setting = MobileSettings.current(from: .standard).classic.interfaceSize
        let height = viewportHeight ?? (measuredViewport.height > 0 ? measuredViewport.height
            : (superview as? UIScrollView)?.bounds.height ?? bounds.height)
        #if os(iOS) || os(visionOS)
        if fitsSupportPage {
            let preferred = MobileSettingsArt.interfaceScale(setting, width: width)
            let source = MobileTurnArt.page(page, playerName: playerName, role: playerRole, sessionName: sessionName)
            return GameSupport.fittedScale(preferred, page: source, width: width, height: height)
        }
        #endif
        #if os(tvOS)
        if page.home || page.gameLibrary {
            return televisionScale(MobileSettingsArt.interfaceScale(setting, width: width, television: true),
                page: TVMenuPresentation.homePage(page), width: width, height: height)
        }
        if page.result, page.resultProgress != nil {
            return televisionScale(MobileSettingsArt.interfaceScale(setting, width: width, television: true),
                                   page: displayedPage, width: width, height: height)
        }
        return page.pause != nil ? MobilePauseArt.interfaceScale(setting, width: width, height: height, television: true)
            : MobileSettingsArt.interfaceScale(setting, width: width, television: true)
        #else
        if splitResult, page.result {
            return MobileResultAchievementsArt.resultScale(MobileSettingsArt.interfaceScale(setting, width: width),
                page: displayedPage, width: width, height: height)
        }
        return page.pause != nil ? MobilePauseArt.interfaceScale(setting, width: width, height: height)
            : MobileSettingsArt.interfaceScale(setting, width: width)
        #endif
    }
    #if os(tvOS)
    private func televisionScale(_ preferred: CGFloat, page: GameFrontEnd.Page, width: CGFloat, height: CGFloat) -> CGFloat {
        if let cached = televisionScaleCache, cached.page == page, cached.width == width,
           cached.height == height, cached.preferred == preferred { return cached.scale }
        let scale = page.result
            ? MobileResultAchievementsArt.resultScale(preferred, page: page, width: width, height: height, fillsPane: false)
            : TVMenuPresentation.homeScale(preferred, page: page, width: width, height: height)
        televisionScaleCache = (page, width, height, preferred, scale)
        return scale
    }
    #endif
    func size(width: CGFloat, minimumHeight: CGFloat) -> CGSize {
        let measured = CGSize(width: width, height: minimumHeight)
        if measuredViewport != measured {
            if measuredViewport.width > 0, measuredViewport.width != width,
               !page.home, page.pause == nil, !page.rows.isEmpty,
               let scroll = superview as? UIScrollView {
                let visible = convert(CGRect(origin: scroll.contentOffset, size: measuredViewport), from: scroll)
                let focusedIdentifier = focusedID.map { "menu." + $0 }
                let focused = targets.first {
                    $0.accessibilityIdentifier == focusedIdentifier && $0.frame.intersects(visible)
                }
                if let anchor = focused ?? targets.first(where: { $0.frame.width > 0 && $0.frame.intersects(visible) }) {
                    pendingReflowAnchor = (anchor.accessibilityIdentifier ?? "", anchor.frame.minY - visible.minY)
                }
            }
            measuredViewport = measured
            pageLayout = nil
            setNeedsLayout()
            setNeedsDisplay()
        }
        let scale = interfaceScale(width: width, viewportHeight: minimumHeight)
        let size = measuredLayout(page: displayedPage, viewport: measured, scale: scale).size
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { pageLayout = nil; return }
        let page = displayedPage
        let scale = interfaceScale(width: bounds.width)
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        let minimumHeight = measuredViewport.height > 0 ? measuredViewport.height
            : (superview as? UIScrollView)?.bounds.height ?? bounds.height
        let viewport = CGSize(width: bounds.width, height: minimumHeight)
        let footerViewport: CGRect?
        if page.pause != nil, let scroll = superview as? UIScrollView {
            let insets = (scroll as? MobileMenuScrollView)?.unobscuredInsets ?? .zero
            let viewportTop = scroll.contentOffset.y + insets.top - frame.minY
            let viewportHeight = max(0, scroll.bounds.height - insets.top - insets.bottom)
            footerViewport = CGRect(x: 0, y: viewportTop / scale,
                width: scroll.bounds.width / scale, height: viewportHeight / scale)
        } else { footerViewport = nil }
        let key = PresentationKey(page: page, bounds: bounds, viewport: viewport, scale: scale,
            boxesHome: boxesHome, splitResult: splitResult, panes: bookHomePanes,
            staticHeading: showsStaticHeading, footerViewport: footerViewport)
        guard presentationKey != key || pageLayout == nil else { return }
        var layout = measuredLayout(page: page, viewport: viewport, scale: scale)
        #if os(tvOS)
        layoutReadingStops(layout, viewport: viewport, scale: scale)
        #endif
        if let footerViewport {
            layout = MobilePauseArt.pinningFooter(layout, viewport: footerViewport, actionIDs: Set(page.footer.map(\.id)))
        }
        if !viewportObstructions.isEmpty, let reference = obstructionReferenceView {
            let obstacles = viewportObstructions.map {
                convert($0, from: reference).applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
            }
            layout = GameFrontEnd.avoidingObstructions(layout, obstacles: obstacles)
        }
        presentationKey = key
        pageLayout = layout
        renderedBounds = bounds
        renderedScale = scale
        let footerIDs = Set(page.footer.map(\.id))
        let shelfTop = page.pause == nil ? nil : layout.targets.first(where: { footerIDs.contains($0.action.id) }).map { $0.frame.minY - 8 }
        let buttons = Dictionary(uniqueKeysWithValues: targets.compactMap { button in
            button.accessibilityIdentifier.map { ($0, button) }
        })
        targets = layout.targets.compactMap { target in
            guard let button = buttons["menu." + target.action.id] else { return nil }
            button.frame = target.frame.applying(transform)
            button.isHidden = false
            return button
        }
        #if os(tvOS)
        let playAction = page.pause == nil ? page.previewAction : nil
        #else
        let playAction = page.previewAction
        #endif
        previewButton.frame = layout.preview.applying(transform)
        previewButton.isHidden = layout.preview.isEmpty || playAction == nil
        previewButton.isEnabled = playAction?.enabled == true
        previewButton.accessibilityLabel = playAction?.title
        pauseShelfShield.isHidden = shelfTop == nil
        if let shelfTop, let scroll = superview as? UIScrollView {
            let top = shelfTop * scale
            let bottomInset = (scroll as? MobileMenuScrollView)?.unobscuredInsets.bottom ?? 0
            let viewportBottom = scroll.contentOffset.y + scroll.bounds.height - bottomInset - frame.minY
            pauseShelfShield.frame = CGRect(x: 0, y: top, width: bounds.width,
                height: max(0, viewportBottom - top))
            bringSubviewToFront(pauseShelfShield)
            for target in targets where footerIDs.contains(target.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "") ?? "") {
                bringSubviewToFront(target)
            }
        }
        if let anchor = pendingReflowAnchor, let scroll = superview as? UIScrollView {
            pendingReflowAnchor = nil
            if let target = targets.first(where: { $0.accessibilityIdentifier == anchor.id }) {
                let maximum = max(0, scroll.contentSize.height - scroll.bounds.height)
                scroll.setContentOffset(CGPoint(x: 0, y: min(maximum, max(0, target.frame.minY + frame.minY - anchor.offset))), animated: false)
            }
        }
        setNeedsDisplay()
        // A status-only canvas is represented by its own accessibility label.
        guard !isAccessibilityElement else { return }
        var elements: [Any] = []
        let headingText = showsStaticHeading ? "" : page.title
        for (text, frame) in [(headingText, layout.heading), (page.subtitle, layout.subtitle)] + Array(zip(page.details, layout.details)) where !text.isEmpty {
            let element = textElement(frame.applying(transform))
            element.accessibilityLabel = GamePresentationText.display(text)
            if let items = page.achievementItems,
               let index = page.details.indices.first(where: { page.details[$0] == text }), index % 2 == 0,
               let star = items[index / 2].star {
                element.accessibilityValue = star == 2 ? L10n.text("Unknown") : star == 1 ? L10n.text("Earned") : L10n.text("Not earned")
            }
            element.accessibilityTraits = .staticText
            element.accessibilityFrameInContainerSpace = frame.applying(transform)
            elements.append(element)
        }
        if let progress = page.resultProgress, !layout.resultProgress.isEmpty {
            let element = textElement(layout.resultProgress.applying(transform))
            element.accessibilityLabel = progress.accessibilityText
            element.accessibilityTraits = .staticText
            elements.append(element)
        }
        if page.home, !page.homeInitials.isEmpty {
            let element = UIAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = page.homeNextPlayerName.map {
                L10n.text("Active players: \(page.homeInitials). Next: \($0)")
            } ?? L10n.text("Active players: \(page.homeInitials)")
            element.accessibilityTraits = .staticText
            element.accessibilityFrameInContainerSpace = layout.initials.applying(transform)
            elements.append(element)
        }
        for (title, frame) in layout.rowHeadings {
            let element = textElement(frame.applying(transform))
            element.accessibilityLabel = GamePresentationText.display(title)
            element.accessibilityTraits = .header
            element.accessibilityFrameInContainerSpace = frame.applying(transform)
            elements.append(element)
        }
        if let heading = layout.libraryHeading {
            let element = UIAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = L10n.text("Levels")
            element.accessibilityTraits = .header
            element.accessibilityFrameInContainerSpace = heading.applying(transform)
            elements.append(element)
        }
        if page.home, bookHomePanes.count == 2 {
            let rightEdge = bookHomePanes[1].minX
            let positioned = elements.compactMap { element -> (element: Any, frame: CGRect)? in
                guard let item = element as? UIAccessibilityElement else { return nil }
                return (item, item.accessibilityFrameInContainerSpace)
            } + targets.map { (element: $0 as Any, frame: $0.frame) }
            accessibilityElements = positioned.sorted {
                let a = $0.frame.midX >= rightEdge ? 1 : 0
                let b = $1.frame.midX >= rightEdge ? 1 : 0
                return a == b ? $0.frame.minY < $1.frame.minY : a < b
            }.map(\.element)
        } else if page.pause != nil || usesTelevisionReadingOrder {
            let positioned = elements.compactMap { element -> (element: Any, frame: CGRect)? in
                guard let item = element as? UIAccessibilityElement else { return nil }
                return (item, item.accessibilityFrameInContainerSpace)
            } + (previewButton.isHidden ? [] : [(element: previewButton as Any, frame: previewButton.frame)])
                + targets.filter { !footerIDs.contains($0.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "") ?? "") }
                .map { (element: $0 as Any, frame: $0.frame) }
            accessibilityElements = positioned.sorted {
                abs($0.frame.minY - $1.frame.minY) < 1 ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
            }.map(\.element) + targets.filter { footerIDs.contains($0.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "") ?? "") }
        } else {
            accessibilityElements = elements + (previewButton.isHidden ? [] : [previewButton]) + targets
        }
        setNeedsDisplay()
    }
    private var usesTelevisionReadingOrder: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }
    private func rebuild() {
        pageLayout = nil
        tvActivation.reset()
        onPageChanged?()
        if isAccessibilityElement {
            // Keep the artwork visible and the controls out of the focus order.
            #if os(tvOS)
            readingStops.forEach { $0.removeFromSuperview() }
            readingStops.removeAll()
            readingFrames.removeAll()
            #endif
            targets.forEach { $0.removeFromSuperview() }
            targets.removeAll()
            accessibilityElements = nil
            setNeedsLayout()
            setNeedsDisplay()
            return
        }
        let page = displayedPage
        let actions = page.rows + page.orderedFooter
        let available = actions + page.listTools + (globalNavigation?.actions ?? []) + (settingsTabs?.actions ?? [])
        #if os(tvOS)
        let keepsReading = focusedID?.hasPrefix("reading.") == true && !page.details.isEmpty
        #else
        let keepsReading = false
        #endif
        if !keepsReading && !available.contains(where: { $0.id == focusedID && $0.enabled }) {
            focusedID = actions.first(where: { $0.enabled && $0.id == page.preferredInitialActionID })?.id
                ?? actions.first(where: { $0.enabled && $0.title.uppercased() == L10n.text("CANCEL").uppercased() })?.id
                ?? actions.first(where: { $0.primary && $0.enabled })?.id
                ?? actions.first(where: \.enabled)?.id
        }
        #if os(tvOS)
        let visibleFocus = UIFocusSystem(for: self)?.focusedItem as? UIButton
        highlighted = visibleFocus.flatMap { targets.contains($0) ? $0.accessibilityIdentifier : nil }
            .map { String($0.dropFirst("menu.".count)) }
        #else
        highlighted = focusedID
        #endif
        let existing = Dictionary(uniqueKeysWithValues: targets.compactMap { button in
            button.accessibilityIdentifier.map { ($0, button) }
        })
        let retained = Set(actions.map { "menu." + $0.id })
        targets.filter { !retained.contains($0.accessibilityIdentifier ?? "") }.forEach { $0.removeFromSuperview() }
        targets = (page.rows + page.orderedFooter).map { action in
            let identifier = "menu." + action.id
            let button = existing[identifier] ?? MobileFocusButton(type: .custom)
            button.accessibilityLabel = action.title
            button.accessibilityHint = actionHelp[action.id]
                ?? (action.enabled && action.downloadProgress != nil ? L10n.text("Cancel download") : nil)
            button.accessibilityIdentifier = identifier
            button.accessibilityValue = action.downloadProgress?.value
                ?? action.toggleValue.map { $0 ? L10n.text("On") : L10n.text("Off") }
            button.accessibilityTraits = action.selected ? [.button, .selected] : .button
            if !action.enabled { button.accessibilityTraits.insert(.notEnabled) }
            button.isEnabled = action.enabled
            (button as? MobileAccessibleFocusButton)?.onAccessibilityFocus = { [weak self] in self?.focusMenuButton($0) }
            #if os(tvOS)
            if let focusButton = button as? MobileFocusButton {
                focusButton.drawsFocus = false
                focusButton.onSelectBegan = { [weak self] in self?.tvActivation.observeSelectBegan() }
                focusButton.onHold = action.id.hasPrefix("player.") || action.id == Self.ownerToolsHoldID ? { [weak self] in
                    guard let self, !self.requiresNeutralActivation || self.tvActivation.consume() else { return }
                    if let onHoldAction = self.onHoldAction { onHoldAction(action.id) } else { self.dispatch(action.id) }
                } : nil
                if action.id.hasPrefix("player.") {
                    button.accessibilityHint = L10n.text("Hold to edit player")
                    button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: L10n.text("Edit player")) { [weak self] _ in
                        self?.onHoldAction?(action.id); return true
                    }]
                } else { button.accessibilityCustomActions = nil }
            }
            #endif
            if existing[identifier] != nil { return button }
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                #if os(tvOS)
                guard !self.requiresNeutralActivation || self.tvActivation.consume() else { return }
                #endif
                self.dispatch(action.id)
            }, for: .gameActivation)
            button.addAction(UIAction { [weak self] _ in
                self?.highlighted = action.id; self?.setNeedsDisplay()
            }, for: .touchDown)
            button.addAction(UIAction { [weak self] _ in
                self?.highlighted = nil; self?.setNeedsDisplay()
            }, for: [.touchUpInside, .touchCancel, .touchUpOutside])
            #if os(iOS) || os(visionOS)
            if action.id == Self.ownerToolsHoldID {
                // Recognising the hold cancels the button's touch, so the tap action does not also run.
                button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(ownerToolsHeld(_:))))
            }
            #endif
            addSubview(button)
            return button
        }
        setNeedsLayout()
        setNeedsDisplay()
        #if os(tvOS)
        setNeedsFocusUpdate()
        #endif
    }
    #if os(iOS) || os(visionOS)
    @objc private func ownerToolsHeld(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, (recognizer.view as? UIControl)?.isEnabled == true else { return }
        highlighted = nil; setNeedsDisplay()
        // A canvas without a hold handler treats the hold as an ordinary activation.
        if let onHoldAction { onHoldAction(Self.ownerToolsHoldID) } else { dispatch(Self.ownerToolsHoldID) }
    }
    #endif
    private func textElement(_ frame: CGRect) -> MobileMenuTextElement {
        let element = MobileMenuTextElement(accessibilityContainer: self)
        element.onFocus = { [weak self] in self?.revealContent(frame) }
        return element
    }
    private func focusMenuButton(_ button: UIButton) {
        guard !button.isHidden, targets.contains(button) || button === previewButton else { return }
        revealAction(button)
        guard button.isEnabled else { return }
        focusedID = button === previewButton ? displayedPage.previewAction?.id
            : button.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "")
        highlighted = focusedID
        setNeedsDisplay()
    }
    private func revealAction(_ button: UIButton) {
        let id = button.accessibilityIdentifier?.replacingOccurrences(of: "menu.", with: "")
        if page.pause != nil, page.footer.contains(where: { $0.id == id }) { return }
        revealContent(button.frame)
    }
    private func revealContent(_ target: CGRect) {
        guard let scroll = superview as? UIScrollView else { return }
        var frame = target.insetBy(dx: 0, dy: -8)
        if page.pause != nil { frame.size.height += pauseShelfShield.bounds.height }
        let scrollFrame = convert(frame, to: scroll)
        if let menuScroll = scroll as? MobileMenuScrollView { menuScroll.reveal(scrollFrame) }
        else { scroll.scrollRectToVisible(scrollFrame, animated: false) }
        setNeedsLayout()
    }
    func moveFocus(_ offset: Int) {
        let enabled = focusableActions
        guard !enabled.isEmpty else { return }
        let current = enabled.firstIndex { $0.id == focusedID }
        let index = current.map { ($0 + offset + enabled.count) % enabled.count } ?? 0
        focusedID = enabled[index].id
        highlighted = focusedID
        if let target = targets.first(where: { $0.accessibilityIdentifier == "menu." + focusedID! }) {
            revealAction(target)
        }
        #if os(tvOS)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        #endif
        UIAccessibility.post(notification: .layoutChanged, argument: targets.first { $0.accessibilityIdentifier == "menu." + focusedID! })
        setNeedsDisplay()
    }
    func focusAction(_ id: String) {
        #if os(tvOS)
        if let stop = readingStops.first(where: { $0.accessibilityIdentifier == id }) {
            focusedID = id
            revealContent(stop.frame)
            setNeedsFocusUpdate()
            return
        }
        #endif
        guard focusableActions.contains(where: { $0.id == id }) else { return }
        focusedID = id; highlighted = id
        if let target = targets.first(where: { $0.accessibilityIdentifier == "menu." + id }) {
            revealAction(target)
            if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .layoutChanged, argument: target) }
        }
        #if os(tvOS)
        setNeedsFocusUpdate()
        #endif
        setNeedsDisplay()
    }
    func activateFocused() {
        #if os(tvOS)
        if let focused = UIFocusSystem(for: self)?.focusedItem as? UIView {
            if focused is MobileMenuReadingStop { return }
            if let control = focused as? UIControl, let id = control.accessibilityIdentifier,
               (focusableActions.contains { $0.id == id || "menu." + $0.id == id } || control === previewButton) {
                _ = control.accessibilityActivate()
                return
            }
        }
        if focusedID?.hasPrefix("reading.") == true { return }
        #endif
        if let focusedID, settingsTabs?.actions.contains(where: { $0.id == focusedID }) == true {
            settingsTabs?.activate(focusedID)
            return
        }
        if let focusedID, globalNavigation?.actions.contains(where: { $0.id == focusedID }) == true {
            globalNavigation?.activate(focusedID)
            return
        }
        if let focusedID, listTools?.isHidden == false, listTools?.actions.contains(where: { $0.id == focusedID }) == true {
            listTools?.activate(focusedID)
            return
        }
        let page = displayedPage
        let actions = page.rows + page.orderedFooter
        guard let action = actions.first(where: { $0.id == focusedID && $0.enabled })
                ?? actions.first(where: { $0.primary && $0.enabled }) else { return }
        dispatch(action.id)
    }
    private func dispatch(_ id: String) {
        focusedID = id
        onAction?(id)
    }
    func scrollInput(delta: CGFloat) {
        guard let scroll = superview as? UIScrollView else { return }
        let minimum = -scroll.adjustedContentInset.top
        let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(maximum, max(minimum, scroll.contentOffset.y + delta))), animated: false)
    }
    func goBack() {
        if let action = page.backAction {
            onAction?(action.id)
        }
    }
    override func draw(_ rect: CGRect) {
        // Never invent a second layout while painting. The completed layout also owns
        // the touch and accessibility targets, and must exist before anything is drawn.
        layoutIfNeeded()
        guard let context = UIGraphicsGetCurrentContext(), let layout = pageLayout,
              renderedBounds == bounds else { return }
        let page = displayedPage
        let scale = renderedScale
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: scale, y: scale)
        #if os(tvOS)
        let fullButtonFocus = true
        let reduceFlashes = MobileTVFocusReflection.reduceFlashes
        let previewFocused = previewButton.isFocused
        let highlighted = previewFocused ? nil : self.highlighted
        #else
        let fullButtonFocus = false
        let reduceFlashes = false
        let previewFocused = false
        let highlighted = self.highlighted
        #endif
        guard let typography = MobileGameArt.typography else {
            if !showsStaticHeading { MobilePixelText.draw(page.title, in: layout.heading, palette: .green) }
            MobilePixelText.draw(page.subtitle, in: layout.subtitle)
            if let heading = layout.libraryHeading { MobilePixelText.draw(L10n.text("Levels"), in: heading, palette: .green) }
            if let progress = page.resultProgress, !layout.resultProgress.isEmpty {
                progress.draw(in: layout.resultProgress, typography: nil, context: context)
            }
            let footerIDs = Set(page.footer.map(\.id))
            let shelfTop = page.pause == nil ? nil : layout.targets.first(where: { footerIDs.contains($0.action.id) }).map { $0.frame.minY - 8 }
            if let shelfTop {
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(CGRect(x: 0, y: shelfTop, width: layout.size.width,
                                    height: max(0, layout.size.height - shelfTop)))
            }
            for (title, frame) in layout.rowHeadings where shelfTop.map({ frame.maxY <= $0 }) ?? true {
                MobilePixelText.draw(title, in: frame, palette: .green)
            }
            for target in layout.targets where !target.frame.isEmpty {
                context.saveGState()
                defer { context.restoreGState() }
                if let shelfTop, !footerIDs.contains(target.action.id) {
                    guard target.frame.minY < shelfTop else { continue }
                    context.clip(to: CGRect(x: 0, y: 0, width: layout.size.width, height: max(0, shelfTop)))
                }
                let shape = MobileSystemRegions.controlShape(in: self)
                GameStoneArt.draw(in: context, frame: target.frame,
                    selected: target.action.primary && target.action.downloadProgress == nil, pixel: 1, shape: shape,
                    focused: fullButtonFocus && target.action.enabled && target.action.id == highlighted,
                    television: fullButtonFocus, reduceFlashes: reduceFlashes)
                if let progress = target.action.downloadProgress {
                    GameStoneArt.drawProgress(progress.fraction, in: context, frame: target.frame, pixel: 1, shape: shape)
                }
                MobilePixelText.draw(target.action.downloadProgress?.title ?? target.action.title, in: target.frame.insetBy(dx: 24, dy: 2))
                if target.action.selected {
                    context.setFillColor(CGColor(srgbRed: 0.45, green: 1, blue: 0.10, alpha: 1))
                    context.fill(CGRect(x: target.frame.minX + 16, y: target.frame.maxY - 5,
                                        width: max(0, target.frame.width - 32), height: 2))
                }
            }
            return
        }
        var renderedPage = page
        if showsStaticHeading { renderedPage.title = ""; renderedPage.titleRuns = [] }
        GameFrontEnd.draw(renderedPage, layout: layout, typography: typography, preview: preview,
                         previewSource: previewSource, highlighted: highlighted, portraits: Self.portraits,
                         fillsCanvas: !(page.home && boxesHome), shape: MobileSystemRegions.controlShape(in: self),
                         drawsBackdrop: !usesMenuBackdrop, fullButtonFocus: fullButtonFocus, previewFocused: previewFocused,
                         reduceFlashes: reduceFlashes, in: context)
        if let resultStars, !layout.preview.isEmpty {
            let preview = layout.preview
            let pixel: CGFloat = preview.width >= 400 ? 3 : 2
            let width = 3 * 11 * pixel + 2 * 8
            let origin = CGPoint(x: preview.midX - width / 2, y: preview.maxY - 9 * pixel - 10)
            context.setFillColor(CGColor(gray: 0, alpha: 0.8))
            context.fill(CGRect(x: origin.x - 6, y: origin.y - 6, width: width + 12, height: 9 * pixel + 12))
            for index in 0..<3 {
                let stamp = stampedStar == index + 1
                GameStarArt.draw(at: CGPoint(x: origin.x + CGFloat(index) * (11 * pixel + 8) - (stamp ? 2 : 0), y: origin.y - (stamp ? 2 : 0)),
                    earned: index < resultStars && index < revealedStars, size: pixel + (stamp ? 0.4 : 0), context: context)
            }
        }
        if let id = hoveredActionID, let detail = actionHelp[id],
           let target = layout.targets.first(where: { $0.action.id == id }) {
            let visible = (superview as? UIScrollView).map {
                CGRect(origin: $0.contentOffset, size: $0.bounds.size).applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
            } ?? CGRect(origin: .zero, size: layout.size)
            let width = min(680, visible.width - 24)
            let height = GameTextLayout.height(detail, width: width - 48) + 48
            let above = target.frame.minY - height - 8
            let y = above >= visible.minY + 8 ? above : target.frame.maxY + 8
            let frame = CGRect(x: visible.midX - width / 2, y: y, width: width, height: height)
            GameDisplayArt.draw(in: context, frame: frame, pixel: 2, shape: MobileSystemRegions.controlShape(in: self))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(frame.insetBy(dx: 8, dy: 8))
            GameTextLayout.draw(detail, in: frame.insetBy(dx: 24, dy: 24), typography: typography, alignment: .left, context: context)
        }
    }
}
#endif
