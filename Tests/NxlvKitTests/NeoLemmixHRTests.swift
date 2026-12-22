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

    @Test func hybridUsesHRBeforeReconstructionAndKeepsNativeMacTiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let style = root.appendingPathComponent("orig_dirt")
        let terrain = style.appendingPathComponent("terrain")
        let high = style.appendingPathComponent("terrain-hr")
        try png([0, 255, 0, 255], 1, 1, terrain.appendingPathComponent("custom.png"))
        try png([0, 0, 255, 255], 1, 1, terrain.appendingPathComponent("other.png"))
        let red: [UInt8] = [255, 0, 0, 255]
        try png(red + red + red + red, 2, 2, high.appendingPathComponent("custom.png"))
        try "LEMMINGS default\n".write(to: style.appendingPathComponent("theme.nxtm"), atomically: true, encoding: .utf8)
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let grass = project.appendingPathComponent("Content/NeoLemmix/styles/orig_dirt/terrain/grass_01.png")
        let resources = ProcessInfo.processInfo.environment["LEMMINGS_TEST_APP"].map {
            URL(fileURLWithPath: $0).appendingPathComponent("Contents/Resources")
        } ?? root
        let mac = NeoLemmixMacArtwork(resources: resources)
        var text = "TITLE Mixed\nTHEME orig_dirt\nWIDTH 64\nHEIGHT 32\n"
        var pieces = ["custom", "other"]
        if mac.lemmings != nil && fm.fileExists(atPath: grass.path) {
            try fm.copyItem(at: grass, to: terrain.appendingPathComponent("grass_01.png"))
            try png(Array(repeating: red, count: 42 * 48).flatMap { $0 }, 42, 48, high.appendingPathComponent("grass_01.png"))
            pieces.append("grass_01")
        }
        for (index, name) in pieces.enumerated() {
            text += "$TERRAIN\n STYLE orig_dirt\n PIECE \(name)\n X \(index * 4)\n Y 0\n$END\n"
        }
        let level = try #require(NxlvLevel(text: text))
        let resolution = NxlvStyleResolver(stylesRootURL: root).resolve(level: level)
        func render(_ mode: NeoLemmixArtwork.Terrain) throws -> NxlvRenderedLevel {
            let result = NxlvRenderer(retainsVisualLayers: true, macArtwork: mode.usesMac ? mac : nil,
                                      highResolution: mode.usesHR).render(level: level, resolution: resolution)
            return try #require(result.renderedLevel)
        }
        let hybrid = try render(.macHR), pure = try render(.macintosh), hr = try render(.hr)
        #expect(hybrid.solidMask == hr.solidMask && hybrid.terrainRGBA == pure.terrainRGBA)
        #expect(Array(hybrid.macTerrainRGBA.prefix(4)) == red)
        #expect(hybrid.macTerrainRGBA.dropFirst(32) != hr.macTerrainRGBA.dropFirst(32) || pieces.count == 2)
        for row in 0..<64 {
            let range = (row * 128 + 8) * 4..<(row + 1) * 128 * 4
            #expect(hybrid.macTerrainRGBA[range] == pure.macTerrainRGBA[range])
        }
    }

    @Test func spatialDetailsLeaveTerrainAndSimulationInputsIdentical() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let style = root.appendingPathComponent("orig_dirt")
        let terrain = style.appendingPathComponent("terrain")
        let oak: [UInt8] = [178, 117, 54, 255]
        let lashing: [UInt8] = [125, 125, 125, 255]
        let stone: [UInt8] = [85, 103, 110, 255]
        try png(oak + lashing + oak, 3, 1, terrain.appendingPathComponent("bridge_01.png"))
        try png(stone + [0, 0, 0, 0] + stone, 3, 1, terrain.appendingPathComponent("roots_01.png"))
        try "LEMMINGS default\n".write(to: style.appendingPathComponent("theme.nxtm"), atomically: true, encoding: .utf8)
        let level = try #require(NxlvLevel(text: """
            TITLE Spatial sidecar
            THEME orig_dirt
            WIDTH 32
            HEIGHT 16
            $TERRAIN
              STYLE orig_dirt
              PIECE bridge_01
              X 4
              Y 5
              ONE_WAY
            $END
            $TERRAIN
              STYLE orig_dirt
              PIECE roots_01
              X 4
              Y 5
              NO_OVERWRITE
            $END
            $TERRAIN
              STYLE orig_dirt
              PIECE roots_01
              X 12
              Y 9
              FLIP_HORIZONTAL
            $END
            """))
        let resolution = NxlvStyleResolver(stylesRootURL: root).resolve(level: level)
        func render(_ details: Bool) throws -> NxlvRenderedLevel {
            let result = NxlvRenderer(retainsVisualLayers: true, retainsSpatialTerrainDetails: details)
                .render(level: level, resolution: resolution)
            #expect(!result.hasErrors)
            return try #require(result.renderedLevel)
        }
        let flat = try render(false)
        let spatial = try render(true)
        #expect(flat.spatialTerrainDetails.isEmpty)
        #expect(spatial.spatialTerrainDetails.contains(NxlvSpatialTerrainDetail.root.rawValue))
        #expect(spatial.spatialTerrainDetails.contains(NxlvSpatialTerrainDetail.log.rawValue))
        #expect(spatial.spatialTerrainDetails.contains(NxlvSpatialTerrainDetail.logLashing.rawValue))
        #expect(flat.rgba == spatial.rgba)
        #expect(flat.terrainRGBA == spatial.terrainRGBA)
        #expect(flat.solidMask == spatial.solidMask)
        #expect(flat.steelMask == spatial.steelMask)
        #expect(flat.oneWayMask == spatial.oneWayMask)
        #expect(flat.oneWayEligibleMask == spatial.oneWayEligibleMask)
        #expect(flat.terrainOpaqueMask == spatial.terrainOpaqueMask)
        #expect(flat.gadgets == spatial.gadgets)
        #expect(flat.constructiveRGBA == spatial.constructiveRGBA)
    }

    @Test func defaultsMigrationAndIndependentChoices() throws {
        var settings = try JSONDecoder().decode(ClassicSettings.self, from: Data("{}".utf8))
        #expect(settings.neoLemmixArtwork.sprites == .macintosh)
        #expect(settings.neoLemmixArtwork.terrain == .macHR)
        let legacy = try JSONDecoder().decode(ClassicSettings.self, from: Data(#"{"neoLemmixHR":true}"#.utf8))
        #expect(legacy.neoLemmixArtwork == NeoLemmixArtwork(.hr))
        for sprite in NeoLemmixArtwork.Source.allCases {
            for terrain in NeoLemmixArtwork.Terrain.allCases {
                settings.neoLemmixArtwork = .init(sprites: sprite, terrain: terrain)
                let saved = try JSONEncoder().encode(settings)
                #expect(try JSONDecoder().decode(ClassicSettings.self, from: saved).neoLemmixArtwork == settings.neoLemmixArtwork)
            }
        }
    }

    @Test func inventoryCountsUniqueLevelsAndCurrentWins() {
        let url = URL(fileURLWithPath: "/fixture")
        func pack(_ id: String, _ levels: [String]) -> NeoLemmixPack {
            .init(rootURL: url, id: id, title: id, author: nil, sourceRevision: "1", levels: levels.map {
                .init(url: url, relativePath: $0, groups: [], title: $0, levelID: $0, sourceRevision: "1")
            })
        }
        let inventory = NeoLemmixLibrary.Inventory([pack("a", ["1", "2"]), pack("a", ["3"]), pack("b", ["1"])])
        #expect(inventory.progress(cleared: [.init(engine: .neolemmix, packID: "a", levelID: "1"),
                                             .init(engine: .neolemmix, packID: "removed", levelID: "1")]) == "1/3")
    }

    @Test func passiveSkillsHaveIndependentColours() {
        let permanent: [NeoLemmixTrait] = [.climber, .floater, .slider, .glider, .disarmer, .swimmer]
        let colours = NeoLemmixSpritePixels.packColours(action: .falling, traits: Set(permanent))
        #expect(Set(colours).count == 6)
        #expect(NeoLemmixSpritePixels.packColours(action: .walking, traits: [.neutral, .zombie, .blocker, .shimmier]).isEmpty)
        #expect(NeoLemmixSpritePixels.packColours(action: .exiting, traits: [.climber]).isEmpty)
    }
}
