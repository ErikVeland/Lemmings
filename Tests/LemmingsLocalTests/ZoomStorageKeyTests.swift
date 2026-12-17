#if os(macOS)
import Foundation
import NxlvKit
import Testing
@testable import LemmingsLocal

@MainActor struct ZoomStorageKeyTests {
    @Test func reopenAndRemoveUseTheOriginalKey() throws {
        let name = "test.zoom.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let attempt = UUID()
        let key = "PrecisionZoom.v1.PAL"
        var ledger = PrecisionZoomLedger()
        ledger.start(attemptID: attempt)
        ledger.toggle(.superzoom, earnings: .init(superzoomUses: 2))
        let original = try JSONEncoder().encode(ledger)
        defaults.set(original, forKey: key)
        let zoom = PrecisionZoomController(defaults: defaults, earnings: { _ in .init(superzoomUses: 2) })
        zoom.start(attemptID: attempt, profileID: "PAL")
        #expect(zoom.active == .superzoom)
        #expect(zoom.remainingSuperzoom() == 1)
        #expect(defaults.data(forKey: key) == original)
        zoom.removeProfile("PAL")
        #expect(defaults.data(forKey: key) == nil)
    }
}
#endif
