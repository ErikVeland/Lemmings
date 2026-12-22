import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaHazardRig {
    let entity = Entity()
    private let isFire: Bool
    private let height: Float
    private var parts: [Entity] = []
    private let startPhase: Float
    private var waterSurface: DioramaWaterSurface?
    private let waterCentre: Float
    private let waterTop: Float
    private let waterWidth: Float

    private static let deepWater = waterMaterial(.init(red: 0.18, green: 0.48, blue: 0.52, alpha: 1), opacity: 0.86)
    private static let coal = DioramaCraft.finish(.init(red: 0.34, green: 0.15, blue: 0.11, alpha: 1), roughness: 0.92)
    private static let flame = DioramaCraft.finish(.init(red: 0.81, green: 0.31, blue: 0.10, alpha: 1), roughness: 0.57)
    private static let ember = DioramaCraft.finish(.init(red: 0.97, green: 0.65, blue: 0.22, alpha: 1), roughness: 0.59)

    init?(_ prop: MobileDioramaProp, section: DioramaSection) {
        let bounds = prop.contact
        let left = max(bounds.minX, Double(section.x))
        let right = min(bounds.maxX, Double(section.x + section.width))
        let top = max(bounds.minY, Double(section.y))
        let bottom = min(bounds.maxY, Double(section.y + section.height))
        guard left < right, top < bottom else { return nil }
        let width = Float(right - left)
        height = Float(bottom - top)
        waterWidth = width
        waterCentre = Float(left) + width * 0.5
        waterTop = Float(top)
        isFire = prop.kind == .fire
        startPhase = Float(left * 0.13 + top * 0.19)
        entity.position = [Float(left) - Float(section.x) + width * 0.5, Float(section.y) - Float(top), 0.35]
        if isFire { buildFire(width: width) }
        else { buildWater(width: width) }
    }

    func draw(time: Float, reducedMotion: Bool, contacts: [LemmingHazardContact] = [],
              flails: [DioramaHazardImpacts.Flail] = [], rate: Float = 17) {
        if !isFire {
            func ripple(x: Int, y: Int, tick: Int, strength: Float) -> DioramaWaterSurface.Ripple? {
                let age = time - Float(tick) / max(1, rate)
                guard abs(Float(y) - waterTop) <= 2, abs(Float(x) - waterCentre) <= waterWidth * 0.5,
                      age >= 0, age < DioramaHazardImpacts.flailRippleLifetime else { return nil }
                return .init(x: Float(x) - waterCentre, age: age, strength: strength)
            }
            let impacts = contacts.reversed().compactMap { contact -> DioramaWaterSurface.Ripple? in
                guard contact.kind != .fire else { return nil }
                let strength: Float = switch contact.kind {
                case .waterDistress: 1.11
                case .waterEntry: min(1.52, Float(max(0, contact.fallDistance)) / 42 + 0.73)
                case .waterExit: 0.56
                case .fire: 0
                }
                return ripple(x: contact.x, y: contact.surfaceY, tick: contact.tick, strength: strength)
            }
            let struggles = flails.compactMap { ripple(x: $0.x, y: $0.surfaceY, tick: $0.tick, strength: 1.24) }
            let ripples = (impacts + struggles).sorted { $0.age < $1.age }.prefix(6)
            waterSurface?.draw(time: time, reducedMotion: reducedMotion, ripples: Array(ripples))
            return
        }
        for (index, part) in parts.enumerated() {
            let phase = startPhase + Float(index) * 1.37
            let fire = DioramaHazardMotion.flame(time: time, phase: phase, reducedMotion: reducedMotion)
            part.scale.y = height * fire.height
            part.orientation = .init(angle: fire.tilt, axis: [1, 0, 0])
        }
    }

    private func buildWater(width: Float) {
        // One continuous surface. The previous two overlapping transparent boxes fought for depth.
        if let surface = try? DioramaWaterSurface(width:width,height:height,worldX:waterCentre,material:Self.deepWater) {
            waterSurface = surface
            entity.addChild(surface.entity)
        } else {
            let body = DioramaCraft.box([width,height,12.2], Self.deepWater, radius:0,
                                        at:[0,-0.5*height,-3.2])
            body.name = "water-single-volume-fallback"
            body.components.set(DynamicLightShadowComponent(castsShadow:false))
            entity.addChild(body)
        }
    }

    private func buildFire(width: Float) {
        let bed = min(1.13, height * 0.35)
        let coals = DioramaCraft.box([width, bed, 8.6], Self.coal,
                                    radius: min(0.26, bed * 0.35), at: [0, -height + bed * 0.5, -1.62])
        coals.name = "fire-bed"
        entity.addChild(coals)
        let count = min(18, max(1, Int(ceil(width / 6))))
        let spacing = width / Float(count)
        for index in 0..<count {
            let licking = Entity()
            licking.name = "fire-tongue-\(index)"
            licking.position = [spacing * (Float(index) + 0.5) - width * 0.5, -height,
                                index.isMultiple(of: 2) ? -0.25 : -1.35]
            let outer = DioramaCraft.form(Self.tongue, Self.flame, scale: [spacing * 0.88, 1, 4.2])
            let inner = DioramaCraft.form(Self.tongue, Self.ember, scale: [spacing * 0.42, 0.68, 2.2], at: [0, 0.03, 1.42])
            let flip: Float = index.isMultiple(of: 2) ? 0 : .pi
            outer.orientation = .init(angle: flip, axis: [0, 1, 0])
            inner.orientation = outer.orientation
            licking.addChild(outer)
            licking.addChild(inner)
            entity.addChild(licking)
            parts.append(licking)
        }
    }

    private static let tongue: MeshResource = {
        var mesh = DioramaCraftMesh()
        mesh.loft([(0.01, 0, 0.45, 0.46), (0.25, -0.05, 0.44, 0.49), (0.53, -0.02, 0.35, 0.32),
                   (0.79, 0.14, 0.18, 0.21), (0.97, 0.39, 0.014, 0.036)], sides: 12)
        return mesh.resource() ?? DioramaCraft.sphere
    }()

    private static func waterMaterial(_ color: UIColor, opacity: Float) -> PhysicallyBasedMaterial {
        var material = DioramaCraft.finish(color, roughness: 0.23)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return material
    }
}


/// Closed, coherent water volume: its surface and side edges share the same travelling
/// wave value. The low-level vertex buffer is reused, rather than rebuilding meshes.
@MainActor
private final class DioramaWaterSurface {
    struct Ripple: Equatable {
        let x: Float
        let age: Float
        let strength: Float
    }
    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var uv: SIMD2<Float>
    }
    let entity: ModelEntity
    private let mesh: LowLevelMesh
    private let rest: [Vertex]
    private let moving: [Int]
    private let worldX: Float
    private let amplitude: Float
    private let swellLimit: Float
    private var lastTime: Float?
    private var lastReduced = false
    private var lastRipples: [Ripple] = []
    private static let zMin: Float = -9.3
    private static let zMax: Float = 2.9

    init(width: Float, height: Float, worldX: Float, material: PhysicallyBasedMaterial) throws {
        self.worldX = worldX
        amplitude = min(1.45, height * 0.36)
        swellLimit = min(2.12, height * 0.53)
        let nx = min(48,max(2,Int(ceil(width/3))))
        let nz = 6
        let xmin = -width/2, xmax = width/2
        let zmin = Self.zMin, zmax = Self.zMax
        var vertices:[Vertex] = []
        var indices:[UInt32] = []
        func add(_ p:SIMD3<Float>,_ n:SIMD3<Float>) -> Int {
            let i=vertices.count
            vertices.append(.init(position:p,normal:n,uv:[p.x/12,p.z/12]))
            return i
        }
        func quad(_ a:Int,_ b:Int,_ c:Int,_ d:Int, normal:SIMD3<Float>) {
            let orientation = simd_dot(simd_cross(vertices[b].position-vertices[a].position,
                                                  vertices[c].position-vertices[a].position),normal)
            let order = orientation >= 0 ? [a,b,c,a,c,d] : [a,c,b,a,d,c]
            indices += order.map(UInt32.init)
        }
        for z in 0...nz { for x in 0...nx {
            _=add([xmin+(xmax-xmin)*Float(x)/Float(nx),0,zmin+(zmax-zmin)*Float(z)/Float(nz)],[0,1,0])
        }}
        for z in 0..<nz { for x in 0..<nx {
            let a=z*(nx+1)+x
            quad(a,a+1,a+nx+2,a+nx+1,normal:[0,1,0])
        }}
        func wall(_ points:[SIMD3<Float>],_ n:SIMD3<Float>) {
            let start=vertices.count
            for p in points { _=add(p,n);_=add([p.x,-height,p.z],n) }
            for i in 0..<(points.count-1) {
                let a=start+i*2
                quad(a,a+2,a+3,a+1,normal:n)
            }
        }
        let xs=(0...nx).map { xmin+(xmax-xmin)*Float($0)/Float(nx) }
        let zs=(0...nz).map { zmin+(zmax-zmin)*Float($0)/Float(nz) }
        wall(xs.map {[$0,0,zmin]},[0,0,-1]);wall(xs.map {[$0,0,zmax]},[0,0,1])
        wall(zs.map {[xmin,0,$0]},[-1,0,0]);wall(zs.map {[xmax,0,$0]},[1,0,0])
        let a=add([xmin,-height,zmin],[0,-1,0]), b=add([xmax,-height,zmin],[0,-1,0])
        let c=add([xmax,-height,zmax],[0,-1,0]), d=add([xmin,-height,zmax],[0,-1,0])
        quad(a,b,c,d,normal:[0,-1,0])
        rest=vertices
        moving=vertices.indices.filter { vertices[$0].position.y == 0 }
        var descriptor=LowLevelMesh.Descriptor()
        descriptor.vertexCapacity=vertices.count;descriptor.indexCapacity=indices.count
        descriptor.indexType = .uint32
        descriptor.vertexAttributes=[
            .init(semantic:.position,format:.float3,offset:MemoryLayout<Vertex>.offset(of:\.position)!),
            .init(semantic:.normal,format:.float3,offset:MemoryLayout<Vertex>.offset(of:\.normal)!),
            .init(semantic:.uv0,format:.float2,offset:MemoryLayout<Vertex>.offset(of:\.uv)!)
        ]
        descriptor.vertexLayouts=[.init(bufferIndex:0,bufferStride:MemoryLayout<Vertex>.stride)]
        let mesh=try LowLevelMesh(descriptor:descriptor)
        mesh.withUnsafeMutableBytes(bufferIndex:0){ raw in vertices.withUnsafeBytes {raw.copyMemory(from:$0)} }
        mesh.withUnsafeMutableIndices{ raw in indices.withUnsafeBytes {raw.copyMemory(from:$0)} }
        mesh.parts.replaceAll([.init(indexCount:indices.count,topology:.triangle,materialIndex:0,
            bounds:BoundingBox(min:[xmin,-height-0.01,zmin],max:[xmax,swellLimit+0.01,zmax]))])
        self.mesh=mesh
        entity=ModelEntity(mesh:try MeshResource(from:mesh),materials:[material])
        entity.name="water-continuous-volume"
        entity.components.set(DynamicLightShadowComponent(castsShadow:false))
    }

    private func displacement(x:Float,z:Float,time:Float,ripples:[Ripple]) -> Float {
        let fieldX = x + worldX
        let p = fieldX * 0.42 + z * 0.25 - time * 2.32
        let q = fieldX * 0.51 + z * 0.32 - time * 2.88
        let r = fieldX * 0.32 - z * 0.39 + time * 2.44
        // Two neighbouring travelling crests form a rolling wave group. A weaker
        // crossing swell keeps the profile changing along depth as well as width.
        let idle = amplitude * (0.55 * sin(p) + 0.28 * sin(q) + 0.17 * sin(r))
        guard !ripples.isEmpty else { return idle }
        var y = idle
        for ripple in ripples {
            let dx=x-ripple.x, dz=(z-0.7)*0.78
            let distance=sqrt(dx*dx+dz*dz)
            let front = distance - ripple.age * 14
            let life = DioramaHazardImpacts.flailRippleLifetime
            let tail = max(0, min(1, (life - ripple.age) / 0.20))
            let packet = tail * tail * exp(-front * front * 0.069 - ripple.age * 2.6 - distance * 0.070)
            let rise = sin(front * 0.83 + 0.66)
            y += swellLimit * ripple.strength * packet * (0.85 * rise + 0.15 * rise * abs(rise))
        }
        // Smooth soft limits keep overlapping crests from flattening into clipped planes.
        return swellLimit * tanh(y / max(0.01, swellLimit))
    }

    func draw(time:Float,reducedMotion:Bool,ripples:[Ripple]) {
        if lastTime == time && lastReduced == reducedMotion && lastRipples == ripples { return }
        if reducedMotion && lastReduced && lastTime != nil { return }
        lastTime=time;lastReduced=reducedMotion;lastRipples=ripples
        mesh.withUnsafeMutableBytes(bufferIndex:0) { raw in
            let vertices=raw.bindMemory(to:Vertex.self)
            for i in moving {
                let vertex=rest[i], x=vertex.position.x, z=vertex.position.z
                let y=reducedMotion ? 0 : displacement(x:x,z:z,time:time,ripples:ripples)
                vertices[i].position=[x,y,z]
                if vertex.normal.y>0.5 {
                    if reducedMotion { vertices[i].normal=[0,1,0] }
                    else {
                        let dx=(displacement(x:x+0.15,z:z,time:time,ripples:ripples)-displacement(x:x-0.15,z:z,time:time,ripples:ripples))/0.30
                        let dz=(displacement(x:x,z:z+0.15,time:time,ripples:ripples)-displacement(x:x,z:z-0.15,time:time,ripples:ripples))/0.30
                        vertices[i].normal=simd_normalize([-dx,1,-dz])
                    }
                }
            }
        }
    }
}
