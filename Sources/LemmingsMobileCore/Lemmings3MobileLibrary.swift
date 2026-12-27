import CryptoKit
import Foundation
import NxlvKit

/**
 * Loads player-owned Chronicles data and creates native mobile sessions.
 */
public final class Lemmings3MobileLibrary: MobileCampaignPreviewLibrary {
    public static let engineFingerprint = "lemmings3-mobile-runtime-v1"

    public let directory: URL
    public var displayName: String { Lemmings3Brand.current.displayName }
    public let levels: [MobileLevelSummary]
    private let contentFingerprint: String

    private typealias SavedProgress = MobileCampaignProgress.Chronicles

    private let storage: MobileStorage
    private let soundBank: Lemmings3SoundBank?
    private let progressLock = NSRecursiveLock()
    private let panelLock = NSLock()
    private var panelFrames: [Int: (normal: MobilePixelFrame, pressed: MobilePixelFrame?)] = [:]
    private let artLock = NSLock()
    private struct ArtBank {
        let style: Lemmings3Style
        let sprites: Lemmings3Sprites
        let palette: [UInt8]
    }
    private var artBanks: [Int: ArtBank] = [:]
    private var savedProgress: SavedProgress
    private var progressFailure: String?

    private var validatedLegacyClears: Set<Int> = []

    public var legacyClearedIndices: Set<Int> {
        progressLock.lock(); defer { progressLock.unlock() }
        return validatedLegacyClears
    }

    public var currentLevelIndex: Int {
        progressLock.lock()
        defer { progressLock.unlock() }
        let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: savedProgress.currentTribe) ?? .classic
        let index = savedProgress.progress(for: tribe)?.index ?? 0
        return (tribe.rawValue - 1) * 30 + index
    }

    public init(directory: URL, storage: MobileStorage) throws {
        self.directory = directory
        self.storage = storage
        contentFingerprint = try MobileContentFingerprint.digest(directory: directory)
        soundBank = try? Lemmings3SoundBank(root: directory)
        let initial = storage.load(SavedProgress.self, name: "lemmings3-campaign") ?? SavedProgress()
        savedProgress = initial
        var clears = Set<Int>()
        levels = try Lemmings3ClassicCampaign.Tribe.allCases.flatMap { tribe in
            try Task.checkCancellation()
            var campaign = try Lemmings3ClassicCampaign(root: directory, tribe: tribe)
            if let progress = initial.progress(for: tribe), (try? campaign.restore(progress)) != nil {
                clears.formUnion(progress.completed.keys.map { (tribe.rawValue - 1) * 30 + $0 })
            }
            return campaign.levels.enumerated().map { index, level in
                MobileLevelSummary(index: (tribe.rawValue - 1) * 30 + index,
                    rank: tribe.title,
                    number: index + 1,
                    title: L10n.text("Level \(index + 1) • \(level.width)×\(level.height)"), origin: .official, packName: Lemmings3Brand.current.displayName)
            }
        }
        validatedLegacyClears = clears
    }

    public func canSkipLevel(at index: Int) -> Bool {
        progressLock.lock(); defer { progressLock.unlock() }
        guard progressFailure == nil, levels.indices.contains(index), index % 30 < 29,
              let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: index / 30 + 1) else { return false }
        return savedProgress.progress(for: tribe)?.completed[index % 30] == nil
    }
    public func prepareLevelSkip(at index: Int) throws -> () throws -> Void {
        progressLock.lock(); defer { progressLock.unlock() }
        guard canSkipLevel(at: index), let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: index / 30 + 1) else {
            throw MobileSessionError.changedLevel
        }
        let previous = savedProgress
        let previousClears = validatedLegacyClears
        var campaign = try Lemmings3ClassicCampaign(root: directory, tribe: tribe)
        if let progress = savedProgress.progress(for: tribe) { try campaign.restore(progress) }
        if campaign.index != index % 30 { try campaign.select(index % 30) }
        guard campaign.skipLevel() else { throw MobileSessionError.changedLevel }
        try save(campaign.progress, tribe: tribe)
        return { [self] in
            progressLock.lock(); defer { progressLock.unlock() }
            try storage.save(previous, name: "lemmings3-campaign")
            savedProgress = previous
            validatedLegacyClears = previousClears
        }
    }

    public func levelKey(at index: Int) -> String {
        guard levels.indices.contains(index), let data = try? levelData(at: index) else { return "" }
        let fingerprint = MobileContentFingerprint.levelFingerprint(
            content: contentFingerprint, level: Self.digest(data))
        return "lemmings3/\(fingerprint)"
    }

    public func checkpointLevelIdentifier(at index: Int) throws -> String? {
        guard levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let fingerprint = MobileContentFingerprint.levelFingerprint(
            content: contentFingerprint, level: Self.digest(try levelData(at: index)))
        return "lemmings3/\(fingerprint)"
    }

    public func verificationStatus(at index: Int) -> LevelContentStatus? {
        levels.indices.contains(index) ? LevelVerificationPolicy.campaign(engine: .lemmings3) : nil
    }

    public func loadLevel(at index: Int) throws -> MobileLevelContent { try loadLevel(at: index, population: nil) }

    public func loadPreviewLevel(at index: Int) throws -> MobileLevelContent {
        try loadLevel(at: index, population: nil, preview: true)
    }

    public func loadLevel(at index: Int, population: Int?) throws -> MobileLevelContent {
        try loadLevel(at: index, population: population, preview: false)
    }

    private func loadLevel(at index: Int, population override: Int?, preview: Bool) throws -> MobileLevelContent {
        try Task.checkCancellation()
        guard levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: index / 30 + 1)!
        let localIndex = index % 30
        let level = try Lemmings3Level(data: levelData(at: index))
        let permanent = try Lemmings3Objects(data: Data(contentsOf: objectURL(level.permanentObjectsReference, temporary: false)))
        let temporary = try Lemmings3Objects(data: Data(contentsOf: objectURL(level.temporaryObjectsReference, temporary: true)))

        progressLock.lock()
        let loadedCampaign: Lemmings3ClassicCampaign
        do {
            if let progressFailure { throw Lemmings3MobileLibraryError.progressSave(progressFailure) }
            var campaign = try Lemmings3ClassicCampaign(root: directory, tribe: tribe)
            if let progress = savedProgress.progress(for: tribe) { try campaign.restore(progress) }
            if campaign.index != localIndex {
                try campaign.select(localIndex)
                if !preview, override == nil { try save(campaign.progress, tribe: tribe) }
            }
            loadedCampaign = campaign
            progressLock.unlock()
        } catch {
            progressLock.unlock()
            throw error
        }

        let fingerprint = MobileContentFingerprint.levelFingerprint(
            content: contentFingerprint, level: Self.digest(level.rawData))
        return try makeContent(level: level, permanent: permanent, temporary: temporary,
            population: override ?? loadedCampaign.population, summary: levels[index],
            identifier: "lemmings3/\(fingerprint)", fingerprint: fingerprint) { [weak self] completed in
                if !preview, override == nil { self?.record(completed, at: localIndex, tribe: tribe) }
            }
    }

    public func loadForumDaily(entry: Lemmings3ForumEntry, day: Int, edition: String) throws -> MobileLevelContent {
        let source = try Lemmings3ForumSource(root: directory, number: entry.number, population: entry.population)
        let event = try Lemmings3ForumEvent(edition: edition, utcDay: day, entry: entry, source: source)
        let index = (source.tribe.rawValue - 1) * 30 + entry.number - source.tribe.firstLevel
        guard levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let permanent = try Lemmings3Objects(data: Data(contentsOf: objectURL(source.level.permanentObjectsReference, temporary: false)))
        let temporary = try Lemmings3Objects(data: Data(contentsOf: objectURL(source.level.temporaryObjectsReference, temporary: true)))
        let content = try makeContent(level: source.level, permanent: permanent, temporary: temporary,
            population: entry.population, summary: levels[index], identifier: event.leaderboardID, fingerprint: source.fingerprint, onComplete: { _ in })
        guard let session = content.session as? Lemmings3MobileSession else { throw MobileSessionError.changedLevel }
        try session.beginForumAttempt(source: source, event: event)
        return content
    }

    func loadFanLevel(_ entry: SequelFanPack.Level, population: Int, summary: MobileLevelSummary,
                      identifier: String, fingerprint: String,
                      onComplete: @escaping (Lemmings3Runtime) -> Void) throws -> MobileLevelContent {
        guard let permanent = entry.permanentObjects, let temporary = entry.temporaryObjects else {
            throw SequelFanPack.Failure.missingObjects(entry.missingObjects)
        }
        return try makeContent(level: Lemmings3Level(data: entry.data),
            permanent: Lemmings3Objects(data: permanent), temporary: Lemmings3Objects(data: temporary),
            population: population, summary: summary, identifier: identifier, fingerprint: fingerprint,
            onComplete: onComplete)
    }

    private func makeContent(level: Lemmings3Level, permanent: Lemmings3Objects, temporary: Lemmings3Objects,
                             population: Int, summary: MobileLevelSummary, identifier: String, fingerprint: String,
                             onComplete: @escaping (Lemmings3Runtime) -> Void) throws -> MobileLevelContent {
        guard let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: level.style) else {
            throw MobileSessionError.changedLevel
        }
        let art = try artBank(for: tribe, spriteStyle: level.lemmingStyle)
        let style = art.style
        let panel = try panels(for: level.lemmingStyle)
        let scene = try Lemmings3Scene(level: level, style: style, permanent: permanent, temporary: temporary)
        try Task.checkCancellation()
        let runtime = try Lemmings3Runtime(level: level, style: style, permanent: permanent,
                                           temporary: temporary, total: population)
        var creatureBanks: [Lemmings3Runtime.Creature.Kind: Lemmings3MobileSceneRenderer.CreatureBank] = [:]
        for kind in Set(runtime.creatures.map(\.kind)) {
            try Task.checkCancellation()
            let prefix = String(format: "GRAPHICS/CREAT%03d", (kind.rawValue - 10008) / 2)
            let bank = try Lemmings3Sprites(
                index: Data(contentsOf: directory.appendingPathComponent(prefix + ".IND")),
                commands: Data(contentsOf: directory.appendingPathComponent(prefix + ".CMP")))
            let creaturePalette = try Lemmings3Sprites.palette(
                Data(contentsOf: directory.appendingPathComponent(prefix + ".PAL")), over: style.palette)
            creatureBanks[kind] = .init(animations: bank.animations, palette: creaturePalette)
        }
        var animatedFrames: [Int: [Lemmings3MobileSceneRenderer.AnimatedObject.Frame]] = [:]
        let animatedObjects = try permanent.placements.enumerated().compactMap { index, placement -> Lemmings3MobileSceneRenderer.AnimatedObject? in
            try Task.checkCancellation()
            guard let definition = style.permanent.objects[placement.identifier],
                  (0x4002...0x400a).contains(definition.flags), definition.frameCount > 1 else { return nil }
            let frames: [Lemmings3MobileSceneRenderer.AnimatedObject.Frame]
            if let cached = animatedFrames[placement.identifier] {
                frames = cached
            } else {
                frames = try (0..<definition.frameCount).map { frameIndex in
                    try Task.checkCancellation()
                    let image = try style.permanent.image(object: placement.identifier, frame: frameIndex, palette: style.palette)
                    return try Lemmings3MobileSceneRenderer.AnimatedObject.Frame(
                        width: image.width, height: image.height, pixels: image.pixels, palette: image.palette)
                }
                animatedFrames[placement.identifier] = frames
            }
            return Lemmings3MobileSceneRenderer.AnimatedObject(
                id: index, x: placement.x, y: placement.y, frames: frames)
        }
        let renderer = try Lemmings3MobileSceneRenderer(scene: scene, style: style,
                                                       sprites: art.sprites, palette: art.palette,
                                                       creatureBanks: creatureBanks,
                                                       animatedObjects: animatedObjects, terrainStyle: level.style)
        let session = Lemmings3MobileSession(runtime: runtime,
            engineFingerprint: Self.engineFingerprint,
            levelIdentifier: identifier, levelIndex: summary.index,
            levelFingerprint: fingerprint, panelFrame: panel.normal, pressedPanelFrame: panel.pressed,
            directionPickerFrames: try renderer.directionPickerFrames(), renderer: renderer.render,
            ghostRenderer: { runtime, highlight, ghosts in
                try renderer.render(runtime, highlight: highlight, ghosts: ghosts)
            },
            soundBank: soundBank, onCompletion: onComplete)
        session.actorPalette = art.palette
        session.dioramaImage = scene.image
        session.dioramaAuthoredSurface = tribe == .egyptian ? .masonry : .unspecified
        session.spriteProvider = renderer.spriteHighlight
        session.artworkRenderer = { runtime, highlight, ghosts, mac in
            try renderer.render(runtime, highlight: highlight, ghosts: ghosts, macintosh: mac)
        }
        return MobileLevelContent(summary: summary, session: session)
    }

    private func record(_ runtime: Lemmings3Runtime, at index: Int,
                        tribe: Lemmings3ClassicCampaign.Tribe) {
        progressLock.lock()
        defer { progressLock.unlock() }
        guard progressFailure == nil else { return }
        do {
            var campaign = try Lemmings3ClassicCampaign(root: directory, tribe: tribe)
            if let progress = savedProgress.progress(for: tribe) { try campaign.restore(progress) }
            if campaign.index != index { try campaign.select(index) }
            guard campaign.record(runtime) else { return }
            _ = campaign.advance(after: runtime)
            try save(campaign.progress, tribe: tribe)
        } catch {
            progressFailure = error.localizedDescription
        }
    }

    private func save(_ progress: Lemmings3ClassicCampaign.Progress,
                      tribe: Lemmings3ClassicCampaign.Tribe) throws {
        var proposed = savedProgress
        proposed.currentTribe = tribe.rawValue
        proposed.set(progress, tribe: tribe)
        try storage.save(proposed, name: "lemmings3-campaign")
        savedProgress = proposed
        let start = (tribe.rawValue - 1) * 30
        validatedLegacyClears.subtract(start..<(start + 30))
        validatedLegacyClears.formUnion(progress.completed.keys.map { start + $0 })
    }

    private func levelData(at index: Int) throws -> Data {
        let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: index / 30 + 1)!
        return try Data(contentsOf: directory.appendingPathComponent(
            String(format: "LEVELS/LEVEL%03d.DAT", tribe.firstLevel + index % 30)))
    }

    private func artBank(for tribe: Lemmings3ClassicCampaign.Tribe, spriteStyle: Int) throws -> ArtBank {
        artLock.lock()
        defer { artLock.unlock() }
        try Task.checkCancellation()
        let key = tribe.rawValue * 100 + spriteStyle
        if let cached = artBanks[key] { return cached }
        let style = try Lemmings3Style(directory: directory.appendingPathComponent("STYLES"), number: tribe.rawValue)
        try Task.checkCancellation()
        let prefix = String(format: "GRAPHICS/TRIBE%03d", spriteStyle)
        let sprites = try Lemmings3Sprites(index: Data(contentsOf: directory.appendingPathComponent(prefix + ".IND")),
            commands: Data(contentsOf: directory.appendingPathComponent(prefix + ".CMP")))
        let palette = try Lemmings3Sprites.palette(
            Data(contentsOf: directory.appendingPathComponent(prefix + ".PAL")), over: style.palette)
        try Task.checkCancellation()
        let bank = ArtBank(style: style, sprites: sprites, palette: palette)
        artBanks[key] = bank
        return bank
    }

    private func panels(for tribe: Int) throws -> (normal: MobilePixelFrame, pressed: MobilePixelFrame?) {
        panelLock.lock()
        defer { panelLock.unlock() }
        if let cached = panelFrames[tribe] { return cached }
        let normal = try Lemmings3MobileSceneRenderer.panelFrame(directory: directory, tribe: tribe)
        let pressed = try? Lemmings3MobileSceneRenderer.panelFrame(directory: directory, tribe: tribe, pressed: true)
        panelFrames[tribe] = (normal, pressed)
        return (normal, pressed)
    }

    private func objectURL(_ reference: Int, temporary: Bool) -> URL {
        directory.appendingPathComponent(String(format: "LEVELS/%@%03d.OBS", temporary ? "TEMP" : "PERM", reference))
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum Lemmings3MobileLibraryError: Error, LocalizedError {
    case progressSave(String)

    public var errorDescription: String? {
        switch self {
        case let .progressSave(reason): L10n.text("Lemmings 3 progress could not be saved: \(reason)")
        }
    }
}
