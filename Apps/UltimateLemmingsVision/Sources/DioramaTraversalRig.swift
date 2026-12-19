import LemmingsDiorama
import LemmingsMobileCore
import simd

struct DioramaTraversalRig: Equatable {
    struct Hands {
        let near: SIMD3<Float>
        let far: SIMD3<Float>
        let equipment: SIMD3<Float>?
    }

    struct Boot {
        let sole: SIMD3<Float>
        let pitch: Float
    }

    let mode: DioramaTraversalMotion.Mode
    private let frame: Int
    private let startFrame: Int
    private let cycle: Int
    private let grip: SIMD2<Float>?
    private let wall: Float
    private let foothold: SIMD2<Float>?
    private let bootOutward: Float
    private let facing: Float

    init(_ sample: MobileDioramaTraversal, foot: MobilePoint, facing: Float) {
        mode = switch sample.kind {
        case .climb: .wall
        case .rock: .rock(slope: sample.slope)
        case .sucker: .suction
        case .slide: .slide
        case .shimmy: .ceiling
        case .hook: .hook
        case .hang: .hang
        case .transfer: .transfer
        case .hoist: .hoist
        case .lower: .lower
        case .reach, .hookReach: .reach
        }
        frame = sample.frame
        startFrame = sample.startFrame
        cycle = sample.cycle
        self.facing = facing
        func offset(_ contact: MobileDioramaTraversal.Contact) -> SIMD2<Float> {
            [Float(contact.point.x - foot.x), Float(foot.y - contact.point.y)]
        }
        let normal = sample.grip?.face.outward ?? .zero
        wall = sample.ledgeInward != 0 ? Float(sample.ledgeInward) : normal.x == 0 ? facing : -Float(normal.x)
        grip = sample.grip.map(offset)
        foothold = sample.boot.map(offset)
        bootOutward = Float(sample.boot?.face.outward.x ?? 0)
    }

    var isOverhead: Bool {
        switch mode {
        case .ceiling, .hook, .hang, .transfer: true
        default: false
        }
    }

    var keepsFootPoint: Bool { mode != .reach }

    var armScale: Float {
        switch mode {
        case .hook: 1.30
        case .transfer: 2.80
        default: isOverhead ? 2.43 : 1
        }
    }

    private var isLedge: Bool { mode == .hoist || mode == .lower }

    func motion(fraction: Float, reducedMotion: Bool) -> DioramaTraversalMotion {
        .sample(mode, frame: frame, startFrame: startFrame, cycle: cycle,
                fraction: fraction, reducedMotion: reducedMotion)
    }

    func offset(pose: DioramaTraversalMotion) -> SIMD2<Float>? {
        guard let grip else { return nil }
        if isOverhead {
            let reach: Float = mode == .hook ? 8.64 : 8.62
            return [grip.x - facing * (0.31 - pose.lean * 0.92), grip.y - reach]
        }
        if isLedge {
            let climb = smooth(0.04, 0.86, pose.ledgeProgress)
            let over = smooth(0.44, 1, pose.ledgeProgress)
            let clearance: Float = wall == facing ? 2.30 : 1.73
            return [grip.x + wall * (-clearance + (clearance + 0.43) * over), grip.y - (1 - climb) * 4.24]
        }
        let gloveHeight: Float = mode == .slide ? 4.28 : 5.16
        let clearance: Float = mode == .suction ? 2.31 : mode == .slide ? 1.83 : 1.96
        return [grip.x - wall * clearance, max(-2.0, min(1.85, grip.y - gloveHeight))]
    }

    func hands(pose: DioramaTraversalMotion, depth: Float) -> Hands? {
        guard let grip, !isLedge || pose.holdsLedge else { return nil }
        let hookDrop: Float = mode == .hook ? 1.99 : 0
        let edgeGap: Float = isOverhead ? 0.14 : 0
        let toolGap: Float = mode == .suction ? 0.58 : 0.12
        let palmX = grip.x - (isOverhead || isLedge ? 0 : wall * toolGap)
        let palmY = grip.y - edgeGap - hookDrop + (isLedge ? 0.13 : 0)
        let spread: Float = mode == .suction ? 0.94 : 0.83
        let centre = SIMD3<Float>(palmX, palmY, DioramaExitPassage.walkingDepth - depth)
        let toolMount = mode == .suction || mode == .hook ? centre : nil
        let free = abs(pose.swing)
        let reach = SIMD3<Float>(isOverhead ? facing * (0.30 + 0.86 * free) : -wall * 0.57 * free,
                                 isOverhead ? -0.51 * free : 0.51 * free, 0)
        let freeHand = toolMount != nil || isLedge ? .zero : reach
        return .init(near: centre + [0, 0, spread * facing] + (pose.plantsNear ? .zero : freeHand),
                     far: centre - [0, 0, spread * facing] + (pose.plantsNear ? freeHand : .zero),
                     equipment: toolMount)
    }

    func boot(near: Bool, pose: DioramaTraversalMotion, depth: Float) -> Boot? {
        guard let foothold, near != pose.plantsNear, !isLedge || pose.plantsOnTop else { return nil }
        let side: Float = near ? 1 : -1
        let normalGap = bootOutward * 0.045
        let pitch = -bootOutward * facing * .pi / 2
        return .init(sole: [foothold.x + normalGap, foothold.y + (isLedge ? 0.03 : 0),
                            DioramaExitPassage.walkingDepth - depth + 0.64 * side * facing], pitch: pitch)
    }

    func lean(pose: DioramaTraversalMotion) -> Float {
        if isOverhead || mode == .reach { return pose.lean }
        let turn = isLedge && wall != facing ? 0.23 * (1 - smooth(0.12, 0.52, pose.ledgeProgress)) : 0
        return pose.lean * wall * facing + turn
    }

    private func smooth(_ start: Float, _ end: Float, _ value: Float) -> Float {
        let t = min(1, max(0, (value - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}
