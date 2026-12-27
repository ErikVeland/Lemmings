import Foundation

public enum ClassicForumChallengeSessionError: Error, Equatable, Sendable {
    case unknownEvent, wrongSource, wrongEvent, malformedCheckpoint, incomplete, resultMismatch, unverifiableAssistance
}

/// Challenge checkpoints contain only the exact daily identity and a bounded
/// deterministic action log. They never encode an ordinary campaign slot or a
/// mutable simulation snapshot as evidence. Restore must replay the pinned
/// pristine level to the exact tick; the frontend must use its own archive.
public struct ClassicForumChallengeCheckpoint: Codable, Equatable, Sendable {
    public static let currentSchema = 1
    public let schema: Int
    public let leaderboardID: String
    public let utcDay: Int
    public let attemptID: UUID
    public let mode: ClassicForumChallengeAttemptMode
    public let tick: Int
    public let events: [ClassicDOSReplayEvent]

    public init(schema: Int = Self.currentSchema, leaderboardID: String, utcDay: Int, attemptID: UUID,
                mode: ClassicForumChallengeAttemptMode, tick: Int, events: [ClassicDOSReplayEvent]) {
        self.schema = schema; self.leaderboardID = leaderboardID; self.utcDay = utcDay
        self.attemptID = attemptID; self.mode = mode; self.tick = tick; self.events = events
    }
}

/// Separate native authority for a single Classic daily attempt. Deliberately
/// has no normal progression, rescue-counter, Game Center, or save-store hooks.
/// Frontends can bind read-only simulation/HUD state and submit only through the
/// challenge ledger. Practice and rated replay evidence never share a record.
public struct ClassicForumChallengeSession: Sendable {
    public let event: ClassicForumChallengeEvent
    public private(set) var attemptID: UUID
    public let mode: ClassicForumChallengeAttemptMode
    private let pristine: ClassicDOSSimulation
    public private(set) var history: ClassicDOSRewind
    public var simulation: ClassicDOSSimulation { history.simulation }

    public init(calendar: ClassicForumChallengeCalendar, onUTC day: Int, base: ClassicDOSSimulation,
                mode: ClassicForumChallengeAttemptMode = .replayVerified) throws {
        guard let event = calendar.scheduledEvent(onUTC: day) else { throw ClassicForumChallengeSessionError.unknownEvent }
        guard mode == .practice || !event.entry.rules.noRewind else { throw ClassicForumChallengeSessionError.unverifiableAssistance }
        guard let game = event.entry.start(base: base) else { throw ClassicForumChallengeSessionError.wrongSource }
        self.event = event; self.mode = mode; pristine = base
        attemptID = UUID(); history = ClassicDOSRewind(simulation: game)
    }

    @discardableResult public mutating func tick() -> [ClassicDOSEvent] {
        guard !simulation.isComplete else { return [] }
        return history.tick()
    }
    @discardableResult public mutating func assign(_ skill: ClassicSkill, to lemmingID: Int) -> ClassicDOSAssignmentResult {
        history.assign(skill,to: lemmingID)
    }
    @discardableResult public mutating func setReleaseRate(_ rate: Int) -> Bool {
        guard !simulation.isComplete else { return false }
        let before = simulation.releaseRate
        history.setReleaseRate(rate)
        return before != simulation.releaseRate
    }
    @discardableResult public mutating func rewind(toTick tick: Int) -> Bool {
        guard tick < simulation.tickCount, history.canRewind else { return false }
        return history.seek(toTick: tick)
    }
    public mutating func resumeFromCurrentTick() { history.resumeFromCurrentTick() }

    /// Restart creates a new local attempt, resets every constraint counter and
    /// level edit, and retains the exact daily rules. No new random deal or rule.
    public mutating func restart() throws {
        guard let fresh = event.entry.start(base: pristine) else { throw ClassicForumChallengeSessionError.wrongSource }
        attemptID = UUID(); history = ClassicDOSRewind(simulation: fresh)
    }

    public var checkpoint: ClassicForumChallengeCheckpoint {
        .init(leaderboardID:event.leaderboardID,utcDay:event.utcDay,attemptID:attemptID,mode:mode,
            tick:simulation.tickCount,events:history.appliedCommands.map { .init(tick:$0.tick,action:$0.action,afterTick:true) })
    }

    public static func restoring(_ saved: ClassicForumChallengeCheckpoint, calendar: ClassicForumChallengeCalendar,
                                 base: ClassicDOSSimulation) throws -> Self {
        let limit = ClassicDOSReplayPlayer.defaultTickLimit
        guard saved.schema == ClassicForumChallengeCheckpoint.currentSchema,
              (0...limit).contains(saved.tick), saved.events.count <= 100_000,
              saved.events.allSatisfy({ $0.afterTick == true && (0...saved.tick).contains($0.tick) })
        else { throw ClassicForumChallengeSessionError.malformedCheckpoint }
        var run = try Self(calendar:calendar,onUTC:saved.utcDay,base:base,mode:saved.mode)
        guard run.event.leaderboardID == saved.leaderboardID else { throw ClassicForumChallengeSessionError.wrongEvent }
        // Native command order must be nondecreasing. Checkpoint actions occur
        // after their tick; an ignored no-op, bonus, or nuke is invalid evidence.
        var commands = saved.events.makeIterator(), next = commands.next()
        for tick in 0...saved.tick {
            if tick > 0 {
                guard !run.simulation.isComplete else { throw ClassicForumChallengeSessionError.malformedCheckpoint }
                _ = run.tick()
            }
            while let command = next, command.tick == tick {
                guard !run.simulation.isComplete else { throw ClassicForumChallengeSessionError.malformedCheckpoint }
                switch command.action {
                case .assign(let id,let skill):
                    guard run.assign(skill,to:id) == .assigned else { throw ClassicForumChallengeSessionError.malformedCheckpoint }
                case .releaseRate(let rate):
                    guard rate >= run.simulation.configuration.initialReleaseRate, rate <= 99, run.setReleaseRate(rate)
                    else { throw ClassicForumChallengeSessionError.malformedCheckpoint }
                case .bonusSkill, .nuke: throw ClassicForumChallengeSessionError.malformedCheckpoint
                }
                next = commands.next()
            }
            if let command = next, command.tick < tick { throw ClassicForumChallengeSessionError.malformedCheckpoint }
        }
        guard next == nil, run.simulation.tickCount == saved.tick else {
            throw ClassicForumChallengeSessionError.malformedCheckpoint
        }
        run.attemptID = saved.attemptID
        return run
    }

    /// A live successful finish must independently replay to the same native
    /// state and score before the local ledger changes. A partially restored or
    /// tampered attempt can never become a public score through this path.
    @discardableResult public func finish(calendar: ClassicForumChallengeCalendar,
                                          ledger: inout ClassicForumChallengeLedger) throws -> ClassicForumChallengeRecordedAttempt {
        guard simulation.didWin, let usage = simulation.challengeUsage else { throw ClassicForumChallengeSessionError.incomplete }
        guard calendar.scheduledEvent(onUTC:event.utcDay) == event else { throw ClassicForumChallengeSessionError.wrongEvent }
        var staged = ledger
        let result = try staged.record(calendar:calendar,onUTC:event.utcDay,base:pristine,events:checkpoint.events,mode:mode)
        guard result.score.saved == simulation.savedCount, result.score.ticks == simulation.tickCount,
              result.score.totalSkills == usage.total,
              result.finalStateHash == ClassicDOSReplayRecorder.stateHash(of:simulation)
        else { throw ClassicForumChallengeSessionError.resultMismatch }
        ledger = staged
        return result
    }
}
