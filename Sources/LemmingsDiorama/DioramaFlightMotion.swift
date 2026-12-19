import Foundation

public struct DioramaFlightMotion: Equatable, Sendable {
    public let deployment: Float
    public let sweep: Float
    public let bank: Float
    public let pitch: Float
    public let pulse: Float

    public static func sample(frame: Float, deploymentTicks: Int, velocity: SIMD2<Float>, flying: Bool,
                              reducedMotion: Bool, pulseOrigin: Int = 0, pulsePeriod: Int = 16) -> Self {
        let progress = min(1, max(0, frame / Float(max(1, deploymentTicks))))
        let deployment = progress * progress * (3 - 2 * progress)
        let angle = (frame - Float(pulseOrigin)) * 2 * .pi / Float(max(1, pulsePeriod))
        let pulse = flying && !reducedMotion ? sin(angle) : 0
        let pitch = flying ? max(-0.62, min(0.62, atan2(velocity.y, max(1.5, abs(velocity.x))))) : 0
        let bank = flying && !reducedMotion ? max(-0.30, min(0.30, velocity.x * 0.06)) : 0
        return Self(deployment: deployment, sweep: 0.08 + 0.76 * pulse, bank: bank, pitch: pitch, pulse: pulse)
    }

    public static func loopFrame(from: Int, to: Int, loop: ClosedRange<Int>, fraction: Float) -> Float {
        if from == loop.upperBound && to == loop.lowerBound {
            return Float(from) + min(1, max(0, fraction))
        }
        return DioramaTickMotion.frame(from: from, to: to, cycle: nil, fraction: fraction)
    }
}
