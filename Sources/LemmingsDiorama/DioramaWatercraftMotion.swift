import Foundation

public struct DioramaWatercraftMotion: Equatable, Sendable {
    public let deployment: Float
    public let heave: Float
    public let bank: Float
    public let paddle: Float
    public let wake: Float

    public static func sample(deployment: Float, frame: Float, pace: Int, reducedMotion: Bool) -> Self {
        let progress = min(1, max(0, deployment))
        let open = progress * progress * (3 - 2 * progress)
        guard !reducedMotion else { return Self(deployment: open, heave: 0, bank: 0, paddle: 0, wake: 0) }
        let wave = sin(frame * 0.46)
        let speed = min(1, max(0, Float(pace) / 3))
        return Self(deployment: open, heave: 0.15 * wave * open, bank: 0.11 * wave * open,
                    paddle: sin(frame * 0.52) * speed * open, wake: speed * open)
    }
}
