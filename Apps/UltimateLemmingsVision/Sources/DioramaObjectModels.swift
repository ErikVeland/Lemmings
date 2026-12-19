import LemmingsGameArt
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaObjectModels {
    struct Model {
        let root: Entity
        let rig: Rig
    }

    enum Rig {
        case cannon(barrel: Entity, breech: Entity)
        case catapult(arm: Entity, cup: Entity)
        case link(Entity)
        case creature(body: Entity, limbs: [Entity])
        case flight(detail: Entity?)
        case fuse(wick: Entity)
        case burst(DioramaBurstRig)
        case emission(body: Entity, tongues: [Entity])
        case neoLaser(DioramaLaserRig)
        case identity(DioramaIdentityRig)
        case fill(Entity)
        case pickup
    }

    private static let russet = DioramaCraft.finish(.init(red: 0.50, green: 0.24, blue: 0.14, alpha: 1), roughness: 0.84)
    private static let plum = DioramaCraft.finish(.init(red: 0.31, green: 0.19, blue: 0.28, alpha: 1), roughness: 0.87)
    private static let honey = DioramaCraft.finish(.init(red: 0.93, green: 0.64, blue: 0.26, alpha: 1), roughness: 0.88)
    private static let cream = DioramaCraft.finish(.init(red: 0.91, green: 0.80, blue: 0.62, alpha: 1), roughness: 0.85)
    private static let glaze = DioramaCraft.finish(.init(red: 0.37, green: 0.56, blue: 0.53, alpha: 1), roughness: 0.54)
    private static let ember = DioramaCraft.finish(.init(red: 0.97, green: 0.38, blue: 0.14, alpha: 1), roughness: 0.58)
    private static let soot = DioramaCraft.finish(.init(white: 0.10, alpha: 1), roughness: 0.77)
    private static let berry = DioramaCraft.finish(.init(red: 0.71, green: 0.15, blue: 0.37, alpha: 1), roughness: 0.43)
    private static let rose = DioramaCraft.finish(.init(red: 1, green: 0.71, blue: 0.81, alpha: 1), roughness: 0.57)

    static func make(_ item: MobileDioramaMovingObject) -> Model {
        let root = Entity()
        let kind = item.kind
        let rig: Rig
        switch kind {
        case .cannon, .catapult: rig = machine(kind, at: root)
        case .chainLink:
            let ring = DioramaCraft.form(linkMesh, DioramaCraft.iron, at: [0, 0, -3.8])
            root.addChild(ring)
            rig = .link(ring)
        case .mole, .buzzard, .fatale, .potato: rig = creature(kind, at: root)
        case .bomb, .grenade: rig = charge(kind, at: root)
        case .pickup:
            if case let .pickup(tool) = item.motion { root.addChild(DioramaChroniclesTools.resting(tool)) }
            rig = .pickup
        case .blast, .petrify:
            let burst = DioramaBurstRig(stone: kind == .petrify, seed: Float(item.anchor.x * 7 + item.anchor.y * 13))
            root.addChild(burst.root)
            rig = .burst(burst)
        case .arrow, .spear, .stone, .rocket, .mortar, .fireball: rig = projectile(kind, at: root)
        case .laser, .flame: rig = emission(kind, at: root)
        case .neoLaser:
            let laser = DioramaLaserRig()
            root.addChild(laser.root)
            rig = .neoLaser(laser)
        case .identity:
            if case let .identity(cue, _) = item.motion {
                let effect = DioramaIdentityRig(kind: cue.kind)
                root.addChild(effect.root)
                rig = .identity(effect)
            } else { rig = .pickup }
        case .fillGrain, .sandGrain, .glueDrop: rig = fill(kind, at: root)
        }
        return .init(root: root, rig: rig)
    }

    private static func machine(_ kind: MobileDioramaMovingObject.Kind, at root: Entity) -> Rig {
        let carriageWidth: Float = kind == .cannon ? 26 : 34
        let carriageHeight: Float = kind == .cannon ? -20.4 : -5.4
        root.addChild(DioramaCraft.box([carriageWidth, 3.4, 12], DioramaCraft.wood, radius: 0.7,
                                     at: [carriageWidth / 2, carriageHeight, -6]))
        for x in [4.5, carriageWidth - 4.5] {
            for z: Float in [-0.8, -11.0] {
                root.addChild(DioramaCraft.oval([4.3, 4.3, 1.8], DioramaCraft.iron, at: [x, carriageHeight - 1.7, z]))
                root.addChild(DioramaCraft.oval([1.5, 1.5, 2.0], DioramaCraft.brass, at: [x, carriageHeight - 1.7, z]))
            }
        }
        if kind == .cannon {
            let barrel = Entity()
            barrel.position = [17, -17.5, -6]
            barrel.orientation = .init(angle: 0.29, axis: [0, 0, 1])
            barrel.addChild(DioramaCraft.box([21.5, 6.4, 7.5], glaze, radius: 1.8))
            for x: Float in [-7.5, 0, 8.6] {
                barrel.addChild(DioramaCraft.box([1.45, 6.8, 8.0], DioramaCraft.brass, radius: 0.45, at: [x, 0, 0]))
            }
            barrel.addChild(DioramaCraft.oval([0.82, 4.9, 5.9], soot, at: [10.6, 0, 0]))
            root.addChild(barrel)
            let breech = DioramaCraft.box([3.5, 3.6, 7.8], DioramaCraft.woodLight, radius: 0.62, at: [6.6, -19, -5.3])
            root.addChild(breech)
            return .cannon(barrel: barrel, breech: breech)
        }
        root.addChild(DioramaCraft.box([4.0, 4.8, 8.9], DioramaCraft.brass, radius: 0.65, at: [20, -6, -4.6]))
        let arm = DioramaCraft.box([2.8, 1, 3.1], DioramaCraft.woodLight, radius: 0.34)
        let cup = Entity()
        cup.name = "catapult-cup"
        cup.addChild(DioramaCraft.oval([8.8, 2.1, 7.0], glaze, at: [0, -0.65, 0]))
        cup.addChild(DioramaCraft.box([1.0, 1.6, 6.2], DioramaCraft.brass, radius: 0.37, at: [-3.8, -0.24, 0]))
        root.addChild(arm)
        root.addChild(cup)
        return .catapult(arm: arm, cup: cup)
    }

    private static let linkMesh: MeshResource = {
        let path = (0...20).map { index -> SIMD3<Float> in
            let angle = Float(index) * 2 * .pi / 20
            return [2.1 * cos(angle), 5.25 * sin(angle), 0]
        }
        var ring = DioramaCraftMesh()
        ring.tube(path, radii: Array(repeating: 0.66, count: path.count), sides: 6)
        return ring.resource() ?? .generateBox(size: [1.3, 10, 1.3])
    }()

    private static func creature(_ kind: MobileDioramaMovingObject.Kind, at root: Entity) -> Rig {
        let body = Entity()
        root.addChild(body)
        let limbs: [Entity]
        switch kind {
        case .mole:
            body.addChild(DioramaCraft.oval([13.8, 10.5, 9.8], plum, at: [-1, 6.5, 0]))
            body.addChild(DioramaCraft.oval([5.6, 5, 5.0], russet, at: [5.2, 6.0, 0]))
            body.addChild(DioramaCraft.oval([2.0, 2.35, 3.1], honey, at: [7.9, 6.6, 0]))
            eyes(on: body, x: 4.1, y: 8.2, spread: 2.3, size: 1.42)
            limbs = paws(on: body, x: 5.2, y: 3, span: 3.9, length: 5.5, material: cream)
        case .buzzard:
            body.addChild(DioramaCraft.oval([18.5, 13.3, 14.2], plum, at: [-2.2, 14.5, 0]))
            body.addChild(DioramaCraft.oval([9.1, 9.7, 8.5], cream, at: [6.1, 20.4, 0]))
            body.addChild(DioramaCraft.oval([7.0, 3.4, 4.0], honey, at: [11.3, 19.1, 0]))
            eyes(on: body, x: 7.4, y: 21.7, spread: 3.1, size: 1.9)
            limbs = [Float(1), -1].map { side in
                let wing = Entity()
                wing.position = [-2.8, 15.7, side * 5.6]
                wing.addChild(DioramaCraft.oval([16, 3.5, 13.0], russet, at: [-2.4, 0, side * 6.4]))
                for feather in 0..<4 {
                    wing.addChild(DioramaCraft.oval([8.4, 1.75, 6.5], plum,
                        at: [-8.6 + 2.1 * Float(feather), -0.35, side * (8.5 + Float(feather))]))
                }
                body.addChild(wing)
                return wing
            }
        case .fatale:
            body.addChild(DioramaCraft.oval([8.7, 11.8, 8.1], glaze, at: [0.2, 6.2, 0]))
            body.addChild(DioramaCraft.oval([9.8, 8.1, 9.5], honey, at: [1.0, 13, 0]))
            for petal in 0..<5 {
                let turn = Float(petal) * 2 * .pi / 5
                body.addChild(DioramaCraft.oval([5.4, 4.4, 4.4], petal.isMultiple(of: 2) ? plum : russet,
                    at: [-2.7, 13.4 + 4.8 * cos(turn), 4.4 * sin(turn)]))
            }
            eyes(on: body, x: 4.0, y: 13.8, spread: 2.55, size: 2.0)
            limbs = paws(on: body, x: 2.5, y: 8.0, span: 3.2, length: 4.9, material: honey)
        default:
            body.addChild(DioramaCraft.oval([23.6, 14.8, 14.3], russet, at: [-1, 8.2, 0]))
            for stud in 0..<4 {
                body.addChild(DioramaCraft.oval([1.5, 1.1, 1.4], plum,
                    at: [-7.2 + Float(stud) * 3.1, 12.0 + Float(stud % 2), -3.7 + 2.2 * Float(stud)]))
            }
            eyes(on: body, x: 8.3, y: 10.3, spread: 4.6, size: 2.65)
            limbs = paws(on: body, x: 6.4, y: 2.1, span: 4.2, length: 6.4, material: plum)
        }
        return .creature(body: body, limbs: limbs)
    }

    private static func eyes(on body: Entity, x: Float, y: Float, spread: Float, size: Float) {
        for side: Float in [-1, 1] {
            let point = SIMD3<Float>(x, y, side * spread)
            body.addChild(DioramaCraft.oval([size, size * 1.16, size * 0.68], cream, at: point))
            body.addChild(DioramaCraft.oval([size * 0.56, size * 0.68, size * 0.44], soot,
                                           at: point + [size * 0.26, 0, side * size * 0.22]))
        }
    }

    private static func paws(on body: Entity, x: Float, y: Float, span: Float, length: Float,
                             material: PhysicallyBasedMaterial) -> [Entity] {
        [Float(1), -1].map { side in
            let paw = Entity()
            paw.position = [x, y, side * span]
            paw.addChild(DioramaCraft.oval([length, 2.0, 2.75], material, at: [length * 0.25, -0.45, 0]))
            body.addChild(paw)
            return paw
        }
    }

    static func heldProjectile(_ kind: MobileDioramaMovingObject.Kind) -> Entity {
        let root = Entity()
        _ = projectile(kind, at: root, depth: 0)
        let tip: Float = switch kind {
        case .spear: 7.8
        case .arrow: 9.4
        default: 0
        }
        root.children.first?.position.x = tip
        if kind == .stone { root.scale = SIMD3(repeating: 0.67) }
        return root
    }

    static func ropeHook() -> Entity {
        let root = Entity()
        var wire = DioramaCraftMesh()
        wire.tube([[-3.8, 0, 0], [-2.3, -0.69, 0], [-0.95, -0.67, 0.06],
                   [-0.27, -0.24, 0.12], [0, 0.31, 0.16]], radii: [0.21, 0.26, 0.27, 0.22, 0.075])
        if let mesh = wire.resource() { root.addChild(DioramaCraft.form(mesh, DioramaCraft.brass)) }
        root.addChild(DioramaCraft.oval([1.29, 0.88, 0.68], DioramaCraft.woodLight, at: [-3.43, -0.21, 0]))
        return root
    }

    private static func projectile(_ kind: MobileDioramaMovingObject.Kind, at root: Entity, depth: Float = -0.85) -> Rig {
        // The front of a pointed tool sits at the engine contact point.
        let model = Entity()
        model.position.z = depth
        root.addChild(model)
        switch kind {
        case .stone:
            model.addChild(DioramaCraft.oval([4.8, 4.2, 3.8], DioramaCraft.stone))
            model.addChild(DioramaCraft.oval([2.05, 1.5, 1.6], russet, at: [-1.35, 0.7, 1.05]))
            return .flight(detail: model)
        case .spear, .arrow:
            let length: Float = kind == .spear ? 15 : 11
            model.addChild(DioramaCraft.oval([length - 2, 0.78, 0.88], DioramaCraft.woodLight, at: [-length / 2 - 1, 0, 0]))
            model.addChild(DioramaCraft.oval([4.3, 1.46, 1.35], DioramaCraft.brass, at: [-2.15, 0, 0]))
            let fletching = Entity()
            fletching.position.x = -length + 2
            fletching.addChild(DioramaCraft.oval([3.4, 2.4, 0.68], kind == .spear ? cream : glaze))
            model.addChild(fletching)
            return .flight(detail: fletching)
        case .fireball:
            let tail = DioramaCraft.oval([7.1, 2.0, 2.15], ember, at: [-4.0, 0, 0])
            model.addChild(tail)
            model.addChild(DioramaCraft.oval([4.4, 3.95, 3.55], honey))
            return .flight(detail: tail)
        case .rocket:
            model.addChild(DioramaCraft.oval([6.70, 2.46, 2.53], glaze, at: [-3.35, 0, 0]))
            model.addChild(DioramaCraft.oval([2.34, 1.68, 1.69], DioramaCraft.brass, at: [-1.17, 0, 0]))
            let fins = Entity()
            fins.position.x = -5.41
            for angle: Float in [0, .pi / 3, 2 * .pi / 3] {
                let fin = DioramaCraft.box([1.44, 3.70, 0.43], russet, radius: 0.18)
                fin.orientation = .init(angle: angle, axis: [1, 0, 0])
                fins.addChild(fin)
            }
            model.addChild(fins)
            return .flight(detail: fins)
        case .mortar:
            model.addChild(DioramaCraft.oval([3.35, 2.70, 2.55], plum, at: [-1.67, 0, 0]))
            model.addChild(DioramaCraft.oval([0.53, 2.65, 2.50], DioramaCraft.brass, at: [-1.99, 0, 0]))
            model.addChild(DioramaCraft.oval([0.51, 1.44, 1.42], russet, at: [-3.11, 0, 0]))
            return .flight(detail: nil)
        default: return .flight(detail: nil)
        }
    }

    private static let laserMesh = jetMesh(at: [0, 0.06, 0.23, 0.36, 0.59, 0.72, 0.95, 1],
                                          radii: [0.19, 0.35, 0.29, 0.37, 0.28, 0.35, 0.27, 0.035])
    private static let flameMesh = jetMesh(at: [0, 0.09, 0.21, 0.40, 0.61, 0.75, 0.91, 1],
                                          radii: [0.05, 0.10, 0.16, 0.24, 0.27, 0.20, 0.083, 0.010])
    private static let flameTongue = jetMesh(at: [0, 0.19, 0.42, 0.63, 0.84, 1],
                                             radii: [0.013, 0.10, 0.19, 0.16, 0.10, 0.008])

    private static func jetMesh(at positions: [Float], radii: [Float]) -> MeshResource {
        var mesh = DioramaCraftMesh()
        mesh.tube(positions.map { [$0, 0, 0] }, radii: radii, sides: 12)
        return mesh.resource() ?? .generateBox(size: [1, 0.35, 0.35])
    }

    private static func emission(_ kind: MobileDioramaMovingObject.Kind, at root: Entity) -> Rig {
        let laser = kind == .laser
        let mesh = laser ? laserMesh : flameMesh
        let body = Entity()
        body.addChild(DioramaCraft.form(mesh, laser ? berry : ember))
        body.addChild(DioramaCraft.form(mesh, laser ? rose : honey, scale: [laser ? 1 : 0.83, 0.51, 0.50],
                                        at: [0, 0, laser ? 0.26 : 0.27]))
        let placements: [SIMD3<Float>] = laser ? [] : [[0.07, 0.10, 0.14], [0.20, 0.18, 0.07],
                                                      [0.24, -0.15, 0.12], [0.42, 0.05, 0.24]]
        let tongues = placements.enumerated().map { index, position in
            let tongue = Entity()
            tongue.position = position
            let length: Float = index == 1 ? 0.73 : 0.54
            let material = index.isMultiple(of: 3) ? honey : ember
            tongue.addChild(DioramaCraft.form(flameTongue, material, scale: [length, 0.65, 0.78]))
            body.addChild(tongue)
            return tongue
        }
        root.addChild(body)
        let tip = Entity()
        tip.name = "tool-stream-end"
        tip.position.x = 1
        root.addChild(tip)
        return .emission(body: body, tongues: tongues)
    }

    private static let grainMesh: MeshResource = {
        var shape = DioramaCraftMesh()
        shape.loft([(-0.50, 0, 0.08, 0.08), (-0.25, 0.04, 0.44, 0.36), (0.12, 0, 0.50, 0.44),
                    (0.38, -0.04, 0.29, 0.31), (0.49, -0.04, 0.08, 0.08)], sides: 7)
        return shape.resource() ?? .generateBox(size: SIMD3(repeating: 0.72))
    }()

    private static func fill(_ kind: MobileDioramaMovingObject.Kind, at root: Entity) -> Rig {
        let shape: SIMD3<Float>
        let surface: PhysicallyBasedMaterial
        switch kind {
        case .fillGrain: shape = [1.22, 1.04, 0.84]; surface = DioramaCraft.clay
        case .sandGrain: shape = [0.92, 0.88, 0.68]; surface = honey
        default: shape = [0.93, 1.53, 0.86]; surface = glaze
        }
        let grain = DioramaCraft.form(grainMesh, surface, scale: shape)
        grain.name = "pour-grain"
        root.addChild(grain)
        return .fill(grain)
    }

    private static func charge(_ kind: MobileDioramaMovingObject.Kind, at root: Entity) -> Rig {
        root.addChild(DioramaCraft.oval([5.5, 5.2, 5.8], kind == .bomb ? plum : glaze, at: [0, 1.7, -1]))
        let wick = Entity()
        wick.position = [0, 3.5, -1]
        wick.addChild(DioramaCraft.box([0.75, 2.8, 0.83], DioramaCraft.rootTip, radius: 0.16, at: [0, 1.3, 0]))
        wick.addChild(DioramaCraft.oval([1.3, 1.15, 1.24], honey, at: [0, 2.8, 0]))
        root.addChild(wick)
        return .fuse(wick: wick)
    }

    static func support(_ kind: MobileDioramaDynamics.Support.Kind, in bounds: MobileRect) -> Entity {
        let root = Entity()
        root.position = [Float(bounds.midX), -Float(bounds.midY), -5.7]
        let width = Float(bounds.width)
        if kind == .rail {
            for side: Float in [-1, 1] {
                root.addChild(DioramaCraft.box([width, 1.6, 1.65], DioramaCraft.iron, radius: 0.34, at: [0, 0, side * 4.7]))
            }
            let ties = min(13, max(2, Int(width / 7)))
            for index in 0..<ties {
                let x = width * ((Float(index) + 0.5) / Float(ties) - 0.5)
                root.addChild(DioramaCraft.box([1.7, 1.1, 11.6], DioramaCraft.wood, radius: 0.28, at: [x, -0.8, 0]))
            }
        } else {
            root.addChild(DioramaCraft.box([width, Float(bounds.height), 5.3], DioramaCraft.brass, radius: 0.46))
        }
        return root
    }

    static func control(_ kind: MobileDioramaDynamics.Control.Kind, in bounds: MobileRect) -> Entity {
        let root = Entity()
        root.name = "world-control-\(kind.rawValue)"
        root.position = [Float(bounds.midX), -Float(bounds.midY), DioramaScene.toolPlaneDepth - 0.23]
        let size = SIMD2(Float(bounds.width), Float(bounds.height))
        root.addChild(DioramaCraft.box([size.x, size.y, 0.53], DioramaCraft.slate, radius: 0.31))
        let glyph = Entity()
        glyph.position.z = 0.33
        let art: PanelGlyphArt = kind == .railLeft ? .dismiss : .reveal
        let rows = art.rows
        let step = min(size.x, size.y) * 0.72 / Float(max(1, rows.count))
        var pixels = DioramaCraftMesh()
        for (y, row) in rows.enumerated() {
            for (x, mark) in row.enumerated() where mark == "#" {
                let point = SIMD3((Float(x) - Float(row.count - 1) / 2) * step,
                                  (Float(rows.count - 1) / 2 - Float(y)) * step, 0)
                let a = point + [-step / 2, -step / 2, 0], b = point + [step / 2, -step / 2, 0]
                let c = point + [step / 2, step / 2, 0], d = point + [-step / 2, step / 2, 0]
                pixels.facet(a, b, c, centre: [0, 0, -1])
                pixels.facet(a, c, d, centre: [0, 0, -1])
            }
        }
        if let mesh = pixels.resource() { glyph.addChild(DioramaCraft.form(mesh, honey)) }
        if kind == .chainRelease { glyph.orientation = .init(angle: -.pi / 2, axis: [0, 0, 1]) }
        root.addChild(glyph)
        return root
    }
}
