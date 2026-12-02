import Foundation

public struct DioramaPuppetExpression: Equatable, Sendable {
    public enum Mood: Sendable { case curious, watchful, working, delighted, worried }
    public enum Mouth: Hashable, Sendable { case smile, concentrate, grin, gasp }

    public struct Brow: Equatable, Sendable {
        public let height: Float
        public let innerLift: Float
        public let arch: Float
        public let asymmetry: Float
    }

    public let openness: Float
    public let pupil: Float
    public let gaze: SIMD2<Float>
    public let mouth: Mouth
    public let brow: Brow

    public static func sample(id: Int, time: Float, mood: Mood, fear: Float,
                              animated: Bool, social: DioramaPuppetCompany.Look = .rest) -> DioramaPuppetExpression {
        let seed = UInt64(truncatingIfNeeded: id) &* 0x9E37_79B9_7F4A_7C15
        let temperament = Float((seed >> 16) & 255) / 255
        let blinkPeriod = 2.85 + temperament * 1.6
        let blinkClock = time + temperament * blinkPeriod
        let blinkPhase = blinkClock - floor(blinkClock / blinkPeriod) * blinkPeriod
        let blink = animated ? max(0, 1 - abs(blinkPhase - 0.076) / 0.076) : 0
        let glance = animated ? sin(time * (1.32 + temperament) + temperament * 14) : 0

        let base: (openness: Float, pupil: Float, gaze: SIMD2<Float>, mouth: Mouth)
        let brow: SIMD3<Float>
        switch mood {
        case .curious:
            base = (0.98 + 0.07 * temperament, 0.50, [0.12 + glance * 0.47, 0.16 * glance], .smile)
            brow = [0.803, 0.008, 0.019]
        case .watchful:
            base = (1.13, 0.43, [0.20 + 0.16 * glance, 0.15], .concentrate)
            brow = [0.821, 0.012, 0.016]
        case .working:
            base = (0.82, 0.48, [0.17 + 0.09 * glance, -0.49], .concentrate)
            brow = [0.776, -0.019, 0.009]
        case .delighted:
            base = (0.91, 0.54, [0.25 + 0.16 * glance, 0.37], .grin)
            brow = [0.807, 0.012, 0.030]
        case .worried:
            base = (1.09, 0.52, [0.10, -0.42], .concentrate)
            brow = [0.824, 0.029, 0.022]
        }

        let alarm = min(1, max(0, fear))
        let dilation = min(1, alarm / 0.90)
        let openness = (base.openness + (1.25 - base.openness) * alarm)
            * (1 - 0.98 * blink * (1 - alarm))
        let company = base.gaze + (social.gaze - base.gaze) * (animated ? social.amount : 0)
        let look = company + (SIMD2<Float>(0, -0.40) - company) * alarm
        let browPose = brow + (SIMD3<Float>(0.855, 0.048, 0.026) - brow) * alarm
        let asymmetry = (glance * 0.009 + social.amount * social.gaze.x * 0.028) * (1 - alarm)
        return .init(openness: openness,
                     pupil: base.pupil + (1 - base.pupil) * dilation,
                     gaze: look * (1 - dilation),
                     mouth: alarm > 0.56 ? .gasp : base.mouth,
                     brow: .init(height: browPose.x, innerLift: browPose.y,
                                 arch: browPose.z, asymmetry: asymmetry))
    }

    public static func fearForDrop(_ depth: Int?, falling: Bool, alreadyFallen: Int = 0) -> Float {
        if falling {
            guard depth != nil || alreadyFallen > 0 else { return 0.32 }
            let total = (depth ?? 0) + alreadyFallen
            return min(1, max(0.26, Float(total - 5) / 16 + 0.09))
        }
        return min(0.85, max(0, Float((depth ?? 0) - 8) / 19))
    }
}

public struct DioramaPuppetReaction: Sendable {
    public let brace: Float
    public let tuck: Float
    public let release: Float
    public let height: Float
    public let lean: Float
    public let shoulder: Float

    public static func sample(alarm: Float, falling: Bool, reliefAge: Float,
                              reliefStrength: Float) -> DioramaPuppetReaction {
        let brace = expressionEase(0.24, 0.91, alarm)
        let release = reliefStrength * expressionEase(0.07, 0.25, reliefAge)
            * (1 - expressionEase(0.42, 0.89, reliefAge)) * (1 - brace)
        return .init(brace: brace, tuck: falling ? brace : 0, release: release,
                     height: (falling ? -0.53 : -0.67) * brace + 0.37 * release,
                     lean: (falling ? 0.30 : 0.48) * brace - 0.12 * release,
                     shoulder: 0.40 * brace - 0.25 * release)
    }
}

public enum DioramaPuppetCompany {
    public struct Member: Sendable {
        public let id: Int
        public let point: SIMD2<Float>
        public let available: Bool

        public init(id: Int, point: SIMD2<Float>, available: Bool = true) {
            self.id = id
            self.point = point
            self.available = available
        }
    }

    public struct Look: Sendable {
        public let yaw: Float
        public let nod: Float
        public let gaze: SIMD2<Float>
        public let amount: Float

        public static let rest = Look(yaw: 0, nod: 0, gaze: .zero, amount: 0)

        public func interpolated(to next: Look, weight: Float) -> Look {
            .init(yaw: yaw + (next.yaw - yaw) * weight, nod: nod + (next.nod - nod) * weight,
                  gaze: gaze + (next.gaze - gaze) * weight, amount: amount + (next.amount - amount) * weight)
        }
    }

    public struct Contact: Equatable, Sendable {
        public let other: Int
        private let delta: SIMD2<Float>

        fileprivate init(other: Int, delta: SIMD2<Float>) {
            self.other = other
            self.delta = delta
        }

        public func pose(for id: Int, facing: Float, time: Float) -> Look {
            let first = UInt64(truncatingIfNeeded: min(id, other))
            let second = UInt64(truncatingIfNeeded: max(id, other))
            let seed = (first &* 83) ^ (second &* 173)
            let clock = time + Float(seed % 113) * 0.027 - (id < other ? 0 : 0.11)
            let cycle: Float = 3.15 + Float(seed % 7) * 0.13
            let phase = clock - floor(clock / cycle) * cycle
            let amount = expressionEase(0, 0.18, phase) * (1 - expressionEase(0.54, 0.88, phase))
            let behind = delta.x * facing < 0
            let pitch = min(0.38, max(-0.38, delta.y / 12))
            return .init(yaw: -facing * (behind ? 1.79 : 0.39) * amount,
                         nod: (pitch * 0.5 + 0.06) * amount,
                         gaze: [facing * (behind ? 0.76 : -0.53), pitch],
                         amount: amount)
        }
    }

    public static func contacts(for actors: [Member], footing: DioramaFooting? = nil) -> [Int: Contact] {
        let ordered = actors.filter(\.available).sorted {
            $0.point.x == $1.point.x ? $0.id < $1.id : $0.point.x < $1.point.x
        }
        var nearest: [Int: Contact] = [:]
        for (index, actor) in ordered.enumerated() {
            var best = Float.infinity
            let nearby = max(0, index - 12)..<min(ordered.count, index + 13)
            for candidateIndex in nearby where candidateIndex != index {
                let candidate = ordered[candidateIndex]
                let delta = candidate.point - actor.point
                let cost = abs(delta.x) + abs(delta.y) * 2.5
                guard (4...18).contains(abs(delta.x)), abs(delta.y) <= 4.5, cost < best else { continue }
                let eyeOffset = SIMD2<Float>(0, 6)
                if footing?.clearSight(from: actor.point + eyeOffset, to: candidate.point + eyeOffset) == false {
                    continue
                }
                best = cost
                nearest[actor.id] = Contact(other: candidate.id, delta: delta)
            }
        }
        return nearest.filter { id, contact in nearest[contact.other]?.other == id }
    }
}

private func expressionEase(_ start: Float, _ end: Float, _ value: Float) -> Float {
    let t = min(1, max(0, (value - start) / (end - start)))
    return t * t * (3 - 2 * t)
}
