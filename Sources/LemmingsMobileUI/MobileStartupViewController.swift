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
    private let checkingHome = MobileMenuCanvas()
    private let loadingIntro = MobileLoadingIntro()
    private var content: UIViewController?
    private var startupTask: Task<Void, Never>?
    nonisolated(unsafe) private var firstFrameLink: CADisplayLink?
    private var hasSubmittedFrame = false
    #if os(iOS) || os(visionOS)
    private var pendingDeskClock = false
    #endif

    #if os(iOS) || os(visionOS)
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    #endif
    override var preferredFocusEnvironments: [any UIFocusEnvironment] { content.map { [$0] } ?? [] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkingHome.backgroundColor = .clear
        checkingHome.isOpaque = false
        checkingHome.usesMenuBackdrop = true
        checkingHome.isUserInteractionEnabled = false
        // Expose one status, not duplicate disabled live menu buttons.
        checkingHome.isAccessibilityElement = true
        checkingHome.page = MobileHomeArt.checkingGameFilesPage()
        checkingHome.accessibilityLabel = checkingHome.page.title + ". " + checkingHome.page.subtitle
        checkingHome.accessibilityIdentifier = "startup.checkingGameFiles"
        checkingHome.accessibilityTraits = .staticText
        view.addSubview(checkingHome)
        #if os(visionOS)
        startLoading()
        #endif
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if checkingHome.superview != nil {
            let region = MobileSystemRegions.menuFrame(in: view)
            #if os(tvOS)
            checkingHome.boxesHome = true
            #else
            checkingHome.boxesHome = UIDevice.current.userInterfaceIdiom == .pad
                || MobileSystemRegions.isFoldable(in: view) || min(view.bounds.width, view.bounds.height) >= 700
            #endif
            let size = checkingHome.size(width: region.width, minimumHeight: region.height)
            checkingHome.frame = CGRect(origin: region.origin, size: size)
        }
        content?.view.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        loadingIntro.resume()
        guard startupTask == nil, content == nil, firstFrameLink == nil else { return }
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
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        loadingIntro.suspend()
    }

    private func startLoading() {
        loadingIntro.start(in: view, configuration: configuration, message: "", behind: checkingHome,
                           honoursStaticHomeScreen: true, settings: { MobileSettings.current(from: .standard) }) { [weak self] in
            self?.content == nil
        }
        startupTask = Task { [weak self] in
            #if DEBUG
            if let delay = Int64(ProcessInfo.processInfo.environment["LEMMINGS_TEST_SLOW_STARTUP"] ?? ""), delay > 0 {
                do { try await Task.sleep(for: .seconds(min(25, max(5, delay)))) } catch { return }
            }
            #endif
            let restored = await Task.detached(priority: .userInitiated) {
                Result { try MobileResourceAccess.restoredBundleURL() }
            }.value
            guard let self, !Task.isCancelled else { return }
            let resourceNotice: String?
            do {
                try GameResources.activate(bundleURL: try restored.get())
                checkingHome.setNeedsDisplay()
                resourceNotice = nil
            } catch {
                resourceNotice = error.localizedDescription
            }
            MobileLixArtwork.activate()
            MobileWidgetResources.publish()
            let support = try? FileManager.default.url(for: MobileStorage.localDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: false)
            let catalogue = await MobileCatalogueLoader().load(resources: GameResources.resourceURL, support: support,
                sequelStore: .standard())
            guard !Task.isCancelled else { return }
            loadingIntro.stop(restoreMenuMusic: false)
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
            checkingHome.removeFromSuperview()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            #if os(iOS) || os(visionOS)
            if pendingDeskClock { openDeskClock() }
            if let id = pendingCommunityPlaylist { openCommunityPlaylist(id) }
            #endif
        }
    }

    #if os(iOS) || os(visionOS)
    private var pendingCommunityPlaylist: UUID?

    func openCommunityPlaylist(_ id: UUID) {
        guard let library = content as? MobileLibraryViewController else {
            pendingCommunityPlaylist = id
            return
        }
        pendingCommunityPlaylist = nil
        library.loadViewIfNeeded()
        library.openCommunityPlaylistLink(id)
    }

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

#endif
