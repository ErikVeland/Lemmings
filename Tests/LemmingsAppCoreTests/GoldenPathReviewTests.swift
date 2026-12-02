import Foundation
import LemmingsAppCore
import Testing

struct GoldenPathReviewTests {
    @Test(arguments: [GoldenPathAttempt.Outcome.win, .loss, .deferredAfterPlay, .preview, .skipped])
    func onlyPlayedAttemptsBeyondTheMarkerQualify(outcome: GoldenPathAttempt.Outcome) throws {
        let entries = try GoldenPathProgressTests.entries(81)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        let marker = GoldenPathMarker(id: UUID(), position: route.position(for: GoldenPathProgressTests.clears(entries.prefix(79))),
            publishedAt: Date(timeIntervalSince1970: 10))
        let attempt = GoldenPathAttempt(id: UUID(), manifestRevision: "route-1", slot: 81, level: route.levels[80], outcome: outcome)
        let expected: GoldenPathReview.Eligibility = [.win, .loss, .deferredAfterPlay].contains(outcome)
            ? .eligible(markerID: marker.id) : .notPlayed
        #expect(GoldenPathReview.eligibility(attempt: attempt, marker: marker, route: route) == expected)
    }

    @Test func aVoteStaysTiedToTheEarlierMarkerAndExactLevel() throws {
        let entries = try GoldenPathProgressTests.entries(81)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        let marker = GoldenPathMarker(id: UUID(), position: route.position(for: GoldenPathProgressTests.clears(entries.prefix(79))),
            publishedAt: Date(timeIntervalSince1970: 10))
        let updated = GoldenPathMarker(id: UUID(), position: route.position(for: GoldenPathProgressTests.clears(entries.prefix(80))),
            publishedAt: Date(timeIntervalSince1970: 20))
        let firstUncleared = GoldenPathAttempt(id: UUID(), manifestRevision: "route-1", slot: 80, level: route.levels[79], outcome: .win)
        let ahead = GoldenPathAttempt(id: UUID(), manifestRevision: "route-1", slot: 81, level: route.levels[80], outcome: .loss)
        let wrongLevel = GoldenPathAttempt(id: UUID(), manifestRevision: "route-1", slot: 81, level: route.levels[79], outcome: .win)
        let wrongRules = GoldenPathAttempt(id: UUID(), manifestRevision: "route-1", slot: 81,
            level: .init(entry: entries[80], rulesRevision: "rules-2"), outcome: .win)
        #expect(GoldenPathReview.eligibility(attempt: firstUncleared, marker: marker, route: route) == .notAhead)
        #expect(GoldenPathReview.eligibility(attempt: ahead, marker: updated, route: route) == .notAhead)
        #expect(GoldenPathReview.eligibility(attempt: ahead, marker: marker, route: route) == .eligible(markerID: marker.id))
        #expect(GoldenPathReview.eligibility(attempt: wrongLevel, marker: marker, route: route) == .unavailable)
        #expect(GoldenPathReview.eligibility(attempt: wrongRules, marker: marker, route: route) == .unavailable)
        #expect(GoldenPathReview.eligibility(attempt: ahead, marker: nil, route: route) == .unavailable)
    }
}
