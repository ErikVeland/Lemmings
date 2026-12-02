import LemmingsDiorama
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaPuppetFace {
    private static let bead = DioramaCraft.finish(UIColor(red: 0.115, green: 0.083, blue: 0.057, alpha: 1), roughness: 0.42)
    private static let thread = DioramaCraft.finish(UIColor(red: 0.29, green: 0.19, blue: 0.13, alpha: 1), roughness: 0.97)
    private static let browThread = DioramaCraft.finish(UIColor(red: 0.37, green: 0.29, blue: 0.16, alpha: 1), roughness: 0.98)
    private static let lips: [DioramaPuppetExpression.Mouth: MeshResource] = [
        .smile: stitchedSmile(halfWidth: 0.17, curve: 0.064),
        .concentrate: stitchedSmile(halfWidth: 0.13, curve: -0.021),
        .grin: openMouth(halfWidth: 0.23, height: 0.033, smile: 0.038),
        .gasp: openMouth(halfWidth: 0.16, height: 0.052, smile: 0)
    ]
    private static let lidShape = stitch(width: 0.12, arch: -0.033, thickness: 0.017)
    private static let browShape = stitch(width: 0.17, arch: 0.069, thickness: 0.026)

    let entity = Entity()
    private let eyes = [Eye(side: -1), Eye(side: 1)]
    private let mouth = ModelEntity(mesh: lips[.smile] ?? DioramaCraft.sphere, materials: [thread])
    private var lastMouth = DioramaPuppetExpression.Mouth.smile

    init() {
        for eye in eyes { entity.addChild(eye.root) }
        entity.addChild(mouth)
    }

    func apply(_ expression: DioramaPuppetExpression) {
        if lastMouth != expression.mouth, let mesh = Self.lips[expression.mouth] {
            mouth.model?.mesh = mesh
            lastMouth = expression.mouth
        }
        for eye in eyes { eye.apply(expression) }
    }

    @MainActor
    private struct Eye {
        let side: Float
        let root = Entity()
        let bead = DioramaCraft.oval([0.14, 0.26, 0.20], DioramaPuppetFace.bead)
        let lid = DioramaCraft.form(DioramaPuppetFace.lidShape, DioramaPuppetFace.thread)
        let brow = DioramaCraft.form(DioramaPuppetFace.browShape, DioramaPuppetFace.browThread)

        init(side: Float) {
            self.side = side
            root.addChild(bead)
            root.addChild(lid)
            root.addChild(brow)
        }

        func apply(_ expression: DioramaPuppetExpression) {
            let closed = expression.openness <= 0.16
            bead.isEnabled = !closed
            lid.isEnabled = closed
            let angle = side * 0.66 + expression.gaze.x * 0.027
            let centre = 0.613 + expression.gaze.y * 0.010
            let surprise = max(0, (expression.pupil - 0.54) * 0.61)
            bead.scale = [0.14, (0.265 + surprise * 0.10) * min(1.15, expression.openness), 0.195 + surprise * 0.06]
            attach(bead, t: centre, angle: angle, depth: 0.044)
            attach(lid, t: 0.610, angle: side * 0.66, depth: 0.040)

            let height = 0.723 + (expression.brow.height - 0.80) * 0.53 + expression.brow.asymmetry * side * 0.75
            let turn = (expression.brow.innerLift - 0.012) * side * 8.2
            attach(brow, t: height, angle: side * 0.66, depth: 0.045, turn: turn)
            brow.scale.y = 0.79 + expression.brow.arch * 12
        }

        private func attach(_ facePart: Entity, t: Float, angle: Float, depth: Float, turn: Float = 0) {
            let normal = SIMD3<Float>(cos(angle), 0, sin(angle))
            facePart.position = DioramaPuppetSculpt.headPoint(t, angle) + normal * depth
            facePart.orientation = simd_quatf(from: [1, 0, 0], to: normal) * .init(angle: turn, axis: [1, 0, 0])
        }
    }

    private static func stitch(width: Float, arch: Float, thickness: Float) -> MeshResource {
        var strand = DioramaCraftMesh()
        let span: [Float] = [-1, -0.62, -0.25, 0.2, 0.56, 1]
        let path = span.map { u in SIMD3<Float>(-0.006 * u * u, arch * (1 - u * u), width * u) }
        strand.tube(path, radii: [0.006, thickness * 0.8, thickness, thickness, thickness * 0.85, 0.005], sides: 6)
        return strand.resource() ?? DioramaCraft.sphere
    }

    private static func stitchedSmile(halfWidth: Float, curve: Float) -> MeshResource {
        var strand = DioramaCraftMesh()
        let line: [Float] = [-1, -0.67, -0.3, 0, 0.3, 0.67, 1]
        let points = line.map { u in
            DioramaPuppetSculpt.headPoint(0.305 + curve * u * u * 0.40, halfWidth * (u + 0.10)) + [0.030, 0, 0]
        }
        strand.tube(points, radii: [0.006, 0.012, 0.019, 0.020, 0.019, 0.012, 0.006], sides: 6)
        return strand.resource() ?? DioramaCraft.sphere
    }

    private static func openMouth(halfWidth: Float, height: Float, smile: Float) -> MeshResource {
        var surface = DioramaCraftMesh()
        surface.vertex(DioramaPuppetSculpt.headPoint(0.305, 0) + [0.044, 0, 0], normal: [1, 0, 0], uv: .zero)
        let edges = 20
        for index in 0..<edges {
            let turn = Float(index) * 2 * .pi / Float(edges)
            let x = cos(turn)
            let position = DioramaPuppetSculpt.headPoint(0.305 + smile * x * x - height * sin(turn), halfWidth * x)
            surface.vertex(position + [0.039, 0, 0], normal: [1, 0, 0], uv: .zero)
            surface.indices += [0, UInt32(index + 1), UInt32((index + 1) % edges + 1)]
        }
        return surface.resource() ?? DioramaCraft.sphere
    }
}
