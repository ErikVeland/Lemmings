import Foundation
import NxlvKit

public enum NeoLemmixStarter {
    public static let directoryName = "NeoLemmix_Introduction_Pack"
    public static let title = "NeoLemmix Introduction Pack"
    public static let levelCount = 120

    public enum Destination: Equatable, Sendable {
        case resume(Int)
        case play(Int)
        case browse

        public var title: String {
            switch self {
            case .resume: L10n.text("Resume lesson")
            case .play(0): L10n.text("Play Introduction")
            case let .play(index): L10n.text("Play lesson \(index + 1)")
            case .browse: L10n.text("Choose lesson")
            }
        }
    }

    /// Use stable identities. A reordered pack must not move a win to a different lesson.
    public static func destination(in pack: NeoLemmixPack, wins: Set<LevelCatalogueIdentity>,
                                   saved: LevelCatalogueIdentity? = nil,
                                   available: (NeoLemmixPackLevel) -> Bool) -> Destination {
        guard pack.title == title else { return .browse }
        func identity(_ level: NeoLemmixPackLevel) -> LevelCatalogueIdentity {
            .init(engine: .neolemmix, packID: pack.id, levelID: level.levelID)
        }
        if let saved, let index = pack.levels.firstIndex(where: { identity($0) == saved }) {
            return available(pack.levels[index]) ? .resume(index) : .browse
        }
        guard let index = pack.levels.firstIndex(where: { !wins.contains(identity($0)) }),
              available(pack.levels[index]) else { return .browse }
        return .play(index)
    }

    public static func root(in resources: URL? = Bundle.main.resourceURL) -> URL? {
        guard let root = resources?.appendingPathComponent("NeoLemmix", isDirectory: true),
              ["levels/\(directoryName)/levels.nxmi", "styles/default", "License.txt"].allSatisfy({
                  FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
              }) else { return nil }
        return root
    }

    public static func source(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Source? {
        root(in: resources).map { root in
            .init(levelsRoot: root.appendingPathComponent("levels/\(directoryName)", isDirectory: true),
                  stylesRoot: root.appendingPathComponent("styles", isDirectory: true))
        }
    }

    public static func librarySource(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Source? {
        root(in: resources).map { root in
            .init(levelsRoot: root.appendingPathComponent("levels", isDirectory: true),
                  stylesRoot: root.appendingPathComponent("styles", isDirectory: true),
                  hasPartialStyles: true)
        }
    }

    public static func openingPack(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Pack? {
        guard let source = source(in: resources) else { return nil }
        return bundledPack(in: NeoLemmixLibrary.discover([source]), resources: resources)
    }

    public static func bundledPack(in packs: [NeoLemmixLibrary.Pack],
                                   resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Pack? {
        guard let root = source(in: resources)?.levelsRoot.resolvingSymlinksInPath().standardizedFileURL else { return nil }
        return packs.first { $0.pack.title == title && $0.pack.rootURL.path == root.path }
    }

    public static func menuTitle(for destination: Destination?) -> String {
        destination?.title ?? L10n.text("Introduction")
    }

    public static func pack(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Pack? {
        guard let pack = openingPack(in: resources), pack.pack.levels.count == levelCount,
              pack.stylesRoots.count == levelCount else { return nil }
        return pack
    }
}
