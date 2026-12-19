import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

extension MobileDioramaWatercraft {
    func motion(fraction: Float, reducedMotion: Bool) -> DioramaWatercraftMotion {
        let age = Float(frame) + fraction
        let coverage = age / Float(max(1, setupFrames))
        let deployment: Float = switch phase {
        case .launching: coverage
        case .riding: 1
        case .packing: 1 - coverage
        }
        return .sample(deployment: deployment, frame: age, pace: pace, reducedMotion: reducedMotion)
    }
}

@MainActor
final class DioramaWatercraftRig {
    private let puppet: Entity
    private let near: Entity
    private let far: Entity
    private let hull = Entity()
    private let paddle = Entity()
    private let wake = Entity()
    private var kind: MobileDioramaWatercraft.Kind?

    private static let saffron = DioramaCraft.finish(.init(red: 0.87, green: 0.58, blue: 0.25, alpha: 1), roughness: 0.71)
    private static let teal = DioramaCraft.finish(.init(red: 0.17, green: 0.52, blue: 0.58, alpha: 1), roughness: 0.66)
    private static let foam = DioramaCraft.finish(.init(red: 0.60, green: 0.87, blue: 0.88, alpha: 1), roughness: 0.59)

    init(puppet: Entity, near: Entity, far: Entity) {
        self.puppet = puppet
        self.near = near
        self.far = far
        puppet.addChild(hull)
        puppet.addChild(paddle)
        puppet.addChild(wake)
        paddle.name = "kayak-paddle"
        paddle.addChild(DioramaCraft.box([0.25, 0.24, 6.51], DioramaCraft.woodLight, radius: 0.10))
        for side: Float in [-1, 1] {
            paddle.addChild(DioramaCraft.oval([0.86, 0.33, 1.98], Self.saffron, at: [0, 0, side * 3.43]))
            let trail = DioramaCraft.oval([5.46, 0.13, 0.40], Self.foam, at: [-2.19, 0, side * 1.34])
            trail.orientation = .init(angle: side * 0.24, axis: [0, 1, 0])
            trail.components.set(DynamicLightShadowComponent(castsShadow: false))
            wake.addChild(trail)
        }
    }

    func draw(_ craft: MobileDioramaWatercraft?, motion: DioramaWatercraftMotion?, surface: Float) {
        if kind != craft?.kind {
            kind = craft?.kind
            hull.children.removeAll()
            if let kind {
                let model = kind == .kayak ? Self.kayak() : Self.board()
                model.name = "watercraft-\(kind.rawValue)"
                hull.addChild(model)
            }
        }
        guard let craft, let motion else {
            paddle.isEnabled = false
            wake.isEnabled = false
            return
        }
        hull.position = [0, surface + motion.heave, 0]
        hull.orientation = .init(angle: motion.bank, axis: [1, 0, 0])
        hull.scale = [0.30 + 0.70 * motion.deployment, 0.72 + 0.28 * motion.deployment,
                      0.61 + 0.39 * motion.deployment]
        wake.isEnabled = motion.wake > 0.09
        wake.position = [craft.kind == .kayak ? -7.0 : -5.6, surface + 0.16, 0]
        wake.scale.x = 0.44 + motion.wake * 0.81
        wake.components.set(OpacityComponent(opacity: motion.wake * 0.84))
        paddle.isEnabled = craft.kind == .kayak
        if paddle.isEnabled {
            let first = near.position(relativeTo: puppet)
            let second = far.position(relativeTo: puppet)
            paddle.position = (first + second) * 0.5
            let span = first - second
            if simd_length_squared(span) > 0.001 { paddle.orientation = .init(from: [0, 0, 1], to: simd_normalize(span)) }
            paddle.scale.z = 0.50 + 0.50 * motion.deployment
        }
    }

    private static func kayak() -> Entity {
        let root = Entity()
        root.addChild(DioramaCraft.oval([16.1, 2.15, 5.05], teal, at: [0, -0.03, 0]))
        root.addChild(DioramaCraft.oval([15.84, 0.76, 4.52], DioramaCraft.woodLight, at: [0, 0.44, 0]))
        root.addChild(DioramaCraft.oval([6.68, 1.02, 3.66], saffron, at: [-0.33, 0.61, 0]))
        root.addChild(DioramaCraft.oval([5.48, 0.57, 2.72], DioramaCraft.leather, at: [-0.33, 1.06, 0]))
        for side: Float in [-1, 1] {
            root.addChild(DioramaCraft.oval([10.82, 0.28, 0.49], saffron, at: [0.06, -0.17, side * 2.09]))
        }
        return root
    }

    private static func board() -> Entity {
        let root = Entity()
        root.addChild(DioramaCraft.oval([12.72, 0.74, 4.22], DioramaCraft.woodLight, at: [0, 0.14, 0]))
        root.addChild(DioramaCraft.oval([10.95, 0.31, 3.67], saffron, at: [0, 0.43, 0]))
        root.addChild(DioramaCraft.oval([10.14, 0.11, 0.53], teal, at: [0, 0.55, 0]))
        root.addChild(DioramaCraft.oval([1.94, 1.20, 0.52], teal, at: [-4.17, -0.40, 0]))
        return root
    }
}
