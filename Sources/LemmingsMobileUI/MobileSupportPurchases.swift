#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsGameArt
import NxlvKit
import StoreKit
import UIKit

@MainActor final class MobileSupportPurchases {
    private typealias Offer = SupportPurchaseEntitlements.Offer
    let entitlements = SupportPurchaseEntitlements()
    private var products: [String: Product] = [:]
    private var isBusy = false
    private var status = ""
    #if os(iOS) || os(visionOS)
    private var pendingOffer: Offer?
    #endif
    var onChange: (() -> Void)?
    var isSubscriber: Bool { entitlements.isSubscriber }
    private var hasCoffee: Bool { entitlements.hasCoffee }

    init() {
        entitlements.onChange = { [weak self] in
            guard let self else { return }
            #if os(iOS) || os(visionOS)
            if self.pendingOffer == .coffee && self.hasCoffee || self.pendingOffer == .monthly && self.isSubscriber {
                self.pendingOffer = nil
                self.status = ""
            }
            #endif
            self.onChange?()
        }
    }

    var homeAction: GameFrontEnd.Action {
        GameSupport.purchaseAction(earned: hasCoffee, subscriber: isSubscriber)
    }

    var page: GameFrontEnd.Page {
        var rows: [GameFrontEnd.Action] = []
        var details: [String] = []
        var footer: [GameFrontEnd.Action] = [
            .init("support.back", L10n.text("Back"), backNavigation: true),
            .init("support.restore", L10n.text("Restore purchases"), enabled: !isBusy)
        ]
        let postcard = SupportPostcard()
        #if os(iOS) || os(visionOS)
        if let coffee = products[Offer.coffee.id], !hasCoffee {
            rows.append(.init("support.coffee", L10n.text("Buy a coffee · \(coffee.displayPrice)"),
                              enabled: !isBusy, primary: true))
            details.append(L10n.text("Buy a Coffee: Get a gold mug on Home and have your name added to the supporter credits if you opt in."))
        }
        if let monthly = products[Offer.monthly.id], !isSubscriber {
            rows.append(.init("support.monthly", L10n.text("Subscribe · \(monthly.displayPrice) per month"),
                              enabled: !isBusy, primary: rows.isEmpty))
            details.append(L10n.text("Monthly Support: Get a new postcard each month and have your name added to the supporter credits if you opt in."))
            details.append(L10n.text("The subscription renews until you cancel."))
        }
        if rows.contains(where: { $0.id == "support.coffee" || $0.id == "support.monthly" }) || hasCoffee || isSubscriber {
            details.append(L10n.text("To opt in after purchase, email \(GameSupport.creditsEmail) with the name you want listed."))
        }
        if !isBusy && products.isEmpty {
            rows.append(.init("support.reload", L10n.text("Try again"), primary: true))
        }
        if products[Offer.monthly.id] != nil || isSubscriber {
            footer.append(.init("support.terms", L10n.text("Terms of Use")))
            footer.append(.init("support.privacy", L10n.text("Privacy")))
        }
        if isSubscriber {
            footer.append(.init("support.manage", L10n.text("Manage subscription"), enabled: !isBusy))
        }
        #else
        if !hasCoffee && !isSubscriber {
            details.append(L10n.text("Support purchases are available on iPhone and iPad."))
        }
        #endif
        if hasCoffee { details.append(L10n.text("Thank you for the coffee.")) }
        var page = GameFrontEnd.Page(title: L10n.text("Support"),
                     subtitle: isBusy ? L10n.text("Contacting the App Store…") : status,
                     rows: rows, details: details, footer: footer, preview: isSubscriber)
        if isSubscriber { page.title = L10n.text("Postcard · \(postcard.title)") }
        page.previewFitsImage = isSubscriber
        return page
    }

    #if os(iOS) || os(visionOS)
    func load() async {
        guard begin() else { return }
        defer { end() }
        await entitlements.refresh()
        do {
            let offers = Offer.allCases
            let available = try await Product.products(for: offers.map(\.id))
            products = Dictionary(uniqueKeysWithValues: available.compactMap { product in
                guard let offer = offers.first(where: { $0.id == product.id }), product.type == offer.type,
                      offer != .monthly || (product.subscription?.subscriptionPeriod.unit == .month
                          && product.subscription?.subscriptionPeriod.value == 1)
                else { return nil }
                return (product.id, product)
            })
        } catch {
            products = [:]
        }
        if products.isEmpty { status = L10n.text("Support purchases are unavailable in the App Store.") }
    }

    func buy(action: String, from presenter: UIViewController) async {
        let offer: Offer = action == "support.coffee" ? .coffee : .monthly
        guard let product = products[offer.id], !(offer == .coffee ? hasCoffee : isSubscriber), begin() else { return }
        defer { end() }
        do {
            #if os(visionOS)
            guard let scene = presenter.viewIfLoaded?.window?.windowScene else {
                status = L10n.text("Support purchases are unavailable in the App Store.")
                return
            }
            let purchase = try await product.purchase(confirmIn: scene)
            #else
            let purchase = try await product.purchase()
            #endif
            switch purchase {
            case let .success(.verified(transaction)):
                await entitlements.refresh()
                await transaction.finish()
            case .success(.unverified):
                status = L10n.text("The App Store could not verify this purchase.")
            case .pending:
                pendingOffer = offer
                status = L10n.text("The purchase is waiting for approval.")
            case .userCancelled:
                break
            @unknown default:
                status = L10n.text("The purchase could not be completed.")
            }
        } catch {
            status = L10n.text("The purchase could not be completed.")
        }
    }

    func manage(in scene: UIWindowScene) async {
        guard begin() else { return }
        defer { end() }
        do {
            try await AppStore.showManageSubscriptions(in: scene)
            await entitlements.refresh()
        } catch {
            status = L10n.text("The App Store could not open your subscriptions.")
        }
    }
    #endif

    func restore() async {
        guard begin() else { return }
        defer { end() }
        do {
            try await entitlements.restore()
            if !hasCoffee && !isSubscriber { status = L10n.text("There are no support purchases to restore.") }
        } catch {
            status = L10n.text("The App Store could not restore purchases.")
        }
    }

    private func begin() -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        status = ""
        onChange?()
        return true
    }

    private func end() {
        isBusy = false
        onChange?()
    }
}
#endif
