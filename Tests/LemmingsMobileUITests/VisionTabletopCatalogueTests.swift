import Foundation
import LemmingsMobileCore
import Testing
@testable import LemmingsMobileUI

struct VisionTabletopCatalogueTests {
    private static let resources = ProcessInfo.processInfo.environment["LEMMINGS_TABLETOP_FIXTURE_ROOT"]

    @Test(.enabled(if: resources != nil, "Requires a local checkout with player-owned game data"))
    func sharedPlaySessionsExposeTabletopTerrainForAllFourEngines() throws {
        let root = URL(fileURLWithPath: try #require(Self.resources), isDirectory: true)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let storage = MobileStorage(directory: scratch)
        let ports = root.appendingPathComponent("Sources/Ports", isDirectory: true)
        let neo = try NeoLemmixMobileLibrary(directory: root.appendingPathComponent("Content/NeoLemmix"),
            storage: storage, isolatesProgress: true)
        let libraries: [(library: any MobileGameLibrary, index: Int, checkClone: Bool)] = [
            (try ClassicMobileLibrary(directory: ports.appendingPathComponent("lemmings_dos_1991-07-30")), 0, false),
            (try Lemmings2MobileLibrary(directory: ports.appendingPathComponent("Lemm2"), storage: storage), 0, false),
            (try Lemmings3MobileLibrary(directory: ports.appendingPathComponent("LEM3CD"), storage: storage), 0, true),
            (neo, try #require(neo.styleResolvedLevelIndices.first), true),
        ]
        for (library, index, checkClone) in libraries {
            let session = try library.loadLevel(at: index).session
            let initial = session.snapshot
            let terrain = try #require(session.dioramaTerrain, "\(library.displayName)")
            let area = terrain.width * terrain.height
            #expect(terrain.solid.count == area, "\(library.displayName)")
            #expect(terrain.initialSolid.count == area, "\(library.displayName)")
            #expect(terrain.artwork.count == area * 4, "\(library.displayName)")
            #expect(session.snapshot == initial, "\(library.displayName)")

            if checkClone {
                let replay = try #require(session.makeReplayClone())
                let replayTerrain = try #require(replay.dioramaTerrain)
                #expect(replayTerrain.initialSolid == terrain.initialSolid, "\(library.displayName)")
                #expect(replayTerrain.artwork == terrain.artwork, "\(library.displayName)")
            }
        }
    }
}
