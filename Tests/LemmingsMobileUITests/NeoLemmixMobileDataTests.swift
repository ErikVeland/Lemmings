import Foundation
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit
import Testing
import LemmingsMobileCore
@testable import LemmingsMobileUI

struct NeoLemmixMobileDataTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_BUNDLED_RESOURCES"] != nil))
    func opensBundledNeoLemmixWithoutAnImport() throws {
        let resources = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_BUNDLED_RESOURCES"]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MobileContentStore(root: root.appendingPathComponent("Support"))
        let directory = try #require(store.resolvedDataDirectory(for: .neoLemmix, bundledResources: resources))
        let library = try NeoLemmixMobileLibrary(directory: directory,
            storage: MobileStorage(directory: root.appendingPathComponent("Progress")))
        #expect(!library.levels.isEmpty)
        let styleResolved = library.styleResolvedLevelIndices
        let first = try #require(styleResolved.first)
        let middle = styleResolved[styleResolved.count / 2]
        let last = try #require(styleResolved.last)
        for index in Set([first, middle, last]) {
            let session = try library.loadLevel(at: index).session
            let frame = try session.render(highlight: nil)
            #expect(frame.width > 0 && frame.height > 0)
            session.tick()
            let checkpoint = try session.checkpointPayload()
            let restored = try library.loadLevel(at: index).session
            try restored.restoreCheckpointPayload(checkpoint)
            #expect(restored.snapshot == session.snapshot)
        }
        #expect(!FileManager.default.fileExists(atPath: store.root.path))
    }

    #if os(iOS) || os(tvOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_FIAT_FULL_RESOURCES"] != nil))
    func fiatLemSpotlightKeepsTheOriginalLevelRoutes() throws {
        let resources = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["LEMMINGS_FIAT_FULL_RESOURCES"]))
        let directory = resources.appendingPathComponent("NeoLemmix")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = MobileCommunityNeoSource(directory: directory, bundled: nil, storage: .init(directory: root))
        let february = try #require(Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2027, month: 2, day: 15)))
        let issue = try #require(CreatorSpotlight.published(at: february).first)
        let entries = issue.levels.map(MobileFavourites.Entry.init(spotlight:))
        let catalogue = MobileCatalogue(portsRoot: root, fanFolders: [])
        let library = MobileLibraryViewController.playlistLibrary(entries: entries, name: issue.title,
            catalogue: catalogue, neo: source, lazy: false, singleRank: "Level")

        #expect(library.levels.count == 12)
        for level in library.levels {
            #expect(level.packName == "Fiat Lem!")
            let content = try library.loadLevel(at: level.index)
            let frame = try content.session.render(highlight: nil)
            #expect(frame.width > 0 && frame.height > 0)
            content.session.tick()
            let checkpoint = try content.session.checkpointPayload()
            let restored = try library.loadLevel(at: level.index).session
            try restored.restoreCheckpointPayload(checkpoint)
            #expect(restored.snapshot == content.session.snapshot)
        }

        let entry = try #require(entries.first)
        let changed = MobileFavourites.Entry(pack: entry.pack, level: entry.level, sourceFingerprint: "changed")
        #expect(MobileLibraryViewController.playlistLibrary(entries: [changed], name: issue.title,
            catalogue: catalogue, neo: source, lazy: false).levels.isEmpty)
    }
    #endif

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_BUNDLED_RESOURCES"] != nil))
    func fanPanelPreservesTargetsAcrossSpeedAndTimeChanges() throws {
        let resources = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_BUNDLED_RESOURCES"]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try NeoLemmixMobileLibrary(directory: resources.appendingPathComponent("NeoLemmix"), storage: .init(directory: root))
        let resolved = library.styleResolvedLevelIndices
        let authored = resolved.filter { library.levels[$0].title == "Central Fear" }
        for index in authored + resolved {
            guard let level = try? library.loadLevel(at: index), level.session.snapshot.skills.count != 8 else { continue }
            let session = level.session
            let initial = session.snapshot
            for _ in 0..<100 { session.tick() }
            let frame = try session.render(highlight: nil)
            #expect(frame.width > 0 && frame.height > 0)
            for size in [MobileSize(width: 320, height: 568), .init(width: 1024, height: 768), .init(width: 1920, height: 1080)] {
                let layout = MobileHUDLayout.make(container: size, safeArea: .init(), hasRate: initial.releaseRate != nil,
                    skillCount: initial.skills.count, supportsRewind: true, hasPlayer: true, engineIdentifier: session.engineIdentifier)
                    .addingSpeedTiers(GameplaySpeed.steps)
                if size.width >= 700 {
                    #expect(layout.speedTiers == GameplaySpeed.steps)
                    #expect(layout.minimapFrame?.intersects(layout.speedTierFrame) == false)
                }
                let first = MobileHUDRenderer.targets(layout: layout, snapshot: initial, selectedSkill: 0, paused: false, speed: 1, endRunArmed: false)
                let later = MobileHUDRenderer.targets(layout: layout, snapshot: session.snapshot, selectedSkill: 0, paused: true, speed: 10, endRunArmed: false)
                #expect(first.map(\.inputFrame) == later.map(\.inputFrame))
                #expect(later.filter { if case .skill = $0.action { return true }; return false }.count == initial.skills.count)
                #expect(later.first { $0.action == .speed }?.accessibilityLabel.contains("10") == true)
            }
            print("PASS NeoLemmix \(level.summary.title), \(initial.skills.count) skills, tick \(session.snapshot.tick)")
            return
        }
        Issue.record("No supported fan level with a non-classic skill count")
    }

    @Test
    func keepsImportedLevelsWithMissingStylesVisibleAndGated() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeoLemmixMissingStyle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let pack = root.appendingPathComponent("levels", isDirectory: true)
        try FileManager.default.createDirectory(at: pack.appendingPathComponent("styles", isDirectory: true),
                                                withIntermediateDirectories: true)
        try "TITLE Example pack\n".write(to: pack.appendingPathComponent("info.nxmi"),
                                            atomically: true, encoding: .utf8)
        try "LEVEL community.nxlv\n".write(to: pack.appendingPathComponent("levels.nxmi"),
                                              atomically: true, encoding: .utf8)
        try """
        TITLE Community level
        ID x0000000000000001
        WIDTH 160
        HEIGHT 80
        LEMMINGS 1
        SAVE_REQUIREMENT 1
        $TERRAIN
          STYLE missing_community_style
          PIECE block
          X 0
          Y 0
        $END
        """.write(to: pack.appendingPathComponent("community.nxlv"),
                  atomically: true, encoding: .utf8)

        let library = try NeoLemmixMobileLibrary(directory: pack,
            storage: MobileStorage(directory: root.appendingPathComponent("Progress", isDirectory: true)))
        #expect(library.levels.count == 1)
        #expect(library.levels[0].title == "Community level")
        #expect(library.styleResolvedLevelIndices.isEmpty)
        #expect(library.styleErrors[0]?.contains("missing_community_style/block") == true)

        do {
            _ = try library.loadLevel(at: 0)
            Issue.record("A level with a missing style started without a gate.")
        } catch {
            #expect(error.localizedDescription == NxlvKit.L10n.text("Level unavailable") + " — Community level")
        }

        // The worker must load the revision selected in the menu, even if
        // an import replaces the file before the first preview starts.
        let loader = library.makePreviewLoader()
        let level = pack.appendingPathComponent("community.nxlv")
        let replacement = try String(contentsOf: level, encoding: .utf8)
            .replacingOccurrences(of: "Community level", with: "Different level")
        try replacement.write(to: level, atomically: true, encoding: .utf8)
        do {
            _ = try await loader.prepare(0)
            Issue.record("The worker opened a replacement level.")
        } catch MobileSessionError.changedLevel {
        } catch {
            Issue.record("The worker rescanned the replacement. \(error.localizedDescription)")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_NEOLEMMIX_DATA"] != nil))
    func opensRendersAndRestoresEverySupportedPlayerOwnedNeoLemmixLevel() throws {
        let sourcePath = try #require(ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_NEOLEMMIX_DATA"])
        let source = URL(fileURLWithPath: sourcePath, isDirectory: true)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeoLemmixMobileData-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = MobileContentStore(root: root.appendingPathComponent("Support", isDirectory: true))
        try store.install(directory: source, for: .neoLemmix)
        let library = try NeoLemmixMobileLibrary(
            directory: store.dataDirectory(for: .neoLemmix),
            storage: MobileStorage(directory: root.appendingPathComponent("Progress", isDirectory: true)))
        #expect(!library.levels.isEmpty)
        let supportedIndices = library.styleResolvedLevelIndices
        #expect(!supportedIndices.isEmpty)

        for index in supportedIndices {
            let session = try library.loadLevel(at: index).session
            let frame = try session.render(highlight: nil)
            #expect(frame.width > 0)
            #expect(frame.height > 0)
            session.tick()

            let checkpoint = try session.checkpointPayload()
            let resumed = try library.loadLevel(at: index).session
            try resumed.restoreCheckpointPayload(checkpoint)
            #expect(resumed.snapshot == session.snapshot)
        }
    }
}
