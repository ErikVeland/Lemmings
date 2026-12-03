import Foundation

public enum DioramaMechanismMotion {
    public struct Rider: Equatable, Sendable {
        public let lift: Float
        public let depth: Float
        public let stretch: Float
        public let lean: Float
        public let tuck: Float
        public let release: Float

        public static let rest = Self(lift: 0, depth: 0, stretch: 0, lean: 0, tuck: 0, release: 0)
    }

    public static func padFlex(frame: Float, frames: Int, impactDepth: Float, impulse: Int,
                               reducedMotion: Bool = false) -> Float {
        let phase = unit(frame / Float(max(1, frames)))
        guard phase < 1 else { return 0 }
        let depth = min(3.1, max(0, impactDepth))
        let amplitude = depth + 0.16 + 0.11 * Float(min(6, max(0, impulse)))
        if reducedMotion { return min(0.64, amplitude * 0.35) }
        let spring = cos(2.15 * .pi * phase)
        let remaining = 1 - phase
        return amplitude * spring * remaining * remaining
    }

    public static func launcherRecoil(age: Float, reducedMotion: Bool = false) -> Float {
        guard age >= 0, age < 4 else { return 0 }
        if reducedMotion { return 0.30 }
        let phase = age / 4
        return (1 - phase) * (1 - phase) * cos(1.45 * .pi * phase)
    }

    public static let valveLeverLength: Float = 1.72

    public static func valveAngle(powered: Bool, frame: Float?, reducedMotion: Bool = false) -> Float {
        let stop: Float = powered ? -0.76 : 0.76
        guard !reducedMotion, let frame else { return stop }
        let turn = ease(frame / 6)
        let rebound = sin(.pi * unit((frame - 5.0) / 3.0)) * 0.15
        return stop * (2 * turn - 1 + rebound)
    }

    public static func valveTip(angle: Float) -> SIMD2<Float> {
        [-sin(angle) * valveLeverLength, cos(angle) * valveLeverLength]
    }

    public static func rider(age: Float, impulse: Int, rising: Bool, tumbles: Bool,
                             reducedMotion: Bool = false) -> Rider {
        guard !reducedMotion, age >= 0, age < 8 else { return .rest }
        let power = 0.45 + 0.55 * unit(Float(impulse) / 8)
        let compression = (1 - ease(age / 1.15)) * power
        let fade = 1 - ease(age / 8)
        let release = ease((age - 0.4) / 1.55) * fade * power * (rising ? 1 : 0.48)
        let rotation = tumbles ? sin(age * 0.66) * fade * 0.82 : 0
        return .init(lift: 0.72 * release - 0.32 * compression, depth: 0.48 * release,
                     stretch: 0.26 * release - 0.25 * compression,
                     lean: rotation - 0.29 * release + 0.22 * compression,
                     tuck: min(1, compression + 0.58 * abs(rotation)), release: release)
    }

    private static func ease(_ phase: Float) -> Float {
        let t = unit(phase)
        return t * t * (3 - 2 * t)
    }

    private static func unit(_ value: Float) -> Float { min(1, max(0, value)) }
}
