import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

extension MobileDioramaSkill {
    var heldEquipment: Equipment? {
        if case let .equipment(item) = self { return item }
        return nil
    }

    var bowFacesLeft: Bool? {
        switch self {
        case let .bow(.aim(heading)), let .bow(.release(heading, _)): cos(heading) < 0
        default: nil
        }
    }

    var movingThrow: Bool {
        if case let .thrown(_, frame, true, _) = self { return frame <= 26 }
        return false
    }

    func blends(from prior: Self) -> Bool {
        switch (prior, self) {
        case let (.thrown(old, _, _, held), .thrown(new, _, _, stillHeld)): old == new && held == stillHeld
        case (.bow(.draw), .bow(.draw)), (.bow(.draw), .bow(.aim)), (.bow(.aim), .bow(.aim)),
             (.bow(.release), .bow(.release)): prior.bowFacesLeft == bowFacesLeft || prior.bowFacesLeft == nil
        case (.rope(.windUp), .rope(.windUp)), (.rope(.windUp), .rope(.ready)), (.rope(.cast), .rope(.cast)): true
        case let (.equipment(old), .equipment(new)):
            old.kind == new.kind && new.output != .shot(age: 0)
        default: false
        }
    }

    func pose(reducedMotion: Bool) -> DioramaSkillPose {
        switch self {
        case let .thrown(kind, frame, running, held):
            .thrower(frame: frame, running: running, spear: kind == .spear, held: held, reducedMotion: reducedMotion)
        case let .bow(.draw(frame)):
            .bow(draw: Float(frame) / 15, elevation: 0.12, releaseFrame: nil, reducedMotion: reducedMotion)
        case let .bow(.aim(heading)):
            .bow(draw: 1, elevation: atan2(sin(heading), abs(cos(heading))), releaseFrame: nil, reducedMotion: reducedMotion)
        case let .bow(.release(heading, frame)):
            .bow(draw: 1, elevation: atan2(sin(heading), abs(cos(heading))), releaseFrame: frame, reducedMotion: reducedMotion)
        case let .rope(.windUp(frame)):
            .rope(windUp: Float(frame) / 19, castFrame: nil, reducedMotion: reducedMotion)
        case .rope(.ready):
            .rope(windUp: 1, castFrame: nil, reducedMotion: reducedMotion)
        case let .rope(.cast(frame)):
            .rope(windUp: 1, castFrame: frame, reducedMotion: reducedMotion)
        case let .equipment(item):
            item.pose(reducedMotion: reducedMotion)
        }
    }
}

extension MobileDioramaSkill.Equipment {
    var laser: MobileDioramaLaser? {
        if case let .laser(shot) = output { return shot }
        return nil
    }

    fileprivate func pose(reducedMotion: Bool) -> DioramaSkillPose {
        if kind == .neoLaser {
            return .neoLaser(frame: frame, active: laser != nil, blocked: laser?.outcome == .blocked,
                             reducedMotion: reducedMotion)
        }
        let tool: DioramaSkillPose.Tool = switch kind {
        case .bazooka: .bazooka
        case .mortar: .mortar
        case .laser, .neoLaser: .laser
        case .flame: .flame
        case .filler: .filler
        case .sand: .sand
        case .glue: .glue
        }
        let streaming: Bool = if case .stream = output { true } else { false }
        let shotAge: Int? = if case let .shot(age) = output { age } else { nil }
        return .tool(tool, frame: frame, streaming: streaming, shotAge: shotAge, reducedMotion: reducedMotion)
    }
}

@MainActor
final class DioramaSkillRig {
    private enum Item: String { case stone, spear, bow, arrow, hook }

    private let near: Entity
    private let far: Entity
    private let puppet: Entity
    private let equipment: DioramaEquipmentRig
    private var props: [Item: Entity] = [:]
    private var bowString: [ModelEntity] = []
    private var visible: Set<Item> = []

    init(near: Entity, far: Entity, puppet: Entity) {
        self.near = near
        self.far = far
        self.puppet = puppet
        equipment = DioramaEquipmentRig(puppet: puppet, grip: near)
    }

    func draw(_ skill: MobileDioramaSkill?, pose: DioramaSkillPose?, outlet: SIMD3<Float>?,
              laser: (grip: SIMD3<Float>, outlet: SIMD3<Float>)?, reducedMotion: Bool) {
        equipment.draw(skill?.heldEquipment, pose: pose, outlet: outlet, laser: laser, reducedMotion: reducedMotion)
        let items: Set<Item> = switch skill {
        case .thrown(.stone, _, _, true): [.stone]
        case .thrown(.spear, _, _, true): [.spear]
        case .bow(.aim): [.bow, .arrow]
        case let .bow(.draw(frame)): frame >= 9 ? [.bow, .arrow] : [.bow]
        case .bow(.release): [.bow]
        case .rope(.windUp), .rope(.ready): [.hook]
        default: []
        }
        for item in visible.subtracting(items) { props[item]?.isEnabled = false }
        for item in items.subtracting(visible) { prop(item).isEnabled = true }
        visible = items
        guard let pose else { return }
        let tilt = simd_quatf(angle: pose.toolPitch, axis: [0, 0, 1])
        for item in visible where item != .arrow { props[item]?.setOrientation(tilt, relativeTo: puppet) }
        if let bow = props[.bow], visible.contains(.bow) {
            let nocked = visible.contains(.arrow)
            let nock = nocked ? far.position(relativeTo: bow) : [-0.72 - 0.43 * pose.bowTension, 0, 0]
            for (index, string) in bowString.enumerated() {
                let anchor = SIMD3<Float>(-0.72, index == 0 ? 2.30 : -2.30, 0)
                let span = nock - anchor
                string.position = anchor + span * 0.5
                string.scale.y = simd_length(span)
                string.orientation = .init(from: [0, 1, 0], to: simd_normalize(span))
            }
            if nocked {
                let aim = near.position(relativeTo: puppet) - far.position(relativeTo: puppet)
                if simd_length_squared(aim) > 0.001 {
                    props[.arrow]?.setOrientation(.init(from: [1, 0, 0], to: simd_normalize(aim)), relativeTo: puppet)
                }
            }
        }
    }

    private func prop(_ item: Item) -> Entity {
        if let prop = props[item] { return prop }
        let prop: Entity = switch item {
        case .stone: DioramaObjectModels.heldProjectile(.stone)
        case .spear: DioramaObjectModels.heldProjectile(.spear)
        case .arrow: DioramaObjectModels.heldProjectile(.arrow)
        case .hook: DioramaObjectModels.ropeHook()
        case .bow: makeBow()
        }
        prop.name = "held-\(item.rawValue)"
        let grip = item == .arrow ? far : near
        grip.addChild(prop)
        props[item] = prop
        return prop
    }

    private func makeBow() -> Entity {
        let bow = Entity()
        var limb = DioramaCraftMesh()
        limb.tube([[-0.72, -2.30, 0], [-0.08, -1.63, 0], [0.22, -0.81, 0], [0.18, 0, 0],
                   [0.22, 0.81, 0], [-0.08, 1.63, 0], [-0.72, 2.30, 0]],
                  radii: [0.10, 0.17, 0.24, 0.25, 0.24, 0.17, 0.10])
        if let mesh = limb.resource() { bow.addChild(DioramaCraft.form(mesh, DioramaCraft.woodLight)) }
        bow.addChild(DioramaCraft.oval([0.68, 0.91, 0.60], DioramaCraft.brass, at: [0.15, 0, 0]))
        bowString = (0..<2).map { _ in DioramaCraft.box([0.13, 1, 0.13], DioramaCraft.rootTip, radius: 0.04) }
        for string in bowString { bow.addChild(string) }
        return bow
    }
}
