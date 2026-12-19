import Foundation
import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd

@MainActor
final class DioramaWarpRig {
    let root = Entity()
    private let gates = [Entity(), Entity()]
    private let iris: ModelEntity
    private let indicator: ModelEntity
    private let halfWidth: Float

    init(_ site: MobileDioramaWarpGadget, bounds: MobileRect, in section: DioramaSection) {
        halfWidth = min(7.4, max(3.5, Float(bounds.width) * 0.40 + 2.9))
        let paint = DioramaWarpFinish.material(for: site.pair)
        iris = DioramaCraft.form(DioramaWarpFinish.ring, paint)
        indicator = DioramaCraft.oval([0.88, 0.88, 0.64], paint)
        root.name = "warp-\(site.role.rawValue)-\(site.id)"
        root.position = [Float(site.anchor.x) - Float(section.x), Float(section.y) - Float(site.anchor.y), -2.85]
        root.addChild(DioramaCraft.box([2 * halfWidth + 1.45, 0.94, 5.4], DioramaCraft.wood, radius: 0.34,
                                      at: [0, 0.28, 0.08]))
        root.addChild(DioramaCraft.oval([2 * halfWidth - 0.6, 0.38, 4.78], DioramaCraft.iron, at: [0, 0.78, 0.10]))
        let markCount = 1 + Int((site.pair.magnitude / 6) % 4)
        for index in 0..<markCount {
            let x = 0.66 * (Float(index) - Float(markCount - 1) * 0.5)
            root.addChild(DioramaCraft.box([0.28, 0.33, 0.26], paint, radius: 0.08, at: [x, 0.67, 2.77]))
        }
        if site.role == .portal || site.role == .tribes {
            let crown = site.role == .portal ? self.halfWidth * 0.88 : self.halfWidth * 0.62
            let arch = (0...16).map { index -> SIMD3<Float> in
                let angle = Float(index) * .pi / 16
                return [cos(angle) * self.halfWidth, 4.0 + crown * sin(angle), -0.60]
            }
            let path = [[halfWidth, 0.68, -0.60]] + arch + [[-halfWidth, 0.68, -0.60]]
            var tube = DioramaCraftMesh()
            tube.tube(path, radii: Array(repeating: 0.58, count: path.count), sides: 9)
            if let shell = tube.resource() { root.addChild(DioramaCraft.form(shell, DioramaCraft.brass)) }
            var inlay = DioramaCraftMesh()
            inlay.tube(path.map { $0 + [0, 0, 0.46] }, radii: Array(repeating: 0.16, count: path.count), sides: 6)
            if let trim = inlay.resource() { root.addChild(DioramaCraft.form(trim, paint)) }
        }
        for (index, gate) in gates.enumerated() {
            let side: Float = index == 0 ? -1 : 1
            gate.position = [side * halfWidth * 0.74, 0.77, -0.13]
            switch site.role {
            case .sender:
                let fin = DioramaCraft.box([1.22, 5.52, 2.04], DioramaCraft.brass, radius: 0.38, at: [0, 2.75, 0])
                fin.orientation = .init(angle: side * 0.21, axis: [0, 0, 1])
                gate.addChild(fin)
                gate.addChild(DioramaCraft.oval([0.74, 3.43, 0.46], paint, at: [-side * 0.31, 2.78, 1.01]))
            case .receiver:
                let palm = DioramaCraft.oval([1.65, 3.66, 2.23], DioramaCraft.brass, at: [-side * 0.10, 1.62, 0.22])
                palm.orientation = .init(angle: -side * 0.40, axis: [0, 0, 1])
                gate.addChild(palm)
                gate.addChild(DioramaCraft.oval([0.67, 2.04, 1.03], paint, at: [-side * 0.42, 1.96, 1.0]))
            case .portal, .tribes:
                gate.addChild(DioramaCraft.box([0.94, 2.44, 1.3], DioramaCraft.iron, radius: 0.38, at: [0, 1.05, 0.51]))
                gate.addChild(DioramaCraft.oval([0.54, 0.86, 0.48], paint, at: [0, 1.54, 1.17]))
            }
            root.addChild(gate)
        }
        iris.name = "warp-iris"
        iris.components.set(DynamicLightShadowComponent(castsShadow: false))
        iris.position = [0, 1.03, 0.24]
        iris.orientation = .init(angle: .pi / 2, axis: [1, 0, 0])
        root.addChild(iris)
        indicator.position = [0, site.role == .sender ? 5.77 : 1.31, 2.10]
        root.addChild(indicator)
    }

    func draw(_ site: MobileDioramaWarpGadget, fraction: Float, reducedMotion: Bool) {
        let progress = min(1, max(0, (Float(site.frame) + fraction) / Float(max(1, site.frames))))
        let aperture: Float
        switch site.state {
        case .idle: aperture = 0.47
        case .waiting: aperture = 0.12
        case .sending: aperture = reducedMotion ? 0.33 : 0.47 + 0.23 * sin(.pi * progress) - 0.36 * DioramaWarpMotion.ease(progress)
        case .receiving: aperture = reducedMotion ? 0.78 : 0.12 + 0.86 * DioramaWarpMotion.ease(progress * 2.1)
        case .settling: aperture = reducedMotion ? 0.47 : 0.47 + 0.26 * (1 - DioramaWarpMotion.ease(progress))
        }
        for (index, gate) in gates.enumerated() {
            let side: Float = index == 0 ? -1 : 1
            gate.position.x = side * (halfWidth * 0.68 + aperture * 0.45)
            gate.orientation = .init(angle: -side * (0.10 + aperture * 0.35), axis: [0, 0, 1])
        }
        iris.scale = [halfWidth * (0.51 + 0.35 * aperture), 2.1, 1]
        iris.components.set(OpacityComponent(opacity: site.state == .idle ? 0.48 : 0.88))
        indicator.isEnabled = site.state != .idle
    }
}

@MainActor
private enum DioramaWarpFinish {
    static let ring: MeshResource = {
        let circle = (0...28).map { index -> SIMD3<Float> in
            let angle = Float(index) * .pi / 14
            return [cos(angle), sin(angle), 0]
        }
        var mesh = DioramaCraftMesh()
        mesh.tube(circle, radii: Array(repeating: 0.077, count: circle.count), sides: 6)
        return mesh.resource() ?? DioramaCraft.sphere
    }()

    private static let paint: [PhysicallyBasedMaterial] = {
        let colours: [SIMD3<Float>] = [[0.24, 0.76, 0.72], [0.93, 0.55, 0.26], [0.67, 0.52, 0.86],
                                       [0.49, 0.74, 0.43], [0.91, 0.46, 0.52], [0.57, 0.70, 0.89]]
        return colours.map { colour in
            DioramaCraft.finish(.init(red: CGFloat(colour.x), green: CGFloat(colour.y), blue: CGFloat(colour.z), alpha: 1),
                                roughness: 0.49)
        }
    }()

    static func material(for pair: Int) -> PhysicallyBasedMaterial { paint[Int(pair.magnitude % UInt(paint.count))] }
}

@MainActor
final class DioramaWarpEffects {
    let root = Entity()
    private var nodes: [LemmingWarpCue: Pulse] = [:]

    func reset() {
        nodes.removeAll()
        root.children.removeAll()
    }

    func update(_ cues: [LemmingWarpCue], sites: [MobileDioramaWarpGadget], in section: DioramaSection, tick: Int) {
        let pairs = sites.reduce(into: [Int: Int]()) { $0[$1.id] = $1.pair }
        var active: Set<LemmingWarpCue> = []
        for cue in cues.reversed() {
            let local = MobilePoint(x: Double(cue.x), y: Double(cue.y))
            guard cue.tick <= tick, tick - cue.tick < cue.phase.visibleTicks,
                  section.bounds.contains(local), active.insert(cue).inserted else { continue }
            if nodes[cue] == nil {
                let pulse = Pulse(cue, pair: pairs[cue.gadgetID] ?? cue.gadgetID, section: section)
                nodes[cue] = pulse
                root.addChild(pulse.anchor)
            }
            if active.count == 20 { break }
        }
        for cue in nodes.keys.filter({ !active.contains($0) }) {
            nodes.removeValue(forKey: cue)?.anchor.removeFromParent()
        }
    }

    func draw(frame: Float, reducedMotion: Bool) {
        for node in nodes.values { node.draw(frame: frame, reducedMotion: reducedMotion) }
    }

    @MainActor
    private final class Pulse {
        let anchor = Entity()
        private let ring: ModelEntity
        private let motes: [ModelEntity]
        private let cue: LemmingWarpCue

        init(_ cue: LemmingWarpCue, pair: Int, section: DioramaSection) {
            self.cue = cue
            anchor.name = "warp-\(cue.phase.rawValue)-\(cue.lemmingID)-\(cue.gadgetID)-\(cue.tick)"
            anchor.position = [Float(cue.x) - Float(section.x), Float(section.y) - Float(cue.y), 1.2]
            let paint = DioramaWarpFinish.material(for: pair)
            ring = DioramaCraft.form(DioramaWarpFinish.ring, paint, at: [0, 1.2, 0])
            ring.components.set(DynamicLightShadowComponent(castsShadow: false))
            motes = (0..<5).map { _ in DioramaCraft.oval([0.45, 0.68, 0.48], paint) }
            anchor.addChild(ring)
            for mote in motes {
                mote.components.set(DynamicLightShadowComponent(castsShadow: false))
                anchor.addChild(mote)
            }
        }

        func draw(frame: Float, reducedMotion: Bool) {
            let age = frame - Float(cue.tick)
            let length = Float(cue.phase.visibleTicks)
            anchor.isEnabled = age >= 0 && age < length
            guard anchor.isEnabled else { return }
            let progress = age / length
            let eased = DioramaWarpMotion.ease(progress)
            let radius: Float = reducedMotion ? 1.75 : cue.phase == .capture ? 3.05 - 1.82 * eased : 1.18 + 2.52 * eased
            ring.scale = [radius, radius * 0.64, 1.05]
            ring.position.y = reducedMotion ? 1.16 : 1.04 + 1.22 * sin(.pi * progress)
            anchor.components.set(OpacityComponent(opacity: reducedMotion ? 0.68 : 0.80 * (1 - progress * progress)))
            for (index, mote) in motes.enumerated() {
                mote.isEnabled = !reducedMotion
                guard !reducedMotion else { continue }
                let angle = Float(index) * .pi * 0.4 + progress * 0.86
                mote.position = [cos(angle) * radius, ring.position.y + sin(angle) * radius * 0.61, 0.48 * eased]
            }
        }
    }
}

private extension LemmingWarpCue.Phase {
    var visibleTicks: Int { self == .transfer ? 5 : 4 }
}
