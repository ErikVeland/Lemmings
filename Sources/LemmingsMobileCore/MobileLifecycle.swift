import Foundation

public enum MobileCheckpointReason: String, Codable, Equatable, Sendable {
    case suspension
    case audioInterruption
    case memoryPressure
    case sceneDisconnect
    case periodic
    case rewardUse

    public var suspendsPlay: Bool {
        self == .suspension || self == .audioInterruption || self == .sceneDisconnect
    }
}

/// Capture the current tick before waiting for an earlier save. Retry at most once.
@MainActor public struct MobileCheckpointWrite {
    private let preparation: Result<Task<MobileCheckpointEnvelope, Error>, Error>
    private let prepare: () throws -> Task<MobileCheckpointEnvelope, Error>

    public init(prepare: @escaping () throws -> Task<MobileCheckpointEnvelope, Error>) {
        self.prepare = prepare
        preparation = Result { try prepare() }
    }

    public func save(canRetry: () -> Bool, write: (MobileCheckpointEnvelope) async throws -> Void) async throws {
        var captured: MobileCheckpointEnvelope?
        do {
            let envelope = try await preparation.get().value
            captured = envelope
            try await write(envelope)
        } catch {
            guard canRetry() else { throw error }
            if let captured {
                try await write(captured)
            } else {
                let envelope = try await prepare().value
                guard canRetry() else { throw error }
                try await write(envelope)
            }
        }
    }
}

public enum MobileLifecycleEvent: Equatable, Sendable {
    case becameInactive
    case enteredBackground
    case becameActive
    case audioInterruptionBegan
    case audioInterruptionEnded
    case memoryWarning
    case sceneDisconnected
    case playerRequestedResume
}

public enum MobileLifecycleEffect: Equatable, Sendable {
    case pauseSimulation
    case resumeSimulation
    case cancelInput
    case saveCheckpoint(MobileCheckpointReason)
    case suspendAudio
    case prepareAudio
    case resumeAudio
    case showResumeControl
    case purgeTransientResources
}

public struct MobileLifecycleState: Equatable, Sendable {
    public private(set) var isForeground = true
    public private(set) var isInterrupted = false
    public private(set) var isPaused = false
    public private(set) var requiresPlayerResume = false
    public private(set) var activeCheckpoint: UUID?
    public private(set) var durableCheckpoint: UUID?
    public private(set) var failedCheckpoint: UUID?
    private var suspensionAttempt: UUID?

    public init() {}

    public mutating func beginCheckpoint(_ reason: MobileCheckpointReason) -> UUID {
        let generation = UUID()
        activeCheckpoint = generation
        if reason.suspendsPlay, !isForeground || isInterrupted { suspensionAttempt = generation }
        return generation
    }

    /// A late completion cannot acknowledge or clear a newer save.
    @discardableResult
    public mutating func finishCheckpoint(_ generation: UUID, saved: Bool) -> Bool {
        guard activeCheckpoint == generation else { return false }
        activeCheckpoint = nil
        if saved { durableCheckpoint = generation }
        failedCheckpoint = saved ? nil : generation
        return true
    }

    /// Menus remain usable while audio is interrupted, including their Resume action.
    public func acceptsInput(menuVisible: Bool) -> Bool {
        isForeground && (!isInterrupted || menuVisible)
    }

    /// Returns work for adapters. The reducer never resumes play by itself.
    public mutating func handle(_ event: MobileLifecycleEvent) -> [MobileLifecycleEffect] {
        switch event {
        case .becameInactive:
            isForeground = false
            requiresPlayerResume = true
            let firstPause = !isPaused
            isPaused = true
            var effects: [MobileLifecycleEffect] = [.cancelInput]
            if firstPause { effects.append(.pauseSimulation) }
            if suspensionAttempt == nil { effects.append(.saveCheckpoint(.suspension)) }
            effects.append(.suspendAudio)
            return effects

        case .enteredBackground:
            isForeground = false
            requiresPlayerResume = true
            isPaused = true
            if suspensionAttempt != nil { return [.suspendAudio] }
            return [.cancelInput, .pauseSimulation, .saveCheckpoint(.suspension), .suspendAudio]

        case .becameActive:
            isForeground = true
            suspensionAttempt = nil
            guard requiresPlayerResume || isInterrupted else { return [.prepareAudio] }
            return [.prepareAudio, .showResumeControl]

        case .audioInterruptionBegan:
            let firstInterruption = !isInterrupted
            isInterrupted = true
            requiresPlayerResume = true
            let firstPause = !isPaused
            isPaused = true
            var effects: [MobileLifecycleEffect] = [.cancelInput]
            if firstPause { effects.append(.pauseSimulation) }
            if firstInterruption, suspensionAttempt == nil { effects.append(.saveCheckpoint(.audioInterruption)) }
            effects.append(.suspendAudio)
            if isForeground { effects.append(.showResumeControl) }
            return effects

        case .audioInterruptionEnded:
            isInterrupted = false
            guard isForeground, requiresPlayerResume else { return [] }
            return [.prepareAudio, .showResumeControl]

        case .memoryWarning:
            if suspensionAttempt != nil { return [.purgeTransientResources] }
            return [.saveCheckpoint(.memoryPressure), .purgeTransientResources]

        case .sceneDisconnected:
            isForeground = false
            requiresPlayerResume = true
            isPaused = true
            if suspensionAttempt != nil { return [.cancelInput, .pauseSimulation, .suspendAudio] }
            return [.cancelInput, .pauseSimulation, .saveCheckpoint(.sceneDisconnect), .suspendAudio]

        case .playerRequestedResume:
            guard isForeground, requiresPlayerResume else { return [] }
            // Suspension and route loss may have no matching interruption-ended event.
            // Explicit Resume retries audio activation; failure must not block gameplay.
            isInterrupted = false
            requiresPlayerResume = false
            isPaused = false
            suspensionAttempt = nil
            return [.resumeSimulation, .resumeAudio]
        }
    }
}
