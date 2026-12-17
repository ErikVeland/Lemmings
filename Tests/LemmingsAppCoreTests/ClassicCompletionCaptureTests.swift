import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

@MainActor struct ClassicCompletionCaptureTests {
    @Test func scopedWinsUseRankPositionsAndPreserveOriginalBytes() throws {
        let name = "test.capture.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let ranks = [ClassicRank(name: "Fun", levelIndices: [0, 2]), ClassicRank(name: "Wild", levelIndices: [1])]
        let key = "ClassicGameProgress.lemmings-LEVEL-3"
        let profile = "ArcadeProfile.PAL." + key
        let seat = "HotSeat.PARTY." + key
        func data(_ wins: [String]) throws -> Data {
            try JSONEncoder().encode(ClassicGameFlow.Progress(furthestReached: [:], passed: wins))
        }
        let soloBytes = try data(["Fun#1", "Gone#0", "Fun#7"])
        let seatBytes = try data(["Wild#0", "Wild#0"])
        defaults.set(soloBytes, forKey: profile)
        defaults.set(seatBytes, forKey: seat)
        defaults.set(try data(["Fun#0"]), forKey: key)
        func capture(_ player: String, _ session: String? = nil) -> GameProgressValue? {
            var snapshot = GameProgressPreferences()
            snapshot.captureClassicWins(defaults: defaults, profileID: player, sessionID: session,
                key: key, pack: "release/lemmings", ranks: ranks)
            return snapshot.values["cleared/release/lemmings"]
        }
        #expect(capture("PAL") == .completed([2]))
        #expect(capture("PAL", "PARTY") == .completed([1]))
        #expect(capture("PAL", "OTHER") == nil)
        #expect(capture(ArcadeProfile.legacyID) == .completed([0]))
        #expect(defaults.data(forKey: profile) == soloBytes)
        #expect(defaults.data(forKey: seat) == seatBytes)
    }
}
