import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaFigure {
    private static let puppetHeight: Float = 1.28
    let root = Entity()
    private let puppet = Entity()
    private let body = Entity()
    private let head: Entity
    private let face = DioramaPuppetFace()
    private let actorID: Int
    private let crest = Entity()
    private let fringe = Entity()
    private let nape = Entity()
    private let coat: ModelEntity
    private let seams: ModelEntity?
    private var clothSurface: DioramaClothSurface?
    private let leftArm = DioramaPuppetSculpt.Sleeve()
    private let rightArm = DioramaPuppetSculpt.Sleeve()
    private let legs: [Leg]
    private var tools: [DioramaPuppetAction.Tool: Entity] = [:]
    private var activeTool: DioramaPuppetAction.Tool?
    private let feedback = Entity()
    private var targetState: MobileAssignmentState?
    private var focused = false
    private var confirmed = false
    private var cloth = DioramaCloth()
    private var yarn = DioramaYarnMotion()
    private var frameFrom: Float = 0
    private var footing: DioramaFooting?
    private var sample: Sample?
    private var from = SIMD2<Float>.zero
    private var rendered = SIMD2<Float>.zero
    private var distance: Float = 0
    private var renderedDistance: Float = 0
    private var distanceFrom: Float = 0
    private var yaw: Float = 0
    private var yawFrom: Float = 0
    private var yawTo: Float = 0
    private var elapsed: Float = 0
    private var interval: Float = 0
    private var landingAge: Float = 1
    private var landingForce: Float = 0
    private var lastFallSpeed: Float = 0
    private var reducedEffects = false
    private var expressionInterval: Float = 0
    private var alarm: Float = 0
    private var nextAlarm: Float = 0
    private var reliefAge: Float = 1
    private var reliefStrength: Float = 0
    private var contact: DioramaPuppetCompany.Contact?
    private var socialLook = DioramaPuppetCompany.Look.rest

    private struct Sample {
        let tick: Int
        let point: SIMD2<Float>
        let facing: Float
        let action: String
        let animation: Int
        let fallDistance: Int

        var walking: Bool { action == "walking" || action == "running" }

        var gesture: DioramaPuppetAction? {
            switch action {
            case "parachuting": .floating
            case "gliding", "skiingair", "cannonflying", "rollingair", "superflying", "ballooning": .falling
            case "ascending", "hopping", "hoppreparing", "shimmyjump", "reaching", "diving": .jumping
            case "fencing": .bashing
            case "stacking", "platforming": .building
            case "shimmying", "shimming", "hoisting", "rockclimbing", "dehoisting", "hanging": .climbing
            case "platformershrugging", "poleshrugging": .shrugging
            case "exploding", "stoning": .ohno
            default: DioramaPuppetAction(rawValue: action)
            }
        }

        var airborne: Bool {
            switch gesture {
            case .falling, .floating, .umbrellaopening, .jumping: true
            default: false
            }
        }
    }

    private struct Leg {
        let side: Float
        let thigh: ModelEntity
        let shin: ModelEntity
        let boot: Entity

        @MainActor
        init(side: Float) {
            self.side = side
            thigh = DioramaCraft.form(DioramaPuppetSculpt.legMesh, DioramaPuppetSculpt.trousers)
            shin = DioramaCraft.form(DioramaPuppetSculpt.legMesh, DioramaPuppetSculpt.trousers)
            boot = DioramaPuppetSculpt.boot()
        }

        @MainActor
        func attach(to parent: Entity) {
            parent.addChild(thigh)
            parent.addChild(shin)
            parent.addChild(boot)
        }

        @MainActor
        func pose(hip: SIMD3<Float>, stride: Float, lift: Float, pitch: Float) {
            boot.position = [stride, 0.64 + lift, side * 0.70]
            boot.orientation = .init(angle: pitch, axis: [0, 0, 1])
            let ankle = boot.position + boot.orientation.act([-0.32, 0.73, 0])
            let span = ankle - hip
            let reach = min(3.0, max(0.1, simd_length(span)))
            let axis = simd_length_squared(span) > 0.0001 ? simd_normalize(span) : [0, -1, 0]
            let front = SIMD3<Float>(-axis.y, axis.x, 0)
            let thighLength: Float = 1.55, shinLength: Float = 1.48
            let axisLength = (reach * reach + thighLength * thighLength - shinLength * shinLength) / (2 * reach)
            let bend = sqrt(max(0, thighLength * thighLength - axisLength * axisLength))
            let knee = hip + axis * axisLength + front * bend * 0.76 + [0, 0, side * 0.045]
            fit(thigh, between: hip, and: knee, taper: 1.06)
            fit(shin, between: knee, and: ankle, taper: 0.88)
        }

        @MainActor
        private func fit(_ entity: ModelEntity, between top: SIMD3<Float>, and bottom: SIMD3<Float>, taper: Float) {
            let span = top - bottom
            entity.position = (top + bottom) * 0.5
            entity.scale = [taper, simd_length(span) + 0.31, taper]
            entity.orientation = .init(from: [0, 1, 0], to: simd_normalize(span))
        }
    }

    init(id: Int) {
        actorID = id
        root.name = "actor-\(id)"
        head = DioramaPuppetSculpt.headEntity(crest: crest, fringe: fringe, nape: nape)
        coat = DioramaCraft.form(DioramaPuppetSculpt.coat, DioramaCraft.twill)
        seams = DioramaPuppetSculpt.stitches()
        legs = [-1, 1].map { Leg(side: $0) }

        root.addChild(puppet)
        puppet.position.z = -1.82
        puppet.scale.y = Self.puppetHeight
        puppet.addChild(body)
        body.addChild(coat)
        if let seams { body.addChild(seams) }
        head.position = [0.08, 2.46, 0]
        head.scale = [1.08, 1.15, 1.08]
        head.addChild(face.entity)
        body.addChild(head)
        leftArm.shoulder.position = [-0.10, 1.96, 1.02]
        rightArm.shoulder.position = [-0.10, 1.96, -1.02]
        body.addChild(leftArm.shoulder)
        body.addChild(rightArm.shoulder)
        for leg in legs { leg.attach(to: puppet) }

        let hitShape = ShapeResource.generateBox(size: [12, 13, 7]).offsetBy(translation: [0, 5.25, 2])
        root.components.set(CollisionComponent(shapes: [hitShape]))
        root.components.set(HoverEffectComponent())
        feedback.position = [0, 5, 2.8]
        root.addChild(feedback)
    }

    func update(_ actor: MobileDioramaActor, x: Int, y: Int, tick: Int, interval: Float, playing: Bool,
                footing: DioramaFooting?, state: MobileAssignmentState?, focused: Bool, confirmed: Bool,
                reducedEffects: Bool, contact: DioramaPuppetCompany.Contact?, detailed: Bool, simulateCloth: Bool) {
        self.footing = footing
        self.reducedEffects = reducedEffects
        self.contact = contact
        expressionInterval = interval
        let next = Sample(tick: tick, point: [Float(actor.foot.x) - Float(x), Float(y) - Float(actor.foot.y)],
                          facing: actor.direction < 0 ? -1 : 1, action: actor.action.lowercased(),
                          animation: actor.animationFrame, fallDistance: actor.fallDistance)
        nextAlarm = Self.threat(to: next, footing: footing)
        root.position = [next.point.x, next.point.y, 0.8]

        if simulateCloth, clothSurface == nil, let surface = try? DioramaClothSurface() {
            body.addChild(surface.entity)
            clothSurface = surface
        }
        clothSurface?.entity.isEnabled = simulateCloth
        let animatedCoat = clothSurface?.entity.isEnabled == true
        coat.isEnabled = !animatedCoat
        seams?.isEnabled = detailed && !animatedCoat

        yawTo = next.facing < 0 ? .pi : 0
        if playing, let prior = sample, next.tick == prior.tick + 1,
           simd_length_squared(next.point - prior.point) < 144 {
            from = rendered
            yawFrom = yaw
            distanceFrom = renderedDistance
            let travel = (next.point.x - prior.point.x) * next.facing
            let walking = next.walking && prior.walking && next.facing == prior.facing
            if walking {
                distance += max(0, travel)
            } else if next.walking && !prior.walking {
                distance = DioramaPuppetGait.distance(forFrame: next.animation)
                distanceFrom = distance
            }
            frameFrom = Float(prior.action == next.action ? prior.animation : next.animation)
            if !reducedEffects {
                if prior.facing != next.facing {
                    cloth.impulse([-8, 3])
                    yarn.impulse([-5.4, 5.1 * next.facing])
                    if alarm > 0.50, nextAlarm < 0.20, next.walking {
                        reliefAge = 0
                        reliefStrength = alarm
                    }
                }
                if next.airborne {
                    lastFallSpeed = max(0, (prior.point.y - next.point.y) / interval)
                    if !prior.airborne {
                        cloth.impulse([-3.5, 5])
                        yarn.impulse([-3.0, 1.3])
                    }
                } else if prior.airborne {
                    landingAge = 0
                    landingForce = min(0.82, 0.32 + lastFallSpeed * 0.004)
                    cloth.impulse([2.5, 10 + landingForce * 9])
                    yarn.impulse([5.6 + landingForce * 3.2, 1.8])
                    if next.walking {
                        reliefAge = 0
                        reliefStrength = max(0.55, min(1, alarm * 1.23))
                    }
                    lastFallSpeed = 0
                }
            }
            elapsed = 0
            self.interval = interval
        } else if !playing || sample?.tick != next.tick {
            rendered = next.point
            from = next.point
            distance = next.walking ? DioramaPuppetGait.distance(forFrame: next.animation) : 0
            renderedDistance = distance
            distanceFrom = distance
            yaw = yawTo
            yawFrom = yawTo
            self.interval = 0
            alarm = nextAlarm
            reliefAge = 1
            reliefStrength = 0
            socialLook = .rest
            landingAge = 1
            lastFallSpeed = 0
            frameFrom = Float(next.animation)
            cloth = DioramaCloth()
            let hairPose = next.walking ? DioramaPuppetGait.motion(distance: distance).hair : 0
            yarn = DioramaYarnMotion(pitch: hairPose)
        }
        sample = next
        advance(0)

        if (targetState == nil) != (state == nil) {
            if state == nil { root.components.remove(InputTargetComponent.self) }
            else { root.components.set(InputTargetComponent(allowedInputTypes: .indirect)) }
        }
        if targetState != state || self.focused != focused || self.confirmed != confirmed {
            targetState = state
            self.focused = focused
            self.confirmed = confirmed
            rebuildFeedback(state, focused: focused, confirmed: confirmed)
        }
    }

    func advance(_ delta: Float) {
        guard let sample else { return }
        elapsed += delta
        let fraction = interval > 0 ? min(1, elapsed / interval) : 1
        rendered = from + (sample.point - from) * fraction
        let previousDistance = renderedDistance
        renderedDistance = distanceFrom + (distance - distanceFrom) * fraction
        let halfCycle = DioramaPuppetGait.cycle / 2
        let footfall = Int(renderedDistance / halfCycle)
        if !reducedEffects, sample.walking, footfall > Int(previousDistance / halfCycle) {
            cloth.impulse([-4.4, 5.4])
            yarn.impulse([6.3, footfall.isMultiple(of: 2) ? -3.8 : 3.8])
        }
        let turn = fraction * fraction * (3 - 2 * fraction)
        yaw = yawFrom + (yawTo - yawFrom) * turn
        let offset = rendered - sample.point
        puppet.position = [offset.x, offset.y, -1.82]
        puppet.orientation = .init(angle: yaw, axis: [0, 1, 0])
        landingAge += delta
        reliefAge += delta

        let gait = DioramaPuppetGait.motion(distance: renderedDistance)
        let walkPhase = renderedDistance / DioramaPuppetGait.cycle * 2 * .pi
        let gesture = sample.gesture
        let frameCount = Float(gesture?.frames ?? 8)
        let frameTo = Float(sample.animation)
        let frameStart = frameFrom > frameTo ? frameFrom.truncatingRemainder(dividingBy: frameCount) - frameCount
            : max(frameTo - 1, frameFrom)
        let frame = frameStart + (frameTo - frameStart) * fraction
        let motion = gesture?.pose(at: frame)
        let phase = frame * 2 * .pi / frameCount
        let digging = gesture == .digging || gesture == .mining
        let drifting = gesture == .falling || gesture == .floating || gesture == .umbrellaopening
        let stepping = gesture == .climbing || gesture == .building || gesture == .swimming || gesture == .exiting
        let landing = reducedEffects ? 0 : landingForce * exp(-landingAge * 11) * sin(landingAge * 29 + 1.08)
        let response = reducedEffects ? 1 : 1 - exp(-delta * (nextAlarm > alarm ? 22 : 9))
        alarm += (nextAlarm - alarm) * response
        let grip = gesture?.tool(at: frame)
        let allowReaction = !reducedEffects && grip == nil
        let reaction = DioramaPuppetReaction.sample(alarm: allowReaction ? alarm : 0, falling: gesture == .falling,
                                                    reliefAge: reliefAge, reliefStrength: allowReaction ? reliefStrength : 0)
        let rise = (sample.walking ? gait.height : motion?.height ?? 0) + reaction.height
        let lean = (sample.walking ? gait.lean : motion?.lean ?? 0) + reaction.lean
        let expressionTick = Float(sample.tick) - (interval > 0 ? 1 - fraction : 0)
        let expressionTime = expressionTick * expressionInterval
        let lookTarget = alarm < 0.44 && !reducedEffects
            ? contact?.pose(for: actorID, facing: sample.facing, time: expressionTime) ?? .rest : .rest
        socialLook = reducedEffects ? .rest : socialLook.interpolated(to: lookTarget, weight: 1 - exp(-delta * 21))
        let roll = (sample.walking ? gait.armSwing * 0.20 : 0) + socialLook.yaw * 0.11
        let expression = DioramaPuppetExpression.sample(id: actorID, time: expressionTime, mood: mood(for: gesture),
                                                        fear: alarm, animated: !reducedEffects, social: socialLook)
        face.apply(expression)
        let stretch = reducedEffects ? 0 : min(0.19, max(-0.24, rise * 0.14 - landing * 0.23 + 0.09 * reaction.release))
        body.position = [(digging ? 0.32 : 0.04) - 0.22 * reaction.brace, 2.48 + rise - landing, 0]
        body.orientation = .init(angle: lean, axis: [0, 0, 1]) * .init(angle: roll, axis: [0, 1, 0])
        body.scale = [1 - stretch * 0.38, 1 + stretch, 1 - stretch * 0.38]
        let nod = reducedEffects ? 0 : (sample.walking ? gait.height * 0.13 : landing * 0.17)
        let look = reducedEffects ? SIMD2<Float>.zero : expressionLook(expression)
        let pitch = -lean * (digging ? 0.25 : 0.76) + nod + look.y + socialLook.nod + 0.17 * reaction.release
        head.orientation = .init(angle: pitch, axis: [0, 0, 1])
            * .init(angle: -roll * 0.86 - look.x + socialLook.yaw, axis: [0, 1, 0])
            * .init(angle: look.x * 0.74, axis: [1, 0, 0])

        for leg in legs {
            var hip = body.position + body.orientation.act(SIMD3(0, 0.12, leg.side * 0.58) * body.scale)
            var stride = leg.side * 0.19
            var lift: Float = 0, pitch: Float = 0
            if sample.walking {
                let foot = leg.side > 0 ? gait.feet.near : gait.feet.far
                stride = foot.offset
                pitch = foot.pitch
                let worldX = rendered.x + stride * cos(yaw)
                let surface = footing?.surface(x: worldX, near: rendered.y)
                if let surface {
                    lift = (surface - rendered.y) / Self.puppetHeight
                        + foot.lift * (1 - 0.23 * reaction.brace) + abs(sin(pitch)) * 0.72
                } else {
                    lift = foot.lift - 0.46
                }
            } else if drifting || gesture == .jumping {
                let split = gesture == .jumping ? 1.25 * sin(phase) : cos(phase) * 0.96
                stride = 0.35 + leg.side * split * (1 - 0.57 * reaction.tuck)
                lift = 0.50 + leg.side * 0.73 * sin(phase) + 0.88 * reaction.tuck
                pitch = 0.16 + leg.side * 0.41 * split - 0.29 * reaction.tuck
            } else if digging {
                stride -= 0.36 + leg.side * 0.47
                hip.x += 0.20
            } else if stepping {
                stride += leg.side * cos(phase) * 1.23
                lift = max(0, sin(phase) * leg.side) * 0.90
            } else if gesture == .splatting {
                stride = leg.side * 1.26
            }
            leg.pose(hip: hip, stride: stride, lift: lift, pitch: pitch)
        }

        let nearBase = sample.walking ? gait.armSwing * 0.95 : motion?.nearArm ?? 0
        let farBase = sample.walking ? -gait.armSwing * 0.95 : motion?.farArm ?? 0
        let nearSwing = nearBase + (1.06 + 0.53 * reaction.tuck - nearBase) * reaction.brace
            + 0.46 * reaction.release
        let farSwing = farBase + (0.79 - 2.25 * reaction.tuck - farBase) * reaction.brace
            - 0.35 * reaction.release
        let flare = (motion?.flare ?? 0.16) + 0.38 * reaction.tuck + 0.49 * reaction.release
        let nearBend = 0.19 + max(0, nearSwing) * 0.33 + 0.41 * reaction.brace - 0.11 * reaction.release
        let farBend = 0.18 + max(0, farSwing) * 0.33 + 0.44 * reaction.brace - 0.10 * reaction.release
        leftArm.shoulder.position.y = 1.96 + reaction.shoulder
        rightArm.shoulder.position.y = 1.96 + reaction.shoulder
        if let grip, grip.kind == .pick {
            poseMining(pitch: grip.pitch - lean)
        } else if let grip, grip.kind == .brick {
            let progress = min(1, max(0, (-grip.pitch - 0.16) / 0.396))
            let centre = SIMD3<Float>(1.55 + progress * 0.19, 1.44 - progress * progress * 0.52, 0)
            poseGrips(near: centre + [0, 0, 0.96], far: centre + [0, 0, -0.96])
        } else {
            leftArm.shoulder.position.x = -0.10
            rightArm.shoulder.position.x = -0.10
            let nearClearance = sample.walking ? gait.feet.near.lift * 0.075 : 0
            let farClearance = sample.walking ? gait.feet.far.lift * 0.075 : 0
            leftArm.pose(swing: nearSwing, flare: -flare - nearClearance, bend: nearBend)
            rightArm.pose(swing: farSwing, flare: flare + farClearance, bend: farBend)
        }
        poseTool(grip, wrist: nearSwing + nearBend, lean: lean)

        if !reducedEffects {
            let horizontalSpeed = interval > 0 ? (sample.point.x - from.x) * sample.facing / interval : 0
            let airLift: Float = sample.airborne ? 70 : 0
            let strideLoad: Float = sample.walking ? sin(2 * walkPhase) * 58 : 0
            cloth.advance(delta, load: [-horizontalSpeed * 0.81 + min(0, motion?.lean ?? 0) * 61, airLift + strideLoad])
            let hairPitch = sample.walking ? gait.hair : lean * 0.60 - (sample.airborne ? 0.13 : 0)
            yarn.advance(delta, pitch: hairPitch)
        } else {
            cloth = DioramaCloth()
            yarn = DioramaYarnMotion()
        }
        if clothSurface?.entity.isEnabled == true { clothSurface?.apply(cloth) }
        poseHair(crest, angles: yarn.crest)
        poseHair(fringe, angles: yarn.fringe)
        poseHair(nape, angles: yarn.nape)
        crest.scale.y = 1 + yarn.crest.x * 0.28
    }

    private func mood(for gesture: DioramaPuppetAction?) -> DioramaPuppetExpression.Mood {
        switch gesture {
        case .digging, .mining, .bashing, .building, .climbing, .swimming: .working
        case .blocking: .watchful
        case .falling, .drowning, .ohno, .splatting: .worried
        case .exiting, .floating, .shrugging: .delighted
        default: reliefAge < 0.82 && reliefStrength > 0 ? .delighted : .curious
        }
    }

    private func expressionLook(_ expression: DioramaPuppetExpression) -> SIMD2<Float> {
        [0.17 * expression.gaze.x, 0.22 * expression.gaze.y - 0.18 * alarm]
    }

    private static func threat(to sample: Sample, footing: DioramaFooting?) -> Float {
        switch sample.gesture {
        case .drowning, .ohno, .splatting: return 1
        case .falling:
            return DioramaPuppetExpression.fearForDrop(footing?.dropDepth(x: sample.point.x, from: sample.point.y),
                                                      falling: true, alreadyFallen: sample.fallDistance)
        default: break
        }
        guard sample.walking, let footing else { return 0 }
        let near = footing.dropDepth(x: sample.point.x + 2 * sample.facing, from: sample.point.y)
        let farther = footing.dropDepth(x: sample.point.x + 5 * sample.facing, from: sample.point.y)
        return max(DioramaPuppetExpression.fearForDrop(near, falling: false),
                   0.62 * DioramaPuppetExpression.fearForDrop(farther, falling: false))
    }

    private func poseMining(pitch: Float) {
        let direction = SIMD3<Float>(-sin(pitch) * 0.88, cos(pitch) * 0.88, -0.46)
        let centre = SIMD3<Float>(1.11 + max(0, -cos(pitch)) * 0.08, 1.55 + cos(pitch) * 0.35, 0)
        poseGrips(near: centre - direction * 0.43, far: centre + direction * 0.43)
    }

    private func poseGrips(near nearTarget: SIMD3<Float>, far farTarget: SIMD3<Float>) {
        leftArm.shoulder.position.x = 0.31
        rightArm.shoulder.position.x = 0.31
        let near = DioramaPuppetReach(toward: nearTarget - leftArm.shoulder.position)
        let far = DioramaPuppetReach(toward: farTarget - rightArm.shoulder.position)
        leftArm.pose(swing: near.swing, flare: near.flare, bend: near.bend)
        rightArm.pose(swing: far.swing, flare: far.flare, bend: far.bend)
    }

    private func poseTool(_ grip: DioramaPuppetAction.Grip?, wrist: Float, lean: Float) {
        if let activeTool, activeTool != grip?.kind { tools[activeTool]?.isEnabled = false }
        activeTool = grip?.kind
        guard let grip else { return }
        let tool: Entity
        if let existing = tools[grip.kind] {
            tool = existing
        } else {
            tool = DioramaPuppetTools.make(grip.kind)
            tools[grip.kind] = tool
            switch grip.kind {
            case .brick, .pick: body.addChild(tool)
            case .canopy: puppet.addChild(tool)
            case .trowel, .mallet: leftArm.grip.addChild(tool)
            }
        }
        tool.isEnabled = true
        switch grip.kind {
        case .pick, .brick:
            let near = leftArm.grip.position(relativeTo: body)
            let far = rightArm.grip.position(relativeTo: body)
            tool.position = (near + far) * 0.5
            if grip.kind == .pick {
                tool.orientation = .init(from: [0, 1, 0], to: simd_normalize(far - near))
            } else {
                tool.orientation = .init(from: [0, 0, 1], to: simd_normalize(near - far))
                    * .init(angle: grip.pitch, axis: [0, 0, 1])
            }
        case .canopy:
            tool.position = leftArm.grip.position(relativeTo: puppet)
            tool.orientation = .init(angle: grip.pitch, axis: [0, 0, 1])
            tool.scale = [grip.deployment, 0.68 + grip.deployment * 0.32, grip.deployment]
        case .trowel, .mallet:
            tool.orientation = .init(angle: grip.pitch - wrist - lean, axis: [0, 0, 1])
        }
    }

    private func poseHair(_ section: Entity, angles: SIMD2<Float>) {
        section.orientation = .init(angle: angles.x, axis: [0, 0, 1])
            * .init(angle: angles.y, axis: [1, 0, 0])
    }

    private func rebuildFeedback(_ state: MobileAssignmentState?, focused: Bool, confirmed: Bool) {
        feedback.children.removeAll()
        if confirmed {
            let tick = mark([3.5, 0.62, 0.62], .systemGreen)
            tick.position.y = 5.5
            feedback.addChild(tick)
            return
        }
        guard let state else { return }
        let color: UIColor = state == .eligible ? .systemGreen : state == .alreadyAssigned ? .systemOrange : .systemYellow
        // Corner brackets for eligible, a centre dash for unavailable, and a bar for already assigned.
        let size: Float = focused ? 0.52 : 0.29
        if state == .eligible || focused {
            for x: Float in [-3.4, 3.4] {
                for y: Float in [-5, 5] {
                    let horizontal = mark([1.1, size, size], color)
                    horizontal.position = [x * 0.88, y, 0]
                    feedback.addChild(horizontal)
                    let vertical = mark([size, 1.1, size], color)
                    vertical.position = [x, y * 0.92, 0]
                    feedback.addChild(vertical)
                }
            }
        } else {
            let status = mark([state == .alreadyAssigned ? 3.1 : 1.5, size, size], color)
            status.position.y = state == .alreadyAssigned ? 4.4 : -4.4
            feedback.addChild(status)
        }
    }

    private func mark(_ size: SIMD3<Float>, _ color: UIColor) -> ModelEntity {
        ModelEntity(mesh: .generateBox(size: size), materials: [UnlitMaterial(color: color)])
    }

}
