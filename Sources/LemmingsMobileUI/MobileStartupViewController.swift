#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

/// Keep disk-backed controllers and services out of the system's first-frame path.
@MainActor final class MobileStartupViewController: UIViewController {
    private let configuration: LemmingsMobileConfiguration
    #if os(visionOS)
    var makeSpatialPlayfield: ((MobileSpatialGame) -> UIViewController)?
    #endif
    init(configuration: LemmingsMobileConfiguration = .current) {
        self.configuration = configuration
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }
    private let logo = UIImageView(image: UIImage(named: "StartupLogo"))
    private let hourglass = MobileStartupHourglass()
    private let loadingIntro = MobileLoadingIntro()
    private var content: UIViewController?
    private var startupTask: Task<Void, Never>?
    nonisolated(unsafe) private var firstFrameLink: CADisplayLink?
    private var hasSubmittedFrame = false
    #if os(iOS) || os(visionOS)
    private var pendingDeskClock = false
    #endif

    #if os(iOS)
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    #endif
    override var preferredFocusEnvironments: [any UIFocusEnvironment] { content.map { [$0] } ?? [] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        #if os(iOS)
        if UIApplication.shared.alternateIconName == "RestoredIcon" { logo.image = nil }
        #endif
        logo.contentMode = .scaleAspectFit
        logo.isAccessibilityElement = false
        view.addSubview(logo)
        view.addSubview(hourglass)
        #if os(visionOS)
        // The SwiftUI-hosted window must not depend on UIKit display-link
        // delivery or appearance forwarding to start its offline resource load.
        hourglass.startAnimating()
        startLoading()
        #endif
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let layout = GameStartupArt.layout(in: view.bounds)
        logo.frame = layout.logo
        hourglass.frame = layout.hourglass
        content?.view.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if !os(visionOS)
        guard startupTask == nil, content == nil, firstFrameLink == nil else { return }
        hourglass.startAnimating()
        let target = MobileDisplayLinkTarget { [weak self] _ in
            guard let self else { return }
            // A display-link callback precedes submission. The following callback confirms
            // that the loading surface had a frame before any disk-backed construction.
            guard self.hasSubmittedFrame else { self.hasSubmittedFrame = true; return }
            self.firstFrameLink?.invalidate()
            self.firstFrameLink = nil
            self.startLoading()
        }
        let link = CADisplayLink(target: target, selector: #selector(MobileDisplayLinkTarget.frame(_:)))
        firstFrameLink = link
        link.add(to: .main, forMode: .common)
        #endif
    }

    private func startLoading() {
        guard startupTask == nil, content == nil else { return }
        hourglass.accessibilityLabel = L10n.text("Loading...")
        loadingIntro.start(in: view, configuration: configuration, message: L10n.text("Loading..."),
                           reduceMotion: UIAccessibility.isReduceMotionEnabled) { [weak self] in
            self?.startupTask != nil && self?.content == nil
        }
        startupTask = Task { [weak self] in
            let restored = await Task.detached(priority: .userInitiated) {
                Result { try MobileResourceAccess.restoredBundleURL() }
            }.value
            guard let self, !Task.isCancelled else { return }
            let resourceNotice: String?
            do {
                try GameResources.activate(bundleURL: try restored.get())
                if GameMenuLogo.usesRestoredArtwork, let image = MobileGameArt.typography?.menuLogo {
                    logo.image = UIImage(cgImage: image)
                }
                resourceNotice = nil
            } catch {
                resourceNotice = error.localizedDescription
            }
            MobileLixArtwork.activate()
            MobileWidgetResources.publish()
            let support = try? FileManager.default.url(for: MobileStorage.localDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: false)
            let catalogue = await MobileCatalogueLoader().load(resources: GameResources.resourceURL, support: support)
            guard !Task.isCancelled else { return }
            loadingIntro.stop()
            #if os(tvOS)
            let controller = MobileTVBootstrap(configuration: configuration)
            controller.catalogue = catalogue
            controller.resourceNotice = resourceNotice
            #else
            let controller = MobileLibraryViewController(configuration: configuration)
            controller.catalogue = catalogue
            if let resourceNotice { controller.notice = resourceNotice }
            #if os(visionOS)
            controller.makeSpatialPlayfield = makeSpatialPlayfield
            #endif
            #endif
            addChild(controller)
            controller.view.frame = view.bounds
            controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(controller.view)
            content = controller
            controller.didMove(toParent: self)
            logo.removeFromSuperview()
            hourglass.removeFromSuperview()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            #if os(iOS) || os(visionOS)
            if pendingDeskClock { openDeskClock() }
            #endif
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        loadingIntro.stop()
    }

    #if os(iOS) || os(visionOS)
    func openDeskClock() {
        guard let library = content as? MobileLibraryViewController else {
            pendingDeskClock = true
            return
        }
        pendingDeskClock = false
        library.loadViewIfNeeded()
        library.presentDeskClock(reason: .widget)
    }
    #endif

    deinit {
        firstFrameLink?.invalidate()
        startupTask?.cancel()
    }
}

@MainActor private final class MobileStartupHourglass: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = L10n.text("Loading...")
        accessibilityTraits = .updatesFrequently
    }

    required init?(coder: NSCoder) { nil }

    func startAnimating() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.35
        pulse.duration = 0.65
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        layer.add(pulse, forKey: "loading")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        GameStartupArt.drawHourglass(in: bounds, context: context)
    }
}
#endif
