import Foundation
import Testing

@testable import NxlvKit

struct ForumChallengeMixedCalendarTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"] != nil))
  @MainActor func entireCertifiedCandidatePoolRotatesWithoutReplacement() throws {
    let dir = URL(
      fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"]))
    func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
      try JSONDecoder().decode(type, from: Data(contentsOf: dir.appendingPathComponent(name)))
    }
    let classic = try load([ClassicForumChallengeEntry].self, "Classic-catalogue-v2.json").map(
      ForumChallengeVariant.classic)
    let l2 = try load([Lemmings2ForumChallengeEntry].self, "L2-catalogue-v1.json").map(
      ForumChallengeVariant.lemmings2)
    let neo = try load([NeoLemmixForumEntry].self, "Neo-catalogue-v1.json").map(
      ForumChallengeVariant.neoLemmix)
    let l3 = try load([Lemmings3ForumEntry].self, "Chronicles-app-native-v1.json").map(
      ForumChallengeVariant.chronicles)
    let all = classic + l2 + neo + l3
    let counts: [Int] = [classic.count, l2.count, neo.count, l3.count]
    #expect(counts == [99, 22, 10, 25])
    #expect(all.filter { $0.forumSource != nil }.count == 131)
    #expect(all.filter { $0.forumSource == nil }.count == 25)
    let entries = ForumChallengeVariant.interleaved(all)
    #expect(entries.count == 156)
    #expect(Set(entries.map(\.id)).count == 156)
    #expect(entries.prefix(4).map(\.engine) == [.classic, .lemmings2, .neoLemmix, .chronicles])
    let edition = "mixed-candidate-v1"
    let day = 20814
    let end = day + entries.count * 2
    let season = try ForumMixedSeason(
      edition: edition, firstUTCDay: day, endExclusiveUTCDay: end, orderedEntries: entries)
    let schedule = try ForumMixedCalendar(seasons: [season])
    let firstCycle = (day..<day + entries.count).compactMap { schedule.event(onUTC: $0) }
    #expect(Set(firstCycle.map(\.leaderboardID)).count == 156)
    #expect(firstCycle.map(\.variant) == entries)
    for index in entries.indices {
      #expect(
        schedule.event(onUTC: day + index + entries.count)?.variant == firstCycle[index].variant)
      #expect(
        schedule.event(onUTC: day + index + entries.count)?.leaderboardID
          != firstCycle[index].leaderboardID)
    }
    #expect(schedule.event(onUTC: day - 1) == nil)
    #expect(schedule.event(onUTC: end) == nil)
    let first = try #require(firstCycle.first)
    #expect(
      first.classicCalendar()?.scheduledEvent(onUTC: day)?.leaderboardID == first.leaderboardID)
    #expect(throws: ForumMixedCalendarError.invalidManifest) {
      try ForumMixedSeason(
        edition: "duplicate", firstUTCDay: end, endExclusiveUTCDay: end + 10,
        orderedEntries: [entries[0], entries[0]])
    }
    let follow = try ForumMixedSeason(
      edition: "next-candidate", firstUTCDay: end, endExclusiveUTCDay: end + entries.count,
      orderedEntries: entries.reversed())
    let extended = try schedule.appending(follow)
    #expect(extended.event(onUTC: day) == first)
    #expect(extended.event(onUTC: end)?.variant == entries.last)
    // Forum-only builds can omit app-native Chronicles equivalents without
    // losing or mislabeling any actually source-attributed candidate.
    let forumOnly = ForumChallengeVariant.interleaved(all.filter { $0.forumSource != nil })
    #expect(forumOnly.count == 131)
    #expect(forumOnly.prefix(3).map(\.engine) == [.classic, .lemmings2, .neoLemmix])
  }
}
