import Foundation
import Testing
@testable import LemmingsMobileCore

struct MobileLifecycleRecoveryTests {
    @Test func anUnstartedSaveDoesNotSuppressTheBackgroundSave() {
        var lifecycle = MobileLifecycleState()
        let inactive = lifecycle.handle(.becameInactive)
        #expect(inactive.contains(.saveCheckpoint(.suspension)))
        // Preparation failed before the adapter could start a write.
        #expect(lifecycle.handle(.enteredBackground).contains(.saveCheckpoint(.suspension)))
        #expect(lifecycle.requiresPlayerResume)
    }

    @Test func onlyTheActiveWriteCanAcknowledgeSuspension() {
        var lifecycle = MobileLifecycleState()
        let first = lifecycle.beginCheckpoint(.periodic)
        #expect(lifecycle.finishCheckpoint(first, saved: true) == true)
        _ = lifecycle.handle(.becameInactive)
        let pending = lifecycle.beginCheckpoint(.suspension)
        #expect(lifecycle.durableCheckpoint == first)
        #expect(!lifecycle.handle(.becameInactive).contains(.saveCheckpoint(.suspension)))
        #expect(!lifecycle.handle(.enteredBackground).contains(.saveCheckpoint(.suspension)))
        _ = lifecycle.handle(.becameActive)
        _ = lifecycle.handle(.becameInactive)
        let current = lifecycle.beginCheckpoint(.suspension)
        #expect(lifecycle.finishCheckpoint(pending, saved: true) == false)
        #expect(lifecycle.activeCheckpoint == current)
        #expect(lifecycle.finishCheckpoint(current, saved: false) == true)
        #expect(lifecycle.durableCheckpoint == first)
        #expect(lifecycle.failedCheckpoint == current)
        #expect(lifecycle.finishCheckpoint(pending, saved: false) == false)
        #expect(lifecycle.handle(.becameActive).contains(.showResumeControl))
        #expect(lifecycle.failedCheckpoint == current)
        let manual = lifecycle.beginCheckpoint(.suspension)
        #expect(lifecycle.finishCheckpoint(manual, saved: true) == true)
        #expect(lifecycle.failedCheckpoint == nil)
        #expect(lifecycle.durableCheckpoint == manual)
        #expect(lifecycle.requiresPlayerResume)
    }

    @MainActor @Test(arguments: [false, true])
    func preparationCanRetryOnlyWhileTimeRemains(available: Bool) async {
        var attempts = 0
        let request = MobileCheckpointWrite {
            attempts += 1
            throw CocoaError(.fileWriteOutOfSpace)
        }
        do {
            try await request.save(canRetry: { available }) { _ in Issue.record("No checkpoint was prepared.") }
            Issue.record("The save did not report the failure.")
        } catch {
            #expect((error as? CocoaError)?.code == .fileWriteOutOfSpace)
        }
        #expect(attempts == (available ? 2 : 1))
    }

    @MainActor @Test(arguments: ["queue", "seat", "global"], [false, true])
    func partialSaveReopensTheNewestQueueCheckpoint(slot: String, backup: Bool) async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let url = root.appendingPathComponent("current.json")
        let store = MobileCheckpointStore(url: url)
        let queue = UUID(), run = UUID()
        func envelope(_ tick: Int) -> MobileCheckpointEnvelope {
            .init(runID: run, engine: "classic-dos", engineFingerprint: "engine", levelIdentifier: "level",
                  levelIndex: 0, levelFingerprint: "fixture", tick: tick, selectedControl: 0,
                  camera: .init(origin: .init(x: 0, y: 0), zoom: 1), payload: Data([UInt8(tick)]),
                  savedAt: Date(timeIntervalSince1970: Double(tick)), scope: "hotseat.team", owner: "guest",
                  journeyContext: .init(runID: queue, position: 3))
        }
        let previous = envelope(1), current = envelope(2)
        try await store.save(previous)
        let existing = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let destination = try #require(existing.first { file in
            guard file.pathExtension == "json" else { return false }
            if slot == "global" { return file.lastPathComponent == "current.json" }
            return file.lastPathComponent.hasPrefix("scoped-")
                && file.lastPathComponent.contains(queue.uuidString) == (slot == "queue")
        })
        let blocked = backup ? destination.appendingPathExtension("backup") : destination
        let original = root.appendingPathComponent("held")
        try files.moveItem(at: blocked, to: original)
        try files.createDirectory(at: blocked, withIntermediateDirectories: false)
        let request = MobileCheckpointWrite { Task { current } }
        var attempts = 0
        do {
            try await request.save(canRetry: { true }) { saved in
                attempts += 1
                try await store.save(saved)
            }
            Issue.record("A directory blocked the checkpoint write.")
        } catch {
            #expect(attempts == 2)
        }
        try files.removeItem(at: blocked)
        try files.moveItem(at: original, to: blocked)
        let reopened = try await MobileCheckpointStore(url: url)
            .load(owner: "host", scope: "hotseat.team", sequenceID: queue)
        // The store preserves the old global owner in the seat file before writing a new queue.
        let queueCommitted = slot == "global" || (slot == "seat" && backup)
        #expect(reopened == (queueCommitted ? current : previous))
    }

    @Test(arguments: [
        [MobileLifecycleEvent.audioInterruptionBegan, .becameInactive, .enteredBackground, .becameActive],
        [.becameInactive, .audioInterruptionBegan, .enteredBackground, .becameActive],
        [.becameInactive, .enteredBackground, .audioInterruptionBegan, .becameActive],
        [.becameInactive, .enteredBackground, .becameActive, .audioInterruptionBegan],
    ])
    func explicitResumeRecoversWithoutInterruptionEnd(events: [MobileLifecycleEvent]) {
        var lifecycle = MobileLifecycleState()
        var play = MobilePlayState()
        #expect(play.resume(isForeground: true, isInterrupted: false) == true)
        for event in events {
            let effects = lifecycle.handle(event)
            if effects.contains(.pauseSimulation) { play.suspend() }
            #expect(!effects.contains(.resumeSimulation))
            #expect(!effects.contains(.resumeAudio))
            #expect(play.isPaused)
        }
        #expect(lifecycle.isInterrupted)
        #expect(lifecycle.requiresPlayerResume)
        #expect(lifecycle.acceptsInput(menuVisible: true))
        #expect(!lifecycle.acceptsInput(menuVisible: false))

        let effects = lifecycle.handle(.playerRequestedResume)
        #expect(effects == [.resumeSimulation, .resumeAudio])
        #expect(play.resume(isForeground: lifecycle.isForeground, isInterrupted: lifecycle.isInterrupted) == true)
        #expect(!lifecycle.isPaused && !play.isPaused)
        #expect(!lifecycle.isInterrupted && !lifecycle.requiresPlayerResume)
        #expect(lifecycle.acceptsInput(menuVisible: false))
        #expect(lifecycle.handle(.playerRequestedResume).isEmpty)
        // A delayed notification cannot reopen Pause after the player resumed.
        #expect(lifecycle.handle(.audioInterruptionEnded).isEmpty)
        #expect(!lifecycle.isPaused)
    }

    @Test func routeLossCanResumeWithoutAnEndNotification() {
        var state = MobileLifecycleState()
        // The audio adapter maps a lost output route to the same suspension event.
        let effects = state.handle(.audioInterruptionBegan)
        #expect(effects.contains(.showResumeControl))
        #expect(effects.contains(.suspendAudio))
        #expect(state.acceptsInput(menuVisible: true))
        #expect(!state.acceptsInput(menuVisible: false))
        #expect(state.handle(.playerRequestedResume) == [.resumeSimulation, .resumeAudio])
        #expect(!state.isInterrupted && !state.isPaused)
    }

    @Test func backgroundResumeCannotClearTheInterruption() {
        var state = MobileLifecycleState()
        _ = state.handle(.audioInterruptionBegan)
        _ = state.handle(.becameInactive)
        _ = state.handle(.enteredBackground)
        #expect(!state.acceptsInput(menuVisible: true))
        #expect(!state.acceptsInput(menuVisible: false))
        #expect(state.handle(.playerRequestedResume).isEmpty)
        #expect(state.isInterrupted && state.isPaused && state.requiresPlayerResume)
        #expect(state.handle(.becameActive) == [.prepareAudio, .showResumeControl])
        #expect(state.isInterrupted && state.isPaused && state.requiresPlayerResume)
    }

    @Test func normalInterruptionEndStillWaitsForThePlayer() {
        var state = MobileLifecycleState()
        _ = state.handle(.audioInterruptionBegan)
        #expect(state.handle(.audioInterruptionEnded) == [.prepareAudio, .showResumeControl])
        #expect(!state.isInterrupted && state.isPaused && state.requiresPlayerResume)
        #expect(state.handle(.playerRequestedResume) == [.resumeSimulation, .resumeAudio])
    }

    @Test(arguments: [false, true])
    func sleepAndAudioRecoveryPreserveReadyHandover(receivesEnd: Bool) {
        var lifecycle = MobileLifecycleState()
        var play = MobilePlayState()
        for event in [MobileLifecycleEvent.becameInactive, .enteredBackground, .audioInterruptionBegan, .becameActive] {
            let effects = lifecycle.handle(event)
            if effects.contains(.pauseSimulation) { play.suspend() }
            #expect(play.phase == .ready)
            #expect(!effects.contains(.resumeSimulation))
        }
        if receivesEnd {
            #expect(lifecycle.handle(.audioInterruptionEnded) == [.prepareAudio, .showResumeControl])
        }
        #expect(play.phase == .ready)
        #expect(lifecycle.handle(.playerRequestedResume) == [.resumeSimulation, .resumeAudio])
        #expect(play.resume(isForeground: lifecycle.isForeground, isInterrupted: lifecycle.isInterrupted) == true)
        #expect(play.phase == .running)
    }
}
