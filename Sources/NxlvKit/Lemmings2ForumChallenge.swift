import CryptoKit
import Foundation

/// Exact independently playable L2 source, distinct from tribe carry-over saves.
public struct Lemmings2ForumSource: Sendable {
    public let level: Lemmings2Level
    public let style: Lemmings2Style
    public let masks: Lemmings2TerrainMasks
    public let index: Int
    public let fingerprint: String
    public var tribe: String { Lemmings2Campaign.tribeNames[index / 10] }
    public var number: Int { index % 10 + 1 }

    public init(root: URL, index: Int) throws {
        guard (0..<120).contains(index) else { throw Lemmings2ForumError.wrongSource }
        let levelBytes = try Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/LEVEL%03d.DAT", index)))
        level = try Lemmings2Level(data: levelBytes)
        guard level.style == index / 10 else { throw Lemmings2ForumError.wrongSource }
        let styleBytes = try Data(contentsOf: root.appendingPathComponent("STYLES/\(Lemmings2Campaign.styleNames[index / 10]).DAT"))
        style = try Lemmings2Style(data: styleBytes)
        let maskBytes = try Data(contentsOf: root.appendingPathComponent("MASKS.DAT"))
        let internBytes = try Data(contentsOf: root.appendingPathComponent("INTERN.DAT"))
        masks = try Lemmings2TerrainMasks(root: root)
        self.index = index
        let hashes = [levelBytes, styleBytes, maskBytes, internBytes].map(Self.hash)
        fingerprint = Self.hash(Data((["l2-forum-source-v1", String(index)] + hashes).joined(separator: "|").utf8))
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum Lemmings2ForumError: Error, Equatable, Sendable {
    case wrongSource, invalidRules, wrongEvent, invalidInput, incomplete, outcomeMismatch
}

/// L2 forum scoring is not L1 scoring. Gold is the original allowed-loss
/// medal, and saving additional lemmings or finishing earlier cannot break a
/// skill-count tie. Topic 1602 explicitly includes nuke/frame-step routes;
/// nuke is a native input but not a player skill assignment.
public struct Lemmings2ForumRules: Codable, Equatable, Sendable {
    public enum Goal: String, Codable, Sendable { case gold, atLeastOne }
    public enum Metric: String, Codable, Sendable { case totalSkills, distinctSkills, specifiedSkill }
    public let goal: Goal
    public let metric: Metric
    public let maximum: Int
    public let specifiedSkill: Int?
    public let allowsNuke: Bool
    public let population: Int
    public init(goal: Goal, metric: Metric, maximum: Int, specifiedSkill: Int? = nil, allowsNuke: Bool = true, population: Int = 60) {
        self.goal = goal; self.metric = metric; self.maximum = maximum; self.specifiedSkill = specifiedSkill
        self.allowsNuke = allowsNuke; self.population = population
    }
    public var fingerprint: String {
        Lemmings2ForumSource.hash(Data(["l2-forum-rules-v1", goal.rawValue, metric.rawValue, String(maximum),
            specifiedSkill.map(String.init) ?? "-", allowsNuke ? "1" : "0", String(population)].joined(separator: "|").utf8))
    }
    var valid: Bool {
        (0...100_000).contains(maximum) && (1...60).contains(population) &&
        (goal != .atLeastOne || metric == .totalSkills) &&
        (metric == .specifiedSkill ? specifiedSkill.flatMap(Lemmings2Runtime.Skill.init(rawValue:)).map { $0 != .unused } == true : specifiedSkill == nil)
    }
    public var sourceTopic: Int {
        if goal == .atLeastOne { return 1602 }
        switch metric {
        case .totalSkills: return 1223
        case .distinctSkills: return 1231
        case .specifiedSkill: return 1230
        }
    }
}

public struct Lemmings2ForumScore: Codable, Equatable, Sendable {
    public let saved: Int
    public let ticks: Int
    public let medal: Lemmings2Campaign.Medal
    public let totalSkills: Int
    public let distinctSkills: Int
    public let specifiedSkillUses: Int?
    public func value(for metric: Lemmings2ForumRules.Metric) -> Int {
        switch metric {
        case .totalSkills: totalSkills
        case .distinctSkills: distinctSkills
        case .specifiedSkill: specifiedSkillUses ?? Int.max
        }
    }
    public func compare(to other: Self, metric: Lemmings2ForumRules.Metric) -> ComparisonResult {
        let a = value(for: metric), b = other.value(for: metric)
        return a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending
    }
}

public struct Lemmings2ForumChallengeEntry: Codable, Equatable, Sendable {
    public let index: Int
    public let tribe: String
    public let number: Int
    public let title: String
    public let source: String
    public let sourceFingerprint: String
    public let levelFingerprint: String
    public let rules: Lemmings2ForumRules
    public let rulesFingerprint: String
    public let proven: Lemmings2ForumScore
    public let finalStateHash: String
    public var id: String { "l2-dos-native-v1:\(index):\(sourceFingerprint):\(rulesFingerprint)" }
    public func accepts(_ actual: Lemmings2ForumSource) -> Bool {
        rules.valid && actual.index == index && actual.tribe == tribe && actual.number == number &&
        actual.level.title == title && actual.level.fingerprint == levelFingerprint && actual.fingerprint == sourceFingerprint &&
        rules.fingerprint == rulesFingerprint && proven.value(for: rules.metric) <= rules.maximum &&
        proven.saved > 0 && proven.saved <= rules.population &&
        (1...Lemmings2ForumSession.maximumTicks).contains(proven.ticks) &&
        (0...100_000).contains(proven.totalSkills) && (0...proven.totalSkills).contains(proven.distinctSkills) &&
        proven.medal == Lemmings2Campaign.medal(saved: proven.saved, total: rules.population, allowedLosses: actual.level.allowedLossesForGold) &&
        (rules.goal != .gold || proven.medal == .gold) &&
        (rules.specifiedSkill.map { raw in actual.level.skills.contains { $0.identifier == raw && $0.count > 0 } } ?? true) &&
        finalStateHash.utf8.count == 64 && finalStateHash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } &&
        source == "https://www.lemmingsforums.net/index.php?topic=\(rules.sourceTopic).0"
    }
}

public struct Lemmings2ForumCheckpoint: Codable, Equatable, Sendable {
    public let eventID: String
    public let tick: Int
    public let events: [Lemmings2TimedEvent]
}

/// Input router for exact L2 original levels. The underlying runtime is
/// read-only to frontends; all native actions go through this gate. Skill
/// selection/aim/fan/machine/chain inputs are not counted as skill use.
public struct Lemmings2ForumSession: Sendable {
    public let source: Lemmings2ForumSource
    public let rules: Lemmings2ForumRules
    public let eventID: String
    public private(set) var game: Lemmings2Runtime
    public private(set) var events: [Lemmings2TimedEvent] = []
    public private(set) var usage: [Int: Int] = [:]
    public static let maximumTicks = 30_000

    public init(source: Lemmings2ForumSource, rules: Lemmings2ForumRules, eventID: String) throws {
        guard rules.valid, !eventID.isEmpty, eventID.utf8.count <= 4096 else { throw Lemmings2ForumError.invalidRules }
        self.source = source; self.rules = rules; self.eventID = eventID
        game = try Lemmings2Runtime(level: source.level, style: source.style, masks: source.masks, total: rules.population)
    }

    public init(source: Lemmings2ForumSource, entry: Lemmings2ForumChallengeEntry, utcDay: Int, edition: String) throws {
        guard entry.accepts(source), (0...1_000_000).contains(utcDay), !edition.isEmpty else { throw Lemmings2ForumError.wrongSource }
        try self.init(source: source, rules: entry.rules, eventID: "\(edition):\(utcDay):\(entry.id):ranking-v1")
    }

    public var score: Lemmings2ForumScore {
        .init(saved: game.saved, ticks: game.tick,
              medal: Lemmings2Campaign.medal(saved: game.saved, total: rules.population, allowedLosses: source.level.allowedLossesForGold),
              totalSkills: usage.values.reduce(0,+), distinctSkills: usage.count,
              specifiedSkillUses: rules.specifiedSkill.map { usage[$0, default: 0] })
    }
    public var didWin: Bool {
        game.isComplete && (rules.goal == .gold ? score.medal == .gold : game.saved > 0)
            && score.value(for: rules.metric) <= rules.maximum
    }
    public func permittedSkill(slot: Int, lemming: Int) -> Bool {
        guard game.configuration.skills.indices.contains(slot), game.canAssign(slot: slot, to: lemming) else { return false }
        let raw = game.configuration.skills[slot].rawValue
        switch rules.metric {
        case .totalSkills: return score.totalSkills < rules.maximum
        case .distinctSkills: return usage[raw] != nil || score.distinctSkills < rules.maximum
        case .specifiedSkill: return rules.specifiedSkill != raw || usage[raw,default:0] < rules.maximum
        }
    }
    private func inViewport(_ x: Int, _ y: Int) -> Bool {
        (source.level.minimumScreenX...(source.level.maximumScreenX + 319)).contains(x) &&
        (source.level.minimumScreenY...(source.level.maximumScreenY + 159)).contains(y)
    }
    @discardableResult public mutating func apply(_ event: Lemmings2RouteEvent) -> Bool {
        guard !game.isComplete, game.tick <= Self.maximumTicks, events.count < 100_000 else { return false }
        var skill: Int?, slot: Int?
        switch event {
        case let .assign(raw, lemming):
            let available = game.configuration.skills.firstIndex(where: { $0.rawValue == raw })
            guard let available, permittedSkill(slot: available, lemming: lemming) else { return false }
            skill = raw; slot = available
        case .bonusSkill: return false
        case .nuke: guard rules.allowsNuke else { return false }
        case let .aim(x,y,_), let .machine(x,y), let .chain(x,y):
            guard inViewport(x,y) else { return false }
        case let .fan(x,y,active):
            guard !active || inViewport(x,y) else { return false }
        case .releasePointer: break
        }
        // Confirm every actual supply decrement, including the early-return
        // hanging Shimmier branch. Rejected input never changes live state.
        var candidate = game
        guard Lemmings2EventCursor.perform(event,on:&candidate) else { return false }
        if let skill, let slot {
            guard candidate.supplies[slot] == game.supplies[slot] - 1 else { return false }
            usage[skill,default:0] += 1
        }
        game = candidate
        events.append(.init(tick:game.tick,event:event))
        return true
    }
    public mutating func step() { if game.tick < Self.maximumTicks { game.step() } }
    public mutating func drainSoundEvents() -> [Lemmings2SoundRequest] { game.drainSoundEvents() }
    public func permittedSupply(slot: Int) -> Int {
        guard game.configuration.skills.indices.contains(slot) else { return 0 }
        let supply = game.supplies[slot], raw = game.configuration.skills[slot].rawValue
        switch rules.metric {
        case .totalSkills: return min(supply, max(0, rules.maximum - score.totalSkills))
        case .distinctSkills: return usage[raw] != nil || score.distinctSkills < rules.maximum ? supply : 0
        case .specifiedSkill: return rules.specifiedSkill == raw ? min(supply, max(0, rules.maximum - usage[raw, default: 0])) : supply
        }
    }
    public var checkpoint: Lemmings2ForumCheckpoint { .init(eventID: eventID, tick: game.tick, events: events) }
    public static func restoring(_ checkpoint: Lemmings2ForumCheckpoint, source: Lemmings2ForumSource,
                                  rules: Lemmings2ForumRules, eventID: String) throws -> Self {
        guard checkpoint.eventID == eventID, (0...Self.maximumTicks).contains(checkpoint.tick),
              checkpoint.events.count <= 100_000,
              checkpoint.events.allSatisfy({ (0...checkpoint.tick).contains($0.tick) }),
              zip(checkpoint.events, checkpoint.events.dropFirst()).allSatisfy({$0.tick <= $1.tick})
        else { throw Lemmings2ForumError.invalidInput }
        var run = try Self(source:source,rules:rules,eventID:eventID)
        var index = 0
        while run.game.tick <= checkpoint.tick {
            while index < checkpoint.events.count, checkpoint.events[index].tick == run.game.tick {
                guard run.apply(checkpoint.events[index].event) else { throw Lemmings2ForumError.invalidInput }
                index += 1
            }
            if run.game.tick == checkpoint.tick { break }
            guard !run.game.isComplete else { throw Lemmings2ForumError.invalidInput }
            run.step()
        }
        guard index == checkpoint.events.count, run.game.tick == checkpoint.tick else { throw Lemmings2ForumError.invalidInput }
        return run
    }
    public func verifiedScore() throws -> Lemmings2ForumScore {
        guard didWin else { throw Lemmings2ForumError.incomplete }
        let replay = try Self.restoring(checkpoint, source:source,rules:rules,eventID:eventID)
        guard replay.didWin, replay.score == score, replay.game.stateFingerprint == game.stateFingerprint
        else { throw Lemmings2ForumError.outcomeMismatch }
        return replay.score
    }
    public static func certify(source: Lemmings2ForumSource, rules: Lemmings2ForumRules,
                               witness: Lemmings2ReplayWitness) throws -> Lemmings2ForumChallengeEntry {
        guard witness.levelSHA256 == source.level.fingerprint, witness.population == rules.population,
              witness.version == 1 || witness.version == 2 && witness.events != nil else { throw Lemmings2ForumError.wrongSource }
        let original = try witness.run(level: source.level, style: source.style, masks: source.masks)
        let native = try restoring(.init(eventID:"qualification",tick:witness.expectedTicks,events:witness.timedEvents()),
            source:source,rules:rules,eventID:"qualification")
        guard native.game.stateFingerprint == original.stateHash, native.score.saved == witness.expectedSaved,
              native.score.ticks == witness.expectedTicks else { throw Lemmings2ForumError.outcomeMismatch }
        guard native.didWin else { throw Lemmings2ForumError.incomplete }
        return .init(index:source.index,tribe:source.tribe,number:source.number,title:source.level.title,
                     source:"https://www.lemmingsforums.net/index.php?topic=\(rules.sourceTopic).0",
                     sourceFingerprint:source.fingerprint,levelFingerprint:source.level.fingerprint,
                     rules:rules,rulesFingerprint:rules.fingerprint,proven:native.score,finalStateHash:original.stateHash)
    }
}
