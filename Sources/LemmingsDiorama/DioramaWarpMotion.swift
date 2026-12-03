import Foundation

public struct DioramaWarpMotion: Equatable, Sendable {
    public enum Stage: Sendable { case departing, arriving }

    public let scale: SIMD3<Float>
    public let lift: Float
    public let depth: Float
    public let tuck: Float

    public static let rest = Self(scale: .one, lift: 0, depth: 0, tuck: 0)
    private static let contracted = SIMD3<Float>(0.24, 0.22, 0.58)

    public static func sample(_ stage: Stage, progress: Float, reducedMotion: Bool = false) -> Self {
        guard !reducedMotion else { return .rest }
        let t = min(1, max(0, progress))
        switch stage {
        case .departing:
            let close = ease((t - 0.19) / 0.81)
            let anticipation = 4 * close * (1 - close)
            let shape = SIMD3<Float>.one + (contracted - .one) * close
            return .init(scale: shape + [0.10, -0.10, 0.04] * anticipation, lift: 0,
                         depth: -1.65 * close, tuck: close)
        case .arriving:
            let open = ease(t / 0.72)
            let hop = ease(t / 0.46) * (1 - ease((t - 0.52) / 0.48))
            let shape = contracted + (.one - contracted) * open
            return .init(scale: shape + [-0.08, 0.21, -0.07] * hop, lift: 1.55 * hop,
                         depth: -1.65 * (1 - open) + 0.88 * hop, tuck: 1 - open)
        }
    }

    public static func released(age: Float, reducedMotion: Bool = false) -> Self {
        guard !reducedMotion, age >= 0, age < 2 else { return .rest }
        let recoil = 1 - ease(age / 2)
        return .init(scale: SIMD3<Float>.one + [0.08, -0.10, 0.07] * recoil,
                     lift: 0, depth: 0, tuck: 0.23 * recoil)
    }

    public static func ease(_ value: Float) -> Float {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}
