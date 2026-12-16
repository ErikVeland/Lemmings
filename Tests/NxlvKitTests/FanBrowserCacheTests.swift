import Foundation
import Testing
@testable import NxlvKit

struct FanBrowserCacheTests {
    @Test func rebuildsOnlyWhenGroupingInputsChange() {
        let a = FanLevelOrganisation.Pack(id: "a", title: "Golden", creator: "Sam")
        let b = FanLevelOrganisation.Pack(id: "b", title: "First")
        var browser = FanLevelOrganisation.Browser()
        let packs = [a, b]
        for _ in 0..<10 {
            #expect(browser.root(packs, query: "", credits: [:]) == FanLevelOrganisation.guide(packs))
        }
        #expect(browser.builds == 1)
        #expect(browser.root(packs, query: "Sam", credits: [:]).packIDs == ["a"])
        #expect(browser.root(packs, query: "Sam", credits: ["b": "Sam"]).packIDs == ["b", "a"])
        #expect(browser.root([b], query: "", credits: [:]).packIDs == ["b"])
        #expect(browser.root(packs, query: "", credits: [:]).packIDs == ["b", "a"])
        let renamed = FanLevelOrganisation.Pack(id: "a", title: "Alpha")
        #expect(browser.root([renamed, b], query: "", credits: [:]).packIDs == ["a", "b"])
        #expect(browser.root(packs, query: "") == FanLevelOrganisation.library(packs))
        let other = Locale(identifier: Locale.current.identifier == "nb_NO" ? "en_CA" : "nb_NO")
        _ = browser.root(packs, query: "", locale: other)
        #expect(browser.builds == 8)
    }
}
