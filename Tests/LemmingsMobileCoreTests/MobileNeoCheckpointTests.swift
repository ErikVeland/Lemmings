import Foundation
import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileNeoCheckpointTests {
    private func fixture() throws -> NeoLemmixSimulation {
        var terrain = try NeoLemmixTerrain(width: 64, height: 32)
        for x in 0..<64 { terrain.setSolid(true, x: x, y: 20) }
        let configuration = try NeoLemmixConfiguration(
            totalLemmings: 1, requiredToSave: 0, spawnInterval: 30, entrances: [],
            preplacedLemmings: [.init(position: .init(x: 20, y: 20))], skills: [.builder: .infinite])
        return try NeoLemmixSimulation(terrain: terrain, configuration: configuration)
    }

    private func open(_ initial: NeoLemmixSimulation) -> NeoLemmixMobileSession {
        NeoLemmixMobileSession(simulation: initial, controls: [.builder], engineFingerprint: "engine",
                               levelIdentifier: "neo/1", levelIndex: 0, levelFingerprint: "level")
    }

    private struct SavedState: Decodable {
        let simulation: NeoLemmixSimulation
    }

    @Test func invalidTargetPreservesUneditedCheckpoint() throws {
        let initial = try fixture()
        let session = open(initial)
        #expect(!session.assign(control: 0, to: -1))
        try open(initial).restoreCheckpointPayload(session.checkpointPayload())
    }

    @Test(arguments: [false, true], [false, true])
    func rejectedAssignmentPreservesAcceptedMove(reject: Bool, advance: Bool) throws {
        let initial = try fixture()
        let session = open(initial)
        let target = try #require(session.targetCandidates(for: 0).first).id
        try #require(session.assign(control: 0, to: target))
        let accepted = try JSONDecoder().decode(SavedState.self, from: session.checkpointPayload())
        if reject {
            #expect(!session.assign(control: 0, to: target))
            #expect(session.assignmentRejection(control: 0, to: target) != nil)
        }
        #expect(session.assignedSkillCount == 1)
        #expect(try JSONDecoder().decode(SavedState.self, from: session.checkpointPayload()).simulation == accepted.simulation)
        if advance { session.tick() }
        let restored = open(initial)
        try restored.restoreCheckpointPayload(session.checkpointPayload())
        #expect(restored.snapshot == session.snapshot)
        #expect(restored.assignedSkillCount == 1)
        if !advance { #expect(!restored.assign(control: 0, to: target)) }
        restored.tick()
        #expect(restored.stepBackward())
        #expect(restored.snapshot == session.snapshot)
        try open(initial).restoreCheckpointPayload(restored.checkpointPayload())
    }

    @Test(arguments: [false, true])
    func legacyRejectionRequiresExactReplay(includingNuke: Bool) throws {
        enum Input: Encodable {
            case assign(tick: Int, skill: NeoLemmixSkill, target: Int)
            case nuke(tick: Int)
        }
        struct LegacyCheckpoint: Encodable {
            var version = 1
            let levelFingerprint = "level"
            var simulation: NeoLemmixSimulation
            var simulationBeforeNuke: NeoLemmixSimulation?
            var inputs: [Input]
        }
        let initial = try fixture()
        var state = initial
        let target = try #require(state.lemmings.first).id
        try #require(state.assign(skill: .builder, to: target).wasAssigned)
        let accepted = state
        try #require(!state.assign(skill: .builder, to: target).wasAssigned)
        var legacy = LegacyCheckpoint(simulation: state, inputs: [.assign(tick: 0, skill: .builder, target: target)])
        if includingNuke {
            legacy.simulationBeforeNuke = state
            legacy.simulation.enqueue(.nuke)
            legacy.inputs.append(.nuke(tick: 0))
        }
        let restored = open(initial)
        try restored.restoreCheckpointPayload(JSONEncoder().encode(legacy))
        if includingNuke { try #require(restored.undoEndRun()) }
        let rewritten = try restored.checkpointPayload()
        let recovered = try JSONDecoder().decode(SavedState.self, from: rewritten).simulation
        #expect(recovered.withoutAttemptScoring() == accepted)
        #expect(recovered == accepted.withAttemptScoring())
        #expect(recovered.attemptScore == AttemptScore(rescue: 0, proximity: 0, solved: 0))
        try open(initial).restoreCheckpointPayload(rewritten)

        let inputs = legacy.inputs
        legacy.inputs[0] = .assign(tick: 0, skill: .builder, target: target + 1)
        #expect(throws: MobileSessionError.invalidCheckpoint) {
            try open(initial).restoreCheckpointPayload(JSONEncoder().encode(legacy))
        }
        legacy.inputs = inputs
        legacy.simulation.enqueue(.setSpawnInterval(17))
        #expect(throws: MobileSessionError.invalidCheckpoint) {
            try open(initial).restoreCheckpointPayload(JSONEncoder().encode(legacy))
        }
    }
}
