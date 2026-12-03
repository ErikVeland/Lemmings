import NxlvKit

public struct MobileDioramaCharge: Equatable, Sendable {
    public enum Kind: Sendable { case bomber, blastBomber, stoner }

    public struct Brace: Equatable, Sendable {
        public let kind: Kind
        public let frame: Int
        public let releaseFrame: Int
        public let grounded: Bool
    }

    public let fuseSeconds: Int?
    public let brace: Brace?

    private init?(fuseSeconds: Int?, brace: Brace? = nil) {
        guard fuseSeconds != nil || brace != nil else { return nil }
        self.fuseSeconds = fuseSeconds
        self.brace = brace
    }

    static func classic(_ actor: ClassicDOSLemming, in terrain: ClassicDOSTerrain) -> Self? {
        let fuse = actor.bomberCountdown.map { seconds($0, at: ClassicDOSRules.ticksPerSecond) }
        let leadIn = ClassicDOSRules.bombPreparationLastFrame + 1
        let commit = ClassicDOSRules.bombReleaseFrame
        let frame: Int
        switch actor.action {
        case .ohNo: frame = actor.animationFrame
        case .exploding where actor.animationFrame < commit: frame = leadIn + actor.animationFrame
        default: return .init(fuseSeconds: fuse)
        }
        let grounded = terrain.isSolid(x: actor.foot.x, y: actor.foot.y)
        return .init(fuseSeconds: fuse, brace: .init(kind: .bomber, frame: frame, releaseFrame: leadIn + commit,
                                                     grounded: grounded))
    }

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Self? {
        let fuse = actor.bombTicks.map { ($0 >> 4) + 1 }
        let kind: Kind
        let commit: Int
        switch actor.state {
        case .exploding where actor.age < Lemmings2Runtime.classicBombReleaseAge:
            kind = .bomber
            commit = Lemmings2Runtime.classicBombReleaseAge
        case .blastBombing:
            kind = .blastBomber
            commit = Lemmings2Runtime.blastBomberReleaseAge
        default: return .init(fuseSeconds: fuse)
        }
        let grounded = runtime.isSolid(actor.x, actor.y)
        return .init(fuseSeconds: fuse, brace: .init(kind: kind, frame: actor.age, releaseFrame: commit, grounded: grounded))
    }

    static func neo(_ actor: NeoLemmixLemming, in simulation: NeoLemmixSimulation) -> Self? {
        let fuse = simulation.isNuking ? actor.bomberCountdown.map { seconds($0, at: NeoLemmixRules.ticksPerSecond) } : nil
        let kind: Kind
        let frame: Int
        let leadIn = NeoLemmixRules.bombPreparationFrames
        switch actor.action {
        case .ohNo: kind = .bomber; frame = actor.animationFrame
        case .stoning: kind = .stoner; frame = actor.animationFrame
        case .exploding: kind = .bomber; frame = leadIn
        case .stoneFinish: kind = .stoner; frame = leadIn
        default: return .init(fuseSeconds: fuse)
        }
        let grounded = simulation.terrain.isSolid(x: actor.position.x, y: actor.position.y)
        return .init(fuseSeconds: fuse, brace: .init(kind: kind, frame: frame, releaseFrame: leadIn + 1, grounded: grounded))
    }

    private static func seconds(_ ticks: Int, at rate: Int) -> Int {
        max(1, ticks / rate + (ticks.isMultiple(of: rate) ? 0 : 1))
    }
}
