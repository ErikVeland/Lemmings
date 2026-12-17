import Foundation
import Testing
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
@testable import LemmingsMobileUI

struct MobileLevelDestinationTests {
    private let levels = (0..<4).map {
        MobileLevelSummary(index: $0, rank: "Test", number: $0 + 1, title: "Puzzle \($0)", packName: "Pack")
    }

    @Test func missingStylesRequireAnExplicitSelectionAndNeverCrossPacks() {
        let packs = [Array(levels.prefix(3)), [levels[3]]]
        let choices = MobileLevelDestinations(packs: packs, unavailable: [1])
        let page = CatalogueLevelArt.page(title: "Test", packs: choices.packs, cleared: [0],
            unavailable: choices.unavailable, query: "", filter: .all, editing: false, pageIndex: 0, status: "")
        #expect(page.rows.filter { !$0.enabled }.map(\.id) == ["catalogue.level.1"])
        #expect(choices.previews(levels).map(\.index) == [0, 2, 3])
        #expect(choices.following(0, terminal: .chooseLevel) == .chooseLevel)
        #expect(choices.following(2, terminal: .chooseLevel) == .chooseLevel)
        #expect(choices.following(3, terminal: .chooseLevel) == .chooseLevel)
        #expect(choices.following(0, terminal: .chooseLevel).title == NxlvKit.L10n.text("Choose level"))
        let intact = MobileLevelDestinations(packs: packs, unavailable: [])
        #expect(intact.following(0, terminal: .chooseLevel) == .level(1))
        #expect(intact.following(1, terminal: .chooseLevel) == .level(2))
    }

    @Test func filtersDoNotReorderWinsAndSequelTribesKeepTheirBoundaries() {
        let choices = MobileLevelDestinations(packs: [levels], unavailable: [2], sequelNext: { $0 == 0 ? 1 : nil })
        #expect(choices.previews([levels[0], levels[2], levels[3]]).map(\.index) == [0, 3])
        #expect(choices.following(0, terminal: .chooseLevel) == .level(1))
        #expect(choices.following(1, terminal: .chooseLevel) == .chooseLevel)
        let queue = MobileLevelDestinations(packs: [levels], unavailable: [])
        #expect(queue.following(3, terminal: .browseGames) == .browseGames)
        #expect(queue.following(3, terminal: .home) == .home)
        #expect(queue.following(3, terminal: .home).title == NxlvKit.L10n.text("Main menu"))
    }
}
