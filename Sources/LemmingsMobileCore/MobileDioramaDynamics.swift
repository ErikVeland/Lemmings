import Foundation
import NxlvKit

public struct MobileDioramaMovingObject: Equatable, Sendable {
    public enum ID: Hashable, Sendable {
        case machine(Int), chainLink(chain: Int, link: Int), creature(Int)
        case projectile(Int), fireball(Int), charge(Int), pickup(Int), blast(tick: Int, x: Int, y: Int)
        case emission(Int), fill(owner: Int, startedAt: Int, index: Int)
        case petrify(tick: Int, x: Int, y: Int)
        case identity(NeoLemmixIdentityCue.Kind, actor: Int, tick: Int)
    }

    public enum Kind: String, Sendable {
        case cannon, catapult, chainLink, mole, buzzard, fatale, potato
        case arrow, spear, stone, rocket, mortar, fireball, bomb, grenade, pickup, blast
        case laser, flame, fillGrain, sandGrain, glueDrop
        case petrify, neoLaser, identity
    }

    public enum Motion: Equatable, Sendable {
        case machine(frame: Int, delay: Int, rider: MobilePoint?, releaseOffset: MobilePoint? = nil)
        case chainLink(frame: Int, alternating: Bool)
        case creature(age: Int, direction: Int, vertical: Int, engaged: Bool)
        case flight(heading: Float, frame: Int)
        case fuse(age: Int, duration: Int)
        case blast(age: Int, duration: Int)
        case pickup(MobileDioramaChroniclesTool.Kind)
        case emission(end: MobilePoint, span: Float, frame: Int)
        case neoLaser(MobileDioramaLaser)
        case identity(NeoLemmixIdentityCue, age: Int)
        case fill(direction: Int)
    }

    public let id: ID
    public let kind: Kind
    public let anchor: MobilePoint
    public let motion: Motion
}

public struct MobileDioramaDynamics: Equatable, Sendable {
    public struct Control: Equatable, Sendable {
        public enum Kind: String, Sendable { case railLeft, railRight, chainRelease }
        public let kind: Kind
        public let bounds: MobileRect
    }

    public struct Support: Equatable, Sendable {
        public enum Kind: Sendable { case rail, chainMount }
        public let kind: Kind
        public let bounds: MobileRect
    }

    public struct Rope: Equatable, Sendable {
        public let owner: Int
        public let points: [MobilePoint]
        public let tip: MobilePoint
    }

    public let objects: [MobileDioramaMovingObject]
    public let controls: [Control]
    public let supports: [Support]
    public let rope: Rope?
    public let fan: MobileDioramaFan?
    public static let empty = Self(objects: [], controls: [], supports: [], rope: nil, fan: nil)

    static func classic(_ simulation: ClassicDOSSimulation) -> Self {
        let objects = simulation.lemmings.compactMap { actor -> MobileDioramaMovingObject? in
            guard actor.isActive, actor.action == .exploding else { return nil }
            let age = actor.animationFrame - ClassicDOSRules.bombReleaseFrame
            guard age >= 0 else { return nil }
            return burst(.blast, at: simulation.tickCount - age, x: actor.foot.x, y: actor.foot.y, age: age)
        }
        return .init(objects: objects, controls: [], supports: [], rope: nil, fan: nil)
    }

    static func neo(_ simulation: NeoLemmixSimulation) -> Self {
        var objects = bursts(simulation.burstCues, at: simulation.tickCount)
        objects += MobileDioramaLaser.neo(simulation).map {
            .init(id: .emission($0.lemmingID), kind: .neoLaser, anchor: $0.origin, motion: .neoLaser($0))
        }
        for cue in simulation.identityCues ?? [] where cue.isVisible(at: simulation.tickCount) {
            objects.append(.init(id: .identity(cue.kind, actor: cue.actorID, tick: cue.tick), kind: .identity,
                anchor: point(cue.point.x, cue.point.y), motion: .identity(cue, age: simulation.tickCount - cue.tick)))
        }
        return .init(objects: objects, controls: [], supports: [], rope: nil, fan: nil)
    }

    static func tribes(_ runtime: Lemmings2Runtime) -> Self {
        var objects: [MobileDioramaMovingObject] = []
        var controls: [Control] = []
        var supports: [Support] = []

        for machine in runtime.machines {
            let isCannon = machine.kind == .cannon
            let rider = machine.active ? runtime.lemmings.first { $0.active && $0.machineID == machine.id } : nil
            // The native path clamps to the final seat position.
            let release = machine.riderPosition(phase: .max)
            let releaseOffset = isCannon ? nil : point(release.x - machine.x, release.y - machine.y)
            objects.append(.init(id: .machine(machine.id), kind: isCannon ? .cannon : .catapult,
                anchor: point(machine.x, machine.y),
                motion: .machine(frame: machine.frame, delay: machine.delay,
                                 rider: rider.map { point($0.x, $0.y) }, releaseOffset: releaseOffset)))
            controls += machine.leftControls.map { .init(kind: .railLeft, bounds: rect($0)) }
            controls += machine.rightControls.map { .init(kind: .railRight, bounds: rect($0)) }
            let span = max(0, machine.maximumX - machine.minimumX)
            let railHeight = isCannon ? 22 : 7
            supports.append(.init(kind: .rail, bounds: .init(x: Double(machine.minimumX), y: Double(machine.y + railHeight),
                width: Double(span + (isCannon ? 29 : 35)), height: 2)))
        }
        for chain in runtime.chains {
            controls += chain.controls.map { .init(kind: .chainRelease, bounds: rect($0)) }
            supports.append(.init(kind: .chainMount,
                bounds: .init(x: Double(chain.x + 4), y: Double(chain.y + 9), width: 6, height: 4)))
            if runtime.tick > 0 {
                for (index, link) in chain.links.enumerated() {
                    objects.append(.init(id: .chainLink(chain: chain.id, link: index), kind: .chainLink,
                        anchor: point(link.x + 7, link.y + 12),
                        motion: .chainLink(frame: link.frame, alternating: !index.isMultiple(of: 2))))
                }
            }
        }
        for shot in runtime.projectiles {
            let kind: MobileDioramaMovingObject.Kind = switch shot.kind {
            case .arrow: .arrow
            case .spear: .spear
            case .stone: .stone
            case .bazooka: .rocket
            case .mortar: .mortar
            }
            let tip = shot.tip
            let dx = tip.x - shot.x, dy = shot.y - tip.y
            let heading = dx == 0 && dy == 0
                ? atan2(-Float(shot.velocityY), Float(shot.velocityX)) : atan2(Float(dy), Float(dx))
            objects.append(.init(id: .projectile(shot.launchID), kind: kind, anchor: point(tip.x, tip.y),
                                 motion: .flight(heading: heading, frame: shot.frame)))
        }
        for actor in runtime.lemmings where actor.active {
            guard let beam = MobileDioramaSkill.emission(for: actor, in: runtime) else { continue }
            objects.append(.init(id: .emission(actor.id), kind: actor.state == .lasering ? .laser : .flame,
                                 anchor: beam.start, motion: .emission(end: beam.end, span: beam.span, frame: actor.age)))
        }
        for sample in runtime.liveFillSamples {
            let particle = sample.particle
            let kind: MobileDioramaMovingObject.Kind = switch particle.kind {
            case .filler: .fillGrain
            case .sand: .sandGrain
            case .glue: .glueDrop
            }
            objects.append(.init(id: .fill(owner: sample.owner, startedAt: sample.startedAt, index: sample.index),
                                 kind: kind, anchor: point(particle.x, particle.y), motion: .fill(direction: particle.direction)))
        }
        objects += bursts(runtime.burstCues, at: runtime.tick)
        let rope = runtime.rope.map { rope in
            Rope(owner: rope.owner, points: rope.points.map { point($0.x, $0.y) }, tip: point(rope.tip.x, rope.tip.y))
        }
        return .init(objects: objects, controls: controls, supports: supports, rope: rope, fan: MobileDioramaFan(runtime))
    }

    static func chronicles(_ runtime: Lemmings3Runtime) -> Self {
        var objects: [MobileDioramaMovingObject] = []
        for pickup in runtime.pickups where pickup.quantity > 0 {
            objects.append(.init(id: .pickup(pickup.id), kind: .pickup, anchor: point(pickup.x + 4, pickup.y + 8),
                                 motion: .pickup(pickup.tool)))
        }
        for creature in runtime.creatures where creature.alive {
            let kind: MobileDioramaMovingObject.Kind = switch creature.kind {
            case .mole: .mole
            case .buzzard: .buzzard
            case .fatale: .fatale
            case .potato: .potato
            }
            let engaged = creature.kind == .fatale ? creature.target != nil : creature.cooldown > 0
            objects.append(.init(id: .creature(creature.id), kind: kind, anchor: point(creature.x, creature.y),
                motion: .creature(age: creature.age, direction: creature.direction,
                    vertical: creature.kind == .mole ? creature.digDirection.dy : 0, engaged: engaged)))
        }
        for item in runtime.explosives {
            objects.append(.init(id: .charge(item.id), kind: item.tool == .grenade ? .grenade : .bomb,
                anchor: point(item.x, item.y), motion: .fuse(age: item.age, duration: item.fuseTicks)))
        }
        for bolt in runtime.fireballs {
            objects.append(.init(id: .fireball(bolt.launchID), kind: .fireball, anchor: point(bolt.x, bolt.y),
                motion: .flight(heading: bolt.direction < 0 ? .pi : 0, frame: bolt.age)))
        }
        for blast in runtime.blasts {
            objects.append(.init(id: .blast(tick: blast.tick, x: blast.x, y: blast.y), kind: .blast,
                                 anchor: point(blast.x, blast.y), motion: .blast(age: runtime.tick - blast.tick, duration: 8)))
        }
        return .init(objects: objects, controls: [], supports: [], rope: nil, fan: nil)
    }

    private static func bursts(_ cues: [LemmingBurstCue]?, at tick: Int) -> [MobileDioramaMovingObject] {
        (cues ?? []).compactMap { cue in
            guard cue.tick >= 0, cue.tick <= tick else { return nil }
            return burst(cue.kind, at: cue.tick, x: cue.x, y: cue.y, age: tick - cue.tick)
        }
    }

    private static func burst(_ kind: LemmingBurstCue.Kind, at tick: Int, x: Int, y: Int,
                              age: Int) -> MobileDioramaMovingObject? {
        guard age < kind.lifetime else { return nil }
        let isStone = kind == .petrify
        let id: MobileDioramaMovingObject.ID = isStone ? .petrify(tick: tick, x: x, y: y) : .blast(tick: tick, x: x, y: y)
        return .init(id: id, kind: isStone ? .petrify : .blast, anchor: point(x, y),
                     motion: .blast(age: age, duration: kind.lifetime))
    }

    private static func point(_ x: Int, _ y: Int) -> MobilePoint { .init(x: Double(x), y: Double(y)) }

    private static func rect(_ rect: Lemmings2Runtime.Rect) -> MobileRect {
        .init(x: Double(rect.x), y: Double(rect.y), width: Double(rect.width), height: Double(rect.height))
    }
}
