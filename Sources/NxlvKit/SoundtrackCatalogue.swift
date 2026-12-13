import Foundation

/// Composition identity is separate from its port, source fidelity and arrangement.
public struct SoundtrackCatalogue: Codable, Sendable {
    public static func interfaceTitle(_ identifier: String) -> String {
        switch identifier {
        case "Original": L10n.text("Original")
        case "Adaptive DJ": L10n.text("Adaptive DJ")
        case "Macintosh": L10n.text("Macintosh")
        default: identifier
        }
    }
    public enum ShuffleScope: String, Codable, CaseIterable, Sendable {
        case sameTrack, allTracks
        public var title: String { self == .sameTrack ? L10n.text("Versions of Level Music") : L10n.text("All tracks") }
    }
    public struct Variant: Codable, Equatable, Sendable {
        public let id: String
        public let path: String
        public let port: String
        public let quality: String
        public let remix: String
        public let confidence: String
        public let sourcePath: String
    }
    public struct Track: Codable, Sendable {
        public let id: String
        public let game: String
        public let title: String
        public let role: String
        public let variants: [Variant]
    }
    public let schemaVersion: Int
    public let tracks: [Track]

    public init(data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: data)
        guard schemaVersion == 1 else { throw CatalogueError.unsupportedVersion }
        let paths = tracks.flatMap(\.variants).map(\.path)
        guard Set(tracks.map(\.id)).count == tracks.count,
              Set(paths).count == paths.count,
              Set(tracks.flatMap(\.variants).map(\.id)).count == paths.count,
              paths.allSatisfy({ !$0.hasPrefix("/") && !$0.split(separator: "/").contains("..") })
        else { throw CatalogueError.invalidEntries }
    }
    private enum CatalogueError: Error { case unsupportedVersion, invalidEntries }

    public static func load(at root: URL) -> Self? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("catalogue.json")) else { return nil }
        return try? Self(data: data)
    }

    private init(schemaVersion: Int, tracks: [Track]) {
        self.schemaVersion = schemaVersion
        self.tracks = tracks
    }

    public static func merged(_ catalogues: [Self], availablePaths: Set<String>) -> Self? {
        guard let first = catalogues.first else { return nil }
        guard catalogues.count > 1 else { return first }
        var tracks = first.tracks
        var indices = Dictionary(uniqueKeysWithValues: tracks.enumerated().map { ($0.element.id, $0.offset) })
        for catalogue in catalogues.dropFirst() {
            for track in catalogue.tracks {
                guard let index = indices[track.id] else {
                    indices[track.id] = tracks.count
                    tracks.append(track)
                    continue
                }
                let template = tracks[index]
                var variants = template.variants
                for variant in track.variants {
                    if let existing = variants.firstIndex(where: { $0.id == variant.id || $0.path == variant.path }) {
                        if variants[existing].id == variant.id, !availablePaths.contains(variants[existing].path),
                           availablePaths.contains(variant.path) {
                            variants[existing] = variant
                        }
                    } else {
                        variants.append(variant)
                    }
                }
                tracks[index] = Track(id: template.id, game: template.game, title: template.title,
                                      role: template.role, variants: variants)
            }
        }
        var paths = Set<String>(), variantIDs = Set<String>()
        let distinct = tracks.map { track in
            let variants = track.variants.filter { variant in
                guard !paths.contains(variant.path), !variantIDs.contains(variant.id) else { return false }
                paths.insert(variant.path)
                variantIDs.insert(variant.id)
                return true
            }
            return Track(id: track.id, game: track.game, title: track.title, role: track.role, variants: variants)
        }
        return Self(schemaVersion: first.schemaVersion, tracks: distinct)
    }

    /// Preserved originals with a verified replacement must not enter playback.
    public var sourceOnlyPaths: Set<String> {
        let variants = tracks.flatMap(\.variants)
        return Set(variants.map(\.sourcePath)).subtracting(variants.map(\.path))
    }

    public func track(id: String) -> Track? { tracks.first { $0.id == id } }

    public func entry(path: String) -> (track: Track, variant: Variant)? {
        for track in tracks {
            if let variant = track.variants.first(where: { $0.path == path }) { return (track, variant) }
        }
        return nil
    }

    /// Manual shuffle uses playable themes and excludes the current recording and source-only files.
    public func shuffleCandidates(currentPath: String, scope: ShuffleScope, availablePaths: Set<String>, fallbackTrackID: String? = nil) -> [Variant] {
        let currentID = entry(path: currentPath)?.track.id ?? fallbackTrackID
        let playable = tracks.filter { ["level", "special", "seasonal"].contains($0.role) }
        let candidates = playable.flatMap(\.variants).filter {
            $0.path != currentPath && $0.confidence == "documented" && availablePaths.contains($0.path)
        }.sorted { $0.id < $1.id }
        guard scope == .sameTrack else { return candidates }
        guard let currentID else { return [] }
        let versions = Set(playable.first { $0.id == currentID }?.variants.map(\.id) ?? [])
        let sameTrack = candidates.filter { versions.contains($0.id) }
        // The main bundle has one version per theme. A manual request must still change the music.
        return sameTrack.isEmpty ? candidates : sameTrack
    }

    public func showcase(trackID: String, index: Int, availablePaths: Set<String>) -> Variant? {
        guard index >= 0, let assigned = track(id: trackID), assigned.role == "level" else { return nil }
        let playable = tracks.filter { track in
            track.role == "level" && track.variants.contains {
                $0.confidence == "documented" && availablePaths.contains($0.path)
            }
        }
        let games = Dictionary(grouping: playable, by: \.game)
        let gameOrder = games.keys.filter { $0 != assigned.game }.sorted() + [assigned.game]
        var rotation: [Track] = []
        let groups = gameOrder.compactMap { games[$0] }.map { group in
            group.sorted { lhs, rhs in
                let lhsHasModule = lhs.variants.contains { $0.quality == "native-module" }
                let rhsHasModule = rhs.variants.contains { $0.quality == "native-module" }
                if lhsHasModule != rhsHasModule { return !lhsHasModule }
                return lhs.id < rhs.id
            }
        }
        // Give each installed game a turn. Within each game, lead with its port-exclusive themes.
        for offset in 0..<(groups.map(\.count).max() ?? 0) {
            for group in groups where group.indices.contains(offset) { rotation.append(group[offset]) }
        }
        guard rotation.count > 1 else { return nil }
        let track = rotation[index % rotation.count]
        let firstCycle = track.variants.contains { $0.quality == "native-module" } ? 1 : 0
        return select(trackID: track.id, cycle: index / rotation.count + firstCycle, availablePaths: availablePaths)
    }

    public func shuffledVariants(currentPath: String, scope: ShuffleScope, availablePaths: Set<String>,
                                 fallbackTrackID: String? = nil, recentTrackIDs: [String] = []) -> [Variant] {
        var generator = SystemRandomNumberGenerator()
        return shuffledVariants(currentPath: currentPath, scope: scope, availablePaths: availablePaths,
                                fallbackTrackID: fallbackTrackID, recentTrackIDs: recentTrackIDs, using: &generator)
    }

    /// Community favourites come up sooner. Fresh compositions still lead recent ones.
    public func shuffledVariants<Generator: RandomNumberGenerator>(
        currentPath: String, scope: ShuffleScope, availablePaths: Set<String>,
        fallbackTrackID: String? = nil, recentTrackIDs: [String] = [], using generator: inout Generator
    ) -> [Variant] {
        let candidates = shuffleCandidates(currentPath: currentPath, scope: scope, availablePaths: availablePaths,
                                           fallbackTrackID: fallbackTrackID)
        let trackIDs = Dictionary(tracks.flatMap { track in track.variants.map { ($0.path, track.id) } },
                                  uniquingKeysWith: { first, _ in first })
        func versionOrder(_ versions: [Variant]) -> [Variant] {
            SoundtrackFavourites.weightedOrder(versions, weight: {
                SoundtrackFavourites.weight(trackID: trackIDs[$0.path] ?? "", variant: $0)
            }, using: &generator)
        }
        guard scope == .allTracks else { return versionOrder(candidates) }
        let byPath = Dictionary(uniqueKeysWithValues: candidates.map { ($0.path, $0) })
        let currentID = entry(path: currentPath)?.track.id ?? fallbackTrackID
        let groups = SoundtrackFavourites.weightedOrder(tracks.compactMap { track -> (id: String, versions: [Variant])? in
            let versions = track.variants.compactMap { byPath[$0.path] }
            return versions.isEmpty ? nil : (track.id, versions)
        }, weight: { SoundtrackFavourites.weight(trackID: $0.id) }, using: &generator)
        let recentlyPlayed = Set(recentTrackIDs)
        let fresh = groups.filter { $0.id != currentID && !recentlyPlayed.contains($0.id) }
        let recent = groups.filter { $0.id != currentID && recentlyPlayed.contains($0.id) }
        let current = groups.filter { $0.id == currentID }
        return (fresh + recent + current).flatMap { versionOrder($0.versions) }
    }

    /// First occurrence uses the original preferred port. Later score cycles visit
    /// other versions of this composition. Retries never advance the cycle.
    public func select(trackID: String, cycle: Int, preferredPort: String = "amiga",
                       availablePaths: Set<String>, includeAlternates: Bool = true) -> Variant? {
        guard let track = track(id: trackID), track.role != "unverified" else { return nil }
        let variants = track.variants.filter {
            $0.confidence == "documented" && availablePaths.contains($0.path)
        }.sorted { rank($0, preferredPort: preferredPort) < rank($1, preferredPort: preferredPort) }
        guard !variants.isEmpty else { return nil }
        // Menus, medals, endings and bonus tracks require explicit events.
        let canTravel = ["level", "special", "seasonal"].contains(track.role) && includeAlternates
        guard canTravel else { return variants[0] }
        // Introduce a port, a composer recording and a remix early enough to
        // hear them within a campaign. Then visit the remaining versions.
        var journey: [Variant] = []
        func append(_ variant: Variant?) {
            if let variant, !journey.contains(where: { $0.id == variant.id }) { journey.append(variant) }
        }
        append(variants.first)
        append(variants.first { $0.port != preferredPort && $0.remix == "original" })
        append(variants.first { $0.quality == "composer-recording" && $0.remix == "original" })
        append(variants.first { $0.remix != "original" })
        for variant in variants { append(variant) }
        return journey[max(0, cycle) % journey.count]
    }

    /// Generic results may use only an identified result cue from the current
    /// game and port. Endings, medals and special-level music are not win jingles.
    public func result(won: Bool, currentPath: String, availablePaths: Set<String>) -> Variant? {
        guard let current = entry(path: currentPath) else { return nil }
        return tracks.filter { $0.game == current.track.game && $0.role == (won ? "victory" : "failure") }
            .flatMap(\.variants)
            .filter { $0.port == current.variant.port && $0.remix == "original" &&
                $0.confidence == "documented" && availablePaths.contains($0.path) }
            .sorted { $0.id < $1.id }.first
    }

    /// Lift the arrangement after the rescue target while keeping the composition.
    /// A result jingle cannot replace the theme while lemmings are still playing.
    public func celebration(currentPath: String, cycle: Int, availablePaths: Set<String>,
                            includeAlternates: Bool = true) -> Variant? {
        celebrationVersions(currentPath: currentPath, cycle: cycle, availablePaths: availablePaths,
                            includeAlternates: includeAlternates).first
    }

    public func celebrationVersions(currentPath: String, cycle: Int, availablePaths: Set<String>,
                                    includeAlternates: Bool = true) -> [Variant] {
        guard includeAlternates, let current = entry(path: currentPath),
              ["level", "special", "seasonal"].contains(current.track.role) else { return [] }
        func lift(_ variant: Variant) -> Int {
            if variant.remix != "original" { return 0 }
            if variant.quality == "composer-recording" { return 1 }
            return 2
        }
        let candidates = current.track.variants.filter {
            $0.path != currentPath && $0.confidence == "documented" && availablePaths.contains($0.path)
                && lift($0) < lift(current.variant)
        }
        let byLift = Dictionary(grouping: candidates, by: lift)
        return byLift.sorted { $0.key < $1.key }.flatMap { group -> [Variant] in
            let versions = group.value.sorted { $0.id < $1.id }
            let offset = max(0, cycle) % versions.count
            return Array(versions[offset...] + versions[..<offset])
        }
    }

    private func rank(_ variant: Variant, preferredPort: String) -> String {
        let ports = [preferredPort, "amiga", "dos-opl2", "tandy", "x68000", "fm-towns", "pc-98", "lynx", "archimedes", "nes", "snes", "master-system", "game-boy", "spectrum", "arcade", "mega-drive", "dos-opl3"]
        let port = ports.firstIndex(of: variant.port) ?? ports.count
        let quality = ["native-module", "chip-render", "composer-recording", "lossy-source"].firstIndex(of: variant.quality) ?? 4
        // Remixes are a later chapter, not an upgrade over the original hardware.
        return String(format: "%d-%02d-%d-", variant.remix == "original" ? 0 : 1, port, quality) + variant.remix + "-" + variant.id
    }
}
