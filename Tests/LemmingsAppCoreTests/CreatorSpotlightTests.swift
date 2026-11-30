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

    @Test func publishesOneCreatorPerMonthAndKeepsTheArchive() {
        #expect(CreatorSpotlight.published(in: 202611).isEmpty)
        #expect(CreatorSpotlight.published(in: 202612).map(\.creator) == ["namida"])
        #expect(CreatorSpotlight.published(in: 202701).map(\.creator) == ["mobius", "namida"])
        let issues = CreatorSpotlight.published(in: 202702)
        #expect(issues.map(\.creator) == ["mobius", "namida"])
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
                let archive = try #require(archives.first { ClassicFanPack.catalogueID($0) == level.packID })
                let pack = try ClassicFanPack(url: archive)
                #expect(pack.fingerprint == level.archiveSHA256)
                #expect(scope.entries(in: pack).contains { $0.key == level.key })
            }
        }
    }
}
