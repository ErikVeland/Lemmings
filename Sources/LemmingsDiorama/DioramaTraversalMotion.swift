import Foundation

public struct DioramaTraversalMotion: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case wall, rock(slope: Int), suction, slide, ceiling, hook, hang, transfer, hoist, lower, reach
    }

    public let mode: Mode
    public let lift: Float
    public let lean: Float
    public let depth: Float
    public let stretch: Float
    public let tuck: Float
    public let swing: Float
    public let plantsNear: Bool
    public let ledgeProgress: Float

    public var holdsLedge: Bool { ledgeProgress < 0.53 }
    public var plantsOnTop: Bool { ledgeProgress >= 0.74 }

    public static func sample(_ mode: Mode, frame: Int, startFrame: Int = 0, cycle: Int,
                              fraction: Float, reducedMotion: Bool = false) -> Self {
        let count = max(2, cycle)
        let relative = max(0, frame - startFrame)
        let step = relative % count
        let plantsNear = step < (count + 1) / 2
        let subframe = reducedMotion ? 0 : min(1, max(0, fraction))
        let phase = (Float(step) + subframe) / Float(count)
        let wave = sin(phase * 2 * .pi)
        let swing = reducedMotion ? 0 : wave
        let pull = reducedMotion ? 0 : abs(wave)
        let progress = min(1, (Float(relative) + subframe) / Float(count - 1))
        switch mode {
        case .wall, .rock, .suction:
            let slope: Float
            if case let .rock(value) = mode { slope = Float(min(2, max(0, value))) } else { slope = 0 }
            return .init(mode: mode, lift: 0.18 * pull, lean: -0.16 - slope * 0.09 - 0.06 * pull,
                         depth: 0.16 * swing, stretch: -0.07 * pull,
                         tuck: 0.14 + 0.13 * pull, swing: swing, plantsNear: plantsNear, ledgeProgress: 0)
        case .slide:
            return .init(mode: mode, lift: -0.12 - 0.11 * pull, lean: -0.23 - 0.07 * swing,
                         depth: 0.12 * swing, stretch: -0.05 - 0.06 * pull,
                         tuck: 0.34 + 0.16 * pull, swing: swing, plantsNear: plantsNear, ledgeProgress: 0)
        case .ceiling, .hook, .hang, .transfer:
            let turning: Float = mode == .transfer ? progress : 0
            let amplitude: Float = mode == .hang ? 0.43 : 0.68
            return .init(mode: mode, lift: -0.13 + 0.44 * pull, lean: -0.10 + 0.31 * swing - 0.40 * turning,
                         depth: amplitude * swing, stretch: -0.04 + 0.11 * pull,
                         tuck: 0.29 + 0.58 * pull + 0.24 * turning, swing: swing,
                         plantsNear: plantsNear, ledgeProgress: 0)
        case .hoist, .lower:
            let arc = mode == .hoist ? progress : (Float(count - 1) - min(Float(count - 1), Float(relative) + subframe)) / Float(count - 1)
            let strain = sin(.pi * arc)
            let accent: Float = reducedMotion ? 0 : strain
            return .init(mode: mode, lift: 0, lean: -0.62 * strain - 0.12 * accent,
                         depth: 0.20 * accent, stretch: -0.11 * strain,
                         tuck: 0.78 * strain, swing: 0.34 * accent, plantsNear: true, ledgeProgress: arc)
        case .reach:
            let effort = sin(.pi * progress)
            let accent: Float = reducedMotion ? 0 : effort
            return .init(mode: mode, lift: 0.79 * accent, lean: -0.19 - 0.22 * effort, depth: 0.71 * swing,
                         stretch: 0.12 + 0.09 * accent, tuck: 0.45 + 0.66 * effort,
                         swing: swing, plantsNear: plantsNear, ledgeProgress: 0)
        }
    }
}
