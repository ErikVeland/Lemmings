import Metal
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaCraft {
    static let clay = surface("Clay", color: UIColor(red: 0.66, green: 0.30, blue: 0.17, alpha: 1), roughness: 0.92)
    static let turf = surface("Moss", color: UIColor(red: 0.39, green: 0.43, blue: 0.20, alpha: 1), roughness: 0.96)
    static let twill = surface("Twill", color: UIColor(red: 0.15, green: 0.22, blue: 0.72, alpha: 1), roughness: 0.86)
    static let neutralTwill: PhysicallyBasedMaterial = {
        var cloth = finish(UIColor(red: 0.74, green: 0.69, blue: 0.58, alpha: 1), roughness: 0.89)
        cloth.normal = twill.normal
        return cloth
    }()
    static let zombieTwill: PhysicallyBasedMaterial = {
        var cloth = finish(UIColor(red: 0.41, green: 0.25, blue: 0.36, alpha: 1), roughness: 0.93)
        cloth.normal = twill.normal
        return cloth
    }()
    static let stone = surface("Sandstone", color: UIColor(red: 0.77, green: 0.57, blue: 0.33, alpha: 1), roughness: 0.91)
    static let ochre: PhysicallyBasedMaterial = {
        var surface = stone
        surface.baseColor.tint = UIColor(red: 0.95, green: 0.82, blue: 0.66, alpha: 1)
        return surface
    }()
    static let slate: PhysicallyBasedMaterial = {
        var surface = stone
        surface.baseColor.tint = UIColor(red: 0.23, green: 0.29, blue: 0.40, alpha: 1)
        return surface
    }()
    static let skin = finish(UIColor(red: 0.78, green: 0.56, blue: 0.36, alpha: 1), roughness: 0.73)
    static let leather = finish(UIColor(red: 0.20, green: 0.13, blue: 0.085, alpha: 1), roughness: 0.8)
    static let sole = finish(UIColor(red: 0.31, green: 0.18, blue: 0.11, alpha: 1), roughness: 0.9)
    static let thread = finish(UIColor(red: 0.69, green: 0.47, blue: 0.21, alpha: 1), roughness: 0.92)
    static let yarn = finish(UIColor(red: 0.33, green: 0.36, blue: 0.125, alpha: 1), roughness: 0.98)
    static let yarnLight = finish(UIColor(red: 0.47, green: 0.48, blue: 0.215, alpha: 1), roughness: 0.98)
    static let wood = finish(UIColor(red: 0.31, green: 0.175, blue: 0.082, alpha: 1), roughness: 0.78)
    static let woodLight = finish(UIColor(red: 0.42, green: 0.26, blue: 0.125, alpha: 1), roughness: 0.78)
    static let brass = finish(UIColor(red: 0.63, green: 0.40, blue: 0.15, alpha: 1), roughness: 0.37, metal: 0.64)
    static let iron = finish(UIColor(red: 0.27, green: 0.25, blue: 0.23, alpha: 1), roughness: 0.47, metal: 0.66)
    static let root = finish(UIColor(red: 0.58, green: 0.39, blue: 0.23, alpha: 1), roughness: 0.94)
    static let rootTip = finish(UIColor(red: 0.70, green: 0.55, blue: 0.34, alpha: 1), roughness: 0.96)

    static var assetDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["LEMMINGS_DIORAMA_ART_DIRECTORY"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return Bundle.main.resourceURL ?? Bundle.main.bundleURL
    }

    static func finish(_ color: UIColor, roughness: Float, metal: Float = 0) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metal)
        return material
    }

    static func surface(_ name: String, color: UIColor, roughness: Float) -> PhysicallyBasedMaterial {
        var material = finish(color, roughness: roughness)
        if let texture = surfaceTexture(name, extension: "jpg", semantic: .color) {
            material.baseColor = .init(texture: texture)
        }
        if let texture = surfaceTexture(name + "Normal", extension: "png", semantic: .normal) {
            material.normal = .init(texture: texture)
        }
        return material
    }

    private static let surfaceSampler: MaterialParameters.Texture.Sampler = {
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .repeat
        sampler.tAddressMode = .repeat
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        sampler.mipFilter = .linear
        sampler.maxAnisotropy = 4
        return .init(sampler)
    }()

    static func surfaceTexture(_ name: String, extension suffix: String,
                               semantic: TextureResource.Semantic) -> MaterialParameters.Texture? {
        let url = assetDirectory.appendingPathComponent(name).appendingPathExtension(suffix)
        guard let texture = try? TextureResource.load(contentsOf: url, withName: name,
                                                      options: .init(semantic: semantic)) else { return nil }
        return .init(texture, sampler: surfaceSampler)
    }

    static func form(_ mesh: MeshResource, _ material: any Material,
                     scale: SIMD3<Float> = .one, at position: SIMD3<Float> = .zero) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        entity.scale = scale
        return entity
    }

    static let sphere = MeshResource.generateSphere(radius: 0.5)

    static func oval(_ scale: SIMD3<Float>, _ material: any Material,
                     at position: SIMD3<Float> = .zero) -> ModelEntity {
        form(sphere, material, scale: scale, at: position)
    }

    static func box(_ size: SIMD3<Float>, _ material: any Material, radius: Float,
                    at position: SIMD3<Float> = .zero) -> ModelEntity {
        form(.generateBox(size: size, cornerRadius: radius), material, at: position)
    }
}

@MainActor
final class DioramaConsole {
    static let width: Float = 0.757
    let root = Entity()
    let face = Entity()
    let details = Entity()
    private let stone = Entity()
    private var stoneLayout: DioramaHUDLayout?
    private var lemmixStone = false
    private var omitsSkillBackings = false
    private(set) var isViewAnchored = false

    init() {
        root.name = "spatial-hud"
        face.name = "hud-face"
        face.components.set(BillboardComponent())
        root.addChild(face)
        stone.name = "hud-stone"
        face.addChild(stone)
        details.position = [0, 0.15, -0.012]
        details.components.set(BillboardComponent())
        root.addChild(details)
    }

    func anchorToView(_ viewer: Entity, distanceScale: Float = 1) {
        isViewAnchored = true
        viewer.addChild(root)
        root.position = SIMD3(0, -0.157, -0.575) * distanceScale
        root.scale = .init(repeating: distanceScale)
        face.components.remove(BillboardComponent.self)
        details.components.remove(BillboardComponent.self)
    }

    func mount(_ dock: Entity, bounds: BoundingBox, layout: DioramaHUDLayout?, lemmix: Bool = false, omitsSkillBackings: Bool = false) {
        if dock.parent !== face { face.addChild(dock) }
        dock.position = .zero
        let measuredWidth = bounds.extents.x
        guard let layout, measuredWidth.isFinite, measuredWidth > 0.001 else {
            stone.isEnabled = false
            return
        }
        let scale = Self.width / measuredWidth
        dock.scale = .init(repeating: scale)
        stone.position = [bounds.center.x * scale, bounds.center.y * scale, bounds.min.z * scale - 0.0005]
        stone.isEnabled = true
        guard layout != stoneLayout || lemmix != lemmixStone || omitsSkillBackings != self.omitsSkillBackings else { return }
        stone.children.removeAll()
        for model in DioramaHUDStone.models(for: layout, width: Self.width, lemmix: lemmix, omitsSkillBackings: omitsSkillBackings) { stone.addChild(model) }
        stoneLayout = layout
        lemmixStone = lemmix
        self.omitsSkillBackings = omitsSkillBackings
    }
}

struct DioramaCraftMesh {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uv: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    mutating func vertex(_ point: SIMD3<Float>, normal: SIMD3<Float>, uv value: SIMD2<Float>) {
        positions.append(point)
        normals.append(normal)
        uv.append(value)
    }

    mutating func facet(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                        centre: SIMD3<Float>) {
        let offset = UInt32(positions.count)
        let normal = simd_normalize(simd_cross(b - a, c - a))
        let facing = simd_dot(normal, (a + b + c) / 3 - centre) >= 0
        let outward = facing ? normal : -normal
        for point in [a, b, c] {
            let local = point - centre
            vertex(point, normal: outward, uv: [0.5 + local.x * 0.15, 0.5 + local.y * 0.15])
        }
        indices += facing ? [offset, offset + 1, offset + 2] : [offset, offset + 2, offset + 1]
    }

    mutating func tube(_ path: [SIMD3<Float>], radii: [Float], sides: Int = 7) {
        guard path.count > 1, path.count == radii.count else { return }
        let first = UInt32(positions.count)
        let stride = UInt32(sides + 1)
        for i in path.indices {
            let ray = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(0, i - 1)])
            let up: SIMD3<Float> = abs(ray.y) > 0.9 ? [0, 0, 1] : [0, 1, 0]
            let right = simd_normalize(simd_cross(up, ray))
            let vertical = simd_cross(ray, right)
            for side in 0...sides {
                let u = Float(side) / Float(sides)
                let angle = u * .pi * 2
                let normal = right * cos(angle) + vertical * sin(angle)
                vertex(path[i] + normal * radii[i], normal: normal, uv: [u, Float(i) / Float(path.count - 1)])
                if i > 0, side < sides {
                    let a = first + UInt32(i - 1) * stride + UInt32(side)
                    let b = a + stride
                    indices += [a, a + 1, b, b, a + 1, b + 1]
                }
            }
        }
    }

    mutating func loft(_ rings: [(y: Float, x: Float, rx: Float, rz: Float)], sides: Int = 24) {
        guard let bottom = rings.first, let top = rings.last, rings.count > 1 else { return }
        let first = UInt32(positions.count)
        let stride = UInt32(sides + 1)
        for i in rings.indices {
            let ring = rings[i]
            let lower = rings[max(0, i - 1)], upper = rings[min(rings.count - 1, i + 1)]
            let dy = max(0.01, upper.y - lower.y)
            for side in 0...sides {
                let u = Float(side) / Float(sides)
                let angle = u * .pi * 2
                let c = cos(angle), s = sin(angle)
                let point = SIMD3(ring.x + c * ring.rx, ring.y, s * ring.rz)
                let tangent = SIMD3(-s * ring.rx, 0, c * ring.rz)
                let rise = SIMD3((upper.x - lower.x) + c * (upper.rx - lower.rx), dy, s * (upper.rz - lower.rz))
                let normal = simd_normalize(simd_cross(rise, tangent))
                vertex(point, normal: normal, uv: [u, (ring.y - bottom.y) / max(0.01, top.y - bottom.y)])
                if i > 0, side < sides {
                    let a = first + UInt32(i - 1) * stride + UInt32(side)
                    let b = a + stride
                    indices += [a, b, a + 1, b, b + 1, a + 1]
                }
            }
        }
    }

    @MainActor
    func resource() -> MeshResource? {
        guard !indices.isEmpty else { return nil }
        var descriptor = MeshDescriptor()
        descriptor.positions = .init(positions)
        descriptor.normals = .init(normals)
        descriptor.textureCoordinates = .init(uv)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
