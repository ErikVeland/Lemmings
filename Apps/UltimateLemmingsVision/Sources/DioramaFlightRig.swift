import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd
import UIKit

extension MobileDioramaFlight {
    func motion(from prior: Self?, fraction: Float, reducedMotion: Bool) -> DioramaFlightMotion {
        let deployment: Int = switch kind {
        case .carpet: 16
        case .balloon: 8
        case .superlem: 19
        case .parachute: 4
        case .neoGlider: 8
        case .icarus: 5
        case .jetPack, .glider: 1
        }
        let loop = kind == .neoGlider ? NeoLemmixRules.gliderLoop : nil
        let elapsed = prior.map { prior in
            if let loop { return DioramaFlightMotion.loopFrame(from: prior.frame, to: frame, loop: loop, fraction: fraction) }
            return DioramaTickMotion.frame(from: prior.frame, to: frame, cycle: nil, fraction: fraction)
        } ?? Float(frame)
        let flow = prior.map { $0.velocity + (velocity - $0.velocity) * fraction } ?? velocity
        return .sample(frame: elapsed, deploymentTicks: deployment, velocity: flow,
                       flying: phase == .flying, reducedMotion: reducedMotion,
                       pulseOrigin: loop?.lowerBound ?? 0, pulsePeriod: loop?.count ?? 16)
    }

    var grip: (near: SIMD3<Float>, far: SIMD3<Float>)? {
        switch kind {
        case .balloon: ([0.72, phase == .flying ? 3.27 : 2.36, 1.11], [0.66, 1.47, -1.14])
        case .glider: ([1.23, 2.43, 1.30], [1.23, 2.43, -1.30])
        case .neoGlider: ([1.06, 2.74, 1.32], [1.06, 2.74, -1.32])
        case .parachute: ([0.42, 3.18, 1.41], [0.42, 3.18, -1.41])
        case .icarus: ([0.69, 2.03, 2.27], [0.69, 2.03, -2.27])
        case .superlem where phase == .flying: ([1.59, 2.67, 1.14], [1.49, 2.55, -1.13])
        default: nil
        }
    }
}

@MainActor
final class DioramaFlightRig {
    private struct Model {
        let root: Entity
        var parts: [Entity] = []
    }

    private let puppet: Entity
    private let body: Entity
    private let near: Entity
    private let far: Entity
    private var models: [MobileDioramaFlight.Kind: Model] = [:]
    private var active: MobileDioramaFlight.Kind?

    private static let burgundy = DioramaCraft.finish(UIColor(red: 0.62, green: 0.14, blue: 0.18, alpha: 1), roughness: 0.92)
    private static let gold = DioramaCraft.finish(UIColor(red: 0.88, green: 0.59, blue: 0.21, alpha: 1), roughness: 0.79)
    private static let canvas = DioramaCraft.finish(UIColor(red: 0.94, green: 0.79, blue: 0.49, alpha: 1), roughness: 0.96)
    private static let teal = DioramaCraft.finish(UIColor(red: 0.20, green: 0.53, blue: 0.53, alpha: 1), roughness: 0.89)

    init(puppet: Entity, body: Entity, near: Entity, far: Entity) {
        self.puppet = puppet
        self.body = body
        self.near = near
        self.far = far
    }

    func draw(_ flight: MobileDioramaFlight?, motion: DioramaFlightMotion?) {
        if active != flight?.kind { active.flatMap { models[$0] }?.root.isEnabled = false }
        active = flight?.kind
        guard let flight, let motion else { return }
        let model = model(for: flight.kind)
        model.root.isEnabled = true
        switch flight.kind {
        case .carpet:
            model.root.scale = [0.31 + motion.deployment * 0.69, 1, 0.48 + motion.deployment * 0.52]
            model.root.orientation = .init(angle: motion.bank + motion.pulse * 0.09, axis: [1, 0, 0])
            for (index, fringe) in model.parts.enumerated() {
                let side: Float = index == 0 ? -1 : 1
                fringe.orientation = .init(angle: side * (0.36 * (1 - motion.deployment) + 0.17 * motion.pulse), axis: [0, 0, 1])
            }
        case .jetPack:
            for flame in model.parts {
                flame.isEnabled = flight.frame > 0
                flame.scale.y = 0.70 + motion.pulse * 0.26 + max(0, motion.pitch) * 0.45
            }
        case .icarus:
            for (index, wing) in model.parts.enumerated() {
                let side: Float = index == 0 ? -1 : 1
                wing.scale.z = 0.47 + motion.deployment * 0.53
                wing.orientation = .init(angle: side * (motion.sweep + 0.54 * (1 - motion.deployment)), axis: [1, 0, 0])
                    * .init(angle: side * (0.19 + 0.23 * motion.pulse), axis: [0, 1, 0])
            }
        case .glider, .neoGlider:
            let first = near.position(relativeTo: puppet)
            let second = far.position(relativeTo: puppet)
            model.root.position = (first + second) * 0.5
            let hands = first - second
            if simd_length_squared(hands) > 0.001 { model.root.orientation = .init(from: [0, 0, 1], to: simd_normalize(hands)) }
            let sail = model.parts[0]
            sail.orientation = .init(angle: motion.pitch * 0.31 + 0.065 * motion.pulse, axis: [0, 0, 1])
            if flight.kind == .neoGlider {
                let span = 0.24 + 0.76 * motion.deployment
                sail.scale = [0.76 + 0.24 * motion.deployment, 1, span]
                sail.orientation = sail.orientation * .init(angle: 0.20 * motion.pulse, axis: [1, 0, 0])
            }
        case .balloon:
            let size = 0.20 + motion.deployment * 0.80
            let envelope = model.parts[0]
            envelope.scale = SIMD3(repeating: size)
            envelope.position = [-1.44 * motion.pitch, 10 + 16 * motion.deployment, motion.bank * 3.6 + 0.72 * motion.pulse]
            let knot = envelope.position - [0, size * 4.6, 0]
            Self.join(model.parts[1], from: near.position(relativeTo: puppet), to: knot)
        case .parachute:
            let canopy = model.parts[0]
            let width = 0.57 + 0.43 * motion.deployment
            canopy.scale = [width, 0.65 + 0.35 * motion.deployment, width]
            canopy.position = [-0.82 * motion.pitch, 11.1, 1.35 * motion.bank + 0.55 * motion.pulse]
            canopy.orientation = .init(angle: motion.bank + 0.11 * motion.pulse, axis: [1, 0, 0])
            Self.join(model.parts[1], from: near.position(relativeTo: puppet), to: canopy.convert(position: [0, 0, 5.1], to: puppet))
            Self.join(model.parts[2], from: far.position(relativeTo: puppet), to: canopy.convert(position: [0, 0, -5.1], to: puppet))
        case .superlem:
            let angle = flight.phase == .flying ? 0.18 + motion.pitch * 0.48 + motion.pulse * 0.34 : 1.19
            model.root.orientation = .init(angle: angle, axis: [0, 0, 1])
                * .init(angle: flight.phase == .flying ? motion.pulse * 0.21 : 0, axis: [1, 0, 0])
        }
    }

    private func model(for kind: MobileDioramaFlight.Kind) -> Model {
        if let existing = models[kind] { return existing }
        let model: Model = switch kind {
        case .carpet: Self.carpet()
        case .jetPack: Self.pack()
        case .icarus: Self.wings()
        case .glider, .neoGlider: Self.glider(compact: kind == .neoGlider)
        case .balloon: Self.balloon()
        case .parachute: Self.parachute()
        case .superlem: Self.cape()
        }
        model.root.name = "flight-\(kind.rawValue)"
        switch kind {
        case .jetPack, .icarus, .superlem: body.addChild(model.root)
        default: puppet.addChild(model.root)
        }
        models[kind] = model
        return model
    }

    private static func carpet() -> Model {
        let root = Entity()
        root.position.y = 0.25
        root.addChild(DioramaCraft.box([13, 0.48, 8], burgundy, radius: 0.21))
        root.addChild(DioramaCraft.box([5.7, 0.10, 3.9], teal, radius: 0.04, at: [0, 0.26, 0]))
        for side: Float in [-1, 1] {
            root.addChild(DioramaCraft.box([11.5, 0.095, 0.22], gold, radius: 0.03, at: [0, 0.26, side * 3.24]))
        }
        let fringes = [-1.0, 1.0].map { (side: Float) in
            let fringe = Entity()
            fringe.position.x = 6.23 * side
            fringe.addChild(DioramaCraft.box([1.5, 0.30, 7.6], teal, radius: 0.13, at: [0.40 * side, 0, 0]))
            for strand in -5...5 {
                fringe.addChild(DioramaCraft.oval([0.67, 0.19, 0.28], gold, at: [side * 1.19, -0.03, Float(strand) * 0.67]))
            }
            root.addChild(fringe)
            return fringe
        }
        return Model(root: root, parts: fringes)
    }

    private static func pack() -> Model {
        let root = Entity()
        root.position = [-0.91, 1.28, 0]
        root.addChild(DioramaCraft.box([1.05, 2.69, 2.12], DioramaCraft.leather, radius: 0.30))
        let exhaust = [-1.0, 1.0].map { (side: Float) in
            let depth = side * 0.86
            root.addChild(DioramaCraft.oval([1.49, 3.38, 1.22], teal, at: [-0.49, 0.17, depth]))
            root.addChild(DioramaCraft.oval([1.05, 1.04, 1.08], DioramaCraft.brass, at: [-0.49, -1.29, depth]))
            let flame = Entity()
            flame.position = [-0.49, -1.67, depth]
            flame.addChild(DioramaCraft.oval([0.64, 2.84, 0.67], gold, at: [0, -1.1, 0]))
            flame.addChild(DioramaCraft.oval([0.35, 1.48, 0.39], canvas, at: [0, -0.58, 0]))
            root.addChild(flame)
            return flame
        }
        return Model(root: root, parts: exhaust)
    }

    private static func wings() -> Model {
        let root = Entity()
        root.position = [-0.82, 1.88, 0]
        root.addChild(DioramaCraft.box([0.67, 1.15, 2.03], DioramaCraft.leather, radius: 0.19))
        let wings = [-1.0, 1.0].map { (side: Float) in
            let wing = Entity()
            wing.position.z = side * 0.82
            wing.addChild(DioramaCraft.oval([2.24, 0.71, 6.42], canvas, at: [-0.65, 0.15, side * 2.68]))
            for index in 0..<5 {
                let t = Float(index)
                let feather = DioramaCraft.oval([1.46, 0.31, 3.15 + t * 0.40], index.isMultiple(of: 2) ? canvas : gold,
                                                 at: [-2.32 + t * 0.46, -0.19 - t * 0.07, side * (1.71 + t * 0.79)])
                feather.orientation = .init(angle: side * (-0.92 + t * 0.16), axis: [0, 1, 0])
                wing.addChild(feather)
            }
            root.addChild(wing)
            return wing
        }
        return Model(root: root, parts: wings)
    }

    private static func glider(compact: Bool) -> Model {
        let root = Entity()
        let sailHeight: Float = compact ? 5.80 : 4.85
        root.addChild(DioramaCraft.box([0.32, 0.26, 3.37], DioramaCraft.woodLight, radius: 0.09))
        for side: Float in [-1, 1] {
            let stay = cord(DioramaCraft.woodLight, width: 0.23)
            join(stay, from: [0, 0, side * 1.48], to: [-0.55, sailHeight, side * 0.44])
            root.addChild(stay)
        }
        let sail = Entity()
        sail.position = [-0.55, sailHeight, 0]
        for side: Float in [-1, 1] {
            let leading: SIMD3<Float> = [3.1, 0.35, 0]
            let edge: SIMD3<Float> = [-2.73, -0.31, side * (compact ? 6.65 : 7.8)]
            let trailing: SIMD3<Float> = [-3.8, 0.20, 0]
            let seam: SIMD3<Float> = [-3.25, 0.27, side * 4.16]
            sail.addChild(panel([leading, edge, seam], material: compact ? gold : canvas))
            sail.addChild(panel([leading, seam, trailing], material: compact ? burgundy : teal))
            let spar = cord(DioramaCraft.woodLight, width: 0.21)
            join(spar, from: leading, to: edge)
            sail.addChild(spar)
        }
        root.addChild(sail)
        return Model(root: root, parts: [sail])
    }

    private static func balloon() -> Model {
        let root = Entity()
        let envelope = Entity()
        envelope.addChild(DioramaCraft.oval([8.8, 10.8, 8.4], burgundy))
        envelope.addChild(DioramaCraft.oval([1.88, 0.80, 1.88], gold, at: [0, -4.85, 0]))
        for side: Float in [-1, 1] {
            var seam = DioramaCraftMesh()
            seam.tube([[-0.31, -4.57, side * 1.51], [-1.41, -2.53, side * 3.51],
                       [-1.84, 0.45, side * 3.98], [-1.18, 3.67, side * 2.94], [0.11, 5.08, side * 1.47]],
                      radii: .init(repeating: 0.13, count: 5))
            if let mesh = seam.resource() { envelope.addChild(DioramaCraft.form(mesh, gold)) }
        }
        let tether = cord(DioramaCraft.rootTip, width: 0.22)
        root.addChild(envelope)
        root.addChild(tether)
        return Model(root: root, parts: [envelope, tether])
    }

    private static func parachute() -> Model {
        let root = Entity()
        let canopy = Entity()
        var fabric = DioramaCraftMesh()
        fabric.loft([(0, 0, 5.42, 5.16), (0.35, 0, 5.66, 5.35), (2.09, 0, 4.84, 4.56),
                     (3.93, 0, 3.11, 2.83), (4.76, 0, 1.06, 0.94), (4.93, 0, 0.08, 0.08)])
        if let mesh = fabric.resource() { canopy.addChild(DioramaCraft.form(mesh, canvas)) }
        for row in 0..<6 {
            let angle = Float(row) * .pi / 3
            let x = cos(angle), z = sin(angle)
            var stitch = DioramaCraftMesh()
            stitch.tube([[x * 5.45, 0.21, z * 5.24], [x * 5.4, 1.16, z * 5.15], [x * 4.15, 2.98, z * 4.03],
                         [x * 2.49, 4.34, z * 2.30], [x * 0.85, 4.84, z * 0.79]], radii: .init(repeating: 0.10, count: 5))
            if let mesh = stitch.resource() { canopy.addChild(DioramaCraft.form(mesh, teal)) }
        }
        let near = cord(DioramaCraft.rootTip, width: 0.17)
        let far = cord(DioramaCraft.rootTip, width: 0.17)
        root.addChild(canopy)
        root.addChild(near)
        root.addChild(far)
        return Model(root: root, parts: [canopy, near, far])
    }

    private static func cape() -> Model {
        let root = Entity()
        root.position = [-0.92, 2.28, 0]
        let collar: SIMD3<Float> = [0, 0, 0]
        let tip: SIMD3<Float> = [-5.8, 0.06, 0]
        for side: Float in [-1, 1] {
            let shoulder: SIMD3<Float> = [-0.12, 0.03, side * 1.17]
            let billow: SIMD3<Float> = [-2.53, 0.53, side * 1.67]
            let hem: SIMD3<Float> = [-5.4, -0.12, side * 2.14]
            root.addChild(panel([collar, shoulder, billow], material: burgundy))
            root.addChild(panel([collar, billow, tip], material: burgundy))
            root.addChild(panel([billow, hem, tip], material: burgundy))
            let border = cord(gold, width: 0.14)
            join(border, from: hem, to: tip)
            root.addChild(border)
        }
        return Model(root: root)
    }

    private static func panel(_ points: [SIMD3<Float>], material: PhysicallyBasedMaterial) -> Entity {
        var surface = DioramaCraftMesh()
        let a = points[0], b = points[1], c = points[2]
        let middle = (a + b + c) / 3
        let thickness = SIMD3<Float>(0, 0.045, 0)
        surface.facet(a + thickness, b + thickness, c + thickness, centre: middle)
        surface.facet(a - thickness, b - thickness, c - thickness, centre: middle)
        guard let mesh = surface.resource() else { return Entity() }
        return DioramaCraft.form(mesh, material)
    }

    private static func cord(_ material: PhysicallyBasedMaterial, width: Float) -> ModelEntity {
        DioramaCraft.box([width, 1, width], material, radius: width * 0.3)
    }

    private static func join(_ part: Entity, from: SIMD3<Float>, to: SIMD3<Float>) {
        let span = to - from
        let length = simd_length(span)
        part.position = from + span * 0.5
        part.scale.y = length
        if length > 0.001 { part.orientation = .init(from: [0, 1, 0], to: span / length) }
    }
}
