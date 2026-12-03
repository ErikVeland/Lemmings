import Foundation

public struct DioramaCanopyMotion: Equatable, Sendable {
    public struct Shape: Equatable, Sendable {
        public static let radius: Float = 4.4
        public let spread: Float
        public let depth: Float
        public let shaft: Float
        public let tilt: Float
        public let bank: Float
        public let trim: Float

        private var tip: Float { min(1, abs(sin(tilt)) + abs(sin(bank))) }
        public var reach: Float { Self.radius * spread + (shaft + depth + 0.24 * trim) * tip }
        public var height: Float { shaft + 0.24 * trim + Self.radius * spread * tip }

        public func fitted(to clearance: Float) -> Self {
            guard height > 0, height + 0.08 > clearance else { return self }
            let scale = max(0, clearance - 0.08) / height
            return Self(spread: spread * scale, depth: depth * scale, shaft: shaft * scale,
                        tilt: tilt, bank: bank, trim: trim * scale)
        }
    }

    public let shape: Shape
    public let rise: Float
    public let lean: Float
    public let bank: Float
    public let stretch: Float
    public let tuck: Float
    public let sweep: Float
    public let nearGrip: SIMD3<Float>
    public let farGrip: SIMD3<Float>

    public static func sample(frame: Float, opensAt: Int, loop: ClosedRange<Int>?, descent: Float,
                              landingFraction: Float?, reducedMotion: Bool) -> Self {
        let opening = smooth((frame - Float(opensAt)) / 3.6)
        if let landingFraction {
            let fraction = reducedMotion ? 1 : min(1, max(0, landingFraction))
            let fold = smooth((fraction + 0.24) / 1.14)
            let spread = max(0.17, (0.17 + 0.83 * opening) * (1 - 0.83 * fold))
            let shape = Shape(spread: spread, depth: 3.84 - 2.11 * spread, shaft: 4.25 + 1.04 * spread,
                              tilt: -0.12 - 0.37 * fold, bank: 0, trim: 1)
            return Self(shape: shape, rise: -0.22 * (1 - fraction), lean: -0.13 * (1 - fraction), bank: 0,
                        stretch: -0.08 * (1 - fraction), tuck: 0, sweep: 0,
                        nearGrip: [0.86 + 0.45 * fold, 3.04 - 1.56 * fold, 1.30 - 0.11 * fold],
                        farGrip: [0.68 + 0.20 * fold, 1.49 - 0.14 * fold, -1.29])
        }

        let angle = (frame - Float(loop?.lowerBound ?? opensAt)) * 2 * .pi / Float(loop?.count ?? 16)
        let pulse = reducedMotion ? 0 : opening * sin(angle)
        let tug = reducedMotion ? 0 : opening * min(1, max(0, -descent / 1.5))
        let spread = 0.17 + 0.83 * opening + 0.055 * pulse + 0.135 * tug
        let shape = Shape(spread: spread, depth: 3.98 - 2.23 * opening + 0.27 * pulse - 0.37 * tug,
                          shaft: 4.25 + 1.46 * opening + 0.29 * pulse + 0.31 * tug,
                          tilt: reducedMotion ? 0 : -0.14 + 0.22 * pulse + 0.13 * tug,
                          bank: 0.26 * pulse + 0.13 * tug, trim: 1)
        return Self(shape: shape, rise: reducedMotion ? 0 : 0.15 * opening + 0.37 * pulse + 0.73 * tug,
                    lean: reducedMotion ? 0 : -0.14 * opening - 0.20 * pulse + 0.22 * tug,
                    bank: 0.18 * pulse + 0.11 * tug, stretch: 0.06 * pulse + 0.14 * tug,
                    tuck: 0.52 * opening + 0.34 * pulse + 0.85 * tug, sweep: 0.69 * pulse + 0.38 * tug,
                    nearGrip: [0.96 - 0.18 * pulse + 0.27 * tug, 1.91 + 1.13 * opening + 0.23 * tug, 1.13 + 0.16 * opening],
                    farGrip: [0.59 + 0.48 * pulse, 1.50 + 0.69 * tug, -1.29 - 0.45 * abs(pulse)])
    }

    private static func smooth(_ value: Float) -> Float {
        let progress = min(1, max(0, value))
        return progress * progress * (3 - 2 * progress)
    }
}
