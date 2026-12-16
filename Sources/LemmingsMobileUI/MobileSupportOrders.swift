import Foundation
import LemmingsGameArt
import NxlvKit

@MainActor final class MobileSupportOrders {
    typealias Offer = SupportPurchaseEntitlements.Offer
    enum Outcome { case approved, pending, cancelled, unverified }
    private let defaults: UserDefaults
    private var submitting = Set<Offer>()
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ offer: Offer) -> String { "mobile.pendingApproval." + offer.id }
    func isPending(_ offer: Offer) -> Bool { defaults.object(forKey: key(offer)) is Date }

    func resolve(_ offer: Offer, purchasedAt date: Date = .distantFuture) {
        guard let start = defaults.object(forKey: key(offer)) as? Date, date >= start else { return }
        defaults.removeObject(forKey: key(offer))
    }

    func submit(_ offer: Offer, owned: Bool, request: () async throws -> Outcome) async rethrows -> Outcome? {
        guard !owned, !isPending(offer), submitting.insert(offer).inserted else { return nil }
        defer { submitting.remove(offer) }
        let start = Date()
        let result = try await request()
        if result == .pending { defaults.set(start, forKey: key(offer)) }
        return result
    }

    func actions(prices: [Offer: String], owned: Set<Offer>, busy: Bool) -> [GameFrontEnd.Action] {
        var rows: [GameFrontEnd.Action] = []
        for offer in Offer.allCases where !owned.contains(offer) {
            if isPending(offer) {
                let status = L10n.text("Awaiting approval")
                let label = offer == .coffee ? L10n.text("Supporter mug") + " · " + status : L10n.text("Postcard · \(status)")
                rows.append(.init("support." + offer.rawValue, label, enabled: false))
                continue
            }
            guard let price = prices[offer] else { continue }
            let label = offer == .coffee ? L10n.text("Buy a coffee · \(price)") : L10n.text("Subscribe · \(price) per month")
            rows.append(.init("support." + offer.rawValue, label, enabled: !busy, primary: !rows.contains { $0.primary }))
        }
        return rows
    }
}
