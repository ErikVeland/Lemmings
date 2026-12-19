import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

@MainActor
final class DioramaLiveRope {
    private static let depth: Float = -0.85
    let root = Entity()
    private var previous: MobileDioramaDynamics.Rope?
    private var cord: ModelEntity?
    private lazy var hook = DioramaObjectModels.ropeHook()

    func reset() {
        root.children.removeAll()
        previous = nil
        cord = nil
    }

    func update(_ route: MobileDioramaDynamics.Rope?, in section: DioramaSection) {
        guard route != previous else { return }
        guard let route, let end = route.points.last else { reset(); return }
        previous = route
        cord?.removeFromParent()
        cord = nil
        var mesh = DioramaCraftMesh()
        var span: [SIMD3<Float>] = []
        for point in route.points {
            if contains(point, in: section) {
                span.append(place(point, in: section))
            } else {
                mesh.tube(span, radii: .init(repeating: 0.38, count: span.count))
                span.removeAll(keepingCapacity: true)
            }
        }
        mesh.tube(span, radii: .init(repeating: 0.38, count: span.count))
        if let surface = mesh.resource() {
            let cord = DioramaCraft.form(surface, DioramaCraft.rootTip)
            cord.name = "world-rope-cord"
            root.addChild(cord)
            self.cord = cord
        }
        let visible = contains(route.tip, in: section)
        if visible {
            if hook.parent == nil {
                hook.name = "world-rope-hook"
                root.addChild(hook)
            }
            let tip = place(route.tip, in: section)
            let heading = tip - place(end, in: section)
            hook.position = tip
            hook.orientation = .init(angle: atan2(heading.y, heading.x), axis: [0, 0, 1])
        }
        if hook.parent != nil { hook.isEnabled = visible }
    }

    private func contains(_ point: MobilePoint, in section: DioramaSection) -> Bool {
        Double(section.x) <= point.x && point.x < Double(section.x + section.width)
            && Double(section.y) <= point.y && point.y < Double(section.y + section.height)
    }

    private func place(_ point: MobilePoint, in section: DioramaSection) -> SIMD3<Float> {
        [Float(point.x) - Float(section.x), Float(section.y) - Float(point.y), Self.depth]
    }
}
