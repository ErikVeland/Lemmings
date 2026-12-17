import CryptoKit
import Foundation
import NxlvKit
import Testing
@testable import LemmingsAppCore

@MainActor struct RecoveryPerformanceTests {
    private enum Failure: Error { case mainThread, timeout }
    private func checkpoint(tick: Int = 0) -> RunRecovery {
        .init(engine: "test", profileID: "owner", runID: UUID(), dataSetID: "lemmings", levelIndex: 0,
              levelFingerprint: "level", initialStateHash: "initial", tick: tick, events: [], stateHash: "",
              usedRewind: false, nukeCount: 0, rewindCount: 0, undoCount: 0, selectedSkill: 0, scrollX: 0, scrollY: 0, savedAt: Date(timeIntervalSinceReferenceDate: Double(tick)))
    }

    @Test func deferredHashUsesImmutableClassicAndSequelStates() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent("Sources/Ports/lemmings_dos_1991-07-30")
        let level = try ClassicDataSet.detect(directory: directory).campaign.levels[0].level
        let ground = try ClassicGroundSet.load(style: level.groundStyle, from: directory)
        let scene = try ClassicLevelRenderer.render(level, groundSet: ground)
        var classic = try ClassicDOSSimulation(level: level, renderedLevel: scene,
            mainDATAssets: ClassicMainDATAssets.load(from: directory))
        var l2 = try lemmings2()
        var l3 = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
            attributes: [UInt16](repeating: 0x1000, count: 128 * 64), entrance: .init(x: 20, y: 20),
            exits: [.init(x: 110, y: 46)], total: 2, releaseInterval: 20, releaseDelay: 0))
        let capturedClassic = classic, capturedL2 = l2, capturedL3 = l3
        let builders: [@Sendable () throws -> String] = [
            { ClassicDOSReplayRecorder.stateHash(of: capturedClassic) },
            { try L2RunRecovery.stateHash(capturedL2) },
            { L3RunRecovery.stateHash(capturedL3) }
        ]
        let expected = try builders.map { try $0() }
        let storage = try AppStorage.temporary(named: "deferred-hashes")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(directory: storage.applicationSupport)
        let gate = DispatchSemaphore(value: 0), entered = DispatchSemaphore(value: 0)
        let values = builders.map { _ in checkpoint() }
        for (index, builder) in builders.enumerated() {
            store.save(values[index], prepareStateHash: {
                guard !Thread.isMainThread else { throw Failure.mainThread }
                if index == 0 {
                    entered.signal()
                    guard gate.wait(timeout: .now() + 10) == .success else { throw Failure.timeout }
                }
                return try builder()
            }) { _ in }
        }
        defer { gate.signal() }
        try #require(entered.wait(timeout: .now() + 10) == .success)
        for _ in 0..<10 { _ = classic.tick(); l2.step(); l3.step() }
        #expect(ClassicDOSReplayRecorder.stateHash(of: classic) != expected[0])
        #expect(try L2RunRecovery.stateHash(l2) != expected[1])
        #expect(L3RunRecovery.stateHash(l3) != expected[2])
        gate.signal()
        try store.checkSaveSucceeded()
        for (index, value) in values.enumerated() {
            let saved = try RunRecoveryFile(url: storage.applicationSupport.appendingPathComponent(value.runID.uuidString + ".json")).load()
            #expect(saved?.stateHash == expected[index])
            #expect(saved?.tick == value.tick && saved?.profileID == "owner")
        }
    }

    @Test func lemmings3RecoveryHashIncludesMolePatrolPhase() throws {
        let ground = [UInt16](repeating: 0x20, count: 64 * 48)
        let ready = Lemmings3Runtime.Creature(id: 1, kind: .mole, x: 32, y: 40)
        var patrolling = ready
        patrolling.molePatrolTick = 3
        func game(_ creature: Lemmings3Runtime.Creature) throws -> Lemmings3Runtime {
            try Lemmings3Runtime(configuration: .init(width: 64, height: 48, attributes: ground,
                entrance: .init(x: 4, y: 40), exits: [.init(x: 56, y: 40)], total: 1,
                releaseInterval: 1, releaseDelay: 1000, creatures: [creature]))
        }
        #expect(L3RunRecovery.stateHash(try game(ready)) != L3RunRecovery.stateHash(try game(patrolling)))
    }

    @Test func tribesRecoveryHashesMatchTheFormatBeforeSpatialMotion() throws {
        var game = try lemmings2()
        for _ in 0..<10 { game.step() }
        var impact = try lemmings2(rollerAgainstWall: true)
        impact.step()
        impact.step()
        let assigned = impact.assign(slot: 0, to: 0)
        try #require(assigned)
        impact.step()
        #expect(impact.rideContacts?.last?.outcome == .wall)
        var blocker = try lemmings2(groundSkill: .blocker)
        for _ in 0..<17 where (blocker.lemmings.first?.x ?? 0) < 32 { blocker.step() }
        let posted = blocker.assign(slot: 0, to: 0)
        try #require(posted)
        for _ in 0..<48 where blocker.blockerContacts == nil { blocker.step() }
        _ = try #require(blocker.blockerContacts?.last)
        let omitted = Set(["soundEvents", "bonusSkillSlot", "hazardContacts", "terrainContacts", "warpCues",
                           "gadgetCues", "vaultReleases", "rideContacts", "nextProjectileID", "toolShots", "burstCues",
                           "blockerContacts", "canopyCues", "fanDrafts"])
        let encodedMasks = try RecoveryValueEncoding.data(game.configuration.terrainMasks)
        #expect(encodedMasks.range(of: Data("laserFootprint".utf8)) == nil)
        #expect(encodedMasks.range(of: Data("flameFootprints".utf8)) == nil)
        for state in [game, impact, blocker] {
            for includeConfiguration in [false, true] {
                var legacy = SHA256()
                for field in Mirror(reflecting: state).children {
                    let name = try #require(field.label)
                    guard !omitted.contains(name), includeConfiguration || name != "configuration" else { continue }
                    legacy.update(data: Data(name.utf8))
                    legacy.update(data: try RecoveryValueEncoding.data(field.value))
                }
                let expected = legacy.finalize().map { String(format: "%02x", $0) }.joined()
                #expect(try L2RunRecovery.stateHash(state, includeConfiguration: includeConfiguration) == expected)
            }
        }
    }

    @Test func tribesRecoveryEncodesFillParticlesWithoutTheirVisualOrigin() throws {
        var game = try lemmings2(groundSkill: .sandPourer)
        game.step()
        game.step()
        let assigned = game.assign(slot: 0, to: 0)
        try #require(assigned)
        for _ in 0..<5 { game.step() }
        _ = try #require(game.liveFillSamples.first)
        let streams = try #require(Mirror(reflecting: game).children.first { $0.label == "fillStreams" })
        let encoded = try RecoveryValueEncoding.data(streams.value)
        #expect(encoded.range(of: Data("origin\0".utf8)) == nil)
        #expect(encoded.range(of: Data("startedAt\0".utf8)) == nil)
        #expect(encoded.range(of: Data("particles\0".utf8)) != nil)
    }

    @Test func neoRecoveryAndLeaderboardIdentityIgnoreBurstPresentation() throws {
        var terrain = try NeoLemmixTerrain(width: 100, height: 80)
        for x in 0..<100 { terrain.setSolid(true, x: x, y: 50) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 40, y: 50))], skills: [.stoner: .finite(1)]))
        #expect(game.assign(skill: .stoner, to: 0).wasAssigned)
        game.run(ticks: 18)
        #expect(game.burstCues?.last?.kind == .petrify)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "burstCues")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
    }

    @Test func neoLeaderboardHashIgnoresRecentTerrainContacts() throws {
        var terrain = try NeoLemmixTerrain(width: 100, height: 80)
        for x in 0..<100 { terrain.setSolid(true, x: x, y: 50) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 40, y: 50))], skills: [.builder: .finite(1)]))
        #expect(game.assign(skill: .builder, to: 0).wasAssigned)
        game.run(ticks: 9)
        _ = try #require(game.terrainContacts?.last)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "terrainContacts")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
    }

    @Test func neoRecoveryAndLeaderboardIdentityIgnoreTheCommittedLaserCue() throws {
        var terrain = try NeoLemmixTerrain(width: 112, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 70) }
        for x in 54...66 {
            for y in 47...60 { terrain.setSolid(true, x: x, y: y) }
        }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 40, y: 70))], skills: [.laserer: .finite(1)]))
        #expect(game.assign(skill: .laserer, to: 0).wasAssigned)
        game.tick()
        _ = try #require(game.laserCues?.last)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "laserCues")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
    }

    @Test func neoRecoveryAndLeaderboardIdentityIgnoreTheBlockerTurns() throws {
        var terrain = try NeoLemmixTerrain(width: 112, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 70) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 2,
            requiredToSave: 1, spawnInterval: 30, entrances: [], preplacedLemmings: [
                .init(position: .init(x: 50, y: 70)), .init(position: .init(x: 44, y: 70))
            ], skills: [.blocker: .finite(1)]))
        #expect(game.assign(skill: .blocker, to: 0).wasAssigned)
        game.tick()
        _ = try #require(game.blockerContacts?.last)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "blockerContacts")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
    }

    @Test func neoRecoveryAndLeaderboardIdentityIgnoreUtilityPresentation() throws {
        var terrain = try NeoLemmixTerrain(width: 112, height: 96)
        for x in 0..<terrain.width { terrain.setSolid(true, x: x, y: 70) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [], zones: [
                .init(id: 3, effect: .splitter, bounds: .init(x: 41, y: 70, width: 1, height: 1), direction: .left)
            ], preplacedLemmings: [.init(position: .init(x: 40, y: 70))]))
        game.tick()
        _ = try #require(game.utilityCues?.last)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "utilityCues")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
        #expect(legacy.splitterDirections?[3] == .right)
    }

    @Test func neoLeaderboardHashIgnoresDioramaWarpCues() throws {
        var terrain = try NeoLemmixTerrain(width: 100, height: 80)
        for x in 0..<100 { terrain.setSolid(true, x: x, y: 50) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [], zones: [
                .init(id: 1, effect: .teleporter, bounds: .init(x: 41, y: 50, width: 1, height: 1), pairing: 1),
                .init(id: 2, effect: .receiver, bounds: .init(x: 70, y: 50, width: 1, height: 1), pairing: 1)
            ], preplacedLemmings: [.init(position: .init(x: 40, y: 50))]))
        game.tick()
        #expect(game.warpCues?.count == 2)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "warpCues")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
    }

    @Test func neoRecoveryAndLeaderboardIdentityIgnoreCanopyPresentation() throws {
        var terrain = try NeoLemmixTerrain(width: 100, height: 110)
        for x in 0..<100 { terrain.setSolid(true, x: x, y: 94) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 40, y: 10), traits: [.floater])]))
        for _ in 0..<25 where game.canopyCues?.last?.descent != -1 { game.tick() }
        #expect(game.canopyCues?.last?.descent == -1)
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "canopyCues")
        var legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
        game.tick()
        legacy.tick()
        #expect(game == legacy)
    }

    @Test func neoRecoveryAndLeaderboardIgnoreCloneAndInfectionPresentation() throws {
        var terrain = try NeoLemmixTerrain(width: 128, height: 72)
        for x in 0..<128 { terrain.setSolid(true, x: x, y: 52) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 3,
            requiredToSave: 1, spawnInterval: 30, entrances: [], preplacedLemmings: [
                .init(position: .init(x: 20, y: 52), direction: .right, traits: [.zombie]),
                .init(position: .init(x: 27, y: 52), direction: .right),
                .init(position: .init(x: 88, y: 52), direction: .right)
            ], skills: [.cloner: .finite(1)]))
        game.enqueue(.assign(lemmingID: 1, skill: .cloner))
        game.tick()
        #expect(game.identityCues?.map(\.kind) == [.clone, .infection])
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "identityCues")
        var legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(legacy.lemmings.last?.traits.contains(.zombie) == true)
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
        game.run(ticks: NeoLemmixIdentityCue.lifetime)
        legacy.run(ticks: NeoLemmixIdentityCue.lifetime)
        #expect(game == legacy)
    }

    @Test func neoRecoveryAndLeaderboardIdentityIgnoreGadgetPresentation() throws {
        var terrain = try NeoLemmixTerrain(width: 100, height: 80)
        for x in 0..<100 { terrain.setSolid(true, x: x, y: 50) }
        var game = try NeoLemmixSimulation(terrain: terrain, configuration: .init(totalLemmings: 1,
            requiredToSave: 1, spawnInterval: 30, entrances: [], zones: [
                .init(id: 1, effect: .oneShotTrap, bounds: .init(x: 41, y: 50, width: 1, height: 1),
                      isDisarmable: true, animationFrames: 5)
            ], preplacedLemmings: [.init(position: .init(x: 40, y: 50), traits: [.disarmer])]))
        game.tick()
        #expect(game.gadgetCues?.last?.kind == .disarm)
        #expect(game.disarmedTrapIDs == [1])
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        saved.removeValue(forKey: "gadgetCues")
        saved.removeValue(forKey: "disarmedTrapIDs")
        let legacy = try JSONDecoder().decode(NeoLemmixSimulation.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(game.matchesReplayState(legacy))
        #expect(try ActionReplayState.neolemmix(game).hash() == ActionReplayState.neolemmix(legacy).hash())
    }

    @Test func busyAutosavesCoalesceAndSessionSaveRemainsOrdered() throws {
        let storage = try AppStorage.temporary(named: "coalesced-recovery")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(directory: storage.applicationSupport)
        let first = checkpoint(), skipped = checkpoint(tick: 1), latest = checkpoint(tick: 2)
        let gate = DispatchSemaphore(value: 0), entered = DispatchSemaphore(value: 0)
        store.save(first, coalescing: true, prepareStateHash: {
            entered.signal()
            guard gate.wait(timeout: .now() + 10) == .success else { throw Failure.timeout }
            return "first"
        }) { _ in }
        defer { gate.signal() }
        try #require(entered.wait(timeout: .now() + 10) == .success)
        store.save(skipped, coalescing: true, prepareStateHash: { "skipped" }) { _ in }
        store.save(latest, prepareStateHash: { "latest" }) { _ in }
        gate.signal()
        try store.checkSaveSucceeded()
        #expect(!FileManager.default.fileExists(atPath: storage.applicationSupport.appendingPathComponent(skipped.runID.uuidString + ".json").path))
        #expect(try store.latest(profileID: "owner")?.stateHash == "latest")
        try store.clear(latest.runID)
        #expect(try store.latest(profileID: "owner")?.stateHash == "first")
    }

    @Test func failedHashPreservesCheckpointAndAllowsRetry() throws {
        let storage = try AppStorage.temporary(named: "failed-recovery-hash")
        defer { storage.removeTemporaryFiles() }
        let store = RunRecoveryStore(directory: storage.applicationSupport)
        var value = checkpoint()
        value.stateHash = "original"
        store.save(value, immediately: true) { _ in }
        store.save(value, coalescing: true, prepareStateHash: { throw Failure.timeout }) { _ in }
        #expect(throws: Failure.self) { try store.checkSaveSucceeded() }
        #expect(try store.latest(profileID: "owner")?.stateHash == "original")
        store.save(value, coalescing: true, prepareStateHash: { "retried" }) { _ in }
        try store.checkSaveSucceeded()
        #expect(try store.latest(profileID: "owner")?.stateHash == "retried")
    }

    private func lemmings2(rollerAgainstWall: Bool = false, groundSkill: Lemmings2Runtime.Skill? = nil) throws -> Lemmings2Runtime {
        let frame = Lemmings2SpriteFrame(x: 0, y: 0, width: 1, height: 1, pixels: [7], opaque: [true])
        let masks = try Lemmings2TerrainMasks(digger: frame, basher: Array(repeating: frame, count: 8),
            miner: Array(repeating: frame, count: 4), exploder: frame, brick: frame,
            stacker: Array(repeating: frame, count: 2), platformer: frame)
        let hasFloor = rollerAgainstWall || groundSkill != nil
        let solid = (0..<9_600).map { index -> Bool in
            let row = index / 120
            if hasFloor && row >= 60 { return true }
            guard rollerAgainstWall, row >= 37 else { return false }
            return (24..<34).contains(index % 120)
        }
        return try Lemmings2Runtime(configuration: .init(width: 120, height: 80,
            pixels: solid.map { $0 ? 7 : 0 }, solid: solid,
            palette: [UInt8](repeating: 255, count: 1_024),
            entrance: .init(x: 20, y: hasFloor ? 56 : 45, width: 1, height: 1),
            exits: [.init(x: 100, y: 50, width: 16, height: 16)],
            skills: [groundSkill ?? (rollerAgainstWall ? .roller : .jumper)], supplies: [3],
            total: 2, timeLimit: 120, releaseInterval: 20, terrainMasks: masks, firstReleaseTick: 1))
    }
}
