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
    private let orders = MobileSupportOrders()
    private var owned: Set<Offer> {
        Set(Offer.allCases.filter { $0 == .coffee ? hasCoffee : isSubscriber })
    }
    #endif
    var onChange: (() -> Void)?
    var isSubscriber: Bool { entitlements.isSubscriber }
    private var hasCoffee: Bool { entitlements.hasCoffee }

    init() {
        #if os(iOS) || os(visionOS)
        entitlements.onVerifiedTransaction = { [weak self] offer, date in
            guard let self else { return }
            self.orders.resolve(offer, purchasedAt: date)
            self.onChange?()
        }
        #endif
        entitlements.onChange = { [weak self] in
            guard let self else { return }
            #if os(iOS) || os(visionOS)
            for offer in self.owned { self.orders.resolve(offer) }
            #endif
            self.onChange?()
        }
    }

    func homeAction(storeBuild: Bool) -> GameFrontEnd.Action? {
        guard storeBuild else { return nil }
        #if os(tvOS)
        // The TV can restore even before it has found an entitlement or a product.
        var action = GameSupport.purchaseAction(earned: hasCoffee, subscriber: isSubscriber)
        action.title = L10n.text("Support")
        return action
        #else
        // The Support destination can retry or restore even when products have not loaded.
        return GameSupport.purchaseAction(earned: hasCoffee, subscriber: isSubscriber)
        #endif
    }

    var page: GameFrontEnd.Page {
        var rows: [GameFrontEnd.Action] = []
        var details: [String] = []
        var footer: [GameFrontEnd.Action] = [
            .init("support.back", L10n.text("Back"), backNavigation: true)
        ]
        let postcard = SupportPostcard()
        #if os(iOS) || os(visionOS)
        footer.append(.init("support.restore", L10n.text("Restore purchases"), enabled: !isBusy))
        details.append(L10n.text("Buy a Coffee: one payment for a gold mug on Home."))
        details.append(L10n.text("Monthly Support: a new pixel-art postcard on Home each month. Renews until cancelled."))
        details.append(L10n.text("With either option, you can have your name in the supporter credits. After purchase, email \(GameSupport.creditsEmail) with the name you want listed."))
        var prices: [Offer: String] = [:]
        for offer in Offer.allCases { prices[offer] = products[offer.id]?.displayPrice }
        rows = orders.actions(prices: prices, owned: owned, busy: isBusy)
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
        rows.append(.init("support.restore", L10n.text("Restore purchases"), enabled: !isBusy, primary: true))
        if !hasCoffee && !isSubscriber {
            details.append(L10n.text("Support purchases are available on iPhone and iPad."))
        }
        #endif
        if hasCoffee { details.append(L10n.text("Thank you for the coffee.")) }
        var page = GameFrontEnd.Page(title: L10n.text("Support"),
                     subtitle: isBusy ? L10n.text("Contacting the App Store…") : status,
                     rows: rows, details: details, footer: footer, preview: isSubscriber)
        if isSubscriber { page.title = L10n.text("Postcard · \(postcard.title)") }
        #if os(iOS) || os(visionOS)
        page.reading = true
        page.listDetails = true
        #endif
        page.previewFitsImage = isSubscriber
        return page
    }

    #if os(iOS) || os(visionOS)
    private func reconcilePendingOrders() async {
        for offer in Offer.allCases where orders.isPending(offer) {
            if owned.contains(offer) {
                orders.resolve(offer)
            } else if case let .verified(transaction)? = await Transaction.latest(for: offer.id),
                      transaction.productType == offer.type,
                      transaction.revocationDate != nil || transaction.expirationDate.map({ $0 <= Date() }) == true {
                orders.resolve(offer, purchasedAt: transaction.purchaseDate)
            }
        }
    }

    func load() async {
        guard begin() else { return }
        defer { end() }
        await entitlements.refresh()
        await reconcilePendingOrders()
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

    func buy(action: String) async {
        guard let offer = Offer.allCases.first(where: { "support." + $0.rawValue == action }),
              let product = products[offer.id], !orders.isPending(offer), !owned.contains(offer), begin() else { return }
        defer { end() }
        do {
            let outcome = try await orders.submit(offer, owned: owned.contains(offer)) {
                #if os(visionOS)
                guard let scene = UIApplication.shared.connectedScenes.first(where: {
                    $0.activationState == .foregroundActive && $0 is UIWindowScene
                }) as? UIWindowScene else { throw StoreKitError.unknown }
                let result = try await product.purchase(confirmIn: scene)
                #else
                let result = try await product.purchase()
                #endif
                switch result {
                case let .success(.verified(transaction)):
                    guard transaction.productID == offer.id, transaction.productType == offer.type else { return .unverified }
                    await entitlements.refresh()
                    await transaction.finish()
                    return .approved
                case .success(.unverified): return .unverified
                case .pending: return .pending
                case .userCancelled: return .cancelled
                @unknown default: throw StoreKitError.unknown
                }
            }
            if owned.contains(offer) { orders.resolve(offer) }
            if outcome == .unverified { status = L10n.text("The App Store could not verify this purchase.") }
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
            #if os(iOS) || os(visionOS)
            await reconcilePendingOrders()
            #endif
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
