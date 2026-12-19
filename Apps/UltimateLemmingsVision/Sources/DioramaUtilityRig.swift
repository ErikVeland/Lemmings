import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd

@MainActor
final class DioramaUtilityRig {
    let root = Entity()
    private let part = Entity()
    private let marks = Entity()
    private let section: DioramaSection
    private let footprint: DioramaUtilityMotion.Footprint
    private let fieldTop: Float
    private let fieldHeight: Float
    private let effect: NeoLemmixZoneEffect
    private let width: Float
    private var contacts: [NeoLemmixUtilityCue] = []
    private var cues: [NeoLemmixUtilityCue: Entity] = [:]
    private var flow: [Flow] = []

    private struct Flow {
        let entity: Entity
        let row: Float
    }

    private static let teal = DioramaCraft.finish(.init(red: 0.21, green: 0.60, blue: 0.55, alpha: 1), roughness: 0.78)
    private static let linen = DioramaCraft.finish(.init(red: 0.91, green: 0.87, blue: 0.70, alpha: 1), roughness: 0.90)
    private static let coral = DioramaCraft.finish(.init(red: 0.68, green: 0.25, blue: 0.22, alpha: 1), roughness: 0.79)
    private static let blue = DioramaCraft.finish(.init(red: 0.54, green: 0.78, blue: 0.84, alpha: 1), roughness: 0.88)
    private static let plum = DioramaCraft.finish(.init(red: 0.37, green: 0.31, blue: 0.57, alpha: 1), roughness: 0.81)
    private static let draftSpacing: Float = 11
    private static let duration = Float(NeoLemmixUtilityCue.lifetime)

    init?(_ gadget: MobileDioramaUtility, bounds: MobileRect, in section: DioramaSection) {
        let origin = SIMD2<Float>(Float(bounds.x) - Float(section.x), Float(bounds.y) - Float(section.y))
        let size = SIMD2<Float>(Float(bounds.width), Float(bounds.height))
        let viewport = SIMD2<Float>(Float(section.width), Float(section.height))
        guard let footprint = DioramaUtilityMotion.clip(origin: origin, size: size, viewport: viewport) else { return nil }
        self.section = section
        self.footprint = footprint
        fieldTop = origin.y
        fieldHeight = size.y
        effect = gadget.effect
        width = min(13, footprint.size.x < size.x ? footprint.size.x : max(3.8, size.x))
        root.name = "utility-\(effect.rawValue)-\(gadget.id)"
        root.position = [footprint.centre.x, -footprint.maximum.y, -3.85]
        part.name = "utility-moving-part"
        marks.name = "utility-contacts"
        root.addChild(part)
        root.addChild(marks)
        install()
    }

    private func install() {
        switch effect {
        case .forceLeft, .forceRight, .splitter:
            let panel = DioramaCraft.box([width, 2.13, 0.91], DioramaCraft.wood, radius: 0.22, at: [0, 2.27, 0])
            root.addChild(panel)
            root.addChild(DioramaCraft.box([width * 0.73, 0.52, 2.80], DioramaCraft.iron, radius: 0.20))
            root.addChild(DioramaCraft.box([min(0.65, width * 0.25), 2.6, 0.68], DioramaCraft.brass,
                                          radius: 0.13, at: [0, 1.15, 0]))
            part.name = "utility-arrow"
            part.addChild(Self.arrow(span: min(5.7, width * 0.84), material: effect == .splitter ? Self.teal : Self.linen))
        case .pickupSkill:
            root.addChild(DioramaCraft.box([width, 0.83, 3.17], DioramaCraft.wood, radius: 0.22))
            root.addChild(DioramaCraft.oval([width * 0.73, 0.38, 2.38], DioramaCraft.brass, at: [0, 0.47, 0]))
            part.name = "utility-token"
            part.addChild(DioramaCraft.box([min(4, width * 0.79), 2.67, 1.38], Self.plum, radius: 0.46))
            part.addChild(Self.ring(radius: 0.78, finish: Self.linen, depth: 0.75))
            part.addChild(DioramaCraft.oval([0.58, 0.90, 0.20], DioramaCraft.brass, at: [0, 0, 0.80]))
        case .addSkill, .removeSkills, .neutralizer, .deneutralizer:
            for side: Float in [-1, 1] {
                root.addChild(DioramaCraft.box([min(0.79, width * 0.21), 3.64, 1.29], DioramaCraft.wood,
                                              radius: 0.23, at: [side * width * 0.39, 1.81, 0]))
                root.addChild(DioramaCraft.oval([min(1.12, width * 0.23), 0.39, 1.56], DioramaCraft.brass,
                                               at: [side * width * 0.39, 3.65, 0]))
            }
            root.addChild(DioramaCraft.box([width, 0.26, 2.2], DioramaCraft.iron, radius: 0.12))
            let finish = switch effect {
            case .addSkill: Self.teal
            case .removeSkills: Self.coral
            case .neutralizer: Self.linen
            default: Self.plum
            }
            part.addChild(DioramaCraft.oval([min(2.8, width * 0.80), 2.84, 0.68], finish))
            if effect == .neutralizer || effect == .deneutralizer {
                part.addChild(Self.ring(radius: min(0.84, width * 0.27), finish: DioramaCraft.wood, depth: 0.34))
            }
            if effect != .neutralizer {
                part.addChild(DioramaCraft.box([min(1.48, width * 0.44), 0.26, 0.26], DioramaCraft.brass,
                                              radius: 0.08, at: [0, 0, 0.43]))
            }
            if effect == .addSkill || effect == .deneutralizer {
                part.addChild(DioramaCraft.box([0.26, 1.48, 0.26], DioramaCraft.brass, radius: 0.08, at: [0, 0, 0.43]))
            }
        case .splatPad, .antiSplatPad:
            let soft = effect == .antiSplatPad
            root.addChild(DioramaCraft.box([width, 0.66, 4.06], DioramaCraft.iron, radius: 0.18, at: [0, -0.46, 3.87]))
            if soft {
                part.addChild(DioramaCraft.oval([width * 0.98, 1.49, 3.91], Self.teal))
                part.addChild(DioramaCraft.oval([width * 0.67, 0.29, 3.21], Self.linen, at: [0, 0.55, 0]))
            } else {
                part.addChild(DioramaCraft.box([width, 0.77, 3.86], Self.coral, radius: 0.19))
                let ribs = width > 2.9 ? [-0.25, 0, 0.25] as [Float] : [0]
                for x in ribs {
                    part.addChild(DioramaCraft.box([min(0.42, width * 0.21), 0.22, 3.32], DioramaCraft.iron,
                                                  radius: 0.10, at: [x * width, 0.35, 0]))
                }
            }
        case .animation, .animationOnce:
            root.addChild(DioramaCraft.box([width, 0.59, 2.84], DioramaCraft.wood, radius: 0.20))
            root.addChild(DioramaCraft.oval([0.72, 2.90, 0.88], DioramaCraft.brass, at: [0, 1.28, 0]))
            for side: Float in [-1, 1] {
                let fin = DioramaCraft.oval([width * 0.62, 1.06, 0.56], effect == .animationOnce ? Self.plum : Self.teal,
                                            at: [side * width * 0.22, side * 0.44, 0.15])
                fin.orientation = .init(angle: 0.63, axis: [0, 0, 1])
                part.addChild(fin)
            }
        case .updraft:
            let spacing = Self.draftSpacing
            let start = Int(floor((footprint.minimum.y - fieldTop) / spacing))
            let end = Int(ceil((footprint.maximum.y - fieldTop) / spacing)) + 1
            let columns = min(3, max(1, Int(footprint.size.x / 8)))
            let rows = fieldHeight <= spacing ? [fieldTop + fieldHeight / 2] : (start...end).map { fieldTop + Float($0) * spacing }
            for row in rows {
                for column in 0..<columns {
                    let arrow = Self.arrow(span: 2.6, material: Self.blue)
                    arrow.name = "utility-wind-arrow"
                    arrow.orientation = .init(angle: .pi / 2, axis: [0, 0, 1])
                    arrow.position.x = (Float(column + 1) / Float(columns + 1) - 0.5) * footprint.size.x
                    arrow.components.set(OpacityComponent(opacity: 0.54))
                    part.addChild(arrow)
                    flow.append(.init(entity: arrow, row: row))
                }
            }
        default: break
        }
    }

    func draw(_ gadget: MobileDioramaUtility, tick: Int, fraction: Float, reducedMotion: Bool) {
        let frame = Float(tick) + fraction
        let age = gadget.contacts.last.map { frame - Float($0.tick) } ?? Self.duration
        let beat = DioramaUtilityMotion.reaction(age: age, duration: Self.duration, reducedMotion: reducedMotion)
        switch effect {
        case .forceLeft, .forceRight, .splitter:
            part.orientation = .init(angle: gadget.direction == -1 ? .pi : 0, axis: [0, 0, 1])
            part.position = [0, 2.25 - 0.23 * beat.press + beat.lift, 0.75]
            part.scale = [1 + 0.09 * beat.press, 1 - 0.18 * beat.press, 1]
        case .pickupSkill:
            part.isEnabled = gadget.phase != .spent
            let sway = reducedMotion ? 0 : sin(frame * 0.24)
            part.position.y = 2.40 + 0.30 * sway
            part.orientation = .init(angle: 0.24 * sway, axis: [0, 1, 0])
        case .addSkill, .removeSkills, .neutralizer, .deneutralizer:
            part.position = [0, 2.34 - 0.24 * beat.press + beat.lift, 0.25]
            part.scale = .init(repeating: 1 + 0.17 * beat.press)
        case .splatPad, .antiSplatPad:
            let soft = effect == .antiSplatPad
            part.position = [0, (soft ? 0.11 : 0.47) - (soft ? 0.58 : 0.27) * beat.press, 3.87]
            part.scale.y = 1 - (soft ? 0.42 : 0.13) * beat.press + beat.lift * (soft ? 0.27 : 0.07)
        case .animation, .animationOnce:
            let angle: Float = switch gadget.phase {
            case .ready: 0
            case .spent: -0.62
            case .cycling: DioramaUtilityMotion.vane(frame: Float(gadget.frame) + fraction,
                                                  frames: gadget.frames, reducedMotion: reducedMotion)
            }
            part.position.y = 2.61
            part.orientation = .init(angle: angle, axis: [0, 0, 1])
        case .updraft:
            let phase = DioramaUtilityMotion.airflow(at: frame, reducedMotion: reducedMotion)
            drawFlow(phase: phase, energised: age < 1.5, reducedMotion: reducedMotion)
        default: break
        }
        drawContacts(gadget.contacts, frame: frame, reducedMotion: reducedMotion)
    }

    private func drawFlow(phase: Float, energised: Bool, reducedMotion: Bool) {
        let half = min(1.30, footprint.size.x * 0.40, footprint.size.y * 0.46)
        for item in flow {
            let offset = fieldHeight <= Self.draftSpacing ? (phase - 0.25) * fieldHeight * 0.5 : phase * Self.draftSpacing
            let y = item.row - offset
            let margin = min(y - footprint.minimum.y, footprint.maximum.y - y)
            item.entity.isEnabled = margin > 0
            item.entity.position.y = footprint.maximum.y - y
            item.entity.scale = .init(repeating: min(half, max(0.01, margin)) / 1.30)
            item.entity.components.set(OpacityComponent(opacity: energised && !reducedMotion ? 0.76 : 0.54))
        }
    }

    private func drawContacts(_ next: [NeoLemmixUtilityCue], frame: Float, reducedMotion: Bool) {
        if contacts != next {
            contacts = next
            let visible = next.filter { cue in
                let x = Float(cue.position.x) - Float(section.x), y = Float(cue.position.y) - Float(section.y)
                return x >= footprint.minimum.x && x < footprint.maximum.x
                    && y >= footprint.minimum.y && y < footprint.maximum.y
            }.suffix(effect == .updraft ? 1 : 4)
            let wanted = Set(visible)
            for cue in cues.keys.filter({ !wanted.contains($0) }) { cues.removeValue(forKey: cue)?.removeFromParent() }
            for cue in visible where cues[cue] == nil {
                let anchor = Entity()
                anchor.name = "utility-contact-\(cue.lemmingID)-\(cue.tick)"
                anchor.position = [Float(cue.position.x - section.x) - root.position.x,
                                   Float(section.y - cue.position.y) - root.position.y, 5.00]
                let symbol = Self.contactSymbol(cue)
                anchor.addChild(symbol)
                marks.addChild(anchor)
                cues[cue] = anchor
            }
        }
        for (cue, anchor) in cues {
            let age = frame - Float(cue.tick)
            let progress = min(1, max(0, age / Self.duration))
            anchor.isEnabled = age >= 0 && age < Self.duration
            anchor.components.set(OpacityComponent(opacity: reducedMotion ? 0.69 : 0.93 * (1 - progress)))
            if let symbol = anchor.children.first {
                let motion: Float = reducedMotion ? 0 : sin(.pi * progress)
                let direction = Float(cue.direction?.rawValue ?? 0)
                symbol.position = [direction * motion * 1.5, 0.68 + motion * 1.86, 0.34 * motion]
                symbol.scale = .init(repeating: 0.67 + 0.43 * motion)
            }
        }
    }

    private static func contactSymbol(_ cue: NeoLemmixUtilityCue) -> Entity {
        if let direction = cue.direction {
            let symbol = arrow(span: 2.95, material: linen)
            symbol.orientation = .init(angle: direction == .left ? .pi : 0, axis: [0, 0, 1])
            return symbol
        }
        if cue.effect == .updraft {
            let symbol = arrow(span: 2.4, material: blue)
            symbol.orientation = .init(angle: .pi / 2, axis: [0, 0, 1])
            return symbol
        }
        let finish = switch cue.effect {
        case .splatPad, .removeSkills: coral
        case .antiSplatPad, .addSkill: teal
        default: linen
        }
        return ring(radius: 1.11, finish: finish, depth: 0)
    }

    private static func arrow(span: Float, material: PhysicallyBasedMaterial) -> Entity {
        let root = Entity()
        let rim = max(0.13, span * 0.14)
        root.addChild(DioramaCraft.box([span * 0.76, rim, 0.40], material,
                                      radius: 0.09, at: [-span * 0.12, 0, 0]))
        for side: Float in [-1, 1] {
            let tip = DioramaCraft.box([span * 0.42, rim, 0.40], material,
                                      radius: 0.09, at: [span * 0.30, side * span * 0.15, 0])
            tip.orientation = .init(angle: -side * 0.76, axis: [0, 0, 1])
            root.addChild(tip)
        }
        for model in root.children { model.components.set(DynamicLightShadowComponent(castsShadow: false)) }
        return root
    }

    private static func ring(radius: Float, finish: PhysicallyBasedMaterial, depth: Float) -> Entity {
        var mesh = DioramaCraftMesh()
        let path = (0...16).map { index -> SIMD3<Float> in
            let angle = Float(index) * .pi / 8
            return [radius * cos(angle), radius * sin(angle), depth]
        }
        mesh.tube(path, radii: Array(repeating: 0.15, count: path.count))
        guard let surface = mesh.resource() else { return Entity() }
        let ring = DioramaCraft.form(surface, finish)
        ring.components.set(DynamicLightShadowComponent(castsShadow: false))
        return ring
    }
}
