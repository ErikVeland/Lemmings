import Foundation
import LemmingsAppCore
@testable import LemmingsMobileCore
import NxlvKit
import Testing

struct LevelVerificationPolicyTests {
    @Test func provenanceAndEnginePolicyDoNotInferProofFromLoadedContent() {
        let bundled = URL(fileURLWithPath: "/fixture/Shipped/LevelPacks")
        let local = URL(fileURLWithPath: "/fixture/Imported/LevelPacks")
        #expect(LevelVerificationPolicy.classicFan(archive: bundled.appendingPathComponent("test.zip"), bundledFolder: bundled) == .playable)
        #expect(LevelVerificationPolicy.classicFan(archive: local.appendingPathComponent("test.zip"), bundledFolder: bundled) == .unverified)
        #expect(LevelVerificationPolicy.classic(isShipped: true, canonicalAlias: nil) == .complete)
        #expect(LevelVerificationPolicy.classic(isShipped: false, canonicalAlias: nil) == .unverified)
        #expect(LevelVerificationPolicy.campaign(engine: .lemmings2) == .complete)
        #expect(LevelVerificationPolicy.campaign(engine: .lemmings3) == .beta)
        #expect(LevelVerificationPolicy.campaign(engine: .neolemmix) == .complete)
        #expect(LevelVerificationPolicy.sequelFan(engine: .lemmings2) == .unverified)
    }

    @Test func classicFanRecoveryRequiresTheActualPackAndEmbeddedRevision() {
        func matches(_ game: String, _ pack: String, _ level: String) -> Bool {
            FanProgressAddress.classic(conditions(game, pack, level, "fixture"),
                catalogueID: "lldb-123", archiveName: "123.zip", entryKey: "Fun/first.lvl#-1",
                archiveRevisionPrefix: "goodrevision")
        }
        #expect(matches("fan", "123.zip", "Fun/first.lvl:whole-file"))
        #expect(matches("fan", "lldb-123", "fan/lldb-123/goodrevision/Fun/first.lvl#-1"))
        #expect(!matches("fan", "lldb-123", "fan/lldb-123/oldrevision/Fun/first.lvl#-1"))
        #expect(!matches("lemmings", "lldb-123", "Fun/first.lvl:whole-file"))
    }

    @Test func sequelAliasesNeedMemberEvidenceAndSurviveOnlyProvenReordering() {
        let address = FanProgressAddress.Sequel(engine: .lemmings3, packID: "pack", path: "levels/third.dat",
            entryFingerprint: "exact-member", index: 2, mobileFingerprint: "mobile-exact")
        #expect(address.matches(conditions("lemmings3", "pack", "levels/third.dat", "exact-member:desktop")))
        #expect(address.matches(conditions("lemmings3", "pack", "0", "mobile-exact")))
        #expect(!address.matches(conditions("lemmings3", "pack", "2", "old-content")))
        #expect(!address.matches(conditions("lemmings3", "pack", "levels/third.dat", "modified-member:desktop")))
        #expect(!address.matches(conditions("lemmings2", "pack", "0", "mobile-exact")))
    }

    private func conditions(_ game: String, _ pack: String, _ level: String, _ fingerprint: String) -> TrolleyConditions {
        .init(gameID: game, packID: pack, levelID: level, levelFingerprint: fingerprint,
              rulesetVersion: "fixture", physicsMode: "fixture", population: 10, rescueRequirement: 5,
              startingSkills: [:], timeLimitSeconds: 90)
    }
}
