import NxlvKit

public enum MobileDioramaJump: Equatable, Sendable {
    public enum Kind: Sendable { case jumper, hopper, diver, tumble }

    case stepUp(leading: MobilePoint?, trailing: MobilePoint?)
    case windUp(kind: Kind, frame: Int, releaseFrame: Int)
    case airborne(kind: Kind, frame: Int, lift: Float)

    static func classic(_ actor: ClassicDOSLemming, in terrain: ClassicDOSTerrain) -> Self? {
        guard actor.action == .jumping else { return nil }
        return step(x: actor.foot.x, y: actor.foot.y, facing: actor.direction.delta, solid: terrain.isSolid)
    }

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Self? {
        let frame = actor.age
        let kind: Kind
        switch actor.state {
        case .hopPreparing:
            return .windUp(kind: .hopper, frame: frame, releaseFrame: Lemmings2Runtime.hopperPreparationTicks)
        case .diving where !actor.runner && frame <= Lemmings2Runtime.diverPreparationTicks:
            return .windUp(kind: .diver, frame: frame, releaseFrame: Lemmings2Runtime.diverPreparationTicks + 1)
        case .jumping: kind = .jumper
        case .hopping: kind = .hopper
        case .diving: kind = .diver
        case .tumbling: kind = .tumble
        default: return nil
        }
        guard let flight = actor.air else { return nil }
        if kind != .tumble, frame == 0, runtime.isSolid(actor.x, actor.y) {
            return .windUp(kind: kind, frame: frame, releaseFrame: 1)
        }
        return .airborne(kind: kind, frame: frame, lift: -Float(flight.velocityY))
    }

    static func chronicles(_ actor: Lemmings3Runtime.Lemming, in runtime: Lemmings3Runtime) -> Self? {
        guard actor.state == .jumping, actor.mobilityTool != .shimmy else { return nil }
        if actor.age == 0, runtime.isSolid(actor.x, actor.y) {
            return .windUp(kind: .jumper, frame: 0, releaseFrame: 1)
        }
        return .airborne(kind: .jumper, frame: actor.age, lift: -Float(actor.velocityY))
    }

    static func neo(_ actor: NeoLemmixLemming, in terrain: NeoLemmixTerrain) -> Self? {
        guard actor.portalWarpFrame == nil else { return nil }
        switch actor.action {
        case .ascending:
            return step(x: actor.position.x, y: actor.position.y, facing: actor.direction.rawValue, solid: terrain.isSolid)
        case .jumping:
            let frame = actor.actionProgress
            if frame == 0 { return .windUp(kind: .jumper, frame: 0, releaseFrame: 1) }
            return .airborne(kind: .jumper, frame: frame, lift: Float(NeoLemmixRules.jumperLift(afterFrame: frame)))
        default: return nil
        }
    }

    private static func step(x: Int, y: Int, facing: Int, solid: (Int, Int) -> Bool) -> Self {
        func support(at column: Int) -> MobilePoint? {
            let row = ((y - 6)...(y + 6)).filter { solid(column, $0) && !solid(column, $0 - 1) }
                .min { abs($0 - y) < abs($1 - y) }
            return row.map { .init(x: Double(column) + 0.5, y: Double($0)) }
        }
        return .stepUp(leading: support(at: x), trailing: support(at: x - facing))
    }
}
