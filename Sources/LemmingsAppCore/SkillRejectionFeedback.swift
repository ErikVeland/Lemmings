import NxlvKit

/**
 * Converts rejected skill assignments into messages for the shared game interface.
 */
public enum SkillRejectionFeedback {
    public enum MiningState: Sendable {
        case mining, falling
    }

    public static func classicOrNeoLemmix(_ reason: String, skill: String, miningState: MiningState? = nil, action: String? = nil) -> String {
        if let outcome = ClassicDOSAssignmentResult(rawValue: reason) {
            return classic(outcome, skill: skill, miningState: miningState, action: action)
        }
        if let outcome = NeoLemmixAssignmentRejection(rawValue: reason) {
            return neoLemmix(outcome, skill: skill, miningState: miningState, action: action)
        }
        return generalRejection
    }

    public static func classic(_ reason: ClassicDOSAssignmentResult, skill: String, miningState: MiningState? = nil, action: String? = nil) -> String {
        switch reason {
        case .assigned: return generalRejection
        case .noSuchLemming: return L10n.text("No lemming is selected.")
        case .inactiveLemming: return L10n.text("This lemming is no longer active.")
        case .noSkillRemaining: return noUsesRemain(skill)
        case .alreadyHasSkill: return alreadyHasSkill(skill)
        case .invalidAction: return invalidAction(skill, miningState: miningState, action: action)
        case .steel: return L10n.text("Steel blocks this skill.")
        case .wrongOneWayDirection: return L10n.text("The one-way wall blocks this direction.")
        case .overlappingBlockerField: return L10n.text("This blocker would overlap another blocker.")
        case .destructionMasksUnavailable: return L10n.text("The terrain data for this skill is unavailable.")
        case .challengeRestricted: return L10n.text("This assignment is not allowed by the challenge rules.")
        }
    }

    public static func neoLemmix(_ reason: NeoLemmixAssignmentRejection, skill: String, miningState: MiningState? = nil, action: String? = nil) -> String {
        switch reason {
        case .unsupportedSkill: return L10n.text("This level does not support this skill.")
        case .noSuchLemming: return L10n.text("No lemming is selected.")
        case .removedLemming: return L10n.text("This lemming is no longer active.")
        case .cannotReceiveSkills: return L10n.text("Neutral and zombie lemmings cannot take skills.")
        case .noSkillAvailable: return noUsesRemain(skill)
        case .invalidCurrentAction: return invalidAction(skill, miningState: miningState, action: action)
        case .duplicatePermanentSkill: return alreadyHasSkill(skill)
        case .conflictingPermanentSkill: return L10n.text("This skill conflicts with one the lemming already has.")
        case .blockedBySteelOrOneWay: return L10n.text("Steel or a one-way wall blocks this skill.")
        case .noCeiling: return L10n.text("This skill needs a ceiling within reach.")
        case .overlappingBlockerField: return L10n.text("This blocker would overlap another blocker.")
        }
    }

    public static func lemmings2(slot: Int, target: Int, in game: Lemmings2Runtime) -> String {
        guard let lemming = game.lemmings.first(where: { $0.id == target }) else {
            return L10n.text("No lemming is selected.")
        }
        guard lemming.active else { return L10n.text("This lemming is no longer active.") }
        guard let rejection = game.assignmentRejection(slot: slot, to: lemming) else { return generalRejection }
        switch rejection {
        case .ended: return L10n.text("The level has ended.")
        case .nuking: return L10n.text("The nuke is active.")
        case .noSkill: return L10n.text("Select a skill first.")
        case .noSupply: return noUsesRemain(game.configuration.skills[slot].name)
        case .limitReached: return L10n.text("Wait for the current skill effects to finish.")
        case .alreadyAssigned: return alreadyHasSkill(game.configuration.skills[slot].name)
        case .needsWater: return L10n.text("This skill needs water.")
        case .blockedAbove: return L10n.text("There is not enough room above this lemming.")
        case .currentAction:
            return invalidAction(game.configuration.skills[slot].name, miningState: nil, action: lemming.state.rawValue)
        }
    }

    public static func lemmings3(_ action: Lemmings3Runtime.Action, lemming: Lemmings3Runtime.Lemming,
                                 onSolidGround: Bool, direction: Lemmings3Runtime.Direction,
                                 levelEnded: Bool = false) -> String {
        guard !levelEnded else { return L10n.text("The level has ended.") }
        guard lemming.active else { return L10n.text("This lemming is no longer active.") }
        if action == .walker && lemming.state == .swimming {
            return L10n.text("Turning while swimming needs two uses of Swimmer.")
        }
        guard onSolidGround else { return L10n.text("This lemming needs solid ground.") }
        guard [.walking, .blocking, .building, .digging].contains(lemming.state) else {
            return invalidAction("", miningState: nil, action: lemming.state.rawValue)
        }
        if action == .blocker && lemming.state == .blocking {
            return L10n.text("This lemming is already blocking.")
        }
        if action == .use || action == .drop {
            guard let tool = lemming.tool else { return L10n.text("This lemming has no tool.") }
            if action == .use {
                guard lemming.quantity > 0 else { return L10n.text("This tool has no uses left.") }
                guard [.bricks, .spade, .sucker, .shimmy, .bomb, .grenade, .hadoken].contains(tool) else {
                    return L10n.text("This tool works automatically.")
                }
                if (tool == .sucker || tool == .shimmy) && lemming.mobilityTool != nil {
                    return L10n.text("This lemming is already using a climbing tool.")
                }
                if tool == .bricks && direction == .down {
                    return L10n.text("Bricks cannot build straight down.")
                }
            }
        }
        return invalidAction("", miningState: nil, action: lemming.state.rawValue)
    }

    private static var generalRejection: String { L10n.text("This lemming cannot take this skill now.") }

    private static func invalidAction(_ skill: String, miningState: MiningState?, action: String?) -> String {
        let state = action ?? (miningState == .mining ? "mining" : miningState == .falling ? "falling" : nil)
        switch state {
        case "falling", "floating", "gliding", "jumping", "tumbling":
            return L10n.text("Wait for this lemming to land.")
        case "mining":
            return skill.lowercased() == "miner" ? L10n.text("This lemming is already mining.")
                : L10n.text("This lemming is mining.")
        case "building": return L10n.text("This lemming is building.")
        case "bashing": return L10n.text("This lemming is bashing.")
        case "digging": return L10n.text("This lemming is digging.")
        case "blocking": return L10n.text("This lemming is blocking.")
        case "climbing", "hoisting", "postClimb": return L10n.text("This lemming is climbing.")
        case "swimming": return L10n.text("This lemming is swimming.")
        case "exiting": return L10n.text("This lemming is exiting.")
        case "teleporting": return L10n.text("This lemming is teleporting.")
        case "trapped", "trapDying": return L10n.text("This lemming is caught in a trap.")
        case "drowning": return L10n.text("This lemming is drowning.")
        case "walking": return L10n.text("This skill cannot start while the lemming is walking.")
        case .some: return L10n.text("Wait for this lemming to finish its current action.")
        case nil: return generalRejection
        }
    }

    private static func noUsesRemain(_ skill: String) -> String {
        let skillName = SkillVocabulary.title(skill)
        return L10n.text("No uses of \(skillName) remain.")
    }

    private static func alreadyHasSkill(_ skill: String) -> String {
        let skillName = SkillVocabulary.title(skill)
        return L10n.text("This lemming already has \(skillName).")
    }
}
