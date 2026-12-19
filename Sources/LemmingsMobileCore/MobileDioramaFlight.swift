import NxlvKit

public struct MobileDioramaFlight: Equatable, Sendable {
    public enum Kind: String, Sendable { case carpet, jetPack, icarus, glider, neoGlider, balloon, parachute, superlem }
    public enum Phase: Sendable { case preparing, flying, recovering }

    public let kind: Kind
    public let frame: Int
    public let phase: Phase
    public let velocity: SIMD2<Float>

    static func neo(_ actor: NeoLemmixLemming, in simulation: NeoLemmixSimulation) -> Self? {
        guard actor.action == .gliding, actor.portalWarpFrame == nil else { return nil }
        let descent = simulation.gliderStepY(at: actor.position, frame: actor.animationFrame)
        return .init(kind: .neoGlider, frame: actor.animationFrame, phase: .flying,
                     velocity: [Float(actor.direction.rawValue), -Float(descent)])
    }

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Self? {
        let kind: Kind
        let phase: Phase
        switch actor.state {
        case .carpetFlying:
            kind = .carpet
            phase = actor.age < 16 ? .preparing : .flying
        case .ballooning:
            kind = .balloon
            phase = actor.age < 8 ? .preparing : .flying
        case .jetPacking, .flyingIcarus, .hangGliding:
            kind = actor.state == .jetPacking ? .jetPack : actor.state == .flyingIcarus ? .icarus : .glider
            phase = runtime.isSolid(actor.x, actor.y) ? .preparing : .flying
        case .parachuting:
            kind = .parachute
            phase = .flying
        case .superFlying:
            guard let flight = actor.superFlight else { return nil }
            let phase: Phase = switch flight.stage {
            case 1: .preparing
            case 2, 4, 5, 6: .flying
            default: .recovering
            }
            let velocity = flight.stage == 6 ? SIMD2<Float>(0, -3) : [Float(flight.velocityX), -Float(flight.velocityY)]
            return Self(kind: .superlem, frame: actor.age, phase: phase, velocity: velocity)
        default: return nil
        }
        return Self(kind: kind, frame: actor.age, phase: phase,
                    velocity: [Float(actor.driftX) / 256, -Float(actor.driftY) / 256])
    }
}
