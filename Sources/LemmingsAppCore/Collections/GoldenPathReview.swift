import Foundation

public struct GoldenPathAttempt: Sendable {
    public enum Outcome: Equatable, Sendable {
        case win, loss, deferredAfterPlay, preview, skipped
    }

    public let id: UUID
    public let manifestRevision: String
    public let slot: Int
    public let level: GoldenPathLevelRevision
    public let outcome: Outcome

    public init(id: UUID, manifestRevision: String, slot: Int, level: GoldenPathLevelRevision, outcome: Outcome) {
        self.id = id
        self.manifestRevision = manifestRevision
        self.slot = slot
        self.level = level
        self.outcome = outcome
    }
}

public enum GoldenPathReview {
    public enum Eligibility: Equatable, Sendable {
        case eligible(markerID: UUID), notPlayed, notAhead, unavailable
    }

    public static func eligibility(attempt: GoldenPathAttempt, marker: GoldenPathMarker?,
                                   route: GoldenPathRoute) -> Eligibility {
        switch attempt.outcome {
        case .preview, .skipped: return .notPlayed
        case .win, .loss, .deferredAfterPlay: break
        }
        guard let marker, marker.position.matches(route), attempt.manifestRevision == route.manifestRevision,
              (1...route.levels.count).contains(attempt.slot),
              attempt.level == route.levels[attempt.slot - 1] else { return .unavailable }
        guard let firstUncleared = marker.position.firstUnclearedSlot, attempt.slot > firstUncleared else {
            return .notAhead
        }
        return .eligible(markerID: marker.id)
    }
}
