import CoreGraphics
import Foundation
import CryptoKit
import LemmingsMobileCore
import NxlvKit

@MainActor
struct DioramaLibrary: Identifiable {
    let id: String
    let title: String
    let levels: [MobileLevelSummary]
    struct Opened {
        let content: MobileLevelContent
        var loadSkillIcons: (@MainActor () -> [CGImage?])? = nil
    }

    let open: (Int) throws -> Opened

    init(_ library: any MobileGameLibrary, id: String) {
        self.id = id
        title = library.displayName
        levels = library.levels
        open = { .init(content: try library.levelForInspection(at: $0)) }
    }

    private init(id: String, title: String, levels: [MobileLevelSummary],
                 open: @escaping (Int) throws -> Opened) {
        self.id = id
        self.title = title
        self.levels = levels
        self.open = open
    }

    static let workshop = DioramaLibrary(id: "workshop", title: "Workshop",
        levels: MobileDioramaWorkshop.levels, open: { .init(content: try MobileDioramaWorkshop.open(index: $0)) })

    private static func neoSkillIcons(_ controls: [NeoLemmixSkill], styles: URL, theme: String) -> [CGImage?] {
        guard !controls.isEmpty,
              let pixels = try? NeoLemmixSpritePixels(stylesRootURL: styles, themeStyle: theme) else { return [] }
        return controls.map { skill in
            // Representative poses mirror the desktop NeoLemmix skill panel.
            let pose: (NeoLemmixAction, Int, NeoLemmixDirection) = switch skill {
            case .walker, .cloner: (.walking, 1, .right)
            case .jumper: (.jumping, 0, .right)
            case .shimmier: (.shimmying, 1, .right)
            case .slider: (.sliding, 0, .left)
            case .climber: (.climbing, 3, .right)
            case .swimmer: (.swimming, 2, .right)
            case .floater: (.floating, 4, .right)
            case .glider: (.gliding, 4, .right)
            case .disarmer: (.disarming, 6, .right)
            case .bomber: (.ohNo, 7, .right)
            case .stoner: (.stoneFinish, 0, .right)
            case .blocker: (.blocking, 0, .right)
            case .platformer: (.platforming, 1, .right)
            case .builder: (.building, 1, .right)
            case .stacker: (.stacking, 0, .right)
            case .laserer: (.lasering, 0, .right)
            case .basher: (.bashing, 0, .right)
            case .fencer: (.fencing, 1, .right)
            case .miner: (.mining, 12, .right)
            case .digger: (.digging, 4, .right)
            }
            func image(_ direction: NeoLemmixDirection) -> CGImage? {
                for source in [NeoLemmixArtwork.Source.hr, .standard] {
                    if let frame = pixels.frame(action: pose.0, direction: direction, animationFrame: pose.1,
                                                traits: [], source: source) { return frame.image }
                }
                return nil
            }
            guard let primary = image(pose.2) else { return nil }
            guard skill == .cloner, let secondary = image(.left) else { return primary }
            let width = primary.width + secondary.width
            let height = max(primary.height, secondary.height)
            guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return primary }
            cg.interpolationQuality = .none
            cg.draw(secondary, in: CGRect(x: 0, y: 0, width: secondary.width, height: secondary.height))
            cg.draw(primary, in: CGRect(x: secondary.width, y: 0, width: primary.width, height: primary.height))
            return cg.makeImage() ?? primary
        }
    }

    static func load(folder: URL, storage: MobileStorage) -> [Self] {
        var libraries: [Self] = []
        let fm = FileManager.default
        let children = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles)) ?? []
        let portsCandidate = folder.appendingPathComponent("Ports", isDirectory: true)
        let ports = fm.fileExists(atPath: portsCandidate.path) ? portsCandidate : folder
        let portChildren = (try? fm.contentsOfDirectory(at: ports, includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles)) ?? []
        let directories = Set([folder, ports] + children + portChildren).sorted { $0.path < $1.path }
        for directory in directories {
            if let classic = try? ClassicMobileLibrary(directory: directory) {
                libraries.append(.init(classic, id: "classic/" + classic.dataSet.identifierKey))
            }
            if let tribes = try? Lemmings2MobileLibrary(directory: directory, storage: storage) {
                libraries.append(.init(tribes, id: "tribes/" + directory.lastPathComponent))
            }
            if let chronicles = try? Lemmings3MobileLibrary(directory: directory, storage: storage) {
                libraries.append(.init(chronicles, id: "chronicles/" + directory.lastPathComponent))
            }
        }
        let fans = folder.appendingPathComponent("LevelPacks", isDirectory: true)
        let catalogue = MobileCatalogue(portsRoot: ports, fanFolders: [fans, folder])
        let opened = Set(libraries.map(\.title))
        for pack in MobileFamily.allCases.flatMap({ catalogue.packs(in: $0) }) where !opened.contains(pack.title) {
            if let library = try? catalogue.library(for: pack) {
                libraries.append(.init(library, id: pack.id))
            }
        }
        let neoFolder = folder.appendingPathComponent("NeoLemmix", isDirectory: true)
        let sources = [folder, neoFolder].map {
            NeoLemmixLibrary.Source(levelsRoot: MobileNeoLemmixDataLayout.levelsRoot(in: $0),
                                    stylesRoot: MobileNeoLemmixDataLayout.stylesRoot(in: $0))
        }
        let neoPacks = NeoLemmixLibrary.discover(sources)
        // Only use Macintosh assets from this explicit resource root. An
        // unconverted store install does not gain any original game artwork.
        let macArtwork = !neoPacks.isEmpty && fm.fileExists(atPath: folder.appendingPathComponent("MacArtwork").path)
            ? NeoLemmixMacArtwork(resources: folder) : nil
        for pack in neoPacks {
            let levels = pack.pack.levels.enumerated().map { index, level in
                MobileLevelSummary(index: index, rank: level.groups.last ?? pack.pack.title, number: index + 1,
                    title: level.title, origin: .fanMade, packName: pack.pack.title)
            }
            libraries.append(.init(id: "neo/\(pack.pack.id)", title: pack.pack.title, levels: levels) { index in
                guard levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
                let entry = pack.pack.levels[index]
                guard let styles = pack.stylesRoot(for: entry) else { throw DioramaLibraryError.missingStyles }
                let data = try Data(contentsOf: entry.url)
                guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                      let level = NxlvLevel(text: text) else { throw MobileSessionError.changedLevel }
                let stylesResult = NxlvStyleResolver(stylesRootURL: styles).resolve(level: level)
                let result = NxlvRenderer(retainsVisualLayers: true, macArtwork: macArtwork, highResolution: true,
                                         retainsSpatialTerrainDetails: true)
                    .render(level: level, resolution: stylesResult)
                guard let art = result.renderedLevel, !result.hasErrors, stylesResult.isComplete,
                      NeoLemmixRules.unsupportedFeatures(level: level, renderedLevel: art).isEmpty
                else { throw DioramaLibraryError.incompleteLevel }
                let engine = try NeoLemmixSimulation(level: level, renderedLevel: art)
                let controls = NxlvSkill.allCases.filter { level.skillQuantities[$0] != nil }.map(NeoLemmixSkill.init)
                var fingerprint = SHA256()
                fingerprint.update(data: data)
                for asset in stylesResult.assets {
                    for url in (asset.graphicURLs + [asset.metadataURL].compactMap { $0 }).sorted(by: { $0.path < $1.path }) {
                        fingerprint.update(data: Data(url.lastPathComponent.utf8))
                        fingerprint.update(data: try Data(contentsOf: url))
                    }
                }
                let hash = fingerprint.finalize().map { String(format: "%02x", $0) }.joined()
                let session = NeoLemmixMobileSession(simulation: engine, controls: controls,
                    engineFingerprint: "neolemmix-mobile-runtime-v1", levelIdentifier: "neolemmix/\(pack.pack.id)/\(entry.levelID)",
                    levelIndex: index, levelFingerprint: hash)
                session.dioramaArtwork = art.terrainRGBA
                session.dioramaHighResolutionArtwork = art.macTerrainRGBA
                session.dioramaSpatialTerrainDetails = art.spatialTerrainDetails
                session.dioramaAuthoredSurface = NeoLemmixMobileSession.dioramaSurface(for: level)
                return .init(content: .init(summary: levels[index], session: session)) {
                    neoSkillIcons(controls, styles: styles, theme: level.themeStyle)
                }
            })
        }
        var seen: Set<String> = []
        return libraries.filter { seen.insert($0.id).inserted }
    }
}

enum DioramaLibraryError: LocalizedError {
    case missingStyles, incompleteLevel, noLibraries

    var errorDescription: String? {
        switch self {
        case .missingStyles: L10n.text("This level’s NeoLemmix styles are missing.")
        case .incompleteLevel: L10n.text("This level uses assets or rules that this build cannot load.")
        case .noLibraries: L10n.text("This folder has no supported game data.")
        }
    }
}
