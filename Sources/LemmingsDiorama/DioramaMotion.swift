import Foundation

public enum DioramaTickMotion {
    public static func fraction(seconds: Double, ticksPerSecond: Double, speed: Double) -> Float {
        Float(min(1, max(0, seconds * ticksPerSecond * speed)))
    }

    public static func canBlend(fromTick: Int, toTick: Int, from: SIMD2<Float>, to: SIMD2<Float>,
                                isWarp: Bool = false) -> Bool {
        let travel = to - from
        return !isWarp && toTick - fromTick == 1 && travel.x * travel.x + travel.y * travel.y < 144
    }

    public static func frame(from: Int, to: Int, cycle: Int?, fraction: Float) -> Float {
        let fraction = min(1, max(0, fraction))
        if to == from + 1 { return Float(from) + fraction }
        if let cycle, to == 0, from == cycle - 1 { return fraction - 1 }
        return Float(to)
    }
}

public struct DioramaPuppetAccent: Equatable, Sendable {
    public enum Style: Sendable { case gait, grounded, air, water, contact }

    public let lift: Float
    public let depth: Float
    public let roll: Float
    public let stretch: Float
    public static let rest = Self(lift: 0, depth: 0, roll: 0, stretch: 0)

    public static func sample(_ style: Style, phase: Float, rise: Float, landing: Float,
                              reducedMotion: Bool = false) -> Self {
        guard !reducedMotion, style != .contact else { return .rest }
        let settings = profile(for: style)
        let wave = sin(phase)
        let lift = settings.lift * wave * wave
        return .init(lift: lift, depth: settings.depth * wave, roll: settings.roll * wave,
                     stretch: min(0.22, max(-0.26, (rise + lift) * 0.19 - landing * 0.27)))
    }

    // Tune lift and depth in level cells. Tune roll in radians.
    private static func profile(for style: Style) -> (lift: Float, depth: Float, roll: Float) {
        switch style {
        case .gait: (0.32, 0.23, 0.09)
        case .grounded: (0.18, 0.20, 0.12)
        case .air: (0.41, 0.58, 0.19)
        case .water: (0.11, 0.26, 0.10)
        case .contact: (0, 0, 0)
        }
    }
}

public enum DioramaLandmarkMotion {
    public static func hatchProgress(frame: Float, opening: Range<Int>?, reducedMotion: Bool = false) -> Float {
        guard let opening else { return 1 }
        let elapsed = frame - Float(opening.lowerBound)
        guard elapsed >= 0 else { return 0 }
        guard !reducedMotion, !opening.isEmpty else { return 1 }
        let phase = min(1, elapsed / Float(opening.count))
        let swing = phase * phase * (3 - 2 * phase)
        let spring = max(0, (phase - 0.55) / 0.45)
        return swing + 0.18 * sin(.pi * spring)
    }
}

public enum DioramaGadgetMotion {
    public static func strikeTravel(progress: Float, reducedMotion: Bool = false) -> Float {
        if reducedMotion { return 0.82 }
        return 1 - 0.82 * ease((progress - 0.28) / 0.72)
    }

    public static func shutterAngle(progress: Float, reducedMotion: Bool = false) -> Float {
        if reducedMotion { return .pi / 2 }
        let t = unit(progress)
        return 1.39 + (.pi / 2 - 1.39) * ease(t) + 0.18 * sin(.pi * t) * (1 - t)
    }

    public static func buttonDepth(progress: Float, reducedMotion: Bool = false) -> Float {
        if reducedMotion { return 1 }
        let t = unit(progress)
        return 0.74 + 0.26 * ease(t) + 0.20 * sin(.pi * t) * (1 - t)
    }

    public static func wrenchTurn(frame: Float, reducedMotion: Bool = false) -> Float {
        if reducedMotion { return 0 }
        return 0.42 * sin(2 * .pi * frame / 8)
    }

    private static func ease(_ value: Float) -> Float {
        let t = unit(value)
        return t * t * (3 - 2 * t)
    }

    private static func unit(_ value: Float) -> Float { min(1, max(0, value)) }
}
