import Foundation

public struct DioramaVaultMotion: Equatable, Sendable {
    public let tilt: Float
    public let crouch: Float
    public let tuck: Float
    public let stretch: Float

    public static func engaged(frame: Float, blocked: Bool = false, reducedMotion: Bool = false) -> Self {
        let load = sin(.pi * unit((frame - 20) / 18))
        let swing = ease((frame - 32) / 22)
        let turn = ease((frame - 39) / 15)
        let recoil: Float = blocked ? 0.38 : 0
        return .init(tilt: turn * (reducedMotion ? 1.48 : 1.99),
                     crouch: 0.53 * load + recoil - 0.34 * swing,
                     tuck: (reducedMotion ? 0.52 : 0.88) * swing,
                     stretch: reducedMotion ? 0 : 0.19 * swing - 0.15 * load - recoil * 0.09)
    }

    public static func release(after frame: Int, age: Float, reducedMotion: Bool = false) -> Self {
        let last = engaged(frame: Float(frame), reducedMotion: reducedMotion)
        let settle = 1 - ease(age / 8)
        let kick = reducedMotion ? 0 : sin(.pi * unit(age / 5))
        return .init(tilt: last.tilt * settle + 0.28 * kick,
                     crouch: last.crouch * settle - 0.38 * kick,
                     tuck: last.tuck * settle, stretch: last.stretch * settle + 0.15 * kick)
    }

    public static func recovery(frame: Float, reducedMotion: Bool = false) -> Self {
        let shrug = sin(.pi * unit(frame / 17))
        return .init(tilt: 0, crouch: (reducedMotion ? 0.12 : 0.27) * shrug + 0.1,
                     tuck: 0, stretch: 0)
    }

    public static func shaftDepth(index: Int, count: Int, frame: Int, reducedMotion: Bool = false) -> Float {
        guard !reducedMotion, index > 0, index < count - 1 else { return 0 }
        let load = sin(.pi * unit((Float(frame) - 21) / 24))
        let curve = sin(.pi * Float(index) / Float(count - 1))
        return (0.46 + 1.13 * load) * curve * curve
    }

    private static func unit(_ value: Float) -> Float { min(1, max(0, value)) }

    private static func ease(_ value: Float) -> Float {
        let t = unit(value)
        return t * t * (3 - 2 * t)
    }
}

public enum DioramaMagnoMotion {
    public struct Step: Equatable, Sendable {
        public let stride: Float
        public let lift: Float
        public let pitch: Float
        public static let planted = Self(stride: 0, lift: 0, pitch: 0)
    }

    public static func angle(for orientation: Int) -> Float {
        switch orientation {
        case 1: -.pi / 2
        case 2: .pi
        case 3: .pi / 2
        case 4: -.pi / 4
        case 5: -3 * .pi / 4
        case 6: 3 * .pi / 4
        case 7: .pi / 4
        default: 0
        }
    }

    public static func step(frame: Int, near: Bool, reducedMotion: Bool = false) -> Step {
        let phase = frame & 7
        guard !reducedMotion, (phase < 4) == near else { return .planted }
        let t = Float(phase & 3) / 4
        let lift = sin(.pi * t)
        return .init(stride: 1.02 * (2 * t - 1) * lift, lift: 0.64 * lift, pitch: 0.29 * lift)
    }
}
