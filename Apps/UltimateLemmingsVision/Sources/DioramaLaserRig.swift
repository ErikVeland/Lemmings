import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

struct DioramaLaserMount: Equatable {
    static let sceneDepth: Float = 1.28
    static let gripToOutlet: Float = 1.44

    let outlet: SIMD3<Float>
    let grip: SIMD3<Float>
    let facing: Float

    init(_ shot: MobileDioramaLaser, left: Int, top: Int) {
        facing = Float(shot.facing)
        outlet = [Float(shot.origin.x) - Float(left), Float(top) - Float(shot.origin.y), Self.sceneDepth]
        let diagonal = simd_normalize(SIMD3<Float>(facing, 1, 0))
        grip = outlet - diagonal * Self.gripToOutlet
    }
}

@MainActor
final class DioramaLaserRig {
    let root = Entity()
    private let start = Entity()
    private let end = Entity()
    private let shaft = Entity()
    private let coat: ModelEntity
    private let core: ModelEntity
    private let cut = Entity()
    private let blocked = Entity()
    private let touch = Entity()

    private static let pink = DioramaCraft.finish(.init(red: 0.72, green: 0.32, blue: 0.45, alpha: 1), roughness: 0.83)
    private static let warm = DioramaCraft.finish(.init(red: 0.97, green: 0.73, blue: 0.56, alpha: 1), roughness: 0.81)
    private static let cool = DioramaCraft.finish(.init(red: 0.66, green: 0.75, blue: 0.79, alpha: 1), roughness: 0.74)

    init() {
        start.name = "beam-start"
        end.name = "beam-end"
        shaft.name = "beam-shaft"
        cut.name = "beam-cut"
        blocked.name = "beam-blocked"
        touch.name = "beam-touch"
        coat = DioramaCraft.oval(.one, Self.pink)
        core = DioramaCraft.oval(.one, Self.warm)
        shaft.addChild(coat)
        shaft.addChild(core)
        root.addChild(shaft)
        root.addChild(start)
        root.addChild(end)
        end.addChild(cut)
        end.addChild(blocked)
        end.addChild(touch)

        cut.addChild(DioramaCraft.oval([1.22, 1.76, 1.30], Self.warm, at: [-0.08, 0, 0]))
        for (index, position) in ([[-0.30, 1.15, 0.28], [-0.35, -0.78, 0.94], [-0.92, 0.34, -0.81]] as [SIMD3<Float>]).enumerated() {
            let crumb = DioramaCraft.box([0.48, 0.56, 0.46], index == 1 ? DioramaCraft.ochre : DioramaCraft.clay,
                                         radius: 0.1, at: position)
            crumb.orientation = .init(angle: Float(index + 1) * 0.69, axis: [0, 0, 1])
            cut.addChild(crumb)
        }
        blocked.addChild(DioramaCraft.box([0.38, 1.83, 1.24], Self.cool, radius: 0.12))
        for side: Float in [-1, 1] {
            let facet = DioramaCraft.box([0.28, 0.75, 0.62], DioramaCraft.iron, radius: 0.09,
                                         at: [0.02, side * 0.92, 0])
            facet.orientation = .init(angle: side * 0.18, axis: [1, 0, 0])
            blocked.addChild(facet)
        }
        touch.addChild(DioramaCraft.oval([0.70, 0.82, 0.80], Self.warm))
        for model in [coat, core] + [cut, blocked, touch].flatMap({ $0.children.compactMap { $0 as? ModelEntity } }) {
            model.components.set(DynamicLightShadowComponent(castsShadow: false))
        }
    }

    func draw(_ shot: MobileDioramaLaser, segment: DioramaLaserMotion.Segment, relativeTo origin: SIMD2<Float>,
              fraction: Float, reducedMotion: Bool) {
        let a = segment.start - origin
        let b = segment.end - origin
        start.position = [a.x, a.y, 0]
        end.position = [b.x, b.y, 0]
        let diagonal = SIMD3<Float>(Float(shot.facing), 1, 0)
        let direction = simd_quatf(from: [1, 0, 0], to: simd_normalize(diagonal))
        end.orientation = direction
        end.isEnabled = segment.reachesTarget
        cut.isEnabled = shot.outcome == .cut
        blocked.isEnabled = shot.outcome == .blocked
        touch.isEnabled = shot.outcome == .touch

        let length = simd_distance(a, b)
        shaft.isEnabled = length > 0.01
        let centre = (a + b) * 0.5
        shaft.position = [centre.x, centre.y, 0]
        shaft.orientation = direction
        let width = DioramaLaserMotion.width(frame: shot.frame, fraction: fraction,
                                             blocked: shot.outcome == .blocked, reducedMotion: reducedMotion)
        coat.scale = [length, width, 0.56]
        core.scale = [length, width * 0.46, 0.29]
        core.position.z = 0.18
        cut.scale = .init(repeating: 0.81 + width * 0.30)
    }
}
