import Foundation
import Testing
@testable import NxlvKit

/// Seeded generator so weighted-shuffle checks are repeatable.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct SoundtrackFavouritesTests {
    private func catalogue() throws -> SoundtrackCatalogue {
        let variant: (String, String, String) -> [String: String] = { id, port, remix in
            ["id": id, "path": id + ".m4a", "port": port, "quality": "chip-render",
             "remix": remix, "confidence": "documented", "sourcePath": id + ".m4a"]
        }
        let level: (String, [[String: String]]) -> [String: Any] = { id, variants in
            ["id": id, "game": "classic", "title": id, "role": "level", "variants": variants]
        }
        let tracks: [[String: Any]] = [
            level("classic.tim1", [variant("tim1", "amiga", "original")]),
            level("classic.doggie", [variant("doggie", "amiga", "original")]),
            level("classic.neutral", [variant("neutral", "amiga", "original")]),
            level("classic.cancan", [variant("cancan-amiga", "amiga", "original"),
                                     variant("cancan-arcade", "arcade", "original")]),
            level("lemmings2.medieval", [variant("medieval", "amiga", "original"),
                                         variant("medieval-remix", "amiga", "amigamer")])]
        return try SoundtrackCatalogue(data: JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "tracks": tracks]))
    }

    private func leaders(_ catalogue: SoundtrackCatalogue, scope: SoundtrackCatalogue.ShuffleScope,
                         current: String, recent: [String] = [], runs: Int = 2000) -> [String: Int] {
        var generator = SeededGenerator(state: 7)
        let available = Set(catalogue.tracks.flatMap(\.variants).map(\.path))
        var counts: [String: Int] = [:]
        for _ in 0..<runs {
            let order = catalogue.shuffledVariants(currentPath: current, scope: scope, availablePaths: available,
                                                   recentTrackIDs: recent, using: &generator)
            #expect(Set(order.map(\.path)) == available.subtracting([current]))
            counts[order[0].id, default: 0] += 1
        }
        return counts
    }

    @Test func favouriteCompositionsLeadMoreOften() throws {
        let counts = leaders(try catalogue(), scope: .allTracks, current: "medieval.m4a")
        #expect(counts["tim1", default: 0] > counts["neutral", default: 0] * 2)
        #expect(counts["neutral", default: 0] > counts["doggie", default: 0])
        #expect(counts["doggie", default: 0] > 0)
    }

    @Test func recentCompositionsStayBehindFreshOnes() throws {
        let catalogue = try catalogue()
        var generator = SeededGenerator(state: 11)
        let available = Set(catalogue.tracks.flatMap(\.variants).map(\.path))
        for _ in 0..<200 {
            let order = catalogue.shuffledVariants(currentPath: "neutral.m4a", scope: .allTracks,
                availablePaths: available, recentTrackIDs: ["classic.tim1"], using: &generator)
            let tim1 = order.firstIndex { $0.id == "tim1" }!
            #expect(order[..<tim1].allSatisfy { $0.id != "neutral" })
            #expect(order[(tim1 + 1)...].allSatisfy { $0.id == "neutral" })
        }
    }

    @Test func favouriteVersionsLeadWithinAComposition() throws {
        let catalogue = try catalogue()
        let cancan = catalogue.track(id: "classic.cancan")!.variants
        #expect(SoundtrackFavourites.weight(trackID: "classic.cancan", variant: cancan[1]) == 3)
        #expect(SoundtrackFavourites.weight(trackID: "classic.cancan", variant: cancan[0]) == 1)
        let medieval = catalogue.track(id: "lemmings2.medieval")!.variants
        #expect(SoundtrackFavourites.weight(trackID: "lemmings2.medieval", variant: medieval[1]) == 3)
        #expect(SoundtrackFavourites.weight(trackID: "lemmings2.medieval", variant: medieval[0]) == 1)
    }

    @Test func everyWeightedTrackExistsInTheBundledCatalogue() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Music/catalogue.json")
        let bundled = try SoundtrackCatalogue(data: Data(contentsOf: url))
        for id in Set(SoundtrackFavourites.trackWeights.keys).union(SoundtrackFavourites.versionWeights.keys) {
            #expect(bundled.track(id: id)?.role == "level", "Unknown or non-level favourite: \(id)")
        }
    }
}
