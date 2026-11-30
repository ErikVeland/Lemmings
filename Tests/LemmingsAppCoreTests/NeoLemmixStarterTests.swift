import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

struct NeoLemmixStarterTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ULTIMATE_LEMMIX_NEO_STARTER_RESOURCES"] != nil))
    func bundledIntroductionOpensEveryLevel() throws {
        let root = try #require(ProcessInfo.processInfo.environment["ULTIMATE_LEMMIX_NEO_STARTER_RESOURCES"])
        let resources = URL(fileURLWithPath: root)
        let starter = try #require(NeoLemmixStarter.pack(in: resources))
        #expect(starter.pack.levels.count == 120)
        #expect(starter.pack.author == "by IchoTolot")
        #expect(WeeklyRescue.starterPuzzles(in: resources).count == 4)
        for entry in starter.pack.levels {
            let styles = try #require(starter.stylesRoot(for: entry))
            let text = try String(contentsOf: entry.url, encoding: .utf8)
            let level = try #require(NxlvLevel(text: text))
            let resolution = NxlvStyleResolver(stylesRootURL: styles).resolve(level: level)
            let result = NxlvRenderer().render(level: level, resolution: resolution)
            let rendered = try #require(result.renderedLevel, Comment(rawValue: entry.title))
            #expect(resolution.isComplete, Comment(rawValue: entry.title))
            #expect(!result.hasErrors, Comment(rawValue: entry.title))
            #expect(NeoLemmixRules.unsupportedFeatures(level: level, renderedLevel: rendered).isEmpty,
                    Comment(rawValue: entry.title))
            _ = try NeoLemmixSimulation(level: level, renderedLevel: rendered)
        }
    }
}
