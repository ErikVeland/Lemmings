import Foundation
import LemmingsAppCore
import NxlvKit
import Testing

struct GoldenPathProgressTests {
    @Test func savedCardCountsOnlyWinsOnItsOwnPinnedQueue() throws {
        let entries = try Self.entries(5)
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: "learning-fixture", summary: "Fixture"), entries: Array(entries.prefix(4)), currentIndex: 3)
        var wins = LearningJourneyProgress()
        for index in [1, 2, 4] { wins.record(entries[index].identity, won: true) }
        #expect(SavedGoldenPathProgress.cleared(run: run, progress: wins) == 2)
        #expect(SavedGoldenPathProgress.cleared(run: run, progress: .init()) == 0)
        #expect(SavedGoldenPathProgress.cleared(run: nil, progress: .init()) == nil)
        #expect(run.currentIndex == 3)
    }

    @Test func deferredAndLaterClearedSlotsDoNotAdvanceTheComparison() throws {
        let entries = try Self.entries(4)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        var progress = LearningJourneyProgress()
        progress.record(entries[0].identity, won: true)
        progress.record(entries[1].identity, won: false)
        progress.record(entries[2].identity, won: true)
        let position = route.position(for: progress)
        #expect(position.consecutiveClears == 1)
        #expect(position.totalClears == 2)
        #expect(position.firstUnclearedSlot == 2)

        progress.record(entries[1].identity, won: true)
        #expect(route.position(for: progress).firstUnclearedSlot == 4)
        progress.record(entries[3].identity, won: true)
        #expect(route.position(for: progress).firstUnclearedSlot == nil)
    }

    @Test func comparesOnlyThroughTheExactSlotsBothPositionsNeed() throws {
        let entries = try Self.entries(4)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        let marker = GoldenPathMarker(id: UUID(), position: route.position(for: Self.clears(entries.prefix(1))),
            publishedAt: Date(timeIntervalSince1970: 10))
        #expect(GoldenPathProgress.compare(player: route.position(for: .init()), benchmark: marker) == .behind(1))
        #expect(GoldenPathProgress.compare(player: marker.position, benchmark: marker) == .even)
        #expect(GoldenPathProgress.compare(player: marker.position, benchmark: nil) == .unavailable)

        let changed = try Self.entries(4, revisedSlot: 4)
        let next = try #require(GoldenPathRoute(manifestRevision: "route-2", entries: changed, rulesRevision: "rules-1"))
        let shared = route.sharedPrefix(with: next)
        #expect(shared == 3)
        #expect(GoldenPathProgress.compare(player: next.position(for: Self.clears(changed.prefix(2))),
            benchmark: marker, sharedPrefix: shared) == .ahead(1))
        #expect(GoldenPathProgress.compare(player: next.position(for: Self.clears(changed.prefix(3))),
            benchmark: marker, sharedPrefix: shared) == .unavailable)

        let newRules = try #require(GoldenPathRoute(manifestRevision: "route-3", entries: entries, rulesRevision: "rules-2"))
        #expect(route.sharedPrefix(with: newRules) == 0)
        #expect(marker.publishedAt == Date(timeIntervalSince1970: 10))
    }

    @Test func invalidRemotePositionCannotProduceAComparison() throws {
        let data = Data(#"{"manifestRevision":"route-1","rulesRevision":"rules-1","slotCount":4,"consecutiveClears":99}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(GoldenPathPosition.self, from: data)
        }
    }

    @Test func markerTotalIsOptionalButCannotContradictTheRoute() throws {
        func decode(_ suffix: String) throws -> GoldenPathPosition {
            let json = "{\"manifestRevision\":\"route-1\",\"rulesRevision\":\"rules-1\",\"slotCount\":295,\"consecutiveClears\":0" + suffix + "}"
            return try JSONDecoder().decode(GoldenPathPosition.self, from: Data(json.utf8))
        }
        #expect(try decode("").totalClears == nil)
        let published = try decode(",\"totalClears\":74")
        #expect(published.totalClears == 74)
        #expect(published.firstUnclearedSlot == 1)
        #expect(try JSONDecoder().decode(GoldenPathPosition.self, from: JSONEncoder().encode(published)) == published)
        for count in [-1, 296] {
            #expect(throws: DecodingError.self) { try decode(",\"totalClears\":\(count)") }
        }
    }

    @Test func mapShowsOneComparisonAndDatesTheCachedCopy() throws {
        let entries = try Self.entries(4)
        let route = try #require(GoldenPathRoute(manifestRevision: "route-1", entries: entries, rulesRevision: "rules-1"))
        let marker = GoldenPathMarker(id: UUID(), position: route.position(for: Self.clears(entries.prefix(1))),
            publishedAt: Date(timeIntervalSince1970: 10))
        let position = route.position(for: Self.clears(entries.prefix(2)))
        let current = try #require(GoldenPathComparisonText.line(player: position, snapshot: .current(marker)))
        let cached = try #require(GoldenPathComparisonText.line(player: position, snapshot: .cached(marker)))
        #expect(current.contains("Erik & Uva"))
        #expect(!current.contains("\n"))
        #expect(cached.hasPrefix(current + "\n"))
        #expect(GoldenPathComparisonText.line(player: position, snapshot: .unavailable) == nil)
    }

    static func entries(_ count: Int, revisedSlot: Int? = nil) throws -> [LevelPlaylistEntry] {
        try (1...count).map { number in
            try .init(identity: .init(engine: .classic, packID: "fixture", levelID: "level-\(number)"),
                catalogueRevision: "catalogue", sourceRevision: number == revisedSlot ? "source-2" : "source-1",
                packNameSnapshot: "Fixture", levelNameSnapshot: "Lesson \(number)", levelNumberSnapshot: number)
        }
    }

    static func clears(_ entries: ArraySlice<LevelPlaylistEntry>) -> LearningJourneyProgress {
        var progress = LearningJourneyProgress()
        for entry in entries { progress.record(entry.identity, won: true) }
        return progress
    }
}
