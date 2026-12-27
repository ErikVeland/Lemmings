import CryptoKit
import Foundation

public enum ClassicForumChallengeVerificationError: Error, Equatable, Sendable {
    case wrongLevel, invalidRules, invalidInput, rejectedInput, incomplete
}

/// Evidence of solvability under the exact native game rules, not evidence of
/// human execution without pausing/rewinding. Ranked attempts require separate
/// live input audits and immutable schedule identity.
public struct ClassicForumChallengeWitness: Codable, Equatable, Sendable {
    public let ticks: Int
    public let saved: Int
    public let required: Int
    public let usage: ClassicForumChallengeUsage
    public let levelFingerprint: String
    public let rulesFingerprint: String
    public let finalStateHash: String
}

extension ClassicForumChallengeRules {
    /// Fixed order; never hash Set/Dictionary JSON iteration order.
    public var fingerprint: String {
        func value(_ number: Int?) -> String { number.map { String($0) } ?? "-" }
        var fields: [String] = ["classic-forum-rules-v1"]
        fields.append(value(maxTotal)); fields.append(value(maxTypes)); fields.append(value(maxPerLemming))
        fields.append(value(direction?.rawValue)); fields.append(value(fixedReleaseRate))
        fields.append(value(maxTicks)); fields.append(value(minimumSaved)); fields.append(noRewind ? "1" : "0")
        for skill in ClassicSkill.allCases {
            fields.append(allowedSkills.map { $0.contains(skill) ? "1" : "0" } ?? "-")
            fields.append(value(caps[skill]))
            fields.append(skillStockOverride.map { String($0[skill] ?? 0) } ?? "-")
        }
        // Keep existing v1 entries byte-identical: extension markers enter the
        // digest only when an extended rule is actually selected.
        if maxTargetLemmings != nil || maxTurnsPerLemming != nil || terrainRule != nil
            || maximumSafeFallDistance != nil || rescueRequirementOverride != nil {
            fields += ["extensions-v2", value(maxTargetLemmings), value(maxTurnsPerLemming),
                       terrainRule?.rawValue ?? "-", value(maximumSafeFallDistance), value(rescueRequirementOverride)]
        }
        return SHA256.hash(data:Data(fields.joined(separator:"|").utf8)).map { String(format:"%02x",$0) }.joined()
    }
}

public enum ClassicForumChallengeVerifier {
    /// Re-simulate every command, reject unconsumed/late/unsupported inputs, and
    /// complete the real level. Legal idempotent rate controls are retained for
    /// compatibility with historical replay logs that repeated a held control.
    /// No accepting unverifiable legacy outcome stats.
    public static func certify(base: ClassicDOSSimulation, expectedLevelFingerprint: String,
                               rules: ClassicForumChallengeRules,
                               events: [ClassicDOSReplayEvent]) throws -> ClassicForumChallengeWitness {
        guard base.levelSourceFingerprint == expectedLevelFingerprint else {
            throw ClassicForumChallengeVerificationError.wrongLevel
        }
        guard var game = base.startingWithChallenge(rules) else {
            throw ClassicForumChallengeVerificationError.invalidRules
        }
        let limit = ClassicDOSReplayPlayer.defaultTickLimit
        guard events.count <= 100_000,
              events.allSatisfy({ (0...limit).contains($0.tick) })
        else { throw ClassicForumChallengeVerificationError.invalidInput }
        var before: [Int:[ClassicDOSReplayAction]] = [:]
        var after: [Int:[ClassicDOSReplayAction]] = [:]
        for event in events {
            if event.afterTick == true { after[event.tick, default: []].append(event.action) }
            else {
                guard event.tick > 0 else { throw ClassicForumChallengeVerificationError.invalidInput }
                before[event.tick, default: []].append(event.action)
            }
        }
        var consumed = 0
        func apply(_ action: ClassicDOSReplayAction, immediate: Bool, tick: Int,
                   game: inout ClassicDOSSimulation) throws {
            switch action {
            case .assign(let id, let skill):
                if immediate {
                    guard game.assign(skill,to:id) == .assigned else { throw ClassicForumChallengeVerificationError.rejectedInput }
                } else {
                    guard game.schedule(.init(tick:tick,lemmingID:id,skill:skill)) else { throw ClassicForumChallengeVerificationError.rejectedInput }
                }
            case .releaseRate(let rate):
                guard rate >= game.configuration.initialReleaseRate, rate <= 99,
                      rules.fixedReleaseRate == nil || rules.fixedReleaseRate == rate
                else { throw ClassicForumChallengeVerificationError.rejectedInput }
                game.setReleaseRate(rate)
            case .bonusSkill, .nuke: throw ClassicForumChallengeVerificationError.rejectedInput
            }
            consumed += 1
        }
        for action in after[0] ?? [] { try apply(action,immediate:true,tick:0,game:&game) }
        while !game.isComplete {
            guard game.tickCount < limit else { throw ClassicForumChallengeVerificationError.incomplete }
            let next = game.tickCount + 1
            for action in before[next] ?? [] { try apply(action,immediate:false,tick:next,game:&game) }
            let result = game.tick()
            guard !result.contains(where: { if case .skillAssignmentRejected = $0 { return true }; return false })
            else { throw ClassicForumChallengeVerificationError.rejectedInput }
            for action in after[game.tickCount] ?? [] {
                guard !game.isComplete else { throw ClassicForumChallengeVerificationError.rejectedInput }
                try apply(action,immediate:true,tick:game.tickCount,game:&game)
            }
        }
        guard consumed == events.count, game.pendingSkillCommands.isEmpty else {
            throw ClassicForumChallengeVerificationError.rejectedInput
        }
        guard game.didWin, let usage = game.challengeUsage else { throw ClassicForumChallengeVerificationError.incomplete }
        return .init(ticks:game.tickCount,saved:game.savedCount,required:game.effectiveRequiredToSave,
                     usage:usage,levelFingerprint:expectedLevelFingerprint,rulesFingerprint:rules.fingerprint,
                     finalStateHash:ClassicDOSReplayRecorder.stateHash(of:game))
    }
}
