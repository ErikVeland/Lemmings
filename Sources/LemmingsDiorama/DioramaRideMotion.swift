import Foundation

public struct DioramaRideMotion: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case ski, skiAir, skates, slip, iceRecovery, roller, rollerAir, wall
    }

    public struct Foot: Equatable, Sendable {
        public let stride: Float
        public let lift: Float
        public let spread: Float
        public let pitch: Float
        public let planted: Bool

        init(_ stride: Float, lift: Float = 0, spread: Float = 0.70, pitch: Float = 0, planted: Bool = true) {
            self.stride = stride
            self.lift = lift
            self.spread = spread
            self.pitch = pitch
            self.planted = planted
        }
    }

    public struct Landing: Sendable {
        public let age: Float
        public let speed: Float

        public init(age: Float, speed: Float) {
            self.age = age
            self.speed = speed
        }

        fileprivate var squash: Float {
            let t = min(1, max(0, age / 7))
            return min(0.87, 0.27 + abs(speed) * 0.11) * (1 - t) * (1 - t)
        }
    }

    public let near: Foot
    public let far: Foot
    public let nearGrip: SIMD3<Float>
    public let farGrip: SIMD3<Float>
    public let crouch: Float
    public let lean: Float
    public let bank: Float
    public let depth: Float
    public let fold: Float
    public let spin: Float

    public static func sample(_ mode: Mode, frame: Int, age: Int, previousFrame: Int? = nil,
                              fraction: Float, velocity: SIMD2<Float> = .zero, landing: Landing? = nil,
                              reducedMotion: Bool = false) -> Self {
        let t = reducedMotion ? 0 : min(1, max(0, fraction))
        let airAge = Float(age) + t
        let phase = (Float(frame) + t) * .pi / 4
        let swing = reducedMotion ? 0 : sin(phase)
        let squash = reducedMotion ? min(0.24, landing?.squash ?? 0) : landing?.squash ?? 0
        switch mode {
        case .ski:
            let steep = min(0.54, max(-0.54, atan2(velocity.y, max(2, abs(velocity.x)))))
            return .init(near: .init(0.25, spread: 0.88, pitch: steep),
                         far: .init(-0.17, spread: 0.88, pitch: steep),
                         nearGrip: [0.99 + 0.24 * swing, 1.27, 1.65],
                         farGrip: [0.80 - 0.21 * swing, 1.34, -1.60],
                         crouch: 0.39 + 0.11 * abs(swing) + squash, lean: -0.35 + steep * 0.31,
                         bank: 0.06 * swing, depth: 0.20 * swing, fold: 0, spin: 0)
        case .skiAir:
            let wave = reducedMotion ? 0 : sin(airAge * 0.53)
            let tuck = 0.56 + 0.35 * abs(wave)
            let trajectory = atan2(velocity.y, max(1.5, abs(velocity.x)))
            let pitch = min(0.87, max(-0.76, trajectory * 0.61 + 0.29 * wave))
            return .init(near: .init(0.76 + tuck * 0.35, lift: tuck * 1.09, spread: 0.90, pitch: pitch, planted: false),
                         far: .init(-0.52, lift: tuck * 0.77 + 0.24, spread: 1.01, pitch: pitch - 0.23 * wave, planted: false),
                         nearGrip: [0.90 + 0.44 * wave, 1.84, 1.75 + 0.23 * wave],
                         farGrip: [0.57 - 0.27 * wave, 1.61 - 0.30 * wave, -1.82],
                         crouch: 0.07 - 0.36 * abs(wave), lean: -0.17 - 0.36 * wave,
                         bank: 0.31 * wave, depth: 1.23 * wave, fold: 0, spin: 0)
        case .skates:
            let stroke = max(0, frame % 9)
            let isNear = frame < 9
            let push: Float = stroke == 8 ? 0 : max(0, sin((Float(stroke) + t) * .pi / 8))
            let edge = reducedMotion ? push * 0.23 : push
            let skater = Foot(-0.41 - 1.10 * edge, lift: 0.60 * edge, spread: 0.83 + 1.03 * edge,
                              pitch: -0.49 * edge, planted: stroke == 8)
            let bearer = Foot(0.37, spread: 0.80)
            let sign: Float = isNear ? 1 : -1
            return .init(near: isNear ? skater : bearer, far: isNear ? bearer : skater,
                         nearGrip: [0.61 + sign * 0.58 * edge, 1.30, 1.71],
                         farGrip: [0.61 - sign * 0.58 * edge, 1.30, -1.71],
                         crouch: 0.22 + 0.22 * edge, lean: -0.35,
                         bank: 0.21 * sign * edge, depth: -0.21 * sign * edge, fold: 0, spin: 0)
        case .slip:
            let wobble = swing * 0.83
            return .init(near: .init(0.81), far: .init(-0.59),
                         nearGrip: [0.64 + wobble, 1.72 + wobble * 0.62, 1.87],
                         farGrip: [0.32 - wobble, 1.75 - wobble * 0.74, -1.85],
                         crouch: 0.38 + 0.23 * abs(wobble), lean: 0.24 + wobble * 0.17,
                         bank: wobble * 0.20, depth: wobble * 0.24, fold: 0, spin: 0)
        case .iceRecovery:
            let progress = min(1, Float(frame) / 13)
            let collapse = sin(.pi * (0.26 + 0.74 * progress))
            return .init(near: .init(0.70 + 0.69 * collapse, spread: 0.95),
                         far: .init(0.41 + 0.59 * collapse, spread: 0.96),
                         nearGrip: [0.81 - 1.00 * collapse, 1.65 - 1.83 * collapse, 1.52],
                         farGrip: [0.63 - 0.89 * collapse, 1.51 - 1.57 * collapse, -1.48],
                         crouch: 1.44 * collapse, lean: 0.48 * collapse, bank: 0.03,
                         depth: 0, fold: 0.12 * collapse, spin: 0)
        case .roller, .rollerAir:
            let airborne = mode == .rollerAir
            let curl = airborne ? 1 : min(1, Float(frame) / 3)
            let wave = airborne && !reducedMotion ? sin(airAge * 0.49) : 0
            let spin = reducedMotion ? 0 : rollAngle(frame: frame, from: previousFrame, fraction: t)
            return .init(near: .init(0.55 + 0.48 * curl, lift: 1.28 * curl, spread: 0.64, pitch: -1.14 * curl, planted: false),
                         far: .init(0.17 + 0.39 * curl, lift: 1.10 * curl, spread: 0.63, pitch: -0.96 * curl, planted: false),
                         nearGrip: [0.64 + 0.43 * curl, 1.21 - 0.78 * curl, 1.70 - 0.30 * curl],
                         farGrip: [0.45 + 0.42 * curl, 1.28 - 0.84 * curl, -1.65 + 0.28 * curl],
                         crouch: 0.29 + 0.92 * curl + squash, lean: -0.29 - 0.34 * curl,
                         bank: 0.19 * wave, depth: 1.13 * wave, fold: curl, spin: spin)
        case .wall:
            let force = max(0, 1 - airAge / 8)
            return .init(near: .init(0.84, spread: 0.94), far: .init(-0.38, spread: 0.92),
                         nearGrip: [1.05, 1.64, 1.85], farGrip: [0.90, 1.45, -1.73],
                         crouch: 0.92 + 0.53 * force, lean: 0.43 * force, bank: 0,
                         depth: 0, fold: 0.16 + 0.20 * force, spin: 0)
        }
    }

    private static func rollAngle(frame: Int, from previousFrame: Int?, fraction: Float) -> Float {
        guard frame >= 3 else { return 0 }
        let target = (frame - 3) % 16
        guard let previousFrame, previousFrame >= 3 else { return -Float(target) * .pi / 8 }
        let start = (previousFrame - 3) % 16
        let advance = (target - start + 16) % 16
        return -(Float(start) + Float(advance) * fraction) * .pi / 8
    }
}
