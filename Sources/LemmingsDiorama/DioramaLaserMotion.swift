import simd

public enum DioramaLaserMotion {
    public struct Segment: Equatable, Sendable {
        public let start: SIMD2<Float>
        public let end: SIMD2<Float>
        public let reachesTarget: Bool
    }

    public static func clip(from start: SIMD2<Float>, to end: SIMD2<Float>,
                            width: Float, height: Float) -> Segment? {
        let delta = end - start
        let lower = SIMD2<Float>(0, -height)
        let upper = SIMD2<Float>(width, 0)
        var first: Float = 0
        var last: Float = 1
        for axis in 0..<2 {
            if delta[axis] == 0 {
                guard start[axis] >= lower[axis], start[axis] <= upper[axis] else { return nil }
            } else {
                let a = (lower[axis] - start[axis]) / delta[axis]
                let b = (upper[axis] - start[axis]) / delta[axis]
                first = max(first, min(a, b))
                last = min(last, max(a, b))
                guard first <= last else { return nil }
            }
        }
        return .init(start: start + delta * first, end: start + delta * last, reachesTarget: last == 1)
    }

    public static func width(frame: Int, fraction: Float, blocked: Bool, reducedMotion: Bool) -> Float {
        let base: Float = blocked ? 0.46 : 0.64
        if reducedMotion { return base }
        return base + 0.085 * sin((Float(frame) + fraction) * 0.86)
    }
}
