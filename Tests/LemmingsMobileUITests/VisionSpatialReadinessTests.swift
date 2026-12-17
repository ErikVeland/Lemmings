#if os(visionOS)
import Foundation
import Testing
import UIKit
import LemmingsMobileCore
@testable import LemmingsMobileUI

@MainActor
@Suite(.serialized)
struct VisionSpatialReadinessTests {
    @Test func pendingRendererCannotReplaceFlatPlayfieldUntilItReportsTerrain() throws {
        try withGame { game, mounted in
            #expect(!game.playfieldView.isHidden)
            #expect(mounted.wrappers.isEmpty)

            game.overlay.isHidden = true
            let wrapper = try #require(mounted.wrappers.first)
            let renderer = try #require(mounted.renderers.first)
            #expect(game.hasMountedSpatialPlayfield)
            #expect(!game.playfieldView.isHidden)
            #expect(!renderer.view.isUserInteractionEnabled)
            #expect(renderer.view.accessibilityElementsHidden)

            wrapper.terrainDidMount()
            #expect(game.playfieldView.isHidden)
            #expect(renderer.view.isUserInteractionEnabled)
            #expect(!renderer.view.accessibilityElementsHidden)

            game.overlay.isHidden = false
            #expect(!game.playfieldView.isHidden)
            #expect(renderer.view.isHidden)
            game.overlay.isHidden = true
            #expect(game.playfieldView.isHidden)
        }
    }

    @Test func removedRendererCannotClaimTheNextMount() throws {
        try withGame { game, mounted in
            game.overlay.isHidden = true
            let stale = try #require(mounted.wrappers.first)

            UserDefaults.standard.set(false, forKey: "VisionSpatialPlayfield")
            game.overlay.isHidden = false
            #expect(!game.hasMountedSpatialPlayfield)
            #expect(!game.playfieldView.isHidden)

            UserDefaults.standard.set(true, forKey: "VisionSpatialPlayfield")
            game.overlay.isHidden = true
            let current = try #require(mounted.wrappers.last)
            #expect(current !== stale)
            stale.terrainDidMount()
            #expect(!game.playfieldView.isHidden)
            current.terrainDidMount()
            #expect(game.playfieldView.isHidden)
        }
    }

    @Test func aRendererThatNeverReportsTerrainFallsBackWithoutAnotherMount() async throws {
        let fixture = try makeGame()
        defer { fixture.cleanup() }
        fixture.game.overlay.isHidden = true
        let stale = try #require(fixture.mounted.wrappers.first)
        try await Task.sleep(for: .seconds(9))

        #expect(!fixture.game.hasMountedSpatialPlayfield)
        #expect(!fixture.game.playfieldView.isHidden)
        stale.terrainDidMount()
        #expect(!fixture.game.playfieldView.isHidden)
        fixture.game.overlay.isHidden = false
        fixture.game.overlay.isHidden = true
        #expect(fixture.mounted.wrappers.count == 1)
        #expect(!fixture.game.playfieldView.isHidden)
    }

    private final class Mounted {
        var wrappers: [MobileSpatialGame] = []
        var renderers: [UIViewController] = []
    }

    private func makeGame() throws -> (game: MobileGameViewController, mounted: Mounted, cleanup: () -> Void) {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "VisionSpatialPlayfield")
        let previousProfile = defaults.object(forKey: MobileSettings.activeProfileKey)
        defaults.set(true, forKey: "VisionSpatialPlayfield")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let content = try MobileDioramaWorkshop.open(index: 0)
        let game = MobileGameViewController(summary: content.summary, session: content.session,
            checkpointStore: .init(url: directory.appendingPathComponent("checkpoint.json")),
            restoredCheckpoint: nil, settingsProfileID: "vision-readiness-" + UUID().uuidString)
        let mounted = Mounted()
        game.makeSpatialPlayfield = { game in
            let renderer = UIViewController()
            mounted.wrappers.append(game)
            mounted.renderers.append(renderer)
            return renderer
        }
        game.loadViewIfNeeded()
        game.view.frame = CGRect(x: 0, y: 0, width: 1060, height: 760)
        game.view.layoutIfNeeded()
        return (game, mounted, {
            defaults.set(false, forKey: "VisionSpatialPlayfield")
            game.overlay.isHidden = false
            game.viewDidDisappear(false)
            defaults.set(previous, forKey: "VisionSpatialPlayfield")
            defaults.set(previousProfile, forKey: MobileSettings.activeProfileKey)
            try? FileManager.default.removeItem(at: directory)
        })
    }

    private func withGame(_ body: (MobileGameViewController, Mounted) throws -> Void) throws {
        let fixture = try makeGame()
        defer { fixture.cleanup() }
        try body(fixture.game, fixture.mounted)
    }
}
#endif
