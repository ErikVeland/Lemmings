import CryptoKit
import Foundation

/// A daily competition has one immutable event and a documented metric policy.
/// These are app-native competitions, not imported forum world-record tables.
public enum ClassicForumChallengeRanking: String, Codable, Equatable, Sendable {
    case rescueCount
    case leastSkills
    case leastDistinctSkills
    case leastRepeatedSkill
    case finishTicks
    case leastSkillsAtRescueTarget
    case leastCappedSkill
    case leastBalancedPair

    /// Stable for the initial challenge families and the certified extensions.
    /// Unknown families fail closed rather than silently getting the wrong metric.
    public static func forFamily(_ family: String) -> Self? {
        switch family {
        case "rescue-target", "save-all", "anthology-263-rescue": return .rescueCount
        case "one-minute", "save-all-one-minute", "one-minute-one-each", "speed", "anthology-263-timed": return .finishTicks
        case "skill-budget", "minimum-skills", "one-rescued", "skill-recipient-limit": return .leastSkills
        case "fewest-types", "single-type": return .leastDistinctSkills
        case "least-repeated", "one-each": return .leastRepeatedSkill
        case "required-skill": return .leastCappedSkill
        case "builders-bashers": return .leastBalancedPair
        case "min-skills-max-save", "no-builders", "no-bashers", "no-diggers",
             "builders-floaters", "edited-stock-eight", "one-per-lemming", "right-only", "left-only", "rate-99",
             "default-release", "fixed-release", "turn-limit", "undamaged", "damage-only", "fall-distance", "anthology-263-capped", "anthology-946-capped":
            return .leastSkillsAtRescueTarget
        default: return nil
        }
    }
}

public struct ClassicForumChallengeScore: Codable, Equatable, Sendable {
    public let saved: Int
    public let ticks: Int
    public let totalSkills: Int
    public let distinctSkills: Int
    public let maxRepeat: Int
    public let cappedSkillUses: Int?

    fileprivate init(witness: ClassicForumChallengeWitness, event: ClassicForumChallengeEvent) {
        saved = witness.saved; ticks = witness.ticks
        totalSkills = witness.usage.total; distinctSkills = witness.usage.bySkill.count
        maxRepeat = witness.usage.bySkill.values.max() ?? 0
        if event.ranking == .leastCappedSkill, let skill = event.entry.rules.caps.keys.first {
            cappedSkillUses = witness.usage.bySkill[skill,default:0]
        } else { cappedSkillUses = nil }
    }

    /// Lower key is better. Deterministic in-game ticks, not unverified device wall time.
    /// A tied key has the same rank; no personal or attempt-ID based tie-breaker.
    public func compare(to other: Self, ranking: ClassicForumChallengeRanking) -> ComparisonResult {
        func key(_ s: Self) -> [Int] {
            // Avoid negating anything decoded from a corrupt or untrusted record.
            // A lower integer rescue key corresponds to a greater valid rescue count.
            let rescue = Int.max - max(0, s.saved)
            switch ranking {
            case .rescueCount: return [rescue, s.totalSkills, s.ticks]
            case .leastSkills: return [s.totalSkills, rescue, s.ticks]
            case .leastDistinctSkills: return [s.distinctSkills, s.totalSkills, rescue, s.ticks]
            case .leastRepeatedSkill: return [s.maxRepeat, s.totalSkills, rescue, s.ticks]
            case .finishTicks: return [s.ticks, rescue, s.totalSkills]
            case .leastSkillsAtRescueTarget: return [s.totalSkills, rescue, s.ticks]
            case .leastCappedSkill: return [s.cappedSkillUses ?? Int.max, rescue, s.totalSkills, s.ticks]
            // With only builders/bashers and equal total, a lower maximum
            // repetition is the balanced pair requested by the forum author.
            case .leastBalancedPair: return [s.totalSkills, s.maxRepeat, rescue, s.ticks]
            }
        }
        let lhs = key(self), rhs = key(other)
        if lhs == rhs { return .orderedSame }
        return lhs.lexicographicallyPrecedes(rhs) ? .orderedAscending : .orderedDescending
    }
}

/// Identity is derived from the authoritative calendar, rather than trusting
/// dates or level/rule hashes submitted by a client. A leaderboard is distinct
/// for every occurrence, even if a later edition repeats the same rule/level.
public struct ClassicForumChallengeEvent: Equatable, Sendable {
    public let id: String
    public let utcDay: Int
    public let entry: ClassicForumChallengeEntry
    public let ranking: ClassicForumChallengeRanking
    public var leaderboardID: String { "\(id):ranking-v1:\(ranking.rawValue)" }

    fileprivate init(id: String, utcDay: Int, entry: ClassicForumChallengeEntry,
                     ranking: ClassicForumChallengeRanking) {
        self.id = id; self.utcDay = utcDay; self.entry = entry; self.ranking = ranking
    }
}

extension ClassicForumChallengeCalendar {
    public func scheduledEvent(onUTC day: Int) -> ClassicForumChallengeEvent? {
        guard (0...1_000_000).contains(day) else { return nil }
        let date = Date(timeIntervalSince1970: Double(day) * 86_400)
        guard let entry = challenge(on: date), let id = eventID(on: date),
              let ranking = ClassicForumChallengeRanking.forFamily(entry.family)
        else { return nil }
        if ranking == .leastCappedSkill && entry.rules.caps.count != 1 { return nil }
        if ranking == .leastBalancedPair && entry.rules.allowedSkills != Set([.builder,.basher]) { return nil }
        return .init(id: id, utcDay: day, entry: entry, ranking: ranking)
    }

    public func scheduledEvent(on date: Date) -> ClassicForumChallengeEvent? {
        guard let day = Self.utcDay(date) else { return nil }
        return scheduledEvent(onUTC: day)
    }
}

public enum ClassicForumChallengeLeaderboardError: Error, Equatable, Sendable {
    case unknownEvent, wrongSource, wrongEvent, practiceOnly, unverifiableAssistance, invalidToken
}

/// Local evidence is kept separate from ordinary saves/leaderboards. The mode
/// is not proof of a human/no-assist run. Replay-verifiable rules may rank via
/// replay, whereas a no-rewind/no-assist event must require a future audited
/// live attempt path; it cannot be promoted by a self-declared flag.
public enum ClassicForumChallengeAttemptMode: String, Codable, Equatable, Sendable {
    case replayVerified
    case practice
}

public struct ClassicForumChallengeRecordedAttempt: Codable, Equatable, Sendable {
    public let leaderboardID: String
    public let utcDay: Int
    public let mode: ClassicForumChallengeAttemptMode
    public let score: ClassicForumChallengeScore
    public let proofDigest: String
    public let finalStateHash: String
    /// Only the local challenge ledger contains the raw action evidence.
    public let events: [ClassicDOSReplayEvent]
}

/// Transport schema for a future independent verifier. The random participant
/// token is generated per leaderboard only after explicit opt-in. No account,
/// player name, country, device ID, IP, advertising ID or ordinary game records.
/// A server must rerun the evidence, not accept asserted scores or device clocks.
public struct ClassicForumChallengeSubmission: Codable, Equatable, Sendable {
    public static let currentSchema = 1
    public let schema: Int
    public let leaderboardID: String
    public let utcDay: Int
    public let participantToken: String
    public let proofEvents: [ClassicDOSReplayEvent]

    public init(schema: Int = Self.currentSchema, leaderboardID: String, utcDay: Int,
                participantToken: String, proofEvents: [ClassicDOSReplayEvent]) {
        self.schema = schema; self.leaderboardID = leaderboardID; self.utcDay = utcDay
        self.participantToken = participantToken; self.proofEvents = proofEvents
    }
}

/// Only fresh replay verification can produce this score. No public initializer
/// or Codable conformance, so decoding the transport cannot create trusted rows.
public struct ClassicForumChallengeVerifiedScore: Equatable, Sendable {
    public let leaderboardID: String
    public let participantToken: String
    public let score: ClassicForumChallengeScore
    public let proofDigest: String
    public let finalStateHash: String
}

public enum ClassicForumChallengeLeaderboardVerifier {
    static func prove(base: ClassicDOSSimulation, event: ClassicForumChallengeEvent,
                      events: [ClassicDOSReplayEvent]) throws -> (ClassicForumChallengeScore, String, String) {
        guard event.entry.start(base: base) != nil else { throw ClassicForumChallengeLeaderboardError.wrongSource }
        let witness = try ClassicForumChallengeVerifier.certify(base: base,
            expectedLevelFingerprint: event.entry.levelFingerprint, rules: event.entry.rules, events: events)
        // Normalize by tick and input phase, preserving order within a phase.
        // A differing cross-tick input listing cannot create a second proof identity.
        let normalized = events.enumerated().sorted { lhs, rhs in
            if lhs.element.tick != rhs.element.tick { return lhs.element.tick < rhs.element.tick }
            let a = lhs.element.afterTick == true, b = rhs.element.afterTick == true
            if a != b { return !a }
            return lhs.offset < rhs.offset
        }.map { ClassicDOSReplayEvent(tick: $0.element.tick, action: $0.element.action,
                                      afterTick: $0.element.afterTick == true ? true : nil) }
        // Historical recordings may repeat an already selected release rate.
        // Such legal idempotent controls cannot create a new ranked proof.
        var rate = event.entry.rules.fixedReleaseRate ?? base.configuration.initialReleaseRate
        let effective = normalized.filter { input in
            guard case .releaseRate(let value) = input.action else { return true }
            if value == rate { return false }
            rate = value
            return true
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        var bytes = Data(event.leaderboardID.utf8); bytes.append(0)
        bytes.append(try encoder.encode(effective))
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return (.init(witness: witness,event:event), digest, witness.finalStateHash)
    }

    public static func verify(_ submission: ClassicForumChallengeSubmission,
                              calendar: ClassicForumChallengeCalendar,
                              base: ClassicDOSSimulation) throws -> ClassicForumChallengeVerifiedScore {
        guard submission.schema == ClassicForumChallengeSubmission.currentSchema,
              let event = calendar.scheduledEvent(onUTC: submission.utcDay)
        else { throw ClassicForumChallengeLeaderboardError.unknownEvent }
        guard event.leaderboardID == submission.leaderboardID else { throw ClassicForumChallengeLeaderboardError.wrongEvent }
        guard !event.entry.rules.noRewind else { throw ClassicForumChallengeLeaderboardError.unverifiableAssistance }
        guard let uuid = UUID(uuidString: submission.participantToken),
              uuid.uuidString.lowercased() == submission.participantToken
        else { throw ClassicForumChallengeLeaderboardError.invalidToken }
        let (score, digest, stateHash) = try prove(base: base, event: event, events: submission.proofEvents)
        return .init(leaderboardID: event.leaderboardID, participantToken: submission.participantToken,
                     score: score, proofDigest: digest, finalStateHash: stateHash)
    }
}

/// Per-profile, local-only challenge archive. This code has no connection to
/// progression, shared rescue counts, ordinary standings or cloud transport.
public struct ClassicForumChallengeLedger: Codable, Equatable, Sendable {
    private var attempts: [String: [ClassicForumChallengeRecordedAttempt]] = [:]
    private var consentTokens: [String: String] = [:]
    // A public removal must survive app termination; a new opt-in cannot
    // submit until the outstanding event-token removal has been acknowledged.
    private var pendingRevocations: [String: [String]]? = nil
    public init() {}

    public func records(for event: ClassicForumChallengeEvent) -> [ClassicForumChallengeRecordedAttempt] {
        (attempts[event.leaderboardID] ?? []).filter { $0.leaderboardID == event.leaderboardID && $0.utcDay == event.utcDay }
    }

    public mutating func setOptIn(_ enabled: Bool, for event: ClassicForumChallengeEvent) {
        if enabled {
            if consentTokens[event.leaderboardID] == nil {
                consentTokens[event.leaderboardID] = UUID().uuidString.lowercased()
            }
        } else if let token = consentTokens.removeValue(forKey: event.leaderboardID) {
            if pendingRevocations == nil { pendingRevocations = [:] }
            pendingRevocations?[event.leaderboardID, default: []].append(token)
        }
    }
    public func revocationTokens(for event: ClassicForumChallengeEvent) -> [String] {
        pendingRevocations?[event.leaderboardID] ?? []
    }
    public mutating func acknowledgeRevocation(_ token: String, for event: ClassicForumChallengeEvent) {
        pendingRevocations?[event.leaderboardID]?.removeAll { $0 == token }
        if pendingRevocations?[event.leaderboardID]?.isEmpty == true { pendingRevocations?.removeValue(forKey:event.leaderboardID) }
        if pendingRevocations?.isEmpty == true { pendingRevocations = nil }
    }
    public func isOptedIn(for event: ClassicForumChallengeEvent) -> Bool { consentTokens[event.leaderboardID] != nil }

    @discardableResult
    public mutating func record(calendar: ClassicForumChallengeCalendar, onUTC day: Int,
                               base: ClassicDOSSimulation, events: [ClassicDOSReplayEvent],
                               mode: ClassicForumChallengeAttemptMode) throws -> ClassicForumChallengeRecordedAttempt {
        guard let event = calendar.scheduledEvent(onUTC: day) else { throw ClassicForumChallengeLeaderboardError.unknownEvent }
        if mode == .replayVerified && event.entry.rules.noRewind {
            throw ClassicForumChallengeLeaderboardError.unverifiableAssistance
        }
        let (score, digest, stateHash) = try ClassicForumChallengeLeaderboardVerifier.prove(base: base, event: event, events: events)
        // A retry/reimport of the same deterministic proof doesn't multiply records.
        if let existing = records(for: event).first(where: { $0.proofDigest == digest && $0.mode == mode }) { return existing }
        let record = ClassicForumChallengeRecordedAttempt(leaderboardID: event.leaderboardID, utcDay: day,
            mode: mode, score: score, proofDigest: digest, finalStateHash: stateHash, events: events)
        attempts[event.leaderboardID, default: []].append(record)
        return record
    }

    public func personalBest(for event: ClassicForumChallengeEvent) -> ClassicForumChallengeRecordedAttempt? {
        records(for: event).filter { $0.mode == .replayVerified }.min {
            $0.score.compare(to: $1.score, ranking: event.ranking) == .orderedAscending
        }
    }

    /// No submission is generated without an event-specific opt-in. Reverify
    /// even a decoded local archive against current authoritative source/rules.
    /// The actual networking and user-visible consent UI are separate gates.
    public func submission(calendar: ClassicForumChallengeCalendar, onUTC day: Int,
                           base: ClassicDOSSimulation) throws -> ClassicForumChallengeSubmission? {
        guard let event = calendar.scheduledEvent(onUTC: day) else { throw ClassicForumChallengeLeaderboardError.unknownEvent }
        guard revocationTokens(for: event).isEmpty, let token = consentTokens[event.leaderboardID],
              let best = personalBest(for: event) else { return nil }
        let request = ClassicForumChallengeSubmission(leaderboardID: event.leaderboardID, utcDay: day,
                                                       participantToken: token, proofEvents: best.events)
        let verified = try ClassicForumChallengeLeaderboardVerifier.verify(request, calendar: calendar, base: base)
        guard verified.score == best.score, verified.proofDigest == best.proofDigest,
              verified.finalStateHash == best.finalStateHash else {
            throw ClassicForumChallengeLeaderboardError.wrongEvent
        }
        return request
    }
}

/// In-memory per-event standings model for a verifier or local tests. Ingest only
/// the non-decodable, freshly verified result, retain one best score per random
/// event-scoped token, and publish competition ranks with proper ties.
public struct ClassicForumChallengeStandings: Sendable {
    public struct Row: Equatable, Sendable {
        public let rank: Int
        public let anonymousLabel: String
        public let score: ClassicForumChallengeScore
    }
    public let event: ClassicForumChallengeEvent
    private var best: [String: ClassicForumChallengeVerifiedScore] = [:]
    public init(event: ClassicForumChallengeEvent) { self.event = event }

    public mutating func accept(_ verified: ClassicForumChallengeVerifiedScore) throws {
        guard verified.leaderboardID == event.leaderboardID else { throw ClassicForumChallengeLeaderboardError.wrongEvent }
        if let prior = best[verified.participantToken],
           verified.score.compare(to: prior.score, ranking: event.ranking) != .orderedAscending { return }
        best[verified.participantToken] = verified
    }

    public mutating func remove(participantToken: String) { best.removeValue(forKey: participantToken) }

    public var rows: [Row] {
        // A deterministic order for tied rows is only presentation: equal scores
        // still share exactly the same competition rank.
        let ordered = best.values.sorted { a,b in
            let result = a.score.compare(to: b.score, ranking: event.ranking)
            if result != .orderedSame { return result == .orderedAscending }
            return a.participantToken < b.participantToken
        }
        var previous: ClassicForumChallengeScore?, rank = 0
        return ordered.enumerated().map { index, result in
            if previous?.compare(to: result.score, ranking: event.ranking) != .orderedSame { rank = index + 1 }
            previous = result.score
            let digest = SHA256.hash(data: Data((event.leaderboardID + ":" + result.participantToken).utf8))
            let label = digest.prefix(4).map { String(format: "%02X", $0) }.joined()
            return .init(rank: rank, anonymousLabel: "Player \(label)", score: result.score)
        }
    }
}
