import simd

public enum DioramaChargeMotion {
    public enum Kind: Sendable { case bomber, blastBomber, stoner }

    public struct Brace: Equatable, Sendable {
        public let nearGrip: SIMD3<Float>
        public let farGrip: SIMD3<Float>
        public let rise: Float
        public let lean: Float
        public let twist: Float
        public let stretch: Float
        public let stance: Float
        public let tuck: Float
    }

    public struct Burst: Equatable, Sendable {
        public let spread: Float
        public let height: Float
        public let rise: Float
        public let travel: Float
        public let opacity: Float
        public let fleckOpacity: Float
    }

    public static func brace(_ kind: Kind, frame: Float, releaseFrame: Int, grounded: Bool,
                              reducedMotion: Bool) -> Brace {
        let progress = clamp(frame / Float(max(1, releaseFrame - 1)))
        let settle = ease((progress - 0.58) / 0.42)
        let windUp = ease(progress * 3.8) * (1 - settle)
        let energy: Float = reducedMotion ? 0.44 : 1
        let tuck: Float = grounded ? 0 : energy * (0.24 + 0.76 * settle)
        switch kind {
        case .bomber:
            return .init(nearGrip: [0.72 - 0.17 * settle, 1.37 + 1.89 * windUp + 1.45 * settle, 1.42],
                         farGrip: [0.82 - 0.25 * settle, 1.29 + 1.75 * windUp + 1.41 * settle, -1.34],
                         rise: energy * (0.13 * windUp - 0.53 * settle) + 0.93 * tuck,
                         lean: energy * (-0.20 * windUp + 0.27 * settle) - 0.62 * tuck,
                         twist: energy * 0.12 * windUp + 0.36 * tuck,
                         stretch: energy * (0.13 * windUp - 0.15 * settle), stance: 0.62, tuck: tuck)
        case .blastBomber:
            let load = ease(progress)
            return .init(nearGrip: [0.75 + 0.62 * load, 1.17 + 0.34 * load, 1.43],
                         farGrip: [0.63 + 0.49 * load, 1.31 + 0.13 * load, -1.38],
                         rise: -0.66 * load * energy + 0.57 * tuck, lean: 0.30 * load * energy - 0.34 * tuck,
                         twist: -0.09 * load * energy + 0.25 * tuck, stretch: -0.19 * load * energy,
                         stance: 0.88, tuck: tuck)
        case .stoner:
            return .init(nearGrip: [0.71 + 0.42 * windUp, 1.30 + 1.12 * windUp + 0.24 * settle, 1.18 - 0.29 * settle],
                         farGrip: [0.62 + 0.38 * windUp, 1.29 + 1.05 * windUp + 0.25 * settle, -1.18 + 0.29 * settle],
                         rise: energy * (-0.31 * windUp + 0.20 * settle) + 0.50 * tuck,
                         lean: 0.31 * windUp * energy - 0.40 * tuck, twist: 0.09 * windUp * energy + 0.24 * tuck,
                         stretch: energy * (0.08 * settle - 0.10 * windUp), stance: 0.36, tuck: tuck)
        }
    }

    public static func burst(age: Float, duration: Int, petrifying: Bool, reducedMotion: Bool) -> Burst {
        let length = Float(max(1, duration))
        let progress = clamp(age / length)
        let fade = ease((progress - 0.22) / 0.78)
        let opacity: Float = age < 0 ? 0 : (1 - fade) * (petrifying ? 0.78 : 0.96)
        if reducedMotion {
            return .init(spread: 0.67, height: 0.70, rise: 0, travel: 0, opacity: 0.76 * opacity, fleckOpacity: 0)
        }
        let pop = ease(age / min(2.7, length * 0.47))
        let spread: Float = petrifying ? 0.47 + 0.43 * pop : 0.57 + 0.50 * pop
        let height: Float = petrifying ? 0.70 + 0.27 * pop : 0.64 + 0.59 * pop
        return .init(spread: spread + 0.15 * progress, height: height - 0.44 * fade,
                     rise: (petrifying ? 0.72 : 1.9) * pop, travel: progress,
                     opacity: opacity, fleckOpacity: opacity * (0.77 + 0.23 * pop))
    }

    private static func clamp(_ value: Float) -> Float { min(1, max(0, value)) }

    private static func ease(_ value: Float) -> Float {
        let t = clamp(value)
        return t * t * (3 - 2 * t)
    }
}
