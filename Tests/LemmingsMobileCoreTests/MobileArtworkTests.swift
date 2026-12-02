import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileArtworkTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func nativeArtworkKeepsAuthoredPixelsAndSimulation() throws {
        let directory = Self.root.appendingPathComponent(".build/ios-ports/lemmings_dos_1991-07-30")
        let set = try ClassicDataSet.detect(directory: directory)
        let level = try #require(set.campaign.levels.first).level
        let ground = try ClassicGroundSet.load(style: level.groundStyle, from: directory)
        let assets = try ClassicMainDATAssets.load(from: directory)
        let rendered = try ClassicLevelRenderer.render(level, groundSet: ground, specialGraphic: nil)
        let initial = try ClassicDOSSimulation(level: level, renderedLevel: rendered, mainDATAssets: assets)
        let config = initial.configuration
        let simulation = try ClassicDOSSimulation(terrain: initial.terrain,
            configuration: .init(totalLemmings: config.totalLemmings, requiredToSave: config.requiredToSave,
                timeLimitTicks: config.timeLimitTicks, initialReleaseRate: config.initialReleaseRate,
                entrances: config.entrances, triggers: config.triggers,
                initialSkills: Dictionary(uniqueKeysWithValues: ClassicSkill.allCases.map { ($0, 20) }),
                maximumX: config.maximumX, maximumY: config.maximumY, mechanics: config.mechanics),
            destructionMasks: initial.comparisonDestructionMasks)
        let palette = try ClassicLemmingPalette.inLevelVGA(terrainPalette: ground.terrainPalette)
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundle) }
        let macRoot = Self.root.appendingPathComponent(".build/mac-artwork/export/lemmings")
            .resolvingSymlinksInPath().deletingLastPathComponent()
        try FileManager.default.createSymbolicLink(at: bundle.appendingPathComponent("MacArtwork"), withDestinationURL: macRoot)
        try FileManager.default.createSymbolicLink(at: bundle.appendingPathComponent("AmigaArtwork"), withDestinationURL: Self.root.appendingPathComponent(".build/amiga-artwork/export"))
        let game = ClassicMobileSession(simulation: simulation, renderedLevel: rendered, assets: assets, palette: palette,
            levelIdentifier: "fixture", levelIndex: 0, authoredLevel: level, ground: ground, artworkFamily: "lemmings", artworkRoot: bundle)
        for _ in 0..<120 { game.tick() }
        let runningState = try #require(JSONSerialization.jsonObject(with: game.checkpointPayload()) as? NSDictionary)
        var switchedFrames = Set<Data>()
        for source in [ClassicGraphicsSource.amiga, .macintosh, .macintoshMonochrome, .dosVGA, .amiga] {
            var settings = ClassicSettings(); settings.graphics = source; settings.colorDepth = .full
            game.applySettings(settings)
            let frame = try game.render(highlight: nil)
            #expect(frame.width == rendered.width * (source == .dosVGA ? 1 : 2))
            #expect(try JSONSerialization.jsonObject(with: game.checkpointPayload()) as? NSDictionary == runningState)
            switchedFrames.insert(frame.rgba)
        }
        #expect(switchedFrames.count == 4)
        #expect(game.rewind(seconds: Double(game.snapshot.tick) / game.ticksPerSecond))
        for (source, kind) in [(ClassicGraphicsSource.macintosh, "MacArtwork"), (.amiga, "AmigaArtwork"), (.macintoshMonochrome, "MacArtwork/monochrome")] {
            var settings = ClassicSettings(); settings.graphics = source; settings.colorDepth = .full
            game.applySettings(settings)
            let art = try ClassicMacArtwork(directory: bundle.appendingPathComponent(kind + "/lemmings"))
            let scene = try ClassicMacScene(level: level, rendered: rendered, artwork: art, groundSet: ground,
                reconstructUnmatched: source != .amiga)
            let frame = try game.render(highlight: nil)
            #expect(frame.width == rendered.width * 2)
            #expect(frame.height == rendered.height * 2)
            #expect(frame.rgba == scene.rgba(simulation: simulation))
            #expect(game.renderScale == 2)
            if source == .macintoshMonochrome {
                #expect(art.monochrome)
                let pixels = [UInt8](frame.rgba)
                let binary = stride(from: 0, to: pixels.count, by: 4).allSatisfy { p -> Bool in
                    if pixels[p + 3] == 0 { return true }
                    let value: UInt8 = pixels[p]
                    guard value == 0 || value == 255 else { return false }
                    return value == pixels[p + 1] && value == pixels[p + 2]
                }
                #expect(binary)
            }
            #expect(ClassicDOSReplayRecorder.stateHash(of: game.finalSimulation) == ClassicDOSReplayRecorder.stateHash(of: simulation))
            for _ in 0..<60 { game.tick() }
            if source == .macintoshMonochrome {
                let checkpoint = try game.checkpointPayload()
                let target = try #require(game.targetCandidates(for: 0).first)
                let original = try game.render(highlight: nil)
                var patterns = Set<Data>()
                for (climber, floater) in [(true, false), (false, true), (true, true)] {
                    try game.restoreCheckpointPayload(checkpoint)
                    if climber { #expect(game.assign(control: 0, to: target.id)) }
                    if floater { #expect(game.assign(control: 1, to: target.id)) }
                    let marked = try game.render(highlight: nil)
                    #expect(marked != original)
                    patterns.insert(marked.rgba)
                    let state = ClassicDOSReplayRecorder.stateHash(of: game.finalSimulation)
                    settings.showClassicSkillBackpacks = false
                    game.applySettings(settings)
                    #expect(try game.render(highlight: nil) == original)
                    #expect(ClassicDOSReplayRecorder.stateHash(of: game.finalSimulation) == state)
                    #expect(game.targetCandidates(for: 0).contains { $0.id == target.id && $0.point == target.point })
                    settings.showClassicSkillBackpacks = true
                    game.applySettings(settings)
                    #expect(try game.render(highlight: nil) == marked)
                }
                #expect(patterns.count == 3)
                try game.restoreCheckpointPayload(checkpoint)
                #expect(try game.render(highlight: nil) == original)
            }
            let target = try #require(game.targetCandidates(for: 0).first)
            _ = try game.render(highlight: .init(id: target.id, point: target.point, state: target.assignment))
            #expect(game.skillCursorFrame(control: 0) != nil)
            for _ in 0..<60 where !game.targetCandidates(for: 7).contains(where: { $0.assignment == .eligible }) { game.tick() }
            let digger = try #require(game.targetCandidates(for: 7).first(where: { $0.assignment == .eligible }))
            #expect(game.assign(control: 7, to: digger.id))
            let checkpoint = try game.checkpointPayload()
            for _ in 0..<24 {
                game.tick()
                try checkTerrainCache(game)
            }
            #expect(game.rewind(seconds: 1))
            try checkTerrainCache(game)
            try game.restoreCheckpointPayload(checkpoint)
            try checkTerrainCache(game)
            #expect(game.rewind(seconds: Double(game.snapshot.tick) / game.ticksPerSecond))
        }
        var settings = ClassicSettings(); settings.graphics = .dosVGA; settings.colorDepth = .amigaOCS
        game.applySettings(settings)
        let frame = try game.render(highlight: nil)
        #expect(frame.width == rendered.width)
        #expect(game.renderScale == 1)
        #expect(stride(from: 0, to: frame.rgba.count, by: 4).allSatisfy {
            frame.rgba[$0] % 17 == 0 && frame.rgba[$0 + 1] % 17 == 0 && frame.rgba[$0 + 2] % 17 == 0
        })
        for _ in 0..<120 where !game.targetCandidates(for: 7).contains(where: { $0.assignment == .eligible }) { game.tick() }
        let digger = try #require(game.targetCandidates(for: 7).first(where: { $0.assignment == .eligible }))
        #expect(game.assign(control: 7, to: digger.id))
        for _ in 0..<24 { game.tick(); try checkTerrainCache(game) }
    }

    @Test func finalDigSweepRefreshesCachedMacintoshTerrain() throws {
        let directory = Self.root.appendingPathComponent(".build/ios-ports/lemmings_dos_1991-07-30")
        let macRoot = Self.root.appendingPathComponent(".build/mac-artwork/export")
        let set = try ClassicDataSet.detect(directory: directory)
        let level = try #require(set.campaign.levels.first).level
        let ground = try ClassicGroundSet.load(style: level.groundStyle, from: directory)
        let assets = try ClassicMainDATAssets.load(from: directory)
        let rendered = try ClassicLevelRenderer.render(level, groundSet: ground)
        let simulation = try ClassicDOSSimulation(level: level, renderedLevel: rendered, mainDATAssets: assets)
        let resources = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: resources) }
        try FileManager.default.createSymbolicLink(at: resources.appendingPathComponent("MacArtwork"), withDestinationURL: macRoot)
        try FileManager.default.createSymbolicLink(at: resources.appendingPathComponent("AmigaArtwork"),
            withDestinationURL: Self.root.appendingPathComponent(".build/amiga-artwork/export"))
        let game = ClassicMobileSession(simulation: simulation, renderedLevel: rendered, assets: assets, palette: [],
            levelIdentifier: "just-dig", levelIndex: 0, authoredLevel: level, ground: ground,
            artworkFamily: "lemmings", artworkRoot: resources)
        var settings = ClassicSettings()
        settings.graphics = .macintosh
        settings.colorDepth = .full
        game.applySettings(settings)

        for _ in 0..<133 { game.tick() }
        let digger = try #require(game.finalSimulation.lemmings.first)
        try #require(digger.foot == ClassicDOSPoint(x: 801, y: 79))
        try #require(game.assign(control: 7, to: digger.id))
        for _ in 0..<210 where game.finalSimulation.lemmings[0].foot.y < 105 { game.tick() }
        try #require(game.finalSimulation.lemmings[0].foot.y == 105)
        let solid = game.finalSimulation.terrain.solidMask

        let viewport = SceneRasterContext.Viewport(levelWidth: rendered.width, levelHeight: rendered.height,
            x: 797, y: 105, width: 9, height: 1)
        func render() throws -> MobilePixelFrame {
            try SceneRasterContext.request.withValue(viewport) {
                try SceneRasterContext.drawActors.withValue(false) { try game.render(highlight: nil) }
            }
        }
        let before = try render()
        try #require(before.width == 18 && before.height == 2)
        try #require(before.rgba[3] == 255)
        for _ in 0..<8 where game.finalSimulation.lemmings[0].action == .digging { game.tick() }
        try #require(game.finalSimulation.lemmings[0].action == .falling)
        #expect(game.finalSimulation.terrain.solidMask == solid)
        let after = try render()
        #expect(stride(from: 3, to: after.rgba.count, by: 4).allSatisfy { after.rgba[$0] == 0 })
        game.releaseTransientResources()
        #expect(try render() == after)

        let digest = ClassicDOSReplayRecorder.stateHash(of: game.finalSimulation)
        let checkpoint = try game.checkpointPayload()
        func preErasureHistory(_ value: Any) -> Any {
            if var object = value as? [String: Any] {
                object.removeValue(forKey: "visualErasures")
                return object.mapValues(preErasureHistory)
            }
            if let array = value as? [Any] { return array.map(preErasureHistory) }
            return value
        }
        let legacy = try JSONSerialization.data(withJSONObject:
            preErasureHistory(JSONSerialization.jsonObject(with: checkpoint)))
        settings.graphics = .dosVGA
        game.applySettings(settings)
        try game.restoreCheckpointPayload(legacy)
        for source in [ClassicGraphicsSource.dosVGA, .amiga, .macintoshMonochrome, .macintosh,
                       .custom(name: "Missing artwork")] {
            for depth in ClassicColorDepth.allCases {
                for display in ClassicDisplayMode.allCases {
                    for effects in [false, true] {
                        settings.graphics = source
                        settings.colorDepth = depth
                        settings.display = display
                        settings.hdEffectsEnabled = effects
                        game.applySettings(settings)
                        let frame = try render()
                        let scale = [.amiga, .macintoshMonochrome, .macintosh].contains(source) ? 2 : 1
                        #expect(frame.width == 9 * scale && frame.height == scale)
                        #expect(stride(from: 3, to: frame.rgba.count, by: 4).allSatisfy { frame.rgba[$0] == 0 })
                        #expect(ClassicDOSReplayRecorder.stateHash(of: game.finalSimulation) == digest)
                    }
                }
            }
        }
    }

    private func checkTerrainCache(_ game: ClassicMobileSession) throws {
        let cached = try game.render(highlight: nil)
        game.releaseTransientResources()
        #expect(try game.render(highlight: nil) == cached)
    }

    @Test func countdownHoldsWhenHiddenAndCancelsForPlanning() {
        var countdown = GameplayStartCountdown()
        countdown.arm()
        #expect(countdown.number == 3)
        _ = countdown.advance(seconds: 5, visible: false)
        #expect(countdown.number == 3)
        _ = countdown.advance(seconds: 1, visible: true)
        #expect(countdown.number == 2)
        countdown.cancel()
        #expect(!countdown.isActive)
        #expect(countdown.number == nil)
    }
}
