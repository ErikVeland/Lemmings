import NxlvKit

public struct MobileDioramaWatercraft: Equatable, Sendable {
    public enum Kind: String, Sendable { case kayak, surfboard }
    public enum Phase: Sendable { case launching, riding, packing }

    public let kind: Kind
    public let phase: Phase
    public let frame: Int
    public let setupFrames: Int
    public let pace: Int
    public let surfaceY: Int

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Self? {
        let kind: Kind
        let phase: Phase
        let frame: Int
        let setupFrames: Int
        let pace: Int
        switch actor.state {
        case .kayaking, .kayakPacking:
            kind = .kayak
            setupFrames = Lemmings2Runtime.kayakSetupTicks
            frame = actor.age
            phase = actor.state == .kayakPacking ? .packing : actor.age < setupFrames ? .launching : .riding
            pace = phase == .riding ? 2 : 0
        case .surfing:
            kind = .surfboard
            setupFrames = Lemmings2Runtime.surfboardSetupFrames
            phase = actor.pose < setupFrames ? .launching : .riding
            frame = phase == .launching ? actor.pose : actor.age
            pace = phase == .riding ? abs((actor.driftX + (actor.driftX < 0 ? 128 : 0)) >> 8) : 0
        default: return nil
        }
        return Self(kind: kind, phase: phase, frame: frame, setupFrames: setupFrames, pace: pace,
                    surfaceY: runtime.waterSurfaceY(x: actor.x, y: actor.y) ?? actor.y)
    }
}
