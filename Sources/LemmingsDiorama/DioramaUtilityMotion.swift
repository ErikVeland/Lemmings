import Foundation
import simd

public enum DioramaUtilityMotion {
    public struct Footprint: Equatable, Sendable {
        public let minimum: SIMD2<Float>
        public let maximum: SIMD2<Float>

        public var centre: SIMD2<Float> { (minimum + maximum) * 0.5 }
        public var size: SIMD2<Float> { maximum - minimum }
    }

    public struct Reaction: Equatable, Sendable {
        public let press: Float
        public let lift: Float

        public static let rest = Self(press: 0, lift: 0)
    }

    public static func clip(origin: SIMD2<Float>, size: SIMD2<Float>, viewport: SIMD2<Float>) -> Footprint? {
        let minimum = simd_max(.zero, origin)
        let maximum = simd_min(viewport, origin + size)
        guard maximum.x > minimum.x, maximum.y > minimum.y else { return nil }
        return .init(minimum: minimum, maximum: maximum)
    }

    public static func reaction(age: Float, duration: Float, reducedMotion: Bool) -> Reaction {
        guard !reducedMotion, age >= 0, age < duration else { return .rest }
        let exit = min(1, age / 2.6)
        let spring = min(1, max(0, (age - 0.85) / max(0.1, duration - 0.85)))
        return .init(press: 1 - exit * exit * (3 - 2 * exit), lift: 0.58 * sin(.pi * spring))
    }

    public static func vane(frame: Float, frames: Int, reducedMotion: Bool) -> Float {
        if reducedMotion { return 0.41 }
        let progress = min(1, max(0, (frame - 1) / Float(max(1, frames - 1))))
        return 0.97 * sin(.pi * progress)
    }

    public static func airflow(at tick: Float, reducedMotion: Bool) -> Float {
        if reducedMotion { return 0.25 }
        let cycle = tick / 16
        return cycle - floor(cycle)
    }
}
