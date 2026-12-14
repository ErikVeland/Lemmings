import CryptoKit
import Foundation
import NxlvKit
import Testing

// Each digest covers the ordered CE physics states from tick 1 through the
// last Mass Replay Check update. The reference comes from CE 1.2.0 alone.
private struct CEFrameDigest {
    private var hash = SHA256()
    private var terrainRevision: Int?
    private var terrainDigest: SHA256.Digest?
    private var bytes = Data()

    private static let actions: [NeoLemmixAction: UInt8] = [
        .walking: 1, .ascending: 2, .digging: 3, .climbing: 4, .drowning: 5,
        .hoisting: 6, .building: 7, .bashing: 8, .mining: 9, .falling: 10,
        .floating: 11, .splatting: 12, .exiting: 13, .vaporizing: 14, .blocking: 15,
        .shrugging: 16, .ohNo: 17, .exploding: 18, .platforming: 20, .stacking: 21,
        .stoning: 22, .stoneFinish: 23, .swimming: 24, .gliding: 25, .disarming: 26,
        .fencing: 28, .reaching: 29, .shimmying: 30, .jumping: 31, .dehoisting: 32,
        .sliding: 33, .lasering: 34, .removed: 0
    ]
    private static let traits: [NeoLemmixTrait] = [
        .slider, .climber, .swimmer, .floater, .glider, .disarmer, .zombie, .neutral
    ]

    private mutating func integer(_ value: Int) {
        withUnsafeBytes(of: Int32(value).littleEndian) { bytes.append(contentsOf: $0) }
    }

    private mutating func append(_ lemming: NeoLemmixLemming) {
        // CE freezes the action during transport and sets a separate flag.
        let action = lemming.teleportReturnAction ?? lemming.action
        let visual = lemming.teleportReturnAnimationFrame ?? lemming.animationFrame
        let phase: Int
        switch action {
        case .walking: phase = visual % 4
        case .digging: phase = lemming.isStartingAction ? 0 : (visual + 15) % 16
        case .sliding: phase = 0
        case .lasering: phase = visual % 12
        default: phase = visual
        }
        integer(lemming.id)
        integer(lemming.position.x)
        integer(lemming.position.y)
        integer(lemming.direction.rawValue)
        integer(action == .ascending ? lemming.teleportReturnActionProgress ?? lemming.actionProgress : 0)
        integer(lemming.fallDistance)
        integer(lemming.trueFallDistance)
        integer(lemming.bomberCountdown ?? 0)
        integer(phase)
        integer(lemming.teleportReturnBricksRemaining ?? lemming.bricksRemaining)
        bytes.append(Self.actions[action] ?? 255)
        bytes.append(lemming.action == .teleporting ? 1 : 0)
        for trait in Self.traits { bytes.append(lemming.traits.contains(trait) ? 1 : 0) }
        bytes.append(lemming.hasBeenOhNo == true ? 1 : 0)
        bytes.append(lemming.traits.contains(.blocker) ? 1 : 0)
        bytes.append(lemming.isStartingAction ? 1 : 0)
    }

    mutating func append(_ simulation: NeoLemmixSimulation) {
        bytes.removeAll(keepingCapacity: true)
        let terrain = simulation.terrain
        if simulation.tickCount == 1 {
            integer(terrain.width)
            integer(terrain.height)
        }
        integer(simulation.tickCount)
        integer(simulation.lemmings.count)
        integer(simulation.releasedCount)
        integer(simulation.savedCount)
        integer(simulation.savedCount + simulation.lostCount)
        integer(simulation.clonedCount)
        integer(simulation.spawnInterval)
        integer(simulation.entrancesAreOpen ? 1 : 0)
        integer(simulation.isNuking ? 1 : 0)
        for skill in NeoLemmixSkill.allCases {
            integer((simulation.skills[skill] ?? .finite(0)).availableCount ?? -1)
        }
        for lemming in simulation.lemmings { append(lemming) }
        if terrainRevision != simulation.terrainRevision {
            terrainRevision = simulation.terrainRevision
            var masks = SHA256()
            for mask in [terrain.solidMask, terrain.steelMask, terrain.oneWayMask] {
                mask.withUnsafeBytes { masks.update(bufferPointer: $0) }
            }
            terrainDigest = masks.finalize()
        }
        if let terrainDigest { bytes.append(contentsOf: terrainDigest) }
        hash.update(data: bytes)
    }

    var hex: String { hash.finalize().map { String(format: "%02x", $0) }.joined() }
}

extension FiatLemReplayTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_FIAT_REPLAYS"] != nil),
          arguments: ["Incipio", "Proficio", "Scando", "Impero"])
    func compareCEFrames(_ rank: String) throws {
        let environment = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(environment["LEMMINGS_FIAT_FULL_RESOURCES"]))
            .appendingPathComponent("NeoLemmix")
        let folder = URL(fileURLWithPath: try #require(environment["LEMMINGS_FIAT_REPLAYS"]))
        let manifest = repository.appendingPathComponent("Documentation/ReleaseReadiness/FiatLem-CE-frames.tsv")
        let rows = try String(contentsOf: manifest, encoding: .utf8).split(separator: "\n").dropFirst()
        try #require(rows.count == 80)
        let pack = try #require(NeoLemmixPackLibrary.discover(in: root.appendingPathComponent("levels/Fiat Lem!")).first)
        let resolver = NxlvStyleResolver(stylesRootURL: root.appendingPathComponent("styles"))
        let files = try replayIndex(in: [folder, repository.appendingPathComponent("Tests/Fixtures/FiatLem")])
        var checked = Set<String>()
        for row in rows {
            let fields = row.split(separator: "\t").map(String.init)
            try #require(fields.count == 7)
            let path = fields[6]
            guard path.hasPrefix(rank + "/") else { continue }
            try #require(checked.insert(path).inserted)
            let source = try #require(pack.levels.first { $0.relativePath == path })
            try #require(source.levelID == fields[0])
            let level = try #require(NxlvLevel(text: String(contentsOf: source.url, encoding: .utf8)))
            let file = try #require(files[fields[1]], "Missing replay for \(path)")
            let decoded = NxrpReplayDecoder.decode(try String(contentsOf: file, encoding: .utf8))
            try #require(!decoded.hasErrors)
            let replay = try #require(decoded.replay)
            try replay.verifyLevelIdentity(level)
            let resolution = resolver.resolve(level: level)
            try #require(resolution.isComplete)
            let result = NxlvRenderer().render(level: level, resolution: resolution)
            try #require(!result.hasErrors)
            let rendered = try #require(result.renderedLevel)
            var playback = try NxrpReplayPlayback(sourceCompatibleReplay: replay, level: level, renderedLevel: rendered)
            let ticks = try #require(Int(fields[2]))
            var digest = CEFrameDigest()
            for _ in 0..<ticks {
                _ = try playback.step()
                digest.append(playback.simulation)
            }
            #expect(playback.simulation.didWin, "\(path)")
            #expect(playback.simulation.tickCount == ticks, "\(path)")
            #expect(digest.hex == fields[5], "\(path)")
            #expect(playback.observedCompletionFrame == Int(fields[3]), "\(path)")
            #expect(playback.simulation.savedCount == Int(fields[4]), "\(path)")
            #expect(playback.sourceAssignmentRejections.isEmpty && playback.sourceStateDivergences.isEmpty, "\(path)")
        }
        #expect(checked.count == 20)
    }
}
