import Foundation
import LemmingsAppCore
import NxlvKit
import Testing

struct RescueContentIdentityTests {
    @Test func campaignProofsAlsoMatchTheEmptyPracticeListInMacSaves() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let proofs = try #require(TrolleyBundledProofs.load(from: root.appendingPathComponent("Resources/Trolley")))
        let maxima = proofs.maxima
        let campaign = proofs.catalogue.levels.compactMap(\.conditions).filter { $0.gameID == "lemmings2" }
        #expect(!campaign.isEmpty)
        for c in campaign {
            func live(_ list: String = "", practice: Bool = false, gold: String? = nil) -> TrolleyConditions {
                var modifiers = c.modifiers
                modifiers["practice"] = String(practice)
                modifiers["practiceSkills"] = list
                if let gold { modifiers["goldRequirement"] = gold }
                return TrolleyConditions(gameID: c.gameID, packID: c.packID, levelID: c.levelID,
                    levelFingerprint: c.levelFingerprint, rulesetVersion: c.rulesetVersion, physicsMode: c.physicsMode,
                    population: c.population, rescueRequirement: c.rescueRequirement, startingSkills: c.startingSkills,
                    timeLimitSeconds: c.timeLimitSeconds, modifiers: modifiers, rewindPolicy: c.rewindPolicy)
            }
            let proof = try #require(proofs.maximum(for: c))
            #expect(proofs.maximum(for: live()) == proof)
            for assisted in [true, false] {
                #expect(maxima[live().comparisonID(assisted: assisted)] == proof)
                #expect(maxima[c.comparisonID(assisted: assisted)] == proof)
            }
            #expect(proofs.maximum(for: live("17,19")) == nil)
            #expect(proofs.maximum(for: live(practice: true)) == nil)
            #expect(proofs.maximum(for: live(gold: "9999")) == nil)
        }
    }

    @Test func publishedTargetsMatchOwnedSequelData() throws {
        struct Audit: Decodable {
            struct Level: Decodable {
                struct Conditions: Decodable {
                    let gameID: String
                    let levelFingerprint: String
                }
                let conditions: Conditions
            }
            let levels: [Level]
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Documentation/TrolleyVerification/audit.json"))
        let levels = try JSONDecoder().decode(Audit.self, from: data).levels
        for (game, raw) in [
            ("lemmings2", "f789602b5edcce7e19fc545c2f578c9c601eca8c074f4f44e3628f1d389969a0"),
            ("lemmings3", "6fa02e6684b586636f8096a75e890f4324efc13c50ce79bcb6032fde359763e5")
        ] {
            let targets = levels.filter { $0.conditions.gameID == game }
            let revision = OwnedContentIdentity.canonicalDirectoryRevision(raw: raw)
            #expect(!targets.isEmpty)
            #expect(targets.allSatisfy { $0.conditions.levelFingerprint.hasSuffix(":" + revision) })
            #expect(OwnedContentIdentity.canonicalDirectoryRevision(raw: raw + "0") == raw + "0")
        }
    }

    @Test func revisionSurvivesRelocationButRejectsChangedData() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let source = root.appendingPathComponent("original")
        let alias = root.appendingPathComponent("linked")
        try files.createDirectory(at: source.appendingPathComponent("levels"), withIntermediateDirectories: true)
        let level = source.appendingPathComponent("levels/01.dat")
        try Data([1]).write(to: level)
        try files.createSymbolicLink(at: alias, withDestinationURL: source)
        let revision = try #require(ClassicSourceRevision.directory(source))
        #expect(ClassicSourceRevision.directory(alias) == revision)
        try Data([2]).write(to: level)
        #expect(ClassicSourceRevision.directory(alias) != revision)
    }
}
