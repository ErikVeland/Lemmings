import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

extension MobileDioramaCanopy {
    func motion(from prior: Self?, fraction: Float, subframe: Float, reducedMotion: Bool) -> DioramaCanopyMotion {
        var elapsed = Float(frame)
        var speed = Float(descent)
        if let prior, !reducedMotion {
            let fraction = min(1, max(0, fraction))
            elapsed = if let loop = kind.frameLoop {
                DioramaFlightMotion.loopFrame(from: prior.frame, to: frame, loop: loop, fraction: fraction)
            } else {
                DioramaTickMotion.frame(from: prior.frame, to: frame, cycle: nil, fraction: fraction)
            }
            speed = Float(prior.descent) + Float(descent - prior.descent) * fraction
        }
        return .sample(frame: elapsed, opensAt: kind.firstFrame, loop: kind.frameLoop, descent: speed,
                       landingFraction: phase == .touchdown ? subframe : nil, reducedMotion: reducedMotion)
    }
}

@MainActor
final class DioramaCanopyRig {
    private struct Model {
        let kind: MobileDioramaCanopy.Kind
        let root: Entity
        let shaft: ModelEntity
        let cloth: Entity
        let crown: Entity
    }

    private let puppet: Entity
    private let grip: Entity
    private var model: Model?

    private static let shaftMesh = MeshResource.generateBox(size: [0.19, 1, 0.19], cornerRadius: 0.05)
    private static let panels = [fabric(alternate: false), fabric(alternate: true)]
    private static let stitching = seams()
    private static let handle: MeshResource? = {
        var mesh = DioramaCraftMesh()
        mesh.tube([[0, 0.29, 0], [0, -0.35, 0], [0.09, -0.64, 0], [0.38, -0.76, 0],
                   [0.66, -0.66, 0], [0.75, -0.40, 0]], radii: [0.18, 0.18, 0.16, 0.15, 0.15, 0.14])
        return mesh.resource()
    }()

    init(puppet: Entity, grip: Entity) {
        self.puppet = puppet
        self.grip = grip
    }

    func draw(_ canopy: MobileDioramaCanopy?, motion: DioramaCanopyMotion?, footing: DioramaFooting?, field: Entity?) {
        guard let canopy, let motion else {
            model?.root.isEnabled = false
            return
        }
        if model?.kind != canopy.kind {
            model?.root.removeFromParent()
            model = Self.make(canopy.kind)
            if let root = model?.root { puppet.addChild(root) }
        }
        guard let model else { return }
        model.root.isEnabled = true
        model.root.position = grip.position(relativeTo: puppet)
        let shape = motion.shape
        let fitted: DioramaCanopyMotion.Shape
        if let footing, let field {
            let hand = grip.position(relativeTo: field)
            let clearance = footing.headroom(x: hand.x, from: hand.y, radius: shape.reach, limit: shape.height + 0.08)
            fitted = shape.fitted(to: clearance)
        } else { fitted = shape }
        model.root.orientation = .init(angle: fitted.tilt, axis: [0, 0, 1]) * .init(angle: fitted.bank, axis: [1, 0, 0])
        let hasClearance = fitted.trim > 0.08
        model.shaft.isEnabled = hasClearance
        model.cloth.isEnabled = hasClearance
        model.crown.isEnabled = hasClearance
        guard hasClearance else { return }
        model.shaft.position.y = fitted.shaft * 0.5
        model.shaft.scale = [fitted.trim, fitted.shaft, fitted.trim]
        model.cloth.position.y = fitted.shaft
        model.cloth.scale = [fitted.spread, fitted.depth, fitted.spread]
        model.crown.position.y = fitted.shaft
        model.crown.scale = .init(repeating: fitted.trim)
    }

    private static func make(_ kind: MobileDioramaCanopy.Kind) -> Model {
        let root = Entity()
        root.name = "canopy-\(kind.rawValue)"
        let shaft = DioramaCraft.form(shaftMesh, DioramaCraft.brass)
        root.addChild(shaft)
        if let handle {
            let crook = DioramaCraft.form(handle, DioramaCraft.woodLight)
            crook.name = "canopy-handle"
            root.addChild(crook)
        }
        let cloth = Entity()
        cloth.name = "canopy-cloth"
        for (mesh, material) in zip(panels, materials(for: kind)) {
            if let mesh { cloth.addChild(DioramaCraft.form(mesh, material)) }
        }
        if let stitching { cloth.addChild(DioramaCraft.form(stitching, DioramaCraft.thread)) }
        root.addChild(cloth)
        let crown = Entity()
        crown.name = "canopy-crown"
        crown.addChild(DioramaCraft.oval([0.49, 0.39, 0.49], DioramaCraft.brass, at: [0, 0.025, 0]))
        root.addChild(crown)
        return Model(kind: kind, root: root, shaft: shaft, cloth: cloth, crown: crown)
    }

    private static func materials(for kind: MobileDioramaCanopy.Kind) -> [PhysicallyBasedMaterial] {
        let colours: [UIColor] = switch kind {
        case .classic: [.init(red: 0.95, green: 0.59, blue: 0.14, alpha: 1), .init(red: 0.74, green: 0.36, blue: 0.09, alpha: 1)]
        case .tribes: [.init(red: 0.23, green: 0.68, blue: 0.57, alpha: 1), .init(red: 0.10, green: 0.42, blue: 0.40, alpha: 1)]
        case .chronicles: [.init(red: 0.96, green: 0.81, blue: 0.55, alpha: 1), .init(red: 0.32, green: 0.63, blue: 0.62, alpha: 1)]
        case .neo: [.init(red: 0.85, green: 0.26, blue: 0.21, alpha: 1), .init(red: 0.95, green: 0.69, blue: 0.42, alpha: 1)]
        }
        return colours.map { colour in
            var material = DioramaCraft.finish(colour, roughness: 0.91)
            material.normal = DioramaCraft.twill.normal
            material.faceCulling = .none
            return material
        }
    }

    private static func point(panel: Int, across: Float, radius: Float) -> SIMD3<Float> {
        let angle = (Float(panel) + across) * .pi * 0.25
        let fullness = sin(across * .pi)
        let rim: Float = 4.07 + 0.23 * fullness
        let drop = radius * radius * (0.88 + 0.12 * fullness) + 0.12 * radius * (1 - radius) * (1 - fullness)
        return [cos(angle) * rim * radius, -drop, sin(angle) * rim * radius]
    }

    private static func fabric(alternate: Bool) -> MeshResource? {
        var mesh = DioramaCraftMesh()
        let rows = 7, columns = 5
        for panel in 0..<8 where panel.isMultiple(of: 2) != alternate {
            let first = UInt32(mesh.positions.count)
            for row in 0...rows {
                let radius = 0.012 + 0.988 * Float(row) / Float(rows)
                for column in 0...columns {
                    let across = Float(column) / Float(columns)
                    let vertex = point(panel: panel, across: across, radius: radius)
                    let tangent = point(panel: panel, across: across + 0.002, radius: radius) - vertex
                    let outward = point(panel: panel, across: across, radius: radius + 0.002) - vertex
                    mesh.vertex(vertex, normal: simd_normalize(simd_cross(tangent, outward)), uv: [across, radius])
                    if row < rows, column < columns {
                        let a = first + UInt32(row * (columns + 1) + column)
                        let b = a + UInt32(columns + 1)
                        mesh.indices += [a, a + 1, b, b, a + 1, b + 1]
                    }
                }
            }
        }
        return mesh.resource()
    }

    private static func seams() -> MeshResource? {
        var mesh = DioramaCraftMesh()
        for panel in 0..<8 {
            let rib = (0...8).map { point(panel: panel, across: 0, radius: 0.042 + 0.958 * Float($0) / 8) }
            mesh.tube(rib, radii: Array(repeating: 0.045, count: rib.count), sides: 5)
            let hem = (0...6).map { point(panel: panel, across: Float($0) / 6, radius: 1) }
            mesh.tube(hem, radii: Array(repeating: 0.047, count: hem.count), sides: 5)
        }
        return mesh.resource()
    }
}
