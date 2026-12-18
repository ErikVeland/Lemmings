import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import NxlvKit

struct NeoLemmixHRTests {
    private func png(_ bytes: [UInt8], _ width: Int, _ height: Int, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: data,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let output = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        #expect(CGImageDestinationFinalize(output))
    }

    @Test func optionalTerrainKeepsPhysicsAndSurvivesRewind() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let standard = root.appendingPathComponent("demo/terrain/tile.png")
        let high = root.appendingPathComponent("demo/terrain-hr/tile.png")
        let blue: [UInt8] = [0, 0, 255, 255]
        let red: [UInt8] = [255, 0, 0, 255]
        let green: [UInt8] = [0, 255, 0, 255]
        let clear: [UInt8] = [0, 0, 0, 0]
        try png(blue + blue, 2, 1, standard)
        try "LEMMINGS default\n".write(to: root.appendingPathComponent("demo/theme.nxtm"), atomically: true, encoding: .utf8)
        let level = try #require(NxlvLevel(text: """
            TITLE HR
            THEME demo
            WIDTH 32
            HEIGHT 16
            $TERRAIN
              STYLE demo
              PIECE tile
              X 5
              Y 3
            $END
            $TERRAIN
              STYLE demo
              PIECE tile
              FLIP_HORIZONTAL
              X 5
              Y 6
            $END
            """))
        let resolution = NxlvStyleResolver(stylesRootURL: root).resolve(level: level)
        func render(_ hr: Bool) throws -> NxlvRenderedLevel {
            let result = NxlvRenderer(retainsVisualLayers: true, highResolution: hr).render(level: level, resolution: resolution)
            #expect(!result.hasErrors)
            return try #require(result.renderedLevel)
        }
        let base = try render(false)
        #expect(try render(true).macTerrainRGBA.isEmpty)
        try png(red, 1, 1, high)
        #expect(try render(true).macTerrainRGBA.isEmpty)
        try Data([1, 2, 3]).write(to: high)
        #expect(try render(true).macTerrainRGBA.isEmpty)
        let row = red + green + clear + clear
        try png(row + row, 4, 2, high)
        let hd = try render(true)
        #expect(hd.terrainRGBA == base.terrainRGBA)
        #expect(hd.solidMask == base.solidMask)
        #expect(hd.steelMask == base.steelMask)
        #expect(hd.oneWayMask == base.oneWayMask)
        let original = try NeoLemmixTerrain(width: hd.width, height: hd.height, solidMask: hd.solidMask,
            steelMask: hd.steelMask, oneWayMask: hd.oneWayMask)
        func scene(_ terrain: NeoLemmixTerrain) -> [UInt8] {
            NeoLemmixSceneFrame.rgba(hd, terrain: terrain, useNeoLemmixHR: true)
        }
        let pixels = scene(original)
        let p = (6 * 64 + 10) * 4
        let q = (12 * 64 + 10) * 4
        try #require(pixels.count == 64 * 32 * 4)
        #expect(Array(pixels[p..<p+16]) == red + green + blue + blue)
        #expect(Array(pixels[q..<q+16]) == blue + blue + green + red)
        var dug = original
        dug.setSolid(false, x: 5, y: 3)
        let cut = scene(dug)
        #expect(Array(cut[p..<p+8]) != red + green)
        #expect(scene(original) == pixels)
        try fm.removeItem(at: high)
        let outside = root.appendingPathComponent("outside.png")
        try png(row + row, 4, 2, outside)
        try fm.createSymbolicLink(at: high, withDestinationURL: outside)
        #expect(try render(true).macTerrainRGBA.isEmpty)
    }

    @Test func preferenceIsOptInAndPersists() throws {
        var settings = try JSONDecoder().decode(ClassicSettings.self, from: Data("{}".utf8))
        #expect(!settings.neoLemmixHR)
        settings.neoLemmixHR = true
        let saved = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ClassicSettings.self, from: saved).neoLemmixHR)
    }
}
