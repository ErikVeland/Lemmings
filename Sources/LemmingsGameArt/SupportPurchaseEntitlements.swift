import Foundation
import StoreKit

@MainActor public final class SupportPurchaseEntitlements {
    public enum Offer: String, CaseIterable {
        case coffee, monthly

        public var id: String { "academy.glasscode.ultimatelemmix.support." + rawValue }
        public var type: Product.ProductType { self == .coffee ? .nonConsumable : .autoRenewable }
    }

    public private(set) var hasCoffee = false
    public private(set) var isSubscriber = false
    public var onChange: (() -> Void)?
    public var onVerifiedTransaction: ((Offer, Date) -> Void)?
    private var listener: Task<Void, Never>?
    private var refreshID = 0

    public init() {}

    deinit { listener?.cancel() }

    public func start() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                guard case let .verified(transaction) = update,
                      let offer = Offer.allCases.first(where: { $0.id == transaction.productID && $0.type == transaction.productType }) else { continue }
                await self.refresh()
                self.onVerifiedTransaction?(offer, transaction.purchaseDate)
                await transaction.finish()
            }
        }
        Task { await refresh() }
    }

    public func refresh() async {
        refreshID += 1
        let id = refreshID
        let coffee = await Self.hasEntitlement(for: .coffee)
        let subscriber = await Self.hasEntitlement(for: .monthly)
        guard id == refreshID, coffee != hasCoffee || subscriber != isSubscriber else { return }
        hasCoffee = coffee
        isSubscriber = subscriber
        onChange?()
    }

    public func restore() async throws {
        try await AppStore.sync()
        await refresh()
    }

    private static func hasEntitlement(for offer: Offer) async -> Bool {
        guard case let .verified(transaction)? = await Transaction.currentEntitlement(for: offer.id) else {
            return false
        }
        return transaction.productType == offer.type && transaction.revocationDate == nil
    }
}
