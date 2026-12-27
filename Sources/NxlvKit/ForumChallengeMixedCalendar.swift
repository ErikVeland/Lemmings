import Foundation

/// Common catalogue discriminator; every engine retains its own exact source,
/// rule, native replay verification and metric semantics. This candidate
/// calendar must not replace a live season until all engine frontends route it.
public enum ForumChallengeVariant: Codable, Equatable, Sendable {
  public enum Engine: String, Codable, CaseIterable, Sendable {
    case classic, lemmings2, neoLemmix, chronicles
  }
  case classic(ClassicForumChallengeEntry)
  case lemmings2(Lemmings2ForumChallengeEntry)
  case neoLemmix(NeoLemmixForumEntry)
  case chronicles(Lemmings3ForumEntry)

  public var engine: Engine {
    switch self {
    case .classic: .classic
    case .lemmings2: .lemmings2
    case .neoLemmix: .neoLemmix
    case .chronicles: .chronicles
    }
  }
  public var id: String {
    switch self {
    case .classic(let entry): entry.id
    case .lemmings2(let entry): entry.id
    case .neoLemmix(let entry): entry.id
    case .chronicles(let entry): entry.id
    }
  }
  public var family: String {
    switch self {
    case .classic(let entry): entry.engine == "classic-dos-original" ? entry.family : entry.engine + ":" + entry.family
    case .lemmings2(let entry): String(entry.rules.sourceTopic)
    case .neoLemmix(let entry): String(entry.rules.topic)
    case .chronicles(let entry): entry.rules.metric.rawValue
    }
  }
  public var forumSource: String? {
    switch self {
    case .classic(let entry): entry.source
    case .lemmings2(let entry): entry.source
    case .neoLemmix(let entry): entry.source
    case .chronicles: nil
    }
  }

  /// Structural validation only; actual local source and native replay are
  /// separately verified before a frontend starts or a service records.
  var isCatalogueCandidate: Bool {
    func hash(_ value: String) -> Bool {
      value.utf8.count == 64
        && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    switch self {
    case .classic(let e):
      return e.isValid && ClassicForumChallengeRanking.forFamily(e.family) != nil
    case .lemmings2(let e):
      return (0..<120).contains(e.index) && e.tribe == Lemmings2Campaign.tribeNames[e.index / 10]
        && e.number == e.index % 10 + 1 && e.rules.valid && !e.title.isEmpty
        && e.source == "https://www.lemmingsforums.net/index.php?topic=\(e.rules.sourceTopic).0"
        && hash(e.sourceFingerprint) && hash(e.levelFingerprint) && hash(e.finalStateHash)
        && e.rulesFingerprint == e.rules.fingerprint
        && (1...Lemmings2ForumSession.maximumTicks).contains(e.proven.ticks)
        && (1...e.rules.population).contains(e.proven.saved)
        && e.proven.value(for: e.rules.metric) <= e.rules.maximum
        && (e.rules.goal != .gold || e.proven.medal == .gold)
    case .neoLemmix(let e):
      return !e.pack.isEmpty && !e.relativePath.isEmpty && !e.relativePath.hasPrefix("/")
        && !e.relativePath.split(separator: "/").contains("..") && e.rules.valid && !e.title.isEmpty
        && hash(e.sourceRevision) && hash(e.sourceFingerprint) && hash(e.proofDigest)
        && e.rulesFingerprint == e.rules.fingerprint
        && e.source == "https://www.lemmingsforums.net/index.php?topic=\(e.rules.topic).0"
        && (1...NeoLemmixForumSession.hardTickLimit).contains(e.proven.ticks)
        && e.proven.saved >= (e.rules.minimumSaved ?? 1)
    case .chronicles(let e):
      return e.origin == "app-native-chronicles-adaptation" && (1...230).contains(e.number)
        && (1...30).contains((e.number - 1) % 100 + 1) && e.population == 20 && e.rules.valid
        && e.rulesFingerprint == e.rules.fingerprint && hash(e.sourceFingerprint)
        && hash(e.levelFingerprint) && hash(e.finalStateHash)
        && (1...Lemmings3ForumSession.tickLimit).contains(e.proven.ticks)
        && [
          e.proven.saved, e.proven.reserves, e.proven.survivors, e.proven.totalActions,
          e.proven.toolStarts, e.proven.distinctTypes,
        ].allSatisfy { (0...100_000).contains($0) }
        && e.proven.survivors == e.proven.saved + e.proven.reserves
        && e.proven.saved >= e.rules.minimumSaved
    }
  }

  /// Round robin first across rule families within each engine, then across
  /// engines. No long initial Classic-only run and no repeated candidate
  /// until every certified candidate in the season has appeared.
  public static func interleaved(_ entries: [Self]) -> [Self] {
    let engineQueues = Engine.allCases.map { engine -> [Self] in
      var familyOrder: [String] = []
      var groups: [String: [Self]] = [:]
      for entry in entries where entry.engine == engine {
        if groups[entry.family] == nil { familyOrder.append(entry.family) }
        groups[entry.family, default: []].append(entry)
      }
      let longest = groups.values.map(\.count).max() ?? 0
      return (0..<longest).flatMap { index in
        familyOrder.compactMap { key in
          guard let group = groups[key], group.indices.contains(index) else { return nil }
          return group[index]
        }
      }
    }
    let longest = engineQueues.map(\.count).max() ?? 0
    return (0..<longest).flatMap { index in
      engineQueues.compactMap { $0.indices.contains(index) ? $0[index] : nil }
    }
  }
}
public enum ForumMixedCalendarError: Error, Equatable, Sendable { case invalidManifest }

public struct ForumMixedEvent: Equatable, Sendable {
  public let edition: String
  public let utcDay: Int
  public let variant: ForumChallengeVariant
  /// Engine-native verifiers must produce this exact identifier from their
  /// source-bound event, not trust any ID supplied by a player.
  public var leaderboardID: String {
    if let calendar = classicCalendar(), let event = calendar.scheduledEvent(onUTC: utcDay) {
      return event.leaderboardID
    }
    return "\(edition):\(utcDay):\(variant.id):ranking-v1"
  }
  public func classicCalendar() -> ClassicForumChallengeCalendar? {
    guard case .classic(let entry) = variant else { return nil }
    return try? .init(edition: edition, firstUTCDay: utcDay, entries: [entry])
  }
}

public struct ForumMixedSeason: Codable, Equatable, Sendable {
  public let edition: String
  public let firstUTCDay: Int
  public let endExclusiveUTCDay: Int
  public let orderedEntries: [ForumChallengeVariant]
  public init(
    edition: String, firstUTCDay: Int, endExclusiveUTCDay: Int,
    orderedEntries: [ForumChallengeVariant]
  ) throws {
    guard ClassicForumChallengeEntry.safeIdentifier(edition), (0...1_000_000).contains(firstUTCDay),
      endExclusiveUTCDay > firstUTCDay, endExclusiveUTCDay <= 1_000_001,
      (1...1024).contains(orderedEntries.count),
      Set(orderedEntries.map(\.id)).count == orderedEntries.count,
      orderedEntries.allSatisfy(\.isCatalogueCandidate)
    else { throw ForumMixedCalendarError.invalidManifest }
    self.edition = edition
    self.firstUTCDay = firstUTCDay
    self.endExclusiveUTCDay = endExclusiveUTCDay
    self.orderedEntries = orderedEntries
  }
  public func event(onUTC day: Int) -> ForumMixedEvent? {
    guard day >= firstUTCDay, day < endExclusiveUTCDay, !orderedEntries.isEmpty else { return nil }
    return .init(
      edition: edition, utcDay: day,
      variant: orderedEntries[(day - firstUTCDay) % orderedEntries.count])
  }
}
public struct ForumMixedCalendar: Sendable {
  public let seasons: [ForumMixedSeason]
  public init(seasons: [ForumMixedSeason]) throws {
    guard !seasons.isEmpty, Set(seasons.map(\.edition)).count == seasons.count
    else { throw ForumMixedCalendarError.invalidManifest }
    for (index, season) in seasons.enumerated() {
      _ = try ForumMixedSeason(
        edition: season.edition, firstUTCDay: season.firstUTCDay,
        endExclusiveUTCDay: season.endExclusiveUTCDay, orderedEntries: season.orderedEntries)
      if index > 0 && seasons[index - 1].endExclusiveUTCDay != season.firstUTCDay {
        throw ForumMixedCalendarError.invalidManifest
      }
    }
    self.seasons = seasons
  }
  public func event(onUTC day: Int) -> ForumMixedEvent? {
    seasons.first { day >= $0.firstUTCDay && day < $0.endExclusiveUTCDay }?.event(onUTC: day)
  }
  /// Explicit release-owner cutover for an unpublished future day. Past
  /// event identifiers, rules and leaderboard namespaces remain unchanged.
  public func expanding(edition: String, fromUTCDay day: Int,
                        additions: [ForumChallengeVariant], cycles: Int = 4) throws -> Self {
    guard let last = seasons.last, day > last.firstUTCDay, day <= last.endExclusiveUTCDay,
          !additions.isEmpty, (1...4).contains(cycles) else {
      throw ForumMixedCalendarError.invalidManifest
    }
    let prior = try ForumMixedSeason(edition: last.edition, firstUTCDay: last.firstUTCDay,
      endExclusiveUTCDay: day, orderedEntries: last.orderedEntries)
    let combined = ForumChallengeVariant.interleaved(last.orderedEntries + additions)
    let next = try ForumMixedSeason(edition: edition, firstUTCDay: day,
      endExclusiveUTCDay: day + cycles * combined.count, orderedEntries: combined)
    return try .init(seasons: Array(seasons.dropLast()) + [prior, next])
  }

  public func appending(_ season: ForumMixedSeason) throws -> Self {
    try .init(seasons: seasons + [season])
  }
}
