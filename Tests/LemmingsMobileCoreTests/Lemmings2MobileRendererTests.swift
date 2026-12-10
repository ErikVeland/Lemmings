import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct Lemmings2MobileRendererTests {
    private static let nativeAssets = ProcessInfo.processInfo.environment["L2_PORTS_ROOT"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    } ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/Ports/Lemm2", isDirectory: true)

    @Test func indexedPixelsUseTheNativePalette() {
        var palette = [UInt8](repeating: 0, count: 128 * 4)
        palette[0...3] = [3, 5, 7, 255]
        palette[4...7] = [11, 13, 17, 255]

        let rgba = Lemmings2MobileSceneRenderer.expand([0, 1], palette: palette)

        #expect(rgba == [3, 5, 7, 255, 11, 13, 17, 255])
    }

    @Test func transparentSpritePixelsLeaveTerrainVisible() {
        var palette = [UInt8](repeating: 0, count: 128 * 4)
        palette[4...7] = [200, 100, 50, 255]
        let frame = Lemmings2SpriteFrame(x: 0, y: 0, width: 2, height: 1,
                                         pixels: [1, 1], opaque: [true, false])
        var canvas: [UInt8] = [20, 30, 40, 255, 20, 30, 40, 255]

        Lemmings2MobileSceneRenderer.composite(frame, palette: palette, atX: 0, y: 0,
                                               width: 2, height: 1, into: &canvas)

        #expect(canvas == [200, 100, 50, 255, 20, 30, 40, 255])
    }

    @Test func spriteCompositingClipsAndMirrorsAtTheLevelEdge() {
        var palette = [UInt8](repeating: 0, count: 128 * 4)
        palette[4...7] = [80, 90, 100, 255]
        let frame = Lemmings2SpriteFrame(x: 0, y: 0, width: 2, height: 1,
                                         pixels: [1, 1], opaque: [true, true])
        var canvas = [UInt8](repeating: 0, count: 8)

        Lemmings2MobileSceneRenderer.composite(frame, palette: palette, atX: -1, y: 0,
                                               width: 2, height: 1, mirrored: true, into: &canvas)

        #expect(canvas == [80, 90, 100, 255, 0, 0, 0, 0])
    }

    @MainActor @Test(arguments: [false, true])
    func diggerClearsTerrainMadeFromAnObject(_ animated: Bool) throws {
        let (level, style) = try terrainObjectFixture(animated: animated)
        let sprites = try Lemmings2Sprites(data: form("L2VL", sections: [("LMFF", Data([0, 0]))]))
        let renderer = try Lemmings2MobileSceneRenderer(level: level, style: style, sprites: sprites)
        let mask = Lemmings2SpriteFrame(x: 4, y: 0, width: 9, height: 3,
            pixels: Array(repeating: 1, count: 27), opaque: Array(repeating: true, count: 27))
        let masks = try Lemmings2TerrainMasks(digger: mask, basher: Array(repeating: mask, count: 8),
            miner: Array(repeating: mask, count: 4), exploder: mask, brick: mask,
            stacker: [mask, mask], platformer: mask)
        var game = try Lemmings2Runtime(level: level, style: style, masks: masks, total: 1,
                                       practiceSkills: [.digger])
        for _ in 0..<80 where game.lemmings.first?.state != .walking { game.step() }
        let walker = try #require(game.lemmings.first)
        #expect(walker.state == .walking)
        #expect(game.isSolid(walker.x, walker.y))
        #expect(!game.isSolid(56, 68))
        #expect(game.isSolid(88, 68))
        let before = game
        let assigned = game.assign(slot: 0, to: walker.id)
        try #require(assigned)
        for _ in 0..<8 { game.step() }
        #expect(!game.isSolid(walker.x, walker.y))

        for macintosh in [false, true] {
            let scale = macintosh ? 2 : 1
            let original = try renderer.render(before, macintosh: macintosh)
            let cut = try renderer.render(game, macintosh: macintosh)
            let background = Array(style.palette[0..<4])
            for y in 0..<scale { for x in 0..<scale {
                let cutOffset = ((walker.y * scale + y) * cut.width + walker.x * scale + x) * 4
                #expect(Array(original.rgba[cutOffset..<cutOffset + 4]) != background)
                #expect(Array(cut.rgba[cutOffset..<cutOffset + 4]) == background)
            } }
            for x in [56, 88] {
                let offset = (68 * scale * cut.width + x * scale) * 4
                #expect(Array(cut.rgba[offset..<offset + 4]) == Array(style.palette[4..<8]))
            }
            let restored = try renderer.render(before, macintosh: macintosh)
            #expect(restored.rgba == original.rgba)
        }
    }

    @MainActor @Test(.enabled(if: FileManager.default.fileExists(
        atPath: Lemmings2MobileRendererTests.nativeAssets.appendingPathComponent("LEVELS/LEVEL030.DAT").path)))
    func circusCannonMovesAboveFixedRails() throws {
        func read(_ path: String) throws -> Data {
            try Data(contentsOf: Self.nativeAssets.appendingPathComponent(path))
        }
        let level = try Lemmings2Level(data: read("LEVELS/LEVEL030.DAT"))
        let style = try Lemmings2Style(data: read("STYLES/CIRCUS.DAT"))
        let sprites = try Lemmings2Sprites(data: read("VLEMMS.DAT"))
        let masks = try Lemmings2TerrainMasks(root: Self.nativeAssets)
        let renderer = try Lemmings2MobileSceneRenderer(level: level, style: style, sprites: sprites)
        var game = try Lemmings2Runtime(level: level, style: style, masks: masks)
        let machine = try #require(game.machines.first)
        let control = try #require(machine.rightControls.first)
        let parts = try Lemmings2Objects(level: level, style: style)
        let cannon = try #require(parts.parts.first { $0.objectIndex == machine.id && $0.component.graphicsFlags & 0x20 != 0 })
        let sprite = try #require(cannon.frames.first)
        let marker = try #require(sprite.pixels.indices.first { sprite.opaque[$0] && sprite.pixels[$0] != 0 })
        let original = game
        for _ in 0..<8 { _ = game.moveMachine(x: control.x, y: control.y) }
        let displacement = try #require(game.machines.first).displacement
        #expect(displacement == 8)
        #expect(game.pixels == original.pixels)

        let viewport = SceneRasterContext.Viewport(levelWidth: game.configuration.width,
            levelHeight: game.configuration.height, x: 128, y: 48, width: 120, height: 40)
        for macintosh in [false, true] {
            let scale = macintosh ? 2 : 1
            try SceneRasterContext.request.withValue(viewport) {
                let before = try renderer.render(original, macintosh: macintosh)
                let after = try renderer.render(game, macintosh: macintosh)
                func pixel(_ frame: MobilePixelFrame, _ x: Int, _ y: Int) -> [UInt8] {
                    let offset = ((y - viewport.y) * scale * frame.width + (x - viewport.x) * scale) * 4
                    return Array(frame.rgba[offset..<offset + 4])
                }
                #expect(pixel(after, 240, 80) == pixel(before, 240, 80))
                let x = cannon.x + sprite.x + marker % sprite.width
                let y = cannon.y + sprite.y + marker / sprite.width
                #expect(pixel(after, x + displacement, y) == pixel(before, x, y))
                if !macintosh {
                    let colour = Int(sprite.pixels[marker]) * 4
                    #expect(pixel(after, x + displacement, y) == Array(style.palette[colour..<colour + 4]))
                    #expect(pixel(after, 234, 81) == Array(style.palette[13 * 4..<14 * 4]))
                }
            }
        }
    }

    @MainActor @Test(.enabled(if: FileManager.default.fileExists(
        atPath: Lemmings2MobileRendererTests.nativeAssets.appendingPathComponent("LEVELS/LEVEL010.DAT").path)))
    func beachDiggerKeepsTheBackgroundColourInClearedCellsAtTwoX() throws {
        func read(_ path: String) throws -> Data {
            try Data(contentsOf: Self.nativeAssets.appendingPathComponent(path))
        }
        let level = try Lemmings2Level(data: read("LEVELS/LEVEL010.DAT"))
        let style = try Lemmings2Style(data: read("STYLES/BEACH.DAT"))
        let sprites = try Lemmings2Sprites(data: read("VLEMMS.DAT"))
        let masks = try Lemmings2TerrainMasks(root: Self.nativeAssets)
        let renderer = try Lemmings2MobileSceneRenderer(level: level, style: style, sprites: sprites)
        var game = try Lemmings2Runtime(level: level, style: style, masks: masks, total: 1, practiceSkills: [.digger])
        for _ in 0..<100 where game.lemmings.first?.state != .walking { game.step() }
        let walker = try #require(game.lemmings.first)
        let before = game
        let assigned = game.assign(slot: 0, to: walker.id)
        try #require(assigned)
        for _ in 0..<8 { game.step() }

        let width = game.configuration.width
        let index = 48 * width + 64
        #expect(before.pixels[index] != 0)
        #expect(game.pixels[index] == 0)
        let viewport = SceneRasterContext.Viewport(levelWidth: width, levelHeight: game.configuration.height,
            x: 64, y: 48, width: 1, height: 1)
        let frame = try SceneRasterContext.request.withValue(viewport) {
            try SceneRasterContext.drawActors.withValue(false) { try renderer.render(game, macintosh: true) }
        }
        let background = Data(style.palette[0..<4])
        #expect(frame.rgba == background + background + background + background)
    }

    private func terrainObjectFixture(animated: Bool) throws -> (Lemmings2Level, Lemmings2Style) {
        func object(type: UInt8, solidity: UInt8, graphicsFlags: UInt8 = 0) -> Data {
            var header = Data(repeating: 0, count: 20)
            header[0] = 1
            header[2] = type
            var component = Data(repeating: 0, count: 12)
            component[9] = solidity
            component[11] = graphicsFlags
            return header + component
        }

        var palette = Data(repeating: 0, count: 386)
        palette[5] = 63
        palette[8] = 63
        let tiles = Data([3, 0]) + Data(repeating: 0, count: 128) + Data(repeating: 1, count: 128)
            + Data(repeating: 2, count: 128)
        let objects = Data([4, 0]) + object(type: 2, solidity: 0x40, graphicsFlags: 0x80)
            + object(type: 5, solidity: 0, graphicsFlags: animated ? 0x10 : 0)
            + object(type: 5, solidity: 0x40) + object(type: 5, solidity: 0x10)
        let frames = animated ? Data([2, 0, 2, 0, 1, 0, 2, 0, 2, 0]) : Data([1, 0, 2, 0, 1, 0])
        let animation = animated ? Data([1, 0, 2, 0, 1, 0, 1, 0, 0, 0, 2, 0]) : Data([1, 0, 1, 0, 1, 0, 1, 0, 0, 0])
        let style = try Lemmings2Style(data: form("L2VG", sections: [
            ("L2CL", palette), ("L2BL", tiles), ("L2OB", objects),
            ("L2BF", frames), ("L2BI", Data([1, 0, 0, 0])), ("L2BA", animation)
        ]))

        var header = Data(repeating: 0, count: 74)
        header[48] = 1
        header[68] = 20
        let placements = Data([
            0, 0, 16, 0, 64, 0, 0, 0, 0, 0,
            1, 0, 32, 0, 80, 0, 0, 0, 0, 0,
            2, 0, 64, 0, 80, 0, 0, 0, 0, 0,
            3, 0, 96, 0, 80, 0, 0, 0, 0, 0
        ])
        let level = try Lemmings2Level(data: form("L2LV", sections: [
            ("L2LH", header), ("L2MH", Data(repeating: 0, count: 6)),
            ("L2MP", Data(repeating: 0, count: 1971 * 4)), ("L2BO", placements)
        ]))
        return (level, style)
    }

    private func form(_ type: String, sections: [(String, Data)]) -> Data {
        func length(_ count: Int) -> Data {
            var value = UInt32(count).bigEndian
            return withUnsafeBytes(of: &value) { Data($0) }
        }
        var body = Data(type.utf8)
        for (tag, payload) in sections { body += Data(tag.utf8) + length(payload.count) + payload }
        return Data("FORM".utf8) + length(body.count) + body
    }
}
