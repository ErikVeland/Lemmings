import Foundation
import Testing
@testable import NxlvKit

struct MacExitDoorTests {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The fire and crystal exits draw their doors right of the DOS trigger.
    /// The exiting lemming moves onto the drawn door; the others barely move.
    @Test func exitingLemmingJumpsIntoTheDrawnDoor() throws {
        let directory = root.appendingPathComponent("Sources/Ports/lemmings_dos_1991-07-30")
        let artwork = try ClassicMacArtwork(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings"))
        let campaign = try ClassicDataSet.detect(directory: directory).campaign
        let offsetX = -8
        let expected = [0: 1, 1: 6, 2: 2, 3: 2, 4: 10]
        var checked = Set<Int>()
        for entry in campaign.levels where !checked.contains(entry.level.groundStyle) {
            let level = entry.level
            let ground = try ClassicGroundSet.load(style: level.groundStyle, from: directory)
            let special = level.specialStyle > 0
                ? try ClassicSpecialGraphic.load(index: level.specialStyle - 1, from: directory) : nil
            let rendered = try ClassicLevelRenderer.render(level, groundSet: ground, specialGraphic: special)
            let scene = try ClassicMacScene(level: level, rendered: rendered, artwork: artwork, groundSet: ground)
            let exit = try #require(rendered.triggers.first { $0.effect == ClassicDOSObjectEffect.exit.rawValue })
            let footX = (exit.x1 + exit.x2) / 2, footY = exit.y2 - 1
            #expect(scene.exitingShift(footX: footX, footY: footY, spriteOffsetX: offsetX)
                == expected[level.groundStyle], "style \(level.groundStyle)")
            #expect(scene.exitingShift(footX: exit.x2, footY: footY, spriteOffsetX: offsetX) == 0)
            checked.insert(level.groundStyle)
        }
        #expect(checked == Set(expected.keys))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_TEST_APP"] != nil))
    func neoLemmixCentresBothApproachesOnNativeDoorsOnly() throws {
        let app = try #require(ProcessInfo.processInfo.environment["LEMMINGS_TEST_APP"])
        let resources = URL(fileURLWithPath: app).appendingPathComponent("Contents/Resources")
        let mac = NeoLemmixMacArtwork(resources: resources)
        let dos = try ClassicMainDATAssets.load(from: resources.appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
        let styles = root.appendingPathComponent("Content/NeoLemmix/styles")
        let sprites = try NeoLemmixSpritePixels(stylesRootURL: styles, themeStyle: "orig_crystal",
                                                macArtwork: mac.lemmings, classicAssets: dos)
        var text = "TITLE Exits\nTHEME orig_crystal\nWIDTH 256\nHEIGHT 80\n"
        for (i, style) in ["orig_crystal", "orig_fire", "orig_crystal"].enumerated() {
            text += "$GADGET\n STYLE \(style)\n PIECE exit\n X \(i * 80 + 4)\n Y 8\n"
            if i == 2 { text += " FLIP_HORIZONTAL\n" }
            text += "$END\n"
        }
        let level = try #require(NxlvLevel(text: text))
        let resolution = NxlvStyleResolver(stylesRootURL: styles).resolve(level: level)
        func render(_ art: NeoLemmixMacArtwork?, hr: Bool) throws -> NxlvRenderedLevel {
            let result = NxlvRenderer(retainsVisualLayers: true, macArtwork: art, highResolution: hr)
                .render(level: level, resolution: resolution)
            return try #require(result.renderedLevel)
        }
        let standard = try render(nil, hr: false)
        let fallback = try render(NeoLemmixMacArtwork(resources: root), hr: true)
        #expect(standard.macExitDoors.isEmpty && fallback.macExitDoors.isEmpty)
        let original = try NeoLemmixConfiguration(level: level, renderedLevel: standard)
        for hr in [false, true] {
            let scene = try render(mac, hr: hr)
            #expect(try NeoLemmixConfiguration(level: level, renderedLevel: scene) == original)
            try #require(scene.macExitDoors.count == 3)
            for (i, zone) in original.zones.enumerated() {
                let bounds = zone.bounds
                let y = bounds.y + bounds.height - 1
                let gadget = scene.gadgets[i]
                let pixels = try #require(gadget.macAnimationRGBA.first)
                let columns = stride(from: 3, to: pixels.count, by: 4)
                    .filter { pixels[$0] != 0 }.map { $0 / 4 % (2 * gadget.width) }
                let left = try #require(columns.min()), right = try #require(columns.max())
                let arch = gadget.x * 4 + left + right + 1
                for source in NeoLemmixArtwork.Source.allCases {
                    for direction in NeoLemmixDirection.allCases {
                        let x = bounds.x + (direction == .right ? 0 : bounds.width - 1)
                        let shift = sprites.exitingShift(in: scene, footX: x, footY: y, direction: direction, source: source)
                        let sprite = try #require(sprites.frame(action: .exiting, direction: direction,
                            animationFrame: 0, traits: [], source: source))
                        let span = try #require(MacExitDoor.visibleCentre(sprite.rgba, width: sprite.width))
                        let centre = 4 * x + 2 * shift + (span - 2 * sprite.footX) * (2 / sprite.pixelScale)
                        #expect(abs(centre - arch) <= 1)
                        #expect(sprites.exitingShift(in: scene, footX: x, footY: y + 1,
                            direction: direction, source: source) == 0)
                        if i == 0 && direction == .right && source == .macintosh { #expect(shift == 14) }
                    }
                }
            }
        }
    }
}
