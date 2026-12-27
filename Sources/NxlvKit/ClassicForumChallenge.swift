import Foundation

/// Forum-inspired, opt-in constraints. These are separate from original level
/// identity and only accepted on a pristine Classic simulation. No challenge
/// result is eligible for normal campaign or global records.
public enum ClassicForumChallengeTerrainRule: String, Codable, Equatable, Sendable {
    /// A cell of original collision terrain may never be removed. Temporary
    /// constructed terrain is independent and may be removed again.
    case preserveOriginal
    /// Temporary construction is allowed, but no new solid cell may remain at the finish.
    case removeAdditionsAtEnd
}

public struct ClassicForumChallengeRules: Codable, Equatable, Sendable {
    public let allowedSkills: Set<ClassicSkill>?
    public let maxTotal: Int?
    public let maxTypes: Int?
    public let maxPerLemming: Int?
    public let caps: [ClassicSkill: Int]
    /// Explicit edited-stock variant, not a bonus or an implicit expansion.
    public let skillStockOverride: [ClassicSkill: Int]?
    public let direction: ClassicDOSDirection?
    public let fixedReleaseRate: Int?
    public let maxTicks: Int?
    public let minimumSaved: Int?
    public let noRewind: Bool
    // Optional for v1 catalogue and checkpoint compatibility. These fields are
    // independently enforceable, not inferred from a forum record or score.
    public let maxTargetLemmings: Int?
    public let maxTurnsPerLemming: Int?
    public let terrainRule: ClassicForumChallengeTerrainRule?
    public let maximumSafeFallDistance: Int?
    public let rescueRequirementOverride: Int?

    public init(allowedSkills: Set<ClassicSkill>? = nil, maxTotal: Int? = nil,
                maxTypes: Int? = nil, maxPerLemming: Int? = nil,
                caps: [ClassicSkill: Int] = [:], skillStockOverride: [ClassicSkill: Int]? = nil, direction: ClassicDOSDirection? = nil,
                fixedReleaseRate: Int? = nil, maxTicks: Int? = nil,
                minimumSaved: Int? = nil, noRewind: Bool = false,
                maxTargetLemmings: Int? = nil, maxTurnsPerLemming: Int? = nil,
                terrainRule: ClassicForumChallengeTerrainRule? = nil,
                maximumSafeFallDistance: Int? = nil, rescueRequirementOverride: Int? = nil) {
        self.allowedSkills = allowedSkills; self.maxTotal = maxTotal
        self.maxTypes = maxTypes; self.maxPerLemming = maxPerLemming
        self.caps = caps; self.skillStockOverride = skillStockOverride; self.direction = direction
        self.fixedReleaseRate = fixedReleaseRate; self.maxTicks = maxTicks
        self.minimumSaved = minimumSaved; self.noRewind = noRewind
        self.maxTargetLemmings = maxTargetLemmings; self.maxTurnsPerLemming = maxTurnsPerLemming
        self.terrainRule = terrainRule; self.maximumSafeFallDistance = maximumSafeFallDistance
        self.rescueRequirementOverride = rescueRequirementOverride
    }

    internal func validates(_ config: ClassicDOSConfiguration) -> Bool {
        (maxTotal.map { (0...100_000).contains($0) } ?? true)
        && (maxTypes.map { (0...ClassicSkill.allCases.count).contains($0) } ?? true)
        && (maxPerLemming.map { (0...100_000).contains($0) } ?? true)
        && caps.values.allSatisfy { (0...100_000).contains($0) }
        && (skillStockOverride?.values.allSatisfy { (0...100_000).contains($0) } ?? true)
        && (fixedReleaseRate.map { $0 >= config.initialReleaseRate && (0...99).contains($0) } ?? true)
        && (maxTicks.map { (1...ClassicDOSReplayPlayer.defaultTickLimit).contains($0) } ?? true)
        && (rescueRequirementOverride.map { (1...max(1,config.totalLemmings)).contains($0) && $0 <= config.totalLemmings } ?? true)
        && (minimumSaved.map { $0 >= (rescueRequirementOverride ?? config.requiredToSave) && $0 <= config.totalLemmings } ?? true)
        && (maxTargetLemmings.map { (0...max(0,config.totalLemmings)).contains($0) } ?? true)
        && (maxTurnsPerLemming.map { (0...100_000).contains($0) } ?? true)
        && (maximumSafeFallDistance.map { $0 > 0 && $0 <= config.mechanics.maximumSafeFallDistance } ?? true)
    }
}

public struct ClassicForumChallengeUsage: Codable, Equatable, Sendable {
    public private(set) var total = 0
    public private(set) var bySkill: [ClassicSkill: Int] = [:]
    public private(set) var byLemming: [Int: Int] = [:]
    public private(set) var turnsByLemming: [Int: Int]?
    public private(set) var violatedTurnLimit: Bool?
    internal init() {}

    internal func permits(_ skill: ClassicSkill, lemming: ClassicDOSLemming,
                          under rules: ClassicForumChallengeRules) -> Bool {
        guard rules.allowedSkills?.contains(skill) != false,
              rules.direction == nil || rules.direction == lemming.direction,
              total < (rules.maxTotal ?? Int.max),
              bySkill[skill, default: 0] < (rules.caps[skill] ?? Int.max),
              byLemming[lemming.id, default: 0] < (rules.maxPerLemming ?? Int.max),
              byLemming[lemming.id] != nil || byLemming.count < (rules.maxTargetLemmings ?? Int.max)
        else { return false }
        return bySkill[skill, default: 0] > 0 || bySkill.count < (rules.maxTypes ?? Int.max)
    }

    internal mutating func observeTurns(_ events: [ClassicDOSEvent], under rules: ClassicForumChallengeRules) {
        guard let limit = rules.maxTurnsPerLemming else { return }
        // Count every actual directionChanged event from native simulation,
        // including wall, trigger and blocker forces; never count selection.
        for event in events {
            if case .directionChanged(let id, _) = event {
                if turnsByLemming == nil { turnsByLemming = [:] }
                turnsByLemming?[id, default: 0] += 1
                if turnsByLemming?[id, default: 0] ?? 0 > limit { violatedTurnLimit = true }
            }
        }
    }

    internal mutating func record(_ skill: ClassicSkill, lemmingID: Int) {
        total += 1
        bySkill[skill, default: 0] += 1
        byLemming[lemmingID, default: 0] += 1
    }
}
