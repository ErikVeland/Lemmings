import Foundation
import LemmingsAppCore
import LemmingsMobileCore
import NxlvKit
import Testing

struct NativeReleaseCatalogueTests {
    private static let resources = ProcessInfo.processInfo.environment["LEMMINGS_RELEASE_RESOURCES"]

    @Test(.enabled(if: resources != nil, "Requires the prepared release resources"))
    func everyClassicAndSequelLevelStartsWithoutImports() throws {
        let root = URL(fileURLWithPath: try #require(Self.resources))
        let ports = root.appendingPathComponent("Ports")
        let scratch = try AppStorage.temporary(named: "ReleaseCatalogue")
        defer { scratch.removeTemporaryFiles() }
        let storage = MobileStorage(directory: scratch.applicationSupport)
        let store = SequelFanPackStore(directory: scratch.applicationSupport,
            bundled: root.appendingPathComponent(SequelFanPackStore.restorationFolder))
        let catalogue = MobileCatalogue(portsRoot: ports, fanFolders: [root.appendingPathComponent("LevelPacks")],
            bundledScope: try BundledPlayableScope(resources: root), sequelStore: store)
        let tribes = ports.appendingPathComponent("Lemm2")
        let chronicles = ports.appendingPathComponent("LEM3CD")
        var fanLevels: [LevelSourceEngine: Int] = [:]
        var campaignLevels = 0
        for family in MobileFamily.allCases {
            for pack in catalogue.packs(in: family) {
                do {
                    let library: any MobileGameLibrary
                    if case let .sequelFan(listing) = pack.source {
                        library = try SequelFanMobileLibrary(pack: store.pack(id: listing.id),
                            directory: listing.engine == .lemmings2 ? tribes : chronicles,
                            storage: nil, creator: listing.creator)
                    } else {
                        library = try catalogue.library(for: pack)
                    }
                    if let count = pack.levelCount {
                        #expect(library.levels.count == count, "Incorrect count for \(pack.title)")
                    }
                    let started = checkLevels(in: library)
                    if family == .fan {
                        fanLevels[pack.fanBrowserPack.engine, default: 0] += started
                    } else {
                        campaignLevels += started
                    }
                } catch {
                    Issue.record("Could not open \(pack.title) (\(pack.id)). \(error)")
                }
            }
        }
        #expect(campaignLevels == 352)
        #expect(fanLevels == [.classic: 6016, .lemmings2: 408, .lemmings3: 125])
        let second = try Lemmings2MobileLibrary(directory: tribes, storage: storage)
        let third = try Lemmings3MobileLibrary(directory: chronicles, storage: storage)
        #expect(checkLevels(in: second) == 120)
        #expect(checkLevels(in: third) == 90)
    }

    private func checkLevels(in library: any MobileGameLibrary) -> Int {
        var started = 0
        for index in library.levels.indices {
            let name = "\(library.displayName) / \(index + 1) / \(library.levels[index].title)"
            do {
                try autoreleasepool {
                    // Advance each tribe in the temporary campaign with the normal Skip action.
                    if let campaign = library as? Lemmings2MobileLibrary, index % 10 != 0 {
                        _ = try campaign.prepareLevelSkip(at: index - 1)
                    }
                    let session = try library.loadLevel(at: index).session
                    let before = session.snapshot.tick
                    session.tick()
                    #expect(session.snapshot.tick > before, "Did not advance. \(name)")
                    let frame = try session.render(highlight: nil)
                    #expect(frame.width > 0 && frame.height > 0, "Empty frame. \(name)")
                }
                started += 1
            } catch {
                Issue.record("Could not start \(name). \(error)")
            }
        }
        return started
    }
}
