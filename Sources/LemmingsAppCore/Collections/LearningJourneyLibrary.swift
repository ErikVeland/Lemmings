import Foundation
import NxlvKit

/// The bundled learning journey. Both values are read once from the resources of the running app.
public enum LearningJourneyLibrary {
    struct Exclusion: Decodable { let identity: LevelCatalogueIdentity }
    public static let excludedIdentities: Set<LevelCatalogueIdentity> = excludedIdentities(storage: .current())
    public static let journey: LearningJourney? = journey(storage: .current())

    public static func excludedIdentities(storage: AppStorage) -> Set<LevelCatalogueIdentity> {
        let url = storage.resources.appendingPathComponent("Progression/exclusions.json")
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([Exclusion].self, from: data) else { return [] }
        return Set(rows.map(\.identity))
    }

    public static func journey(storage: AppStorage) -> LearningJourney? {
        let url = storage.resources.appendingPathComponent("Progression/learning.json")
        guard let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(LearningJourney.self, from: data),
              value.placementPolicy == LearningJourney.communityPlacementPolicy else { return nil }
        return try? value.excluding(excludedIdentities(storage: storage)).validated()
    }
}

extension LevelSequenceRun {
    /// Skip a withdrawn lesson by source identity, not by its displayed position.
    public func removingExcludedJourneyLessons(_ excluded: Set<LevelCatalogueIdentity>) throws -> Self? {
        guard source == .playlist(LearningJourney.playlistID), !excluded.isEmpty else { return self }
        let kept = entries.enumerated().filter { !excluded.contains($0.element.identity) }
        guard kept.count != entries.count else { return self }
        guard !kept.isEmpty else { return nil }
        let next = kept.firstIndex { $0.offset >= currentIndex } ?? kept.count - 1
        return try Self(id: id, source: source, pool: pool,
            entries: kept.map(\.element), currentIndex: next, seed: seed,
            algorithm: algorithm, createdAt: createdAt)
    }
}

extension JourneySessionSnapshot {
    public func removingExcludedJourneyLessons(_ excluded: Set<LevelCatalogueIdentity>) throws -> Self {
        var result = self
        result.run = try run?.removingExcludedJourneyLessons(excluded)
        return result
    }
}
