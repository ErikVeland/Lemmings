import Foundation
import Testing
@testable import LemmingsAppCore

struct PortfolioAppsTests {
    @Test func publishedCatalogue() {
        let ids = PortfolioApp.catalogue.map(\.id)
        #expect(Set(ids) == ["6836347807", "6842349614", "6832211854", "6760696150", "6844592293", "6841451496"])
        #expect(ids.count == Set(ids).count)
        #expect(PortfolioApp.catalogue.allSatisfy { $0.url.absoluteString == "https://apps.apple.com/app/id" + $0.id })
        #expect(PortfolioApp.catalogue.allSatisfy { !$0.platforms.isEmpty })
        for id in ids {
            #expect(PortfolioApp.others(currentID: id).count == 5)
            #expect(!PortfolioApp.others(currentID: id).contains(where: { $0.id == id }))
        }
    }

    @Test func separateARStoreIdentity() {
        let bundle = "academy.glasscode.ultimatelemmix.vision"
        #expect(PortfolioApp.currentID(bundleIdentifier: bundle) == "6842349614")
        #expect(PortfolioApp.currentID(bundleIdentifier: "academy.glasscode.ultimatelemmix") == "6836347807")
        #expect(DeveloperTipService.productID(for: bundle) == "academy.glasscode.ultimatelemmix.vision.support.tip")
        #expect(DeveloperTipService.productID(for: "academy.glasscode.ultimatelemmix") == "academy.glasscode.ultimatelemmix.tip")
    }
}
