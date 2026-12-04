import Foundation
import Testing
@testable import NxlvKit

struct ClassicMacTerrainEditTests {
    @Test(arguments: [false, true])
    func diggerClearsNativePixelsAboveAndBelowDOSGround(monochrome: Bool) throws {
        let width = 64, height = 32, floor = 16..<20
        var solid = Data(repeating: 0, count: width * height)
        var dosRGBA = Data(repeating: 0, count: width * height * 4)
        var macRGBA = Data(repeating: 0, count: width * height * 16)
        let macWidth = width * 2
        for y in floor {
            for x in 0..<width {
                let index = y * width + x
                solid[index] = 1
                dosRGBA[index * 4 + 3] = 255
                for dy in 0..<2 {
                    for dx in 0..<2 {
                        macRGBA[((2 * y + dy) * macWidth + 2 * x + dx) * 4 + 3] = 255
                    }
                }
            }
        }
        let rendered = ClassicRenderedLevel(width: width, height: height, rgba: dosRGBA,
            solidMask: solid, steelMask: Data(repeating: 0, count: solid.count),
            entrances: [], triggers: [], objects: [])
        let terrain = try ClassicDOSTerrain(renderedLevel: rendered)
        let configuration = ClassicDOSConfiguration(totalLemmings: 1, requiredToSave: 1,
            timeLimitTicks: nil, initialReleaseRate: 50, entrances: [.init(x: 32, y: 10)],
            initialSkills: [.digger: 1], maximumX: width - 1, maximumY: height - 1)
        let simulation = try ClassicDOSSimulation(terrain: terrain, configuration: configuration)
        var history = ClassicDOSRewind(simulation: simulation, keyframeInterval: 4)
        while history.simulation.lemmings.first?.action != .walking, history.currentTick < 90 {
            history.tick()
        }
        let walker = try #require(history.simulation.lemmings.first)
        try #require(walker.action == .walking && walker.foot.y == floor.lowerBound)

        let topSpeck = ((2 * floor.lowerBound - 1) * macWidth + 2 * walker.foot.x + 7) * 4 + 3
        let bottomStrip = (2 * floor.upperBound * macWidth + 2 * walker.foot.x) * 4 + 3
        let outsideCut = topSpeck + 3 * 4
        for pixel in [topSpeck, bottomStrip, outsideCut] { macRGBA[pixel] = 255 }
        let scene = try macScene(rendered: rendered, pixels: macRGBA, monochrome: monochrome)
        let undug = scene.terrainFrame(terrain: history.simulation.terrain)
        let startTick = history.currentTick
        try #require([topSpeck, bottomStrip, outsideCut].allSatisfy { undug[$0] == 255 })
        let assignment = history.assign(.digger, to: walker.id)
        try #require(assignment == .assigned)

        while history.simulation.lemmings[0].foot.y < floor.upperBound, history.currentTick < startTick + 64 {
            history.tick()
        }
        try #require(history.simulation.lemmings[0].foot.y == floor.upperBound)
        let beforeBreakthrough = scene.terrainFrame(terrain: history.simulation.terrain)
        #expect(beforeBreakthrough[topSpeck] == 0)
        #expect(beforeBreakthrough[bottomStrip] == 255)
        let collision = history.simulation.terrain.solidMask

        while history.simulation.lemmings[0].action == .digging, history.currentTick < startTick + 80 {
            history.tick()
        }
        try #require(history.simulation.lemmings[0].action == .falling)
        #expect(history.simulation.terrain.solidMask == collision)
        let dug = scene.terrainFrame(terrain: history.simulation.terrain)
        #expect(dug[topSpeck] == 0)
        #expect(dug[bottomStrip] == 0)
        #expect(dug[outsideCut] == 255)

        var rebuilt = history.simulation.terrain
        let built = rebuilt.addSolid(x: walker.foot.x, y: floor.lowerBound)
        try #require(built)
        let dosOffset = (floor.lowerBound * width + walker.foot.x) * 4
        let dosFrame = ClassicSceneFrame.terrainRGBA(rendered, terrain: rebuilt)
        #expect(Array(dosFrame[dosOffset..<dosOffset + 4]) == [240, 208, 96, 255])

        let finishTick = history.currentTick
        let checkpoint = try JSONEncoder().encode(history)
        history = try JSONDecoder().decode(ClassicDOSRewind.self, from: checkpoint)
        #expect(scene.terrainFrame(terrain: history.simulation.terrain) == dug)
        let rewound = history.seek(toTick: startTick)
        try #require(rewound)
        #expect(scene.terrainFrame(terrain: history.simulation.terrain) == undug)
        let replayed = history.seek(toTick: finishTick)
        try #require(replayed)
        #expect(scene.terrainFrame(terrain: history.simulation.terrain) == dug)
    }

    @Test(arguments: [false, true])
    func nativeObjectsUseTheVisibleTerrainForPlacement(onlyOverwrite: Bool) throws {
        let draw = ClassicDrawProperties(isUpsideDown: false, noOverwrite: !onlyOverwrite,
            onlyOverwrite: onlyOverwrite, isErase: false)
        let decal: [UInt8] = [255, 0, 0, 255]
        let terrain: [UInt8] = [0, 255, 0, 255]
        let clear: [UInt8] = [0, 0, 0, 0]
        let art = ClassicObjectGraphic(id: 0, width: 2, height: 1, frames: [Data([1, 1])],
            animationType: .none, firstFrameIndex: 0, triggerLeft: 0, triggerTop: 0,
            triggerWidth: 0, triggerHeight: 0, triggerEffect: 0, trapSoundEffect: 0)
        let object = ClassicRenderedObject(placement: .init(x: 0, y: 0, id: 0, draw: draw),
            graphic: art, rgbaFrames: [Data(decal + decal)])
        let rendered = ClassicRenderedLevel(width: 2, height: 1, rgba: Data(terrain + clear),
            solidMask: Data([1, 0]), steelMask: Data([0, 0]), entrances: [], triggers: [], objects: [object])
        let configuration = ClassicDOSConfiguration(totalLemmings: 1, requiredToSave: 1, timeLimitTicks: nil,
            initialReleaseRate: 50, entrances: [.init(x: 0, y: 0)])
        let simulation = try ClassicDOSSimulation(terrain: ClassicDOSTerrain(renderedLevel: rendered),
            configuration: configuration)
        let nativePixels = [terrain, clear, terrain, clear, clear, clear, clear, clear].flatMap { $0 }
        let scene = try macScene(rendered: rendered, pixels: Data(nativePixels), monochrome: false)
        let row = onlyOverwrite ? [decal, clear, decal, clear] : [terrain, decal, terrain, decal]
        #expect(scene.rgba(simulation: simulation).prefix(16) == Data(row.flatMap { $0 }))
        let viewport = SceneRasterContext.Viewport(levelWidth: 2, levelHeight: 1, x: 1, y: 0, width: 1, height: 1)
        try SceneRasterContext.request.withValue(viewport) {
            let createdInViewport = try macScene(rendered: rendered, pixels: Data(nativePixels), monochrome: false)
            #expect(createdInViewport.terrainRGBA == scene.terrainRGBA)
        }
    }

    private func macScene(rendered: ClassicRenderedLevel, pixels: Data, monochrome: Bool) throws -> ClassicMacScene {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let frame: [String: Any] = ["x": 0, "y": 0, "width": rendered.width * 2,
            "height": rendered.height * 2, "file": "terrain.rgba"]
        let manifest: [String: Any] = ["version": 2, "monochrome": monochrome,
            "banks": ["1500": [frame]], "objects": [:]]
        try JSONSerialization.data(withJSONObject: manifest).write(to: directory.appendingPathComponent("manifest.json"))
        try pixels.write(to: directory.appendingPathComponent("terrain.rgba"))
        let art = try ClassicMacArtwork(directory: directory)
        let block = ClassicTerrainPlacement(x: 0, y: 0, id: 0,
            draw: .init(isUpsideDown: false, noOverwrite: false, onlyOverwrite: false, isErase: false))
        let level = try ClassicLevel(data: Data(count: ClassicLevel.recordSize), terrainOverride: [block], objectsOverride: rendered.objects.map(\.placement))
        return try ClassicMacScene(level: level, rendered: rendered, artwork: art, reconstructUnmatched: false)
    }
}
