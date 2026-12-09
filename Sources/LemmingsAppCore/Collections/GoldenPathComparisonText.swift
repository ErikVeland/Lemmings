import Foundation
import NxlvKit

public enum GoldenPathComparisonText {
    public static let playtesters = "Erik & Uva"
    public static func line(journey: LearningJourney, progress: LearningJourneyProgress,
                            snapshot: GoldenPathMarkerFeed.Snapshot) -> String? {
        guard let route = GoldenPathRoute(manifestRevision: journey.version,
            entries: journey.lessons.map(\.entry), rulesRevision: "classic-dos-v1") else { return nil }
        return line(player: route.position(for: progress), snapshot: snapshot)
    }

    public static func line(player: GoldenPathPosition, snapshot: GoldenPathMarkerFeed.Snapshot) -> String? {
        let marker: GoldenPathMarker
        let cached: Bool
        switch snapshot {
        case .current(let value): marker = value; cached = false
        case .cached(let value): marker = value; cached = true
        case .unavailable: return nil
        }
        let status: String
        switch GoldenPathProgress.compare(player: player, benchmark: marker) {
        case .ahead(let levels): status = L10n.text("\(levels) ahead of \(playtesters)")
        case .even: status = L10n.text("Even with \(playtesters)")
        case .behind(let levels): status = L10n.text("\(levels) behind \(playtesters)")
        case .unavailable: return nil
        }
        guard cached else { return status }
        return status + "\n" + marker.publishedAt.formatted(.dateTime.day().month(.abbreviated).year())
    }
}
