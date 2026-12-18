import Foundation

/// Combines the bundled NeoLemmix packs with a player's own folder.
///
/// Sources are in priority order. A later source cannot replace a pack ID that
/// an earlier source supplied. Each level needs one root with all its pieces.
/// Check its own source first. Never combine artwork from different roots.
public enum NeoLemmixLibrary {
    public struct Source: Sendable, Equatable {
        public let levelsRoot: URL
        public let stylesRoot: URL?
        public let hasPartialStyles: Bool

        public init(levelsRoot: URL, stylesRoot: URL?, hasPartialStyles: Bool = false) {
            self.levelsRoot = levelsRoot
            self.stylesRoot = stylesRoot
            self.hasPartialStyles = hasPartialStyles
        }
    }

    public struct Pack: Sendable, Equatable {
        public let pack: NeoLemmixPack
        /// Level ID to styles root. A level without an entry cannot start.
        public let stylesRoots: [String: URL]
        public let styleErrors: [String: String]
        fileprivate let revisions: [String: String]

        public func stylesRoot(for level: NeoLemmixPackLevel) -> URL? {
            guard revisions[level.levelID] == level.sourceRevision else { return nil }
            return stylesRoots[level.levelID]
        }
    }

    /// The Play menu counts installed catalogue entries. A missing style affects availability only.
    public struct Inventory: Sendable {
        private let levels: Set<LevelCatalogueIdentity>

        public init(_ packs: [NeoLemmixPack]) {
            var seen = Set<String>()
            var entries = Set<LevelCatalogueIdentity>()
            for pack in packs where seen.insert(pack.id).inserted {
                for level in pack.levels {
                    entries.insert(.init(engine: .neolemmix, packID: pack.id, levelID: level.levelID))
                }
            }
            levels = entries
        }

        public func progress(cleared: Set<LevelCatalogueIdentity>) -> String {
            "\(levels.intersection(cleared).count)/\(levels.count)"
        }
    }

    /// Skip style resolution while counting levels on the Play page.
    public static func cataloguePacks(in sources: [Source]) -> [NeoLemmixPack] {
        packs(in: sources).map { $0.0 }
    }

    public static func discover(_ sources: [Source]) -> [Pack] {
        let styles = styleIndex(for: sources)
        return packs(in: sources).map { pack, candidates in
            let indexed = candidates.compactMap { styles[$0] }
            var roots: [String: URL] = [:]
            var errors: [String: String] = [:]
            for level in pack.levels {
                let result = resolve(level.url, revision: level.sourceRevision, in: indexed)
                roots[level.levelID] = result.root
                errors[level.levelID] = result.error
            }
            let revisions = Dictionary(uniqueKeysWithValues: pack.levels.map { ($0.levelID, $0.sourceRevision) })
            return Pack(pack: pack, stylesRoots: roots, styleErrors: errors, revisions: revisions)
        }
    }

    /// Finds a saved run's level by its stable IDs and resolves only its styles.
    public static func locate(packID: String, levelID: String, in sources: [Source])
        -> (level: NeoLemmixPackLevel, stylesRoot: URL?)? {
        for (pack, candidates) in packs(in: sources) where pack.id == packID {
            guard let level = pack.levels.first(where: { $0.levelID == levelID }) else { return nil }
            let styles = styleIndex(for: sources)
            let result = resolve(level.url, revision: level.sourceRevision, in: candidates.compactMap { styles[$0] })
            return (level, result.root)
        }
        return nil
    }

    /// Packs in source order without duplicate IDs, each with its styles candidates.
    private static func packs(in sources: [Source]) -> [(NeoLemmixPack, [URL])] {
        let allStyles = sources.compactMap(\.stylesRoot)
        var seen: Set<String> = []
        var result: [(NeoLemmixPack, [URL])] = []
        for source in sources {
            guard let packs = try? NeoLemmixPackLibrary.discover(in: source.levelsRoot) else { continue }
            let candidates = ([source.stylesRoot].compactMap { $0 } + allStyles).uniqued()
            for pack in packs where seen.insert(pack.id).inserted {
                result.append((pack, candidates))
            }
        }
        return result
    }

    public static func stylesRoot(for levelURL: URL, candidates: [URL]) -> URL? {
        resolve(levelURL, revision: nil, in: candidates.uniqued().map(NxlvStyleInventory.init)).root
    }

    private static func styleIndex(for sources: [Source]) -> [URL: NxlvStyleInventory] {
        var result: [URL: NxlvStyleInventory] = [:]
        for root in sources.compactMap(\.stylesRoot) where result[root] == nil {
            result[root] = NxlvStyleInventory(root)
        }
        return result
    }

    private static func resolve(_ url: URL, revision: String?, in candidates: [NxlvStyleInventory])
        -> (root: URL?, error: String?) {
        guard let data = try? Data(contentsOf: url),
              revision == nil || NeoLemmixPackLibrary.digest(data) == revision,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let level = NxlvLevel(text: text) else {
            return (nil, L10n.text("The level changed. Reload the library."))
        }
        let scan = level.scanStyleAssetReferences()
        if let error = scan.diagnostics.first(where: { $0.severity == .error }) {
            return (nil, error.message)
        }
        var firstError: NxlvStyleDiagnostic?
        for candidate in candidates {
            guard let error = candidate.firstError(in: scan.references) else { return (candidate.root, nil) }
            if firstError == nil || firstError?.reference == nil { firstError = error }
        }
        if let reference = firstError?.reference ?? scan.references.first {
            let name = [reference.style, reference.piece].compactMap { $0 }.joined(separator: "/")
            return (nil, L10n.text("Check style \(String(name.prefix(96)))"))
        }
        return (nil, firstError?.message ?? L10n.text("Add NeoLemmix styles."))
    }
}

private extension Array where Element == URL {
    func uniqued() -> [URL] {
        var seen: Set<String> = []
        return filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}
