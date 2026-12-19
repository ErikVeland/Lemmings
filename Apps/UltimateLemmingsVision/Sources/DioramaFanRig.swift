import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaFanRig {
    let root = Entity()
    private var fan: MobileDioramaFan?
    private var section: DioramaSection?
    private var drafts: [ModelEntity] = []
    private var instrument: Instrument?

    private static let depth: Float = DioramaScene.toolPlaneDepth + 0.34
    private static let wind = UnlitMaterial(color: UIColor(red: 0.73, green: 0.87, blue: 0.83, alpha: 1))
    private static let streakMesh = mesh(contact: false)
    private static let contactMesh = mesh(contact: true)

    init() { root.name = "tribes-fan" }

    func update(_ fan: MobileDioramaFan?, hover: MobilePoint?, in section: DioramaSection) {
        self.fan = fan
        self.section = section
        if let anchor = fan?.anchor ?? hover, section.contains(anchor) {
            let instrument = self.instrument ?? Instrument()
            if self.instrument == nil {
                root.addChild(instrument.mount)
                self.instrument = instrument
            }
            let position = local(anchor, in: section)
            instrument.mount.position = [position.x, position.y, Self.depth]
            instrument.mount.isEnabled = true
        } else { instrument?.mount.isEnabled = false }
    }

    func draw(fraction: Float, reducedMotion: Bool) {
        let pressure = fan?.pressure ?? 0
        let clock = fan?.poweredTicks ?? 0
        if let instrument, instrument.mount.isEnabled {
            let pose = DioramaFanMotion.rotor(poweredTicks: clock, pressure: pressure, held: fan != nil,
                                             fraction: fraction, reducedMotion: reducedMotion)
            instrument.rotor.orientation = .init(angle: pose.angle, axis: [0, 0, 1])
            instrument.housing.scale = [1 + pose.compression * 0.24, 1 + pose.compression * 0.24, 1 - pose.compression]
        }

        var index = 0
        if let fan, let section {
            let source = local(fan.anchor, in: section)
            for draft in fan.drafts {
                let strokes = DioramaFanMotion.draft(from: source, to: local(draft.visualPoint, in: section),
                    force: [Float(draft.force.x), -Float(draft.force.y)], poweredTicks: clock, pressure: pressure,
                    fraction: fraction, width: Float(section.width), height: Float(section.height), depth: Self.depth,
                    reducedMotion: reducedMotion)
                for stroke in strokes {
                    if draw(stroke, at: index) { index += 1 }
                }
            }
        }
        for entity in drafts.dropFirst(index) where entity.isEnabled { entity.isEnabled = false }
    }

    private func draw(_ stroke: DioramaFanMotion.Streak, at index: Int) -> Bool {
        let span = stroke.tip - stroke.tail
        let length = simd_length(span)
        guard length > 0.16, stroke.thickness > 0.04 else { return false }
        let mesh = stroke.contact ? Self.contactMesh : Self.streakMesh
        let name = stroke.contact ? "fan-contact" : "fan-streak"
        let entity: ModelEntity
        if index < drafts.count {
            entity = drafts[index]
            if entity.name != name { entity.model?.mesh = mesh }
        } else {
            entity = DioramaCraft.form(mesh, Self.wind)
            entity.components.set(DynamicLightShadowComponent(castsShadow: false))
            root.addChild(entity)
            drafts.append(entity)
        }
        entity.name = name
        entity.isEnabled = true
        entity.position = stroke.tail
        entity.orientation = .init(from: [1, 0, 0], to: span / length)
        entity.scale = [length, stroke.thickness, stroke.thickness]
        return true
    }

    private func local(_ point: MobilePoint, in section: DioramaSection) -> SIMD2<Float> {
        [Float(point.x) - Float(section.x), Float(section.y) - Float(point.y)]
    }

    private static func mesh(contact: Bool) -> MeshResource {
        var mesh = DioramaCraftMesh()
        mesh.tube([[0, 0, 0], [0.30, 0.40, 0], [0.69, 0.31, 0], [1, 0, 0]],
                  radii: [0.055, 0.24, 0.18, 0.045], sides: 6)
        if contact {
            for side: Float in [-1, 1] {
                mesh.tube([[0.57, side * 0.63, 0], [0.75, side * 0.27, 0], [1, 0, 0]],
                          radii: [0.095, 0.17, 0.075], sides: 6)
            }
        }
        return mesh.resource() ?? .generateBox(size: [1, 0.12, 0.12])
    }

    @MainActor
    private final class Instrument {
        let mount = Entity()
        let housing = Entity()
        let rotor = Entity()

        init() {
            mount.name = "fan-pointer"
            rotor.name = "fan-rotor"
            housing.name = "fan-housing"
            housing.addChild(DioramaCraft.oval([4.72, 4.72, 0.37], DioramaCraft.wood, at: [0, 0, -0.38]))
            var ring = DioramaCraftMesh()
            let path = (0...34).map { index -> SIMD3<Float> in
                let angle = Float(index) * 2 * .pi / 34
                return [cos(angle) * 2.30, sin(angle) * 2.30, 0.11]
            }
            ring.tube(path, radii: Array(repeating: 0.24, count: path.count), sides: 7)
            if let mesh = ring.resource() { housing.addChild(DioramaCraft.form(mesh, DioramaCraft.brass)) }
            let paint = DioramaCraft.finish(UIColor(red: 0.30, green: 0.54, blue: 0.44, alpha: 1), roughness: 0.67)
            for index in 0..<3 {
                let spoke = Entity()
                spoke.orientation = .init(angle: Float(index) * 2 * .pi / 3, axis: [0, 0, 1])
                let blade = DioramaCraft.oval([1.75, 0.80, 0.28], paint, at: [1.02, 0.30, 0.18])
                blade.orientation = .init(angle: 0.39, axis: [0, 0, 1]) * .init(angle: 0.33, axis: [1, 0, 0])
                spoke.addChild(blade)
                rotor.addChild(spoke)
            }
            rotor.addChild(DioramaCraft.oval([0.79, 0.79, 0.56], DioramaCraft.brass, at: [0, 0, 0.30]))
            housing.addChild(rotor)
            mount.addChild(housing)
        }
    }
}
