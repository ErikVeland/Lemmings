import Foundation
import Testing
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
@testable import LemmingsMobileUI

struct MobileFirstRouteTests {
    @Test func televisionOffersTransferEvenWithAStoreConfiguration() {
        let tv = MobileAssetAcquisition(store: true, television: true)
        #expect(!tv.canDownload)
        for progress in [nil, .stalledPrimary] as [GameAssetPack.Progress?] {
            let rows = tv.actions(loading: false, progress: progress)
            #expect(rows.map(\.id) == ["import.resources"])
            #expect(rows.filter(\.primary).map(\.id) == ["import.resources"])
        }
        let phone = MobileAssetAcquisition(store: true, television: false)
        #expect(phone.canDownload)
        #expect(phone.actions(loading: false, progress: nil).map(\.id) == ["download.gameAssets", "import.resources"])
        #expect(phone.actions(loading: true, progress: .stalledPrimary).first?.id == "gameAssets.alternate")
        #expect(!MobileAssetAcquisition(store: false, television: false).canDownload)
    }

    @Test func firstPlayerCanPlayWithoutTypingAndStillRestore() {
        for text in ["", "李", "Ж", "ab2"] {
            let page = MobileCareerArt.firstPlayer(initials: text, portrait: 0, status: "", busy: false)
            #expect(page.rows.first { $0.id == "nameField" }?.title.contains(text == "ab2" ? "AB2" : "LEM") == true)
            #expect(page.rows.first { $0.id == "cloudSaves" }?.enabled == true)
            #expect(page.footer.filter { $0.primary && $0.enabled }.map(\.id) == ["firstPlay"])
        }
        let busy = MobileCareerArt.firstPlayer(initials: "", portrait: 0, status: "", busy: true)
        #expect((busy.rows + busy.footer).filter(\.enabled).isEmpty)
    }

    @Test func defaultNameKeepsTheOwnerAndSharingWaitsForAResult() throws {
        let suite = "first-play-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = MobileFirstPlay(defaults: defaults)
        let original = MobileProfiles()
        let player = first.profile(original, draft: "李", portrait: 3)
        let reopened = try JSONDecoder().decode(MobileProfiles.self, from: JSONEncoder().encode(player))
        #expect(original.active.name == "Player 1")
        #expect(reopened.active.name == "LEM")
        #expect(reopened.active.portrait == 3)
        #expect(reopened.players.map(\.id) == [original.activeID])
        #expect(first.profile(reopened, draft: "abc", portrait: 2).activeID == original.activeID)
        first.recordResult()
        #expect(!first.offerSharingOnHome(available: true, decided: false))
        first.deferSharing()
        #expect(!first.offerSharingOnHome(available: true, decided: false))
        let relaunched = MobileFirstPlay(defaults: defaults)
        relaunched.recordResult()
        #expect(relaunched.offerSharingOnHome(available: true, decided: false))
        #expect(relaunched.offerSharingOnHome(available: true, decided: false))
        #expect(!relaunched.offerSharingOnHome(available: true, decided: true))
        #expect(!relaunched.offerSharingOnHome(available: true, decided: false))
        first.deferSharing()
        first.recordResult()
        #expect(!first.offerSharingOnHome(available: true, decided: true))
    }
}
