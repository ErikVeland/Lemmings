import Foundation

public enum DioramaBlockerMotion {
    public struct Post: Equatable, Sendable {
        public let nearGrip: SIMD3<Float>
        public let farGrip: SIMD3<Float>
        public let rise: Float
        public let lean: Float
        public let look: Float
    }

    public struct Turn: Equatable, Sendable {
        public let rise: Float
        public let depth: Float
        public let stretch: Float
        public let lean: Float
        public let armSweep: Float
        public let plant: Float

        public static let rest = Self(rise: 0, depth: 0, stretch: 0, lean: 0, armSweep: 0, plant: 0)
    }

    public static func post(frame: Float, nearTurn: Float?, farTurn: Float?, reducedMotion: Bool) -> Post {
        let near = reducedMotion ? 0 : decay(nearTurn, length: 3.5)
        let far = reducedMotion ? 0 : decay(farTurn, length: 3.5)
        let breath = reducedMotion ? 0 : 0.032 * sin(frame * .pi / 8)
        return .init(nearGrip: [1.64 + 0.09 * near, 1.86 + 0.62 * near, 1.27],
                     farGrip: [-1.14 - 0.07 * far, 1.81 + 0.60 * far, -1.23],
                     rise: -0.12 - 0.08 * max(near, far) + breath,
                     lean: 0.072 * (far - near), look: 0.24 * (near - far))
    }

    public static func turn(age: Float, duration: Float, airborne: Bool, reducedMotion: Bool) -> Turn {
        guard age >= 0, age < duration else { return .rest }
        let plant: Float = airborne ? 0 : decay(age, length: 1)
        if reducedMotion { return .init(rise: 0, depth: 0, stretch: 0, lean: 0, armSweep: 0, plant: plant) }
        let brace = decay(age, length: 1.45)
        let spring = sin(.pi * unit((age - 0.4) / max(0.01, duration - 0.4)))
        return .init(rise: airborne ? 0.32 * spring - 0.10 * brace : 0.095 * spring - 0.20 * brace,
                     depth: spring * (airborne ? 0.37 : 0.07),
                     stretch: airborne ? 0.13 * spring - 0.065 * brace : 0.025 * spring - 0.10 * brace,
                     lean: airborne ? 0.29 * brace - 0.14 * spring : 0.16 * brace - 0.06 * spring,
                     armSweep: max(brace, spring) * (airborne ? 0.80 : 0.34), plant: plant)
    }

    private static func decay(_ age: Float?, length: Float) -> Float {
        guard let age, age >= 0 else { return 0 }
        let time = unit(age / length)
        return 1 - time * time * (3 - 2 * time)
    }

    private static func unit(_ value: Float) -> Float { max(0, min(1, value)) }
}
