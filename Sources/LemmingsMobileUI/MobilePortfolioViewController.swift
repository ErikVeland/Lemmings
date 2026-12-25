#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit

/// Native, focusable catalogue; Apple TV uses a scannable App Store code.
@MainActor final class MobilePortfolioViewController: UIViewController {
    private let stack = UIStackView()
    private let apps = PortfolioApp.others(currentID: PortfolioApp.currentID())

    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(tvOS)
        view.backgroundColor = .black
        #else
        view.backgroundColor = .systemBackground
        #endif
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
        showList()
    }

    private func clear() {
        for subview in stack.arrangedSubviews { stack.removeArrangedSubview(subview); subview.removeFromSuperview() }
    }

    private func label(_ text: String, heading: Bool = false) {
        let label = UILabel()
        label.text = text
        #if os(tvOS)
        label.textColor = .white
        #endif
        label.font = .preferredFont(forTextStyle: heading ? .title1 : .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        if heading { label.accessibilityTraits.insert(.header) }
        stack.addArrangedSubview(label)
    }

    private func button(_ title: String, id: String, action: @escaping @MainActor () -> Void) {
        var configuration = UIButton.Configuration.bordered()
        configuration.title = title
        configuration.titleAlignment = .leading
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityIdentifier = id
        button.accessibilityLabel = title
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        stack.addArrangedSubview(button)
    }

    private func showList() {
        clear()
        label(L10n.text("More Apps"), heading: true)
        for app in apps {
            button(app.label, id: "portfolio.app." + app.id) { [weak self] in self?.open(app) }
        }
        button(L10n.text("Back"), id: "portfolio.back") { [weak self] in self?.dismiss(animated: true) }
    }

    private func open(_ app: PortfolioApp) {
        #if os(tvOS)
        showCode(app)
        #else
        UIApplication.shared.open(app.url, options: [:]) { [weak self] opened in
            guard !opened else { return }
            Task { @MainActor [weak self] in self?.showCode(app) }
        }
        #endif
    }

    private func showCode(_ app: PortfolioApp) {
        clear()
        label(app.name, heading: true)
        label(app.platforms)
        if let image = GameSupport.qrCode(for: app.url) {
            let view = UIImageView(image: UIImage(cgImage: image))
            view.contentMode = .scaleAspectFit
            view.layer.magnificationFilter = .nearest
            view.heightAnchor.constraint(equalToConstant: 240).isActive = true
            view.isAccessibilityElement = true
            view.accessibilityLabel = app.name + " · " + app.url.absoluteString
            stack.addArrangedSubview(view)
        }
        label(app.url.absoluteString)
        button(L10n.text("Back"), id: "portfolio.list") { [weak self] in self?.showList() }
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }
}
#endif
