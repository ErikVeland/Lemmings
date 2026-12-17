import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileMusicContextTests {
    @Test func lemmings3UsesTheBundledModuleNamesForEveryLevel() throws {
        let rotations = [["classic1", "classic2", "classic3"], ["shadow1", "shadow2"], ["egypt1", "egypt2"]]
        for index in 0..<90 {
            let tracks = rotations[index / 30]
            let assignment = try #require(MobileMusicAssignment.sequel(identifier: "lemmings3/fixture", index: index))
            #expect(assignment.tune.track == tracks[(index % 30) % tracks.count])
            #expect(assignment.cycle == (index % 30) / tracks.count)
        }
    }

    @Test func onlyTheSameSoloJourneyCanKeepItsMusic() throws {
        let run = UUID()
        let first = MobileMusicContext(scorePosition: 0, isLearningJourney: true)
        let next = MobileMusicContext(scorePosition: 1, isFan: true, isLearningJourney: true)
        let owner = try #require(first.soloJourney(runID: run, profileID: "a", hotSeat: false))
        #expect(owner == next.soloJourney(runID: run, profileID: "a", hotSeat: false))
        #expect(owner != next.soloJourney(runID: UUID(), profileID: "a", hotSeat: false))
        #expect(owner != next.soloJourney(runID: run, profileID: "b", hotSeat: false))
        #expect(next.soloJourney(runID: run, profileID: "a", hotSeat: true) == nil)
        #expect(first.soloJourney(runID: nil, profileID: "a", hotSeat: false) == nil)
        #expect(MobileMusicContext().soloJourney(runID: run, profileID: "a", hotSeat: false) == nil)
    }

    @Test func sequelTribesPlayTheirOwnOpeningScoreBeforeTheWiderRotation() {
        let l2Opening = MobileMusicAssignment.sequel(identifier: "lemmings2/fixture", index: 10)
        let l2Next = MobileMusicAssignment.sequel(identifier: "lemmings2/fixture", index: 11)
        #expect(l2Opening?.tune.track == "beach")
        #expect(l2Opening?.showcaseIndex == nil)
        #expect(l2Next?.showcaseIndex == 9)
        #expect(MobileMusicAssignment.sequel(identifier: "lemmings2/fixture", index: 1)?.showcaseIndex == 0)
        let l3Opening = MobileMusicAssignment.sequel(identifier: "lemmings3/fixture", index: 31)
        let l3Next = MobileMusicAssignment.sequel(identifier: "lemmings3/fixture", index: 32)
        #expect(l3Opening?.tune.track == "shadow2")
        #expect(l3Opening?.showcaseIndex == nil)
        #expect(l3Next?.showcaseIndex == 30)
        #expect(MobileMusicAssignment.sequel(identifier: "lemmings3/fixture", index: 3)?.showcaseIndex == 0)
    }

    @Test func arrangementCyclesCountTheRealCampaignOccurrences() {
        var titles = (0..<35).map { "Level \($0)" }
        let tune = MobileMusicAssignment.tune(identifier: "lemmings-LEVEL-120/Fun/18", index: 17, title: titles[17])
        #expect(MobileMusicAssignment.cycle(tune: tune, index: 17, titles: titles, isFan: false) == 1)
        #expect(MobileMusicAssignment.cycle(tune: tune, index: 34, titles: titles, isFan: false) == 2)
        titles[0] = "A Beast of a level"
        #expect(MobileMusicAssignment.cycle(tune: tune, index: 17, titles: titles, isFan: false) == 0)
        #expect(MobileMusicAssignment.cycle(tune: tune, index: 17, titles: titles, isFan: true) == 1)
    }
    @Test func journeyContextRetainsItsFullScorePosition() {
        let context = MobileMusicContext(scorePosition: 20, titles: (0..<40).map { "Lesson \($0)" },
                                         isFan: true, isLearningJourney: true)
        let tune = MobileMusicAssignment.tune(identifier: "fan/lldb-547/revision/level.dat#0",
            index: context.scorePosition ?? 0, title: context.titles[20])
        #expect(tune.track == LevelMusicSelection.classic[3])
        #expect(MobileMusicAssignment.cycle(tune: tune, index: context.scorePosition ?? 0,
            titles: context.titles, isFan: context.isFan) == 1)
    }
}
