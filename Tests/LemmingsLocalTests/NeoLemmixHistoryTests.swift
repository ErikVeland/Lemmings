#if os(macOS)
import Foundation
import Testing
import LemmingsAppCore
import NxlvKit
@testable import LemmingsLocal

struct NeoLemmixHistoryTests {
    private func game(locked: Bool = false, zones: [NeoLemmixZone] = []) throws -> NeoLemmixSession {
        var terrain = try NeoLemmixTerrain(width: 200, height: 80)
        for x in 0..<200 { terrain.setSolid(true, x: x, y: 48) }
        for y in 0...48 {
            terrain.setSolid(true, x: 0, y: y)
            terrain.setSolid(true, x: 199, y: y)
        }
        let config = try NeoLemmixConfiguration(totalLemmings: 1, requiredToSave: 1, spawnInterval: 30,
            spawnIntervalLocked: locked, entrances: [], zones: zones,
            preplacedLemmings: [.init(position: .init(x: 20, y: 48))],
            skills: [.builder: .finite(5), .cloner: .finite(1), .climber: .finite(1)])
        return NeoLemmixSession(simulation: try .init(terrain: terrain, configuration: config), width: 200, height: 80)
    }

    private func save(_ session: NeoLemmixSession) throws -> RunRecovery {
        let checkpoint = RunRecovery(engine: "test", profileID: "local", runID: UUID(),
            dataSetID: "neolemmix", levelIndex: 0, levelFingerprint: "level", initialStateHash: "initial",
            tick: session.currentTick, events: [], stateHash: "state", usedRewind: session.usedRewind,
            nukeCount: session.nukeCount, rewindCount: session.rewindCount, undoCount: session.undoCount,
            selectedSkill: 0, scrollX: 33, scrollY: 6, neo: session.recovery, sourcePath: "/fixture.nxlv")
        return try JSONDecoder().decode(RunRecovery.self, from: JSONEncoder().encode(checkpoint))
    }

    @Test func displayedPopulationIncludesClonesAndPreplacedLemmings() throws {
        let session = try game()
        #expect(session.released == 1 && session.total == 1)
        let clone = try #require(session.skills.firstIndex { $0.name == "Cloner" })
        #expect(session.assign(skillIndex: clone, to: 0) == nil)
        #expect(session.released == 2 && session.total == 2)
        #expect(session.required == 1 && session.simulation.releasedCount == 0)
        #expect(session.activeCount == 2 && session.simulation.lostCount == 0)
    }

    @Test func hiddenTeleporterDoesNotCountAsLost() throws {
        let session: any GameSession = try game(zones: [
            .init(id: 50, effect: .teleporter, bounds: .init(x: 21, y: 48, width: 1, height: 1), pairing: 7, animationFrames: 2),
            .init(id: 51, effect: .receiver, bounds: .init(x: 70, y: 48, width: 2, height: 2), pairing: 7, animationFrames: 2)
        ])
        session.tick()
        #expect(session.lemmings.isEmpty)
        #expect(session.released == 1 && session.activeCount == 1 && session.canStillReachRequirement)
        #expect(session.released - session.saved - session.activeCount == 0)
    }

    @Test func pendingIntervalSurvivesReplayWithoutChangingDeltaUnits() throws {
        let session = try game()
        session.adjustRate(by: -1)
        session.adjustRate(by: -1)
        #expect(session.rate == 28 && session.simulation.spawnInterval == 30)
        let deltas: [Int] = session.recovery.inputs.compactMap {
            if case let .rate(delta) = $0.action { return delta }
            return nil
        }
        #expect(deltas == [-1, -2])
        let restored = try game()
        try restored.restore(save(session))
        #expect(!restored.usedRewind && restored.rate == 28)
        session.tick()
        restored.tick()
        #expect(session.simulation.spawnInterval == 28 && restored.simulation == session.simulation)
        session.setRateLimit(maximum: true)
        session.adjustRate(by: .min)
        #expect(session.rate == NeoLemmixRules.minimumSpawnInterval)
        session.adjustRate(by: .max)
        #expect(session.rate == 30)
        session.adjustRate(by: -2)
        session.tick()
        #expect(session.rate == 28)
        let locked = try game(locked: true)
        locked.adjustRate(by: -1)
        locked.setRateLimit(maximum: true)
        #expect(locked.rate == 30 && locked.recovery.inputs.isEmpty)
    }

    @Test func terrainForwardScrubAndBranchReopenExactly() throws {
        let session = try game()
        #expect(!session.stepBackward())
        for _ in 0..<34 { session.tick() }
        let builder = try #require(session.skills.firstIndex { $0.name == "Builder" })
        #expect(session.assign(skillIndex: builder, to: 0) == nil)
        let assigned = session.simulation
        #expect(session.assign(skillIndex: builder, to: 0) != nil)
        #expect(session.simulation == assigned)
        for _ in 0..<16 { session.tick() }
        let built = session.simulation
        #expect(built.terrainRevision > 0)
        #expect(session.stepBackward() && session.lastCues.isEmpty)
        #expect(session.stepForward() && session.simulation == built)
        #expect(session.rewind(seconds: 1) && session.currentTick == 33)
        #expect(session.skillAssignments.isEmpty && session.recovery.inputs.isEmpty)
        #expect(session.stepForward() && session.simulation == assigned)
        for _ in 0..<16 { #expect(session.stepForward()) }
        #expect(session.simulation == built)
        #expect(session.rewind(seconds: 1))
        let climber = try #require(session.skills.firstIndex { $0.name == "Climber" })
        #expect(session.assign(skillIndex: climber, to: 0) == nil)
        #expect(session.stepForward())
        #expect(session.skillAssignments == ["climber": 1] && session.recovery.inputs.count == 1)
        let reopened = try game()
        let checkpoint = try save(session)
        try reopened.restore(checkpoint)
        #expect(reopened.simulation == session.simulation && reopened.usedRewind)
        #expect(reopened.rewindCount == session.rewindCount && checkpoint.scrollX == 33 && checkpoint.scrollY == 6)
        #expect(reopened.stepBackward() && reopened.stepBackward())
        reopened.resumeFromRewind()
        #expect(reopened.stepForward() && reopened.skillAssignments.isEmpty)
    }

    @Test func cancelledIntervalAndLegacyDeltasReopenExactly() throws {
        let session = try game()
        session.adjustRate(by: -1)
        session.adjustRate(by: 1)
        #expect(session.rate == 30)
        let restored = try game()
        try restored.restore(save(session))
        #expect(!restored.usedRewind && restored.rate == 30)
        restored.tick()
        #expect(restored.simulation.spawnInterval == 30)

        let fresh = try game()
        var legacy = try save(fresh)
        var state = fresh.simulation
        state.enqueue(.setSpawnInterval(29))
        state.enqueue(.setSpawnInterval(29))
        let edit = NeoRunRecovery.Input(tick: 0, action: .rate(delta: -1))
        legacy.neo = .init(initialState: fresh.simulation, state: state, inputs: [edit, edit])
        let reopened = try game()
        try reopened.restore(legacy)
        #expect(!reopened.usedRewind && reopened.rate == 29)
        reopened.tick()
        #expect(reopened.simulation.spawnInterval == 29)
    }

    @Test func nukeUndoAndRescrubKeepAssistanceAndDiscardFuture() throws {
        let session = try game()
        for _ in 0..<7 { session.tick() }
        let before = session.simulation
        session.nuke()
        for _ in 0..<5 { session.tick() }
        let after = session.simulation
        #expect(session.rewind(seconds: 6.0 / 17))
        #expect(!session.isNuking && !session.canUndoNuke)
        for _ in 0..<6 { #expect(session.stepForward()) }
        #expect(session.simulation == after && session.canUndoNuke && session.nukeCount == 1)
        session.undoNuke()
        #expect(session.simulation == before && !session.canUndoNuke && session.recovery.inputs.isEmpty)
        #expect(session.undoCount == 1 && session.rewindCount == 1 && session.usedRewind)
        let reopened = try game()
        try reopened.restore(save(session))
        #expect(reopened.simulation == before && reopened.nukeCount == 1 && reopened.undoCount == 1)
    }

    @Test func boundedHistoryAndUnverifiedRestoreBoundary() throws {
        let session = try game()
        for _ in 0..<1_300 { session.tick() }
        #expect(session.currentTick == 1_300)
        #expect(session.cachedFrameCount <= 30)
        #expect(session.rewind(seconds: 1_000) && session.currentTick == 0)
        #expect(!session.stepBackward())
        session.tick()
        session.adjustRate(by: -1)
        var saved = try save(session)
        saved.neo = .init(initialState: session.recovery.initialState, state: session.simulation, inputs: [])
        let restored = try game()
        try restored.restore(saved)
        #expect(restored.usedRewind && !restored.stepBackward())
        restored.tick()
        #expect(restored.stepBackward() && restored.simulation == session.simulation)
    }
}
#endif
