import LemmingsDiorama
import NxlvKit
import RealityKit
import simd
import UIKit

extension NeoLemmixIdentityCue.Kind {
    var motion: DioramaIdentityMotion.Kind {
        switch self {
        case .clone: .clone
        case .infection: .infection
        }
    }
}

@MainActor
final class DioramaIdentityRig {
    let root = Entity()
    private let loops: [ModelEntity]
    private let contact: ModelEntity?

    private static let loop = stitchLoop()
    private static let thread = contactThread()

    init(kind: NeoLemmixIdentityCue.Kind) {
        let colour = kind == .clone ? UIColor(red: 0.93, green: 0.76, blue: 0.49, alpha: 1)
            : UIColor(red: 0.67, green: 0.77, blue: 0.37, alpha: 1)
        let surface = UnlitMaterial(color: colour)
        loops = (0..<2).map { index in
            let model = DioramaCraft.form(Self.loop, surface)
            model.name = "identity-stitches-\(index)"
            model.components.set(DynamicLightShadowComponent(castsShadow: false))
            return model
        }
        if kind == .infection {
            let thread = DioramaCraft.form(Self.thread, surface)
            thread.name = "infection-contact-thread"
            thread.components.set(DynamicLightShadowComponent(castsShadow: false))
            contact = thread
        } else { contact = nil }
        root.name = "identity-\(kind.rawValue)"
        for loop in loops { root.addChild(loop) }
        if let contact { root.addChild(contact) }
    }

    func draw(_ cue: NeoLemmixIdentityCue, age: Float, reducedMotion: Bool) {
        let pose = DioramaIdentityMotion.trace(cue.kind.motion, age: age, duration: NeoLemmixIdentityCue.lifetime,
                                              reducedMotion: reducedMotion)
        root.components.set(OpacityComponent(opacity: pose.opacity))
        let facing = Float(cue.direction.rawValue)
        for (index, loop) in loops.enumerated() {
            let side: Float = index == 0 ? -1 : 1
            let radius = pose.radius * (index == 0 ? 1 : 0.72)
            loop.scale = [radius, 0.88 * radius, radius]
            loop.position = [0.38 * side * facing, 3.5 + pose.lift + 0.25 * side, 1.45 + side * pose.separation]
            loop.orientation = .init(angle: side * (0.56 + pose.turn), axis: [0, 1, 0])
                * .init(angle: side * 0.21 * facing, axis: [0, 0, 1])
        }
        if let contact {
            let start: SIMD3<Float> = [Float(cue.source.x - cue.point.x), 3.45 + Float(cue.point.y - cue.source.y), 3.2]
            let end: SIMD3<Float> = [0, 3.45, 3.2]
            let span = end - start
            let length = simd_length(span)
            contact.isEnabled = length > 0.15
            if contact.isEnabled {
                contact.position = start
                contact.scale = [length, 0.78 + 0.28 * pose.lift, 1]
                contact.orientation = .init(from: [1, 0, 0], to: span / length)
            }
        }
    }

    private static func stitchLoop() -> MeshResource {
        var mesh = DioramaCraftMesh()
        for stitch in 0..<9 {
            let path = (0...4).map { segment -> SIMD3<Float> in
                let angle = (Float(stitch) + 0.14 * Float(segment)) * 2 * .pi / 9
                return [cos(angle), sin(angle), 0.19 * sin(angle * 2)]
            }
            mesh.tube(path, radii: [0.051, 0.082, 0.092, 0.081, 0.049], sides: 6)
        }
        return mesh.resource() ?? .generateSphere(radius: 0.20)
    }

    private static func contactThread() -> MeshResource {
        var mesh = DioramaCraftMesh()
        mesh.tube([[0, 0, 0], [0.26, 0.38, 0.11], [0.54, -0.18, 0.31], [0.79, 0.27, 0.21], [1, 0, 0]],
                  radii: [0.08, 0.16, 0.19, 0.17, 0.09], sides: 6)
        return mesh.resource() ?? .generateBox(size: [1, 0.22, 0.22])
    }
}
