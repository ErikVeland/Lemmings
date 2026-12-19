import Foundation
import NxlvKit

public enum MobileDioramaSkill: Equatable, Sendable {
    public enum Thrown: Sendable { case stone, spear }

    public enum Bow: Equatable, Sendable {
        case draw(frame: Int)
        case aim(heading: Float)
        case release(heading: Float, frame: Int)
    }

    public enum Rope: Equatable, Sendable {
        case windUp(frame: Int)
        case ready
        case cast(frame: Int)
    }

    public struct Equipment: Equatable, Sendable {
        public enum Kind: String, Sendable { case bazooka, mortar, laser, neoLaser, flame, filler, sand, glue }
        public enum Output: Equatable, Sendable {
            case idle, stream(outlet: MobilePoint), shot(age: Int)
            case laser(MobileDioramaLaser)
        }

        public let kind: Kind
        public let frame: Int
        public let output: Output
    }

    struct Emission {
        let start: MobilePoint
        let end: MobilePoint
        let span: Float
    }

    case thrown(Thrown, frame: Int, running: Bool, held: Bool)
    case bow(Bow)
    case rope(Rope)
    case equipment(Equipment)

    static func neo(_ actor: NeoLemmixLemming, laser: MobileDioramaLaser?) -> Self? {
        guard actor.portalWarpFrame == nil else { return nil }
        let foot = MobilePoint(x: Double(actor.position.x), y: Double(actor.position.y))
        let shot = laser.flatMap { $0.foot == foot ? $0 : nil }
        guard actor.action == .lasering || (actor.action == .walking && shot != nil) else { return nil }
        return .equipment(.init(kind: .neoLaser, frame: shot?.frame ?? actor.animationFrame,
                                output: shot.map(Equipment.Output.laser) ?? .idle))
    }

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Self? {
        switch actor.state {
        case .throwing, .spearing:
            return .thrown(actor.state == .spearing ? .spear : .stone, frame: actor.pose,
                           running: actor.runner, held: actor.heldProjectile != nil)
        case .arching:
            guard actor.pose >= 32 else { return .bow(.draw(frame: actor.pose)) }
            let pose = actor.pose - 32
            // Each bow pose preserves its native aim sector through follow-through.
            let sectors: [Float] = [11.5, 14.5, 16.5, 18.5, 20.5, 22.5, 24.5, 26.5, 28.5, 30.5, 0.5, 2.5, 6.5]
            let heading = -sectors[pose % sectors.count] * (.pi / 16)
            if actor.driftX == 0 { return .bow(.aim(heading: heading)) }
            let recovery = pose / sectors.count + max(0, 10 - actor.driftY)
            return .bow(.release(heading: heading, frame: recovery))
        case .roping:
            switch actor.pose {
            case 0: return .rope(.windUp(frame: actor.age))
            case 1: return .rope(.ready)
            default: return .rope(.cast(frame: max(0, actor.age - 1)))
            }
        case .firingBazooka, .firingMortar:
            let bazooka = actor.state == .firingBazooka
            let kind: Lemmings2Projectile.Kind = bazooka ? .bazooka : .mortar
            let release = runtime.toolShots.last { $0.owner == actor.id && $0.kind == kind && runtime.tick - $0.tick <= actor.age }
            let output = release.map { Equipment.Output.shot(age: runtime.tick - $0.tick) } ?? .idle
            return .equipment(.init(kind: bazooka ? .bazooka : .mortar, frame: actor.age, output: output))
        case .lasering, .flaming:
            let output = emission(for: actor, in: runtime).map { Equipment.Output.stream(outlet: $0.start) } ?? .idle
            return .equipment(.init(kind: actor.state == .lasering ? .laser : .flame, frame: actor.age, output: output))
        case .filling, .sandPouring, .gluePouring:
            let kind: Equipment.Kind = switch actor.state {
            case .filling: .filler
            case .sandPouring: .sand
            default: .glue
            }
            let base = actor.pourBase
            let output: Equipment.Output = runtime.hasOpenPour(for: actor)
                ? .stream(outlet: .init(x: Double(base.x), y: Double(base.y) - 0.5)) : .idle
            return .equipment(.init(kind: kind, frame: actor.age, output: output))
        default: return nil
        }
    }

    static func emission(for actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Emission? {
        let masks = runtime.configuration.terrainMasks
        switch actor.state {
        case .lasering where actor.work >= 0:
            guard let mask = masks.laserFootprint else { return nil }
            let base = actor.laserBase
            let x = Double(base.x + mask.x) + Double(mask.width) * 0.5
            let top = base.y + mask.y - actor.work * Lemmings2Runtime.laserTileStep
            return .init(start: .init(x: x, y: Double(base.y + mask.y + mask.height)),
                         end: .init(x: x, y: Double(top)), span: Float(mask.width))
        case .flaming where actor.age > 0:
            guard let mask = masks.flameFootprint(facing: actor.direction) else { return nil }
            let base = actor.flameBase
            let left = Double(base.x + mask.x), right = left + Double(mask.width)
            let y = Double(base.y + mask.y) + Double(mask.height) * 0.5
            let inset = min(2.5, Double(mask.width) * 0.2)
            let facesRight = actor.direction > 0
            return .init(start: .init(x: facesRight ? left + inset : right - inset, y: y),
                         end: .init(x: facesRight ? right : left, y: y), span: Float(mask.height))
        default: return nil
        }
    }
}
