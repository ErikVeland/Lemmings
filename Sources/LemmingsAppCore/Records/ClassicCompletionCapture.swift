import Foundation
import NxlvKit

extension GameProgressPreferences {
    /// Use the same rank positions as classicProgress when exporting wins.
    @MainActor public mutating func captureClassicWins(defaults: UserDefaults, profileID: String,
        sessionID: String?, key: String, legacyKey: String? = nil, pack: String,
        ranks: @autoclosure () -> [ClassicRank]) {
        func read(_ base: String) -> Data? {
            let key = sessionID.map { "HotSeat.\($0).\(base)" } ?? ArcadeStore.progressKey(base, profileID: profileID)
            return defaults.data(forKey: key)
        }
        guard let data = read(key) ?? legacyKey.flatMap(read),
              let progress = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) else { return }
        let passed = Set(progress.passed)
        let indices = ranks().flatMap { rank in
            rank.levelIndices.enumerated().compactMap { position, index in
                passed.contains("\(rank.name)#\(position)") ? index : nil
            }
        }
        addCompleted(indices, pack: pack)
    }
}
