import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd

@MainActor
final class DioramaTrapRig {
    let root = Entity()
    private let plunger = Entity()
    private let jaws: [Entity]
    private let caution = Entity()
    private let spent = Entity()
    private let bypass = Entity()
    private let height: Float

    init(_ trap: MobileDioramaTrap, marker: MobileDioramaProp, foot: Float, in section: DioramaSection) {
        let width = min(26, max(7, Float(marker.contact.width)))
        height = min(12, max(4.8, Float(marker.bounds.height) * 0.29))
        let hasJaws = trap.style == .timedTribes || trap.style == .oneShot
        jaws = hasJaws ? [Entity(), Entity()] : []
        let finish: PhysicallyBasedMaterial = switch trap.style {
        case .classic: DioramaCraft.stone
        case .tribes, .timedTribes: DioramaCraft.turf
        case .chronicles: DioramaCraft.clay
        case .neo, .oneShot: DioramaCraft.slate
        }
        root.name = "trap-\(trap.id)"
        root.position = [Float(marker.contact.midX) - Float(section.x), Float(section.y) - foot,
                         DioramaExitPassage.walkingDepth - 1.48]
        root.addChild(DioramaCraft.box([width, 0.75, 5.0], DioramaCraft.iron, radius: 0.28, at: [0, 0.22, 0]))
        root.addChild(DioramaCraft.box([width * 0.95, 0.46, 4.2], finish, radius: 0.20, at: [0, 0.67, 0]))
        for side: Float in [-1, 1] {
            root.addChild(DioramaCraft.oval([0.77, 0.39, 0.77], DioramaCraft.brass,
                                           at: [side * width * 0.43, 0.91, 1.90]))
        }
        if hasJaws {
            for (index, jaw) in jaws.enumerated() {
                let side: Float = index == 0 ? -1 : 1
                let length = width * 0.46
                jaw.name = "trap-jaw-\(index)"
                jaw.position = [side * width * 0.47, 1.27, 0]
                jaw.addChild(DioramaCraft.box([length, 0.86, 3.3], finish, radius: 0.32,
                                              at: [-side * length / 2, 0, 0]))
                for tooth in 1...3 {
                    let x = -side * length * Float(tooth) / 4
                    jaw.addChild(DioramaCraft.oval([0.52, 0.72, 0.60], DioramaCraft.brass, at: [x, 0.23, 1.46]))
                }
                root.addChild(jaw)
            }
        } else {
            for side: Float in [-1, 1] {
                root.addChild(DioramaCraft.box([0.85, height + 0.48, 1.15], DioramaCraft.brass, radius: 0.28,
                                              at: [side * width * 0.41, height / 2 + 0.52, -1.56]))
            }
            plunger.name = "trap-plunger"
            plunger.addChild(DioramaCraft.box([width * 0.91, 1.38, 3.86], finish, radius: 0.36))
            plunger.addChild(DioramaCraft.box([width * 0.82, 0.49, 3.42], DioramaCraft.iron, radius: 0.20, at: [0, -0.80, 0]))
            plunger.addChild(DioramaCraft.oval([1.25, 0.62, 0.58], DioramaCraft.brass, at: [0, 0.18, 1.95]))
            root.addChild(plunger)
        }

        caution.name = "trap-danger"
        caution.position = [0, 1.48, 2.32]
        let diamond = DioramaCraft.box([1.20, 1.20, 0.35], DioramaCraft.clay, radius: 0.20)
        diamond.orientation = .init(angle: .pi / 4, axis: [0, 0, 1])
        caution.addChild(diamond)
        root.addChild(caution)

        spent.name = "trap-spent"
        spent.position = [width * 0.34, 2.30, 1.34]
        spent.addChild(DioramaCraft.box([0.44, 3, 0.55], DioramaCraft.iron, radius: 0.14))
        spent.addChild(DioramaCraft.box([1.76, 0.92, 0.38], DioramaCraft.ochre, radius: 0.19, at: [0.58, 1.07, 0.20]))
        root.addChild(spent)

        bypass.name = "trap-disarmed"
        bypass.position = [width * 0.33, 1.73, 2.06]
        let pin = DioramaCraft.box([2.9, 0.42, 0.70], DioramaCraft.brass, radius: 0.17)
        pin.orientation = .init(angle: .pi / 4, axis: [0, 0, 1])
        bypass.addChild(pin)
        bypass.addChild(DioramaCraft.oval([1.05, 1.05, 0.72], DioramaCraft.turf, at: [1.0, 1.0, 0]))
        root.addChild(bypass)
    }

    func draw(_ trap: MobileDioramaTrap, fraction: Float, reducedMotion: Bool) {
        let striking = trap.phase == .striking
        let canBlend = trap.style != .chronicles && trap.frames > 1
        let span = max(1, trap.frames - (trap.style == .classic ? 1 : 2))
        let progress = trap.progress + (canBlend ? fraction / Float(span) : 0)
        let travel = striking ? DioramaGadgetMotion.strikeTravel(progress: progress, reducedMotion: reducedMotion) : 0
        plunger.position.y = 2.25 + (height - 1.79) * (1 - travel)
        plunger.scale = [1 + 0.08 * travel, 1 - 0.18 * travel, 1 + 0.06 * travel]

        let angle: Float
        switch trap.phase {
        case .ready: angle = trap.style == .timedTribes ? 0.10 : 0.84
        case .opening, .open, .closing, .reopening:
            angle = 0.23 + 0.79 * trap.progress
        case .striking: angle = 0.46 - 0.36 * travel
        case .spent: angle = 0.08
        case .disarmed: angle = 1.22
        }
        for (index, jaw) in jaws.enumerated() {
            jaw.orientation = .init(angle: index == 0 ? angle : -angle, axis: [0, 0, 1])
        }
        caution.isEnabled = trap.phase == .open || striking
        spent.isEnabled = trap.phase == .spent
        bypass.isEnabled = trap.phase == .disarmed
    }
}

@MainActor
final class DioramaButtonRig {
    let root = Entity()
    private let cap = Entity()

    init(_ button: MobileDioramaButton, contact: MobileRect, foot: Float, in section: DioramaSection) {
        let width = min(11, max(3.1, Float(contact.width)))
        root.name = "button-\(button.id)"
        root.position = [Float(contact.midX) - Float(section.x), Float(section.y) - foot,
                         DioramaExitPassage.walkingDepth]
        root.addChild(DioramaCraft.box([width, 0.45, 3.4], DioramaCraft.iron, radius: 0.21, at: [0, 0.23, 0]))
        root.addChild(DioramaCraft.box([width * 0.94, 0.43, 3.04], DioramaCraft.brass, radius: 0.19, at: [0, 0.56, 0]))
        cap.name = "button-cap"
        cap.addChild(DioramaCraft.box([width * 0.78, 0.77, 2.53], DioramaCraft.clay, radius: 0.33))
        cap.addChild(DioramaCraft.oval([width * 0.49, 0.24, 1.62], DioramaCraft.ochre, at: [0, 0.37, 0]))
        root.addChild(cap)
    }

    func draw(_ button: MobileDioramaButton, fraction: Float, reducedMotion: Bool) {
        let depth: Float
        switch button.phase {
        case .ready: depth = 0
        case .pressing:
            depth = DioramaGadgetMotion.buttonDepth(progress: button.progress + fraction / Float(max(1, button.frames - 2)),
                                                    reducedMotion: reducedMotion)
        case .pressed: depth = 1
        }
        cap.position.y = 1.63 - depth * 0.85
        cap.scale.y = 1 - 0.27 * depth
    }
}

@MainActor
final class DioramaExitGateRig {
    let root = Entity()
    private let shutters = [Entity(), Entity()]
    private let latch = Entity()
    private let full = Entity()

    init(_ gate: MobileDioramaExitGate, halfWidth: Float, height: Float) {
        root.name = "exit-gate-\(gate.id)"
        root.position.z = 1.28
        let panelHeight = height * 0.62
        if gate.isLockable {
            for (index, leaf) in shutters.enumerated() {
                let side: Float = index == 0 ? -1 : 1
                let span = halfWidth * 0.97
                leaf.name = "exit-shutter-\(index)"
                leaf.position.x = side * halfWidth
                for column in 0...3 {
                    let x = -side * (0.45 + Float(column) * (span - 0.45) / 3)
                    leaf.addChild(DioramaCraft.box([0.81, panelHeight, 0.91], DioramaCraft.iron, radius: 0.21,
                                                   at: [x, panelHeight / 2 + 0.52, 0]))
                }
                for y in [panelHeight * 0.25, panelHeight * 0.82] {
                    leaf.addChild(DioramaCraft.box([span, 0.74, 1.28], DioramaCraft.brass, radius: 0.19,
                                                   at: [-side * span / 2, y, 0.28]))
                }
                root.addChild(leaf)
            }
            latch.name = "exit-latch"
            latch.addChild(DioramaCraft.box([1.88, 1.62, 0.96], DioramaCraft.ochre, radius: 0.28,
                                            at: [0, panelHeight * 0.55, 0.90]))
            root.addChild(latch)
        }
        full.name = "exit-exhausted"
        full.position = [halfWidth + 0.59, height * 0.62, 1.8]
        full.addChild(DioramaCraft.oval([3.65, 3.65, 0.94], DioramaCraft.clay))
        for angle: Float in [-.pi / 4, .pi / 4] {
            let bar = DioramaCraft.box([2.54, 0.55, 0.42], DioramaCraft.stone, radius: 0.17, at: [0, 0, 0.42])
            bar.orientation = .init(angle: angle, axis: [0, 0, 1])
            full.addChild(bar)
        }
        root.addChild(full)
    }

    func draw(_ gate: MobileDioramaExitGate, fraction: Float, reducedMotion: Bool) {
        let angle: Float
        switch gate.phase {
        case .locked: angle = 0
        case .opening:
            angle = DioramaGadgetMotion.shutterAngle(progress: gate.progress + fraction / Float(max(1, gate.frames - 2)),
                                                      reducedMotion: reducedMotion)
        case .open, .exhausted: angle = .pi / 2
        }
        for (index, shutter) in shutters.enumerated() {
            shutter.orientation = .init(angle: index == 0 ? angle : -angle, axis: [0, 1, 0])
        }
        latch.isEnabled = gate.phase == .locked
        full.isEnabled = gate.phase == .exhausted
    }
}

@MainActor
final class DioramaGadgetEffects {
    let root = Entity()
    private var nodes: [LemmingGadgetCue: Entity] = [:]
    private static let duration: Float = 7

    func reset() {
        nodes.removeAll()
        root.children.removeAll()
    }

    func update(_ cues: [LemmingGadgetCue], in section: DioramaSection, tick: Int) {
        var active: Set<LemmingGadgetCue> = []
        for cue in cues.reversed() {
            let point = MobilePoint(x: Double(cue.x), y: Double(cue.y))
            guard Float(tick - cue.tick) < Self.duration, cue.tick <= tick, section.bounds.contains(point),
                  active.insert(cue).inserted else { continue }
            if nodes[cue] == nil {
                let anchor = Entity()
                anchor.name = "gadget-\(cue.kind.rawValue)-\(cue.lemmingID)-\(cue.gadgetID)-\(cue.tick)"
                anchor.position = [Float(cue.x - section.x), Float(section.y - cue.y), DioramaExitPassage.walkingDepth + 1.43]
                let finish = switch cue.kind {
                case .trapHit, .exitFull, .launcher: DioramaCraft.ochre
                case .trampoline: DioramaCraft.brass
                case .button, .disarm, .valveTurn: DioramaCraft.stone
                }
                for i in 0..<3 {
                    let mote = DioramaCraft.oval([0.43, 0.83, 0.39], finish)
                    mote.orientation = .init(angle: Float(1 - i) * 0.48, axis: [0, 0, 1])
                    mote.components.set(DynamicLightShadowComponent(castsShadow: false))
                    anchor.addChild(mote)
                }
                nodes[cue] = anchor
                root.addChild(anchor)
            }
            if active.count == 18 { break }
        }
        for cue in nodes.keys.filter({ !active.contains($0) }) {
            nodes.removeValue(forKey: cue)?.removeFromParent()
        }
    }

    func draw(frame: Float, reducedMotion: Bool) {
        for (cue, anchor) in nodes {
            let age = frame - Float(cue.tick)
            let t = min(1, max(0, age / Self.duration))
            anchor.isEnabled = age >= 0 && age < Self.duration
            anchor.components.set(OpacityComponent(opacity: reducedMotion ? 0.64 : 0.90 * (1 - t * t)))
            for (index, mote) in anchor.children.enumerated() {
                let side = Float(index - 1)
                let spread: Float = reducedMotion ? 0.84 : 0.52 + 2.35 * t
                let lift: Float = reducedMotion ? 1.45 : 0.89 + 10.3 * t * (1 - t)
                mote.position = [side * spread, lift + (1 - abs(side)) * 0.42, 0.07]
            }
        }
    }
}
