import Foundation
import LemmingsAppCore
import NxlvKit

public struct SequelFanProgress: Sendable {
    private static let lock = NSLock()
    private let storage: MobileStorage
    private let name: String
    private let pack: SequelFanPack

    public init(pack: SequelFanPack, storage: MobileStorage) {
        self.pack = pack
        self.storage = storage
        name = "sequel-" + pack.id
    }

    public func population(at index: Int) -> Int {
        let startingPopulation = pack.engine == .lemmings2 ? 60 : 20
        guard let previous = adjacent(to: index, step: -1) else { return startingPopulation }
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return storage.load([String: Int].self, name: name)?[pack.levels[previous].path] ?? startingPopulation
    }

    public func nextLevel(after index: Int) -> Int? { adjacent(to: index, step: 1) }

    private func adjacent(to index: Int, step: Int) -> Int? {
        guard pack.levels.indices.contains(index), pack.levels.indices.contains(index + step) else { return nil }
        let entry = pack.levels[index]
        let adjacent = pack.levels[index + step]
        guard let number = entry.number, let adjacentNumber = adjacent.number,
              adjacentNumber == number + step, entry.style == adjacent.style,
              (entry.path as NSString).deletingLastPathComponent == (adjacent.path as NSString).deletingLastPathComponent,
              adjacent.isAvailable else { return nil }
        switch pack.engine {
        case .lemmings2:
            guard (0..<120).contains(number), (0..<120).contains(adjacentNumber),
                  number / 10 == adjacentNumber / 10 else { return nil }
        case .lemmings3:
            guard number / 100 == adjacentNumber / 100, (0...2).contains(number / 100),
                  (1...30).contains(number % 100), (1...30).contains(adjacentNumber % 100) else { return nil }
        default: return nil
        }
        return index + step
    }

    public func record(survivors: Int, at index: Int) throws {
        guard pack.levels.indices.contains(index), survivors > 0 else { return }
        Self.lock.lock()
        defer { Self.lock.unlock() }
        var results = storage.load([String: Int].self, name: name) ?? [:]
        let key = pack.levels[index].path
        guard survivors > (results[key] ?? 0) else { return }
        results[key] = survivors
        try storage.save(results, name: name)
    }
}

public final class SequelFanMobileLibrary: MobileCampaignPreviewLibrary {
    private enum Native {
        case lemmings2(Lemmings2MobileLibrary)
        case lemmings3(Lemmings3MobileLibrary)
    }

    public let pack: SequelFanPack
    public let levels: [MobileLevelSummary]
    public var displayName: String { pack.title }
    private let native: Native
    public var unavailableIndices: Set<Int> {
        Set(pack.levels.indices.filter { !pack.levels[$0].isAvailable })
    }
    private let progress: SequelFanProgress
    private let tracksProgress: Bool
    private let contentFingerprint: String

    public init(pack: SequelFanPack, directory: URL, storage: MobileStorage?, creator: String? = nil) throws {
        self.pack = pack
        tracksProgress = storage != nil
        let storage = storage ?? MobileStorage(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        progress = SequelFanProgress(pack: pack, storage: storage)
        contentFingerprint = try MobileContentFingerprint.digest(directory: directory)
        // The rendering adapters use the installed data. The fan path never selects
        // or records a stock campaign level.
        let isolated = MobileStorage(directory: storage.directory.appendingPathComponent("Fan Assets"))
        switch pack.engine {
        case .lemmings2: native = .lemmings2(try Lemmings2MobileLibrary(directory: directory, storage: isolated))
        case .lemmings3: native = .lemmings3(try Lemmings3MobileLibrary(directory: directory, storage: isolated))
        default: throw SequelFanPack.Failure.noLevels
        }
        levels = pack.levels.enumerated().map { index, entry in
            let rank = pack.engine == .lemmings2 ? Lemmings2Campaign.tribeNames[entry.style]
                : Lemmings3ClassicCampaign.Tribe(rawValue: entry.style)?.title ?? pack.title
            return .init(index: index, rank: rank, number: index + 1, title: entry.title,
                         origin: .fanMade, packName: [pack.title, creator].compactMap { $0 }.joined(separator: " · "))
        }
    }

    public private(set) lazy var progressAddresses =
        FanProgressAddress.sequelAddresses(for: pack, contentFingerprint: contentFingerprint)

    public func nextLevel(after index: Int) -> Int? { progress.nextLevel(after: index) }

    public func levelKey(at index: Int) -> String {
        guard pack.levels.indices.contains(index) else { return "" }
        return pack.levels[index].path
    }

    public func checkpointLevelIdentifier(at index: Int) throws -> String? {
        guard pack.levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        return "sequel-fan/\(pack.id)/\(index)/\(fingerprint(at: index))"
    }

    public func verificationStatus(at index: Int) -> LevelContentStatus? {
        levels.indices.contains(index) ? LevelVerificationPolicy.sequelFan(engine: pack.engine) : nil
    }

    public func loadLevel(at index: Int) throws -> MobileLevelContent {
        try load(index)
    }

    public func loadLevel(at index: Int, population: Int) throws -> MobileLevelContent {
        try load(index, population: population)
    }

    public func loadPreviewLevel(at index: Int) throws -> MobileLevelContent {
        try load(index)
    }

    private func fingerprint(at index: Int) -> String {
        let entry = pack.levels[index]
        return MobileContentFingerprint.levelFingerprint(content: contentFingerprint,
            level: pack.id + "\0" + entry.path + "\0" + entry.fingerprint)
    }

    private func load(_ index: Int, population override: Int? = nil) throws -> MobileLevelContent {
        guard let identifier = try checkpointLevelIdentifier(at: index) else { throw MobileSessionError.changedLevel }
        let entry = pack.levels[index]
        let population = override ?? progress.population(at: index)
        let fingerprint = fingerprint(at: index)
        switch native {
        case let .lemmings2(loader):
            return try loader.loadFanLevel(entry, population: population, summary: levels[index],
                identifier: identifier, fingerprint: fingerprint) { _ in }
        case let .lemmings3(loader):
            return try loader.loadFanLevel(entry, population: population, summary: levels[index],
                identifier: identifier, fingerprint: fingerprint) { _ in }
        }
    }

    public func record(_ session: any MobileGameSession, at index: Int) throws {
        let result = session.snapshot
        guard tracksProgress, result.didWin else { return }
        let survivors = (session as? Lemmings3MobileSession)?.campaignSurvivors ?? result.saved
        try progress.record(survivors: survivors, at: index)
    }
}
