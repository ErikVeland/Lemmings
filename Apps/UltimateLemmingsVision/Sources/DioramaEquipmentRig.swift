import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

@MainActor
final class DioramaEquipmentRig {
    static let outputDepth: Float = 2.25
    private typealias Kind = MobileDioramaSkill.Equipment.Kind

    private struct Model {
        let root: Entity
        let length: Float
        let reach: ClosedRange<Float>
    }

    private static let felt = DioramaCraft.finish(.init(red: 0.56, green: 0.29, blue: 0.14, alpha: 1), roughness: 0.93)
    private static let glaze = DioramaCraft.finish(.init(red: 0.30, green: 0.62, blue: 0.55, alpha: 1), roughness: 0.52)
    private static let lens = DioramaCraft.finish(.init(red: 0.82, green: 0.31, blue: 0.53, alpha: 1), roughness: 0.38)
    private static let puff = DioramaCraft.finish(.init(red: 0.95, green: 0.68, blue: 0.33, alpha: 1), roughness: 0.76)
    private static var prototypes: [Kind: Model] = [:]

    private let puppet: Entity
    private let grip: Entity
    private var kind: Kind?
    private var held: Entity?
    private var flash: Entity?

    init(puppet: Entity, grip: Entity) {
        self.puppet = puppet
        self.grip = grip
    }

    func draw(_ item: MobileDioramaSkill.Equipment?, pose: DioramaSkillPose?, outlet: SIMD3<Float>?,
              laser: (grip: SIMD3<Float>, outlet: SIMD3<Float>)?, reducedMotion: Bool) {
        if item?.kind != kind {
            held?.removeFromParent()
            held = item.map { Self.prototype($0.kind).root.clone(recursive: true) }
            kind = item?.kind
            if let held { puppet.addChild(held) }
            flash = held?.findEntity(named: "tool-release-puff")
        }
        guard let item, let pose, let held else { return }
        let shape = Self.prototype(item.kind)
        let palm = laser?.grip ?? grip.position(relativeTo: puppet)
        held.position = palm
        let aim = SIMD3<Float>(cos(pose.toolPitch), sin(pose.toolPitch), 0)
        let target = laser?.outlet ?? outlet ?? (palm + aim * shape.length)
        let reach = DioramaTerrainWorkMotion.ToolAim(from: palm, toward: target, restLength: shape.length, reach: shape.reach)
        held.orientation = .init(from: [1, 0, 0], to: reach.direction)
        held.scale.x = reach.scale
        flash?.isEnabled = item.output == .shot(age: 0) && !reducedMotion
    }

    private static func prototype(_ kind: Kind) -> Model {
        if let model = prototypes[kind] { return model }
        let root = Entity()
        root.name = "held-tool-\(kind.rawValue)"
        let length: Float
        let reach: ClosedRange<Float>
        switch kind {
        case .bazooka:
            length = 4.72
            reach = length...length
            root.addChild(DioramaCraft.box([6.18, 1.28, 1.25], glaze, radius: 0.33, at: [1.51, 0.05, 0]))
            root.addChild(DioramaCraft.oval([1.40, 1.77, 1.77], DioramaCraft.wood, at: [-1.41, 0.05, 0]))
            root.addChild(DioramaCraft.box([0.64, 1.37, 0.70], DioramaCraft.woodLight, radius: 0.19, at: [0, -0.64, 0]))
            for x: Float in [0.72, 3.96] {
                root.addChild(DioramaCraft.oval([0.48, 1.54, 1.55], DioramaCraft.brass, at: [x, 0.05, 0]))
            }
            root.addChild(DioramaCraft.oval([0.19, 1.07, 1.07], DioramaCraft.slate, at: [4.62, 0.04, 0]))
        case .mortar:
            length = 3.04
            reach = length...length
            root.addChild(DioramaCraft.box([3.62, 1.26, 1.28], DioramaCraft.iron, radius: 0.32, at: [1.08, 0, 0]))
            root.addChild(DioramaCraft.oval([0.65, 2.45, 2.33], DioramaCraft.wood, at: [-0.83, -0.06, 0]))
            root.addChild(DioramaCraft.oval([0.73, 1.56, 1.58], DioramaCraft.brass, at: [2.59, 0, 0]))
            root.addChild(DioramaCraft.oval([0.23, 1.10, 1.13], DioramaCraft.slate, at: [2.92, 0, 0]))
        case .laser:
            length = 3.18
            reach = 1.10...6.70
            root.addChild(DioramaCraft.box([3.95, 1.37, 1.34], DioramaCraft.slate, radius: 0.35, at: [0.92, 0, 0]))
            root.addChild(DioramaCraft.box([1.55, 0.96, 1.53], glaze, radius: 0.33, at: [0.17, -0.66, 0]))
            root.addChild(DioramaCraft.oval([0.57, 2.07, 1.97], DioramaCraft.brass, at: [2.83, 0, 0]))
            root.addChild(DioramaCraft.oval([0.21, 1.56, 1.48], lens, at: [3.07, 0, 0]))
        case .neoLaser:
            length = DioramaLaserMount.gripToOutlet
            reach = 1.20...1.70
            root.addChild(DioramaCraft.box([2.20, 1.18, 1.07], glaze, radius: 0.33, at: [0.05, 0, 0]))
            root.addChild(DioramaCraft.oval([0.66, 1.30, 1.18], DioramaCraft.slate, at: [-1.03, 0, 0]))
            root.addChild(DioramaCraft.box([0.52, 0.86, 0.68], DioramaCraft.wood, radius: 0.12, at: [-0.12, -0.44, 0]))
            root.addChild(DioramaCraft.oval([0.43, 1.54, 1.36], DioramaCraft.brass, at: [1.11, 0, 0]))
            root.addChild(DioramaCraft.oval([0.18, 1.12, 1.04], lens, at: [1.34, 0, 0]))
        case .flame:
            length = 2.61
            reach = 0.81...4.54
            root.addChild(DioramaCraft.box([2.67, 0.72, 0.73], DioramaCraft.iron, radius: 0.23, at: [0.75, 0, 0]))
            root.addChild(DioramaCraft.oval([1.44, 1.76, 1.43], DioramaCraft.clay, at: [-0.34, -0.42, 0]))
            root.addChild(DioramaCraft.oval([0.48, 1.29, 1.31], DioramaCraft.brass, at: [2.31, 0, 0]))
            root.addChild(DioramaCraft.oval([0.19, 0.78, 0.80], DioramaCraft.slate, at: [2.51, 0, 0]))
        case .filler:
            length = 3.32
            reach = 1.20...6.30
            root.addChild(DioramaCraft.oval([2.67, 2.21, 2.47], glaze, at: [0.69, -0.50, 0]))
            root.addChild(DioramaCraft.box([2.02, 0.62, 1.39], glaze, radius: 0.24, at: [2.17, -0.05, 0]))
            root.addChild(DioramaCraft.oval([0.36, 0.70, 1.30], DioramaCraft.brass, at: [3.10, -0.01, 0]))
        case .sand:
            length = 3.13
            reach = 1.20...6.30
            root.addChild(DioramaCraft.oval([3.82, 2.48, 2.41], felt, at: [0.42, -0.48, 0]))
            root.addChild(DioramaCraft.oval([1.38, 1.18, 1.37], DioramaCraft.ochre, at: [2.37, -0.02, 0]))
            root.addChild(DioramaCraft.oval([0.35, 1.31, 1.48], DioramaCraft.rootTip, at: [2.09, 0, 0]))
        case .glue:
            length = 3.06
            reach = 1.20...6.30
            root.addChild(DioramaCraft.box([3.02, 1.92, 1.63], DioramaCraft.rootTip, radius: 0.56, at: [0.70, -0.11, 0]))
            root.addChild(DioramaCraft.box([0.96, 1.95, 1.68], glaze, radius: 0.40, at: [0.37, -0.11, 0]))
            root.addChild(DioramaCraft.oval([1.10, 0.66, 0.69], DioramaCraft.brass, at: [2.48, 0, 0]))
        }
        let mouth = Entity()
        mouth.name = "tool-outlet"
        mouth.position.x = length
        root.addChild(mouth)
        if kind == .bazooka || kind == .mortar {
            let flash = Entity()
            flash.name = "tool-release-puff"
            flash.isEnabled = false
            flash.addChild(DioramaCraft.oval([2.44, 1.25, 1.45], puff, at: [0.63, 0.07, 0]))
            flash.addChild(DioramaCraft.oval([1.16, 1.88, 1.06], DioramaCraft.ochre, at: [0.39, -0.05, 0.06]))
            mouth.addChild(flash)
        }
        let ready = Model(root: root, length: length, reach: reach)
        prototypes[kind] = ready
        return ready
    }
}
