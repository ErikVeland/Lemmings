import NxlvKit

public struct MobileDioramaVault: Equatable, Sendable {
    public enum Phase: Sendable { case carrying, planting, swinging, released, recovering }

    public let phase: Phase
    public let frame: Int
    public let points: [MobilePoint]
    public let gripIndex: Int?
    public let obstruction: MobilePoint?
    public let supportedTip: Bool
    public let release: Lemmings2VaultRelease?

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime,
                       release: Lemmings2VaultRelease?) -> Self? {
        switch actor.state {
        case .poleVaulting:
            // The native run-up stores its last pole origin on frame 20.
            let lastFrame = max(0, actor.age - 1)
            let phase: Phase = lastFrame < 20 ? .carrying : lastFrame < 34 ? .planting : .swinging
            let path = actor.age == 0 ? [] : actor.pole
            let points = path.map { MobilePoint(x: Double($0.x), y: Double($0.y)) }
            let obstruction = actor.poleContact.flatMap { points.indices.contains($0) ? points[$0] : nil }
            let tip = path.last
            let supported = phase != .carrying && (tip.map { runtime.isSolid($0.x, $0.y + 1) } ?? false)
            let handX = Double(actor.x) + Double(actor.direction) * 1.28
            let handY = Double(actor.y) - 4.83
            func distance(_ point: MobilePoint) -> Double {
                let dx = point.x - handX, dy = point.y - handY
                return dx * dx + dy * dy
            }
            let grip = points.indices.min { distance(points[$0]) < distance(points[$1]) }
            return .init(phase: phase, frame: actor.age, points: points, gripIndex: grip,
                         obstruction: obstruction, supportedTip: supported, release: nil)
        case .poleShrugging:
            return .init(phase: .recovering, frame: actor.age, points: [], gripIndex: nil,
                         obstruction: nil, supportedTip: false, release: nil)
        case .tumbling:
            guard let release, (0..<8).contains(runtime.tick - release.tick) else { return nil }
            return .init(phase: .released, frame: runtime.tick - release.tick, points: [], gripIndex: nil,
                         obstruction: nil, supportedTip: false, release: release)
        default: return nil
        }
    }
}

public struct MobileDioramaMagnoBoots: Equatable, Sendable {
    public let contact: MobilePoint
    public let orientation: Int
    public let step: Int

    init?(_ actor: Lemmings2Runtime.Lemming) {
        guard actor.state == .magnoBooting, let boots = actor.magno else { return nil }
        contact = .init(x: Double(boots.x), y: Double(boots.y))
        orientation = boots.frame / 8
        step = boots.frame % 8
    }
}
