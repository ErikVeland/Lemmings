import Foundation

/// A distinct date, exact native L2 variant and metric. No ordinary tribe
/// progress, anonymous rescue counters, or Classic leaderboard namespace.
public struct Lemmings2ForumEvent: Equatable, Sendable {
    public let edition: String
    public let utcDay: Int
    public let entry: Lemmings2ForumChallengeEntry
    public var leaderboardID: String { "\(edition):\(utcDay):\(entry.id):ranking-v1" }
    public init(edition: String, utcDay: Int, entry: Lemmings2ForumChallengeEntry,
                source: Lemmings2ForumSource) throws {
        guard ClassicForumChallengeEntry.safeIdentifier(edition), (0...1_000_000).contains(utcDay),
              entry.accepts(source) else { throw Lemmings2ForumError.wrongEvent }
        self.edition = edition; self.utcDay = utcDay; self.entry = entry
    }
}

public struct Lemmings2ForumSubmission: Codable, Equatable, Sendable {
    public let version: Int
    public let eventID: String
    public let participantToken: String
    public let finalTick: Int
    public let events: [Lemmings2TimedEvent]

    public init(version: Int = 1, eventID: String, participantToken: String, finalTick: Int, events: [Lemmings2TimedEvent]) {
        self.version = version; self.eventID = eventID; self.participantToken = participantToken
        self.finalTick = finalTick; self.events = events
    }
}

public struct Lemmings2ForumVerifiedScore: Equatable, Sendable {
    public let eventID: String
    public let score: Lemmings2ForumScore
    public let participantToken: String
    public let proofDigest: String
    public let finalStateHash: String
    fileprivate init(eventID: String, score: Lemmings2ForumScore, participantToken: String, proofDigest: String, finalStateHash: String) {
        self.eventID = eventID; self.score = score; self.participantToken = participantToken
        self.proofDigest = proofDigest; self.finalStateHash = finalStateHash
    }
}

public enum Lemmings2ForumLeaderboardVerifier {
    /// An independent native verifier computes every score from the exact
    /// scheduled entry. The payload contains no self-reported score, wall
    /// clock, player name, account, country or hardware identifier.
    public static func verify(_ submission: Lemmings2ForumSubmission, event: Lemmings2ForumEvent,
                              source: Lemmings2ForumSource) throws -> Lemmings2ForumVerifiedScore {
        guard submission.version == 1, submission.eventID == event.leaderboardID,
              submission.participantToken == UUID(uuidString:submission.participantToken)?.uuidString.lowercased(),
              event.entry.accepts(source) else { throw Lemmings2ForumError.wrongEvent }
        let replay = try Lemmings2ForumSession.restoring(.init(eventID:event.leaderboardID,tick:submission.finalTick,events:submission.events),
             source:source,rules:event.entry.rules,eventID:event.leaderboardID)
        guard replay.didWin else { throw Lemmings2ForumError.incomplete }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let proof = try encoder.encode(replay.checkpoint)
        return .init(eventID:event.leaderboardID,score:replay.score,participantToken:submission.participantToken,
                     proofDigest:Lemmings2ForumSource.hash(proof),finalStateHash:replay.game.stateFingerprint)
    }
}

public struct Lemmings2ForumLocalAttempt: Codable, Equatable, Sendable {
    public let eventID: String
    public let score: Lemmings2ForumScore
    public let proofDigest: String
    public let finalStateHash: String
    public let checkpoint: Lemmings2ForumCheckpoint
}

public struct Lemmings2ForumLedger: Codable, Equatable, Sendable {
    private var attempts: [String:[Lemmings2ForumLocalAttempt]] = [:]
    private var eventTokens: [String:String] = [:]
    private var revocations: [String:[String]] = [:]
    public init() {}

    public func records(for event: Lemmings2ForumEvent) -> [Lemmings2ForumLocalAttempt] {
        (attempts[event.leaderboardID] ?? []).filter { $0.eventID == event.leaderboardID }
    }
    public func personalBest(for event: Lemmings2ForumEvent) -> Lemmings2ForumLocalAttempt? {
        records(for:event).min { $0.score.compare(to:$1.score,metric:event.entry.rules.metric) == .orderedAscending }
    }
    public mutating func setOptIn(_ enabled: Bool, event: Lemmings2ForumEvent) {
        if enabled {
            if eventTokens[event.leaderboardID] == nil { eventTokens[event.leaderboardID] = UUID().uuidString.lowercased() }
        } else if let token = eventTokens.removeValue(forKey:event.leaderboardID) {
            revocations[event.leaderboardID,default:[]].append(token)
        }
    }
    public func personalBest(eventID: String, metric: Lemmings2ForumRules.Metric) -> Lemmings2ForumLocalAttempt? {
        (attempts[eventID] ?? []).filter { $0.eventID == eventID }.min { $0.score.compare(to: $1.score, metric: metric) == .orderedAscending }
    }
    public func revocationTokens(for event: Lemmings2ForumEvent) -> [String] { revocations[event.leaderboardID] ?? [] }
    public mutating func acknowledgeRevocation(_ token: String, event: Lemmings2ForumEvent) {
        revocations[event.leaderboardID]?.removeAll { $0 == token }
        if revocations[event.leaderboardID]?.isEmpty == true { revocations.removeValue(forKey:event.leaderboardID) }
    }
    @discardableResult public mutating func record(_ run: Lemmings2ForumSession, event: Lemmings2ForumEvent) throws -> Lemmings2ForumLocalAttempt {
        guard run.eventID == event.leaderboardID, run.rules == event.entry.rules, event.entry.accepts(run.source),
              run.didWin else { throw Lemmings2ForumError.wrongEvent }
        let checked = try Lemmings2ForumLeaderboardVerifier.verify(.init(eventID:event.leaderboardID,
            participantToken:UUID().uuidString.lowercased(),finalTick:run.game.tick,events:run.events),event:event,source:run.source)
        guard checked.finalStateHash == run.game.stateFingerprint, checked.score == run.score else { throw Lemmings2ForumError.outcomeMismatch }
        if let previous = records(for:event).first(where:{$0.proofDigest == checked.proofDigest}) { return previous }
        let record = Lemmings2ForumLocalAttempt(eventID:event.leaderboardID,score:checked.score,
            proofDigest:checked.proofDigest,finalStateHash:checked.finalStateHash,checkpoint:run.checkpoint)
        attempts[event.leaderboardID,default:[]].append(record)
        return record
    }
    public func submission(event: Lemmings2ForumEvent, source: Lemmings2ForumSource) throws -> Lemmings2ForumSubmission? {
        guard revocationTokens(for:event).isEmpty, let token = eventTokens[event.leaderboardID],
              let best = personalBest(for:event) else { return nil }
        let request = Lemmings2ForumSubmission(eventID:event.leaderboardID,participantToken:token,
            finalTick:best.checkpoint.tick,events:best.checkpoint.events)
        let checked = try Lemmings2ForumLeaderboardVerifier.verify(request,event:event,source:source)
        guard checked.score == best.score, checked.proofDigest == best.proofDigest,
              checked.finalStateHash == best.finalStateHash else { throw Lemmings2ForumError.outcomeMismatch }
        return request
    }
}

public struct Lemmings2ForumStandings: Sendable {
    public struct Row: Equatable, Sendable {
        public let rank: Int
        public let alias: String
        public let score: Lemmings2ForumScore
    }
    public let event: Lemmings2ForumEvent
    private var best: [String:Lemmings2ForumVerifiedScore] = [:]
    public init(event: Lemmings2ForumEvent) { self.event = event }
    public mutating func accept(_ score: Lemmings2ForumVerifiedScore) throws {
        guard score.eventID == event.leaderboardID else { throw Lemmings2ForumError.wrongEvent }
        if let existing = best[score.participantToken],
           score.score.compare(to:existing.score,metric:event.entry.rules.metric) != .orderedAscending { return }
        best[score.participantToken] = score
    }
    public mutating func remove(participantToken: String) { best.removeValue(forKey:participantToken) }
    public var rows: [Row] {
        let sorted = best.values.sorted { a,b in
            let order = a.score.compare(to:b.score,metric:event.entry.rules.metric)
            return order == .orderedSame ? a.participantToken < b.participantToken : order == .orderedAscending
        }
        var previous: Lemmings2ForumScore?, rank = 0
        return sorted.enumerated().map { index,result in
            if previous?.compare(to:result.score,metric:event.entry.rules.metric) != .orderedSame { rank = index + 1 }
            previous = result.score
            let alias = String(Lemmings2ForumSource.hash(Data((event.leaderboardID + ":" + result.participantToken).utf8)).prefix(8))
            return .init(rank:rank,alias:alias,score:result.score)
        }
    }
}
