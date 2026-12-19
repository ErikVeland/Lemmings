import LemmingsDiorama
import RealityKit
import simd

@MainActor
final class DioramaTerrainWorkRig {
    private typealias Tool = DioramaTerrainWorkMotion.Tool

    private struct Prototype {
        let model: Entity
        let length: Float
        let reach: ClosedRange<Float>
    }

    private static var prototypes: [Tool: Prototype] = [:]
    private let puppet: Entity
    private let near: Entity
    private let far: Entity
    private var current: Tool?
    private var held: Entity?
    private var spinner: Entity?
    private var malletHandle: Entity?
    private var malletHead: Entity?

    init(puppet: Entity, near: Entity, far: Entity) {
        self.puppet = puppet
        self.near = near
        self.far = far
    }

    func draw(_ motion: DioramaTerrainWorkMotion?, contact: SIMD3<Float>?, mirrorMallet: Bool, reducedMotion: Bool) {
        let next = motion?.tool
        if next != current {
            held?.removeFromParent()
            held = nil
            spinner = nil
            malletHandle = nil
            malletHead = nil
            current = next
            if let next {
                let model = Self.prototype(next).model.clone(recursive: true)
                model.name = "work-tool-\(next.rawValue)"
                puppet.addChild(model)
                held = model
                spinner = model.findEntity(named: "work-auger-bit")
                malletHandle = model.findEntity(named: "work-mallet-handle")
                malletHead = model.findEntity(named: "work-mallet-head")
            }
        }
        guard let kind = next, let motion, let held else { return }
        let palm = (mirrorMallet ? far : near).position(relativeTo: puppet)
        if kind.material {
            let other = far.position(relativeTo: puppet)
            let across = palm - other
            held.position = kind == .seed ? palm : (palm + other) * 0.5
            let rotation = simd_length_squared(across) > 0.001
                ? simd_quatf(from: [0, 0, 1], to: simd_normalize(across))
                : simd_quatf(angle: 0, axis: [0, 1, 0])
            held.orientation = rotation * .init(angle: kind == .block ? 0.17 : -0.20, axis: [0, 0, 1])
            held.scale = .one
            return
        }
        let shape = Self.prototype(kind)
        held.position = palm
        let swingDirection = mirrorMallet ? motion.aim * [1, 1, -1] : motion.aim
        let tip = contact ?? (palm + simd_normalize(swingDirection) * shape.length)
        let aim = DioramaTerrainWorkMotion.ToolAim(from: palm, toward: tip, restLength: shape.length, reach: shape.reach)
        held.orientation = .init(from: [1, 0, 0], to: aim.direction)
        if let handle = malletHandle, let head = malletHead {
            handle.scale.x = aim.length + 0.20
            handle.position.x = handle.scale.x * 0.5 - 0.43
            head.position.x = aim.length
        } else {
            held.scale = [aim.scale, 1, 1]
        }
        spinner?.orientation = .init(angle: reducedMotion ? 0 : motion.bitTurn, axis: [1, 0, 0])
    }

    private static func prototype(_ tool: Tool) -> Prototype {
        if let ready = prototypes[tool] { return ready }
        let model = Entity()
        let length: Float
        let reach: ClosedRange<Float>
        switch tool {
        case .brick:
            length = 1
            reach = 1...1
            model.addChild(DioramaPuppetTools.make(.brick))
        case .block:
            length = 1
            reach = 1...1
            model.addChild(DioramaCraft.box([1.06, 0.91, 2.06], DioramaCraft.ochre, radius: 0.13, at: [0.27, 0, 0]))
            model.addChild(DioramaCraft.box([0.80, 0.19, 1.94], DioramaCraft.clay, radius: 0.07, at: [0.28, 0.47, 0]))
        case .seed:
            length = 1
            reach = 1...1
            let kernel = DioramaCraft.oval([0.88, 0.61, 0.66], DioramaCraft.ochre, at: [0.23, 0.05, 0])
            kernel.orientation = .init(angle: 0.39, axis: [0, 0, 1])
            model.addChild(kernel)
        case .mallet:
            length = 2.27
            reach = 0.65...7.25
            let handle = DioramaCraft.box([1, 0.27, 0.28], DioramaCraft.wood, radius: 0.12, at: .zero)
            handle.name = "work-mallet-handle"
            model.addChild(handle)
            let head = Entity()
            head.name = "work-mallet-head"
            head.position.x = length
            head.addChild(DioramaCraft.box([0.72, 1.46, 0.78], DioramaCraft.woodLight, radius: 0.20, at: [-0.37, 0, 0]))
            head.addChild(DioramaCraft.box([0.13, 1.26, 0.72], DioramaCraft.brass, radius: 0.045, at: [-0.065, 0, 0]))
            for side: Float in [-1, 1] {
                head.addChild(DioramaCraft.box([0.67, 0.16, 0.75], DioramaCraft.brass, radius: 0.05, at: [-0.37, side * 0.52, 0]))
            }
            let tip = Entity()
            tip.name = "work-tool-contact-tip"
            head.addChild(tip)
            model.addChild(head)
        case .pick:
            let point = SIMD3<Float>(1.01, 1.00, 0)
            length = simd_length(point)
            reach = 0.68...4.9
            let pick = DioramaPuppetTools.make(.pick)
            pick.orientation = .init(from: simd_normalize(point), to: [1, 0, 0])
            model.addChild(pick)
        case .blade:
            length = 4.16
            reach = 1.40...10.9
            model.addChild(DioramaCraft.box([0.90, 0.39, 0.41], DioramaCraft.wood, radius: 0.12, at: [0.06, 0, 0]))
            model.addChild(DioramaCraft.oval([0.26, 1.27, 0.96], DioramaCraft.brass, at: [0.53, 0, 0]))
            var mesh = DioramaCraftMesh()
            mesh.tube([[0.53, 0, 0], [1.52, 0, 0], [3.53, 0, 0], [length, 0, 0]],
                      radii: [0.21, 0.18, 0.10, 0.018], sides: 4)
            if let resource = mesh.resource() { model.addChild(DioramaCraft.form(resource, DioramaCraft.iron)) }
        case .scoop:
            length = 3.49
            reach = 1.26...6.4
            model.addChild(DioramaCraft.box([2.93, 0.24, 0.29], DioramaCraft.woodLight, radius: 0.11, at: [0.93, 0, 0]))
            model.addChild(DioramaCraft.oval([1.68, 0.46, 1.64], DioramaCraft.iron, at: [2.64, 0, 0]))
            model.addChild(DioramaCraft.oval([1.27, 0.19, 1.32], DioramaCraft.brass, at: [2.70, 0.16, 0]))
        case .club:
            length = 3.96
            reach = 1.15...9.3
            model.addChild(DioramaCraft.box([2.96, 0.45, 0.48], DioramaCraft.wood, radius: 0.18, at: [1.09, 0, 0]))
            model.addChild(DioramaCraft.oval([2.45, 0.96, 0.99], DioramaCraft.woodLight, at: [2.73, 0, 0]))
            for x: Float in [2.39, 3.11] {
                model.addChild(DioramaCraft.oval([0.24, 1.00, 1.03], DioramaCraft.brass, at: [x, 0, 0]))
            }
        case .auger:
            length = 3.24
            reach = 1.20...7.1
            model.addChild(DioramaCraft.box([1.84, 0.83, 0.73], DioramaCraft.wood, radius: 0.18, at: [0.37, 0, 0]))
            model.addChild(DioramaCraft.oval([0.33, 0.96, 0.84], DioramaCraft.brass, at: [1.28, 0, 0]))
            let bit = Entity()
            bit.name = "work-auger-bit"
            let coil = (0...30).map { i -> SIMD3<Float> in
                let t = Float(i) / 30
                let angle = t * .pi * 4.6
                let radius = 0.37 * (1 - t * 0.92)
                return [1.34 + 1.90 * t, radius * cos(angle), radius * sin(angle)]
            }
            var mesh = DioramaCraftMesh()
            mesh.tube(coil, radii: Array(repeating: 0.12, count: coil.count), sides: 7)
            if let shape = mesh.resource() { bit.addChild(DioramaCraft.form(shape, DioramaCraft.iron)) }
            model.addChild(bit)
        }
        if !tool.material && tool != .mallet {
            let tip = Entity()
            tip.name = "work-tool-contact-tip"
            tip.position = [length, 0, 0]
            model.addChild(tip)
        }
        let ready = Prototype(model: model, length: length, reach: reach)
        prototypes[tool] = ready
        return ready
    }
}
