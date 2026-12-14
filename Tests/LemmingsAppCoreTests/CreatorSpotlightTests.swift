import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

struct CreatorSpotlightTests {
    private static var source: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Content/LevelPacks")
    }

    @Test func publishesOneIssuePerMonthAndKeepsTheArchive() {
        #expect(CreatorSpotlight.published(in: 202611).isEmpty)
        #expect(CreatorSpotlight.published(in: 202612).map(\.creator) == ["namida"])
        #expect(CreatorSpotlight.published(in: 202701).map(\.creator) == ["mobius", "namida"])
        let issues = CreatorSpotlight.published(in: 202702)
        #expect(issues.map(\.creator) == ["Pieuw & Dodochacalo", "mobius", "namida"])
        #expect(issues.first?.levels.count == 12)
        #expect(issues.first?.levels.allSatisfy { $0.identity.engine == .neolemmix } == true)
        for issue in issues {
            #expect(issue.levels.count >= 10)
            #expect(Set(issue.levels.map(\.identity)).count == issue.levels.count)
        }
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: source.path),
                   "Requires the local fan-pack mirror"))
    func spotlightReferencesMatchTheOriginalFanArchives() throws {
        let source = Self.source
        let manifest = source.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Progression/bundled-playable-exclusions.json")
        let scope = try BundledPlayableScope(directory: source, manifest: Data(contentsOf: manifest))
        let archives = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        for issue in CreatorSpotlight.published(in: 202701) {
            for level in issue.levels {
                let archive = try #require(archives.first { "fan:" + ClassicFanPack.catalogueID($0) == level.identity.packID })
                let pack = try ClassicFanPack(url: archive)
                #expect(pack.fingerprint == level.sourceRevision)
                #expect(scope.entries(in: pack).contains { $0.key == level.identity.levelID })
            }
        }
    }
}
