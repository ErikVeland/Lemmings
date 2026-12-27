import Foundation

/// Rewind and frame stepping for the DOS engine.
///
/// Storing a copy of the simulation every tick is not practical, because each
/// one carries two full terrain masks. This keeps a keyframe every few seconds
/// and a log of every command, then reconstructs any exact tick by restoring
/// the nearest earlier keyframe and simulating forward. The result is exact,
/// not approximate, because the engine is deterministic.
///
/// Each keyframe records how many commands had been applied when it was taken.
/// Replay resumes from that index, which removes any ambiguity about commands
/// issued on the same tick the keyframe was captured.
public struct ClassicDOSRewind: Codable, Sendable {
    /// A command as it was actually applied, with the tick it landed on.
    public struct LoggedCommand: Codable, Equatable, Sendable {
        public let tick: Int
        public let action: ClassicDOSReplayAction

        public init(tick: Int, action: ClassicDOSReplayAction) {
            self.tick = tick
            self.action = action
        }
    }

    private struct Keyframe: Codable, Sendable {
        let tick: Int
        let state: ClassicDOSSimulation
        /// Commands already applied when this was captured.
        let commandCount: Int
    }

    public private(set) var simulation: ClassicDOSSimulation
    public private(set) var commands: [LoggedCommand] = []

    private var keyframes: [Keyframe] = []
    private var appliedCommandCount = 0
    private let interval: Int
    private let maximumKeyframes: Int
    /// Captured before play changes the terrain. Older checkpoints decode without it.
    private var initialLevelFingerprint: String?
    private var bonusSkillSpent: ClassicSkill?
    public var bonusSkillWasSpent: Bool { bonusSkillSpent != nil || simulation.bonusSkillUsed }

    /// - Parameters:
    ///   - keyframeInterval: ticks between keyframes. Larger values use less
    ///     memory and take longer to seek.
    ///   - maximumKeyframes: how far back the history reaches.
    public init(
        simulation: ClassicDOSSimulation,
        keyframeInterval: Int = ClassicDOSRules.ticksPerSecond * 3,
        maximumKeyframes: Int = 120
    ) {
        self.simulation = simulation
        self.interval = max(1, keyframeInterval)
        self.maximumKeyframes = max(2, maximumKeyframes)
        keyframes = [Keyframe(tick: simulation.tickCount, state: simulation, commandCount: 0)]
        initialLevelFingerprint = simulation.levelSourceFingerprint
    }

    /// Checkpoints retain the oldest state and log. Intermediate keyframes are rebuilt on demand.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(simulation, forKey: .simulation)
        try values.encode(commands, forKey: .commands)
        try values.encode(Array(keyframes.prefix(1)), forKey: .keyframes)
        try values.encode(appliedCommandCount, forKey: .appliedCommandCount)
        try values.encode(interval, forKey: .interval)
        try values.encode(maximumKeyframes, forKey: .maximumKeyframes)
        try values.encodeIfPresent(initialLevelFingerprint, forKey: .initialLevelFingerprint)
        try values.encodeIfPresent(bonusSkillSpent, forKey: .bonusSkillSpent)
    }

    // MARK: - Running forward

    @discardableResult
    public mutating func tick() -> [ClassicDOSEvent] {
        let events = simulation.tick()
        applyPendingCommands()
        captureIfNeeded()
        return events
    }

    @discardableResult
    public mutating func assign(_ skill: ClassicSkill, to lemmingID: Int)
        -> ClassicDOSAssignmentResult
    {
        let result = simulation.assign(skill, to: lemmingID)
        if result == .assigned {
            discardFutureCommands()
            commands.append(LoggedCommand(
                tick: simulation.tickCount,
                action: .assign(lemmingID: lemmingID, skill: skill)))
            appliedCommandCount = commands.count
        }
        return result
    }

    public func canGrantBonusSkill(_ skill: ClassicSkill) -> Bool {
        !bonusSkillWasSpent && simulation.canGrantBonusSkill(skill)
    }

    @discardableResult public mutating func grantBonusSkill(_ skill: ClassicSkill) -> Bool {
        guard canGrantBonusSkill(skill), simulation.grantBonusSkill(skill) else { return false }
        bonusSkillSpent = skill
        discardFutureCommands()
        commands.append(.init(tick: simulation.tickCount, action: .bonusSkill(skill)))
        appliedCommandCount = commands.count
        return true
    }

    public mutating func setReleaseRate(_ value: Int) {
        let before = simulation.releaseRate
        simulation.setReleaseRate(value)
        guard simulation.releaseRate != before else { return }
        discardFutureCommands()
        commands.append(LoggedCommand(
            tick: simulation.tickCount, action: .releaseRate(simulation.releaseRate)))
        appliedCommandCount = commands.count
    }

    public mutating func beginNuke() {
        guard !simulation.isNuking else { return }
        simulation.beginNuke()
        guard simulation.isNuking else { return }
        discardFutureCommands()
        commands.append(LoggedCommand(tick: simulation.tickCount, action: .nuke))
        appliedCommandCount = commands.count
    }

    private mutating func captureIfNeeded() {
        // A few recent states make repeated short backward steps cheap without
        // shortening the existing sparse history or changing checkpoint files.
        let recentInterval = max(1, ClassicDOSRules.ticksPerSecond / 2)
        let usesRecentCache = interval == ClassicDOSRules.ticksPerSecond * 3 && maximumKeyframes == 120
        guard simulation.tickCount % interval == 0 || (usesRecentCache && simulation.tickCount % recentInterval == 0) else { return }
        guard keyframes.last?.tick != simulation.tickCount else { return }
        keyframes.append(Keyframe(
            tick: simulation.tickCount, state: simulation, commandCount: appliedCommandCount))
        if usesRecentCache {
            let recentCutoff = simulation.tickCount - ClassicDOSRules.ticksPerSecond * 2
            let oldestTick = keyframes.first?.tick
            keyframes.removeAll { frame in
                frame.tick != oldestTick && frame.tick % interval != 0 && frame.tick < recentCutoff
            }
        }
        let stateBytes = max(1, simulation.terrain.width * simulation.terrain.height * 2
            + simulation.terrain.visualErasureMask.count
            + simulation.lemmings.count * MemoryLayout<ClassicDOSLemming>.stride + 4_096
            + (simulation.blockerContacts?.count ?? 0) * MemoryLayout<LemmingBlockerContact>.stride
            + (simulation.canopyCues?.count ?? 0) * MemoryLayout<LemmingCanopyCue>.stride)
        let limit = max(1, min(maximumKeyframes + (usesRecentCache ? 5 : 0),
            RuntimeMemoryBudget.shared.snapshot().historyBytes / stateBytes))
        while keyframes.count > limit {
            if !usesRecentCache { keyframes.removeFirst(); continue }
            // Keep the earliest restore point and spread acceleration states across the run.
            let olderEnd = max(2, keyframes.count - max(1, limit / 2))
            let removal = (1..<olderEnd).min {
                keyframes[$0 + 1].tick - keyframes[$0 - 1].tick < keyframes[$1 + 1].tick - keyframes[$1 - 1].tick
            } ?? 1
            keyframes.remove(at: removal)
        }
    }

    // MARK: - Going back

    /// The earliest tick that history still reaches.
    public var earliestTick: Int { keyframes.first?.tick ?? simulation.tickCount }
    public var currentTick: Int { simulation.tickCount }
    public var canRewind: Bool { simulation.challengeRules?.noRewind != true && simulation.tickCount > earliestTick }
    /// Commands that belong to the current point, excluding a future kept for scrubbing.
    public var appliedCommands: [LoggedCommand] { Array(commands.prefix(appliedCommandCount)) }

    /// Restores the score when an older checkpoint retains the start and its input log.
    public mutating func recoverAttemptScoring() {
        guard simulation.attemptScore == nil, let first = keyframes.first, first.tick == 0,
              (0...ClassicDOSReplayPlayer.defaultTickLimit).contains(currentTick) else { return }
        var replay = self
        replay.simulation = first.state.withAttemptScoring()
        replay.keyframes = [Keyframe(tick: first.tick, state: replay.simulation, commandCount: first.commandCount)]
        replay.appliedCommandCount = first.commandCount
        replay.applyPendingCommands()
        while replay.currentTick < currentTick, !replay.simulation.isComplete {
            if Task.isCancelled { return }
            replay.tick()
        }
        guard replay.currentTick == currentTick,
              ClassicDOSReplayRecorder.stateHash(of: replay.simulation)
                == ClassicDOSReplayRecorder.stateHash(of: simulation) else { return }
        simulation.recoverAttemptScoring(from: replay.simulation)
        if simulation.terrain.visualErasureMask.isEmpty, !replay.simulation.terrain.visualErasureMask.isEmpty {
            simulation.recoverVisualErasures(from: replay.simulation)
        }
        keyframes = replay.keyframes
    }

    /// Rebuilds artwork edits in an older checkpoint from its retained commands.
    public mutating func recoverVisualErasures() {
        let start = earliestTick
        let end = currentTick
        guard simulation.terrain.visualErasureMask.isEmpty, start >= 0, end > start,
              end - start <= ClassicDOSReplayPlayer.defaultTickLimit,
              commands.prefix(appliedCommandCount).contains(where: { command in
                  switch command.action {
                  case .nuke, .assign(_, .bomber), .assign(_, .basher), .assign(_, .miner), .assign(_, .digger):
                      return true
                  default:
                      return false
                  }
              }),
              var replay = preparedSeek(toTick: start) else { return }

        while replay.currentTick < end, !replay.simulation.isComplete {
            if Task.isCancelled { return }
            replay.tick()
        }
        guard replay.currentTick == end, !replay.simulation.terrain.visualErasureMask.isEmpty,
              ClassicDOSReplayRecorder.stateHash(of: replay.simulation)
                == ClassicDOSReplayRecorder.stateHash(of: simulation) else { return }
        simulation.recoverVisualErasures(from: replay.simulation)
    }

    /// Prepare a private cursor without replaying ticks on the caller's input path.
    public func preparedSeek(toTick target: Int) -> ClassicDOSRewind? {
        guard target >= earliestTick, simulation.challengeRules?.noRewind != true || target >= currentTick else { return nil }
        var copy = self
        if target < simulation.tickCount {
            guard let keyframe = keyframes.last(where: { $0.tick <= target }) else { return nil }
            copy.simulation = keyframe.state
            copy.appliedCommandCount = keyframe.commandCount
            copy.applyPendingCommands()
            copy.keyframes.removeAll { $0.tick > target }
        }
        return copy
    }

    /// Moves to an exact tick, forward or back.
    ///
    /// Returns false when the target is outside the history that is still held.
    @discardableResult
    public mutating func seek(toTick target: Int) -> Bool {
        guard target >= earliestTick, simulation.challengeRules?.noRewind != true || target >= currentTick else { return false }
        if target == simulation.tickCount { return true }

        // Seeking forward from here is cheaper than restarting from a keyframe.
        if target > simulation.tickCount {
            advance(to: target)
            return simulation.tickCount == target
        }

        guard let keyframe = keyframes.last(where: { $0.tick <= target }) else { return false }
        simulation = keyframe.state
        appliedCommandCount = keyframe.commandCount
        applyPendingCommands()
        // Drop keyframes that are now in the future, so history stays ordered.
        keyframes.removeAll { $0.tick > target }
        advance(to: target)
        return simulation.tickCount == target
    }

    /// Steps back one tick.
    @discardableResult
    public mutating func stepBackward() -> Bool {
        seek(toTick: simulation.tickCount - 1)
    }

    /// Steps forward one tick.
    @discardableResult
    public mutating func stepForward() -> Bool {
        guard !simulation.isComplete else { return false }
        tick()
        return true
    }

    /// Rewinds by a number of seconds, clamped to what history holds.
    @discardableResult
    public mutating func rewind(seconds: Double) -> Bool {
        guard seconds.isFinite, seconds >= 0 else { return false }
        let available = simulation.tickCount - earliestTick
        let requested = (Double(ClassicDOSRules.ticksPerSecond) * seconds).rounded()
        let ticks = requested >= Double(available) ? available : Int(requested)
        return seek(toTick: simulation.tickCount - ticks)
    }

    /// Starts live play from this point without repeating commands from the old future.
    public mutating func resumeFromCurrentTick() {
        discardFutureCommands()
    }

    /// A successful new command also replaces the abandoned future branch.
    private mutating func discardFutureCommands() {
        commands.removeSubrange(appliedCommandCount...)
        keyframes.removeAll { $0.tick > simulation.tickCount }
    }

    private mutating func applyPendingCommands() {
        while appliedCommandCount < commands.count,
              commands[appliedCommandCount].tick == simulation.tickCount {
            apply(commands[appliedCommandCount].action)
            appliedCommandCount += 1
        }
    }

    /// Simulates forward with the same command timing as normal playback.
    private mutating func advance(to target: Int) {
        while simulation.tickCount < target, !simulation.isComplete {
            tick()
        }
    }

    private mutating func apply(_ action: ClassicDOSReplayAction) {
        switch action {
        case let .assign(lemmingID, skill):
            _ = simulation.assign(skill, to: lemmingID)
        case let .releaseRate(value):
            simulation.setReleaseRate(value)
        case .nuke:
            simulation.beginNuke()
        case let .bonusSkill(skill):
            if simulation.grantBonusSkill(skill) { bonusSkillSpent = skill }
        }
    }

    // MARK: - Reporting

    /// Rough memory held by the history, for tuning the interval.
    public var estimatedMemoryBytes: Int {
        let terrain = simulation.terrain.width * simulation.terrain.height * 2
        return keyframes.reduce(into: 0) { total, frame in
            total += terrain + frame.state.lemmings.count * MemoryLayout<ClassicDOSLemming>.stride + 4_096
            total += (frame.state.blockerContacts?.count ?? 0) * MemoryLayout<LemmingBlockerContact>.stride
            total += (frame.state.canopyCues?.count ?? 0) * MemoryLayout<LemmingCanopyCue>.stride
        }
    }

    public var keyframeCount: Int { keyframes.count }

    /// Turns the session into a replay, so a rewound run still records one.
    public func replay(rank: String, number: Int, title: String, initialStateHash: String)
        -> ClassicDOSReplay
    {
        ClassicDOSReplay(
            rank: rank,
            number: number,
            title: title,
            initialStateHash: initialStateHash,
            initialLevelFingerprint: initialLevelFingerprint,
            events: appliedCommands.map { ClassicDOSReplayEvent(tick: $0.tick, action: $0.action, afterTick: true) }
        )
    }
}
