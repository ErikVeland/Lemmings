import LemmingsDiorama
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaPuppetSculpt {
    static let faceCloth = DioramaCraft.surface("FaceCotton",
        color: UIColor(red: 0.95, green: 0.72, blue: 0.51, alpha: 1), roughness: 0.94)
    static let yarn = DioramaCraft.surface("OliveYarn",
        color: UIColor(red: 0.39, green: 0.66, blue: 0.12, alpha: 1), roughness: 0.98)
    static let wornLeather = DioramaCraft.surface("BootLeather",
        color: UIColor(red: 0.52, green: 0.31, blue: 0.18, alpha: 1), roughness: 0.87)
    static let trousers = DioramaCraft.surface("TrouserCotton",
        color: UIColor(red: 0.21, green: 0.23, blue: 0.66, alpha: 1), roughness: 0.96)
    static let thread = DioramaCraft.finish(UIColor(red: 0.53, green: 0.50, blue: 0.96, alpha: 1), roughness: 0.95)

    private static let handCotton = cotton(UIColor(red: 0.98, green: 0.68, blue: 0.43, alpha: 1))
    private static let zombieCotton = cotton(UIColor(red: 0.57, green: 0.65, blue: 0.33, alpha: 1))

    private static func cotton(_ colour: UIColor) -> PhysicallyBasedMaterial {
        var material = DioramaCraft.finish(colour, roughness: 0.94)
        material.normal = faceCloth.normal
        return material
    }

    static let coatGeometry = surfaceGeometry(sections: 24, sides: 36, point: coatPoint)
    static let coat = coatGeometry.resource() ?? DioramaCraft.sphere

    nonisolated private static func coatPoint(_ t: Float, _ angle: Float) -> SIMD3<Float> {
        let y = 2.80 * t
        let c = cos(angle), s = sin(angle)
        let hem = 0.55 * exp(-t * 3.6)
        let shoulder = 0.17 * exp(-pow((t - 0.74) / 0.24, 2))
        let collar = 1 - 0.53 * smooth(0.8, 1, t)
        let folds = 1 + (0.046 * sin(angle * 6 + t * 2) + 0.029 * cos(angle * 9 - t * 2.5)) * (1 - t)
        let radiusX = (1.03 + hem + shoulder) * collar * folds
        let radiusZ = (0.92 + hem * 0.68 + shoulder * 1.18) * collar * folds
        return [-0.16 + 0.20 * t + c * radiusX, y + 0.14 * sin(angle * 3) * (1 - t), s * radiusZ]
    }

    private static let head = makeSurface(sections: 38, sides: 56) { t, angle in headPoint(t, angle) }
    private static let longHead = makeSurface(sections: 38, sides: 56) { t, angle in
        headPoint(t, angle, elongated: true)
    }
    private static let scalp = makeScalp(elongated: false)
    private static let longScalp = makeScalp(elongated: true)

    private static func makeScalp(elongated: Bool) -> MeshResource {
        makeSurface(sections: 18, sides: 40) { t, angle in
            let front = pow(max(0, cos(angle)), 1.4)
            let threshold = 0.40 + 0.43 * front + 0.018 * cos(angle * 5)
            let shape = headPoint(threshold + t * (1 - threshold), angle, elongated: elongated)
            return shape + SIMD3(cos(angle) * 0.09, 0.11, sin(angle) * 0.09)
        }
    }

    private static let crownTones: [PhysicallyBasedMaterial] = [
        [0.72, 0.88, 0.67], [0.87, 1, 0.73], [0.68, 0.84, 0.60]
    ].map { tone in
        var material = yarn
        material.baseColor.tint = UIColor(red: tone[0], green: tone[1], blue: tone[2], alpha: 1)
        return material
    }
    private static let woolTones: [PhysicallyBasedMaterial] = [
        [0.29, 0.61, 0.095], [0.40, 0.72, 0.14], [0.24, 0.52, 0.085]
    ].map { tone in
        DioramaCraft.surface("ClayCutWool", color: UIColor(red: tone[0], green: tone[1], blue: tone[2], alpha: 1),
                             roughness: 0.97)
    }

    private static let yarnPivots: [SIMD3<Float>] = [[-0.20, 2.96, 0], [0.79, 2.80, 0], [-0.94, 2.24, 0]]
    private static let locks = makeLocks(twisted: false)
    private static let woolLocks = makeLocks(twisted: true)

    private static func makeLocks(twisted: Bool) -> [[MeshResource?]] {
        (0..<3).map { group in makeLockGroup(group, twisted: twisted) }
    }

    private static func makeLockGroup(_ group: Int, twisted: Bool) -> [MeshResource?] {
        var mesh = DioramaCraftMesh()
        var yarn = Array(repeating: DioramaCraftMesh(), count: 3)
        let strands = [12, 10, 12][group]
        for strand in 0..<strands {
            let turn = Float(strand) / Float(strands - 1)
            let offset = 2 * turn - 1
            let jitter = sin(Float(strand) * 4.1) * 0.11
            let path: [SIMD3<Float>]
            switch group {
            case 0:
                let angle = 0.25 + Float(strand) * 2 * .pi / Float(strands)
                let x = cos(angle), z = sin(angle)
                let lift = 0.49 + 0.30 * sin(angle * 1.5) + jitter
                path = [[-0.18 + 0.27 * x, 3.01, 0.27 * z],
                        [-0.17 + 0.60 * x, 3.30 + jitter, 0.57 * z],
                        [-0.18 + 1.12 * x, 3.52 + lift * 0.41, 0.98 * z],
                        [-0.25 + 1.53 * x, 3.43 + lift * 0.65, 1.40 * z],
                        [-0.37 + 1.83 * x, 3.14 + lift * 0.84, 1.69 * z]]
            case 1:
                let temple = pow(abs(offset), 1.5)
                path = [[0.25, 3.18 + jitter, 0.42 * offset],
                        [0.64, 3.20 + jitter, 0.63 * offset],
                        [1.15 - 0.21 * temple, 3.05, 0.98 * offset],
                        [1.47 - 0.43 * temple, 2.91 - 0.40 * temple, 1.32 * offset],
                        [1.51 - 0.66 * temple, 2.91 - 0.78 * temple + jitter, 1.59 * offset]]
            default:
                let angle = -1.46 + 2.92 * turn
                let back = cos(angle), side = sin(angle)
                let drape = 0.19 * sin(Float(strand) * 3.7)
                path = [[-0.30 - 0.51 * back, 3.02 + jitter, 0.47 * side],
                        [-0.32 - 0.91 * back, 2.78 + jitter, 0.89 * side],
                        [-0.36 - 1.21 * back, 2.40 + drape, 1.23 * side],
                        [-0.28 - 1.49 * back, 1.93 + drape, 1.49 * side],
                        [-0.14 - 1.67 * back, 1.43 + drape, 1.66 * side]]
            }
            let twistLock = twisted && (group == 1 || strand % 3 != 1)
            let samples = curve(path, subdivisions: twistLock ? 10 : 4).map { $0 - yarnPivots[group] }
            let width: Float = group == 0 ? 0.28 : 0.27
            let radii = samples.indices.map { index in
                let t = Float(index) / Float(samples.count - 1)
                return 0.023 + width * smooth(0, 0.18, t) * (1 - smooth(0.48, 1, t))
            }
            if twistLock {
                addWoolPly(samples, radii: radii, phase: Float(strand) * 1.67, to: &yarn)
            } else {
                mesh.tube(samples, radii: radii, sides: 9)
            }
        }
        return [mesh.resource()] + (twisted ? yarn.map { $0.resource() } : [])
    }

    private static func addWoolPly(_ centreline: [SIMD3<Float>], radii: [Float], phase: Float,
                                   to yarn: inout [DioramaCraftMesh]) {
        var arc: Float = 0
        var plies: [[SIMD3<Float>]] = [[], [], []]
        for index in centreline.indices {
            let point = centreline[index]
            let prior = centreline[max(0, index - 1)]
            let next = centreline[min(centreline.count - 1, index + 1)]
            arc += simd_distance(point, prior)
            let axis = simd_normalize(next - prior)
            let reference: SIMD3<Float> = abs(axis.y) > 0.94 ? [0, 0, 1] : [0, 1, 0]
            let across = simd_normalize(simd_cross(reference, axis))
            let up = simd_cross(axis, across)
            for ply in plies.indices {
                let twist = phase + arc * 8.6 + Float(ply) * 2 * .pi / 3
                let radial = across * cos(twist) + up * sin(twist)
                plies[ply].append(point + radial * (radii[index] * 0.46))
            }
        }
        let yarnRadii = radii.map { $0 * 0.59 }
        for (index, ply) in plies.enumerated() { yarn[index].tube(ply, radii: yarnRadii, sides: 6) }
    }

    static let legMesh = makeSurface(sections: 10, sides: 16) { t, angle in
        let radius = 0.37 + 0.13 * t + 0.055 * sin(.pi * t)
        return [cos(angle) * radius * 0.94, t - 0.5, sin(angle) * radius]
    }
    private static let bootFoot = makeSurface(sections: 20, sides: 32) { t, angle in
        let c = cos(angle), s = sin(angle)
        let dome = pow(max(0.001, sin(.pi * t)), 0.48)
        let contour = 0.86 + 0.14 * c
        return [0.24 + c * (1.04 * dome), -0.50 + t * 0.92, s * (0.68 * contour * dome)]
    }
    private static let bootSole = makeSurface(sections: 10, sides: 28) { t, angle in
        let c = cos(angle), s = sin(angle)
        let round = 0.2 + 0.80 * pow(max(0.001, sin(.pi * t)), 0.13)
        return [0.24 + c * 1.09 * round, -0.64 + t * 0.31, s * (0.64 + c * 0.09) * round]
    }
    private static let clayCutBootFoot = makeSurface(sections: 20, sides: 32) { t, angle in
        let c = cos(angle), s = sin(angle)
        let dome = (0.91 + 0.09 * smooth(0, 0.31, t)) * (1 - 0.97 * smooth(0.29, 1, t))
        let toe = copysign(pow(abs(c), 0.78), c)
        return [0.20 - 0.25 * t + toe * (1.13 * dome), -0.54 + t * (0.88 - 0.16 * c),
                s * (0.9 + 0.10 * c) * 0.66 * dome]
    }
    private static let clayCutBootSole = makeSurface(sections: 10, sides: 28) { t, angle in
        let c = cos(angle), s = sin(angle)
        let rim = smooth(0, 0.24, t) * (1 - 0.92 * smooth(0.86, 1, t))
        let round = 0.02 + 0.98 * rim
        let toe = copysign(pow(abs(c), 0.77), c)
        return [0.12 + toe * 1.13 * round, -0.64 + t * 0.22, s * (0.63 + c * 0.085) * round]
    }
    private static let bootShaft = makeSurface(sections: 15, sides: 26) { t, angle in
        let fold = 0.024 * sin(10 * t + angle * 2)
        let lip = 0.089 * exp(-pow((t - 0.93) / 0.16, 2))
        return [-0.30 + cos(angle) * (0.58 + fold + lip), t * 1.1 - 0.11,
                sin(angle) * (0.59 + fold + lip)]
    }

    static func headEntity(crest: Entity, fringe: Entity, nape: Entity, twistedWool: Bool) -> Entity {
        let anchor = Entity()
        let face = DioramaCraft.form(twistedWool ? longHead : head, faceCloth)
        face.name = "puppet-face-cloth"
        anchor.addChild(face)
        anchor.addChild(DioramaCraft.form(twistedWool ? longScalp : scalp, crownTones[2]))
        let tufts = twistedWool ? woolLocks : locks
        for (index, pivot) in [crest, fringe, nape].enumerated() {
            pivot.position = yarnPivots[index]
            anchor.addChild(pivot)
            for (part, mesh) in tufts[index].enumerated() {
                guard let mesh else { continue }
                let material = part == 0 ? crownTones[index] : woolTones[part - 1]
                pivot.addChild(DioramaCraft.form(mesh, material))
            }
        }
        return anchor
    }

    static func setComplexion(on head: Entity, zombie: Bool) {
        let face = head.findEntity(named: "puppet-face-cloth") as? ModelEntity
        face?.model?.materials = [zombie ? zombieCotton : faceCloth]
    }

    @MainActor
    final class Sleeve {
        private struct Shape: Hashable {
            let bend: Int
            let reachScale: Float
        }

        private static let pivot: SIMD3<Float> = [0, -DioramaPuppetReach.upperArm, 0]
        private static let bendIncrement = Float.pi / 90
        private static var meshes: [Shape: MeshResource] = [:]

        let shoulder = Entity()
        let grip = Entity()
        private let elbow = Entity()
        private let fabric: ModelEntity
        private let closedHand: [ModelEntity]
        private var handMaterial = handCotton
        private var palm: Entity?
        private var shape = Shape(bend: 0, reachScale: 1)
        private(set) var reachScale: Float = 1

        init() {
            fabric = DioramaCraft.form(Self.mesh(for: shape), DioramaCraft.twill)
            let glove = DioramaCraft.oval([0.49, 0.57, 0.47], handCotton, at: [-0.02, 0, -0.03])
            let thumb = DioramaCraft.oval([0.19, 0.26, 0.19], handCotton, at: [0.16, 0.055, 0.07])
            thumb.orientation = .init(angle: -0.34, axis: [0, 0, 1])
            closedHand = [glove, thumb]
            shoulder.addChild(fabric)
            elbow.position = Self.pivot
            shoulder.addChild(elbow)
            grip.position.y = -DioramaPuppetReach.forearm
            elbow.addChild(grip)
            for model in closedHand { grip.addChild(model) }
        }

        func pose(swing: Float, flare: Float, bend: Float) {
            let rotation = simd_quatf(angle: swing, axis: [0, 0, 1]) * simd_quatf(angle: flare, axis: [1, 0, 0])
            pose(rotation: rotation, bend: bend)
        }

        func setCloth(_ material: PhysicallyBasedMaterial) {
            fabric.model?.materials = [material]
        }

        func setComplexion(zombie: Bool) {
            handMaterial = zombie ? zombieCotton : handCotton
            for glove in closedHand { glove.model?.materials = [handMaterial] }
            if let palm {
                for case let model as ModelEntity in palm.children { model.model?.materials = [handMaterial] }
            }
        }

        func pose(toward target: SIMD3<Float>, pinned: Bool = false) {
            shoulder.position.x = 0.31
            let offset = (target - shoulder.position) / reachScale
            let reach = DioramaPuppetReach(toward: offset)
            if pinned { pose(rotation: reach.alignedShoulder(toward: offset), bend: reach.bend) }
            else { pose(swing: reach.swing, flare: reach.flare, bend: reach.bend) }
        }

        func showPalm(toward side: Float?, relativeTo body: Entity) {
            guard let side else {
                guard let palm, palm.isEnabled else { return }
                palm.isEnabled = false
                for model in closedHand { model.isEnabled = true }
                return
            }
            let palm: Entity
            if let existing = self.palm {
                palm = existing
            } else {
                palm = Entity()
                palm.name = "open-palm"
                grip.addChild(palm)
                palm.addChild(DioramaCraft.oval([0.54, 0.66, 0.34], handMaterial, at: [0, 0.01, 0]))
                palm.addChild(DioramaCraft.box([0.42, 0.45, 0.26], handMaterial, radius: 0.12, at: [0, 0.29, 0.01]))
                let thumb = DioramaCraft.oval([0.21, 0.37, 0.27], handMaterial, at: [-0.27, 0.13, 0.02])
                thumb.orientation = .init(angle: 0.42, axis: [0, 0, 1])
                palm.addChild(thumb)
                self.palm = palm
            }
            palm.isEnabled = true
            for model in closedHand { model.isEnabled = false }
            palm.setOrientation(.init(angle: side * 1.04, axis: [0, 1, 0]), relativeTo: body)
        }

        private func pose(rotation: simd_quatf, bend: Float) {
            shoulder.orientation = rotation
            elbow.orientation = .init(angle: bend, axis: [0, 0, 1])
            let next = Shape(bend: Int((bend / Self.bendIncrement).rounded()), reachScale: reachScale)
            guard shape != next else { return }
            shape = next
            fabric.model?.mesh = Self.mesh(for: next)
        }

        func setReachScale(_ scale: Float) {
            guard reachScale != scale else { return }
            reachScale = scale
            elbow.position = Self.pivot * scale
            grip.position.y = -DioramaPuppetReach.forearm * scale
        }

        private static func mesh(for shape: Shape) -> MeshResource {
            if let mesh = meshes[shape] { return mesh }
            let bend = Float(shape.bend) * bendIncrement
            let jointLength = (0.22 + abs(bend) * 0.055) * shape.reachScale
            let joint = pivot * shape.reachScale
            let mesh = makeSurface(sections: 20, sides: 20) { t, angle in
                let y = (-1.51 + t * 1.65) * shape.reachScale
                let cuff = 0.045 * exp(-pow((t - 0.04) / 0.055, 2))
                let radius = 0.205 + 0.145 * t + cuff
                let ring = SIMD3(cos(angle) * radius, y, sin(angle) * radius * 0.92)
                let elbowWeight = 1 - smooth(joint.y - jointLength, joint.y + jointLength, y)
                let rotation = simd_quatf(angle: bend * elbowWeight, axis: [0, 0, 1])
                return joint + rotation.act(ring - joint)
            }
            meshes[shape] = mesh
            return mesh
        }
    }

    static func boot(clayCutSole: Bool) -> Entity {
        let boot = Entity()
        boot.addChild(DioramaCraft.form(clayCutSole ? clayCutBootFoot : bootFoot, wornLeather))
        boot.addChild(DioramaCraft.form(clayCutSole ? clayCutBootSole : bootSole, DioramaCraft.sole))
        boot.addChild(DioramaCraft.form(bootShaft, wornLeather, scale: [1, 0.74, 1]))
        return boot
    }

    static let stitchGeometry: DioramaCraftMesh = {
        var mesh = DioramaCraftMesh()
        for side: Float in [-1, 1] {
            for index in 0..<6 {
                let height = 0.17 + Float(index) * 0.102
                let theta = side * (0.88 + 0.068 * sin(Float(index) * 1.1))
                func lifted(_ h: Float, _ a: Float) -> SIMD3<Float> {
                    coatPoint(h, a) + [cos(a) * 0.042, 0, sin(a) * 0.057]
                }
                let end = side * 0.100
                mesh.tube([lifted(height - 0.014, theta - end),
                           lifted(height, theta),
                           lifted(height + 0.013, theta + end)],
                          radii: [0.025, 0.042, 0.024], sides: 6)
            }
        }
        for index in 0..<26 {
            let angle = Float(index) * .pi * 2 / 26
            let at = coatPoint(0.064, angle)
            let before = coatPoint(0.062, angle - 0.038)
            let after = coatPoint(0.067, angle + 0.040)
            let offset = SIMD3(cos(angle) * 0.035, 0, sin(angle) * 0.035)
            mesh.tube([before + offset, at + offset * 1.43, after + offset],
                      radii: [0.017, 0.025, 0.017], sides: 5)
        }
        return mesh
    }()

    private static let coatStitchMesh = stitchGeometry.resource()

    static func stitches() -> ModelEntity? {
        coatStitchMesh.map { DioramaCraft.form($0, thread) }
    }

    static func headPoint(_ t: Float, _ angle: Float, elongated: Bool = false) -> SIMD3<Float> {
        let round = pow(max(0.00008, sin(.pi * t)), 0.46)
        let c = cos(angle), s = sin(angle)
        let lowerFace = exp(-pow((t - 0.34) / 0.27, 2))
        let front = c * (1 + 0.16 * (1 - c * c))
        let centre = 0.07 + 0.76 * lowerFace
        let depth = (1.25 + 0.30 * lowerFace) * round
        let width = (1.10 + 0.20 * lowerFace) * round
        let height = t * 3.28 - 0.33 * (1 - smooth(0.12, 0.78, t))
        let length = elongated ? 0.49 * lowerFace * (0.44 + 0.56 * max(0, c)) : 0
        let cheekWidth = elongated ? 1 - 0.065 * lowerFace : 1
        return [centre + depth * front + length, height, width * s * cheekWidth]
    }

    nonisolated private static func smooth(_ low: Float, _ high: Float, _ t: Float) -> Float {
        let n = min(1, max(0, (t - low) / (high - low)))
        return n * n * (3 - 2 * n)
    }

    private static func makeSurface(sections: Int, sides: Int,
                                    point: (Float, Float) -> SIMD3<Float>) -> MeshResource {
        surfaceGeometry(sections: sections, sides: sides, point: point).resource() ?? DioramaCraft.sphere
    }

    private static func surfaceGeometry(sections: Int, sides: Int,
                                        point: (Float, Float) -> SIMD3<Float>) -> DioramaCraftMesh {
        var mesh = DioramaCraftMesh()
        for row in 0...sections {
            let v = Float(row) / Float(sections)
            for column in 0...sides {
                let u = Float(column) / Float(sides)
                let a = u * .pi * 2
                let du = point(v, a + 0.005) - point(v, a - 0.005)
                let dv = point(min(1, v + 0.005), a) - point(max(0, v - 0.005), a)
                mesh.vertex(point(v, a), normal: simd_normalize(simd_cross(dv, du)), uv: [u, v])
                if row > 0, column < sides {
                    let a = UInt32((row - 1) * (sides + 1) + column)
                    let b = a + UInt32(sides + 1)
                    mesh.indices += [a, b, a + 1, b, b + 1, a + 1]
                }
            }
        }
        return mesh
    }

    private static func curve(_ points: [SIMD3<Float>], subdivisions: Int) -> [SIMD3<Float>] {
        var samples: [SIMD3<Float>] = []
        for i in 0..<(points.count - 1) {
            let a = points[max(0, i - 1)], b = points[i]
            let c = points[i + 1], d = points[min(points.count - 1, i + 2)]
            for sample in 0..<subdivisions {
                let t = Float(sample) / Float(subdivisions)
                let blend = (c - a) * t
                let quadratic = (2 * a - 5 * b + 4 * c - d) * t * t
                let cubic = (3 * b - a - 3 * c + d) * t * t * t
                samples.append(b + (blend + quadratic + cubic) * 0.5)
            }
        }
        if let last = points.last { samples.append(last) }
        return samples
    }
}
