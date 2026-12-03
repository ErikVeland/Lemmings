import NxlvKit

public struct MobileDioramaUtility: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case ready, cycling, spent }

    public let id: Int
    public let effect: NeoLemmixZoneEffect
    public let phase: Phase
    public let direction: Int?
    public let frame: Int
    public let frames: Int
    public let skill: NeoLemmixSkill?
    public let skillCount: Int?
    public let contacts: [NeoLemmixUtilityCue]

    init?(_ zone: NeoLemmixZone, in game: NeoLemmixSimulation, contacts: [NeoLemmixUtilityCue]) {
        switch zone.effect {
        case .forceLeft: direction = -1
        case .forceRight: direction = 1
        case .splitter: direction = (game.splitterDirections?[zone.id] ?? zone.direction ?? .right).rawValue
        case .updraft, .splatPad, .antiSplatPad, .pickupSkill, .addSkill, .removeSkills, .neutralizer, .deneutralizer,
             .animation, .animationOnce: direction = nil
        default: return nil
        }
        id = zone.id
        effect = zone.effect
        let animation = game.gadgetAnimation(id: zone.id)
        frame = animation.frame
        frames = zone.animationFrames ?? 1
        if animation.active { phase = .cycling }
        else if game.disabledZoneIDs.contains(zone.id) { phase = .spent }
        else { phase = .ready }
        skill = zone.skill
        skillCount = zone.skillCount
        self.contacts = contacts.filter { $0.tick >= 0 && $0.tick <= game.tickCount
            && game.tickCount - $0.tick < NeoLemmixUtilityCue.lifetime }
    }
}
