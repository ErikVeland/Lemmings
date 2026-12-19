import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

@MainActor
final class DioramaVaultPoleRig {
    private static let depth = DioramaExitPassage.walkingDepth + 1.05
    private typealias Shape = [SIMD3<Float>?]
    private static var meshes: [Shape: MeshResource] = [:]
    let root = Entity()
    private let shaft = ModelEntity()
    private let grip = DioramaCraft.oval([1.27, 1.02, 0.96], DioramaCraft.leather)
    private let tip = DioramaCraft.oval([1.12, 0.90, 0.94], DioramaCraft.brass)
    private let contact = DioramaCraft.oval([0.62, 0.62, 0.57], DioramaCraft.ochre)
    private var previousShape: Shape?

    init(actorID: Int) {
        root.name = "vault-pole-\(actorID)"
        shaft.name = "vault-shaft"
        grip.name = "vault-grip"
        tip.name = "vault-tip"
        contact.name = "vault-tip-contact"
        for node in [shaft, grip, tip, contact] { root.addChild(node) }
    }

    func draw(_ vault: MobileDioramaVault, in section: DioramaSection, reducedMotion: Bool) -> SIMD3<Float>? {
        guard let start = vault.points.first, let end = vault.points.last else { return nil }
        root.position = [Float(start.x) - Float(section.x), Float(section.y) - Float(start.y), Self.depth]
        let bounds = section.bounds
        func position(_ i: Int) -> SIMD3<Float> {
            let point = vault.points[i]
            let z = DioramaVaultMotion.shaftDepth(index: i, count: vault.points.count,
                                                 frame: vault.frame, reducedMotion: reducedMotion)
            return [Float(point.x - start.x), Float(start.y - point.y), z]
        }
        let shape = vault.points.indices.map { i in bounds.contains(vault.points[i]) ? position(i) : nil }
        if shape != previousShape {
            let mesh = Self.mesh(for: shape)
            shaft.isEnabled = mesh != nil
            if let mesh {
                if shaft.model == nil { shaft.model = .init(mesh: mesh, materials: [DioramaCraft.rootTip]) }
                else { shaft.model?.mesh = mesh }
            }
            previousShape = shape
        }
        let endIndex = vault.points.count - 1
        tip.position = position(endIndex)
        tip.isEnabled = bounds.contains(end)
        contact.position = tip.position + [0, 0, 0.43]
        contact.isEnabled = tip.isEnabled && (vault.obstruction != nil || vault.supportedTip)
        guard let index = vault.gripIndex, vault.points.indices.contains(index) else { return nil }
        grip.position = position(index)
        grip.isEnabled = bounds.contains(vault.points[index])
        let before = position(max(0, index - 1)), after = position(min(endIndex, index + 1))
        let axis = after - before
        grip.orientation = .init(angle: atan2(axis.y, axis.x), axis: [0, 0, 1])
        return root.position + grip.position
    }

    private static func mesh(for shape: Shape) -> MeshResource? {
        if let cached = meshes[shape] { return cached }
        var form = DioramaCraftMesh()
        var span: [SIMD3<Float>] = []
        for point in shape {
            if let point { span.append(point) }
            else if !span.isEmpty {
                form.tube(span, radii: .init(repeating: 0.36, count: span.count), sides: 7)
                span.removeAll(keepingCapacity: true)
            }
        }
        form.tube(span, radii: .init(repeating: 0.36, count: span.count), sides: 7)
        guard let mesh = form.resource() else { return nil }
        if meshes.count >= 144 { meshes.removeAll(keepingCapacity: true) }
        meshes[shape] = mesh
        return mesh
    }
}

@MainActor
enum DioramaMagnoBootModel {
    static let prototype: Entity = {
        let magnet = Entity()
        magnet.addChild(DioramaCraft.box([1.92, 0.27, 1.06], DioramaCraft.iron, radius: 0.12, at: [0.19, -0.51, 0]))
        for side: Float in [-1, 1] {
            let rim = DioramaCraft.box([1.62, 0.30, 0.26], DioramaCraft.brass, radius: 0.11,
                                          at: [0.26, -0.34, side * 0.52])
            let rivet = DioramaCraft.oval([0.29, 0.38, 0.35], DioramaCraft.ochre,
                                          at: [0.79, -0.21, side * 0.50])
            magnet.addChild(rim)
            magnet.addChild(rivet)
        }
        return magnet
    }()
}
