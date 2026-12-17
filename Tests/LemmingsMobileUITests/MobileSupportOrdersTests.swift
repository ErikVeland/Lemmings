import Foundation
import Testing
import LemmingsGameArt
import NxlvKit
@testable import LemmingsMobileUI

@MainActor struct MobileSupportOrdersTests {
    @Test func approvalsStaySeparateAcrossReloadRestoreAndRelaunch() async throws {
        let suite = "support-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var orders = MobileSupportOrders(defaults: defaults)
        var calls = 0
        let request = { calls += 1; return MobileSupportOrders.Outcome.pending }
        _ = await orders.submit(.coffee, owned: false, request: request)
        let prices: [MobileSupportOrders.Offer: String] = [.coffee: "$1.99", .monthly: "$4.99"]
        let rows = orders.actions(prices: prices, owned: [], busy: false)
        #expect(rows.filter(\.enabled).map(\.id) == ["support.monthly"])
        #expect(rows.filter(\.primary).map(\.id) == ["support.monthly"])
        #expect(rows.first?.title.contains(NxlvKit.L10n.text("Awaiting approval")) == true)
        _ = await orders.submit(.coffee, owned: false, request: request)
        _ = await orders.submit(.monthly, owned: false, request: request)
        orders = MobileSupportOrders(defaults: defaults)
        _ = await orders.submit(.coffee, owned: false, request: request)
        _ = await orders.submit(.monthly, owned: false, request: request)
        #expect(calls == 2)
        #expect(orders.actions(prices: [:], owned: [], busy: false).map(\.enabled) == [false, false])
        orders.resolve(.coffee, purchasedAt: .distantPast)
        #expect(orders.isPending(.coffee))
        orders.resolve(.coffee)
        #expect(!orders.isPending(.coffee))
        #expect(orders.isPending(.monthly))
        _ = await orders.submit(.coffee, owned: true, request: request)
        #expect(calls == 2)
        #expect(orders.actions(prices: prices, owned: [.coffee], busy: false).map(\.id) == ["support.monthly"])
        _ = await orders.submit(.coffee, owned: false) { .cancelled }
        #expect(!orders.isPending(.coffee))
        orders.resolve(.monthly)
        #expect(orders.actions(prices: prices, owned: [], busy: false).map(\.enabled) == [true, true])
    }
}
