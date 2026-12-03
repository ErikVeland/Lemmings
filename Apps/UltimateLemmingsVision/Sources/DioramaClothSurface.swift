import LemmingsDiorama
import RealityKit
import simd

@MainActor
final class DioramaClothSurface {
    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var uv: SIMD2<Float>
    }

    private static let geometry: (vertices: [Vertex], indices: [UInt32], coatIndexCount: Int) = {
        let coat = DioramaPuppetSculpt.coatGeometry
        let thread = DioramaPuppetSculpt.stitchGeometry
        func vertices(_ shape: DioramaCraftMesh) -> [Vertex] {
            shape.positions.indices.map {
                Vertex(position: shape.positions[$0], normal: shape.normals[$0], uv: shape.uv[$0])
            }
        }
        return (vertices(coat) + vertices(thread),
                coat.indices + thread.indices.map { $0 + UInt32(coat.positions.count) }, coat.indices.count)
    }()

    let entity: ModelEntity
    private let mesh: LowLevelMesh
    private var previous = SIMD2<Float>.zero

    init(material: PhysicallyBasedMaterial) throws {
        let geometry = Self.geometry
        var descriptor = LowLevelMesh.Descriptor()
        descriptor.vertexCapacity = geometry.vertices.count
        descriptor.indexCapacity = geometry.indices.count
        descriptor.indexType = .uint32
        descriptor.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
            .init(semantic: .uv0, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.uv)!)
        ]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        let mesh = try LowLevelMesh(descriptor: descriptor)
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            geometry.vertices.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        mesh.withUnsafeMutableIndices { raw in
            geometry.indices.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        let bounds = BoundingBox(min: [-4, -1.5, -3], max: [4, 3.2, 3])
        mesh.parts.replaceAll([
            .init(indexCount: geometry.coatIndexCount, topology: .triangle, materialIndex: 0, bounds: bounds),
            .init(indexOffset: geometry.coatIndexCount * MemoryLayout<UInt32>.stride,
                  indexCount: geometry.indices.count - geometry.coatIndexCount, topology: .triangle,
                  materialIndex: 1, bounds: bounds)
        ])
        self.mesh = mesh
        entity = ModelEntity(mesh: try MeshResource(from: mesh), materials: [material, DioramaPuppetSculpt.thread])
    }

    func apply(_ cloth: DioramaCloth) {
        guard simd_length_squared(previous - cloth.displacement) > 0.000004
                || (cloth.displacement == .zero && previous != .zero) else { return }
        previous = cloth.displacement
        let rest = Self.geometry.vertices
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            for index in rest.indices where rest[index].position.y < 1.94 {
                let vertex = rest[index]
                let delta = cloth.offset(at: vertex.position)
                let falloff = max(0.05, 1.94 - vertex.position.y)
                let slope = vertex.position.y > 0 ? -2 * delta / falloff : .zero
                var normal = vertex.normal
                normal.y -= simd_dot(slope, normal) / (1 + slope.y)
                vertices[index].position = vertex.position + delta
                vertices[index].normal = simd_normalize(normal)
            }
        }
    }
}
