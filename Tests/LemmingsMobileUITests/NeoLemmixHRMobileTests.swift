import Foundation
import LemmingsGameArt
import LemmingsMobileCore
@testable import LemmingsMobileUI
import NxlvKit
import Testing

struct NeoLemmixHRMobileTests {
    static let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/NeoLemmix")

    @Test func graphicsControlHasOneTarget() throws {
        for width: CGFloat in [320, 390, 650, 834, 960, 1194] {
            var settings = MobileSettings()
            for pair in [NeoLemmixArtwork(), .init(sprites: .hr, terrain: .standard), .init(sprites: .standard, terrain: .hr)] {
                settings.classic.neoLemmixArtwork = pair
                let page = MobileSettingsArt.page(.graphics, settings: settings, television: width == 960)
                let layout = GameFrontEnd.layout(page, width: width, minimumHeight: 440)
                for (id, title) in [("setting.neoSprites", pair.sprites.title), ("setting.neoTerrain", pair.terrain.title)] {
                    let targets = layout.targets.filter { $0.action.id == id }
                    try #require(targets.count == 1)
                    let target = targets[0]
                    #expect(target.action.title.hasSuffix(title))
                    #expect(layout.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == id)
                }
            }
        }
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: source.appendingPathComponent("styles/default/lemmings-hr/walker.png").path)))
    func toggleDuringPlayAndClone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = try NeoLemmixMobileLibrary(directory: Self.source, storage: .init(directory: root), isolatesProgress: true)
        let index = try #require(library.levels.firstIndex { $0.title == "Distance Control" })
        let session = try library.loadLevel(at: index).session
        for _ in 0..<100 { session.tick() }
        let before = session.snapshot
        var settings = ClassicSettings()
        let preferred = try session.render(highlight: nil)
        settings.neoLemmixArtwork = .init(.standard)
        session.applySettings(settings)
        let original = try session.render(highlight: nil)
        settings.neoLemmixArtwork = .init(.hr)
        session.applySettings(settings)
        let high = try session.render(highlight: nil)
        #expect(session.renderScale == 2)
        #expect(high.width == original.width * 2 && high.height == original.height * 2)
        let enlarged = NeoLemmixMacArtwork.doubled(Array(original.rgba), width: original.width, height: original.height)
        #expect(high.rgba != Data(enlarged))
        let view = SceneRasterContext.Viewport(levelWidth: original.width, levelHeight: original.height,
                                               x: 13, y: 7, width: original.width / 2, height: original.height / 2)
        try SceneRasterContext.request.withValue(view) {
            let clipped = try session.render(highlight: nil)
            let expected = SceneRasterContext.crop(high.rgba, width: high.width, height: high.height)
            #expect(clipped.rgba == expected)
        }
        #expect(session.snapshot == before)
        let clone = try #require(session.makeReplayClone())
        #expect(clone.renderScale == 2)
        let sprites = try NeoLemmixMobileSpriteSet(stylesRootURL: Self.source.appendingPathComponent("styles"), themeStyle: "orig_dirt")
        for dir in NeoLemmixDirection.allCases {
            let normal = try #require(sprites.frame(action: .blocking, direction: dir, animationFrame: 5, traits: []))
            let hr = try #require(sprites.frame(action: .blocking, direction: dir, animationFrame: 5, traits: [], artwork: .init(.hr)))
            #expect(hr.footX == normal.footX * 2 && hr.footY == normal.footY * 2)
            #expect(hr.rgba != NeoLemmixMacArtwork.doubled(normal.rgba, width: normal.width, height: normal.height))
        }
        var distinct = Set<Data>()
        for sprites in NeoLemmixArtwork.Source.allCases {
            for terrain in NeoLemmixArtwork.Terrain.allCases {
                let pair = NeoLemmixArtwork(sprites: sprites, terrain: terrain)
                settings.neoLemmixArtwork = pair
                session.applySettings(settings)
                let frame = try session.render(highlight: nil)
                #expect(frame.width == original.width * pair.pixelScale)
                #expect(frame.height == original.height * pair.pixelScale)
                #expect(session.snapshot == before)
                if pair == NeoLemmixArtwork() { #expect(frame == preferred) }
                distinct.insert(frame.rgba)
                try SceneRasterContext.request.withValue(view) {
                    let clip = try session.render(highlight: nil)
                    #expect(clip.rgba == SceneRasterContext.crop(frame.rgba, width: frame.width, height: frame.height))
                }
            }
        }
        #expect(distinct.count >= 9)
        settings.neoLemmixArtwork = .init(.standard)
        session.applySettings(settings)
        #expect(try session.render(highlight: nil).rgba == original.rgba)
        #expect(session.renderScale == 1 && clone.renderScale == 2)
    }
}
