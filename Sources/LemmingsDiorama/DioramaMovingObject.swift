import Foundation

public struct DioramaMotionTrack: Sendable {
    public struct Pose: Equatable, Sendable {
        public let point: SIMD2<Float>
        public let angle: Float
    }

    private var tick: Int?
    private var start = Pose(point: .zero, angle: 0)
    private var current = Pose(point: .zero, angle: 0)

    public init() {}

    public mutating func update(tick: Int, point: SIMD2<Float>, angle: Float, playing: Bool) {
        let next = Pose(point: point, angle: angle)
        if playing, self.tick == tick, current == next { return }
        if playing, let priorTick = self.tick,
           DioramaTickMotion.canBlend(fromTick: priorTick, toTick: tick, from: current.point, to: point) {
            start = current
        } else {
            start = next
        }
        self.tick = tick
        current = next
    }

    public func sample(at fraction: Float) -> Pose {
        let fraction = min(1, max(0, fraction))
        let turn = current.angle - start.angle
        return Pose(point: start.point + (current.point - start.point) * fraction,
                    angle: start.angle + atan2(sin(turn), cos(turn)) * fraction)
    }
}

public enum DioramaMachineMotion {
    public static func recoil(frame: Int, fraction: Float, reducedMotion: Bool = false) -> Float {
        guard !reducedMotion, (5..<10).contains(frame) else { return 0 }
        let travel = Float(frame - 5) + min(1, max(0, fraction))
        let settle = max(0, 1 - travel / 5)
        return 1.85 * cos(travel * 1.08) * settle * settle
    }
}
