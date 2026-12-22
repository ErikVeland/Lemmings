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
    struct Flail: Hashable {
        let lemmingID: Int
        let tick: Int
        let x: Int
        let y: Int
        let surfaceY: Int
        let facing: Int
    }

    private struct Contact: Hashable {
        let kind: LemmingHazardContact.Kind
        let lemmingID: Int
        let tick: Int
        let x: Int
        let y: Int
        let surfaceY: Int
        let facing: Int
        let fallDistance: Int
        var impact: DioramaHazardMotion.Impact {
            switch kind {
            case .waterEntry: .waterEntry
            case .waterExit: .waterExit
            case .waterDistress: .waterDistress
            case .fire: .fire
            }
        }
        init(_ c: LemmingHazardContact) {
            kind=c.kind; lemmingID=c.lemmingID; tick=c.tick; x=c.x; y=c.y
            surfaceY=c.surfaceY; facing=c.facing; fallDistance=c.fallDistance
        }
        init(_ c: Flail) {
            kind = .waterDistress; lemmingID=c.lemmingID; tick=c.tick; x=c.x; y=c.y
            surfaceY=c.surfaceY; facing=c.facing; fallDistance=0
        }
    }
    private var nodes: [Contact: Impact] = [:]
    private var flails: Set<Flail> = []
    private var lastTick: Int?
    static let flailRippleLifetime: Float = 0.9
    var flailRipples: [Flail] {
        flails.sorted { ($0.tick, $0.lemmingID) > ($1.tick, $1.lemmingID) }
    }

    func reset() {
        nodes.removeAll()
        flails.removeAll()
        lastTick = nil
        root.children.removeAll()
    }

    func update(_ contacts: [LemmingHazardContact], flailing: [Flail] = [],
                in section: DioramaSection, tick: Int, rate: Float) {
        // Native drowning frames drive visual droplets between engine water events.
        // Never produce sound, gameplay contacts or additional losses from these.
        if let lastTick, !(0...1).contains(tick - lastTick) { flails.removeAll() }
        lastTick = tick
        flails.formUnion(flailing)
        flails = Set(flails.filter {
            $0.tick <= tick && Float(tick - $0.tick) / max(1, rate) < Self.flailRippleLifetime
        })
        var active: Set<Contact> = []
        let all = contacts.map(Contact.init) + flails.map(Contact.init)
        for contact in all.sorted(by: { ($0.tick,$0.lemmingID) > ($1.tick,$1.lemmingID) }) {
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
        private let foamPatches: [Entity]
        private let contact: Contact
        private let phase: Float

        private static let foam = DioramaCraft.finish(.init(red: 0.72, green: 0.94, blue: 0.91, alpha: 1), roughness: 0.46)
        private static let blue = DioramaCraft.finish(.init(red: 0.25, green: 0.66, blue: 0.74, alpha: 1), roughness: 0.40)
        private static let warm = DioramaCraft.finish(.init(red: 1.0, green: 0.73, blue: 0.32, alpha: 1), roughness: 0.49)
        private static let amber = DioramaCraft.finish(.init(red: 0.83, green: 0.33, blue: 0.18, alpha: 1), roughness: 0.58)

        init(_ contact: Contact, in section: DioramaSection) {
            self.contact = contact
            phase = Float(contact.lemmingID % 11) * 0.47 + Float(contact.tick % 7) * 0.21
            let fire = contact.kind == .fire
            anchor.name = "hazard-\(contact.kind.rawValue)-\(contact.lemmingID)-\(contact.tick)"
            anchor.position = [Float(contact.x) - Float(section.x), Float(section.y) - Float(contact.y), -0.15]
            effect.position.y = fire ? 0 : Float(contact.y) - Float(contact.surfaceY) + 0.18
            anchor.addChild(effect)
            rim = Self.withoutCastingShadow(DioramaCraft.form(Self.ring, fire ? Self.amber : Self.foam))
            effect.addChild(rim)
            let count = fire ? 9 : contact.kind == .waterDistress ? 16 : 12
            particles = (0..<count).map { index in
                let bright = index.isMultiple(of: 3)
                let material = fire ? (bright ? Self.warm : Self.amber) : (bright ? Self.foam : Self.blue)
                let mesh = DioramaCraft.form(DioramaCraft.sphere, material)
                return Self.withoutCastingShadow(mesh)
            }
            for particle in particles { effect.addChild(particle) }
            foamPatches = fire ? [] : (0..<7).map { _ in
                Self.withoutCastingShadow(DioramaCraft.form(DioramaCraft.sphere, Self.foam))
            }
            for patch in foamPatches { effect.addChild(patch) }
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
                if contact.kind == .fire {
                    let radius = pose.radius * (index.isMultiple(of: 2) ? 0.92 : 0.58)
                    droplet.position = [cos(angle) * radius, pose.height * (0.61 + 0.11 * Float(index % 4)),
                                        sin(angle) * radius * 0.78]
                    droplet.orientation = .init(angle: -0.49 * cos(angle), axis: [0, 0, 1])
                    droplet.scale = [0.74, 1.22 * (0.68 + pose.opacity * 0.64), 0.71]
                    continue
                }
                // Different launch velocities produce a crown of real ballistic
                // arcs. Droplets flatten on re-entry; they do not float above the pool.
                let flight = max(0.16, contact.impact.duration * (0.57 + 0.085 * Float(index % 4)))
                let travel = (age - 0.012 * Float(index % 3)) / flight
                droplet.isEnabled = travel >= 0 && travel < 1
                guard droplet.isEnabled else { continue }
                let distress = contact.kind == .waterDistress
                let apex = (distress ? Float(2.52) : 1.86) + Float(index % 5) * 0.37
                let radius = 0.47 + travel * (2.25 + Float(index % 4) * 0.49)
                let rise = 4 * apex * travel * (1 - travel)
                droplet.position = [cos(angle) * radius + facing * travel * 0.56, rise,
                                    sin(angle) * radius * 0.79]
                let tangent = SIMD3<Float>(cos(angle) * 3.2, 4 * apex * (1 - 2 * travel), sin(angle) * 2.5)
                droplet.orientation = .init(from: [0, 1, 0], to: simd_normalize(tangent))
                let width = 0.21 + Float(index % 4) * 0.065
                droplet.scale = [width, width * (1.5 + 1.25 * abs(1 - 2 * travel)), width]
            }
            let foamAge = min(1, age / max(0.01, contact.impact.duration))
            for (index, patch) in foamPatches.enumerated() {
                let angle = phase + Float(index) * 2 * .pi / Float(foamPatches.count)
                let radius = 0.82 + foamAge * (2.6 + Float(index % 3) * 0.37)
                patch.position = [cos(angle) * radius, 0.04, sin(angle) * radius * 0.74]
                let width = (0.31 + 0.10 * Float(index % 3)) * (1 + 0.7 * foamAge)
                patch.scale = [width * 1.54, 0.10, width]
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
