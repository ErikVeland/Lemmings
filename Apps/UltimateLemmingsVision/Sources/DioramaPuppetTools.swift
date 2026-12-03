import LemmingsDiorama
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaPuppetTools {
    private typealias Tool = DioramaPuppetAction.Tool
    private static var models: [Tool: Entity] = [:]
    private static let saddle = DioramaCraft.finish(UIColor(red: 0.35, green: 0.19, blue: 0.08, alpha: 1), roughness: 0.92)
    private static let metalEdge = DioramaCraft.finish(UIColor(red: 0.48, green: 0.49, blue: 0.41, alpha: 1),
                                                      roughness: 0.48, metal: 0.48)
    private static let amberCanvas = DioramaCraft.surface("Sandstone",
        color: UIColor(red: 0.89, green: 0.51, blue: 0.12, alpha: 1), roughness: 0.91)
    private static let umbrellaGold = DioramaCraft.finish(UIColor(red: 1, green: 0.74, blue: 0.27, alpha: 1), roughness: 0.92)

    static func clod() -> ModelEntity {
        DioramaCraft.form(DioramaCraft.sphere, DioramaCraft.clay, scale: [1.22, 0.89, 1.02])
    }

    static let wrench: Entity = {
        let model = Entity()
        model.name = "disarming-wrench"
        model.addChild(DioramaCraft.box([0.39, 1.70, 0.25], metalEdge, radius: 0.11, at: [0, 0.34, 0]))
        model.addChild(DioramaCraft.box([0.96, 0.30, 0.29], metalEdge, radius: 0.11, at: [0, 1.16, 0]))
        for side: Float in [-1, 1] {
            let jaw = DioramaCraft.box([0.29, 0.61, 0.26], metalEdge, radius: 0.11, at: [side * 0.36, 1.43, 0])
            jaw.orientation = .init(angle: -side * 0.19, axis: [0, 0, 1])
            model.addChild(jaw)
        }
        return model
    }()

    static func make(_ tool: DioramaPuppetAction.Tool) -> Entity {
        if let model = models[tool] { return model.clone(recursive: true) }
        let model = Entity()
        switch tool {
        case .mallet:
            addHandle(to: model, bottom: -0.44, top: 1.27, size: 0.15)
            let head = DioramaCraft.box([1.26, 0.61, 0.60], DioramaCraft.woodLight, radius: 0.20, at: [0.13, 1.24, 0])
            head.orientation = .init(angle: -0.14, axis: [0, 0, 1])
            model.addChild(head)
            for side: Float in [-1, 1] {
                head.addChild(DioramaCraft.box([0.12, 0.54, 0.56], DioramaCraft.brass, radius: 0.04, at: [side * 0.47, 0, 0]))
            }
        case .pick:
            addHandle(to: model, bottom: -0.93, top: 1.63, size: 0.15)
            addTube(to: model, material: metalEdge, points: [
                [-1.05, 1.33, 0], [-0.63, 1.66, 0], [-0.16, 1.78, 0],
                [0.32, 1.68, 0], [0.74, 1.38, 0], [1.01, 1.00, 0]
            ], radii: [0.035, 0.13, 0.19, 0.16, 0.09, 0.014])
            model.addChild(DioramaCraft.box([0.29, 0.33, 0.32], DioramaCraft.brass, radius: 0.065, at: [0, 1.67, 0]))
        case .brick:
            let stone = DioramaCraft.box([1.19, 0.53, 2.82], DioramaCraft.stone, radius: 0.13, at: [0.22, -0.17, 0])
            model.addChild(stone)
            for side: Float in [-1, 1] {
                let glint = DioramaCraft.box([0.78, 0.07, 0.10], DioramaCraft.rootTip, radius: 0.03, at: [0.29, 0.09, side * 0.91])
                glint.orientation = .init(angle: 0.22 * side, axis: [0, 1, 0])
                model.addChild(glint)
            }
        case .canopy:
            makeCanopy(on: model)
        }
        models[tool] = model
        return model.clone(recursive: true)
    }

    private static func addHandle(to model: Entity, bottom: Float, top: Float, size: Float) {
        addTube(to: model, material: DioramaCraft.woodLight,
                points: [[-0.08, bottom, 0.04], [0, 0, 0], [0.06, top * 0.59, 0.02], [0.015, top, 0]],
                radii: [size * 1.08, size, size * 0.87, size * 0.80])
        for y: Float in [-0.18, 0.17] {
            addTube(to: model, material: saddle, points: [[-0.003, y - 0.032, 0], [0.003, y + 0.032, 0]],
                    radii: [size * 1.10, size * 1.10])
        }
    }

    private static func makeCanopy(on model: Entity) {
        addHandle(to: model, bottom: -0.46, top: 4.0, size: 0.115)
        var cover = DioramaCraftMesh()
        cover.loft([(2.83, 0, 2.76, 2.60), (3.00, 0, 2.70, 2.54), (3.55, 0, 2.30, 2.16),
                    (4.03, 0, 1.64, 1.55), (4.37, 0, 0.78, 0.74), (4.48, 0, 0.10, 0.10)])
        var canvas = amberCanvas
        canvas.baseColor.tint = UIColor(red: 1, green: 0.83, blue: 0.49, alpha: 1)
        if let mesh = cover.resource() { model.addChild(DioramaCraft.form(mesh, canvas)) }
        for panel in 0..<8 {
            let angle = Float(panel) * .pi / 4
            let c = cos(angle), s = sin(angle)
            addTube(to: model, material: umbrellaGold, points: [
                [c * 0.13, 4.48, s * 0.13], [c * 0.80, 4.37, s * 0.75],
                [c * 1.67, 4.03, s * 1.57], [c * 2.33, 3.55, s * 2.18], [c * 2.78, 2.86, s * 2.61]
            ], radii: [0.030, 0.043, 0.051, 0.055, 0.065])
        }
        model.addChild(DioramaCraft.oval([0.25, 0.31, 0.25], DioramaCraft.brass, at: [0, 4.52, 0]))
    }

    private static func addTube(to model: Entity, material: PhysicallyBasedMaterial,
                                points: [SIMD3<Float>], radii: [Float]) {
        var tube = DioramaCraftMesh()
        tube.tube(points, radii: radii, sides: 10)
        if let mesh = tube.resource() { model.addChild(DioramaCraft.form(mesh, material)) }
    }
}
