import Foundation
import LemmingsAppCore
import NxlvKit

/// A group of packs the player picks from on the home page.
public enum MobileFamily: String, CaseIterable, Codable, Sendable {
    case classic
    case ohNo
    case holiday
    case ohYes
    case fan

    public var title: String {
        switch self {
        case .classic: return L10n.text("Classic Lemmings")
        case .ohNo: return L10n.text("Oh No! More Lemmings")
        case .holiday: return L10n.text("Holiday Lemmings")
        case .ohYes: return L10n.text("Oh Yes! More Lemmings")
        case .fan: return L10n.text("Fan Lemmings")
        }
    }
}

/// One playable collection of levels: an official release or a fan pack.
public struct MobileContentPack: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// A stock release folder under the ports root.
        case release(folder: String, title: ClassicTitle)
        /// Project-authored native levels with an independent save identity.
        case authoredStarter(folder: String)
        case fan(file: URL)
        case sequelFan(SequelFanPackStore.Listing)
    }

    /// Stable across launches and across the folder a pack happens to live in.
    public let id: String
    public let family: MobileFamily
    public let title: String
    public let source: Source
    /// Known without opening the pack. Nil when it has not been measured.
    public let levelCount: Int?

    public var fanBrowserPack: FanLevelOrganisation.Pack {
        if case let .sequelFan(listing) = source {
            return .init(id: id, title: title, engine: listing.engine, levelCount: listing.levelCount, creator: listing.creator)
        }
        return .init(id: id, title: title, levelCount: levelCount)
    }
}

/// Lists every pack the app can play and opens them on demand.
///
/// Official releases come from small stock folders. Fan packs come from any
/// number of folders, such as the bundled set, downloads and player imports.
public final class MobileCatalogue {
    private static let releases: [(family: MobileFamily, title: ClassicTitle, folder: String, count: Int)] = [
        (.classic, .lemmings, "lemmings_dos_1991-07-30", 120),
        (.ohNo, .ohNoMoreLemmings, "oh_no_more_lemmings_dos-1991-11-14_2232", 100),
        (.holiday, .xmasLemmings1991, "xmas_dos_XmasLemmingsV1.9", 4),
        (.holiday, .xmasLemmings1992, "xmas_dos_XmasLemmingsV1.9a1", 4),
        (.holiday, .holidayLemmings1993, "holiday_native_1993", 32),
        (.holiday, .holidayLemmings1994, "holiday_native_1994", 32),
        (.ohYes, .ohYesMoreLemmings, "amiga_extracted", 60),
    ]

    public let portsRoot: URL
    public let fanFolders: [URL]
    public let sequelStore: SequelFanPackStore?
    private var measuredCounts: [String: Int]
    private let bundledScope: BundledPlayableScope?
    private var excludedCounts: [String: Int] = [:]
    private var opened: [(id: String, library: any MobileGameLibrary)] = []

    /// - Parameters:
    ///   - portsRoot: Holds the stock release folders.
    ///   - fanFolders: Folders of fan pack ZIPs, most preferred first. A folder may hold a
    ///     `level-counts.json` that maps file names to level counts.
    public init(portsRoot: URL, fanFolders: [URL] = [], bundledScope: BundledPlayableScope? = nil,
                sequelStore: SequelFanPackStore? = nil) {
        self.portsRoot = portsRoot
        self.sequelStore = sequelStore
        self.fanFolders = fanFolders
        self.bundledScope = bundledScope ?? GameResources.resourceURL.flatMap { try? BundledPlayableScope(resources: $0) }
        var counts: [String: Int] = [:]
        for folder in fanFolders {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("level-counts.json")),
                  let index = try? JSONDecoder().decode([String: Int].self, from: data) else { continue }
            for (name, count) in index where count >= 0 && counts[name] == nil { counts[name] = count }
        }
        measuredCounts = counts
        if let scope = self.bundledScope {
            for file in fanFiles() where scope.applies(to: file) {
                guard let pack = try? ClassicFanPack(url: file) else { continue }
                excludedCounts[file.standardizedFileURL.path] = scope.members(in: file, archiveSHA256: pack.fingerprint).count
            }
        }
    }

    public func updateMeasuredCounts(_ counts: [String: Int]) { measuredCounts.merge(counts) { _, measured in measured } }

    // MARK: - Packs

    /// Families that have at least one pack present, in display order.
    public var families: [MobileFamily] {
        MobileFamily.allCases.filter { !packs(in: $0).isEmpty }
    }

    public func packs(in family: MobileFamily) -> [MobileContentPack] {
        switch family {
        case .classic, .ohNo, .holiday, .ohYes:
            let releases = Self.releases.filter { $0.family == family }.compactMap { release -> MobileContentPack? in
                let folder = portsRoot.appendingPathComponent(release.folder)
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
                      isDirectory.boolValue else { return nil }
                return MobileContentPack(id: "release/" + release.title.rawValue, family: family,
                                         title: release.title.displayName,
                                         source: .release(folder: release.folder, title: release.title),
                                         levelCount: release.count)
            }
            if family == .classic, releases.isEmpty,
               GameStarterContent.isStarter(directory: portsRoot.appendingPathComponent("ultimate_lemmix_starter")) {
                return [.init(id: "authored/" + GameStarterContent.identifier, family: .classic,
                              title: GameStarterContent.displayName,
                              source: .authoredStarter(folder: "ultimate_lemmix_starter"), levelCount: 3)]
            }
            return releases
        case .fan:
            return fanFiles().map { file in
                MobileContentPack(id: ClassicFanPack.catalogueID(file), family: .fan,
                                  title: ClassicFanPack.displayName(of: file), source: .fan(file: file),
                                  levelCount: measuredCounts[file.lastPathComponent].map {
                                      max(0, $0 - (excludedCounts[file.standardizedFileURL.path] ?? 0))
                                  })
            } + (sequelStore?.listings() ?? []).map { pack in
                MobileContentPack(id: pack.id, family: .fan, title: pack.title,
                                  source: .sequelFan(pack), levelCount: pack.levelCount)
            }
        }
    }

    /// Read known source evidence without opening or hashing every unopened pack.
    public func verificationStatus(for pack: MobileContentPack) -> LevelContentStatus? {
        switch pack.source {
        case let .fan(file): LevelVerificationPolicy.classicFan(archive: file)
        case let .sequelFan(pack): LevelVerificationPolicy.sequelFan(engine: pack.engine)
        case .authoredStarter: .complete
        case let .release(folder, title):
            LevelVerificationPolicy.isShippedClassic(
                directory: title == .ohYesMoreLemmings ? portsRoot : portsRoot.appendingPathComponent(folder),
                title: title) ? .complete : nil
        }
    }

    public func pack(id: String) -> MobileContentPack? {
        if id == "authored/" + GameStarterContent.identifier,
           GameStarterContent.isStarter(directory: portsRoot.appendingPathComponent("ultimate_lemmix_starter")) {
            return .init(id: id, family: .classic, title: GameStarterContent.displayName,
                         source: .authoredStarter(folder: "ultimate_lemmix_starter"), levelCount: 3)
        }
        if id.hasPrefix("release/") {
            return MobileFamily.allCases.lazy.filter { $0 != .fan }.flatMap { self.packs(in: $0) }.first { $0.id == id }
        }
        return packs(in: .fan).first { $0.id == id }
    }

    /// The pack a saved level identifier belongs to.
    public func pack(forLevelIdentifier identifier: String) -> MobileContentPack? {
        if identifier.hasPrefix(GameStarterContent.identifier + "/") {
            return pack(id: "authored/" + GameStarterContent.identifier)
        }
        let parts = identifier.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if ["fan", "sequel-fan"].contains(parts.first ?? ""), parts.count > 1 { return pack(id: parts[1]) }
        // Official identifiers start with the release name: "lemmings-LEVEL-120/Fun/1".
        guard let key = parts.first?.split(separator: "-").first,
              let title = ClassicTitle(rawValue: String(key)) else { return nil }
        return pack(id: "release/" + title.rawValue)
    }

    private func fanFiles() -> [URL] {
        var result: [String: URL] = [:]
        for folder in fanFolders {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where file.pathExtension.lowercased() == "zip"
                && (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                // The earlier folder wins, so a bundled pack is never replaced by a download.
                let key = ClassicFanPack.catalogueID(file)
                if result[key] == nil { result[key] = file }
            }
        }
        return result.values.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Every installed fan level, for a run that visits each once. Reading all packs takes a few seconds,
    /// so call it away from the main thread.
    public func fanPool() -> (entries: [MobileFavourites.Entry], packs: Int) {
        var pool: [MobileFavourites.Entry] = []
        var packs = 0
        for pack in self.packs(in: .fan) {
            guard !Task.isCancelled else { break }
            guard case let .fan(file) = pack.source, let reader = try? ClassicFanPack(url: file) else { continue }
            let found = bundledScope?.entries(in: reader) ?? reader.entries()
            guard !found.isEmpty else { continue }
            packs += 1
            pool += found.map { MobileFavourites.Entry(pack: pack.id, level: $0.key, title: $0.label) }
        }
        return (pool, packs)
    }

    // MARK: - Opening

    /// Opens a pack. The last few stay in memory, so paging back and forth is instant.
    public func library(for pack: MobileContentPack, sequelStorage: MobileStorage? = nil) throws -> any MobileGameLibrary {
        if let hit = opened.first(where: { $0.id == pack.id }) { return hit.library }
        let library: any MobileGameLibrary
        switch pack.source {
        case let .release(_, title) where title == .ohYesMoreLemmings:
            library = try ClassicOhYesMobileLibrary(portsRoot: portsRoot)
        case let .release(folder, _):
            library = try ClassicMobileLibrary(directory: portsRoot.appendingPathComponent(folder))
        case let .authoredStarter(folder):
            library = try ClassicMobileLibrary(directory: portsRoot.appendingPathComponent(folder))
        case let .fan(file):
            library = try ClassicFanMobileLibrary(packURL: file, portsRoot: portsRoot, bundledScope: bundledScope)
        case let .sequelFan(listing):
            let kind: MobileGameDataKind = listing.engine == .lemmings2 ? .lemmings2 : .lemmings3
            guard let directory = try MobileContentStore().resolvedDataDirectory(for: kind) else {
                throw SequelDataError.invalid(L10n.text("Import your \(kind.displayTitle) game data first."))
            }
            let source = try (sequelStore ?? .standard()).pack(id: listing.id)
            library = try SequelFanMobileLibrary(pack: source, directory: directory, storage: sequelStorage, creator: listing.creator)
        }
        opened.append((pack.id, library))
        if opened.count > 3 { opened.removeFirst() }
        return library
    }
}
