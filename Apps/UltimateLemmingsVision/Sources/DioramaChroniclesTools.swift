import LemmingsMobileCore
import RealityKit
import simd

@MainActor
enum DioramaChroniclesTools {
    typealias Kind = MobileDioramaChroniclesTool.Kind
    private static var templates: [Kind: Entity] = [:]
    private static let terracotta = DioramaCraft.finish(.init(red: 0.78, green: 0.41, blue: 0.21, alpha: 1), roughness: 0.92)
    private static let cream = DioramaCraft.finish(.init(red: 0.93, green: 0.79, blue: 0.54, alpha: 1), roughness: 0.84)
    private static let teal = DioramaCraft.finish(.init(red: 0.22, green: 0.61, blue: 0.62, alpha: 1), roughness: 0.82)
    private static let plum = DioramaCraft.finish(.init(red: 0.38, green: 0.21, blue: 0.35, alpha: 1), roughness: 0.71)

    static func resting(_ tool: Kind) -> Entity {
        let root = Entity()
        let socket = DioramaCraft.oval([6.19, 0.68, 4.37], DioramaCraft.wood, at: [0, 0.16, 0])
        let item = make(tool)
        item.position = [0, tool == .spade ? 2.20 : 1.64, 0]
        if tool == .spade { item.orientation = .init(angle: 0.42, axis: [0, 0, 1]) }
        root.addChild(socket)
        root.addChild(item)
        return root
    }

    static func make(_ tool: Kind) -> Entity {
        if let template = templates[tool] { return template.clone(recursive: true) }
        let root = Entity()
        switch tool {
        case .bricks:
            root.addChild(DioramaCraft.box([2.02, 0.70, 2.73], terracotta, radius: 0.17, at: [0, -0.21, 0]))
            for side: Float in [-1, 1] {
                root.addChild(DioramaCraft.box([1.79, 0.56, 1.28], DioramaCraft.ochre, radius: 0.13,
                                              at: [0.10 * side, 0.37, 0.73 * side]))
            }
        case .spade:
            root.addChild(DioramaCraft.box([4.82, 0.27, 0.30], DioramaCraft.woodLight, radius: 0.13))
            let edge = DioramaCraft.box([1.96, 0.38, 2.11], DioramaCraft.iron, radius: 0.16, at: [2.61, 0, 0])
            root.addChild(edge)
            root.addChild(DioramaCraft.box([0.47, 0.25, 1.92], DioramaCraft.brass, radius: 0.07, at: [3.44, -0.03, 0]))
            root.addChild(DioramaCraft.box([0.33, 0.42, 1.27], DioramaCraft.wood, radius: 0.13, at: [-2.38, 0, 0]))
        case .bomb:
            root.addChild(DioramaCraft.oval([2.63, 2.66, 2.55], plum))
            root.addChild(DioramaCraft.box([0.57, 0.61, 0.63], DioramaCraft.brass, radius: 0.12, at: [0, 1.27, 0]))
            tube(on: root, material: DioramaCraft.thread, path: [[0, 1.39, 0], [0.20, 1.85, 0], [0.55, 1.99, 0]], radius: 0.11)
        case .grenade:
            root.addChild(DioramaCraft.oval([1.78, 2.49, 1.76], teal))
            for height: Float in [-0.47, 0.27] {
                root.addChild(DioramaCraft.oval([1.89, 0.26, 1.87], DioramaCraft.brass, at: [0, height, 0]))
            }
            root.addChild(DioramaCraft.box([0.86, 0.45, 0.40], DioramaCraft.iron, radius: 0.09, at: [0.20, 1.19, 0]))
        case .hadoken:
            root.addChild(DioramaCraft.oval([2.19, 2.24, 2.19], terracotta))
            root.addChild(DioramaCraft.oval([1.43, 1.50, 1.43], cream, at: [0.47, 0.25, 0.24]))
            root.addChild(DioramaCraft.oval([2.44, 0.27, 2.38], DioramaCraft.brass))
        case .sucker:
            for side: Float in [-1, 1] {
                root.addChild(DioramaCraft.oval([0.77, 1.88, 1.65], teal, at: [0.18, 0.02, 0.94 * side]))
                root.addChild(DioramaCraft.oval([0.31, 0.76, 0.76], DioramaCraft.brass, at: [-0.25, 0.02, 0.94 * side]))
            }
            root.addChild(DioramaCraft.box([0.61, 0.36, 2.01], DioramaCraft.wood, radius: 0.14))
        case .shimmy:
            tube(on: root, material: DioramaCraft.brass,
                 path: [[-0.15, 0.04, -1.08], [-0.11, 1.37, -1.01], [0.02, 1.89, 0],
                        [-0.11, 1.37, 1.01], [-0.15, 0.04, 1.08]], radius: 0.18)
            root.addChild(DioramaCraft.box([0.66, 0.43, 2.72], DioramaCraft.woodLight, radius: 0.12))
        case .umbrella:
            let folded = DioramaCraft.oval([3.89, 0.99, 1.25], cream, at: [0.66, 0.0, 0])
            root.addChild(folded)
            root.addChild(DioramaCraft.box([0.47, 1.05, 1.32], teal, radius: 0.15, at: [0.36, 0, 0]))
            tube(on: root, material: DioramaCraft.wood,
                 path: [[-0.78, 0, 0], [-1.67, 0, 0], [-1.94, 0.27, 0], [-1.79, 0.52, 0]], radius: 0.13)
        case .swimmer:
            let path = (0...24).map { index -> SIMD3<Float> in
                let angle = Float(index) * .pi / 12
                return [cos(angle) * 1.66, sin(angle) * 1.66, 0]
            }
            tube(on: root, material: terracotta, path: path, radius: 0.37)
            for index in 0..<4 {
                let start = index * 6
                tube(on: root, material: cream, path: Array(path[start...(start + 2)]), radius: 0.415)
            }
        case .clock:
            root.addChild(DioramaCraft.oval([2.78, 2.83, 0.83], DioramaCraft.brass))
            root.addChild(DioramaCraft.oval([2.28, 2.33, 0.55], cream, at: [0, 0, 0.23]))
            root.addChild(DioramaCraft.box([0.14, 0.84, 0.13], DioramaCraft.iron, radius: 0.03, at: [0, 0.34, 0.53]))
            let hand = DioramaCraft.box([0.94, 0.14, 0.13], DioramaCraft.iron, radius: 0.03, at: [0.30, 0, 0.53])
            hand.orientation = .init(angle: -0.39, axis: [0, 0, 1])
            root.addChild(hand)
            root.addChild(DioramaCraft.oval([0.68, 0.47, 0.77], DioramaCraft.iron, at: [0, 1.34, 0]))
        }
        templates[tool] = root
        return root.clone(recursive: true)
    }

    private static func tube(on root: Entity, material: PhysicallyBasedMaterial, path: [SIMD3<Float>], radius: Float) {
        var mesh = DioramaCraftMesh()
        mesh.tube(path, radii: Array(repeating: radius, count: path.count))
        if let surface = mesh.resource() { root.addChild(DioramaCraft.form(surface, material)) }
    }
}
