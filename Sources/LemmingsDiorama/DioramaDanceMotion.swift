import Foundation
import simd

public struct DioramaDanceMotion: Equatable, Sendable {
    public enum Tribe: Int, CaseIterable, Sendable {
        case classic, beach, cavelems, circus, egyptian, highland, medieval, outdoor, polar, shadow, space, sports
    }

    public enum Role: Sendable { case leader, follower }

    public struct Foot: Equatable, Sendable {
        public let offset: Float
        public let depth: Float
        public let lift: Float
        public let pitch: Float
    }

    public let nearGrip: SIMD3<Float>
    public let farGrip: SIMD3<Float>
    public let nearFoot: Foot
    public let farFoot: Foot
    public let rise: Float
    public let lean: Float
    public let bank: Float
    public let twist: Float
    public let depth: Float

    public static func sample(tribe: Tribe, role: Role, frame: Float, period: Int,
                              reducedMotion: Bool = false) -> Self {
        let pair = routines[tribe.rawValue]
        let leads = role == .leader
        let routine = leads ? pair.leader : pair.follower
        let clock = max(0, frame) / Float(max(1, period))
        let progress = clock - floor(clock)
        let cueTime = progress * Float(routine.cues.count)
        let index = min(routine.cues.count - 1, Int(cueTime))
        let first = routine.cues[index]
        let second = routine.cues[(index + 1) % routine.cues.count]
        let mix = ease(cueTime - Float(index))
        let arriving = ease(frame / (leads ? 2 : 3))
        let follow = reducedMotion ? 0 : arriving
        let handRange = reducedMotion ? 0.47 : 0.66 + 0.34 * arriving
        let near = hand(first.near, second.near, rest: leads ? .call : .chest, side: 1, mix: mix, range: handRange)
        let far = hand(first.far, second.far, rest: leads ? .open : .hip, side: -1, mix: mix, range: handRange)

        let stepTime = progress * Float(routine.steps * 2)
        let piece = floor(stepTime)
        let phase = stepTime - piece
        let arc = max(0, sin(.pi * phase)) * follow
        let nearSteps = Int(piece).isMultiple(of: 2)
        let sway = sin(progress * 2 * .pi * Float(routine.steps)) * follow
        let height = first.height + (second.height - first.height) * mix
        let lean = first.lean + (second.lean - first.lean) * mix
        return .init(nearGrip: near, farGrip: far,
                     nearFoot: foot(side: 1, arc: nearSteps ? arc : 0, phase: phase, routine: routine),
                     farFoot: foot(side: -1, arc: nearSteps ? 0 : arc, phase: phase, routine: routine),
                     rise: height * (reducedMotion ? 0.22 : 1) + 0.09 * arc - 0.12 * (1 - arriving),
                     lean: lean * (reducedMotion ? 0.36 : 1), bank: (leads ? 0.17 : 0.12) * sway,
                     twist: (leads ? 0.25 : 0.18) * sway, depth: min(0.24, routine.reach * 0.23) * sway)
    }

    private static func foot(side: Float, arc: Float, phase: Float, routine: Routine) -> Foot {
        .init(offset: side * (0.34 + routine.reach * arc), depth: side * (0.74 + 0.18 * arc),
              lift: routine.lift * arc, pitch: side * 0.25 * arc * cos(.pi * phase))
    }

    private static func hand(_ from: Hand, _ to: Hand, rest: Hand, side: Float, mix: Float,
                             range: Float) -> SIMD3<Float> {
        let neutral = rest.point(on: side)
        let start = from.point(on: side)
        let target = start + (to.point(on: side) - start) * mix
        return neutral + (target - neutral) * range
    }

    private static func ease(_ value: Float) -> Float {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private enum Hand: Sendable {
        case hip, low, chest, clap, high, open, call, reach, back, salute, tuck

        func point(on side: Float) -> SIMD3<Float> {
            let point: SIMD3<Float> = switch self {
            case .hip: [0.23, 1.12, 0.89]
            case .low: [0.94, 0.81, 1.14]
            case .chest: [1.20, 1.82, 0.83]
            case .clap: [1.48, 2.17, 0.17]
            case .high: [0.54, 3.53, 1.34]
            case .open: [0.35, 2.18, 2.06]
            case .call: [1.19, 2.62, 1.26]
            case .reach: [1.70, 1.95, 1.07]
            case .back: [-0.45, 1.46, 1.27]
            case .salute: [1.01, 2.82, 0.75]
            case .tuck: [0.93, 2.34, 0.42]
            }
            return [point.x, point.y, point.z * side]
        }
    }

    private struct Cue: Sendable {
        let near: Hand
        let far: Hand
        let height: Float
        let lean: Float

        init(_ near: Hand, _ far: Hand, _ height: Float = 0, _ lean: Float = 0) {
            self.near = near
            self.far = far
            self.height = height
            self.lean = lean
        }
    }

    private struct Routine: Sendable {
        let cues: [Cue]
        let steps: Int
        let reach: Float
        let lift: Float

        init(_ cues: [Cue], steps: Int, reach: Float, lift: Float) {
            self.cues = cues
            self.steps = steps
            self.reach = reach
            self.lift = lift
        }
    }

    private struct Pair: Sendable {
        let leader: Routine
        let follower: Routine
    }

    private static let routines: [Pair] = [
        // Classic
        .init(leader: .init([.init(.call, .open), .init(.clap, .clap, 0.18), .init(.open, .high, 0.03), .init(.clap, .clap, -0.17)],
                            steps: 2, reach: 0.43, lift: 0.69),
              follower: .init([.init(.chest, .back), .init(.clap, .clap, 0.12), .init(.hip, .call), .init(.open, .chest),
                               .init(.clap, .clap, -0.14), .init(.low, .low, -0.18), .init(.high, .chest),
                               .init(.salute, .hip, 0.13), .init(.chest, .open), .init(.clap, .clap, 0.06)],
                              steps: 5, reach: 0.61, lift: 0.52)),
        // Beach
        .init(leader: .init([.init(.high, .low, 0.12), .init(.salute, .open, -0.08),
                             .init(.low, .high, 0.09), .init(.open, .salute, -0.10)], steps: 1, reach: 0.71, lift: 0.57),
              follower: .init([.init(.reach, .back, 0, -0.17), .init(.hip, .open, 0.16),
                               .init(.back, .reach, 0, 0.15), .init(.open, .hip, -0.09)], steps: 2, reach: 0.77, lift: 0.43)),
        // Cavelems
        .init(leader: .init([.init(.high, .high, 0.22), .init(.low, .low, -0.36, -0.32),
                             .init(.open, .open, -0.18), .init(.call, .call, 0.06)], steps: 1, reach: 0.46, lift: 0.80),
              follower: .init([.init(.tuck, .tuck, -0.20), .init(.reach, .low, -0.30, -0.22),
                               .init(.chest, .open, 0.03), .init(.low, .reach, -0.23, -0.13)], steps: 2, reach: 0.51, lift: 0.65)),
        // Circus
        .init(leader: .init([.init(.low, .low, -0.24), .init(.high, .open, 0.22, 0.12),
                             .init(.high, .high, 0.24), .init(.open, .high, -0.05, -0.15)], steps: 1, reach: 0.58, lift: 0.85),
              follower: .init([.init(.salute, .back), .init(.open, .open, 0.18), .init(.chest, .high), .init(.low, .low, -0.15),
                               .init(.back, .salute), .init(.high, .chest, 0.18), .init(.clap, .clap), .init(.open, .low)],
                              steps: 4, reach: 0.56, lift: 0.70)),
        // Egyptian
        .init(leader: .init([.init(.salute, .reach, 0.05, 0.08), .init(.reach, .tuck, -0.12),
                             .init(.tuck, .salute, 0.08, -0.08), .init(.salute, .hip)], steps: 1, reach: 0.32, lift: 0.42),
              follower: .init([.init(.hip, .call, 0.07), .init(.tuck, .open, -0.06),
                               .init(.call, .hip, 0.07), .init(.open, .tuck, -0.06)], steps: 2, reach: 0.34, lift: 0.37)),
        // Highland
        .init(leader: .init([.init(.high, .hip, 0.19), .init(.hip, .salute, -0.10),
                             .init(.call, .high, 0.21), .init(.back, .hip, -0.09)], steps: 2, reach: 0.64, lift: 0.84),
              follower: .init([.init(.open, .chest, 0.12), .init(.hip, .hip, -0.10),
                               .init(.chest, .open, 0.14), .init(.chest, .chest, -0.15)], steps: 2, reach: 0.59, lift: 0.71)),
        // Medieval
        .init(leader: .init([.init(.tuck, .back, -0.33, -0.40), .init(.low, .open, -0.16, -0.20),
                             .init(.salute, .open, 0.11), .init(.call, .back, -0.10, 0.06)], steps: 1, reach: 0.26, lift: 0.32),
              follower: .init([.init(.hip, .hip), .init(.tuck, .low, -0.30, -0.16), .init(.open, .open, 0.12),
                               .init(.hip, .salute), .init(.low, .tuck, -0.24, -0.10), .init(.chest, .chest, 0.08)],
                              steps: 3, reach: 0.38, lift: 0.41)),
        // Outdoor
        .init(leader: .init([.init(.open, .open, 0.09), .init(.reach, .high, -0.08, -0.24),
                             .init(.call, .call, 0.07), .init(.high, .reach, -0.08, 0.20)], steps: 2, reach: 0.84, lift: 0.60),
              follower: .init([.init(.open, .hip, 0, 0.21), .init(.low, .chest, -0.15),
                               .init(.hip, .open, 0.05, -0.23), .init(.chest, .low, -0.12)], steps: 2, reach: 0.72, lift: 0.46)),
        // Polar
        .init(leader: .init([.init(.tuck, .tuck, -0.32), .init(.open, .call, 0.03),
                             .init(.tuck, .chest, -0.22, -0.11), .init(.call, .open, 0.13)], steps: 2, reach: 0.27, lift: 0.49),
              follower: .init([.init(.tuck, .chest, -0.24), .init(.chest, .tuck, -0.18, 0.10),
                               .init(.hip, .tuck, -0.08), .init(.tuck, .hip, -0.21, -0.12)], steps: 2, reach: 0.22, lift: 0.29)),
        // Shadow
        .init(leader: .init([.init(.salute, .tuck, -0.16), .init(.reach, .back, -0.23, -0.31),
                             .init(.tuck, .salute, 0), .init(.back, .call, -0.17, 0.13)], steps: 1, reach: 0.67, lift: 0.36),
              follower: .init([.init(.back, .low, -0.26, -0.22), .init(.tuck, .reach, -0.10),
                               .init(.low, .back, -0.22, -0.11), .init(.reach, .tuck, -0.08)], steps: 2, reach: 0.65, lift: 0.32)),
        // Space
        .init(leader: .init([.init(.call, .high, 0.14, 0.16), .init(.open, .open, 0.20),
                             .init(.high, .call, 0.11, -0.16), .init(.low, .low, -0.17)], steps: 1, reach: 0.70, lift: 0.83),
              follower: .init([.init(.open, .reach, 0.16), .init(.reach, .back, 0.13, 0.12),
                               .init(.call, .call, -0.14), .init(.back, .open, 0.13, -0.12)], steps: 1, reach: 0.62, lift: 0.76)),
        // Sports
        .init(leader: .init([.init(.reach, .hip, 0.10, -0.21), .init(.low, .high, -0.08),
                             .init(.hip, .reach, 0.10, -0.28), .init(.high, .low, 0.04)], steps: 2, reach: 0.52, lift: 0.82),
              follower: .init([.init(.low, .chest, -0.07), .init(.chest, .back, 0.14, -0.11),
                               .init(.back, .chest, -0.08), .init(.chest, .low, 0.12, -0.18)], steps: 2, reach: 0.54, lift: 0.68))
    ]
}
