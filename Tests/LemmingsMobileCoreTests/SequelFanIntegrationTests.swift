import Foundation
import LemmingsAppCore
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct SequelFanIntegrationTests {
    private static let environment = ProcessInfo.processInfo.environment
    private static let fixturePaths = environment["LEMMINGS_SEQUEL_FAN_FIXTURES"]
    private static let assetPaths = environment["LEMMINGS_SEQUEL_FAN_ASSETS"]
    private static let community = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/CommunityPacks")

    @MainActor @Test func bundledPacksOpenWithoutImportsAndKeepTheirIDsAfterRestoration() async throws {
        let temporary = try AppStorage.temporary(named: "BundledSequels")
        defer { temporary.removeTemporaryFiles() }
        let root = Self.community.appendingPathComponent(SequelFanPackStore.restorationFolder)
        let store = SequelFanPackStore(directory: temporary.applicationSupport, bundled: root)
        let browser = try #require(await MobileCatalogueLoader().load(
            resources: Self.community, support: temporary.applicationSupport, sequelStore: store))
        let listings = store.listings()
        #expect(listings.count == 17)
        #expect(listings.filter { $0.engine == .lemmings2 }.reduce(0) { $0 + $1.levelCount } == 408)
        #expect(listings.filter { $0.engine == .lemmings3 }.reduce(0) { $0 + $1.levelCount } == 125)
        let packs = browser.packs(in: .fan)
        #expect(packs.map(\.id) == listings.map(\.id))
        let tree = FanLevelOrganisation.library(packs.map(\.fanBrowserPack))
        #expect(Set(tree.packIDs) == Set(listings.map(\.id)))
        for engine in [LevelSourceEngine.lemmings2, .lemmings3] {
            let group = try #require(tree.group(at: [engine.rawValue]))
            #expect(Set(group.packIDs) == Set(listings.filter { $0.engine == engine }.map(\.id)))
            #expect(group.levelCount == (engine == .lemmings2 ? 408 : 125))
            #expect(group.navigationTitle.contains(group.countLabel))
        }
        let restored = SequelFanPackStore(directory: temporary.applicationSupport, restoration: root, bundled: root)
        #expect(restored.listings() == listings)
        for listing in listings {
            let pack = try store.pack(id: listing.id)
            #expect(pack.levels.count == listing.levelCount)
            #expect(pack.levels.allSatisfy { $0.isAvailable })
            #expect(try restored.pack(id: listing.id).levels.map(\.fingerprint) == pack.levels.map(\.fingerprint))
            #expect(browser.pack(forLevelIdentifier: "sequel-fan/\(pack.id)/0/revision")?.id == pack.id)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: temporary.applicationSupport.path).isEmpty)
        let archives = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let archive = try #require(archives.first { $0.pathExtension == "zip" })
        let imports = SequelFanPackStore(directory: temporary.applicationSupport)
        let existing = try imports.install(from: archive)
        #expect(listings.contains { $0.id == existing.id })
        #expect(Set(restored.listings().map(\.id)) == Set(listings.map(\.id)))
        #expect(restored.listings().count == listings.count)
        #expect(try restored.pack(id: existing.id).levels.count == existing.levelCount)
    }

    @MainActor @Test(.enabled(if: assetPaths != nil, "Requires native sequel assets"))
    func bundledLevelsLoadWithNativeData() throws {
        let assets = URL(fileURLWithPath: try #require(Self.assetPaths))
        let temporary = try AppStorage.temporary(named: "SequelRuntimes")
        defer { temporary.removeTemporaryFiles() }
        let store = SequelFanPackStore(directory: temporary.applicationSupport,
            bundled: Self.community.appendingPathComponent(SequelFanPackStore.restorationFolder))
        var count = 0
        for listing in store.listings() {
            let pack = try store.pack(id: listing.id)
            let root = assets.appendingPathComponent(pack.engine == .lemmings2 ? "Lemm2" : "LEM3CD")
            let library = try SequelFanMobileLibrary(pack: pack, directory: root, storage: nil)
            for index in library.levels.indices {
                let content = try library.loadLevel(at: index)
                content.session.tick()
                if index == 0 {
                    let payload = try content.session.prepareCheckpointPayload().encode()
                    let reopened = try SequelFanMobileLibrary(pack: store.pack(id: listing.id), directory: root, storage: nil)
                    let resumed = try reopened.loadLevel(at: index)
                    try resumed.session.restoreCheckpointPayload(payload)
                    #expect(resumed.session.snapshot == content.session.snapshot)
                    #expect(try resumed.session.render(highlight: nil).width > 0)
                }
                count += 1
            }
        }
        #expect(count == 533)
    }

    @Test func packProgressKeepsTribesAndOwnersIndependent() throws {
        let temporary = try AppStorage.temporary(named: "SequelFan")
        defer { temporary.removeTemporaryFiles() }
        let files = ["LEVEL010.DAT": l2Level("One"), "LEVEL011.DAT": l2Level("Two"),
                     "LEVEL013.DAT": l2Level("Gap"), "LEVEL020.DAT": l2Level("Other", style: 2)]
        let source = temporary.resources.appendingPathComponent("Test pack")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for (name, bytes) in files { try bytes.write(to: source.appendingPathComponent(name)) }
        let packages = SequelFanPackStore(directory: temporary.applicationSupport)
        let listing = try packages.install(from: source)
        #expect(try packages.install(from: source) == listing)
        let reopened = SequelFanPackStore(directory: temporary.applicationSupport)
        let pack = try reopened.pack(id: listing.id)
        #expect(pack.levels.map(\.title) == ["One", "Two", "Gap", "Other"])
        let catalogue = MobileCatalogue(portsRoot: temporary.resources, sequelStore: reopened)
        #expect(catalogue.pack(forLevelIdentifier: "sequel-fan/\(pack.id)/1/revision")?.id == pack.id)

        let firstOwner = MobileStorage(directory: temporary.applicationSupport.appendingPathComponent("first"))
        let secondOwner = MobileStorage(directory: temporary.applicationSupport.appendingPathComponent("second"))
        let first = SequelFanProgress(pack: pack, storage: firstOwner)
        try first.record(survivors: 42, at: 0)
        let afterRelaunch = SequelFanProgress(pack: pack, storage: firstOwner)
        #expect(afterRelaunch.population(at: 1) == 42)
        #expect(afterRelaunch.population(at: 2) == 60)
        #expect(afterRelaunch.nextLevel(after: 0) == 1)
        #expect(afterRelaunch.nextLevel(after: 1) == nil)
        #expect(SequelFanProgress(pack: pack, storage: secondOwner).population(at: 1) == 60)

        let otherPack = try SequelFanPack(title: "Other", files: [
            "LEVEL010.DAT": l2Level("Different"), "LEVEL011.DAT": l2Level("Two"),
        ])
        #expect(SequelFanProgress(pack: otherPack, storage: firstOwner).population(at: 1) == 60)
    }

    @MainActor @Test(.enabled(if: fixturePaths != nil && assetPaths != nil, "Requires local sequel assets and public fan downloads"))
    func sourceDownloadsOpenWithNativeAssets() throws {
        let root = URL(fileURLWithPath: try #require(Self.assetPaths))
        let downloads = try sourceDownloads()
        #expect(downloads.count == SequelFanSource.catalogue.count)
        let temporary = try AppStorage.temporary(named: "SequelFanSources")
        defer { temporary.removeTemporaryFiles() }
        let packages = SequelFanPackStore(directory: temporary.applicationSupport)
        var count = 0
        for download in downloads {
            let listing = try packages.install(from: download)
            #expect(listing.sourcePage != nil)
            if download.pathExtension.lowercased() == "dat" {
                #expect(listing.creator == "geoo" || listing.creator == "weirdybeardy")
                #expect(listing.levelCount == 1)
                #expect(listing.title != download.deletingPathExtension().lastPathComponent)
            }
            let pack = try packages.pack(id: listing.id)
            count += pack.levels.count
            let assets = root.appendingPathComponent(pack.engine == .lemmings2 ? "Lemm2" : "LEM3CD")
            let library = try SequelFanMobileLibrary(pack: pack, directory: assets, storage: nil)
            let probe = try #require(library.levels.indices.first { !library.unavailableIndices.contains($0) })
            let level = try library.loadLevel(at: probe)
            for _ in 0..<3 { level.session.tick() }
            let payload = try level.session.prepareCheckpointPayload().encode()
            let resumed = try SequelFanMobileLibrary(pack: packages.pack(id: listing.id), directory: assets, storage: nil)
            let restored = try resumed.loadLevel(at: probe)
            try restored.session.restoreCheckpointPayload(payload)
            #expect(restored.session.snapshot == level.session.snapshot)
            #expect(try restored.session.render(highlight: nil).width > 0)
        }
        #expect(count == 534)
    }

    @MainActor @Test(.enabled(if: fixturePaths != nil && assetPaths != nil
        && environment["LEMMINGS_SEQUEL_FAN_FULL_AUDIT"] == "1", "Requires the full local source audit"))
    func allSourceLevelsConstructNativeRuntimes() throws {
        let root = URL(fileURLWithPath: try #require(Self.assetPaths))
        let downloads = try sourceDownloads()
        let temporary = try AppStorage.temporary(named: "SequelFanAudit")
        defer { temporary.removeTemporaryFiles() }
        let packages = SequelFanPackStore(directory: temporary.applicationSupport)
        let tribes = root.appendingPathComponent("Lemm2")
        let chronicles = root.appendingPathComponent("LEM3CD")
        let masks = try Lemmings2TerrainMasks(root: tribes)
        let l2Styles = try Lemmings2Campaign.styleNames.map {
            try Lemmings2Style(data: Data(contentsOf: tribes.appendingPathComponent("STYLES/" + $0 + ".DAT")))
        }
        let l3Styles = try (1...3).map {
            try Lemmings3Style(directory: chronicles.appendingPathComponent("STYLES"), number: $0)
        }
        var count = 0
        var autoFillerLevels = 0
        var autoFillerEmissionLevels = 0
        var exitlessFiles = 0
        var failures: [String] = []
        for download in downloads {
            let listing = try packages.install(from: download)
            let pack = try packages.pack(id: listing.id)
            for (index, entry) in pack.levels.enumerated() {
                do {
                    switch pack.engine {
                    case .lemmings2:
                        let level = try Lemmings2Level(data: entry.data)
                        let style = l2Styles[entry.style]
                        if entry.fingerprint == "7ab6a28304e09f0c08dbb12fa20b096f02de6ea89148b7b42cd72ff036423318" {
                            let objects = try Lemmings2Objects(level: level, style: style)
                            #expect(level.title.isEmpty)
                            #expect(objects.parts.allSatisfy { $0.type != 3 })
                            #expect(throws: SequelDataError.self) {
                                try Lemmings2Runtime(level: level, style: style, masks: masks)
                            }
                            exitlessFiles += 1
                            continue
                        }
                        var runtime = try Lemmings2Runtime(level: level, style: style, masks: masks)
                        if !runtime.configuration.autoFillers.isEmpty {
                            autoFillerLevels += 1
                            var emits = false
                            for _ in 0..<80 {
                                runtime.step()
                                emits = emits || !runtime.fillParticles.isEmpty
                            }
                            if emits { autoFillerEmissionLevels += 1 }
                            // The source in this level opens on a solid pixel.
                            #expect(emits == !(pack.title == "Lemmings 2 Pack" && entry.path == "LEVEL094.DAT"),
                                    "Unexpected auto-filler emission in \(entry.path)")
                            let initial = try Lemmings2Runtime(level: level, style: style, masks: masks)
                            let recovery = L2RunRecovery(
                                progress: .init(tribe: level.style, level: 0, results: [:]), inputs: [])
                            var checkpoint = RunRecovery(engine: "test", profileID: "fan", runID: UUID(),
                                dataSetID: "lemmings2", levelIndex: 0, levelFingerprint: level.fingerprint,
                                initialStateHash: try L2RunRecovery.stateHash(initial, includeConfiguration: true),
                                tick: runtime.tick, events: [], stateHash: try L2RunRecovery.stateHash(runtime),
                                usedRewind: false, nukeCount: 0, rewindCount: 0, undoCount: 0,
                                selectedSkill: 0, scrollX: 0, scrollY: 0, l2: recovery, sourcePath: tribes.path)
                            checkpoint.sequelFan = .init(packID: pack.id, levelIndex: index, population: 60)
                            let saved = try JSONDecoder().decode(RunRecovery.self, from: JSONEncoder().encode(checkpoint))
                            let (restored, _, _) = try recovery.restore(initial: initial, checkpoint: saved)
                            #expect(restored.tick == runtime.tick)
                            #expect(restored.pixels == runtime.pixels)
                        }
                        if pack.title == "Tribes of Steel", entry.number.map({ $0 % 10 == 9 }) == true {
                            #expect(runtime.configuration.entrances.count == 10)
                        }
                    case .lemmings3:
                        let level = try Lemmings3Level(data: entry.data)
                        let permanent = try Lemmings3Objects(data: try #require(entry.permanentObjects))
                        let temporary = try Lemmings3Objects(data: try #require(entry.temporaryObjects))
                        _ = try Lemmings3Runtime(level: level, style: l3Styles[entry.style - 1],
                                                 permanent: permanent, temporary: temporary)
                    default: throw SequelFanPack.Failure.noLevels
                    }
                    count += 1
                } catch {
                    failures.append("\(pack.title) · \(entry.path) · \(error.localizedDescription)")
                }
            }
        }
        print("Native runtime construction passed for \(count) level files.")
        for failure in failures { Issue.record(Comment(rawValue: failure)) }
        #expect(count == 533)
        #expect(autoFillerLevels == 8)
        #expect(autoFillerEmissionLevels == 7)
        #expect(exitlessFiles == 1)
    }

    private func sourceDownloads() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: try #require(Self.fixturePaths)), includingPropertiesForKeys: nil)
            .filter { ["zip", "dat"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func l2Level(_ title: String, style: UInt8 = 1) -> Data {
        var header = [UInt8](repeating: 0, count: 74)
        header.replaceSubrange(0..<title.utf8.count, with: title.utf8)
        var chunks = Data("L2LV".utf8)
        for (tag, body) in [("L2LH", header), ("L2MH", [style, 0, 0, 0]), ("L2MP", []), ("L2BO", [])] {
            chunks.append(contentsOf: tag.utf8)
            chunks.append(contentsOf: [0, 0, 0, UInt8(body.count)])
            chunks.append(contentsOf: body)
        }
        return Data("FORM".utf8) + Data([0, 0, 0, UInt8(chunks.count)]) + chunks
    }
}
