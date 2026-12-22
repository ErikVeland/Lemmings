import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileDioramaWorkshopTests {
    @Test func classicDioramaBackpackFollowsPermanentSkillAssignments() throws {
        let width = 100, height = 48
        let terrain = try ClassicDOSTerrain(width: width, height: height,
            solidMask: Data((0..<(width * height)).map { $0 / width >= 32 ? UInt8(1) : 0 }),
            steelMask: Data(repeating: 0, count: width * height))
        let simulation = try ClassicDOSSimulation(terrain: terrain, configuration: .init(
            totalLemmings: 1, requiredToSave: 1, timeLimitTicks: 1_000, initialReleaseRate: 50,
            entrances: [.init(x: 20, y: 12)], triggers: [], initialSkills: [.climber: 1, .floater: 1],
            maximumX: width - 1, maximumY: height - 1))
        let session = ClassicMobileSession(simulation: simulation, levelIdentifier: "pack-regression", levelIndex: 0)
        for _ in 0..<80 where session.dioramaActors.isEmpty { session.tick() }
        let actor = try #require(session.dioramaActors.first)
        #expect(actor.passivePackColours.isEmpty)
        let floater = try #require(ClassicSkill.allCases.firstIndex(of: .floater))
        let climber = try #require(ClassicSkill.allCases.firstIndex(of: .climber))
        #expect(session.assign(control: floater, to: actor.id))
        #expect(session.dioramaActors.first?.passivePackColours == [0xF08524])
        #expect(session.assign(control: climber, to: actor.id))
        #expect(session.dioramaActors.first?.passivePackColours == [0x9B4EC6])
    }

    @Test @MainActor func tribesDioramaBackpackFollowsPermanentSkillsAndIgnoresOneShotMoves() throws {
        let width = 120, height = 80
        let solid = (0..<(width * height)).map { $0 / width >= 60 }
        let pixels: [UInt8] = solid.map { $0 ? 6 : 0 }
        let tile = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: tile, basher: Array(repeating: tile, count: 8),
            miner: Array(repeating: tile, count: 4), exploder: tile, brick: tile,
            stacker: Array(repeating: tile, count: 2), platformer: tile)
        let runtime = try Lemmings2Runtime(configuration: .init(width: width, height: height,
            pixels: pixels, solid: solid,
            palette: Array(repeating: 255, count: 1_024), entrance: .init(x: 20, y: 45, width: 1, height: 1),
            exits: [.init(x: 100, y: 50, width: 16, height: 16)],
            skills: [.floater, .climber, .jumper], supplies: [1, 1, 1], total: 2, timeLimit: 120,
            releaseInterval: 20, terrainMasks: masks, firstReleaseTick: 1))
        let session = Lemmings2MobileSession(runtime: runtime, engineFingerprint: "pack", levelIdentifier: "pack",
            levelIndex: 0, levelFingerprint: "pack")
        let mac = try #require(session.dioramaTerrain)
        #expect(mac.highResolutionArtwork.count == width * height * 16)
        var settings = ClassicSettings(); settings.graphics = .dosVGA
        session.applySettings(settings)
        let vga = try #require(session.dioramaTerrain)
        #expect(vga.highResolutionArtwork.isEmpty)
        #expect(vga.solid == mac.solid && vga.artwork == mac.artwork)
        settings.graphics = .macintosh; session.applySettings(settings)
        #expect(session.dioramaTerrain?.highResolutionArtwork == mac.highResolutionArtwork)
        #expect(session.snapshot.tick == 0)
        for _ in 0..<80 where !session.dioramaActors.contains(where: { $0.action == "walking" }) { session.tick() }
        let actor = try #require(session.dioramaActors.first(where: { $0.action == "walking" }))
        func colours() -> [UInt32]? { session.dioramaActors.first(where: { $0.id == actor.id })?.passivePackColours }
        #expect(colours() == [])
        #expect(session.assign(control: 0, to: actor.id))
        #expect(colours() == [0xF08524])
        #expect(session.assign(control: 1, to: actor.id))
        #expect(colours() == [0x9B4EC6])
        #expect(session.assign(control: 2, to: actor.id))
        #expect(colours() == [0x9B4EC6])
    }

    @Test func neoDioramaBackpackReadsPreplacedPermanentTraits() throws {
        var terrain = try NeoLemmixTerrain(width: 100, height: 48)
        for x in 0..<100 { terrain.setSolid(true, x: x, y: 32) }
        let simulation = try NeoLemmixSimulation(terrain: terrain, configuration: .init(
            totalLemmings: 2, requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [
                .init(position: .init(x: 20, y: 32), traits: [.glider, .climber, .disarmer, .neutral]),
                .init(position: .init(x: 70, y: 32))
            ], skills: [:]))
        let session = NeoLemmixMobileSession(simulation: simulation, controls: [],
            engineFingerprint: "pack-regression", levelIdentifier: "pack-regression", levelIndex: 0,
            levelFingerprint: "pack-regression")
        #expect(session.dioramaActors.first(where: \.isNeutral)?.passivePackColours == [0x975C2F, 0xAF58E0, 0xFFDD21])
        #expect(session.dioramaActors.first(where: { !$0.isNeutral })?.passivePackColours == [])
        session.tick()
        #expect(session.dioramaActors.first(where: \.isNeutral)?.passivePackColours == [0x975C2F, 0xAF58E0, 0xFFDD21])
    }

    @Test func workshopUsesDescriptiveTitlesWithoutChangingLevelIdentity() throws {
        let expectedTitles = [NxlvKit.L10n.text("Dig Down"), NxlvKit.L10n.text("Across the Gap")]
        #expect(MobileDioramaWorkshop.levels.map(\.title) == expectedTitles)

        for (index, title) in expectedTitles.enumerated() {
            let level = try MobileDioramaWorkshop.open(index: index)
            #expect(level.summary.title == title)
            #expect(level.session.levelIdentifier == "vision/workshop/\(index)")
        }
    }
}
