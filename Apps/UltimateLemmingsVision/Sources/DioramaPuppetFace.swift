import LemmingsDiorama
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaPuppetFace {
    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    private static let white = DioramaCraft.finish(UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1), roughness: 0.44)
    private static let black = DioramaCraft.finish(UIColor(red: 0.021, green: 0.024, blue: 0.038, alpha: 1), roughness: 0.24)
    private static let thread = DioramaCraft.finish(UIColor(red: 0.32, green: 0.18, blue: 0.12, alpha: 1), roughness: 0.94)
    private static let browThread = DioramaCraft.finish(UIColor(red: 0.16, green: 0.24, blue: 0.047, alpha: 1), roughness: 0.93)
    private static let browSegments = 12
    private struct Details {
        let lips: [DioramaPuppetExpression.Mouth: MeshResource]
        let blinkStitches: [MeshResource]
    }
    private static let standard = makeDetails(elongated: false)
    private static let longDetails = makeDetails(elongated: true)

    private static func makeDetails(elongated: Bool) -> Details {
        let width: Float = elongated ? 1.36 : 1
        let lips: [DioramaPuppetExpression.Mouth: MeshResource] = [
            .smile: stitchedSmile(halfWidth: 0.30 * width, curve: 0.110, elongated: elongated),
            .concentrate: stitchedSmile(halfWidth: 0.20 * width, curve: -0.028, elongated: elongated),
            .grin: openMouth(halfWidth: 0.33 * width, height: 0.043 * width, smile: 0.054, elongated: elongated),
            .gasp: openMouth(halfWidth: 0.19 * width, height: 0.064 * width, smile: 0, elongated: elongated)
        ]
        let blinkStitches = [-1 as Float, 1].compactMap { side -> MeshResource? in
            var strand = DioramaCraftMesh()
            let sweep: [Float] = [-0.25, -0.13, 0, 0.13, 0.25]
            let points = sweep.map { angle in
                let around = side * (elongated ? 0.57 : 0.53) + angle
                let point = DioramaPuppetSculpt.headPoint(0.615 + abs(angle) * 0.09, around, elongated: elongated)
                return point + SIMD3(cos(around), 0, sin(around)) * 0.034
            }
            strand.tube(points, radii: [0.011, 0.023, 0.026, 0.023, 0.011], sides: 6)
            return strand.resource()
        }
        return Details(lips: lips, blinkStitches: blinkStitches)
    }

    private static let patch: (points: [SIMD2<Float>], triangles: [UInt32]) = {
        let edges = 24
        var points: [SIMD2<Float>] = [.zero]
        var triangles: [UInt32] = []
        for (ring, radius) in ([0.33, 0.68, 1] as [Float]).enumerated() {
            let start = 1 + ring * edges
            for edge in 0..<edges {
                let turn = Float(edge) * 2 * .pi / Float(edges)
                points.append([radius * cos(turn), -radius * sin(turn)])
                let current = UInt32(start + edge)
                let next = UInt32(start + (edge + 1) % edges)
                if ring == 0 {
                    triangles += [0, current, next]
                } else {
                    let inner = current - UInt32(edges), innerNext = next - UInt32(edges)
                    triangles += [inner, current, innerNext, innerNext, current, next]
                }
            }
        }
        return (points, triangles)
    }()

    let entity = Entity()
    private let elongated: Bool
    private let details: Details
    private let eyes: ModelEntity
    private let eyeSurface: LowLevelMesh?
    private let mouth: ModelEntity
    private let eyelids = Entity()
    private var lastEye: DioramaPuppetExpression?
    private var lastMouth: DioramaPuppetExpression.Mouth = .smile

    init(elongated: Bool = false) {
        self.elongated = elongated
        details = elongated ? Self.longDetails : Self.standard
        mouth = ModelEntity(mesh: details.lips[.smile] ?? DioramaCraft.sphere, materials: [Self.thread])
        if let mesh = try? Self.makeEyeSurface(), let resource = try? MeshResource(from: mesh) {
            eyeSurface = mesh
            eyes = ModelEntity(mesh: resource, materials: [Self.white, Self.black, Self.browThread])
            entity.addChild(eyes)
        } else {
            eyeSurface = nil
            eyes = ModelEntity()
            for side: Float in [-1, 1] {
                let angle = side * (elongated ? 0.57 : 0.53)
                let patch = DioramaCraft.oval([0.20, 0.93, 0.67], Self.white,
                                              at: DioramaPuppetSculpt.headPoint(0.618, angle, elongated: elongated))
                patch.orientation = .init(angle: -angle, axis: [0, 1, 0])
                patch.addChild(DioramaCraft.oval([0.12, 0.44, 0.31], Self.black, at: [0.085, 0, 0]))
                eyes.addChild(patch)
            }
            entity.addChild(eyes)
        }
        entity.addChild(mouth)
        for mesh in details.blinkStitches { eyelids.addChild(DioramaCraft.form(mesh, Self.thread)) }
        eyelids.isEnabled = false
        entity.addChild(eyelids)
    }

    func apply(_ expression: DioramaPuppetExpression) {
        if expression.mouth != lastMouth {
            lastMouth = expression.mouth
            if let mesh = details.lips[lastMouth] { mouth.model?.mesh = mesh }
        }
        let open = expression.openness > 0.13
        eyelids.isEnabled = !open

        let filled = expression.pupil >= 0.999
        let wasFilled = (lastEye?.pupil ?? 0) >= 0.999
        guard let eyeSurface else {
            eyes.isEnabled = open
            if filled != wasFilled {
                for case let patch as ModelEntity in eyes.children {
                    patch.model?.materials = [filled ? Self.black : Self.white]
                }
            }
            lastEye = expression
            return
        }
        if filled != wasFilled { eyes.model?.materials = [filled ? Self.black : Self.white, Self.black, Self.browThread] }
        if let prior = lastEye, filled == wasFilled,
           (prior.openness > 0.13) == open,
           abs(prior.openness - expression.openness) < 0.015,
           abs(prior.pupil - expression.pupil) < 0.012,
           simd_length_squared(prior.gaze - expression.gaze) < 0.0009,
           abs(prior.brow.height - expression.brow.height) < 0.003,
           abs(prior.brow.innerLift - expression.brow.innerLift) < 0.003,
           abs(prior.brow.arch - expression.brow.arch) < 0.003,
           abs(prior.brow.asymmetry - expression.brow.asymmetry) < 0.003 { return }
        lastEye = expression

        let points = Self.patch.points
        eyeSurface.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            for layer in 0..<2 {
                for sideIndex in 0..<2 {
                    let side: Float = sideIndex == 0 ? -1 : 1
                    let offset = (layer * 2 + sideIndex) * points.count
                    let gaze = expression.gaze + [-side * 0.13, 0]
                    let shift = gaze * ((1 - expression.pupil) * 0.62 / max(1, simd_length(gaze)))
                    let openness = expression.openness * (1 + side * expression.gaze.x * 0.12)
                    for (index, point) in points.enumerated() {
                        let uv = layer == 0 ? point : shift + point * expression.pupil
                        vertices[offset + index] = Self.eyeVertex(uv, side: side, openness: openness,
                                                                  topLayer: layer == 1, open: open, elongated: elongated)
                    }
                }
            }
            let segments = Self.browSegments
            for index in 0..<2 {
                let side: Float = index == 0 ? -1 : 1
                let start = points.count * 4 + index * (segments + 1) * 2
                for segment in 0...segments {
                    let across = Float(segment) * 2 / Float(segments) - 1
                    vertices[start + segment * 2] = Self.browVertex(across, edge: -1, side: side, brow: expression.brow, elongated: elongated)
                    vertices[start + segment * 2 + 1] = Self.browVertex(across, edge: 1, side: side, brow: expression.brow, elongated: elongated)
                }
            }
        }
    }

    private static func eyeVertex(_ point: SIMD2<Float>, side: Float, openness: Float, topLayer: Bool,
                                  open: Bool, elongated: Bool) -> Vertex {
        let angle = side * (elongated ? 0.57 : 0.53) + point.x * (elongated ? 0.34 : 0.315) + side * point.y * 0.024
        let height = 0.619 + point.y * (elongated ? 0.151 : 0.142) * openness
        let normal = SIMD3<Float>(cos(angle), 0, sin(angle))
        let depth = open ? 0.023 + max(0, 1 - simd_length_squared(point)) * 0.125 + (topLayer ? 0.012 : 0) : -0.13
        let tangent = SIMD3<Float>(-sin(angle), 0, cos(angle))
        let convexNormal = normal + tangent * (point.x * 0.52) + [0, point.y * 0.35, 0]
        return Vertex(position: DioramaPuppetSculpt.headPoint(height, angle, elongated: elongated) + normal * depth,
                      normal: simd_normalize(convexNormal))
    }

    private static func browVertex(_ across: Float, edge: Float, side: Float,
                                   brow: DioramaPuppetExpression.Brow, elongated: Bool) -> Vertex {
        let angle = side * (elongated ? 0.56 : 0.52) + across * (elongated ? 0.31 : 0.29)
        let centre = max(0, 1 - across * across)
        let thickness = 0.004 + (elongated ? 0.021 : 0.014) * sqrt(centre)
        let height = brow.height - side * across * brow.innerLift + brow.arch * centre
            + side * brow.asymmetry + edge * thickness
        let normal = SIMD3<Float>(cos(angle), 0, sin(angle))
        let depth = 0.061 + centre * 0.020
        return Vertex(position: DioramaPuppetSculpt.headPoint(height, angle, elongated: elongated) + normal * depth,
                      normal: simd_normalize(normal + [0, edge * 0.24, 0]))
    }

    private static func makeEyeSurface() throws -> LowLevelMesh {
        var descriptor = LowLevelMesh.Descriptor()
        let points = patch.points.count
        let triangles = patch.triangles.count
        let eyeVertices = points * 4
        let eyeIndices = triangles * 4
        let browVertices = (browSegments + 1) * 2
        let browIndices = browSegments * 6
        descriptor.vertexCapacity = eyeVertices + browVertices * 2
        descriptor.indexCapacity = eyeIndices + browIndices * 2
        descriptor.indexType = .uint32
        descriptor.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!)
        ]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        let mesh = try LowLevelMesh(descriptor: descriptor)
        mesh.withUnsafeMutableIndices { raw in
            let indices = raw.bindMemory(to: UInt32.self)
            for eye in 0..<4 {
                for (index, vertex) in patch.triangles.enumerated() {
                    indices[eye * triangles + index] = vertex + UInt32(points * eye)
                }
            }
            for side in 0..<2 {
                for span in 0..<browSegments {
                    let start = eyeIndices + side * browIndices + span * 6
                    let first = UInt32(eyeVertices + side * browVertices + span * 2)
                    indices[start] = first
                    indices[start + 1] = first + 1
                    indices[start + 2] = first + 2
                    indices[start + 3] = first + 2
                    indices[start + 4] = first + 1
                    indices[start + 5] = first + 3
                }
            }
        }
        let bounds = BoundingBox(min: [0, 0.5, -1.6], max: [2.6, 3.3, 1.6])
        mesh.parts.replaceAll([
            .init(indexCount: triangles * 2, topology: .triangle, materialIndex: 0, bounds: bounds),
            .init(indexOffset: triangles * 2 * MemoryLayout<UInt32>.stride, indexCount: triangles * 2,
                  topology: .triangle, materialIndex: 1, bounds: bounds),
            .init(indexOffset: eyeIndices * MemoryLayout<UInt32>.stride, indexCount: browIndices * 2,
                  topology: .triangle, materialIndex: 2, bounds: bounds)
        ])
        return mesh
    }

    private static func stitchedSmile(halfWidth: Float, curve: Float, elongated: Bool) -> MeshResource {
        var strand = DioramaCraftMesh()
        let line: [Float] = [-1, -0.67, -0.3, 0, 0.3, 0.67, 1]
        let points = line.map { u in
            DioramaPuppetSculpt.headPoint(0.245 + curve * u * u * 0.40, halfWidth * u, elongated: elongated) + [0.032, 0, 0]
        }
        let radii: [Float] = [0.008, 0.017, 0.025, 0.029, 0.025, 0.017, 0.008]
        strand.tube(points, radii: elongated ? radii.map { $0 * 1.34 } : radii, sides: 7)
        return strand.resource() ?? DioramaCraft.sphere
    }

    private static func openMouth(halfWidth: Float, height: Float, smile: Float, elongated: Bool) -> MeshResource {
        var surface = DioramaCraftMesh()
        surface.vertex(DioramaPuppetSculpt.headPoint(0.25, 0, elongated: elongated) + [0.04, 0, 0], normal: [1, 0, 0], uv: .zero)
        let edges = 24
        for index in 0..<edges {
            let turn = Float(index) * 2 * .pi / Float(edges)
            let x = cos(turn)
            let position = DioramaPuppetSculpt.headPoint(0.25 + smile * x * x - height * sin(turn), halfWidth * x, elongated: elongated)
            surface.vertex(position + [0.037, 0, 0], normal: [1, 0, 0], uv: .zero)
            surface.indices += [0, UInt32(index + 1), UInt32((index + 1) % edges + 1)]
        }
        return surface.resource() ?? DioramaCraft.sphere
    }
}
