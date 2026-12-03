import LemmingsDiorama
import NxlvKit
import RealityKit
import simd

extension LemmingHazardContact {
    var impact: DioramaHazardMotion.Impact {
        switch kind {
        case .waterEntry: .waterEntry
        case .waterExit: .waterExit
        case .waterDistress: .waterDistress
        case .fire: .fire
        }
    }
}

@MainActor
final class DioramaHazardImpacts {
    let root = Entity()
    private var nodes: [LemmingHazardContact: Impact] = [:]

    func reset() {
        nodes.removeAll()
        root.children.removeAll()
    }

    func update(_ contacts: [LemmingHazardContact], in section: DioramaSection, tick: Int, rate: Float) {
        var active: Set<LemmingHazardContact> = []
        for contact in contacts.reversed() {
            let age = (Float(tick) - Float(contact.tick)) / rate
            guard age >= 0, age < contact.impact.duration,
                  (section.x..<(section.x + section.width)).contains(contact.x),
                  (section.y..<(section.y + section.height)).contains(contact.kind == .fire ? contact.y : contact.surfaceY),
                  active.insert(contact).inserted else { continue }
            if nodes[contact] == nil {
                let node = Impact(contact, in: section)
                nodes[contact] = node
                root.addChild(node.anchor)
            }
            if active.count == 24 { break }
        }
        for contact in nodes.keys.filter({ !active.contains($0) }) {
            nodes.removeValue(forKey: contact)?.anchor.removeFromParent()
        }
    }

    func draw(frame: Float, rate: Float, reducedMotion: Bool) {
        for node in nodes.values { node.draw(frame: frame, rate: rate, reducedMotion: reducedMotion) }
    }

    @MainActor
    private final class Impact {
        let anchor = Entity()
        private let effect = Entity()
        private let rim: Entity
        private let particles: [Entity]
        private let contact: LemmingHazardContact
        private let phase: Float

        private static let foam = DioramaCraft.finish(.init(red: 0.72, green: 0.94, blue: 0.91, alpha: 1), roughness: 0.46)
        private static let blue = DioramaCraft.finish(.init(red: 0.25, green: 0.66, blue: 0.74, alpha: 1), roughness: 0.40)
        private static let warm = DioramaCraft.finish(.init(red: 1.0, green: 0.73, blue: 0.32, alpha: 1), roughness: 0.49)
        private static let amber = DioramaCraft.finish(.init(red: 0.83, green: 0.33, blue: 0.18, alpha: 1), roughness: 0.58)

        init(_ contact: LemmingHazardContact, in section: DioramaSection) {
            self.contact = contact
            phase = Float(contact.lemmingID % 11) * 0.47 + Float(contact.tick % 7) * 0.21
            let fire = contact.kind == .fire
            anchor.name = "hazard-\(contact.kind.rawValue)-\(contact.lemmingID)-\(contact.tick)"
            anchor.position = [Float(contact.x) - Float(section.x), Float(section.y) - Float(contact.y), -0.15]
            effect.position.y = fire ? 0 : Float(contact.y) - Float(contact.surfaceY) + 0.18
            anchor.addChild(effect)
            rim = Self.withoutCastingShadow(DioramaCraft.form(Self.ring, fire ? Self.amber : Self.foam))
            effect.addChild(rim)
            let count = contact.kind == .waterDistress ? 4 : 7
            particles = (0..<count).map { index in
                let bright = index.isMultiple(of: 3)
                let material = fire ? (bright ? Self.warm : Self.amber) : (bright ? Self.foam : Self.blue)
                let mesh = DioramaCraft.oval([0.74, 1.22, 0.71], material)
                return Self.withoutCastingShadow(mesh)
            }
            for particle in particles { effect.addChild(particle) }
        }

        func draw(frame: Float, rate: Float, reducedMotion: Bool) {
            let age = (frame - Float(contact.tick)) / rate
            guard let pose = DioramaHazardMotion.burst(contact.impact, age: age, fallDistance: contact.fallDistance,
                                                       reducedMotion: reducedMotion) else {
                anchor.isEnabled = false
                return
            }
            anchor.isEnabled = true
            let facing: Float = contact.facing < 0 ? -1 : 1
            effect.position.x = facing * pose.drift
            effect.components.set(OpacityComponent(opacity: pose.opacity))
            rim.scale = [pose.radius, 0.78, pose.radius * 0.72]
            for (index, droplet) in particles.enumerated() {
                droplet.isEnabled = !reducedMotion
                guard !reducedMotion else { continue }
                let angle = phase + Float(index) * 2 * .pi / Float(particles.count)
                let radius = pose.radius * (index.isMultiple(of: 2) ? 0.79 : 0.52)
                droplet.position = [cos(angle) * radius, pose.height * (0.61 + 0.11 * Float(index % 4)),
                                    sin(angle) * radius * 0.78]
                droplet.orientation = .init(angle: -0.49 * cos(angle), axis: [0, 0, 1])
                droplet.scale.y = 0.68 + pose.opacity * 0.64
            }
        }

        private static func withoutCastingShadow(_ entity: Entity) -> Entity {
            entity.components.set(DynamicLightShadowComponent(castsShadow: false))
            return entity
        }

        private static let ring: MeshResource = {
            let path = (0...22).map { index -> SIMD3<Float> in
                let angle = Float(index) * .pi / 11
                return [cos(angle), 0, sin(angle)]
            }
            var mesh = DioramaCraftMesh()
            mesh.tube(path, radii: Array(repeating: 0.073, count: path.count), sides: 6)
            return mesh.resource() ?? DioramaCraft.sphere
        }()
    }
}
