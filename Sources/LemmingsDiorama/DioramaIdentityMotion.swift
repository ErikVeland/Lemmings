import Foundation

public enum DioramaIdentityMotion {
    public enum Kind: Sendable { case clone, infection }

    public struct Beat: Equatable, Sendable {
        public let rise: Float
        public let depth: Float
        public let lean: Float
        public let stretch: Float

        public static let rest = Self(rise: 0, depth: 0, lean: 0, stretch: 0)
    }

    public struct Shamble: Equatable, Sendable {
        public let drop: Float
        public let lean: Float
        public let bank: Float
        public let headTilt: Float
        public let nearGrip: SIMD3<Float>
        public let farGrip: SIMD3<Float>
        public let nearLift: Float
        public let farLift: Float
    }

    public struct Trace: Equatable, Sendable {
        public let radius: Float
        public let lift: Float
        public let turn: Float
        public let separation: Float
        public let opacity: Float
    }

    public static func beat(_ kind: Kind, age: Float, duration: Int, airborne: Bool, sourceSide: Float,
                            reducedMotion: Bool) -> Beat {
        let progress = age / Float(max(1, duration))
        guard progress >= 0, progress < 1, !reducedMotion else { return .rest }
        let falloff = 1 - smooth(progress)
        let rebound = sin(.pi * min(1, progress * 1.40)) * (1 - progress)
        switch kind {
        case .clone:
            let rise = airborne ? 0.35 * falloff + 0.93 * rebound : -0.20 * falloff + 0.13 * rebound
            return .init(rise: rise, depth: airborne ? 0.68 * falloff + 0.25 * rebound : 0,
                         lean: -0.11 * falloff + 0.21 * rebound,
                         stretch: airborne ? 0.11 * falloff + 0.13 * rebound : -0.09 * falloff)
        case .infection:
            let rise = airborne ? 0.23 * falloff + 0.82 * rebound : -0.19 * falloff + 0.12 * rebound
            let side = max(-1, min(1, sourceSide))
            return .init(rise: rise, depth: airborne ? 0.38 * rebound : 0,
                         lean: side * (0.22 * falloff - 0.24 * rebound),
                         stretch: airborne ? 0.13 * rebound - 0.07 * falloff : -0.08 * falloff)
        }
    }

    public static func shamble(phase: Float, nearFootDrags: Bool, reducedMotion: Bool) -> Shamble {
        let side: Float = nearFootDrags ? 1 : -1
        let swing: Float = reducedMotion ? 0 : sin(phase)
        let step: Float = reducedMotion ? 0 : cos(phase) * side
        return Shamble(drop: -0.18 + 0.075 * abs(swing), lean: -0.25 - 0.093 * step,
                       bank: 0.06 * side + 0.12 * swing, headTilt: -0.17 * side + 0.15 * step,
                       nearGrip: [1.27 + 0.22 * swing, 1.65 - 0.23 * side + 0.23 * step, 1.31],
                       farGrip: [1.18 - 0.19 * swing, 1.63 + 0.23 * side - 0.21 * step, -1.27],
                       nearLift: nearFootDrags ? 0.34 : 0.64, farLift: nearFootDrags ? 0.64 : 0.34)
    }

    public static func trace(_ kind: Kind, age: Float, duration: Int, reducedMotion: Bool) -> Trace {
        let progress = min(1, max(0, age / Float(max(1, duration))))
        let clone = kind == .clone
        if reducedMotion {
            return .init(radius: clone ? 2.5 : 2.02, lift: 0, turn: 0, separation: 1.15,
                         opacity: progress < 1 ? 0.78 : 0)
        }
        let swell = sin(.pi * progress)
        let opacity = 0.91 * (1 - smooth(max(0, (progress - 0.40) / 0.60)))
        return .init(radius: (clone ? 1.58 : 1.39) + (clone ? 2.14 : 1.55) * smooth(progress),
                     lift: (clone ? 0.72 : 0.46) * swell, turn: 0.48 * progress,
                     separation: 0.58 + 1.34 * swell, opacity: opacity)
    }

    private static func smooth(_ value: Float) -> Float { value * value * (3 - 2 * value) }
}
