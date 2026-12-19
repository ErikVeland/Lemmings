import Foundation

public enum DioramaHazardMotion {
    public struct Water: Equatable, Sendable {
        public let lift: Float
        public let offsetDepth: Float
    }

    public struct Flame: Equatable, Sendable {
        public let height: Float
        public let tilt: Float
    }

    public enum Impact: String, Sendable {
        case waterEntry, waterExit, waterDistress, fire

        public var duration: Float {
            switch self {
            case .waterEntry: 0.54
            case .waterExit: 0.36
            case .waterDistress: 0.32
            case .fire: 0.46
            }
        }
    }

    public struct Burst: Equatable, Sendable {
        public let radius: Float
        public let height: Float
        public let drift: Float
        public let opacity: Float
    }

    public struct Reaction: Equatable, Sendable {
        public let lift: Float
        public let lean: Float
        public let stretch: Float
        public static let rest = Self(lift: 0, lean: 0, stretch: 0)
    }

    public static func water(time: Float, phase: Float, reducedMotion: Bool = false) -> Water {
        guard !reducedMotion else { return Water(lift: 0, offsetDepth: 0) }
        let cycle = time * 5.4 + phase
        return Water(lift: 0.28 * sin(cycle), offsetDepth: 0.64 * cos(cycle))
    }

    public static func flame(time: Float, phase: Float, reducedMotion: Bool) -> Flame {
        guard !reducedMotion else { return Flame(height: 0.83, tilt: 0) }
        let cycle = time * 9.2 + phase
        let pulse = 0.72 * sin(cycle) + 0.28 * sin(1.67 * cycle + 0.84)
        return Flame(height: 0.83 + 0.16 * pulse, tilt: 0.15 * sin(0.77 * cycle))
    }

    public static func burst(_ impact: Impact, age: Float, fallDistance: Int, reducedMotion: Bool) -> Burst? {
        guard age >= 0, age < impact.duration else { return nil }
        let progress = age / impact.duration
        let fade = 1 - progress
        if reducedMotion { return Burst(radius: 1.38, height: 0, drift: 0, opacity: 0.79 * fade) }
        let arc = 4 * progress * fade
        let growth = 1 - fade * fade
        let drop = impactForce(fallDistance)
        switch impact {
        case .waterEntry:
            return Burst(radius: 0.97 + 3.7 * drop * growth, height: 0.46 + 4.25 * drop * arc,
                         drift: progress * 0.35, opacity: sqrt(fade) * 0.91)
        case .waterExit:
            return Burst(radius: 0.78 + 2.66 * growth, height: 0.35 + 2.2 * arc,
                         drift: -2.3 * growth, opacity: 0.85 * fade)
        case .waterDistress:
            return Burst(radius: 0.70 + 1.84 * growth, height: 0.28 + 1.25 * arc,
                         drift: 0, opacity: 0.67 * fade)
        case .fire:
            return Burst(radius: 1.33 + 3.7 * growth, height: 1.15 + 7.1 * progress,
                         drift: progress * 1.6, opacity: 0.93 * fade * fade)
        }
    }

    public static func reaction(_ impact: Impact, age: Float, fallDistance: Int, reducedMotion: Bool) -> Reaction {
        guard !reducedMotion, age >= 0, age < 0.22 else { return .rest }
        let time = age / 0.22
        let decay = (1 - time) * (1 - time)
        let bounce = sin(time * 2 * .pi) * decay
        switch impact {
        case .waterEntry:
            let force = impactForce(fallDistance)
            return Reaction(lift: force * (-0.48 * decay + 0.36 * bounce), lean: -0.21 * force * decay,
                            stretch: force * (-0.10 * decay + 0.057 * bounce))
        case .waterExit:
            return Reaction(lift: 0.24 * decay + 0.29 * bounce, lean: -0.26 * decay, stretch: 0.09 * decay)
        case .waterDistress:
            return Reaction(lift: 0.24 * bounce, lean: 0.18 * decay, stretch: -0.071 * decay)
        case .fire:
            return Reaction(lift: 0.42 * decay, lean: 0.31 * decay, stretch: 0.14 * decay)
        }
    }

    private static func impactForce(_ fallDistance: Int) -> Float {
        1 + min(1, Float(max(0, fallDistance)) / 45)
    }
}
