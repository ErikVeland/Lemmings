import Foundation
import simd

public enum DioramaTargetCue: Equatable, Sendable {
    case hidden, focused, confirmed

    public static func resolve(focused: Bool, confirmed: Bool) -> Self {
        if confirmed { return .confirmed }
        return focused ? .focused : .hidden
    }
}

public enum DioramaPuppetGait {
    public static let cycle: Float = 8
    private static let stance: Float = 0.55
    private static let poses: [SIMD4<Float>] = [
        [0.10, -0.06, -0.16, -0.20],
        [0.91, -0.16, -0.82, 0.42],
        [0.49, -0.22, -1.12, 0.54],
        [-0.43, -0.39, -0.62, -0.31],
        [0.10, -0.06, 0.16, -0.20],
        [0.88, -0.16, 0.82, 0.40],
        [0.47, -0.22, 1.12, 0.48],
        [-0.40, -0.38, 0.62, -0.28]
    ]

    public struct Foot {
        public let offset: Float
        public let lift: Float
        public let pitch: Float
    }

    public struct Motion {
        public let feet: (near: Foot, far: Foot)
        public let height: Float
        public let lean: Float
        public let armSwing: Float
        public let hair: Float
    }

    public static func distance(forFrame frame: Int) -> Float {
        Float((frame % 8 + 6) % 8)
    }

    public static func feet(distance: Float) -> (near: Foot, far: Foot) {
        let phase = distance / cycle
        return (foot(phase), foot(phase + 0.5))
    }

    public static func motion(distance: Float) -> Motion {
        let pose = samplePuppetTrack(poses, at: distance + 2)
        return Motion(feet: feet(distance: distance), height: pose.x, lean: pose.y, armSwing: pose.z, hair: pose.w)
    }

    private static func foot(_ cycles: Float) -> Foot {
        let phase = cycles - floor(cycles)
        let reach = cycle * stance / 2
        if phase < stance {
            let heel = 0.23 * (1 - puppetSmoothstep(0, 0.13, phase))
            let toe = 0.31 * puppetSmoothstep(0.38, stance, phase)
            return Foot(offset: reach - phase * cycle, lift: 0, pitch: heel - toe)
        }
        let swing = (phase - stance) / (1 - stance)
        let arc = sin(.pi * swing)
        let forward = swing * swing * (3 - 2 * swing)
        return Foot(offset: reach * (2 * forward - 1), lift: 2.15 * pow(arc, 0.80),
                    pitch: -0.31 + 0.54 * forward - 1.08 * arc * cos(.pi * swing + 0.28))
    }
}

public enum DioramaPuppetAction: String, Sendable {
    case falling, jumping, digging, bashing, mining, building, floating, umbrellaopening
    case blocking, shrugging, climbing, swimming, exiting, drowning, ohno, splatting
    case soaring, sliding, bracing, operating, cutting, placing, dancing, vaporizing

    public static func usesGait(_ nativeAction: String) -> Bool {
        nativeAction == "walking" || nativeAction == "running"
    }

    public static func resolve(_ nativeAction: String) -> Self? {
        let action = nativeAction.lowercased()
        return switch action {
        case "parachuting": .floating
        case "gliding", "cannonflying", "superflying", "ballooning", "carpetflying", "jetpacking", "flyingicarus",
             "hanggliding": .soaring
        case "ascending", "hopping", "shimmyjump", "reaching", "diving", "skiingair", "polevaulting": .jumping
        case "rollingair", "tumbling": .falling
        case "fencing", "scooping", "clubbashing", "stomping", "twisting": .cutting
        case "stacking", "platforming", "planting", "filling", "sandpouring", "gluepouring": .placing
        case "shimmying", "shimming", "hoisting", "rockclimbing", "dehoisting", "hanging", "climbingtransfer",
             "magnobooting", "chainriding": .climbing
        case "platformershrugging", "poleshrugging", "icerecovering", "leavingwater": .shrugging
        case "cannonloading", "catapultloading", "hoppreparing", "stunned", "teleporting": .bracing
        case "arching", "throwing", "spearing", "roping", "firingbazooka", "firingmortar", "lasering", "flaming",
             "switchingvalve", "disarming", "blastbombing", "terrainrising": .operating
        case "skating", "skiing", "slipping", "rolling", "surfing": .sliding
        case "kayaking", "kayakpacking": .swimming
        case "attracting": .dancing
        case "exploding", "stoning": .ohno
        case "stonefinish": .splatting
        case "trapdying", "trapped": .bracing
        default: Self(rawValue: action)
        }
    }

    public enum Tool: Hashable, Sendable { case mallet, pick, brick, canopy }

    public struct Grip: Sendable {
        public let kind: Tool
        public let pitch: Float
        public let deployment: Float

        init(_ kind: Tool, pitch: Float, deployment: Float = 1) {
            self.kind = kind
            self.pitch = pitch
            self.deployment = deployment
        }
    }

    public struct Pose {
        public let nearArm: Float
        public let farArm: Float
        public let lean: Float
        public let height: Float
        public let flare: Float
    }

    private var keys: [SIMD4<Float>] {
        switch self {
        case .falling:
            [[2.10, -1.83, 0.22, 0.25], [0.94, -0.87, 0.25, -0.16],
             [-0.73, 0.66, -0.19, 0.32], [1.38, -1.05, 0.14, 0.08]]
        case .jumping:
            [[1.54, -0.88, -0.30, -0.40], [2.27, -1.73, -0.15, 0.54],
             [1.32, -1.24, 0.06, 0.42], [0.64, -0.86, -0.25, 0.14]]
        case .digging:
            [[0.61, 0.18, -0.94, -0.82], [2.48, -0.58, -0.32, -0.24],
             [1.68, -0.25, -0.73, -0.56], [0.08, 0.46, -1.04, -0.91],
             [0.42, 0.82, -0.96, -0.82], [-0.48, 2.58, -0.34, -0.26],
             [-0.26, 1.65, -0.76, -0.60], [0.54, 0.34, -0.99, -0.91]]
        case .bashing:
            [[2.37, -0.74, 0.16, 0.30], [1.65, -0.53, -0.53, -0.33],
             [0.84, 0.35, -0.48, -0.42], [0.32, 0.07, -0.13, -0.17],
             [2.35, -0.71, 0.18, 0.30], [1.60, -0.56, -0.57, -0.34],
             [0.75, 0.31, -0.45, -0.34], [0.28, 0.07, -0.12, -0.12]]
        case .mining:
            [[2.57, -0.38, 0.18, 0.34], [0.70, 0.36, -0.96, -0.68],
             [0.34, 0.58, -0.83, -0.62], [0.44, 0.42, -0.62, -0.44],
             [0.64, 0.30, -0.38, -0.18], [0.82, 0.19, -0.36, -0.26],
             [0.84, 0.18, -0.37, -0.28], [0.88, 0.27, -0.29, -0.07],
             [0.85, 0.31, -0.18, -0.09], [1.11, 0.15, -0.02, -0.02],
             [1.72, -0.27, 0.13, 0.20], [2.46, -0.40, 0.24, 0.40]]
        case .building:
            [[0.98, 0.98, -0.13, -0.16], [1.48, 1.48, -0.11, 0.11],
             [2.21, 2.21, 0.13, 0.45], [2.05, 2.05, -0.05, 0.24],
             [0.76, 0.76, -0.68, -0.52], [0.50, 0.50, -0.76, -0.50],
             [0.24, 0.48, -0.29, 0.38], [0.60, 0.13, -0.20, 0.54]]
        case .floating, .umbrellaopening:
            [[2.19, -0.49, 0.18, 0.21], [2.42, -0.78, 0.22, -0.13],
             [2.27, -0.36, 0.09, 0.14], [2.37, -0.62, 0.13, -0.03]]
        case .blocking:
            [[1.23, -1.35, -0.10, -0.12], [1.52, -1.17, 0.10, 0.14],
             [1.36, -1.48, -0.06, -0.06], [1.17, -1.34, 0.07, 0.02]]
        case .shrugging:
            [[0.51, 0.48, -0.12, -0.22], [2.04, 1.76, 0.13, 0.40],
             [1.64, 1.72, -0.07, 0.24], [0.28, 0.37, -0.10, -0.10]]
        case .climbing:
            [[2.58, 1.10, -0.32, 0.24], [1.73, 1.93, -0.20, -0.08],
             [1.13, 2.58, -0.32, 0.23], [1.98, 1.69, -0.26, -0.09]]
        case .swimming:
            [[2.30, -0.65, -1.06, -0.28], [1.42, 0.48, -1.12, -0.56],
             [-0.56, 2.32, -1.02, -0.24], [0.52, 1.42, -1.13, -0.54]]
        case .exiting:
            [[0.12, 0.20, -0.09, 0], [1.05, 1.03, -0.34, -0.14],
             [2.26, 2.05, -0.32, 0.26], [1.59, 1.77, -0.19, 0.03]]
        case .drowning:
            [[2.35, -1.80, 0.11, 0.05], [0.12, 0.66, -0.28, -0.38],
             [0.31, 2.20, 0.13, 0.10], [0.91, -0.73, -0.30, -0.43]]
        case .ohno:
            [[1.38, 0.56, 0.15, -0.10], [2.59, 2.51, 0.24, 0.37],
             [2.58, 2.54, -0.17, -0.18], [2.46, 2.57, 0.18, 0.17]]
        case .splatting:
            [[1.24, -1.11, 0.28, -1.07], [1.82, -1.67, -0.22, -1.40],
             [0.61, -0.70, -0.18, -1.52], [0.13, -0.14, -0.11, -1.53]]
        case .soaring:
            [[1.48, 1.38, -0.34, 0.28], [1.71, 1.55, -0.22, 0.66],
             [1.52, 1.33, -0.31, 0.22], [1.17, 1.04, -0.43, -0.09]]
        case .sliding:
            [[0.86, -0.55, -0.44, -0.66], [1.24, -0.77, -0.28, -0.31],
             [0.42, -0.80, -0.30, -0.52], [0.62, -0.51, -0.52, -0.78]]
        case .bracing:
            [[0.77, 0.92, -0.32, -0.44], [1.33, 1.39, -0.45, -1.13],
             [1.23, 1.31, -0.43, -1.04], [1.13, 1.22, -0.40, -0.98]]
        case .operating:
            [[1.28, 0.91, -0.16, -0.29], [1.86, 1.44, -0.21, 0.15],
             [1.47, 1.10, -0.28, -0.31], [1.08, 0.82, -0.22, -0.45]]
        case .cutting:
            [[0.72, -0.37, 0.18, 0.17], [2.43, 1.21, 0.07, 0.39],
             [1.82, 1.07, -0.76, -0.74], [0.31, 0.68, -0.49, -0.83]]
        case .placing:
            [[0.60, 0.57, -0.16, 0.02], [1.79, 1.68, -0.13, 0.42],
             [1.24, 1.17, -0.63, -0.52], [0.56, 0.60, -0.43, -0.61]]
        case .dancing:
            [[1.88, 0.60, -0.22, 0.12], [1.12, 2.34, 0.17, 0.51],
             [0.45, 1.96, 0.23, 0.12], [2.21, 1.01, -0.16, 0.55]]
        case .vaporizing:
            [[1.63, -0.86, 0.26, 0.12], [1.98, -1.42, 0.46, 0.62],
             [1.35, -0.84, 0.19, -0.24], [0.30, -0.36, 0.09, -1.36]]
        }
    }

    public var frames: Int {
        switch self {
        case .falling, .floating, .umbrellaopening: 4
        case .jumping, .climbing, .shrugging, .swimming, .exiting, .soaring, .sliding: 8
        case .digging, .building, .blocking, .drowning, .ohno, .splatting: 16
        case .bracing, .operating, .cutting, .placing, .dancing: 16
        case .vaporizing: 14
        case .mining: 24
        case .bashing: 32
        }
    }

    public var repeats: Bool {
        switch self {
        case .umbrellaopening, .shrugging, .exiting, .drowning, .ohno, .splatting, .bracing, .vaporizing: false
        default: true
        }
    }

    public func pose(at frame: Float) -> Pose {
        let track = keys
        let progress = frame * Float(track.count) / Float(frames)
        let values = samplePuppetTrack(track, at: repeats ? progress : min(Float(track.count - 1), max(0, progress)))
        let flare: Float = switch self {
        case .falling, .jumping, .drowning: 0.51 + values.x * 0.17
        case .digging: 0.46
        case .building: -0.14
        case .exiting: 0.31
        case .shrugging, .soaring, .dancing: 0.65
        case .climbing, .mining: 0.16
        default: 0.24
        }
        return .init(nearArm: values.x, farArm: values.y, lean: values.z, height: values.w, flare: flare)
    }

    public func tool(at frame: Float) -> Grip? {
        let length = Float(frames)
        let local = frame - floor(frame / length) * length
        switch self {
        case .bashing:
            return Grip(.mallet, pitch: samplePuppetTrack(
                [1.03, -1.68, -1.99, -0.91], at: local / 4))
        case .mining:
            return Grip(.pick, pitch: samplePuppetTrack(
                [1.18, -2.55, -2.47, -1.79, -1.21, -0.98, -0.61, -0.35, 0.11, 0.58, 1.20, 1.49],
                at: local / 2))
        case .building:
            if local < 9 { return Grip(.brick, pitch: -0.16 - local * 0.044) }
            return nil
        case .umbrellaopening:
            return Grip(.canopy, pitch: -0.34 + 0.12 * local, deployment: min(1, 0.26 + local * 0.25))
        case .floating:
            return Grip(.canopy, pitch: sin(local * .pi / 2) * 0.12)
        default:
            return nil
        }
    }
}

public struct DioramaDiggerStroke: Sendable {
    public static let yaw = -Float.pi / 2
    private static let hand: [SIMD4<Float>] = [
        [0.25, 5.26, 2.55, 0], [0.43, 4.44, 2.47, 0], [0.94, 3.09, 1.76, 0], [1.25, 1.56, 1.27, 0],
        [1.05, 1.19, 1.46, 0], [0.68, 1.73, 1.78, 0], [0.24, 2.18, 1.98, 0], [0.25, 2.42, 1.94, 0],
        [0.24, 2.37, 1.93, 0], [0.49, 2.11, 1.90, 0], [0.92, 1.58, 1.66, 0], [1.32, 0.83, 1.01, 0],
        [1.42, 0.66, 0.87, 0], [1.22, 3.44, 1.94, 1], [0.84, 4.99, 2.22, 1], [0.32, 5.41, 2.36, 1]
    ]
    private static let crouches: [Float] = [-0.30, -0.65, -1.25, -1.83, -1.87, -1.10, -0.46, -0.26]

    public let leftHand: SIMD3<Float>
    public let rightHand: SIMD3<Float>
    public let crouch: Float
    public let roll: Float
    public let holdsLeftClod: Bool
    public let holdsRightClod: Bool

    public static func releaseSide(frame: Int) -> Float? {
        switch (frame % 16 + 16) % 16 {
        case 0: 1
        case 8: -1
        default: nil
        }
    }

    public static func sample(frame: Float) -> Self {
        let right = samplePuppetTrack(hand, at: frame)
        let left = samplePuppetTrack(hand, at: frame + 8)
        return .init(leftHand: [left.x, left.y, left.z], rightHand: [right.x, right.y, -right.z],
                     crouch: samplePuppetTrack(crouches, at: frame), roll: 0.19 * sin((frame + 2) * .pi / 8),
                     holdsLeftClod: left.w > 0.32, holdsRightClod: right.w > 0.32)
    }
}

public struct DioramaDirtThrow: Sendable {
    private let start: SIMD3<Float>
    private let landing: SIMD3<Float>
    private let arc: Float

    public init(from start: SIMD3<Float>, side: Float, lip: Float, spread: Float) {
        self.start = start
        landing = [start.x + side * (6.8 + 10 * spread), lip, start.z + 1.1 + 5.2 * spread]
        arc = max(4.6 + 4.2 * spread, (lip - start.y) * 0.9 + 3.5)
    }

    public func position(at progress: Float) -> SIMD3<Float> {
        let t = max(0, min(1, progress))
        return start + (landing - start) * t + [0, 4 * arc * t * (1 - t), 0]
    }
}

public struct DioramaExitPassage: Sendable {
    public static let recessDepth: Float = 15.7
    public static let thresholdDepth: Float = 6.1
    public static let walkingDepth: Float = -1.02
    public static let bendDistance: Float = 4.3
    public let offset: SIMD3<Float>
    public let yaw: Float
    public let opacity: Float

    public static func presentationFrame(nativeFrame: Float, duration: Int) -> Float {
        max(0, min(8, nativeFrame * 8 / Float(max(1, duration - 1))))
    }

    public static func sample(frame: Float, facing: Float, lateral: Float, bend: Float = 0,
                              thresholdLift: Float = 0, reducedMotion: Bool = false) -> Self {
        let opacity = 1 - puppetSmoothstep(5.15, 8, frame)
        if reducedMotion { return .init(offset: .zero, yaw: facing < 0 ? .pi : 0, opacity: opacity) }
        let turn = puppetSmoothstep(0, 1.55, frame)
        let approach = puppetSmoothstep(0, 2.15, frame)
        let depth = puppetSmoothstep(1.58, 6, frame)
        let corner = puppetSmoothstep(3.5, 6, frame)
        let spring = max(0, min(1, (frame - 1.6) / 4.0))
        let dip = puppetSmoothstep(0, 1.15, frame) * (1 - puppetSmoothstep(1.15, 1.6, frame))
        let height = 3.52 * sin(.pi * spring) - 0.72 * dip + thresholdLift * depth - 0.30 * depth
        let facingInward: Float = facing < 0 ? .pi - turn * .pi / 2 : turn * .pi / 2
        let yaw = facingInward - 0.62 * (bend / bendDistance) * corner
        return .init(offset: [lateral * approach + bend * corner, height, -recessDepth * depth], yaw: yaw,
                     opacity: opacity)
    }
}

public enum DioramaLanding {
    public static func compression(age: Float, force: Float) -> Float {
        let compression = puppetSmoothstep(0, 0.05, age) * (1 - puppetSmoothstep(0.052, 0.135, age))
        let rebound = puppetSmoothstep(0.07, 0.155, age) * (1 - puppetSmoothstep(0.16, 0.32, age))
        return force * (compression - 0.37 * rebound)
    }
}

public struct DioramaPuppetReach {
    public static let upperArm: Float = 0.78
    public static let forearm: Float = 0.88

    public let swing: Float
    public let flare: Float
    public let bend: Float

    public init(toward target: SIMD3<Float>) {
        let reach = sqrt(target.x * target.x + target.y * target.y + target.z * target.z)
        let distance = min(Self.upperArm + Self.forearm - 0.015, max(0.44, reach))
        let point = target * (distance / max(0.001, reach))
        let elbowCosine = (distance * distance - Self.upperArm * Self.upperArm - Self.forearm * Self.forearm)
            / (2 * Self.upperArm * Self.forearm)
        bend = min(2.25, acos(min(1, max(-1, elbowCosine))))
        let bentX = Self.forearm * sin(bend)
        let down = max(0.1, Self.upperArm + Self.forearm * cos(bend))
        flare = asin(min(0.96, max(-0.96, -point.z / down)))
        swing = atan2(point.y, point.x) - atan2(-down * cos(flare), bentX)
    }

    public func alignedShoulder(toward target: SIMD3<Float>) -> simd_quatf {
        let shoulder = simd_quatf(angle: swing, axis: [0, 0, 1]) * simd_quatf(angle: flare, axis: [1, 0, 0])
        guard simd_length_squared(target) > 0.000001 else { return shoulder }
        let elbow = simd_quatf(angle: bend, axis: [0, 0, 1])
        let hand = SIMD3<Float>(0, -Self.upperArm, 0) + elbow.act([0, -Self.forearm, 0])
        let correction = simd_quatf(from: simd_normalize(shoulder.act(hand)), to: simd_normalize(target))
        return correction * shoulder
    }
}

private func puppetTrackBlend(count: Int, frame: Float) -> (start: Int, end: Int, weight: Float) {
    let start = floor(frame)
    let index = (Int(start) % count + count) % count
    let partial = frame - start
    return (index, (index + 1) % count, partial * partial * (3 - 2 * partial))
}

private func puppetSmoothstep(_ start: Float, _ end: Float, _ value: Float) -> Float {
    let t = max(0, min(1, (value - start) / (end - start)))
    return t * t * (3 - 2 * t)
}

private func samplePuppetTrack(_ poses: [SIMD4<Float>], at frame: Float) -> SIMD4<Float> {
    let blend = puppetTrackBlend(count: poses.count, frame: frame)
    return poses[blend.start] + (poses[blend.end] - poses[blend.start]) * blend.weight
}

private func samplePuppetTrack(_ poses: [Float], at frame: Float) -> Float {
    let blend = puppetTrackBlend(count: poses.count, frame: frame)
    return poses[blend.start] + (poses[blend.end] - poses[blend.start]) * blend.weight
}

public struct DioramaYarnMotion: Sendable {
    private struct Lock: Sendable {
        var angle = SIMD2<Float>.zero
        var velocity = SIMD2<Float>.zero

        mutating func advance(_ step: Float, goal: SIMD2<Float>, stiffness: Float, damping: Float) {
            velocity += ((goal - angle) * stiffness - velocity * damping) * step
            angle += velocity * step
            angle = .init(min(0.80, max(-0.74, angle.x)), min(0.50, max(-0.50, angle.y)))
        }
    }

    private var crestLock = Lock()
    private var fringeLock = Lock()
    private var napeLock = Lock()

    public var crest: SIMD2<Float> { crestLock.angle }
    public var fringe: SIMD2<Float> { fringeLock.angle }
    public var nape: SIMD2<Float> { napeLock.angle }

    public init(pitch: Float = 0) {
        crestLock.angle.x = pitch
        fringeLock.angle.x = pitch * 0.50
        napeLock.angle.x = -pitch * 0.50
    }

    public mutating func impulse(_ velocity: SIMD2<Float>) {
        crestLock.velocity += velocity
        fringeLock.velocity += velocity * [0.56, -0.91]
        napeLock.velocity += velocity * [-0.76, 0.61]
    }

    public mutating func advance(_ elapsed: Float, pitch: Float, side: Float = 0, response: Float = 1) {
        var remaining = min(0.1, max(0, elapsed * response))
        while remaining > 0 {
            let step = min(1 / 120, remaining)
            crestLock.advance(step, goal: [pitch, side], stiffness: 229, damping: 8.2)
            fringeLock.advance(step, goal: [pitch * 0.54, side * 0.58], stiffness: 365, damping: 11.5)
            napeLock.advance(step, goal: [-pitch * 0.60, -side * 0.71], stiffness: 135, damping: 6.9)
            remaining -= step
        }
    }
}

public struct DioramaFooting: Sendable {
    private let width: Int
    private let height: Int
    private let solid: [UInt8]

    public init(width: Int, height: Int, solid: [UInt8]) {
        self.width = width
        self.height = height
        self.solid = solid
    }

    public func surface(x: Float, near y: Float) -> Float? {
        let column = Int(floor(x))
        guard column >= 0, column < width else { return nil }
        let top = max(0, Int(ceil(-y - 2.5)))
        let bottom = min(height - 1, Int(floor(-y + 2.5)))
        guard top <= bottom else { return nil }
        var nearest: Float?
        for row in top...bottom where occupied(column: column, row: row)
            && !occupied(column: column, row: row - 1) {
            let surface = -Float(row)
            if abs(surface - y) < (nearest.map { abs($0 - y) } ?? .infinity) {
                nearest = surface
            }
        }
        return nearest
    }

    public func dropDepth(x: Float, from y: Float) -> Int? {
        let column = Int(floor(x))
        let start = max(0, Int(ceil(-y)))
        guard column >= 0, column < width, start < height else { return nil }
        let limit = min(height - 1, start + 28)
        for row in start...limit where occupied(column: column, row: row) {
            return row - start
        }
        return 28
    }

    public func headroom(x: Float, from y: Float, radius: Float, limit: Float) -> Float {
        let left = max(0, Int(floor(x - radius)))
        let right = min(width - 1, Int(floor(x + radius)))
        let start = min(height - 1, Int(floor(-y)))
        let end = max(0, Int(floor(-y - limit)))
        guard left <= right, end <= start else { return limit }
        for row in stride(from: start, through: end, by: -1) {
            if (left...right).contains(where: { occupied(column: $0, row: row) }) {
                return max(0, min(limit, -Float(row + 1) - y))
            }
        }
        return limit
    }

    public func ledgeHeight(x: Float, from y: Float) -> Float? {
        let column = Int(floor(x))
        guard (0..<width).contains(column) else { return nil }
        let top = max(0, Int(ceil(-y - 42)))
        let bottom = min(height - 1, Int(floor(-y + 8)))
        guard top <= bottom else { return nil }
        for row in stride(from: bottom, through: top, by: -1) where occupied(column: column, row: row)
            && !occupied(column: column, row: row - 1) {
            return -Float(row)
        }
        return nil
    }

    public func clearSight(from start: SIMD2<Float>, to end: SIMD2<Float>) -> Bool {
        let span = end - start
        let steps = max(1, Int(ceil(max(abs(span.x), abs(span.y)) * 2)))
        for step in 1..<steps {
            let point = start + span * (Float(step) / Float(steps))
            let column = Int(floor(point.x))
            guard column >= 0, column < width else { return false }
            if occupied(column: column, row: Int(floor(-point.y))) { return false }
        }
        return true
    }

    private func occupied(column: Int, row: Int) -> Bool {
        guard row >= 0 else { return false }
        let index = row * width + column
        return solid.indices.contains(index) && solid[index] != 0
    }
}

public struct DioramaCloth: Sendable {
    public private(set) var displacement = SIMD2<Float>.zero
    private var speed = SIMD2<Float>.zero

    public init() {}

    public mutating func impulse(_ velocity: SIMD2<Float>) {
        speed += velocity
    }

    public mutating func advance(_ elapsed: Float, load: SIMD2<Float>) {
        var remaining = min(0.1, max(0, elapsed))
        while remaining > 0 {
            let step = min(1.0 / 120, remaining)
            speed += (load - displacement * SIMD2<Float>(115, 173) - speed * 9.5) * step
            displacement += speed * step
            displacement = .init(min(0.90, max(-0.90, displacement.x)),
                                 min(0.65, max(-0.30, displacement.y)))
            remaining -= step
        }
    }

    public func offset(at point: SIMD3<Float>) -> SIMD3<Float> {
        let loose = min(1, max(0, 1 - point.y / 1.94))
        let front = min(1, max(-1, point.x / 1.6))
        let side = min(1, max(-1, point.z / 1.3))
        let sweep = displacement.x
        let flutter = displacement.y
        return SIMD3(sweep, flutter * (0.74 - front * 0.24) + front * sweep * 0.28,
                     side * (flutter * 0.52 + front * sweep * 0.36)) * loose * loose
    }
}
