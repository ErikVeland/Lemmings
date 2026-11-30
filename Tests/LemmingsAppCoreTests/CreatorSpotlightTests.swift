import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

struct CreatorSpotlightTests {
    @Test func publishesOneCreatorPerMonthAndKeepsTheArchive() {
        #expect(CreatorSpotlight.published(in: 202611).isEmpty)
        #expect(CreatorSpotlight.published(in: 202612).map(\.creator) == ["namida"])
        #expect(CreatorSpotlight.published(in: 202701).map(\.creator) == ["mobius", "namida"])
        #expect(CreatorSpotlight.published(in: 202702).map(\.creator) == ["mobius", "namida"])
    }

    @Test func spotlightReferencesMatchTheOriginalFanArchives() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Content/LevelPacks")
        let manifest = source.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Progression/bundled-playable-exclusions.json")
        let scope = try BundledPlayableScope(directory: source, manifest: Data(contentsOf: manifest))
        let archives = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        for issue in CreatorSpotlight.published(in: 202701) {
            #expect(issue.levels.count >= 10)
            #expect(Set(issue.levels.map(\.identity)).count == issue.levels.count)
            for level in issue.levels {
                let archive = try #require(archives.first { ClassicFanPack.catalogueID($0) == level.packID })
                let pack = try ClassicFanPack(url: archive)
                #expect(pack.fingerprint == level.archiveSHA256)
                #expect(scope.entries(in: pack).contains { $0.key == level.key })
            }
        }
    }
}
