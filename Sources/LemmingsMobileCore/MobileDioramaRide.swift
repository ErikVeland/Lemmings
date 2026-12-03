import NxlvKit

public struct MobileDioramaRide: Equatable, Sendable {
    public enum Kind: Sendable { case skis, skates, slip, roller }
    public enum Phase: Sendable { case grounded, airborne, recovering, impact }

    public let kind: Kind
    public let phase: Phase
    public let frame: Int
    public let age: Int
    /// Velocity uses level cells per tick. Positive y points up.
    public let velocity: SIMD2<Float>
    public let support: MobilePoint?
    public let contact: Lemmings2RideContact?

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime,
                       contact: Lemmings2RideContact?) -> Self? {
        let kind: Kind
        let phase: Phase
        let frame: Int
        let rideContact = contact.flatMap { cue in
            let age = runtime.tick - cue.tick
            return age >= 0 && age <= actor.age ? cue : nil
        }
        switch actor.state {
        case .skiing, .skiingAir, .rolling, .rollingAir:
            kind = actor.state == .skiing || actor.state == .skiingAir ? .skis : .roller
            phase = actor.state == .skiingAir || actor.state == .rollingAir ? .airborne : .grounded
            frame = actor.pose
        case .skating:
            kind = .skates
            phase = .grounded
            frame = actor.age == 0 ? 0 : actor.pose
        case .slipping:
            kind = .slip
            phase = .grounded
            frame = actor.age % 8
        case .iceRecovering:
            kind = .slip
            phase = .recovering
            frame = actor.pose
        case .stunned:
            guard let rideContact, rideContact.outcome == .wall else { return nil }
            kind = rideContact.kind == .skier ? .skis : .roller
            phase = .impact
            frame = actor.age
        default: return nil
        }

        let velocity: SIMD2<Float>
        if phase == .airborne, let air = actor.air {
            velocity = .init(Float(air.velocityX), -Float(air.velocityY))
        } else if kind == .skis || kind == .roller, let ski = actor.ski {
            velocity = .init(Float(ski.velocityX) / 16, -Float(ski.velocityY) / 16)
        } else {
            velocity = .zero
        }
        let support = phase != .airborne && runtime.isSolid(actor.x, actor.y)
            ? MobilePoint(x: Double(actor.x), y: Double(actor.y)) : nil
        let matchingContact = rideContact.flatMap { cue -> Lemmings2RideContact? in
            guard phase != .airborne, (kind == .skis && cue.kind == .skier) || (kind == .roller && cue.kind == .roller),
                  phase == .impact ? cue.outcome == .wall : cue.outcome != .wall else { return nil }
            return cue
        }
        return .init(kind: kind, phase: phase, frame: frame, age: actor.age, velocity: velocity,
                     support: support, contact: matchingContact)
    }
}
