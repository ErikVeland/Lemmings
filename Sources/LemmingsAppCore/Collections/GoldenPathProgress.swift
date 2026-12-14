import Foundation
import NxlvKit

public struct GoldenPathLevelRevision: Equatable, Sendable {
    public let identity: LevelCatalogueIdentity
    public let sourceRevision: String
    public let rulesRevision: String

    public init(entry: LevelPlaylistEntry, rulesRevision: String) {
        identity = entry.identity
        sourceRevision = entry.sourceRevision
        self.rulesRevision = rulesRevision
    }
}

public struct GoldenPathRoute: Sendable {
    public let manifestRevision: String
    public let rulesRevision: String
    public let levels: [GoldenPathLevelRevision]

    public init?(manifestRevision: String, entries: [LevelPlaylistEntry], rulesRevision: String) {
        guard GoldenPathPosition.validRevision(manifestRevision), GoldenPathPosition.validRevision(rulesRevision),
              (1...LevelPlaylist.maximumEntries).contains(entries.count),
              Set(entries.map(\.identity)).count == entries.count else { return nil }
        self.manifestRevision = manifestRevision
        self.rulesRevision = rulesRevision
        levels = entries.map { .init(entry: $0, rulesRevision: rulesRevision) }
    }

    /// The caller supplies the selected save's completion records for this pinned route.
    public func position(for progress: LearningJourneyProgress) -> GoldenPathPosition {
        let total = levels.lazy.filter { progress.completed.contains($0.identity) }.count
        let consecutive = levels.prefix { progress.completed.contains($0.identity) }.count
        return GoldenPathPosition(route: self, consecutiveClears: consecutive, totalClears: total)
    }

    public func sharedPrefix(with other: Self) -> Int {
        zip(levels, other.levels).prefix { $0.0 == $0.1 }.count
    }
}

/// Summarises clears for a saved session, never its current slot.
public enum SavedGoldenPathProgress {
    public static func cleared(run: LevelSequenceRun?, progress: LearningJourneyProgress) -> Int? {
        let entries: [LevelPlaylistEntry]
        if let run, run.source == .playlist(LearningJourney.playlistID) {
            entries = run.entries
        } else if !progress.completed.isEmpty, let journey = LearningJourneyLibrary.journey {
            entries = journey.lessons.map(\.entry)
        } else {
            return nil
        }
        return Set(entries.map(\.identity)).intersection(progress.completed).count
    }

    public static func caption(_ cleared: Int?) -> String {
        let value = cleared.map { L10n.text("Levels cleared: \($0)") } ?? L10n.text("Unavailable")
        return L10n.text("Golden Path") + "  " + value
    }
}

public struct GoldenPathPosition: Codable, Equatable, Sendable {
    public let manifestRevision: String
    public let rulesRevision: String
    public let slotCount: Int
    public let consecutiveClears: Int
    /// Nil for markers published before the service recorded total clears.
    public let totalClears: Int?

    /// Slots count from one. A finished route has no uncleared slot.
    public var firstUnclearedSlot: Int? {
        consecutiveClears < slotCount ? consecutiveClears + 1 : nil
    }

    fileprivate init(route: GoldenPathRoute, consecutiveClears: Int, totalClears: Int) {
        manifestRevision = route.manifestRevision
        rulesRevision = route.rulesRevision
        slotCount = route.levels.count
        self.consecutiveClears = consecutiveClears
        self.totalClears = totalClears
    }

    private enum CodingKeys: String, CodingKey {
        case manifestRevision, rulesRevision, slotCount, consecutiveClears, totalClears
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        manifestRevision = try values.decode(String.self, forKey: .manifestRevision)
        rulesRevision = try values.decode(String.self, forKey: .rulesRevision)
        slotCount = try values.decode(Int.self, forKey: .slotCount)
        consecutiveClears = try values.decode(Int.self, forKey: .consecutiveClears)
        totalClears = try values.decodeIfPresent(Int.self, forKey: .totalClears)
        guard Self.validRevision(manifestRevision), Self.validRevision(rulesRevision),
              (1...LevelPlaylist.maximumEntries).contains(slotCount),
              (0...slotCount).contains(consecutiveClears),
              (consecutiveClears...slotCount).contains(totalClears ?? consecutiveClears) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "Invalid Golden Path position"))
        }
    }

    fileprivate static func validRevision(_ revision: String) -> Bool {
        !revision.isEmpty && revision.utf8.count <= LevelPlaylistEntry.maximumTextBytes
    }

    func matches(_ route: GoldenPathRoute) -> Bool {
        manifestRevision == route.manifestRevision && rulesRevision == route.rulesRevision && slotCount == route.levels.count
    }
}

public struct GoldenPathMarker: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let position: GoldenPathPosition
    public let publishedAt: Date

    public init(id: UUID, position: GoldenPathPosition, publishedAt: Date) {
        self.id = id
        self.position = position
        self.publishedAt = publishedAt
    }
}

public enum GoldenPathProgress {
    public enum Comparison: Equatable, Sendable {
        case ahead(Int), even, behind(Int), unavailable
    }

    /// Pass the exact common prefix of two known routes when their manifest revisions differ.
    public static func compare(player: GoldenPathPosition, benchmark: GoldenPathMarker?,
                               sharedPrefix: Int = 0) -> Comparison {
        guard let benchmark, player.rulesRevision == benchmark.position.rulesRevision else { return .unavailable }
        let other = benchmark.position
        if player.manifestRevision == other.manifestRevision {
            guard player.slotCount == other.slotCount else { return .unavailable }
        } else {
            let lastComparedSlot = max(player.firstUnclearedSlot ?? player.slotCount,
                other.firstUnclearedSlot ?? other.slotCount)
            guard sharedPrefix >= lastComparedSlot, sharedPrefix <= min(player.slotCount, other.slotCount) else {
                return .unavailable
            }
        }
        let difference = player.consecutiveClears - other.consecutiveClears
        if difference > 0 { return .ahead(difference) }
        if difference < 0 { return .behind(-difference) }
        return .even
    }
}
