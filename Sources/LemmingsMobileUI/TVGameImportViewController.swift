#if os(tvOS)
import LemmingsGameArt
import NxlvKit
import UIKit

/**
 * Pairs a local browser with the TV without a game-data host or player account.
 */
@MainActor final class TVGameImportViewController: UIViewController {
    private let importDirectory: @Sendable (URL) throws -> Void
    private let helperURL: URL?
    private let onImported: @MainActor () -> Void
    private let canvas = MobileMenuCanvas()
    private let scroll = MobileMenuScrollView()
    private var address: URL?
    private let observers = MobileNotificationObserverBag()
    private var server: TVGameImportServer?

    init(importDirectory: @escaping @Sendable (URL) throws -> Void, helperURL: URL?,
         onImported: @escaping @MainActor () -> Void) {
        self.importDirectory = importDirectory
        self.helperURL = helperURL
        self.onImported = onImported
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(scroll)
        scroll.addSubview(canvas)
        canvas.requiresNeutralActivation = true
        canvas.onAction = { [weak self] id in
            if id == "restart" { self?.startTransfer() }
            else { self?.dismiss(animated: true) }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.server?.stop()
                self?.showFailure(L10n.text("Transfer paused. Choose a new address."))
            }
        })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if server == nil { startTransfer() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        server?.stop()
        server = nil
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { [canvas] }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) { dismiss(animated: true); return }
        super.pressesBegan(presses, with: event)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.setViewportFrame(view.safeAreaLayoutGuide.layoutFrame)
        let size = canvas.size(width: scroll.bounds.width, minimumHeight: scroll.bounds.height)
        canvas.frame = CGRect(origin: .zero, size: size)
        scroll.contentSize = size
        scroll.isScrollEnabled = size.height > scroll.bounds.height + 0.5
    }

    private func startTransfer() {
        server?.stop()
        address = nil
        show(L10n.text("Starting"))
        let next = TVGameImportServer(importDirectory: importDirectory, helperURL: helperURL)
        server = next
        next.onState = { [weak self, weak next] state in
            guard let self, let next, self.server === next else { return }
            switch state {
            case let .ready(url):
                self.address = url
                self.show(L10n.text("Scan or open this address on a phone or computer"))
            case let .receiving(bytes):
                self.show(L10n.text("Received \(bytes / 1_024) KB"))
            case .validating:
                self.show(L10n.text("Checking game files"))
            case let .failed(message):
                self.showFailure(message)
            }
        }
        next.onImported = { [weak self, weak next] in
            guard let self, let next, self.server === next else { return }
            self.dismiss(animated: true, completion: self.onImported)
        }
        next.start()
    }

    private func showFailure(_ message: String) {
        address = nil
        show(message, canRestart: true)
    }

    private func show(_ status: String, canRestart: Bool = false) {
        let actions: [GameFrontEnd.Action] = canRestart ? [.init("restart", L10n.text("New address"), primary: true)] : []
        let previousPreview = canvas.page.preview
        canvas.page = MobileTVTransferArt.page(title: L10n.text("Import owned games"), status: status,
            address: address, actions: actions)
        if previousPreview != canvas.page.preview {
            canvas.preview = address.flatMap { MobileTVTransferArt.qrCode(for: $0) }
        }
        view.setNeedsLayout()
        if canRestart {
            view.layoutIfNeeded()
            canvas.focusAction("restart")
            setNeedsFocusUpdate()
        }
    }
}
#endif
