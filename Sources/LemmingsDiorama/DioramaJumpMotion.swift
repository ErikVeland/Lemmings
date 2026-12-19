import simd

public struct DioramaJumpMotion: Equatable, Sendable {
    public enum Kind: Sendable { case jumper, hopper, diver, tumble }

    public struct Foot: Equatable, Sendable {
        public let stride: Float
        public let lift: Float
        public let pitch: Float

        init(_ stride: Float, _ lift: Float = 0, _ pitch: Float = 0) {
            self.stride = stride
            self.lift = lift
            self.pitch = pitch
        }
    }

    public let near: Foot
    public let far: Foot
    public let nearGrip: SIMD3<Float>
    public let farGrip: SIMD3<Float>
    public let rise: Float
    public let lean: Float
    public let bank: Float
    public let stretch: Float
    public let spin: Float

    public static func step(remainingRise: Float, reducedMotion: Bool) -> Self {
        let height = min(2.25, max(0, remainingRise * 0.56))
        return .init(near: .init(0.36), far: .init(-0.64),
                     nearGrip: [0.54, 1.33, 1.21], farGrip: [-0.26, 1.38, -1.23],
                     rise: height, lean: reducedMotion ? -0.07 : -0.15, bank: 0, stretch: 0, spin: 0)
    }

    public static func windUp(_ kind: Kind, frame: Float, releaseFrame: Int, reducedMotion: Bool) -> Self {
        let progress = releaseFrame <= 1 ? 1 : min(1, frame / Float(releaseFrame - 1))
        let energy: Float = reducedMotion ? 0.47 : 1
        let load = max(0, progress) * energy
        let feet = kind == .hopper ? SIMD2<Float>(0.29, -0.36) : [0.52, -0.64]
        let lean = (kind == .diver ? -0.35 : -0.15) * load
        return .init(near: .init(feet.x), far: .init(feet.y),
                     nearGrip: [0.15 - 0.58 * load, 1.27 + 0.29 * load, 1.37],
                     farGrip: [0.28 - 0.73 * load, 1.32 + 0.42 * load, -1.38],
                     rise: -0.15 - 0.49 * load, lean: lean, bank: 0, stretch: -0.15 * load, spin: 0)
    }

    public static func airborne(_ kind: Kind, frame: Float, lift: Float, reducedMotion: Bool) -> Self {
        let upward = min(1, max(0, lift / 4))
        let downward = min(1, max(0, -lift / 5))
        let crest = 1 - max(upward, downward)
        let energy: Float = reducedMotion ? 0.48 : 1
        let flick = reducedMotion ? 0 : sin(frame * 0.64)
        switch kind {
        case .jumper:
            return .init(near: .init(1.04 + 0.73 * crest * energy, (0.64 + 0.87 * crest) * energy, -0.42 * energy),
                         far: .init(-0.96 - 0.52 * upward * energy, (0.28 + 0.41 * upward) * energy, 0.37 * energy),
                         nearGrip: [1.45 + 0.21 * downward, 2.42 + 0.47 * upward, 1.42],
                         farGrip: [-0.78 + 0.63 * downward, 1.70 + 0.19 * crest, -1.65],
                         rise: (0.38 + 0.64 * crest) * energy, lean: -0.24 - 0.19 * upward * energy + 0.17 * downward,
                         bank: 0.21 * energy * crest + 0.13 * flick, stretch: 0.17 * upward * energy - 0.12 * crest, spin: 0)
        case .hopper:
            return .init(near: .init(0.74, (0.58 + 1.05 * crest) * energy, -0.63 * energy),
                         far: .init(-0.52, (0.52 + 0.92 * crest) * energy, -0.48 * energy),
                         nearGrip: [0.93, 2.32 - 0.39 * downward, 1.55],
                         farGrip: [0.12, 2.11 - 0.38 * downward, -1.55],
                         rise: (0.38 + 0.60 * crest) * energy, lean: -0.21 - 0.22 * upward * energy,
                         bank: 0.15 * flick, stretch: (0.14 * upward - 0.15 * crest) * energy, spin: 0)
        case .diver:
            return .init(near: .init(-0.91, (0.74 + 0.51 * downward) * energy, -0.79 * energy),
                         far: .init(-1.48, (0.91 + 0.61 * downward) * energy, -0.85 * energy),
                         nearGrip: [1.68, 2.71 + 0.24 * upward, 1.12],
                         farGrip: [1.51, 2.66 + 0.24 * upward, -1.20],
                         rise: (0.83 + 0.39 * crest) * energy, lean: -0.54 - 0.62 * downward * energy,
                         bank: 0.18 * flick, stretch: 0.18 * energy, spin: 0)
        case .tumble:
            let turn = frame.truncatingRemainder(dividingBy: 10) * .pi / 5
            return .init(near: .init(0.96, 1.47 * energy, -0.50 * energy),
                         far: .init(-0.47, 1.10 * energy, -0.61 * energy),
                         nearGrip: [0.75, 1.03, 1.13], farGrip: [0.64, 1.33, -1.15],
                         rise: 0.57 * energy, lean: -0.47, bank: 0.27 * flick,
                         stretch: -0.20 * energy, spin: reducedMotion ? 0 : -turn)
        }
    }
}
