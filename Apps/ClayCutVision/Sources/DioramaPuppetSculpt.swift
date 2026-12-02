import LemmingsDiorama
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaPuppetSculpt {
    private static let faceCloth = DioramaCraft.surface("FaceCotton",
        color: UIColor(red: 0.76, green: 0.56, blue: 0.36, alpha: 1), roughness: 0.97)
    private static let yarn = DioramaCraft.surface("OliveYarn",
        color: UIColor(red: 0.46, green: 0.42, blue: 0.22, alpha: 1), roughness: 0.99)
    static let trousers = tinted(DioramaCraft.surface("TrouserCotton",
        color: UIColor(red: 0.34, green: 0.29, blue: 0.21, alpha: 1), roughness: 0.98), [0.84, 0.78, 0.65])
    static let thread = DioramaCraft.finish(UIColor(red: 0.69, green: 0.47, blue: 0.25, alpha: 1), roughness: 0.96)

    private static let handCotton = tinted(faceCloth, [0.99, 0.92, 0.81])
    private static let earCotton = tinted(faceCloth, [0.95, 0.89, 0.78])
    private static let bootLeather = tinted(DioramaCraft.surface("BootLeather",
        color: UIColor(red: 0.30, green: 0.21, blue: 0.15, alpha: 1), roughness: 0.96), [0.75, 0.70, 0.65])
    private static let bootRubber = DioramaCraft.finish(UIColor(red: 0.20, green: 0.15, blue: 0.11, alpha: 1), roughness: 0.98)
    private static let headThread = DioramaCraft.finish(UIColor(red: 0.62, green: 0.43, blue: 0.27, alpha: 1), roughness: 0.98)

    private static func tinted(_ source: PhysicallyBasedMaterial, _ tone: SIMD3<Float>) -> PhysicallyBasedMaterial {
        var material = source
        var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
        material.baseColor.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        material.baseColor.tint = UIColor(red: red * CGFloat(tone.x), green: green * CGFloat(tone.y),
                                          blue: blue * CGFloat(tone.z), alpha: alpha)
        return material
    }

    static let coatGeometry = surfaceGeometry(sections: 29, sides: 36, textureScale: [2, 1.7], point: coatPoint)
    static let coat = coatGeometry.resource() ?? DioramaCraft.sphere

    nonisolated private static func coatPoint(_ t: Float, _ angle: Float) -> SIMD3<Float> {
        let y = 2.90 * t
        let c = cos(angle), s = sin(angle)
        let skirt = 0.39 * exp(-t * 4.0)
        let shoulder = 0.17 * exp(-pow((t - 0.73) / 0.22, 2))
        let collar = 1 - 0.51 * smooth(0.79, 0.97, t)
        let turnedHem = 0.07 * exp(-pow((t - 0.048) / 0.038, 2)) - 0.12 * (1 - smooth(0, 0.033, t))
        let collarRoll = 0.053 * exp(-pow((t - 0.964) / 0.026, 2))
        let folds = 1 + (0.035 * sin(angle * 6 + t * 2) + 0.025 * cos(angle * 9 - t * 2.5)) * (1 - t)
        let radiusX = (1.13 + skirt + shoulder) * collar * folds + turnedHem + collarRoll
        let radiusZ = (0.93 + skirt * 0.70 + shoulder * 1.45) * collar * folds + turnedHem + collarRoll
        let placket = 0.09 * pow(max(0, c), 24) * (1 - smooth(0.84, 0.96, t))
        return [-0.14 + 0.12 * t + c * radiusX + placket,
                y + 0.09 * sin(angle * 3) * (1 - t), s * radiusZ]
    }

    private static let head = makeSurface(sections: 38, sides: 56, textureScale: [2, 1.65], point: headPoint)
    private static let scalp = makeSurface(sections: 18, sides: 40) { t, angle in
        let facing = (1 + cos(angle)) * 0.5
        let threshold = 0.43 + 0.42 * pow(facing, 2.3) + 0.018 * cos(angle * 5 + 0.9)
        let shape = headPoint(threshold + t * (1 - threshold), angle)
        return shape + SIMD3(cos(angle) * 0.081, 0.08, sin(angle) * 0.081)
    }

    private static let scalpWool = tinted(yarn, [0.63, 0.59, 0.44])
    private static let lockTones: [PhysicallyBasedMaterial] = [
        tinted(yarn, [0.91, 0.90, 0.76]), tinted(yarn, [0.81, 0.77, 0.65]), tinted(yarn, [0.73, 0.70, 0.57])
    ]

    private static let yarnPivots: [SIMD3<Float>] = [[0.64, 2.94, 0], [1.02, 2.65, 0], [-0.82, 2.46, 0]]
    private static let locks: [MeshResource?] = {
        var crown = DioramaCraftMesh()
        for index in 0..<7 {
            let lane = Float(index - 3) / 3
            let edge = abs(lane)
            let offset = sin(Float(index) * 2.1) * 0.10
            let path: [SIMD3<Float>] = [
                [1.10 - edge * 0.21, 2.64 + offset, 0.65 * lane],
                [0.69 - edge * 0.14, 3.02 - edge * 0.14 + offset, 0.83 * lane],
                [0.02, 3.29 - edge * 0.24 + offset * 0.5, 0.98 * lane + 0.06],
                [-0.71, 3.06 - edge * 0.29 + offset, 1.04 * lane + 0.06],
                [-1.49 + offset, 2.73 - edge * 0.32, 0.98 * lane + 0.10],
                [-1.89 + offset * 1.9, 2.62 - 0.25 * edge + offset * 0.7, 0.81 * lane + 0.14]
            ]
            addLock(path, width: 0.19 + 0.027 * edge, phase: Float(index) * 1.67, pivot: yarnPivots[0], to: &crown)
            if index.isMultiple(of: 2) {
                let tail = path[4] - yarnPivots[0]
                let fibre = [tail + [0.32, 0.045, 0.04], tail + [-0.12, 0.14, 0.063],
                             tail + [-0.44, 0.10, 0.079], tail + [-0.66, 0.21, 0.041]]
                let samples = curve(fibre)
                let radii = samples.indices.map { 0.025 * (1 - Float($0) / Float(samples.count)) }
                crown.tube(samples, radii: radii, sides: 5)
            }
        }

        var fringe = DioramaCraftMesh()
        var nape = DioramaCraftMesh()
        for side: Float in [-1, 1] {
            for index in 0..<4 {
                let row = Float(index)
                let jitter = sin(row * 2.1 + side) * 0.082
                let templePath: [SIMD3<Float>] = [
                    [1.25 - row * 0.13, 2.66 - row * 0.085 + jitter, side * (0.41 + row * 0.16)],
                    [0.78 - row * 0.07, 2.68 - row * 0.19, side * (0.78 + row * 0.13)],
                    [0.15, 2.56 - row * 0.20 + jitter, side * (1.10 + row * 0.055)],
                    [-0.60, 2.26 - row * 0.15, side * (1.30 + row * 0.045)],
                    [-1.31 + jitter, 2.00 - row * 0.145, side * (1.21 + jitter)],
                    [-1.80 + row * 0.045 + jitter + side * 0.05, 2.11 - row * 0.13, side * (1.02 + jitter)]
                ]
                addLock(templePath, width: 0.164 + row * 0.009, phase: row * 1.8 + side,
                        pivot: yarnPivots[1], to: &fringe)
            }

            for index in 0..<3 {
                let row = Float(index)
                let backPath: [SIMD3<Float>] = [
                    [-0.38 - row * 0.12, 2.68 - row * 0.20, side * (0.57 + row * 0.26)],
                    [-1.01, 2.44 - row * 0.17, side * (0.75 + row * 0.18)],
                    [-1.65, 2.09 - row * 0.15, side * (0.68 + row * 0.18)],
                    [-1.99 - row * 0.03, 1.90 - row * 0.12, side * (0.59 + row * 0.17)],
                    [-2.02 + row * 0.07, 1.95 - row * 0.19, side * (0.45 + row * 0.23)]
                ]
                addLock(backPath, width: 0.18 - row * 0.012, phase: row * 2.4 - side,
                        pivot: yarnPivots[2], to: &nape)
            }
        }
        return [crown.resource(), fringe.resource(), nape.resource()]
    }()

    private static func addLock(_ controls: [SIMD3<Float>], width: Float, phase: Float,
                                pivot: SIMD3<Float>, to mesh: inout DioramaCraftMesh) {
        let centreline = curve(controls).map { $0 - pivot }
        var arc: Float = 0
        var paths: [[SIMD3<Float>]] = [[], [], []]
        var radii: [Float] = []
        for index in centreline.indices {
            let point = centreline[index]
            let prior = centreline[max(0, index - 1)]
            let next = centreline[min(centreline.count - 1, index + 1)]
            arc += simd_distance(point, prior)
            let axis = simd_normalize(next - prior)
            let across = simd_normalize(simd_cross([0, 1, 0], axis))
            let up = simd_cross(axis, across)
            let t = Float(index) / Float(centreline.count - 1)
            let radius = width * (0.35 + 0.65 * smooth(0, 0.18, t)) * (1 - 0.82 * smooth(0.67, 1, t))
            for ply in paths.indices {
                let twist = phase + arc * 8.6 + Float(ply) * 2 * .pi / 3
                let spun = across * cos(twist) + up * sin(twist)
                paths[ply].append(point + spun * (radius * 0.44))
            }
            radii.append(radius * 0.65)
        }
        for path in paths { mesh.tube(path, radii: radii, sides: 6) }
    }

    static let legMesh = makeSurface(sections: 10, sides: 16, textureScale: [1, 1.3]) { t, angle in
        let wrinkle = 0.018 * sin(t * 17 + angle * 2)
        let radius = 0.35 + 0.137 * t + 0.066 * sin(.pi * t) + wrinkle
        return [cos(angle) * radius * 0.94, t - 0.5, sin(angle) * radius]
    }
    private static let bootFoot = makeSurface(sections: 20, sides: 32, point: bootPoint)

    nonisolated private static func bootPoint(_ t: Float, _ angle: Float) -> SIMD3<Float> {
        let c = cos(angle), s = sin(angle)
        let dome = (0.91 + 0.09 * smooth(0, 0.31, t)) * (1 - 0.97 * smooth(0.29, 1, t))
        let toe = copysign(pow(abs(c), 0.78), c)
        let width = (0.9 + 0.10 * c) * 0.66 * dome
        return [0.20 - 0.25 * t + toe * (1.13 * dome), -0.54 + t * (0.88 - 0.16 * c), s * width]
    }

    private static let bootSole = makeSurface(sections: 10, sides: 28) { t, angle in
        let c = cos(angle), s = sin(angle)
        let rim = smooth(0, 0.24, t) * (1 - 0.92 * smooth(0.86, 1, t))
        let round = 0.02 + 0.98 * rim
        let toe = copysign(pow(abs(c), 0.77), c)
        return [0.12 + toe * 1.13 * round, -0.64 + t * 0.22, s * (0.63 + c * 0.085) * round]
    }

    private static let bootShaft = makeSurface(sections: 15, sides: 26) { t, angle in
        let fold = 0.037 * sin(16 * t + angle * 2) * (1 - t)
        let lip = 0.063 * exp(-pow((t - 0.88) / 0.11, 2)) - 0.051 * smooth(0.88, 1, t)
        return [-0.30 + cos(angle) * (0.51 + fold + lip), t * 1.1 - 0.10,
                sin(angle) * (0.52 + fold + lip)]
    }

    private static let bootStitch = DioramaCraft.finish(UIColor(red: 0.39, green: 0.30, blue: 0.22, alpha: 1), roughness: 0.94)
    private static let bootToeSeam: MeshResource? = {
        var mesh = DioramaCraftMesh()
        let offsets: [Float] = [-0.096, 0, 0.096]
        for stitch in 0..<9 {
            let angle = -1.21 + Float(stitch) * 0.292
            let path = offsets.map { offset -> SIMD3<Float> in
                let around = angle + offset
                return bootPoint(0.34, around) + [cos(around) * 0.026, 0.023, sin(around) * 0.026]
            }
            mesh.tube(path, radii: [0.009, 0.019, 0.009], sides: 5)
        }
        return mesh.resource()
    }()

    static func headEntity(crest: Entity, fringe: Entity, nape: Entity) -> Entity {
        let anchor = Entity()
        anchor.addChild(DioramaCraft.form(head, faceCloth))
        anchor.addChild(DioramaCraft.form(scalp, scalpWool))
        for side: Float in [-1, 1] {
            let at = headPoint(0.52, side * 1.73)
            let ear = DioramaCraft.oval([0.34, 0.42, 0.19], earCotton, at: at - [0.07, 0.04, side * 0.034])
            ear.orientation = .init(angle: side * 0.31, axis: [1, 0, 0])
            anchor.addChild(ear)
        }
        if let underseam { anchor.addChild(DioramaCraft.form(underseam, headThread)) }
        for (index, pivot) in [crest, fringe, nape].enumerated() {
            pivot.position = yarnPivots[index]
            anchor.addChild(pivot)
            if let tuft = locks[index] {
                pivot.addChild(DioramaCraft.form(tuft, lockTones[index]))
            }
        }
        return anchor
    }

    private static let underseam: MeshResource? = {
        var mesh = DioramaCraftMesh()
        for side: Float in [-1, 1] {
            for index in 0..<6 {
                let t = 0.19 + Float(index) * 0.037
                let angle = side * (1.85 + t * 0.35)
                let at = headPoint(t, angle)
                let before = headPoint(t - 0.013, angle - 0.025)
                let after = headPoint(t + 0.013, angle + 0.025)
                let normal = SIMD3<Float>(cos(angle), -0.32, sin(angle))
                mesh.tube([before + normal * 0.013, at + normal * 0.035, after + normal * 0.013],
                          radii: [0.009, 0.017, 0.009], sides: 5)
            }
        }
        return mesh.resource()
    }()

    @MainActor
    final class Sleeve {
        private static let pivot: SIMD3<Float> = [0, -DioramaPuppetReach.upperArm, 0]
        private static let bendIncrement = Float.pi / 90
        private static var meshes: [Int: MeshResource] = [:]

        let shoulder = Entity()
        let grip = Entity()
        private let elbow = Entity()
        private let fabric: ModelEntity
        private var bendStep = 0

        init() {
            fabric = DioramaCraft.form(Self.mesh(at: 0), DioramaCraft.twill)
            shoulder.addChild(fabric)
            elbow.position = Self.pivot
            shoulder.addChild(elbow)
            grip.position.y = -DioramaPuppetReach.forearm
            elbow.addChild(grip)
            grip.addChild(DioramaCraft.oval([0.59, 0.67, 0.52], handCotton, at: [-0.025, -0.016, -0.03]))
            let thumb = DioramaCraft.oval([0.25, 0.31, 0.22], handCotton, at: [0.18, 0.063, 0.072])
            thumb.orientation = .init(angle: -0.34, axis: [0, 0, 1])
            grip.addChild(thumb)
        }

        func pose(swing: Float, flare: Float, bend: Float) {
            shoulder.orientation = .init(angle: swing, axis: [0, 0, 1])
                * .init(angle: flare, axis: [1, 0, 0])
            elbow.orientation = .init(angle: bend, axis: [0, 0, 1])
            let step = Int((bend / Self.bendIncrement).rounded())
            guard step != bendStep else { return }
            bendStep = step
            fabric.model?.mesh = Self.mesh(at: step)
        }

        private static func mesh(at step: Int) -> MeshResource {
            if let mesh = meshes[step] { return mesh }
            let bend = Float(step) * bendIncrement
            let jointLength = 0.22 + abs(bend) * 0.055
            let mesh = makeSurface(sections: 20, sides: 20, textureScale: [2, 1.25]) { t, angle in
                let y = -1.51 + t * 1.65
                let cuff = 0.065 * exp(-pow((t - 0.054) / 0.056, 2))
                let fold = 0.023 * sin(17 * t + angle * 3) * sin(.pi * t)
                let radius = 0.24 + 0.146 * t + cuff + fold
                let ring = SIMD3(cos(angle) * radius, y, sin(angle) * radius * 0.92)
                let elbowWeight = 1 - smooth(pivot.y - jointLength, pivot.y + jointLength, y)
                let rotation = simd_quatf(angle: bend * elbowWeight, axis: [0, 0, 1])
                return pivot + rotation.act(ring - pivot)
            }
            meshes[step] = mesh
            return mesh
        }
    }

    static func boot() -> Entity {
        let boot = Entity()
        boot.addChild(DioramaCraft.form(bootFoot, bootLeather))
        boot.addChild(DioramaCraft.form(bootSole, bootRubber))
        boot.addChild(DioramaCraft.form(bootShaft, bootLeather, scale: [1, 0.74, 1]))
        if let bootToeSeam { boot.addChild(DioramaCraft.form(bootToeSeam, bootStitch)) }
        return boot
    }

    static let stitchGeometry: DioramaCraftMesh = {
        var mesh = DioramaCraftMesh()
        for side: Float in [-1, 1] {
            for index in 0..<6 {
                let height = 0.14 + Float(index) * 0.113 + 0.013 * sin(Float(index) * 2.7 + side)
                let theta = side * (0.92 + 0.064 * sin(Float(index) * 1.15))
                func lifted(_ h: Float, _ a: Float) -> SIMD3<Float> {
                    coatPoint(h, a) + [cos(a) * 0.048, 0, sin(a) * 0.073]
                }
                let end = side * (0.154 + 0.023 * sin(Float(index) * 4))
                let wrinkle = index % 2 == 0 ? 0.018 as Float : -0.011
                mesh.tube([lifted(height - wrinkle, theta - end),
                           lifted(height, theta),
                           lifted(height + wrinkle, theta + end)],
                          radii: [0.017, 0.042, 0.018], sides: 6)
            }
        }
        for index in 0..<25 {
            let angle = Float(index) * .pi * 2 / 25
            let t = 0.068 + 0.007 * sin(Float(index) * 2.17)
            let at = coatPoint(t, angle)
            let before = coatPoint(t - 0.004, angle - 0.056)
            let after = coatPoint(t + 0.004, angle + 0.048)
            let offset = SIMD3(cos(angle) * 0.044, 0, sin(angle) * 0.044)
            mesh.tube([before + offset, at + offset * 1.43, after + offset],
                      radii: [0.014, 0.031, 0.014], sides: 5)
        }
        return mesh
    }()

    private static let coatStitchMesh = stitchGeometry.resource()

    static func stitches() -> ModelEntity? {
        coatStitchMesh.map { DioramaCraft.form($0, thread) }
    }

    nonisolated static func headPoint(_ t: Float, _ angle: Float) -> SIMD3<Float> {
        let round = pow(max(0.00008, sin(.pi * t)), 0.48)
        let c = cos(angle), s = sin(angle)
        let cheek = exp(-pow((t - 0.39) / 0.27, 2))
        let irregularity = 1 + (0.013 * sin(angle * 3 + t * 4) + 0.009 * cos(angle * 7 - t * 3)) * round
        let front = max(0, c)
        let nose = 0.22 * exp(-pow((t - 0.52) / 0.082, 2)) * pow(front, 10)
        let centre = 0.07 + 0.29 * cheek
        let depth = (1.24 + 0.17 * cheek) * round * irregularity
        let width = (1.11 + 0.20 * cheek) * round * irregularity
        let height = t * 3.12 - 0.16 * (1 - smooth(0.08, 0.58, t))
        return [centre + depth * c + nose, height, width * s]
    }

    nonisolated private static func smooth(_ low: Float, _ high: Float, _ t: Float) -> Float {
        let n = min(1, max(0, (t - low) / (high - low)))
        return n * n * (3 - 2 * n)
    }

    private static func makeSurface(sections: Int, sides: Int, textureScale: SIMD2<Float> = .one,
                                    point: (Float, Float) -> SIMD3<Float>) -> MeshResource {
        surfaceGeometry(sections: sections, sides: sides, textureScale: textureScale, point: point).resource()
            ?? DioramaCraft.sphere
    }

    private static func surfaceGeometry(sections: Int, sides: Int, textureScale: SIMD2<Float>,
                                        point: (Float, Float) -> SIMD3<Float>) -> DioramaCraftMesh {
        var mesh = DioramaCraftMesh()
        for row in 0...sections {
            let v = Float(row) / Float(sections)
            for column in 0...sides {
                let u = Float(column) / Float(sides)
                let a = u * .pi * 2
                let du = point(v, a + 0.005) - point(v, a - 0.005)
                let dv = point(min(1, v + 0.005), a) - point(max(0, v - 0.005), a)
                mesh.vertex(point(v, a), normal: simd_normalize(simd_cross(dv, du)), uv: SIMD2(u, v) * textureScale)
                if row > 0, column < sides {
                    let a = UInt32((row - 1) * (sides + 1) + column)
                    let b = a + UInt32(sides + 1)
                    mesh.indices += [a, b, a + 1, b, b + 1, a + 1]
                }
            }
        }
        return mesh
    }

    private static func curve(_ points: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var samples: [SIMD3<Float>] = []
        for i in 0..<(points.count - 1) {
            let a = points[max(0, i - 1)], b = points[i]
            let c = points[i + 1], d = points[min(points.count - 1, i + 2)]
            for sample in 0..<7 {
                let t = Float(sample) / 7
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
