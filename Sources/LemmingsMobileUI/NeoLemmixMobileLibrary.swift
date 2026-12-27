import CryptoKit
import LemmingsAppCore
import Foundation
import LemmingsMobileCore
import NxlvKit

/**
 * Opens supported levels from bundled or player-imported NeoLemmix CE packs.
 */
final class NeoLemmixMobileLibrary: MobileCampaignPreviewLibrary {
    // A restored resource tree can replace the bundled artwork during the same launch.
    private struct ArtworkAssets {
        let mac: NeoLemmixMacArtwork
        let sprites: ClassicMainDATAssets?

        init(root: URL) {
            mac = NeoLemmixMacArtwork(resources: root)
            sprites = try? ClassicMainDATAssets.load(from: root.appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
        }
    }

    private let artworkLock = NSLock()
    private var cachedAssets: (revision: String, assets: ArtworkAssets)?
    private var artworkAssets: ArtworkAssets {
        artworkLock.lock()
        defer { artworkLock.unlock() }
        let revision = GameResources.revision
        if let cachedAssets, cachedAssets.revision == revision { return cachedAssets.assets }
        let assets = ArtworkAssets(root: GameResources.resourceURL ?? Bundle.main.bundleURL)
        cachedAssets = (revision, assets)
        return assets
    }

    private struct Entry: Sendable {
        let pack: NeoLemmixPack
        let level: NeoLemmixPackLevel
        let stylesRoot: URL?
        let styleError: String?
        let summary: MobileLevelSummary

        var identifier: String { "neolemmix/\(pack.id)/\(level.levelID)" }
    }

    private struct Progress: Codable {
        var currentIndex = 0
        var currentLevelIdentifier: String?
        var bestSaved: [String: Int] = [:]
    }

    static let engineFingerprint = "neolemmix-mobile-runtime-v1"
    let directory: URL
    let displayName = L10n.text("NeoLemmix")
    let levels: [MobileLevelSummary]
    let cataloguePacks: [[MobileLevelSummary]]
    let unavailableIndices: Set<Int>
    private let entries: [Entry]
    private let storage: MobileStorage
    private let isolatesProgress: Bool
    private let progressLock = NSRecursiveLock()
    private var progress: Progress
    private var progressFailure: String?

    /// Indices whose level dependencies resolve before full runtime validation.
    var styleResolvedLevelIndices: [Int] {
        entries.indices.filter { entries[$0].stylesRoot != nil }
    }

    var styleErrors: [Int: String] {
        Dictionary(uniqueKeysWithValues: unavailableIndices.compactMap { index in
            entries[index].styleError.map { (index, $0) }
        })
    }

    var firstStarterIndex: Int? {
        entries.firstIndex {
            $0.pack.title == NeoLemmixStarter.title && $0.stylesRoot != nil
        }
    }

    struct Introduction: Sendable {
        let pack: NeoLemmixPack
        let unavailable: Set<String>

        static func loadBundled(in resources: URL? = Bundle.main.resourceURL) async -> Self? {
            await Task.detached(priority: .utility) {
                guard let intro = NeoLemmixStarter.openingPack(in: resources) else { return nil as Self? }
                let missing = intro.pack.levels.filter { intro.stylesRoot(for: $0) == nil }
                return Self(pack: intro.pack, unavailable: Set(missing.map(\.levelID)))
            }.value
        }

        func destination(wins: Set<LevelCatalogueIdentity>,
                         checkpoint: MobileCheckpointEnvelope?) -> NeoLemmixStarter.Destination {
            let saved = checkpoint.flatMap { checkpoint -> LevelCatalogueIdentity? in
                guard checkpoint.engine == "neolemmix", checkpoint.journeyContext?.runID == nil,
                      let level = pack.levels.first(where: {
                        "neolemmix/\(pack.id)/\($0.levelID)" == checkpoint.levelIdentifier
                      }) else { return nil }
                return .init(engine: .neolemmix, packID: pack.id, levelID: level.levelID)
            }
            return NeoLemmixStarter.destination(in: pack, wins: wins, saved: saved) { !unavailable.contains($0.levelID) }
        }
    }

    var introduction: Introduction? {
        guard let pack = entries.first(where: { $0.pack.title == NeoLemmixStarter.title })?.pack else { return nil }
        let missing = unavailableIndices.compactMap { entries[$0].pack.id == pack.id ? entries[$0].level.levelID : nil }
        return Introduction(pack: pack, unavailable: Set(missing))
    }

    func introductionDestination(wins: Set<LevelCatalogueIdentity>,
                                 checkpoint: MobileCheckpointEnvelope?) -> NeoLemmixStarter.Destination {
        guard let intro = introduction, let offset = entries.firstIndex(where: { $0.pack.id == intro.pack.id }) else {
            return .browse
        }
        switch intro.destination(wins: wins, checkpoint: checkpoint) {
        case .play(let index): return .play(offset + index)
        case .resume(let index): return .resume(offset + index)
        case .browse: return .browse
        }
    }

    func levels(inPack id: String) -> [MobileLevelSummary] {
        entries.compactMap { $0.pack.id == id ? $0.summary : nil }
    }

    func index(of level: NeoLemmixPackLevel, packID: String) -> Int? {
        entries.firstIndex {
            $0.pack.id == packID && $0.level.levelID == level.levelID && $0.level.sourceRevision == level.sourceRevision
        }
    }

    var currentLevelIndex: Int {
        progressLock.lock()
        defer { progressLock.unlock() }
        return levels.indices.contains(progress.currentIndex) ? progress.currentIndex : 0
    }

    convenience init(directory: URL, storage: MobileStorage, bundled: NeoLemmixLibrary.Source? = nil,
                     isolatesProgress: Bool = false) throws {
        let sources = Self.sources(directory: directory, bundled: bundled)
        try self.init(directory: directory, storage: storage, isolatesProgress: isolatesProgress,
                      resolvedPacks: NeoLemmixLibrary.discover(sources))
    }

    static func sources(directory: URL, bundled: NeoLemmixLibrary.Source?) -> [NeoLemmixLibrary.Source] {
        let source = NeoLemmixLibrary.Source(
            levelsRoot: MobileNeoLemmixDataLayout.levelsRoot(in: directory),
            stylesRoot: MobileNeoLemmixDataLayout.stylesRoot(in: directory),
            hasPartialStyles: NeoLemmixStarter.root(in: directory.deletingLastPathComponent())?.standardizedFileURL
                == directory.standardizedFileURL)
        return [bundled, bundled?.levelsRoot == source.levelsRoot ? nil : source].compactMap { $0 }
    }

    /// The Introduction route must not synchronously scan unrelated NeoLemmix packs.
    /// Open the same official bundled pack used to choose the next lesson on Home.
    convenience init(bundledIntroductionIn resources: URL?, storage: MobileStorage,
                     isolatesProgress: Bool = false) throws {
        guard let directory = NeoLemmixStarter.root(in: resources),
              let intro = NeoLemmixStarter.openingPack(in: resources) else {
            throw NeoLemmixMobileLibraryError.noSupportedLevels
        }
        try self.init(directory: directory, storage: storage, isolatesProgress: isolatesProgress,
                      resolvedPacks: [intro])
    }

    private convenience init(directory: URL, storage: MobileStorage, isolatesProgress: Bool,
                             resolvedPacks: [NeoLemmixLibrary.Pack]) throws {
        var entries: [Entry] = []
        var packs: [[MobileLevelSummary]] = []
        for resolvedPack in resolvedPacks {
            let start = entries.count
            for (index, level) in resolvedPack.pack.levels.enumerated() {
                let stylesRoot = resolvedPack.stylesRoot(for: level)
                let group = level.groups.last ?? resolvedPack.pack.title
                let title = level.title.isEmpty ? L10n.text("Level \(index + 1)") : level.title
                let summary = MobileLevelSummary(index: entries.count, rank: group,
                    number: index + 1, title: title, origin: .fanMade, packName: resolvedPack.pack.title)
                entries.append(Entry(pack: resolvedPack.pack, level: level,
                                     stylesRoot: stylesRoot, styleError: resolvedPack.styleErrors[level.levelID],
                                     summary: summary))
            }
            if entries.count > start { packs.append(entries[start...].map(\.summary)) }
        }
        guard !entries.isEmpty else { throw NeoLemmixMobileLibraryError.noSupportedLevels }
        self.init(directory: directory, storage: storage, isolatesProgress: isolatesProgress, entries: entries, packs: packs)
    }

    private init(directory: URL, storage: MobileStorage, isolatesProgress: Bool, entries: [Entry],
                 packs: [[MobileLevelSummary]]) {
        self.directory = directory
        self.storage = storage
        self.isolatesProgress = isolatesProgress
        progress = isolatesProgress ? Progress() : storage.load(Progress.self, name: "neolemmix-library") ?? Progress()
        if let identifier = progress.currentLevelIdentifier,
           let index = entries.firstIndex(where: { $0.identifier == identifier }) {
            progress.currentIndex = index
        } else if !entries.indices.contains(progress.currentIndex) {
            progress.currentIndex = 0
        }
        cataloguePacks = packs
        unavailableIndices = Set(entries.indices.filter { entries[$0].stylesRoot == nil })
        self.entries = entries
        levels = entries.map(\.summary)
    }

    func makePreviewLoader() -> MobileMenuPreviewLoader {
        // Keep the menu's revision and level order. The worker owns its
        // progress state and verifies the selected file before loading it.
        MobileMenuPreviewLoader { [directory, storage, isolatesProgress, entries, cataloguePacks] in
            NeoLemmixMobileLibrary(directory: directory, storage: storage, isolatesProgress: isolatesProgress,
                                    entries: entries, packs: cataloguePacks)
        }
    }

    func clearedIndices(in wins: Set<LevelCatalogueIdentity>) -> Set<Int> {
        Set(entries.indices.filter { index in
            let entry = entries[index]
            return wins.contains(.init(engine: .neolemmix, packID: entry.pack.id, levelID: entry.level.levelID))
        })
    }

    func journeyBreakPuzzles() -> [EasyPuzzleCatalogue.Puzzle] {
        entries.compactMap { source in
            let identity = LevelCatalogueIdentity(engine: .neolemmix, packID: source.pack.id, levelID: source.level.levelID)
            guard !Task.isCancelled, source.stylesRoot != nil, progress.bestSaved[source.identifier] == nil,
                  let entry = try? LevelPlaylistEntry(identity: identity, catalogueRevision: "1.2-runtime-v2",
                    sourceRevision: source.level.sourceRevision, packNameSnapshot: source.pack.title,
                    levelNameSnapshot: source.summary.title, levelNumberSnapshot: source.summary.number) else { return nil }
            return EasyPuzzleCatalogue.neoLemmixPuzzle(entry: entry, file: source.level.url)
        }
    }

    func communityIndex(pack: String, level: String, revision: String?) -> Int? {
        entries.firstIndex { $0.pack.id == pack && $0.level.levelID == level
            && $0.level.sourceRevision == revision && $0.stylesRoot != nil }
    }

    func communityLevel(at index: Int) -> CommunityPlaylist.Level {
        let entry = entries[index]
        return .init(identity: .init(engine: .neolemmix, packID: entry.pack.id, levelID: entry.level.levelID),
                     sourceRevision: entry.level.sourceRevision, packName: entry.pack.title, levelName: entry.summary.title)
    }

    func levelKey(at index: Int) -> String {
        guard entries.indices.contains(index) else { return "" }
        let entry = entries[index]
        return entry.identifier + "/\(entry.level.sourceRevision)"
    }

    func checkpointLevelIdentifier(at index: Int) throws -> String? {
        guard entries.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let entry = entries[index]
        return entry.identifier
    }

    func verificationStatus(at index: Int) -> LevelContentStatus? {
        levels.indices.contains(index) ? LevelVerificationPolicy.campaign(engine: .neolemmix) : nil
    }

    func loadLevel(at index: Int) throws -> MobileLevelContent { try loadLevel(at: index, preview: isolatesProgress) }

    func loadPreviewLevel(at index: Int) throws -> MobileLevelContent { try loadLevel(at: index, preview: true) }

    func loadForumDaily(entry: NeoLemmixForumEntry, day: Int, edition: String) throws -> MobileLevelContent {
        guard let index = entries.firstIndex(where: {
            $0.level.sourceRevision == entry.sourceRevision &&
            $0.level.url.path.hasSuffix("/Original_Lemmings/Lemmings/" + entry.relativePath)
        }), let styles = entries[index].stylesRoot else { throw NeoLemmixForumError.wrongSource }
        let source = try NeoLemmixForumSource(pack: entry.pack, relativePath: entry.relativePath, levelURL: entries[index].level.url, stylesRoot: styles)
        let event = try NeoLemmixForumEvent(edition: edition, utcDay: day, entry: entry, source: source)
        return try loadLevel(at: index, preview: true, forum: (source, event))
    }
    private func loadLevel(at index: Int, preview: Bool, forum: (NeoLemmixForumSource, NeoLemmixForumEvent)? = nil) throws -> MobileLevelContent {
        try Task.checkCancellation()
        guard entries.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let entry = entries[index]
        progressLock.lock()
        let savedFailure = progressFailure
        progressLock.unlock()
        if let savedFailure { throw NeoLemmixMobileLibraryError.progressSave(savedFailure) }

        let data = try Data(contentsOf: entry.level.url)
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let level = NxlvLevel(text: text),
              Self.digest(data) == entry.level.sourceRevision else {
            throw MobileSessionError.changedLevel
        }
        guard let stylesRoot = entry.stylesRoot else {
            throw NeoLemmixMobileLibraryError.incompleteStyles(level.title, entry.styleError)
        }
        let resolution = NxlvStyleResolver(stylesRootURL: stylesRoot).resolve(level: level)
        try Task.checkCancellation()
        guard resolution.isComplete else {
            let reason = resolution.diagnostics.first { $0.severity == .error }?.message
            throw NeoLemmixMobileLibraryError.incompleteStyles(level.title, reason)
        }
        let assets = artworkAssets
        // Build the default presentation once. Its 1× layer also serves the Standard setting.
        #if os(visionOS)
        let spatialDetails = true
        #else
        let spatialDetails = false
        #endif
        let result = NxlvRenderer(retainsVisualLayers: true, macArtwork: assets.mac, highResolution: true,
                                  retainsSpatialTerrainDetails: spatialDetails)
            .render(level: level, resolution: resolution)
        try Task.checkCancellation()
        guard let rendered = result.renderedLevel, !result.hasErrors,
              NeoLemmixRules.unsupportedFeatures(level: level, renderedLevel: rendered).isEmpty else {
            throw NeoLemmixMobileLibraryError.unsupportedLevel(level.title)
        }
        let simulation = try NeoLemmixSimulation(level: level, renderedLevel: rendered)
        let controls = NxlvSkill.allCases.filter { level.skillQuantities[$0] != nil }.map(NeoLemmixSkill.init)
        let sprites = try NeoLemmixMobileSpriteSet(stylesRootURL: stylesRoot, themeStyle: level.themeStyle,
                                                  macArtwork: assets.mac.lemmings, classicAssets: assets.sprites)
        let renderer = NeoLemmixMobileSceneRenderer(renderedLevel: rendered, sprites: sprites,
                                                   stylesRootURL: stylesRoot, artwork: .init())
        let gadgetSounds = NeoLemmixSoundCue.gadgetSounds(for: rendered.gadgets, resolution: resolution)
        let fingerprint = try Self.fingerprint(levelData: data, resolution: resolution)
        let identifier = forum?.1.leaderboardID ?? entry.identifier
        progressLock.lock()
        defer { progressLock.unlock() }
        if let progressFailure { throw NeoLemmixMobileLibraryError.progressSave(progressFailure) }
        if !preview, progress.currentIndex != index || progress.currentLevelIdentifier != identifier {
            var updated = progress
            updated.currentIndex = index
            updated.currentLevelIdentifier = identifier
            try storage.save(updated, name: "neolemmix-library")
            progress = updated
        }
        let session = NeoLemmixMobileSession(simulation: simulation, controls: controls,
            engineFingerprint: Self.engineFingerprint, levelIdentifier: identifier,
            levelIndex: index, levelFingerprint: forum?.0.fingerprint ?? fingerprint, renderer: renderer.render,
            ghostRenderer: renderer.render,
            gadgetSounds: gadgetSounds,
            soundDirectory: stylesRoot.deletingLastPathComponent().appendingPathComponent("sound")) { [weak self] result in
                if !preview { self?.record(result, key: identifier, at: index) }
            }
        session.skillCursorFrames = MobileSkillArtwork.neoSkillIcons(controls, styles: stylesRoot, theme: level.themeStyle)
        session.dioramaArtwork = rendered.terrainRGBA
        session.dioramaHighResolutionArtwork = rendered.macTerrainRGBA
        session.dioramaSpatialTerrainDetails = rendered.spatialTerrainDetails
        session.dioramaAuthoredSurface = NeoLemmixMobileSession.dioramaSurface(for: level)
        session.lesson = NeoLemmixLesson(level: level, packAuthor: entry.pack.author)
        session.spriteProvider = renderer.spriteHighlight
        var alternate: (mode: NeoLemmixArtwork.Terrain, level: NxlvRenderedLevel)?
        session.artworkProvider = { artwork, backpacks in
            if artwork == NeoLemmixArtwork() && backpacks {
                return .init(render: renderer.render, sprite: renderer.spriteHighlight)
            }
            let mode = artwork.terrain
            let needsAlternate = mode == .hr || mode == .macintosh
            if needsAlternate && alternate?.mode != mode {
                let result = NxlvRenderer(retainsVisualLayers: true, macArtwork: mode.usesMac ? assets.mac : nil,
                                          highResolution: mode.usesHR).render(level: level, resolution: resolution)
                if !result.hasErrors, let map = result.renderedLevel, map.terrainRGBA == rendered.terrainRGBA,
                   map.solidMask == rendered.solidMask, map.steelMask == rendered.steelMask,
                   map.oneWayMask == rendered.oneWayMask {
                    alternate = (mode, map)
                }
            }
            let fallback = needsAlternate && alternate?.mode != mode
            let map = needsAlternate && !fallback ? alternate?.level ?? rendered : rendered
            let renderer = NeoLemmixMobileSceneRenderer(renderedLevel: map, sprites: sprites,
                stylesRootURL: stylesRoot, artwork: artwork, fallbackTerrain: fallback, backpacks: backpacks)
            return .init(render: renderer.render, sprite: renderer.spriteHighlight)
        }
        if let (source,event) = forum { try session.beginForumAttempt(source: source, event: event) }
        session.applySettings(ClassicSettings())
        return MobileLevelContent(summary: entry.summary, session: session)
    }

    private func record(_ simulation: NeoLemmixSimulation, key: String, at index: Int) {
        guard simulation.isComplete, simulation.didWin else { return }
        progressLock.lock()
        defer { progressLock.unlock() }
        guard progressFailure == nil else { return }
        var updated = progress
        updated.currentIndex = index
        updated.currentLevelIdentifier = key
        updated.bestSaved[key] = max(updated.bestSaved[key] ?? 0, simulation.snapshot().savedCount)
        do {
            try storage.save(updated, name: "neolemmix-library")
            progress = updated
        } catch {
            progressFailure = error.localizedDescription
        }
    }

    private static func fingerprint(levelData: Data, resolution: NxlvStyleResolution) throws -> String {
        var hasher = SHA256()
        hasher.update(data: levelData)
        for asset in resolution.assets {
            let urls = asset.graphicURLs + [asset.metadataURL].compactMap { $0 }
            for url in urls.sorted(by: { $0.path < $1.path }) {
                hasher.update(data: Data(url.lastPathComponent.utf8))
                hasher.update(data: try Data(contentsOf: url))
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private enum NeoLemmixMobileLibraryError: Error, LocalizedError {
    case noSupportedLevels
    case incompleteStyles(String, String?)
    case unsupportedLevel(String)
    case progressSave(String)

    var errorDescription: String? {
        switch self {
        case .noSupportedLevels:
            L10n.text("The fan level pack changed or could not be read.")
        case let .incompleteStyles(level, _), let .unsupportedLevel(level):
            L10n.text("Level unavailable") + " — " + level
        case let .progressSave(reason):
            L10n.text("NeoLemmix progress could not be saved: \(reason)")
        }
    }
}
