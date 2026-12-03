import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

@MainActor
final class DioramaMovingObjects {
    let root = Entity()
    private let fixtures = Entity()
    private let controls = Entity()
    private let models = Entity()
    private let rope = DioramaLiveRope()
    private var nodes: [MobileDioramaMovingObject.ID: Node] = [:]

    init() {
        root.addChild(fixtures)
        root.addChild(models)
        root.addChild(rope.root)
        root.addChild(controls)
    }

    func reset(_ world: MobileDioramaDynamics, in section: DioramaSection) {
        fixtures.children.removeAll()
        controls.children.removeAll()
        models.children.removeAll()
        nodes.removeAll()
        rope.reset()
        for support in world.supports {
            if let bounds = Self.intersection(support.bounds, with: section) {
                fixtures.addChild(DioramaObjectModels.support(support.kind, in: bounds))
            }
        }
        for control in world.controls {
            if let bounds = Self.intersection(control.bounds, with: section) {
                controls.addChild(DioramaObjectModels.control(control.kind, in: bounds))
            }
        }
    }

    func update(_ world: MobileDioramaDynamics, in section: DioramaSection, tick: Int,
                playing: Bool, showControls: Bool) {
        controls.isEnabled = showControls
        rope.update(world.rope, in: section)
        var visible: Set<MobileDioramaMovingObject.ID> = []
        for item in world.objects where Self.isVisible(item, in: section) {
            guard visible.insert(item.id).inserted else { continue }
            let node: Node
            if let existing = nodes[item.id], existing.kind == item.kind { node = existing }
            else {
                nodes[item.id]?.anchor.removeFromParent()
                node = Node(item)
                models.addChild(node.anchor)
                nodes[item.id] = node
            }
            node.update(item, in: section, tick: tick, playing: playing)
        }
        for id in nodes.keys.filter({ !visible.contains($0) }) {
            nodes.removeValue(forKey: id)?.anchor.removeFromParent()
        }
    }

    func draw(fraction: Float, playing: Bool, reducedMotion: Bool) {
        for node in nodes.values {
            node.draw(fraction: playing ? fraction : 1, subframe: playing ? fraction : 0, reducedMotion: reducedMotion)
        }
    }

    private static func isVisible(_ item: MobileDioramaMovingObject, in section: DioramaSection) -> Bool {
        if case let .neoLaser(shot) = item.motion {
            return laserSegment(shot, in: section) != nil
        }
        if case let .emission(end, span, _) = item.motion {
            let padding = Double(span) * 0.5
            let bounds = MobileRect(x: min(item.anchor.x, end.x) - padding, y: min(item.anchor.y, end.y) - padding,
                width: abs(end.x - item.anchor.x) + 2 * padding, height: abs(end.y - item.anchor.y) + 2 * padding)
            return intersection(bounds, with: section) != nil
        }
        let reach: Double = switch item.kind {
        case .cannon, .catapult, .buzzard: 48
        case .mole, .fatale, .potato, .blast, .petrify, .spear, .arrow: 20
        default: 8
        }
        return item.anchor.x >= Double(section.x) - reach && item.anchor.x < Double(section.x + section.width) + reach
            && item.anchor.y >= Double(section.y) - reach && item.anchor.y < Double(section.y + section.height) + reach
    }

    private static func laserSegment(_ shot: MobileDioramaLaser, in section: DioramaSection) -> DioramaLaserMotion.Segment? {
        let start = SIMD2<Float>(Float(shot.origin.x) - Float(section.x), Float(section.y) - Float(shot.origin.y))
        let end = SIMD2<Float>(Float(shot.target.x) - Float(section.x), Float(section.y) - Float(shot.target.y))
        return DioramaLaserMotion.clip(from: start, to: end, width: Float(section.width), height: Float(section.height))
    }

    private static func intersection(_ bounds: MobileRect, with section: DioramaSection) -> MobileRect? {
        let left = max(bounds.minX, Double(section.x))
        let top = max(bounds.minY, Double(section.y))
        let right = min(bounds.maxX, Double(section.x + section.width))
        let bottom = min(bounds.maxY, Double(section.y + section.height))
        guard left < right, top < bottom else { return nil }
        return .init(x: left - Double(section.x), y: top - Double(section.y), width: right - left, height: bottom - top)
    }

    @MainActor
    private final class Node {
        let anchor = Entity()
        let model: DioramaObjectModels.Model
        private var track = DioramaMotionTrack()
        private var riderTrack: DioramaMotionTrack?
        private var laserSegment: DioramaLaserMotion.Segment?
        private var item: MobileDioramaMovingObject
        var kind: MobileDioramaMovingObject.Kind { item.kind }

        init(_ item: MobileDioramaMovingObject) {
            self.item = item
            model = DioramaObjectModels.make(item)
            anchor.name = "world-\(item.kind.rawValue)-\(item.id)"
            anchor.addChild(model.root)
        }

        func update(_ item: MobileDioramaMovingObject, in section: DioramaSection, tick: Int, playing: Bool) {
            self.item = item
            let point = place(item.anchor, in: section)
            let depth: Float
            switch item.motion {
            case .emission: depth = DioramaEquipmentRig.outputDepth
            case .neoLaser: depth = DioramaLaserMount.sceneDepth
            default: depth = 0
            }
            if case let .neoLaser(shot) = item.motion {
                laserSegment = DioramaMovingObjects.laserSegment(shot, in: section)
            } else {
                laserSegment = nil
            }
            anchor.position = [point.x, point.y, depth]
            let angle: Float = switch item.motion {
            case let .chainLink(frame, _): Float(frame) * (.pi / 32)
            case let .flight(heading, _): heading
            case let .emission(end, _, _): atan2(Float(item.anchor.y - end.y), Float(end.x - item.anchor.x))
            default: 0
            }
            track.update(tick: tick, point: point, angle: angle, playing: playing && depth == 0)
            if case let .machine(_, _, rider?, _) = item.motion {
                var next = riderTrack ?? DioramaMotionTrack()
                next.update(tick: tick, point: place(rider, in: section), angle: 0, playing: playing)
                riderTrack = next
            } else {
                riderTrack = nil
            }
        }

        func draw(fraction: Float, subframe: Float, reducedMotion: Bool) {
            let pose = track.sample(at: fraction)
            model.root.position = [pose.point.x - anchor.position.x, pose.point.y - anchor.position.y, 0]
            model.root.orientation = .init(angle: pose.angle, axis: [0, 0, 1])
            switch (model.rig, item.motion) {
            case let (.cannon(barrel, breech), .machine(frame, delay, rider, _)):
                let recoil = DioramaMachineMotion.recoil(frame: frame, fraction: subframe, reducedMotion: reducedMotion)
                barrel.position.z = -6 - recoil
                breech.position.y = rider == nil ? -19 : -19 + 2 * Float(delay) / 46
            case let (.catapult(arm, cup), .machine(frame, _, _, releaseOffset)):
                let recoil = DioramaMachineMotion.recoil(frame: frame, fraction: subframe, reducedMotion: reducedMotion)
                let pivot = SIMD3<Float>(20, -6, -4.6)
                let rider = riderTrack?.sample(at: fraction).point
                if let rider {
                    cup.position = [rider.x - pose.point.x, rider.y - pose.point.y - 0.35, -1.6]
                } else {
                    let rest = SIMD3<Float>(15, -2, -4.6)
                    if let releaseOffset, frame >= 5 {
                        let elapsed = Float(frame - 5) + (reducedMotion ? 0 : subframe)
                        let weight = max(0, 1 - elapsed / 6)
                        let release = SIMD3<Float>(Float(releaseOffset.x), -Float(releaseOffset.y) - 0.35, -1.6)
                        cup.position = rest + (release - rest) * weight * weight - [0, 0, recoil]
                    } else {
                        cup.position = rest
                    }
                }
                let span = cup.position - pivot
                arm.position = pivot + span * 0.5
                arm.scale.y = simd_length(span)
                if simd_length_squared(span) > 0.001 {
                    arm.orientation = .init(from: [0, 1, 0], to: simd_normalize(span))
                }
            case let (.link(ring), .chainLink(_, alternating)):
                ring.orientation = .init(angle: alternating ? .pi * 0.36 : -.pi * 0.11, axis: [0, 1, 0])
            case let (.creature(body, limbs), .creature(age, direction, vertical, engaged)):
                poseCreature(body: body, limbs: limbs, age: age, direction: direction, vertical: vertical,
                             engaged: engaged, subframe: subframe, reducedMotion: reducedMotion)
            case let (.flight(detail), .flight(_, frame)):
                if let detail {
                    let spin = item.kind == .stone ? Float(frame) * .pi / 2 : 0.22 * sin(Float(frame) * 0.8)
                    detail.orientation = .init(angle: reducedMotion ? 0 : spin, axis: [1, 0, 0])
                }
            case let (.fuse(wick), .fuse(age, duration)):
                wick.scale.y = max(0.15, 1 - Float(age) / Float(max(1, duration)))
            case let (.burst(burst), .blast(age, duration)):
                burst.draw(age: Float(age) + (reducedMotion ? 0 : subframe), duration: duration, reducedMotion: reducedMotion)
            case let (.neoLaser(rig), .neoLaser(shot)):
                if let laserSegment {
                    rig.draw(shot, segment: laserSegment, relativeTo: pose.point,
                             fraction: subframe, reducedMotion: reducedMotion)
                }
            case let (.identity(rig), .identity(cue, age)):
                rig.draw(cue, age: Float(age) + subframe, reducedMotion: reducedMotion)
            case let (.emission(body, tongues), .emission(end, span, frame)):
                let spanX = Float(end.x - item.anchor.x), spanY = Float(end.y - item.anchor.y)
                model.root.scale.x = hypot(spanX, spanY)
                let laser = item.kind == .laser
                let time = (Float(frame) + subframe) * (laser ? 0.87 : 1.83)
                let wave = reducedMotion ? 0 : sin(time)
                body.scale = [1, span * ((laser ? 0.81 : 0.92) + 0.08 * wave), (laser ? 2.6 : 3.1) + 0.30 * wave]
                body.orientation = .init(angle: (laser ? 0.06 : 0.14) * wave, axis: [1, 0, 0])
                for (index, tongue) in tongues.enumerated() {
                    let pulse = reducedMotion ? 0 : sin(time - Float(index) * 1.34)
                    tongue.scale.y = 0.85 + 0.23 * pulse
                    tongue.orientation = .init(angle: 0.17 * pulse, axis: [1, 0, 0])
                }
            case let (.fill(grain), .fill(direction)):
                let phase = Float(0.25 * item.anchor.x + 0.70 * item.anchor.y) + subframe
                let wave = reducedMotion ? 0 : sin(phase)
                grain.position.z = DioramaEquipmentRig.outputDepth + 0.30 * wave
                grain.orientation = .init(angle: 0.47 * wave * Float(direction), axis: [0, 0, 1])
            default: break
            }
        }

        private func poseCreature(body: Entity, limbs: [Entity], age: Int, direction: Int, vertical: Int,
                                  engaged: Bool, subframe: Float, reducedMotion: Bool) {
            let flying = item.kind == .buzzard
            let phase = (Float(age) + subframe) * (flying ? 0.59 : 0.38)
            let wave = reducedMotion ? 0 : sin(phase)
            let bend = Float(vertical) * -0.29
            let face: Float = direction < 0 ? .pi : 0
            body.position.y = flying ? 0.95 * wave * wave : max(0, wave) * 0.26
            body.position.z = (flying ? 0.65 : 0.19) * wave
            let stretch = (flying ? 0.14 : 0.045) * wave
            let width = 1 - stretch * 0.32
            body.scale = [width, 1 + stretch, width]
            body.orientation = .init(angle: face, axis: [0, 1, 0])
                * .init(angle: bend + (flying ? 0.12 : 0.032) * wave, axis: [0, 0, 1])
            let reach: Float = engaged ? 0.28 : 0
            for (index, limb) in limbs.enumerated() {
                let side: Float = index.isMultiple(of: 2) ? 1 : -1
                let motion = side * (flying ? 0.75 * wave : 0.26 * wave)
                limb.orientation = .init(angle: flying ? motion - side * reach : motion + reach,
                                         axis: flying ? [1, 0, 0] : [0, 0, 1])
            }
        }

        private func place(_ point: MobilePoint, in section: DioramaSection) -> SIMD2<Float> {
            [Float(point.x) - Float(section.x), Float(section.y) - Float(point.y)]
        }
    }
}
