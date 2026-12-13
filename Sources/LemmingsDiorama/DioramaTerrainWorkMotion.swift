import Foundation
import simd

public struct DioramaTerrainWorkMotion: Sendable {
    public enum Engine: Equatable, Sendable { case classic, tribes, neoLemmix }

    public enum Action: String, Sendable {
        case building, platforming, stacking, planting, bashing, mining, fencing, scooping, stomping, twisting
        case clubBashing = "clubbashing"
    }

    public enum Tool: String, Sendable {
        case brick, block, seed, mallet, pick, blade, scoop, club, auger

        public var material: Bool { self == .brick || self == .block || self == .seed }
    }

    public enum Contact: Sendable { case cut, place, steel }

    public struct Foot: Equatable, Sendable {
        public let stride: Float
        public let lift: Float
    }

    public struct ToolAim: Sendable {
        public let direction: SIMD3<Float>
        public let length: Float
        public let scale: Float

        public init(from start: SIMD3<Float>, toward contact: SIMD3<Float>, restLength: Float, reach: ClosedRange<Float>) {
            let travel = contact - start
            let distance = simd_length(travel)
            direction = distance > 0.001 ? travel / distance : [1, 0, 0]
            length = min(reach.upperBound, max(reach.lowerBound, distance))
            scale = length / restLength
        }
    }

    public let tool: Tool?
    public let nearGrip: SIMD3<Float>
    public let farGrip: SIMD3<Float>
    public let nearFoot: Foot
    public let farFoot: Foot
    public let aim: SIMD3<Float>
    public let lean: Float
    public let crouch: Float
    public let depth: Float
    public let twist: Float
    public let bitTurn: Float

    public struct Track: Equatable, Sendable {
        public let action: Action
        public let engine: Engine

        public init(_ action: Action, engine: Engine) {
            self.action = action
            self.engine = engine
        }

        private struct Cycle {
            let window: ClosedRange<Float>
            let length: Int
        }

        private func cycle(for frame: Float) -> (time: Float, cycle: Cycle) {
            let cycle: Cycle
            let time: Float
            switch action {
            case .platforming where engine == .tribes:
                if frame >= 22 {
                    cycle = .init(window: 6...6, length: 16)
                    time = frame - 22
                } else {
                    cycle = .init(window: 10...10, length: 22)
                    time = frame
                }
            default:
                cycle = switch action {
                case .building, .platforming: .init(window: 9...9, length: 16)
                case .stacking: .init(window: 7...7, length: engine == .tribes ? 16 : 8)
                case .planting: .init(window: 22...29, length: 30)
                case .bashing: .init(window: 2...5, length: 16)
                case .mining: .init(window: 1...2, length: 24)
                case .fencing: .init(window: engine == .tribes ? 8...8 : 2...5, length: 16)
                case .scooping: .init(window: 1...6, length: 20)
                case .clubBashing: .init(window: 3...9, length: 32)
                case .stomping: .init(window: 7...7, length: 8)
                case .twisting: .init(window: 0...15, length: 16)
                }
                time = frame
            }
            let length = Float(cycle.length)
            return (time - floor(time / length) * length, cycle)
        }

        public func frame(from: Int, to: Int, fraction: Float) -> Float {
            let amount = min(1, max(0, fraction))
            let wraps = action == .platforming && engine == .tribes
                ? from == 37 && to == 22
                : to == 0 && (from + 1) % cycle(for: Float(from)).cycle.length == 0
            if amount < 1 && (to == from + 1 || wraps) { return Float(from) + amount }
            return Float(to)
        }

        public func sample(frame: Float, contact: Contact? = nil, fractionAfterContact: Float = 0,
                           reducedMotion: Bool = false) -> DioramaTerrainWorkMotion {
            let (time, cycle) = cycle(for: frame)
            if action == .stomping {
                return stomp(time: time, contact: contact, reducedMotion: reducedMotion)
            }
            switch action {
            case .building, .platforming, .stacking, .planting:
                return placement(time: time, cycle: cycle, contact: contact, reducedMotion: reducedMotion)
            default:
                return stroke(time: time, cycle: cycle, contact: contact,
                              fractionAfterContact: fractionAfterContact, reducedMotion: reducedMotion)
            }
        }

        private func placement(time: Float, cycle: Cycle, contact: Contact?, reducedMotion: Bool) -> DioramaTerrainWorkMotion {
            let placeAt = cycle.window.lowerBound
            let work = contact == .place ? 1 : ease((time - placeAt + 3.6) / 3.6) * (1 - ease((time - placeAt) / 3))
            let take = sin(.pi * min(1, time / max(1, placeAt)))
            let material: Tool = switch action {
            case .stacking: .block
            case .planting: .seed
            default: .brick
            }
            let carry = time < placeAt && contact != .place
            let movement = ease((time - placeAt - 2) / 2) * (1 - ease((time - Float(cycle.length) + 2) / 2))
            let handY: Float = switch action {
            case .stacking: 1.49 + 0.86 * work + 0.33 * take
            case .planting: 1.55 - 1.42 * work + 0.44 * take
            case .platforming: 1.42 - 0.82 * work + 0.58 * take
            default: 1.31 - 0.58 * work + 0.63 * take
            }
            let handX = 1.14 + (action == .platforming ? 0.72 : 0.48) * work
            let near = SIMD3<Float>(handX, handY, action == .planting ? 0.77 : 1.16)
            let far = SIMD3<Float>(handX - (action == .planting ? 0.68 : 0), handY, -1.16)
            let knee: Float = action == .planting ? 1.34 : action == .stacking ? 0.60 : 0.43
            let follow: Float = reducedMotion ? 0 : 1
            let step = action == .building || action == .platforming ? movement : 0
            return .init(tool: carry ? material : nil, nearGrip: near, farGrip: far,
                         nearFoot: .init(stride: -0.38 + step * 0.67, lift: step * 0.22 * follow),
                         farFoot: .init(stride: -0.68 - step * 0.43, lift: 0),
                         aim: [1, -0.12, 0], lean: -0.10 - 0.40 * work + 0.13 * take,
                         crouch: knee * work - take * 0.20 * follow, depth: 0.19 * take * follow,
                         twist: 0.28 * take * follow, bitTurn: 0)
        }

        private func stroke(time: Float, cycle: Cycle, contact: Contact?, fractionAfterContact: Float,
                            reducedMotion: Bool) -> DioramaTerrainWorkMotion {
            let start = cycle.window.lowerBound
            let stop = cycle.window.upperBound
            let approach = ease((time - start + 1) / 1)
            let through = 1 - ease((time - stop) / 2.7)
            let hit = contact == nil ? approach * through : 1
            let late = ease((time - Float(cycle.length) + 4) / 4)
            let wind = (1 - hit) * max(late, time < start ? ease(time / max(1, start)) : 0)
            let follow: Float = reducedMotion ? 0 : 1
            let recoilAge = min(1, max(0, fractionAfterContact))
            let recoil: Float = contact == .steel ? (0.29 + 0.20 * sin(recoilAge * .pi * 0.5) * follow) : 0

            let tool: Tool
            let pitch: Float
            let overhand: Float
            let reach: Float
            switch action {
            case .bashing:
                tool = .mallet; pitch = 0.16 - 0.50 * hit + 1.16 * wind; overhand = 1.18; reach = 0.66
            case .mining:
                tool = .pick; pitch = 0.19 - 1.22 * hit + 1.78 * wind; overhand = 1.62; reach = 0.77
            case .fencing:
                tool = .blade; pitch = 0.13 + 0.45 * hit + 0.33 * wind; overhand = 0.62; reach = 1.20
            case .scooping:
                tool = .scoop; pitch = 0.25 - 1.13 * hit; overhand = 0.78; reach = 0.91
            case .clubBashing:
                let arc = ease((time - 2) / 7)
                tool = .club; pitch = 2.54 - 3.16 * arc; overhand = 1.84; reach = 0.87
            default:
                tool = .auger; pitch = -1.18; overhand = 0.32; reach = 0.36
            }
            let wave = sin(time * 2 * .pi / Float(cycle.length))
            let winding = action == .clubBashing ? sin(.pi * ease((time - 1) / 9)) : wind
            let wobble = action == .twisting ? wave : winding
            let toolDepth: Float = action == .clubBashing ? 0.62 : action == .twisting ? 0.35 : 0.26
            let brace: Float = action == .scooping ? 0.95 : action == .mining ? 0.83 : 0.51
            return .init(tool: tool,
                         nearGrip: [0.80 + reach * hit - 0.41 * winding, 1.49 + overhand * winding - 0.53 * hit, 1.25],
                         farGrip: [0.50 + 0.24 * hit, 1.11 + 0.69 * winding, -1.34 - 0.25 * hit],
                         nearFoot: .init(stride: 0.24 + 0.43 * hit, lift: 0),
                         farFoot: .init(stride: -0.91 - 0.22 * wind, lift: 0),
                         aim: [cos(pitch), sin(pitch), toolDepth * wobble * follow],
                         lean: -0.12 - 0.55 * hit + 0.16 * winding + recoil,
                         crouch: brace * hit - 0.35 * winding * follow - 0.22 * recoil,
                         depth: 0.24 * wobble * follow, twist: 0.59 * wobble * follow,
                         bitTurn: action == .twisting ? time * .pi / 8 : 0)
        }

        private func stomp(time: Float, contact: Contact?, reducedMotion: Bool) -> DioramaTerrainWorkMotion {
            let preparation = ease((time - 2) / 3) * (1 - ease((time - 5) / 2))
            let hop: Float = contact == nil ? preparation * (reducedMotion ? 0.32 : 1) : 0
            let impact: Float = contact == nil ? 0 : 1
            return .init(tool: nil, nearGrip: [0.52, 1.46 + 0.91 * hop, 1.52],
                         farGrip: [0.41, 1.38 + 0.87 * hop, -1.57],
                         nearFoot: .init(stride: 0.62, lift: 1.02 * hop),
                         farFoot: .init(stride: -0.49, lift: 0.82 * hop),
                         aim: [0, -1, 0], lean: -0.21 - 0.28 * impact, crouch: 0.81 * impact - 0.52 * hop,
                         depth: 0, twist: 0, bitTurn: 0)
        }

        private func ease(_ value: Float) -> Float {
            let t = max(0, min(1, value))
            return t * t * (3 - 2 * t)
        }
    }
}
