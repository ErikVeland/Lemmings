import Foundation

/// App-native Chronicles competition. Never attributed to the forum's 3D
/// Lemmings topic; its daily history/ranking is distinct from tribe saves.
public struct Lemmings3ForumEvent: Equatable, Sendable {
  public let edition: String
  public let utcDay: Int
  public let entry: Lemmings3ForumEntry
  public var leaderboardID: String { "\(edition):\(utcDay):\(entry.id):ranking-v1" }
  public init(
    edition: String, utcDay: Int, entry: Lemmings3ForumEntry, source: Lemmings3ForumSource
  ) throws {
    guard ClassicForumChallengeEntry.safeIdentifier(edition), (0...1_000_000).contains(utcDay),
      entry.accepts(source)
    else { throw Lemmings3ForumError.wrongEvent }
    self.edition = edition
    self.utcDay = utcDay
    self.entry = entry
  }
}
public struct Lemmings3ForumSubmission: Codable, Equatable, Sendable {
  public let version: Int
  public let eventID: String
  public let participantToken: String
  public let finalTick: Int
  public let inputs: [Lemmings3ForumInput]
  public init(
    version: Int = 1, eventID: String, participantToken: String, finalTick: Int,
    inputs: [Lemmings3ForumInput]
  ) {
    self.version = version
    self.eventID = eventID
    self.participantToken = participantToken
    self.finalTick = finalTick
    self.inputs = inputs
  }
}
public struct Lemmings3ForumVerifiedScore: Equatable, Sendable {
  public let eventID: String
  public let participantToken: String
  public let score: Lemmings3ForumScore
  public let proofDigest: String
  public let finalStateHash: String
  fileprivate init(
    eventID: String, participantToken: String, score: Lemmings3ForumScore, proofDigest: String,
    finalStateHash: String
  ) {
    self.eventID = eventID
    self.participantToken = participantToken
    self.score = score
    self.proofDigest = proofDigest
    self.finalStateHash = finalStateHash
  }
}
public enum Lemmings3ForumLeaderboardVerifier {
  public static func verify(
    _ request: Lemmings3ForumSubmission, event: Lemmings3ForumEvent, source: Lemmings3ForumSource
  ) throws -> Lemmings3ForumVerifiedScore {
    guard request.version == 1, request.eventID == event.leaderboardID,
      request.participantToken
        == UUID(uuidString: request.participantToken)?.uuidString.lowercased(),
      event.entry.accepts(source)
    else { throw Lemmings3ForumError.wrongEvent }
    let run = try Lemmings3ForumSession.restoring(
      .init(eventID: event.leaderboardID, tick: request.finalTick, inputs: request.inputs),
      source: source, rules: event.entry.rules, eventID: event.leaderboardID)
    guard run.didWin else { throw Lemmings3ForumError.incomplete }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return .init(
      eventID: event.leaderboardID, participantToken: request.participantToken, score: run.score,
      proofDigest: Lemmings3ForumSource.hash(try encoder.encode(run.checkpoint)),
      finalStateHash: Lemmings3ForumState.stateHash(run.game))
  }
}
public struct Lemmings3ForumLocalAttempt: Codable, Equatable, Sendable {
  public let eventID: String
  public let score: Lemmings3ForumScore
  public let proofDigest: String
  public let finalStateHash: String
  public let checkpoint: Lemmings3ForumCheckpoint
}
public struct Lemmings3ForumLedger: Codable, Equatable, Sendable {
  private var attempts: [String: [Lemmings3ForumLocalAttempt]] = [:]
  private var tokens: [String: String] = [:]
  private var revocations: [String: [String]] = [:]
  public init() {}
  public func records(for event: Lemmings3ForumEvent) -> [Lemmings3ForumLocalAttempt] {
    (attempts[event.leaderboardID] ?? []).filter { $0.eventID == event.leaderboardID }
  }
  public func personalBest(for event: Lemmings3ForumEvent) -> Lemmings3ForumLocalAttempt? {
    records(for: event).min {
      $0.score.compare(to: $1.score, metric: event.entry.rules.metric) == .orderedAscending
    }
  }
  public mutating func setOptIn(_ enabled: Bool, event: Lemmings3ForumEvent) {
    if enabled {
      if tokens[event.leaderboardID] == nil {
        tokens[event.leaderboardID] = UUID().uuidString.lowercased()
      }
    } else if let token = tokens.removeValue(forKey: event.leaderboardID) {
      revocations[event.leaderboardID, default: []].append(token)
    }
  }
  public func personalBest(eventID: String, metric: Lemmings3ForumRules.Metric) -> Lemmings3ForumLocalAttempt? {
      (attempts[eventID] ?? []).filter { $0.eventID == eventID }.min { $0.score.compare(to: $1.score, metric: metric) == .orderedAscending }
  }
  public func revocationTokens(for event: Lemmings3ForumEvent) -> [String] {
    revocations[event.leaderboardID] ?? []
  }
  public mutating func acknowledgeRevocation(_ token: String, event: Lemmings3ForumEvent) {
    revocations[event.leaderboardID]?.removeAll { $0 == token }
    if revocations[event.leaderboardID]?.isEmpty == true {
      revocations.removeValue(forKey: event.leaderboardID)
    }
  }
  @discardableResult public mutating func record(
    _ run: Lemmings3ForumSession, event: Lemmings3ForumEvent
  ) throws -> Lemmings3ForumLocalAttempt {
    guard run.eventID == event.leaderboardID, run.rules == event.entry.rules,
      event.entry.accepts(run.source), run.didWin
    else { throw Lemmings3ForumError.wrongEvent }
    let verified = try Lemmings3ForumLeaderboardVerifier.verify(
      .init(
        eventID: event.leaderboardID,
        participantToken: UUID().uuidString.lowercased(), finalTick: run.game.tick,
        inputs: run.inputs), event: event, source: run.source)
    guard verified.score == run.score,
      verified.finalStateHash == Lemmings3ForumState.stateHash(run.game)
    else { throw Lemmings3ForumError.outcomeMismatch }
    if let existing = records(for: event).first(where: { $0.proofDigest == verified.proofDigest }) {
      return existing
    }
    let record = Lemmings3ForumLocalAttempt(
      eventID: event.leaderboardID, score: verified.score, proofDigest: verified.proofDigest,
      finalStateHash: verified.finalStateHash, checkpoint: run.checkpoint)
    attempts[event.leaderboardID, default: []].append(record)
    return record
  }
  public func submission(event: Lemmings3ForumEvent, source: Lemmings3ForumSource) throws
    -> Lemmings3ForumSubmission?
  {
    guard revocationTokens(for: event).isEmpty, let token = tokens[event.leaderboardID],
      let best = personalBest(for: event)
    else { return nil }
    let request = Lemmings3ForumSubmission(
      eventID: event.leaderboardID, participantToken: token, finalTick: best.checkpoint.tick,
      inputs: best.checkpoint.inputs)
    let verified = try Lemmings3ForumLeaderboardVerifier.verify(
      request, event: event, source: source)
    guard verified.score == best.score, verified.proofDigest == best.proofDigest,
      verified.finalStateHash == best.finalStateHash
    else { throw Lemmings3ForumError.outcomeMismatch }
    return request
  }
}
public struct Lemmings3ForumStandings: Sendable {
  public struct Row: Equatable, Sendable {
    public let rank: Int
    public let alias: String
    public let score: Lemmings3ForumScore
  }
  public let event: Lemmings3ForumEvent
  private var best: [String: Lemmings3ForumVerifiedScore] = [:]
  public init(event: Lemmings3ForumEvent) { self.event = event }
  public mutating func accept(_ score: Lemmings3ForumVerifiedScore) throws {
    guard score.eventID == event.leaderboardID else { throw Lemmings3ForumError.wrongEvent }
    if let old = best[score.participantToken],
      score.score.compare(to: old.score, metric: event.entry.rules.metric) != .orderedAscending
    {
      return
    }
    best[score.participantToken] = score
  }
  public mutating func remove(participantToken: String) {
    best.removeValue(forKey: participantToken)
  }
  public var rows: [Row] {
    let sorted = best.values.sorted { a, b in
      let order = a.score.compare(to: b.score, metric: event.entry.rules.metric)
      return order == .orderedSame
        ? a.participantToken < b.participantToken : order == .orderedAscending
    }
    var previous: Lemmings3ForumScore?
    var rank = 0
    return sorted.enumerated().map { index, result in
      if previous?.compare(to: result.score, metric: event.entry.rules.metric) != .orderedSame {
        rank = index + 1
      }
      previous = result.score
      return .init(
        rank: rank,
        alias: String(
          Lemmings3ForumSource.hash(
            Data((event.leaderboardID + ":" + result.participantToken).utf8)
          ).prefix(8)), score: result.score)
    }
  }
}
