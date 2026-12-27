import CryptoKit
import Foundation

public enum Lemmings3ForumError: Error, Equatable, Sendable {
  case wrongSource, invalidRules, wrongEvent, invalidInput, incomplete, outcomeMismatch
}

/// Chronicles has no directly named challenge in the audited forum board.
/// These equivalents are explicitly app-native adaptations, not attributed
/// to the unrelated 3D Lemmings topic.
public struct Lemmings3ForumSource: Sendable {
  public let number: Int
  public let tribe: Lemmings3ClassicCampaign.Tribe
  public let level: Lemmings3Level
  public let pristine: Lemmings3Runtime
  public let levelFingerprint: String
  public let fingerprint: String
  public init(root: URL, number: Int, population: Int = 20) throws {
    guard (1...230).contains(number),
      let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: (number - 1) / 100 + 1),
      (tribe.firstLevel..<(tribe.firstLevel + 30)).contains(number), (1...1000).contains(population)
    else { throw Lemmings3ForumError.wrongSource }
    let levels = root.appendingPathComponent("LEVELS")
    let data = try Data(
      contentsOf: levels.appendingPathComponent(String(format: "LEVEL%03d.DAT", number)))
    let level = try Lemmings3Level(data: data)
    guard level.style == tribe.rawValue, level.lemmingStyle == tribe.spriteStyle else {
      throw Lemmings3ForumError.wrongSource
    }
    let perm = try Data(
      contentsOf: levels.appendingPathComponent(
        String(format: "PERM%03d.OBS", level.permanentObjectsReference)))
    let temp = try Data(
      contentsOf: levels.appendingPathComponent(
        String(format: "TEMP%03d.OBS", level.temporaryObjectsReference)))
    let directory = root.appendingPathComponent("STYLES")
    let style = try Lemmings3Style(directory: directory, number: tribe.rawValue)
    let files =
      try ["PERM", "TEMP"].flatMap { prefix in
        try ["OBJ", "FRL", "BLK"].map { suffix in
          try Data(
            contentsOf: directory.appendingPathComponent(
              String(format: "%@%03d.%@", prefix, tribe.rawValue, suffix)))
        }
      } + [
        Data(
          contentsOf: directory.appendingPathComponent(
            String(format: "DATA%03d.PAL", tribe.rawValue))),
        Data(
          contentsOf: root.appendingPathComponent(
            String(format: "GRAPHICS/TRIBE%03d.PAL", tribe.spriteStyle))),
      ]
    pristine = try Lemmings3Runtime(
      level: level, style: style, permanent: Lemmings3Objects(data: perm),
      temporary: Lemmings3Objects(data: temp), total: population)
    self.number = number
    self.tribe = tribe
    self.level = level
    levelFingerprint = Self.hash(data)
    fingerprint = Self.hash(
      Data(
        (["chronicles-native-v1", String(number), String(population)]
          + ([data, perm, temp] + files).map(Self.hash)).joined(separator: "|").utf8))
  }
  static func hash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
public struct Lemmings3ForumRules: Codable, Equatable, Sendable {
  public enum Metric: String, Codable, Sendable {
    case rescues, survivors, totalActions, toolStarts, distinctTypes
  }
  public let metric: Metric
  public let maxActions: Int?
  public let maxToolStarts: Int?
  public let maxTypes: Int?
  public let minimumSaved: Int
  public let minimumSurvivors: Int?
  public let allowsAbort: Bool
  public init(
    metric: Metric, maxActions: Int? = nil, maxToolStarts: Int? = nil, maxTypes: Int? = nil,
    minimumSaved: Int = 1, minimumSurvivors: Int? = nil, allowsAbort: Bool = false
  ) {
    self.metric = metric
    self.maxActions = maxActions
    self.maxToolStarts = maxToolStarts
    self.maxTypes = maxTypes
    self.minimumSaved = minimumSaved
    self.minimumSurvivors = minimumSurvivors
    self.allowsAbort = allowsAbort
  }
  var valid: Bool {
    minimumSaved > 0
      && [maxActions, maxToolStarts, maxTypes, minimumSaved, minimumSurvivors].compactMap { $0 }
        .allSatisfy { (0...100_000).contains($0) }
  }
  public var fingerprint: String {
    func f(_ n: Int?) -> String { n.map(String.init) ?? "-" }
    return Lemmings3ForumSource.hash(
      Data(
        [
          "chronicles-app-native-rules-v1", metric.rawValue, f(maxActions), f(maxToolStarts),
          f(maxTypes),
          String(minimumSaved), f(minimumSurvivors), allowsAbort ? "1" : "0",
        ].joined(separator: "|").utf8))
  }
}
public struct Lemmings3ForumScore: Codable, Equatable, Sendable {
  public let saved: Int
  public let reserves: Int
  public let lost: Int
  public let survivors: Int
  public let ticks: Int
  public let totalActions: Int
  public let toolStarts: Int
  public let distinctTypes: Int
  public func compare(to other: Self, metric: Lemmings3ForumRules.Metric) -> ComparisonResult {
    func value(_ s: Self) -> Int {
      switch metric {
      case .rescues: Int.max - max(0, s.saved)
      case .survivors: Int.max - max(0, s.survivors)
      case .totalActions: s.totalActions
      case .toolStarts: s.toolStarts
      case .distinctTypes: s.distinctTypes
      }
    }
    let a = value(self)
    let b = value(other)
    return a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending
  }
}
public struct Lemmings3ForumInput: Codable, Equatable, Sendable {
  public let tick: Int
  public let action: String
  public let lemming: Int?
  public let direction: String?
  public init(tick: Int, action: String, lemming: Int?, direction: String? = nil) {
    self.tick = tick
    self.action = action
    self.lemming = lemming
    self.direction = direction
  }
}
public struct Lemmings3ForumCheckpoint: Codable, Equatable, Sendable {
  public let eventID: String
  public let tick: Int
  public let inputs: [Lemmings3ForumInput]
  public init(eventID: String, tick: Int, inputs: [Lemmings3ForumInput]) {
    self.eventID = eventID
    self.tick = tick
    self.inputs = inputs
  }
}
public struct Lemmings3ForumEntry: Codable, Equatable, Sendable {
  public let origin: String
  public let number: Int
  public let population: Int
  public let sourceFingerprint: String
  public let levelFingerprint: String
  public let rules: Lemmings3ForumRules
  public let rulesFingerprint: String
  public let proven: Lemmings3ForumScore
  public let finalStateHash: String
  public var id: String {
    "chronicles-native-v1:\(number):\(sourceFingerprint):\(rulesFingerprint)"
  }
  public func accepts(_ actual: Lemmings3ForumSource) -> Bool {
    origin == "app-native-chronicles-adaptation" && rules.valid && number == actual.number
      && population == actual.pristine.configuration.total
      && sourceFingerprint == actual.fingerprint && levelFingerprint == actual.levelFingerprint
      && rulesFingerprint == rules.fingerprint
      && (1...Lemmings3ForumSession.tickLimit).contains(proven.ticks)
      && [
        proven.saved, proven.reserves, proven.lost, proven.survivors, proven.totalActions,
        proven.toolStarts, proven.distinctTypes,
      ].allSatisfy { (0...100_000).contains($0) } && proven.saved >= rules.minimumSaved
      && proven.survivors == proven.saved + proven.reserves
      && proven.survivors >= (rules.minimumSurvivors ?? 0)
      && proven.totalActions <= (rules.maxActions ?? Int.max)
      && proven.toolStarts <= (rules.maxToolStarts ?? Int.max)
      && proven.distinctTypes <= (rules.maxTypes ?? Int.max) && finalStateHash.utf8.count == 64
      && finalStateHash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
  }
}
public struct Lemmings3ForumWitness: Codable, Sendable {
  public struct Outcome: Codable, Equatable, Sendable {
    public let ticks: Int
    public let saved: Int
    public let lost: Int
    public let reserves: Int
    public let stateHash: String
  }
  public let version: Int
  public let level: Int
  public let levelSHA256: String
  public let population: Int
  public let initialStateHash: String
  public let inputs: [Lemmings3ForumInput]
  public let expected: Outcome
}
/// The toolbar's accepted Walker/Blocker/Jumper/Drop and directed tool-use
/// starts are separate from passive pickup, tool charges or terrain cycles.
public struct Lemmings3ForumSession: Sendable {
  public let source: Lemmings3ForumSource
  public let rules: Lemmings3ForumRules
  public let eventID: String
  public private(set) var game: Lemmings3Runtime
  public private(set) var inputs: [Lemmings3ForumInput] = []
  public private(set) var usedTypes: [String: Int] = [:]
  public private(set) var toolStarts = 0
  public static let tickLimit = 30_000
  public init(source: Lemmings3ForumSource, rules: Lemmings3ForumRules, eventID: String) throws {
    guard rules.valid, !eventID.isEmpty, eventID.utf8.count <= 4096 else {
      throw Lemmings3ForumError.invalidRules
    }
    self.source = source
    self.rules = rules
    self.eventID = eventID
    game = source.pristine
  }
  public var score: Lemmings3ForumScore {
    .init(
      saved: game.saved, reserves: game.reserve, lost: game.lost, survivors: game.survivors,
      ticks: game.tick, totalActions: usedTypes.values.reduce(0, +), toolStarts: toolStarts,
      distinctTypes: usedTypes.count)
  }
  public var didWin: Bool {
    game.isComplete && game.saved >= rules.minimumSaved
      && game.survivors >= (rules.minimumSurvivors ?? 0)
  }
  @discardableResult public mutating func apply(_ input: Lemmings3ForumInput) -> Bool {
    guard !game.isComplete, input.tick == game.tick, game.tick < Self.tickLimit,
      inputs.count < 100_000
    else { return false }
    if input.action == "abort" {
      guard rules.allowsAbort, input.lemming == nil, input.direction == nil else { return false }
      game.abort()
      inputs.append(input)
      return true
    }
    guard let id = input.lemming else { return false }
    let type: String
    var candidate = game
    if input.action == "use" {
      guard let actor = game.lemmings.first(where: { $0.id == id && $0.active }),
        let tool = actor.tool,
        let direction = input.direction.flatMap(Lemmings3Runtime.Direction.init(rawValue:)),
        toolStarts < (rules.maxToolStarts ?? Int.max)
      else { return false }
      type = "tool:\(tool.rawValue)"
      guard permitted(type), candidate.useTool(to: id, direction: direction) else { return false }
      toolStarts += 1
    } else {
      guard input.direction == nil, let action = Lemmings3Runtime.Action(rawValue: input.action),
        action != .use
      else { return false }
      type = "action:\(action.rawValue)"
      guard permitted(type), candidate.assign(action, to: id) else { return false }
    }
    game = candidate
    usedTypes[type, default: 0] += 1
    inputs.append(input)
    return true
  }
  public func permittedAction(_ action: Lemmings3Runtime.Action, to id: Int, direction: Lemmings3Runtime.Direction? = nil) -> Bool {
    guard !game.isComplete, let actor = game.lemmings.first(where: { $0.id == id && $0.active }) else { return false }
    if action == .use {
      guard let tool = actor.tool, toolStarts < (rules.maxToolStarts ?? Int.max),
            permitted("tool:\(tool.rawValue)") else { return false }
      return direction.map { game.canUseTool(actor, direction: $0) } ?? Lemmings3Runtime.Direction.allCases.contains { game.canUseTool(actor, direction: $0) }
    }
    return permitted("action:\(action.rawValue)") && game.canAssign(action, to: actor)
  }
  public func actionBudget(_ action: Lemmings3Runtime.Action) -> Int? {
    let maxActions = rules.maxActions.map { max(0, $0 - score.totalActions) }
    if action == .use {
      let maxTools = rules.maxToolStarts.map { max(0, $0 - toolStarts) }
      if let maxActions, let maxTools { return min(maxActions, maxTools) }
      return maxActions ?? maxTools
    }
    if usedTypes["action:\(action.rawValue)"] == nil && usedTypes.count >= (rules.maxTypes ?? Int.max) { return 0 }
    return maxActions
  }
  private func permitted(_ type: String) -> Bool {
    score.totalActions < (rules.maxActions ?? Int.max)
      && (usedTypes[type] != nil || usedTypes.count < (rules.maxTypes ?? Int.max))
  }
  public mutating func step() { if !game.isComplete && game.tick < Self.tickLimit { game.step() } }
  public var checkpoint: Lemmings3ForumCheckpoint {
    .init(eventID: eventID, tick: game.tick, inputs: inputs)
  }
  public static func restoring(
    _ checkpoint: Lemmings3ForumCheckpoint, source: Lemmings3ForumSource,
    rules: Lemmings3ForumRules, eventID: String
  ) throws -> Self {
    guard checkpoint.eventID == eventID, (0...Self.tickLimit).contains(checkpoint.tick),
      checkpoint.inputs.count <= 100_000,
      checkpoint.inputs.allSatisfy({ (0...checkpoint.tick).contains($0.tick) }),
      zip(checkpoint.inputs, checkpoint.inputs.dropFirst()).allSatisfy({ $0.tick <= $1.tick })
    else { throw Lemmings3ForumError.invalidInput }
    var run = try Self(source: source, rules: rules, eventID: eventID)
    var next = 0
    while run.game.tick <= checkpoint.tick {
      while next < checkpoint.inputs.count, checkpoint.inputs[next].tick == run.game.tick {
        guard run.apply(checkpoint.inputs[next]) else { throw Lemmings3ForumError.invalidInput }
        next += 1
      }
      if run.game.tick == checkpoint.tick { break }
      guard !run.game.isComplete else { throw Lemmings3ForumError.incomplete }
      run.step()
    }
    guard next == checkpoint.inputs.count else { throw Lemmings3ForumError.invalidInput }
    return run
  }
  public static func certify(
    source: Lemmings3ForumSource, rules: Lemmings3ForumRules, witness: Lemmings3ForumWitness
  ) throws -> Lemmings3ForumEntry {
    guard witness.version == 1, witness.level == source.number,
      witness.population == source.pristine.configuration.total,
      witness.levelSHA256 == source.levelFingerprint,
      witness.initialStateHash == Lemmings3ForumState.stateHash(source.pristine)
    else { throw Lemmings3ForumError.wrongSource }
    let run = try restoring(
      .init(
        eventID: "chronicles-qualification", tick: witness.expected.ticks, inputs: witness.inputs),
      source: source, rules: rules, eventID: "chronicles-qualification")
    let hash = Lemmings3ForumState.stateHash(run.game)
    guard run.didWin, run.game.saved == witness.expected.saved,
      run.game.lost == witness.expected.lost,
      run.game.reserve == witness.expected.reserves, hash == witness.expected.stateHash
    else { throw Lemmings3ForumError.outcomeMismatch }
    return .init(
      origin: "app-native-chronicles-adaptation", number: source.number,
      population: witness.population,
      sourceFingerprint: source.fingerprint, levelFingerprint: source.levelFingerprint,
      rules: rules, rulesFingerprint: rules.fingerprint, proven: run.score, finalStateHash: hash)
  }
}
