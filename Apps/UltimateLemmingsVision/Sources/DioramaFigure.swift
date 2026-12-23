import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaFigure {
    let root = Entity()
    private let puppet = Entity()
    private let body = Entity()
    private let head: Entity
    private let face = DioramaPuppetFace()
    private let actorID: Int
    private let lemmix: Bool
    private let personality: DioramaPuppetPersonality
    private let crest = Entity()
    private let fringe = Entity()
    private let nape = Entity()
    private let coat: ModelEntity
    private var passivePack: Entity?
    private var passivePackShell: ModelEntity?
    private var passivePackPanels: [ModelEntity] = []
    private var passivePackColours: [UInt32] = []
    private let seams: ModelEntity?
    private var clothSurface: DioramaClothSurface?
    private let leftArm = DioramaPuppetSculpt.Sleeve()
    private let rightArm = DioramaPuppetSculpt.Sleeve()
    private let legs: [Leg]
    private var tools: [DioramaPuppetAction.Tool: Entity] = [:]
    private var activeTool: DioramaPuppetAction.Tool?
    private var fuseLabel: DioramaFuseLabel?
    private var braceFrom: MobileDioramaCharge.Brace?
    private var jumpFrom: MobileDioramaJump?
    private var skillRig: DioramaSkillRig?
    private var skillFrom: DioramaSkillPose?
    private var flightRig: DioramaFlightRig?
    private var flightFrom: MobileDioramaFlight?
    private var canopyRig: DioramaCanopyRig?
    private var canopyFrom: MobileDioramaCanopy?
    private var rideRig: DioramaRideRig?
    private var rideFrameFrom: Int?
    private var terrainWorkRig: DioramaTerrainWorkRig?
    private var chroniclesRig: DioramaChroniclesRig?
    private var watercraftRig: DioramaWatercraftRig?
    private var magnets: [Entity]?
    private var surfaceShape: SurfaceShape?
    private var magneticAngleFrom: Float?
    private var wrench: Entity?
    private var heldClod: ModelEntity?
    private let feedback = Entity()
    private var targetState: MobileAssignmentState?
    private var focused = false
    private var confirmed = false
    private var confirmationAge: Float = 0
    private var cloth = DioramaCloth()
    private var yarn = DioramaYarnMotion()
    private var frameFrom = 0
    private var footing: DioramaFooting?
    private var exitRoute: ExitRoute?
    private var aisleDepth: Float = 0
    private var targetAisleDepth: Float = 0
    private var diggerFrameOffset: Float = 0
    private var sample: Sample?
    private var from = SIMD2<Float>.zero
    private var rendered = SIMD2<Float>.zero
    private var distance: Float = 0
    private var renderedDistance: Float = 0
    private var distanceFrom: Float = 0
    private var yaw: Float = 0
    private var yawFrom: Float = 0
    private var yawTo: Float = 0
    private var blendsTick = false
    private var landingAge: Float = 1
    private var landingForce: Float = 0
    private var lastFallSpeed: Float = 0
    private var reducedEffects = false
    private var playing = false
    private var expressionInterval: Float = 0
    private var alarm: Float = 0
    private var nextAlarm: Float = 0
    private var reliefAge: Float = 1
    private var reliefStrength: Float = 0
    private var contact: DioramaPuppetCompany.Contact?
    private var socialLook = DioramaPuppetCompany.Look.rest

    struct ExitRoute {
        let centre: SIMD2<Float>
        let bend: Float
    }

    private struct SurfaceShape: Equatable {
        let angle: Float
        let offset: SIMD2<Float>
        let depth: Float
    }

    private struct StepSupports: Equatable {
        let leading: SIMD2<Float>?
        let trailing: SIMD2<Float>?
    }

    private static let hitVolume = ShapeResource.generateBox(size: [12, 13, 7])
    private static let hitCentre = SIMD3<Float>(0, 5.25, 2)
    private static let uprightHit = hitVolume.offsetBy(translation: hitCentre)

    private struct Sample: Equatable {
        let tick: Int
        let point: SIMD2<Float>
        let facing: Float
        let action: String
        let animation: Int
        let fallDistance: Int
        let exitFrames: Int
        let gesture: DioramaPuppetAction?
        let skill: MobileDioramaSkill?
        let toolOutlet: SIMD3<Float>?
        let laser: DioramaLaserMount?
        let flight: MobileDioramaFlight?
        let canopy: MobileDioramaCanopy?
        let gust: SIMD2<Float>
        let chroniclesTool: MobileDioramaChroniclesTool?
        let terrainContact: LemmingTerrainContact?
        let terrainOffset: SIMD2<Float>?
        let hazardContact: LemmingHazardContact?
        let drowningSurface: Float?
        let drowningFrames: Float
        let classicDrowning: Bool
        let watercraft: MobileDioramaWatercraft?
        let waterline: Float?
        let warp: MobileDioramaWarpTransit?
        let warpReleaseTick: Int?
        let disarming: MobileDioramaDisarming?
        let launch: MobileDioramaLaunch?
        let valve: DioramaMechanismRig.ValveGrip?
        let vault: MobileDioramaVault?
        let poleGrip: SIMD3<Float>?
        let magnoBoots: MobileDioramaMagnoBoots?
        let magneticAnchor: SIMD2<Float>?
        let traversal: DioramaTraversalRig?
        let ride: MobileDioramaRide?
        let terrainWork: DioramaTerrainWorkMotion.Track?
        let dance: MobileDioramaDance?
        let dancePartnerX: Float?
        let charge: MobileDioramaCharge?
        let jump: MobileDioramaJump?
        let step: StepSupports?
        let blocker: MobileDioramaBlocker?
        let isNeutral: Bool
        let isZombie: Bool
        let identityCue: NeoLemmixIdentityCue?

        var walking: Bool { laser == nil && !canopyLanded && DioramaPuppetAction.usesGait(action) }
        var canopyLanded: Bool { canopy?.phase == .touchdown }
        var hasGait: Bool { walking || skill?.movingThrow == true }
        var blockerTurn: LemmingBlockerContact? {
            guard let turn = blocker?.turn, Float(turn.facing) == facing else { return nil }
            return turn
        }
        var runsWithPole: Bool {
            guard let vault else { return false }
            return vault.phase == .carrying || (vault.phase == .planting && vault.frame <= 24)
        }
        var visualFacing: Float {
            laser?.facing ?? skill?.bowFacesLeft.map { $0 ? -1 : 1 } ?? chroniclesTool?.releaseFacing
                ?? terrainContact.map { Float($0.facing) } ?? facing
        }
        var isWarping: Bool { warp != nil || action == "teleporting" || warpReleaseTick == tick }

        var airborne: Bool {
            if let flight { return flight.phase == .flying }
            if let canopy { return canopy.phase != .touchdown }
            if let jump {
                if case .airborne = jump { return true }
                return false
            }
            return switch gesture {
            case .falling, .floating, .umbrellaopening, .jumping, .soaring: true
            default: false
            }
        }

        var canLand: Bool {
            if let ride { return ride.support != nil }
            if jump != nil && !airborne { return true }
            if walking || canopyLanded || flight?.phase == .recovering { return true }
            return switch gesture {
            case .blocking, .shrugging, .sliding, .bracing: true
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
        init(side: Float, lemmix: Bool) {
            self.side = side
            let cloth = lemmix ? DioramaPuppetSculpt.lemmixTrousers : DioramaPuppetSculpt.trousers
            thigh = DioramaCraft.form(DioramaPuppetSculpt.legMesh, cloth)
            shin = DioramaCraft.form(DioramaPuppetSculpt.legMesh, cloth)
            boot = DioramaPuppetSculpt.boot()
            boot.name = side > 0 ? "near-boot" : "far-boot"
        }

        @MainActor
        func attach(to parent: Entity) {
            parent.addChild(thigh)
            parent.addChild(shin)
            parent.addChild(boot)
        }

        @MainActor
        func pose(hip: SIMD3<Float>, stride: Float, lift: Float, pitch: Float, spread: Float) {
            pose(hip: hip, centre: [stride, 0.64 + lift, side * spread], pitch: pitch)
        }

        @MainActor
        func pose(hip: SIMD3<Float>, centre: SIMD3<Float>, pitch: Float) {
            boot.position = centre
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

    init(id: Int, lemmix: Bool = false) {
        actorID = id
        self.lemmix = lemmix
        personality = DioramaPuppetPersonality(id: id)
        root.name = "actor-\(id)"
        head = DioramaPuppetSculpt.headEntity(crest: crest, fringe: fringe, nape: nape, lemmix: lemmix)
        let cloth = lemmix ? DioramaPuppetSculpt.lemmixCoat : DioramaCraft.twill
        coat = DioramaCraft.form(DioramaPuppetSculpt.coat, cloth)
        seams = DioramaPuppetSculpt.stitches()
        legs = [-1, 1].map { Leg(side: $0, lemmix: lemmix) }

        root.addChild(puppet)
        puppet.name = "actor-puppet"
        puppet.position.z = -1.82
        puppet.addChild(body)
        body.name = "actor-body"
        body.addChild(coat)
        if lemmix { body.addChild(DioramaPuppetSculpt.lemmixScarf()) }
        if let seams { body.addChild(seams) }
        head.position = [0.08, 2.38, 0]
        head.name = "actor-head"
        head.addChild(face.entity)
        body.addChild(head)
        leftArm.shoulder.position = [-0.10, 1.96, 1.02]
        rightArm.shoulder.position = [-0.10, 1.96, -1.02]
        leftArm.grip.name = "left-grip"
        rightArm.grip.name = "right-grip"
        body.addChild(leftArm.shoulder)
        body.addChild(rightArm.shoulder)
        leftArm.setCloth(cloth)
        rightArm.setCloth(cloth)
        for leg in legs { leg.attach(to: puppet) }

        root.components.set(CollisionComponent(shapes: [Self.uprightHit]))
        root.components.set(HoverEffectComponent(.spotlight(.init(
            color: UIColor(red: 1, green: 0.91, blue: 0.70, alpha: 1), strength: 0.80))))
        feedback.position = [0, 5, 2.8]
        feedback.isEnabled = false
        root.addChild(feedback)
    }

    private static let packMesh = MeshResource.generateBox(size: [0.74, 1.32, 1.48], cornerRadius: 0.25)
    private static let packPanelMesh = MeshResource.generateBox(size: [0.33, 0.17, 1.51], cornerRadius: 0.057)
    private static let packStrapMesh = MeshResource.generateBox(size: [1.66, 0.13, 0.22], cornerRadius: 0.06)
    private static let packShell = DioramaCraft.finish(UIColor(red: 0.27, green: 0.18, blue: 0.13, alpha: 1), roughness: 0.94)

    private func updatePassivePack(colours: [UInt32]) {
        guard passivePackColours != colours else { return }
        passivePackColours = colours
        guard !colours.isEmpty else {
            passivePack?.isEnabled = false
            return
        }
        let pack: Entity
        if let passivePack {
            pack = passivePack
        } else {
            pack = Entity()
            pack.name = "permanent-skill-backpack"
            pack.position = [-1.44, 1.86, 0]
            let shell = DioramaCraft.form(Self.packMesh, Self.packShell)
            pack.addChild(shell)
            passivePackShell = shell
            for side: Float in [-1, 1] {
                let strap = DioramaCraft.form(Self.packStrapMesh, Self.packShell, at: [0.51, 0.55, side * 0.63])
                strap.orientation = .init(angle: -0.11, axis: [0, 0, 1])
                pack.addChild(strap)
            }
            body.addChild(pack)
            passivePack = pack
        }
        pack.isEnabled = true
        // Reuse the actor's panels on rewind, subsequent assignments and model reuse.
        while passivePackPanels.count < colours.count {
            let panel = DioramaCraft.form(Self.packPanelMesh, Self.packShell)
            pack.addChild(panel)
            passivePackPanels.append(panel)
        }
        let spacing = 1.06 / Float(colours.count)
        for (index, panel) in passivePackPanels.enumerated() {
            panel.isEnabled = index < colours.count
            guard panel.isEnabled else { continue }
            let rgb = colours[index]
            let color = UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                                green: CGFloat((rgb >> 8) & 255) / 255,
                                blue: CGFloat(rgb & 255) / 255, alpha: 1)
            let material = DioramaCraft.finish(color, roughness: 0.86)
            panel.model?.materials = [material]
            if colours.count == 1 { passivePackShell?.model?.materials = [material] }
            panel.position = [-0.23, (Float(colours.count - 1) * 0.5 - Float(index)) * spacing, 0]
            panel.scale.y = (spacing - 0.035) / 0.17
        }
        if colours.count > 1 { passivePackShell?.model?.materials = [Self.packShell] }
    }

    func update(_ actor: MobileDioramaActor, x: Int, y: Int, tick: Int, interval: Float, playing: Bool, fraction: Float,
                footing: DioramaFooting?, exitRoute: ExitRoute?, diggerFrameOffset: Float,
                terrainEngine: DioramaTerrainWorkMotion.Engine?, terrainContact: LemmingTerrainContact?,
                hazardContact: LemmingHazardContact?, drowningSurfaceY: Int? = nil,
                warpReleaseTick: Int?, valve: DioramaMechanismRig.ValveGrip?,
                poleGrip: SIMD3<Float>?, gust: SIMD2<Float>,
                state: MobileAssignmentState?,
                focused: Bool, confirmed: Bool, reducedEffects: Bool, contact: DioramaPuppetCompany.Contact?,
                aisleDepth: Float, detailed: Bool, simulateCloth: Bool) {
        updatePassivePack(colours: actor.passivePackColours)
        self.footing = footing
        self.diggerFrameOffset = diggerFrameOffset
        let motionSettingChanged = self.reducedEffects != reducedEffects
        self.reducedEffects = reducedEffects
        self.playing = playing
        self.contact = contact
        targetAisleDepth = reducedEffects ? 0 : aisleDepth
        if !playing || motionSettingChanged || sample.map({ !(0...1).contains(tick - $0.tick) }) != false {
            self.aisleDepth = targetAisleDepth
        }
        expressionInterval = interval
        let terrainStroke = Self.workContact(terrainContact, during: actor.action)
        let action = terrainStroke?.action ?? actor.action
        let work: DioramaTerrainWorkMotion.Track? = terrainEngine.flatMap { engine in
            DioramaTerrainWorkMotion.Action(rawValue: action.lowercased()).map { .init($0, engine: engine) }
        }
        let outlet: SIMD3<Float>? = if case let .stream(point) = actor.skill?.heldEquipment?.output {
            [Float(point.x) - Float(x), Float(y) - Float(point.y), DioramaEquipmentRig.outputDepth]
        } else { nil }
        let laser = actor.skill?.heldEquipment?.laser.map { DioramaLaserMount($0, left: x, top: y) }
        let step: StepSupports? = if case let .stepUp(leading, trailing) = actor.jump {
            .init(leading: leading.map { [Float($0.x) - Float(x), Float(y) - Float($0.y)] },
                  trailing: trailing.map { [Float($0.x) - Float(x), Float(y) - Float($0.y)] })
        } else { nil }
        let next = Sample(tick: tick, point: [Float(actor.foot.x) - Float(x), Float(y) - Float(actor.foot.y)],
                          facing: actor.direction < 0 ? -1 : 1, action: action.lowercased(),
                          animation: terrainStroke?.frame ?? actor.animationFrame,
                          fallDistance: actor.fallDistance, exitFrames: actor.exitFrames,
                          gesture: DioramaPuppetAction.resolve(action), skill: actor.skill, toolOutlet: outlet, laser: laser,
                          flight: actor.flight, canopy: actor.canopy, gust: gust,
                          chroniclesTool: actor.chroniclesTool, terrainContact: terrainStroke,
                          terrainOffset: terrainStroke.map {
                              [Float(Double($0.x) + 0.5 - actor.foot.x), Float(actor.foot.y - Double($0.y))]
                          }, hazardContact: hazardContact,
                          drowningSurface: drowningSurfaceY.map { Float(y - $0) },
                          drowningFrames: terrainEngine == nil ? 3 * Float(Lemmings3Runtime.ticksPerSecond) : 16,
                          classicDrowning: terrainEngine == .classic,
                          watercraft: actor.watercraft, waterline: actor.watercraft.map { Float(y) - Float($0.surfaceY) },
                          warp: actor.warp, warpReleaseTick: warpReleaseTick, disarming: actor.disarming,
                          launch: actor.launch, valve: valve, vault: actor.vault, poleGrip: poleGrip,
                          magnoBoots: actor.magnoBoots, magneticAnchor: actor.magnoBoots.map {
                              [Float($0.contact.x) - Float(x), Float(y) - Float($0.contact.y)]
                          }, traversal: actor.traversal.map {
                              DioramaTraversalRig($0, foot: actor.foot, facing: actor.direction < 0 ? -1 : 1)
                          }, ride: actor.ride, terrainWork: work, dance: actor.dance,
                          dancePartnerX: actor.dance?.partner.map { Float($0.foot.x - actor.foot.x) },
                          charge: actor.charge, jump: actor.jump, step: step, blocker: actor.blocker, isNeutral: actor.isNeutral,
                          isZombie: actor.isZombie, identityCue: actor.identityCue)
        let continuingExit = sample.map { $0.gesture == .exiting && (0...1).contains(tick - $0.tick) } ?? false
        self.exitRoute = exitRoute ?? (next.gesture == .exiting && continuingExit ? self.exitRoute : nil)
        nextAlarm = Self.threat(to: next, footing: footing)
        root.position = [next.point.x, next.point.y, 0.8]
        fitSurfacePose(to: next)
        magneticAngleFrom = nil
        if playing, !reducedEffects, !motionSettingChanged, let previous = sample,
           next.tick == previous.tick + 1, let boots = next.magnoBoots, let prior = previous.magnoBoots,
           boots.contact == prior.contact, boots.orientation != prior.orientation {
            magneticAngleFrom = DioramaMagnoMotion.angle(for: prior.orientation)
        }

        let uniform = next.isZombie ? DioramaCraft.zombieTwill : next.isNeutral ? DioramaCraft.neutralTwill
            : lemmix ? DioramaPuppetSculpt.lemmixCoat : DioramaCraft.twill
        let changedComplexion = (sample?.isZombie ?? false) != next.isZombie
        if sample?.isNeutral != next.isNeutral || changedComplexion {
            coat.model?.materials = [uniform]
            leftArm.setCloth(uniform)
            rightArm.setCloth(uniform)
            clothSurface?.entity.model?.materials = [uniform, DioramaPuppetSculpt.thread]
        }
        if changedComplexion {
            DioramaPuppetSculpt.setComplexion(on: head, zombie: next.isZombie)
            leftArm.setComplexion(zombie: next.isZombie)
            rightArm.setComplexion(zombie: next.isZombie)
            socialLook = .rest
        }
        if simulateCloth, clothSurface == nil, let surface = try? DioramaClothSurface(material: uniform) {
            body.addChild(surface.entity)
            clothSurface = surface
        }
        clothSurface?.entity.isEnabled = simulateCloth
        let animatedCoat = clothSurface?.entity.isEnabled == true
        coat.isEnabled = !animatedCoat
        seams?.isEnabled = detailed && !animatedCoat

        let classicDig = next.gesture == .digging && next.chroniclesTool?.work == nil
        let targetYaw: Float = next.gesture == .blocking ? DioramaBlockerMotion.heading
            : (classicDig ? DioramaDiggerStroke.yaw : (next.visualFacing < 0 ? .pi : 0))
        if playing, !motionSettingChanged, let prior = sample,
           DioramaTickMotion.canBlend(fromTick: prior.tick, toTick: next.tick, from: prior.point, to: next.point,
                                      isWarp: prior.isWarping || next.isWarping) {
            let support = prior.airborne && next.canLand ? footing?.surface(x: next.point.x, near: next.point.y) : nil
            let landed = support.map { abs($0 - next.point.y) <= 1 } ?? false
            let blastTakeoff = prior.charge?.brace?.kind == .blastBomber && next.action == "tumbling"
            let jumped = next.jump != nil && next.airborne && !prior.airborne
            let launched = (prior.action == "cannonloading" && next.action == "cannonflying")
                || (prior.action == "catapultloading" && next.action == "tumbling")
                || (prior.flight?.phase == .preparing && next.flight?.phase == .flying)
                || next.launch?.age == 0 || blastTakeoff || jumped
            let equipmentEnded = (prior.flight != nil && next.flight == nil)
                || (prior.canopy != nil && !prior.canopyLanded && next.canopy == nil)
                || (prior.watercraft != nil && next.watercraft == nil)
                || (prior.ride?.boards != nil && next.ride?.boards == nil)
            let hitHazard = next.hazardContact?.tick == tick
            let hitTerrain = terrainStroke != nil || next.chroniclesTool?.work?.contact != nil
            let hitBlocker = next.blockerTurn?.tick == tick
            let fixedTraversal = next.traversal?.keepsFootPoint == true || prior.traversal?.keepsFootPoint == true
            let rideTakeoff = prior.ride?.support != nil && next.ride?.phase == .airborne
            let rideContact = next.ride?.contact?.tick == tick
            let changedStep = (prior.step == nil) != (next.step == nil)
            let holdsContact = hitTerrain || hitHazard || hitBlocker || landed || launched || equipmentEnded || valve != nil
                || next.laser != nil || next.canopyLanded || next.identityCue?.tick == tick
                || poleGrip != nil || next.vault?.release?.tick == tick || next.magnoBoots != nil || prior.magnoBoots != nil
                || fixedTraversal || rideTakeoff || rideContact || changedStep
                || (next.gesture == .exiting && prior.gesture != .exiting)
            from = holdsContact ? next.point : prior.point
            let locksFacing = next.skill?.bowFacesLeft != nil || next.skill?.heldEquipment != nil
                || next.chroniclesTool?.releaseFacing != nil
            let switchesAimSide = locksFacing && next.visualFacing != prior.visualFacing
            yawFrom = hitTerrain || hitHazard || hitBlocker || reducedEffects || switchesAimSide || fixedTraversal || next.laser != nil
                || next.ride?.support != nil || next.gesture == .blocking ? targetYaw : yawTo
            let heading = targetYaw - yawFrom
            yawTo = yawFrom + atan2(sin(heading), cos(heading))
            distanceFrom = distance
            let travel = (next.point.x - prior.point.x) * next.facing
            let continuousGait = next.hasGait && prior.hasGait && next.facing == prior.facing
            if continuousGait {
                distance += max(0, travel)
            } else if next.hasGait && !prior.hasGait {
                distance = DioramaPuppetGait.distance(forFrame: next.animation)
                distanceFrom = distance
            }
            if !holdsContact, !switchesAimSide, let current = next.skill, let previous = prior.skill,
               current.blends(from: previous) {
                skillFrom = previous.pose(reducedMotion: reducedEffects)
            } else if !holdsContact, let current = next.chroniclesTool?.work, let previous = prior.chroniclesTool?.work,
                      current.tool == previous.tool && current.direction == previous.direction {
                skillFrom = prior.chroniclesTool?.pose(reducedMotion: reducedEffects)
            } else {
                skillFrom = nil
            }
            if !holdsContact, let current = next.flight, let previous = prior.flight,
               current.kind == previous.kind, current.phase == previous.phase {
                flightFrom = previous
            } else {
                flightFrom = nil
            }
            if !holdsContact, let current = next.canopy, let previous = prior.canopy,
               current.kind == previous.kind, !prior.canopyLanded {
                canopyFrom = previous
            } else {
                canopyFrom = nil
            }
            if !holdsContact, prior.facing == next.facing, let current = next.ride, let previous = prior.ride,
               current.kind == .roller, current.mode == previous.mode {
                rideFrameFrom = previous.frame
            } else {
                rideFrameFrom = nil
            }
            braceFrom = holdsContact ? nil : prior.charge?.brace
            jumpFrom = holdsContact ? nil : prior.jump
            frameFrom = prior.action == next.action && !holdsContact ? prior.animation : next.animation
            if !reducedEffects {
                if prior.facing != next.facing {
                    let airReversal = hitBlocker && next.airborne
                    cloth.impulse(airReversal ? [-9.2, 7.3] : [-8, 3])
                    yarn.impulse([airReversal ? -8.6 : -6.9, (airReversal ? 8.1 : 6.2) * next.facing])
                    if alarm > 0.50, nextAlarm < 0.20, next.walking {
                        reliefAge = 0
                        reliefStrength = alarm
                    }
                }
                if next.launch?.age == 0 || next.vault?.release?.tick == tick || blastTakeoff {
                    cloth.impulse([-4.8, 8.2])
                    yarn.impulse([7.0, 4.4 * next.facing])
                }
                if let equipment = next.skill?.heldEquipment, equipment.output == .shot(age: 0) {
                    let lift: Float = equipment.kind == .mortar ? 6.1 : 3.9
                    cloth.impulse([-6.2, lift])
                    yarn.impulse([-4.8, lift * next.facing])
                }
                if next.dance?.age == 0, prior.dance == nil {
                    cloth.impulse([-2.4, 3.6])
                    yarn.impulse([3.2, 2.1 * next.facing])
                }
                if rideTakeoff || rideContact {
                    cloth.impulse([-6.0, rideTakeoff ? 6.0 : 12.1])
                    yarn.impulse([7.0, 2.6 * next.facing])
                }
                if fixedTraversal && next.traversal?.mode != prior.traversal?.mode {
                    cloth.impulse([-3.2, 5.1])
                    yarn.impulse([4.8, 1.7 * next.facing])
                }
                if next.canopyLanded {
                    landingAge = 1
                    lastFallSpeed = 0
                    cloth.impulse([1.8, 4.8])
                    yarn.impulse([3.1, 1.5])
                } else if next.airborne {
                    lastFallSpeed = max(0, (prior.point.y - next.point.y) / interval)
                    if !prior.airborne {
                        cloth.impulse([-3.5, jumped ? 8.2 : 5])
                        yarn.impulse([-4.2, jumped ? 4.6 : 1.8])
                    }
                    if let canopy = next.canopy, canopy.descent < 0, (prior.canopy?.descent ?? 0) >= 0 {
                        cloth.impulse([-3.6, 9.4])
                        yarn.impulse([-6.4, 3.3 * next.facing])
                    }
                } else if landed {
                    landingAge = 0
                    let speed = max(lastFallSpeed, (prior.point.y - next.point.y) / interval)
                    landingForce = min(1.28, 0.38 + speed * 0.006)
                    cloth.impulse(SIMD2(2.5, 10 + landingForce * 9) * personality.coatSwing)
                    yarn.impulse(SIMD2(8.3 + landingForce * 4.6, 3.1) * personality.bounce)
                    reliefAge = 0
                    reliefStrength = max(0.55, min(1, alarm * 1.23))
                    lastFallSpeed = 0
                }
                if next.chroniclesTool?.work?.contact != nil {
                    cloth.impulse([-3.2, 3.5])
                    yarn.impulse([4.1, 2.8])
                } else if hitTerrain, next.gesture == .digging {
                    cloth.impulse([-4, 5])
                    let side = DioramaDiggerStroke.releaseSide(frame: next.animation - Int(diggerFrameOffset)) ?? 0
                    yarn.impulse([5.8, side * 6.4])
                }
                if next.gesture == .exiting, prior.animation < max(1, next.exitFrames / 4),
                   next.animation >= max(1, next.exitFrames / 4) {
                    cloth.impulse([-7, 8])
                    yarn.impulse([-6.2, 0])
                }
            }
            blendsTick = true
        } else if !playing || sample != next || motionSettingChanged {
            rendered = next.point
            from = next.point
            distance = next.hasGait ? DioramaPuppetGait.distance(forFrame: next.animation) : 0
            renderedDistance = distance
            distanceFrom = distance
            yaw = targetYaw
            yawFrom = targetYaw
            yawTo = targetYaw
            blendsTick = false
            alarm = nextAlarm
            reliefAge = 1
            reliefStrength = 0
            socialLook = .rest
            landingAge = 1
            lastFallSpeed = 0
            frameFrom = next.animation
            skillFrom = nil
            flightFrom = nil
            canopyFrom = nil
            rideFrameFrom = nil
            braceFrom = nil
            jumpFrom = nil
            cloth = DioramaCloth()
            let hairPose = next.walking ? DioramaPuppetGait.motion(distance: distance).hair : 0
            yarn = DioramaYarnMotion(pitch: hairPose)
        }
        sample = next
        advance(0, fraction: fraction)

        if (targetState == nil) != (state == nil) {
            if state == nil { root.components.remove(InputTargetComponent.self) }
            else { root.components.set(InputTargetComponent(allowedInputTypes: .indirect)) }
        }
        if targetState != state || self.focused != focused || self.confirmed != confirmed {
            targetState = state
            self.focused = focused
            if confirmed && !self.confirmed { confirmationAge = 0 }
            self.confirmed = confirmed
            rebuildFeedback(state, cue: .resolve(focused: focused, confirmed: confirmed))
        }
    }

    private func fitSurfacePose(to sample: Sample) {
        let mounted = sample.magnoBoots != nil
        if mounted, magnets == nil {
            magnets = legs.map { leg in
                let shoe = DioramaMagnoBootModel.prototype.clone(recursive: true)
                shoe.name = leg.side > 0 ? "magno-near-boot" : "magno-far-boot"
                leg.boot.addChild(shoe)
                return shoe
            }
        }
        for magnet in magnets ?? [] { magnet.isEnabled = mounted }
        let magnetic = sample.magnoBoots.flatMap { boots in
            sample.magneticAnchor.map {
                SurfaceShape(angle: DioramaMagnoMotion.angle(for: boots.orientation), offset: $0 - sample.point, depth: 0)
            }
        }
        let traversal = sample.traversal.map { traversal in
            let pose = traversal.motion(fraction: 0, reducedMotion: true)
            return SurfaceShape(angle: 0, offset: traversal.offset(pose: pose) ?? .zero, depth: -1.6)
        }
        let ride = sample.ride.map { _ in SurfaceShape(angle: 0, offset: .zero, depth: -1.6) }
        let placement = magnetic ?? traversal ?? ride
        feedback.position = [traversal?.offset.x ?? 0, 5 + (traversal?.offset.y ?? 0), 2.8]
        guard placement != surfaceShape else { return }
        surfaceShape = placement
        let shape: ShapeResource
        if let placement {
            let rotation = simd_quatf(angle: placement.angle, axis: [0, 0, 1])
            let centre = rotation.act(Self.hitCentre) + [placement.offset.x, placement.offset.y, placement.depth]
            shape = Self.hitVolume.offsetBy(rotation: rotation, translation: centre)
        } else { shape = Self.uprightHit }
        root.components.set(CollisionComponent(shapes: [shape]))
    }

    /// The 2D death is a finite sequence, not a locomotion loop: break the
    /// surface, alternate the reaching hands, then sink entirely. Native frames
    /// drive the pose so pauses, scrubbing and a NeoLemmix swimmer rescue agree.
    private struct DrowningPose {
        let sink: Float
        let lean: Float
        let roll: Float
        let lookUp: Float
        let opacity: Float
        let near: SIMD3<Float>
        let far: SIMD3<Float>
        let kick: Float
        let fear: Float

        // DOS MAIN.DAT uses a sixteen-frame neutral silhouette. First the head
        // dips, then the first hand surfaces (5–7), the opposite one (10–11),
        // and the head bobs up once more (12–13) before the final small reach.
        private static let classic: [(depth: Float, first: Float, second: Float)] = [
            (0.53, 0.06, 0.06), (1.55, 0.21, 0.24), (2.37, 0.36, 0.39), (3.36, 0.24, 0.28),
            (3.83, 0.54, 0.06), (3.26, 1.00, 0.00), (2.84, 0.94, 0.08), (3.12, 0.62, 0.08),
            (3.64, 0.25, 0.10), (4.13, 0.06, 0.40), (3.54, 0.04, 1.00), (3.05, 0.08, 0.79),
            (2.42, 0.23, 0.30), (2.71, 0.23, 0.10), (4.60, 0.62, 0.01), (9.67, 0.04, 0.01)
        ]

        init(frame: Float, frames: Float, classic: Bool, reducedMotion: Bool) {
            func unit(_ value: Float) -> Float { min(1, max(0, value)) }
            func ease(_ value: Float) -> Float {
                let t = unit(value)
                return t * t * (3 - 2 * t)
            }
            let p = unit(frame / max(1, frames - 1))
            if classic {
                let elapsed = p * 15
                let lead = min(15, Int(elapsed)), trail = min(15, lead + 1)
                let amount = ease(elapsed - Float(lead))
                let a = Self.classic[lead], b = Self.classic[trail]
                let first = a.first + (b.first - a.first) * amount
                let second = a.second + (b.second - a.second) * amount
                let twist = (first - second) * (reducedMotion ? 0.09 : 0.31)
                sink = a.depth + (b.depth - a.depth) * amount
                lean = -0.16 - 0.13 * max(first, second) + 0.30 * ease((p - 0.90) / 0.10)
                roll = twist
                lookUp = 0.33 + 0.19 * max(first, second)
                opacity = 1 - ease((p - 0.94) / 0.06)
                near = [0.72 + 0.42 * first, 1.18 + 3.17 * first, 1.16 + 1.24 * first]
                far = [0.72 + 0.42 * second, 1.18 + 3.17 * second, -1.16 - 1.24 * second]
                kick = twist * 2.2
                fear = p < 0.94 ? 0.91 : 0.44
                return
            }
            let entry = ease(p / 0.10)
            let submerge = ease((p - 0.68) / 0.32)
            let reach = 1 - ease((p - 0.66) / 0.26)
            let wave = reducedMotion ? 0 : sin(p * 6.8 * .pi - 0.35) * reach
            let bob = reducedMotion ? 0 : (0.55 * sin(p * 5.3 * .pi) + 0.32 * cos(p * 9.1 * .pi)) * entry * reach
            // Hold the face and shoulders out of the water during the struggle.
            // The last push trails down past the lowest rendered water surface.
            sink = 0.53 + 1.54 * entry + 7.60 * submerge + bob
            lean = -0.30 * entry + 0.38 * submerge + 0.24 * wave
            roll = 0.31 * wave
            lookUp = 0.46 * entry * reach
            opacity = 1 - ease((p - 0.91) / 0.09)
            near = [0.66 + 0.34 * reach - 0.81 * wave, 1.27 + 2.54 * reach + 1.02 * wave, 1.44 + 0.94 * reach + 0.40 * wave]
            far = [0.64 + 0.35 * reach + 0.81 * wave, 1.23 + 2.48 * reach - 1.08 * wave, -1.45 - 0.94 * reach + 0.40 * wave]
            kick = wave
            fear = p < 0.85 ? 0.88 : 0.44
        }
    }

    private static func workContact(_ contact: LemmingTerrainContact?, during action: String) -> LemmingTerrainContact? {
        guard let contact else { return nil }
        switch DioramaPuppetAction.resolve(action) {
        case .exiting, .drowning, .splatting, .vaporizing, .ohno, .blocking: return nil
        default: break
        }
        guard action != "teleporting" else { return nil }
        return switch DioramaPuppetAction.resolve(contact.action) {
        case .digging, .bashing, .mining, .building, .cutting, .placing, .operating: contact
        default: nil
        }
    }

    func advanceConfirmation(_ elapsed: Float) {
        guard confirmed, feedback.isEnabled else { return }
        confirmationAge += elapsed
        if confirmationAge >= 0.24 { feedback.isEnabled = false }
    }

    func advance(_ delta: Float, fraction tickFraction: Float) {
        guard let sample else { return }
        let fraction: Float = blendsTick ? tickFraction : 1
        rendered = from + (sample.point - from) * fraction
        let previousDistance = renderedDistance
        renderedDistance = distanceFrom + (distance - distanceFrom) * fraction
        let halfCycle = DioramaPuppetGait.cycle / 2
        let footfall = Int(renderedDistance / halfCycle)
        if !reducedEffects, sample.hasGait, footfall > Int(previousDistance / halfCycle) {
            cloth.impulse(SIMD2(-4.4, 5.4) * personality.coatSwing)
            let side: Float = footfall.isMultiple(of: 2) ? -1 : 1
            yarn.impulse(SIMD2(7.3 + 0.2 * side, side * 4.6) * personality.bounce)
        }
        let turn = fraction * fraction * (3 - 2 * fraction)
        yaw = yawFrom + (yawTo - yawFrom) * turn
        let offset = rendered - sample.point
        landingAge += delta
        reliefAge += delta

        let gait = DioramaPuppetGait.motion(distance: renderedDistance)
        let walkPhase = renderedDistance / DioramaPuppetGait.cycle * 2 * .pi
        let shamble = sample.isZombie && sample.walking
            ? DioramaIdentityMotion.shamble(phase: walkPhase, nearFootDrags: actorID.isMultiple(of: 2),
                                            reducedMotion: reducedEffects) : nil
        let gesture = sample.gesture
        let frameCount = Float(gesture?.frames ?? 8)
        let cycle = gesture.flatMap { $0.repeats ? $0.frames : nil }
        let nativeFrame = DioramaTickMotion.frame(from: frameFrom, to: sample.animation, cycle: cycle, fraction: fraction)
        let drowning = gesture == .drowning ? DrowningPose(frame: nativeFrame, frames: sample.drowningFrames,
                                                           classic: sample.classicDrowning,
                                                           reducedMotion: reducedEffects) : nil
        let frame = gesture == .exiting
            ? DioramaExitPassage.presentationFrame(nativeFrame: nativeFrame, duration: sample.exitFrames) : nativeFrame
        let exit: DioramaExitPassage? = gesture == .exiting ? exitRoute.map {
            DioramaExitPassage.sample(frame: frame, facing: sample.facing, lateral: $0.centre.x - sample.point.x,
                                     bend: $0.bend, thresholdLift: $0.centre.y - sample.point.y,
                                     reducedMotion: reducedEffects)
        } : nil
        aisleDepth += (targetAisleDepth - aisleDepth) * (1 - exp(-delta * 19))
        let depth = DioramaExitPassage.walkingDepth - root.position.z + aisleDepth
        let warpMotion: DioramaWarpMotion
        let subframe = playing ? tickFraction : 0
        let canopyPose = sample.canopy?.motion(from: canopyFrom, fraction: fraction, subframe: subframe,
                                               reducedMotion: reducedEffects)
        let ride = sample.ride
        let rideMotion = ride?.motion(tick: sample.tick, from: rideFrameFrom, fraction: subframe, motionReduced: reducedEffects)
        let equipment = ride?.boards
        let traversal = sample.traversal
        let traversalMotion = traversal?.motion(fraction: subframe, reducedMotion: reducedEffects)
        let traversalHands = traversalMotion.flatMap { traversal?.hands(pose: $0, depth: root.position.z) }
        let traversalOffset = traversalMotion.flatMap { traversal?.offset(pose: $0) }
        let overhead = traversal?.isOverhead == true
        let jumpMotion = motionForJump(sample, fraction: fraction)
        if let transit = sample.warp {
            let progress = (Float(transit.frame) + subframe) / Float(max(1, transit.frames))
            warpMotion = .sample(transit.stage == .departing ? .departing : .arriving,
                                 progress: progress, reducedMotion: reducedEffects)
        } else if let release = sample.warpReleaseTick, exit == nil, sample.terrainContact == nil,
                  sample.hazardContact?.tick != sample.tick, sample.chroniclesTool?.work?.contact == nil,
                  sample.magnoBoots == nil, sample.vault == nil, traversal == nil, ride == nil {
            warpMotion = .released(age: Float(sample.tick - release) + subframe, reducedMotion: reducedEffects)
        } else {
            warpMotion = .rest
        }
        let vaultMotion = sample.vault.flatMap { vault -> DioramaVaultMotion? in
            let frame = Float(vault.frame) + subframe
            switch vault.phase {
            case .released:
                guard sample.launch == nil, let release = vault.release else { return nil }
                return .release(after: release.vaultFrame - 1, age: frame, reducedMotion: reducedEffects)
            case .recovering: return .recovery(frame: frame, reducedMotion: reducedEffects)
            case .carrying, .planting, .swinging:
                return .engaged(frame: frame, blocked: vault.obstruction != nil, reducedMotion: reducedEffects)
            }
        }
        let drawingOffset = sample.magneticAnchor.map { $0 - sample.point } ?? traversalOffset ?? offset
        let swingDepth = (traversalMotion?.depth ?? rideMotion?.depth ?? 0) * sample.facing
        puppet.position = SIMD3(drawingOffset.x, drawingOffset.y + warpMotion.lift, depth + warpMotion.depth + swingDepth)
            + (exit?.offset ?? .zero)
        if let drowning {
            let surface = sample.drowningSurface ?? rendered.y
            puppet.position.y = surface - root.position.y - drowning.sink
        }
        puppet.scale = warpMotion.scale
        // Original drowning strips are direction-neutral. Turn the puppet toward
        // the front of its diorama so the open palms and panic face are visible,
        // rather than drifting sideways with its previous locomotion heading.
        var headingAngle = exit?.yaw ?? yaw
        if drowning != nil {
            let p = min(1, max(0, nativeFrame / 2))
            let turn = p * p * (3 - 2 * p)
            let delta = -Float.pi / 2 - headingAngle
            headingAngle += atan2(sin(delta), cos(delta)) * turn
        }
        let heading = simd_quatf(angle: headingAngle, axis: [0, 1, 0])
        if let boots = sample.magnoBoots {
            let angle = DioramaMagnoMotion.angle(for: boots.orientation)
            let previous = magneticAngleFrom ?? angle
            let delta = angle - previous
            let turn = subframe * subframe * (3 - 2 * subframe)
            let surface = previous + atan2(sin(delta), cos(delta)) * turn
            puppet.orientation = .init(angle: surface, axis: [0, 0, 1]) * heading
        } else {
            let jumpSpin = jumpMotion?.spin ?? 0
            let groundClearance = jumpSpin == 0 ? 0 : footing?.dropDepth(x: rendered.x, from: rendered.y) ?? 28
            let rotation = groundClearance >= 5 ? jumpSpin : atan2(sin(jumpSpin), cos(jumpSpin)) * Float(groundClearance) / 5
            let spin = rideMotion?.spin ?? vaultMotion?.tilt ?? rotation
            puppet.orientation = heading * .init(angle: spin, axis: [0, 0, 1])
            if ride?.kind == .roller, ride?.phase == .airborne {
                let pivot = SIMD3<Float>(0.41, 2.70, 0)
                puppet.position += heading.act(pivot) - puppet.orientation.act(pivot)
            } else if rotation != 0 {
                let pivot = SIMD3<Float>(0.34, 3.4, 0)
                puppet.position += heading.act(pivot) - puppet.orientation.act(pivot)
            }
        }
        if let drowning { puppet.components.set(OpacityComponent(opacity: drowning.opacity)) }
        else if let exit { puppet.components.set(OpacityComponent(opacity: exit.opacity)) }
        else if puppet.components.has(OpacityComponent.self) { puppet.components.remove(OpacityComponent.self) }
        let motion = gesture?.pose(at: sample.warp != nil && reducedEffects ? 0 : frame)
        let brace = bracePose(sample.charge?.brace, fraction: fraction)
        let danceMotion: DioramaDanceMotion? = if let dance = sample.dance, sample.terrainContact == nil {
            .sample(tribe: .init(rawValue: dance.tribe) ?? .classic, role: dance.role == .leader ? .leader : .follower,
                    frame: reducedEffects ? Float(dance.age) : nativeFrame, period: dance.period, reducedMotion: reducedEffects)
        } else { nil }
        let impact = sample.hazardContact.map { contact in
            let age = (Float(sample.tick) - Float(contact.tick) + (playing ? tickFraction : 0)) * expressionInterval
            return DioramaHazardMotion.reaction(contact.impact, age: age, fallDistance: contact.fallDistance,
                                                reducedMotion: reducedEffects)
        } ?? .rest
        let craftMotion = sample.watercraft?.motion(fraction: playing ? tickFraction : 0, reducedMotion: reducedEffects)
        let waterSurface = sample.waterline.map { $0 - rendered.y } ?? 0
        let deck = waterSurface + (craftMotion?.heave ?? 0)
        let phase = frame * 2 * .pi / frameCount
        let toolFrame = gesture == .digging ? frame - diggerFrameOffset : frame
        let work = sample.chroniclesTool?.work
        let stroke = gesture == .digging && work == nil ? DioramaDiggerStroke.sample(frame: toolFrame) : nil
        let workImpact = work == nil ? sample.terrainContact?.outcome : nil
        let workMotion = sample.terrainWork.map { track in
            let contact: DioramaTerrainWorkMotion.Contact? = switch workImpact {
            case .cut: .cut
            case .place: .place
            case .steel: .steel
            case nil: nil
            }
            let frame = reducedEffects
                ? Float(sample.animation) : track.frame(from: frameFrom, to: sample.animation, fraction: fraction)
            return track.sample(frame: frame, contact: contact, fractionAfterContact: subframe, reducedMotion: reducedEffects)
        }
        let mirrorMallet = workMotion?.tool == .mallet && sample.facing < 0
        let contactPoint = sample.terrainOffset.map { SIMD3<Float>($0.x, $0.y - 0.50, 0.25 - root.position.z) }
        let workBeat: Float = reducedEffects || workImpact == nil || workMotion != nil || sample.toolOutlet != nil ? 0 : 1 - subframe
        let workLean = workBeat * (workImpact == .steel ? 0.21 : -0.12)
        let workCompression = workBeat * (workImpact == .steel ? 0.05 : 0.10)
        let authoredPose = gesture == .blocking ? nil : (sample.skill?.pose(reducedMotion: reducedEffects)
            ?? (canopyPose == nil ? sample.chroniclesTool?.pose(reducedMotion: reducedEffects) : nil))
        let skillPose = authoredPose.map { pose in
            skillFrom?.interpolated(to: pose, fraction: fraction) ?? pose
        }
        let blockerPost: DioramaBlockerMotion.Post? = if gesture == .blocking {
            Self.blockerPost(for: sample, frame: nativeFrame, fraction: subframe, reducedMotion: reducedEffects)
        } else { nil }
        let blockerRecoil: DioramaBlockerMotion.Turn = if let turn = sample.blockerTurn,
            sample.walking || (sample.airborne && canopyPose == nil && sample.flight == nil && sample.jump == nil),
            skillPose == nil, sample.ride == nil, sample.launch == nil, sample.warp == nil,
            sample.hazardContact?.tick != sample.tick {
            DioramaBlockerMotion.turn(age: Float(sample.tick - turn.tick) + subframe,
                                      duration: Float(LemmingBlockerContact.lifetime),
                                      airborne: sample.airborne, reducedMotion: reducedEffects)
        } else { .rest }
        let flightMotion = sample.flight?.motion(from: flightFrom, fraction: fraction, reducedMotion: reducedEffects)
        let launch = sample.launch.map { flight in
            let force = max(abs(flight.impulse.x), abs(flight.impulse.y))
            return DioramaMechanismMotion.rider(age: Float(flight.age) + subframe, impulse: force,
                rising: flight.velocity.y < 0, tumbles: sample.action == "tumbling", reducedMotion: reducedEffects)
        } ?? .rest
        let digging = work == nil && (gesture == .digging || gesture == .mining)
        let drifting = sample.airborne
        let identity = identityBeat(for: sample, subframe: subframe)
        let stepping = gesture == .climbing || gesture == .building || gesture == .swimming || gesture == .dancing
        let landing = reducedEffects || ride != nil || canopyPose != nil ? 0
            : DioramaLanding.compression(age: landingAge * 0.78, force: landingForce * (0.89 + 0.33 * personality.bounce))
        let bootSettle = !reducedEffects && !sample.airborne
            ? min(1, max(0, (0.12 - landingAge) / 0.08)) : 0
        let response = reducedEffects ? 1 : 1 - exp(-delta * (nextAlarm > alarm ? 22 : 9))
        alarm += (nextAlarm - alarm) * response
        let blendedGrip = gesture?.tool(at: toolFrame)
        let currentGrip = gesture?.tool(at: Float(sample.animation))
        let grip = sample.flight == nil && canopyPose == nil && work == nil && workMotion == nil
            ? (blendedGrip?.kind == currentGrip?.kind ? blendedGrip : currentGrip) : nil
        let wrenchTurn = sample.disarming.map { work in
            let frame = min(Float(work.frames - 1), Float(work.frame) + (playing ? tickFraction : 0))
            return DioramaGadgetMotion.wrenchTurn(frame: frame, reducedMotion: reducedEffects)
        }
        let allowReaction = !reducedEffects && !sample.isZombie && identity == .rest
            && grip == nil && stroke == nil && exit == nil && skillPose == nil
            && sample.flight == nil && canopyPose == nil && wrenchTurn == nil && sample.valve == nil && sample.launch == nil
            && sample.magnoBoots == nil && vaultMotion == nil && traversal == nil && ride == nil && workMotion == nil
            && danceMotion == nil && brace == nil && jumpMotion == nil && blockerPost == nil && blockerRecoil == .rest
        let reaction = DioramaPuppetReaction.sample(alarm: allowReaction ? alarm : 0, falling: gesture == .falling,
                                                    reliefAge: reliefAge, reliefStrength: allowReaction ? reliefStrength : 0)
        let flightRise = flightMotion.map { motion -> Float in
            if sample.flight?.phase == .preparing { return -motion.deployment * 0.26 }
            return sample.airborne ? 0.28 + 0.53 * motion.pulse : -0.31 * (1 - motion.deployment)
        }
        let craftRise = sample.watercraft.map { $0.kind == .kayak ? deck - 1.25 : deck + 0.38 }
        let supportRise: Float? = sample.magnoBoots != nil ? -0.07 : sample.valve == nil ? nil : -0.22
        let walkRise = shamble.map { gait.height * 0.44 + $0.drop } ?? gait.height * personality.bounce
        let idleRise = (stroke?.crouch ?? (sample.walking ? walkRise : motion?.height ?? 0)) + reaction.height
        let supportHeight = vaultMotion.map { -$0.crouch } ?? supportRise ?? blockerPost?.rise ?? idleRise
        let skillRise = skillPose.map { -$0.crouch + (sample.hasGait ? gait.height * 0.5 : 0) }
        let actionRise = craftRise ?? skillRise ?? canopyPose?.rise ?? flightRise ?? supportHeight
        let bodyRise = rideMotion.map { -$0.crouch } ?? traversalMotion?.lift ?? workMotion.map { -$0.crouch }
        let rise = bodyRise ?? danceMotion?.rise ?? brace?.pose.rise ?? jumpMotion?.rise ?? actionRise
        let digLean = stroke.map { -0.14 + $0.crouch * 0.31 }
        let flightLean = flightMotion.map { motion -> Float in
            if sample.flight?.kind == .superlem && sample.airborne { return -0.66 + 0.46 * motion.pitch }
            if sample.flight?.phase == .preparing { return 0.16 * motion.deployment }
            return -0.23 + 0.37 * motion.pitch + 0.14 * motion.pulse
        }
        let craftLean = craftMotion.map { -0.14 + 0.12 * $0.paddle }
        let supportLean: Float? = if sample.vault?.obstruction != nil { 0.24 }
            else if sample.magnoBoots != nil || vaultMotion != nil { -0.09 }
            else { sample.valve == nil ? nil : -0.05 }
        let traversalLean = traversalMotion.flatMap { traversal?.lean(pose: $0) }
        let authoredLean = brace?.pose.lean ?? jumpMotion?.lean
        let walkLean = shamble.map { gait.lean * 0.46 + $0.lean } ?? gait.lean
        let idleLean = (digLean ?? (sample.walking ? walkLean : motion?.lean ?? 0)) + reaction.lean
        let baseLean = rideMotion?.lean ?? traversalLean ?? workMotion?.lean ?? danceMotion?.lean ?? authoredLean ?? craftLean
            ?? skillPose?.lean ?? canopyPose?.lean ?? flightLean ?? supportLean ?? blockerPost?.lean
            ?? idleLean
        let lean = baseLean + impact.lean + workLean + launch.lean + blockerRecoil.lean + identity.lean
        let expressionTick = Float(sample.tick) - (blendsTick ? 1 - fraction : 0)
        let expressionTime = expressionTick * expressionInterval
        let lookTarget = alarm < 0.44 && !sample.isZombie && !reducedEffects && brace == nil
            ? contact?.pose(for: actorID, facing: sample.facing, time: expressionTime) ?? .rest : .rest
        socialLook = reducedEffects ? .rest : socialLook.interpolated(to: lookTarget, weight: 1 - exp(-delta * 21))
        let accentStyle: DioramaPuppetAccent.Style
        if grip != nil || stroke != nil || workImpact != nil || skillPose != nil || craftMotion != nil
            || sample.warp != nil || sample.valve != nil || sample.magnoBoots != nil || vaultMotion != nil
            || traversal != nil || ride != nil || workMotion != nil || danceMotion != nil || brace != nil || jumpMotion != nil
            || canopyPose != nil || blockerPost != nil || shamble != nil || gesture == .exiting { accentStyle = .contact }
        else if sample.walking { accentStyle = .gait }
        else if drifting { accentStyle = .air }
        else if gesture == .swimming || gesture == .drowning { accentStyle = .water }
        else { accentStyle = .grounded }
        let accent = DioramaPuppetAccent.sample(accentStyle, phase: sample.walking ? walkPhase : phase,
                                                rise: rise, landing: landing, reducedMotion: reducedEffects)
        let leadsDance = sample.dance?.role == .leader
        let opening: Float = leadsDance ? 0.80 : 0.56
        let danceTurn = danceMotion.map { $0.twist - (reducedEffects ? 0 : opening * sample.facing) }
        let roll = (workMotion?.twist ?? danceTurn ?? brace?.pose.twist ?? skillPose?.twist ?? flightMotion?.bank ?? craftMotion?.bank
            ?? (sample.walking ? gait.armSwing * 0.20 : 0))
            + socialLook.yaw * 0.11 + accent.roll
        let chargeMood: DioramaPuppetExpression.Mood? = switch brace?.kind {
        case .bomber: .worried
        case .blastBomber: .working
        case .stoner: .watchful
        case nil: nil
        }
        let zombieMood = sample.isZombie && (sample.walking || sample.airborne)
        let faceMood = chargeMood ?? (zombieMood ? .zombie : mood(for: gesture))
        let expression = DioramaPuppetExpression.sample(id: actorID, time: expressionTime,
            mood: faceMood, fear: drowning?.fear ?? (brace?.kind == .stoner || zombieMood ? 0 : alarm),
            animated: !reducedEffects && brace?.kind != .stoner, social: socialLook)
        face.apply(expression)
        let controlledStretch = brace?.pose.stretch ?? jumpMotion?.stretch ?? canopyPose?.stretch ?? 0
        let supportedStretch = (vaultMotion?.stretch ?? 0) + (traversalMotion?.stretch ?? 0)
        let authoredStretch = supportedStretch + controlledStretch + blockerRecoil.stretch + identity.stretch
        let landingSquash = max(0, landing) * 0.14
        let stretch = min(0.22, max(-0.26, accent.stretch + impact.stretch - workCompression + launch.stretch - landingSquash
                                     + authoredStretch))
        let curl = rideMotion?.fold ?? 0
        let bodyHeight = 2.48 + rise + accent.lift - landing + impact.lift - workCompression + identity.rise
        let bodyDepth = accent.depth + launch.depth + (workMotion?.depth ?? danceMotion?.depth ?? 0) + identity.depth
        body.position = [(digging ? 0.32 : 0.04) - 0.22 * reaction.brace,
                         bodyHeight + launch.lift + blockerRecoil.rise, bodyDepth + blockerRecoil.depth]
        let exhaleTurn = -sample.facing * 0.35 * reaction.release
        let bank = rideMotion?.bank ?? danceMotion?.bank ?? stroke?.roll ?? jumpMotion?.bank ?? canopyPose?.bank ?? shamble?.bank ?? 0
        body.orientation = .init(angle: drowning?.lean ?? lean, axis: [0, 0, 1])
            * .init(angle: roll + exhaleTurn, axis: [0, 1, 0])
            * .init(angle: drowning?.roll ?? bank, axis: [1, 0, 0])
        body.scale = [1 - stretch * 0.38 + 0.07 * curl, (1 + stretch) * (1 - 0.22 * curl), 1 - stretch * 0.38]
        let gripShift = sample.poleGrip.flatMap { grip in
            root.parent.map { guideTorso(to: grip, in: $0, limit: sample.runsWithPole ? 0.34 : 3.65) }
        } ?? .zero
        let nod = reducedEffects ? 0 : (sample.walking ? gait.height * 0.13 : landing * 0.17)
        let look = reducedEffects ? SIMD2<Float>.zero : expressionLook(expression)
        let workLook = stroke.map { 0.19 * $0.crouch } ?? 0
        let pitch = -lean * (digging ? 0.25 : 0.76) + nod + look.y + socialLook.nod + 0.17 * reaction.release + workLook
            + (drowning?.lookUp ?? 0)
            - 0.95 * curl
        let danceLook: Float
        if let partnerX = sample.dancePartnerX, danceMotion != nil {
            let delta = atan2(-5, partnerX) - yaw
            let limit: Float = reducedEffects ? 0.24 : 0.54
            danceLook = min(limit, max(-limit, atan2(sin(delta), cos(delta))))
        } else { danceLook = 0 }
        head.position = [0.08 + 0.43 * curl, overhead ? 1.31 : 2.38 - 1.02 * curl, 0]
        head.scale = [1, overhead ? 0.84 : 1 - 0.14 * curl, 1]
        let neckCounterturn: Float = danceMotion == nil ? 0.86 : 0.43
        let actorLook = socialLook.yaw + danceLook - (blockerPost?.look ?? 0)
        head.orientation = .init(angle: pitch, axis: [0, 0, 1])
            * .init(angle: -roll * neckCounterturn - look.x + actorLook, axis: [0, 1, 0])
            * .init(angle: look.x * 0.74 + (shamble?.headTilt ?? 0), axis: [1, 0, 0])
        drawFuse(sample.isWarping ? nil : sample.charge?.fuseSeconds)

        for leg in legs {
            var hip = body.position + body.orientation.act(SIMD3(0, 0.12, leg.side * 0.58) * body.scale)
            var stride = leg.side * 0.19
            var lift: Float = 0, pitch: Float = 0
            var spread: Float = stroke == nil ? 0.70 : 1.04
            if let drowning {
                stride = -0.18 + leg.side * 0.78 * drowning.kick
                lift = 0.62 + leg.side * 0.39 * drowning.kick
                pitch = -0.28 + leg.side * 0.45 * drowning.kick
            } else if let ride, let rideMotion {
                let foot = leg.side > 0 ? rideMotion.near : rideMotion.far
                let centre = DioramaRideRig.bootCentre(foot, side: leg.side, equipment: equipment,
                    support: ride.support != nil, facing: sample.facing, at: rendered, footing: footing)
                leg.pose(hip: hip, centre: centre, pitch: foot.pitch)
                continue
            } else if let workMotion {
                let foot = leg.side > 0 ? workMotion.nearFoot : workMotion.farFoot
                let worldX = rendered.x + foot.stride * cos(yaw)
                let surface = footing?.surface(x: worldX, near: rendered.y) ?? rendered.y
                stride = foot.stride
                lift = surface - rendered.y + foot.lift
            } else if let danceMotion, let field = root.parent {
                let foot = leg.side > 0 ? danceMotion.nearFoot : danceMotion.farFoot
                var sole = puppet.convert(position: [foot.offset, 0, foot.depth], to: field)
                let support = footing?.surface(x: sole.x, near: rendered.y)
                if support == nil { sole.x = rendered.x }
                sole.y = (support ?? footing?.surface(x: rendered.x, near: rendered.y) ?? rendered.y) + foot.lift
                let rotation = simd_quatf(angle: foot.pitch, axis: [0, 0, 1])
                let centre = puppet.convert(position: sole, from: field) - rotation.act([0, -0.64, 0])
                leg.pose(hip: hip, centre: centre, pitch: foot.pitch)
                continue
            } else if let traversal, let traversalMotion {
                if let planted = traversal.boot(near: leg.side > 0, pose: traversalMotion, depth: root.position.z) {
                    let sole = simd_quatf(angle: planted.pitch, axis: [0, 0, 1]).act([0.24, -0.64, 0])
                    let centre = puppet.convert(position: planted.sole, from: root) - sole
                    leg.pose(hip: hip, centre: centre, pitch: planted.pitch)
                    continue
                }
                let tuck = traversalMotion.tuck
                stride = leg.side * (0.34 + 0.77 * tuck) + (overhead ? -0.28 : 0.14)
                lift = 0.13 + tuck * (0.71 + 0.29 * leg.side)
                pitch = -0.31 - 0.42 * tuck + leg.side * 0.21
            } else if let boots = sample.magnoBoots {
                let step = DioramaMagnoMotion.step(frame: boots.step, near: leg.side > 0, reducedMotion: reducedEffects)
                stride = step.stride
                lift = step.lift
                pitch = step.pitch
            } else if let vaultMotion, let vault = sample.vault {
                if sample.runsWithPole && vault.obstruction == nil {
                    let step = DioramaPuppetGait.motion(distance: Float(vault.frame) * 2 + 2 * subframe).feet
                    let foot = leg.side > 0 ? step.near : step.far
                    stride = foot.offset
                    pitch = foot.pitch
                    let height = footing?.surface(x: rendered.x + stride * cos(yaw), near: rendered.y) ?? rendered.y
                    lift = height - rendered.y + foot.lift * 0.76 + abs(sin(pitch)) * 0.72
                } else if vault.phase != .recovering {
                    stride = gripShift.x * 0.72 + leg.side * (0.38 + 0.60 * vaultMotion.tuck)
                    lift = gripShift.y * 0.72 + 0.73 * vaultMotion.tuck
                    pitch = -0.85 * vaultMotion.tuck
                }
            } else if let canopyPose {
                if sample.canopyLanded {
                    stride = leg.side * 0.71
                    let surface = footing?.surface(x: rendered.x + stride * cos(yaw), near: rendered.y)
                    if surface == nil { stride = 0 }
                    lift = (surface ?? rendered.y) - rendered.y
                } else {
                    stride = 0.25 + leg.side * (0.43 + canopyPose.sweep)
                    pitch = -0.33 * canopyPose.tuck + leg.side * 0.23 * canopyPose.sweep
                    lift = 0.35 + canopyPose.tuck * (0.76 + leg.side * 0.29)
                    if let surface = footing?.surface(x: rendered.x + stride * cos(yaw), near: rendered.y) {
                        lift = max(lift, surface - rendered.y + abs(sin(pitch)) * 0.72)
                    }
                }
            } else if sample.hasGait && work?.contact == nil {
                let foot = leg.side > 0 ? gait.feet.near : gait.feet.far
                let plant = max(blockerRecoil.plant, bootSettle)
                let freeLift = shamble.map { leg.side > 0 ? $0.nearLift : $0.farLift } ?? 1
                let liftAtStep = foot.lift * freeLift
                stride = foot.offset + (leg.side * 0.64 - foot.offset) * plant
                pitch = foot.pitch * (1 - plant) * (shamble == nil ? 1 : 0.53)
                let worldX = rendered.x + stride * cos(yaw)
                let surface = footing?.surface(x: worldX, near: rendered.y)
                if let soleLift = plantedSoleLift(stride: stride, pitch: pitch) {
                    lift = soleLift + liftAtStep * (1 - plant) * (1 - 0.23 * reaction.brace)
                } else if let surface {
                    lift = surface - rendered.y
                        + liftAtStep * (1 - plant) * (1 - 0.23 * reaction.brace) + abs(sin(pitch)) * 0.72
                } else if plant > 0, let support = footing?.surface(x: rendered.x, near: rendered.y) {
                    stride *= 1 - plant
                    lift = support - rendered.y + (liftAtStep - 0.46) * (1 - plant)
                } else {
                    lift = liftAtStep - 0.46
                }
            } else if blockerPost != nil {
                // The body faces the viewer, so foot separation is along
                // local z, not the walking rig’s longitudinal x axis.
                stride = 0.12
                spread = 0.96
                if let sole = plantedSoleLift(stride: stride, pitch: 0, depth: leg.side * spread) {
                    lift = sole
                } else {
                    spread = 0.58
                    lift = plantedSoleLift(stride: stride, pitch: 0, depth: leg.side * spread) ?? 0
                }
            } else if let craft = sample.watercraft {
                stride = craft.kind == .kayak ? 0.88 : leg.side * 0.86
                lift = deck + (craft.kind == .kayak ? -0.06 : 0.52)
            } else if sample.flight?.kind == .carpet {
                stride = leg.side * 0.48
                lift = 0.48
            } else if sample.flight?.kind == .neoGlider, let flightMotion {
                stride = -0.89 + leg.side * 0.49 - 0.26 * flightMotion.pitch
                lift = 0.72 + leg.side * 0.29 * flightMotion.pulse
                pitch = -0.42 - 0.21 * flightMotion.pitch
            } else if sample.launch?.age == 0 {
                stride = leg.side * 0.37
            } else if let brace {
                stride = leg.side * brace.pose.stance
                if brace.grounded {
                    let surface = footing?.surface(x: rendered.x + stride * cos(yaw), near: rendered.y)
                    if surface == nil { stride = 0 }
                    lift = (surface ?? rendered.y) - rendered.y
                } else {
                    let tuck = brace.pose.tuck
                    stride += 0.41 * tuck
                    lift = (0.95 + 0.37 * leg.side) * tuck
                    pitch = -0.61 * tuck + 0.19 * leg.side * tuck
                }
            } else if let jumpMotion {
                if let step = sample.step, placeStepBoot(leg, hip: hip, supports: step) { continue }
                let foot = leg.side > 0 ? jumpMotion.near : jumpMotion.far
                stride = foot.stride
                lift = foot.lift
                pitch = foot.pitch
                if !sample.airborne {
                    let surface = footing?.surface(x: rendered.x + stride * cos(yaw), near: rendered.y)
                    if surface == nil { stride = 0 }
                    lift = (surface ?? rendered.y) - rendered.y
                }
            } else if drifting || gesture == .jumping {
                let split = gesture == .jumping ? 1.25 * sin(phase) : cos(phase) * 0.96
                stride = 0.35 + leg.side * split * (1 - 0.57 * reaction.tuck) + 0.38 * launch.release
                lift = 0.50 + leg.side * 0.73 * sin(phase) + 0.88 * reaction.tuck + 0.73 * launch.tuck
                pitch = 0.16 + leg.side * 0.41 * split - 0.29 * reaction.tuck - 0.49 * launch.release
            } else if let exit {
                let tuck = min(1, max(0, exit.offset.y) / 3.2)
                stride = -0.51 * tuck + leg.side * (0.14 + 0.49 * tuck)
                lift = tuck * (0.87 + 0.36 * leg.side)
                pitch = -0.68 * tuck
            } else if stroke != nil {
                stride = -0.31 + leg.side * 0.14
                lift = plantedSoleLift(stride: stride, pitch: 0, depth: leg.side * 1.04) ?? 0
            } else if let tool = sample.skill?.heldEquipment {
                stride = leg.side * (tool.kind == .mortar || tool.kind == .flame ? 0.86 : 0.58)
                let x = rendered.x + stride * cos(yaw)
                lift = (footing?.surface(x: x, near: rendered.y) ?? rendered.y) - rendered.y
            } else if skillPose != nil {
                stride = leg.side * 0.63
            } else if digging {
                stride -= 0.36 + leg.side * 0.65
                hip.x += 0.20
            } else if stepping {
                stride += leg.side * cos(phase) * 1.23
                lift = max(0, sin(phase) * leg.side) * 0.90
            } else if gesture == .splatting {
                stride = leg.side * 1.26
            }
            leg.pose(hip: hip, stride: stride, lift: lift, pitch: pitch, spread: spread)
        }

        let nearBase = sample.walking ? gait.armSwing * 0.95 : motion?.nearArm ?? 0
        let farBase = sample.walking ? -gait.armSwing * 0.95 : motion?.farArm ?? 0
        let nearSwing = nearBase + (1.06 + 0.53 * reaction.tuck - nearBase) * reaction.brace
            + (0.78 - nearBase) * reaction.release + blockerRecoil.armSweep
        let farSwing = farBase + (0.79 - 2.25 * reaction.tuck - farBase) * reaction.brace
            + (-0.54 - farBase) * reaction.release - blockerRecoil.armSweep * 0.75
        let flare = (motion?.flare ?? 0.16) + 0.38 * reaction.tuck + 0.57 * reaction.release + 0.36 * blockerRecoil.armSweep
        let nearBend = 0.19 + max(0, nearSwing) * 0.33 + 0.41 * reaction.brace - 0.11 * reaction.release
        let farBend = 0.18 + max(0, farSwing) * 0.33 + 0.44 * reaction.brace - 0.10 * reaction.release
        let shoulderHeight: Float = overhead ? 2.44 : 1.96 + reaction.shoulder
        let armScale: Float = if drowning != nil, !reducedEffects { 1.34 }
            else if danceMotion != nil, !reducedEffects { leadsDance ? 1.08 : 1.03 }
            else { traversalHands == nil ? 1 : traversal?.armScale ?? 1 }
        leftArm.setReachScale(armScale)
        rightArm.setReachScale(armScale)
        leftArm.shoulder.position.y = shoulderHeight
        rightArm.shoulder.position.y = shoulderHeight
        let holdsItem = sample.chroniclesTool?.handTool != nil
        if let drowning {
            leftArm.pose(toward: drowning.near, pinned: true)
            rightArm.pose(toward: drowning.far, pinned: true)
        } else if sample.warp != nil && !reducedEffects {
            let tuck = warpMotion.tuck
            poseGrips(near: [1.07 - 0.39 * tuck, 1.51 + 0.63 * tuck, 1.27],
                      far: [1.14 - 0.43 * tuck, 1.38 + 0.69 * tuck, -1.26])
        } else if let wrenchTurn {
            poseGrips(near: [1.55 + 0.30 * wrenchTurn, 1.33 + 0.74 * wrenchTurn, 1.16],
                      far: [1.57, 1.25, -1.16])
        } else if let grip = sample.poleGrip, let field = root.parent {
            let goal = body.convert(position: grip, from: field)
            if goal.z >= 0 { poseGrips(near: goal, far: [0.82, 1.46, -1.43]) }
            else { poseGrips(near: [0.82, 1.46, 1.43], far: goal) }
        } else if sample.vault?.phase == .recovering {
            poseGrips(near: [0.26, 1.66, 1.96], far: [0.31, 1.56, -1.90])
        } else if let vaultMotion {
            poseGrips(near: [0.97, 1.27 + 0.76 * vaultMotion.tuck, 1.59],
                      far: [0.82, 1.31 + 0.46 * vaultMotion.tuck, -1.57])
        } else if let boots = sample.magnoBoots {
            let wave = Float(boots.step) * .pi / 4
            let reach = reducedEffects ? 0 : sin(wave) * 0.30
            poseGrips(near: [0.53 + reach, 1.20, 1.25], far: [0.53 - reach, 1.20, -1.25])
        } else if let rideMotion {
            poseGrips(near: rideMotion.nearGrip, far: rideMotion.farGrip)
        } else if let danceMotion {
            poseGrips(near: danceMotion.nearGrip, far: danceMotion.farGrip)
        } else if let workMotion {
            if workImpact == .place, let contactPoint {
                let local = body.convert(position: contactPoint, from: root)
                let centre = SIMD2<Float>(min(1.99, max(0.79, local.x)), min(2.80, max(0.17, local.y)))
                poseGrips(near: [centre.x, centre.y, 1.12], far: [centre.x, centre.y, -1.12])
            } else if mirrorMallet {
                let mirror: SIMD3<Float> = [1, 1, -1]
                poseGrips(near: workMotion.farGrip * mirror, far: workMotion.nearGrip * mirror)
            } else {
                poseGrips(near: workMotion.nearGrip, far: workMotion.farGrip)
            }
        } else if let hands = traversalHands {
            poseGrips(near: body.convert(position: hands.near, from: root),
                      far: body.convert(position: hands.far, from: root))
        } else if let traversalMotion {
            if overhead || traversalMotion.mode == .reach {
                let swing = traversalMotion.swing
                poseGrips(near: [0.55 + 0.46 * swing, 3.30, 1.10],
                          far: [0.25 - 0.37 * swing, 3.19, -1.10])
            } else {
                poseGrips(near: [1.03, 2.07, 1.25], far: [0.74, 1.64, -1.30])
            }
        } else if let valve = sample.valve, let field = root.parent {
            let grip = body.convert(position: valve.target(fraction: subframe, reducedMotion: reducedEffects), from: field)
            if grip.z >= 0 { poseGrips(near: grip, far: [0.88, 1.21, -1.20]) }
            else { poseGrips(near: [0.88, 1.21, 1.20], far: grip) }
        } else if let brace {
            poseGrips(near: brace.pose.nearGrip, far: brace.pose.farGrip)
        } else if let jumpMotion {
            poseGrips(near: jumpMotion.nearGrip, far: jumpMotion.farGrip)
        } else if launch != .rest {
            poseGrips(near: [1.01 - 0.31 * launch.tuck, 1.48 + 0.73 * launch.release, 1.24 + 0.52 * launch.release],
                      far: [0.95 + 0.40 * launch.release, 1.38 + 0.53 * launch.tuck, -1.23 - 0.43 * launch.release])
        } else if let laser = sample.laser, let skillPose, let field = root.parent {
            let palm = body.convert(position: laser.grip, from: field)
            if palm.z >= 0 {
                leftArm.pose(toward: palm, pinned: true)
                rightArm.pose(toward: skillPose.far)
            } else {
                leftArm.pose(toward: skillPose.near)
                rightArm.pose(toward: palm, pinned: true)
            }
        } else if let skillPose {
            poseGrips(near: skillPose.near, far: skillPose.far)
        } else if let blockerPost {
            let near = holdsItem ? SIMD3<Float>(0.86, 1.62, 1.21) : blockerPost.nearGrip
            leftArm.pose(toward: near, pinned: !holdsItem)
            rightArm.pose(toward: blockerPost.farGrip, pinned: true)
        } else if let craft = sample.watercraft, let craftMotion {
            if craft.kind == .kayak {
                let stroke = craftMotion.paddle
                poseGrips(near: [1.69 + 0.31 * stroke, 2.30 + 0.38 * stroke, 1.23],
                          far: [0.57 - 0.31 * stroke, 1.44 - 0.38 * stroke, -1.23])
            } else {
                poseGrips(near: [1.13, 2.05, 1.90 + 0.35 * craftMotion.bank],
                          far: [-0.64, 1.73, -1.86 - 0.32 * craftMotion.bank])
            }
        } else if let canopyPose {
            poseGrips(near: canopyPose.nearGrip, far: canopyPose.farGrip)
        } else if let grip = sample.flight?.grip {
            poseGrips(near: grip.near, far: grip.far)
        } else if let stroke {
            poseGrips(near: body.convert(position: stroke.leftHand, from: puppet),
                      far: body.convert(position: stroke.rightHand, from: puppet))
        } else if workImpact == .place, let target = sample.terrainOffset,
                  gesture == .building || sample.action == "stacking" || sample.action == "platforming" {
            let reach = SIMD3<Float>(min(1.94, max(0.97, target.x * sample.visualFacing)),
                                     min(2.20, max(0.92, target.y + 0.42)), 0)
            let centre = body.convert(position: reach, from: puppet)
            poseGrips(near: centre + [0, 0, 0.88], far: centre + [0, 0, -0.88])
        } else if let grip, grip.kind == .pick {
            poseMining(pitch: grip.pitch - lean)
        } else if let grip, grip.kind == .brick {
            let progress = min(1, max(0, (-grip.pitch - 0.16) / 0.396))
            let centre = SIMD3<Float>(1.55 + progress * 0.19, 1.44 - progress * progress * 0.52, 0)
            poseGrips(near: centre + [0, 0, 0.96], far: centre + [0, 0, -0.96])
        } else if let shamble, blockerRecoil == .rest {
            poseGrips(near: shamble.nearGrip, far: shamble.farGrip)
        } else {
            leftArm.shoulder.position.x = -0.10
            rightArm.shoulder.position.x = -0.10
            let nearClearance = sample.walking ? gait.feet.near.lift * 0.075 : 0
            let farClearance = sample.walking ? gait.feet.far.lift * 0.075 : 0
            leftArm.pose(swing: nearSwing, flare: -flare - nearClearance, bend: nearBend)
            rightArm.pose(swing: farSwing, flare: flare + farClearance, bend: farBend)
            if sample.chroniclesTool?.handTool != nil {
                let target = SIMD3<Float>(1.18, 1.35, 1.22) - leftArm.shoulder.position
                let reach = DioramaPuppetReach(toward: target)
                leftArm.pose(swing: reach.swing, flare: reach.flare, bend: reach.bend)
            }
        }
        leftArm.showPalm(toward: drowning != nil || (blockerPost != nil && !holdsItem) ? 1 : nil, relativeTo: body, blocking: blockerPost != nil)
        rightArm.showPalm(toward: drowning != nil || blockerPost != nil ? -1 : nil, relativeTo: body, blocking: blockerPost != nil)
        poseClod(in: stroke)
        poseWrench(turn: wrenchTurn)
        poseTool(workImpact == .place && grip?.kind == .brick ? nil : grip, lean: lean)
        if workMotion?.tool != nil, terrainWorkRig == nil {
            terrainWorkRig = DioramaTerrainWorkRig(puppet: puppet, near: leftArm.grip, far: rightArm.grip)
        }
        let tip = contactPoint.map { puppet.convert(position: $0, from: root) }
        terrainWorkRig?.draw(workMotion, contact: tip, mirrorMallet: mirrorMallet, reducedMotion: reducedEffects)
        if sample.skill != nil, skillRig == nil {
            skillRig = DioramaSkillRig(near: leftArm.grip, far: rightArm.grip, puppet: puppet)
        }
        let outlet = sample.toolOutlet.map { puppet.convert(position: $0, from: root.parent) }
        let fittedLaser = sample.laser.map {
            (grip: puppet.convert(position: $0.grip, from: root.parent),
             outlet: puppet.convert(position: $0.outlet, from: root.parent))
        }
        skillRig?.draw(sample.skill, pose: skillPose, outlet: outlet, laser: fittedLaser, reducedMotion: reducedEffects)
        if flightMotion != nil, flightRig == nil {
            flightRig = DioramaFlightRig(puppet: puppet, body: body, near: leftArm.grip, far: rightArm.grip)
        }
        flightRig?.draw(sample.flight, motion: flightMotion)
        if canopyPose != nil, canopyRig == nil {
            canopyRig = DioramaCanopyRig(puppet: puppet, grip: leftArm.grip)
        }
        canopyRig?.draw(sample.canopy, motion: canopyPose, footing: footing, field: root.parent)
        if sample.chroniclesTool != nil, chroniclesRig == nil {
            chroniclesRig = DioramaChroniclesRig(puppet: puppet, body: body, near: leftArm.grip, far: rightArm.grip)
        }
        let equipmentMount = traversalHands?.equipment.map { puppet.convert(position: $0, from: root) }
        chroniclesRig?.draw(sample.chroniclesTool, pose: skillPose, mount: equipmentMount, stowsUmbrella: canopyPose != nil)
        if sample.watercraft != nil, watercraftRig == nil {
            watercraftRig = DioramaWatercraftRig(puppet: puppet, near: leftArm.grip, far: rightArm.grip)
        }
        watercraftRig?.draw(sample.watercraft, motion: craftMotion, surface: waterSurface)
        if equipment != nil, rideRig == nil {
            rideRig = DioramaRideRig(boots: legs.map(\.boot))
        }
        rideRig?.draw(equipment)

        if !reducedEffects {
            let horizontalSpeed = blendsTick ? (sample.point.x - from.x) * sample.facing / expressionInterval : 0
            let airSpeed = blendsTick && sample.airborne ? max(0, (from.y - sample.point.y) / expressionInterval) : 0
            let airLift: Float = sample.airborne ? 70 : 0
            let strideLoad: Float = sample.walking ? sin(2 * walkPhase) * 58 : 0
            let danceLoad = (danceMotion?.rise ?? 0) * 46
            let gust = SIMD2(sample.gust.x * sample.facing, sample.gust.y) * (sample.airborne ? 1 : 0.26)
            let strokeLoad = min(0, danceMotion?.lean ?? motion?.lean ?? 0) * 61
            cloth.advance(delta, load: [-horizontalSpeed * 0.81 + strokeLoad + gust.x * 82,
                                        airLift + strideLoad + danceLoad + gust.y * 96])
            let hairPitch = sample.walking ? gait.hair * 1.09 - horizontalSpeed * 0.004
                : lean * 0.55 - min(0.40, airSpeed * 0.006)
            let side = sample.walking ? gait.armSwing * 0.16 : socialLook.yaw * 0.22 + (danceMotion?.bank ?? 0)
            yarn.advance(delta, pitch: hairPitch * personality.bounce + gust.x * 0.28,
                         side: side + gust.y * 0.24, response: personality.yarnResponse)
        } else {
            cloth = DioramaCloth()
            yarn = DioramaYarnMotion()
        }
        if clothSurface?.entity.isEnabled == true { clothSurface?.apply(cloth) }
        poseHair(crest, angles: yarn.crest)
        poseHair(fringe, angles: yarn.fringe)
        poseHair(nape, angles: yarn.nape)
        crest.scale.y = 1 + yarn.crest.x * 0.34
        fringe.scale.x = 1 + yarn.fringe.x * 0.14
        nape.scale.y = 1 - yarn.nape.x * 0.19
        if ride?.kind == .roller, ride?.phase == .grounded, ride?.support != nil {
            let surface = footing?.surface(x: rendered.x, near: rendered.y) ?? rendered.y
            let lowest = puppet.visualBounds(relativeTo: root, excludeInactive: puppet.isActive).min.y
            if lowest.isFinite {
                puppet.position.y += surface - sample.point.y - lowest + 0.035
            }
        }
    }

    private func motionForJump(_ sample: Sample, fraction: Float) -> DioramaJumpMotion? {
        guard let jump = sample.jump, sample.traversal == nil, sample.vault == nil, sample.launch == nil,
              sample.ride == nil, sample.flight == nil, !sample.isWarping else { return nil }
        if let step = sample.step {
            let rise = (step.leading?.y ?? rendered.y) - rendered.y
            return .step(remainingRise: rise, reducedMotion: reducedEffects)
        }
        func kind(_ kind: MobileDioramaJump.Kind) -> DioramaJumpMotion.Kind {
            switch kind {
            case .jumper: .jumper
            case .hopper: .hopper
            case .diver: .diver
            case .tumble: .tumble
            }
        }
        let blend = reducedEffects ? 1 : fraction
        switch jump {
        case let .windUp(action, frame, release):
            let previous: Int
            if case let .windUp(prior, priorFrame, priorRelease) = jumpFrom, prior == action, priorRelease == release {
                previous = priorFrame
            } else {
                previous = frame
            }
            let at = DioramaTickMotion.frame(from: previous, to: frame, cycle: nil, fraction: blend)
            return .windUp(kind(action), frame: at, releaseFrame: release, reducedMotion: reducedEffects)
        case let .airborne(action, frame, lift):
            var at = Float(frame)
            var currentLift = lift
            if case let .airborne(prior, previous, priorLift) = jumpFrom, prior == action, previous + 1 == frame {
                at = DioramaTickMotion.frame(from: previous, to: frame, cycle: nil, fraction: blend)
                currentLift = priorLift + (lift - priorLift) * blend
            }
            return .airborne(kind(action), frame: at, lift: currentLift, reducedMotion: reducedEffects)
        case .stepUp: return nil
        }
    }

    private func plantedSoleLift(stride: Float, pitch: Float, depth: Float = 0) -> Float? {
        let rotation = simd_quatf(angle: pitch, axis: [0, 0, 1])
        let sole: [SIMD3<Float>] = [[-0.76, -0.59, 0], [0.12, -0.64, 0], [1.02, -0.59, 0]]
        return sole.compactMap { point -> Float? in
            let pad = rotation.act(point)
            let x = rendered.x + (stride + pad.x) * cos(yaw) + depth * sin(yaw)
            guard let ground = footing?.surface(x: x, near: rendered.y) else { return nil }
            return ground - rendered.y - pad.y - 0.64
        }.max()
    }

    private func placeStepBoot(_ leg: Leg, hip: SIMD3<Float>, supports: StepSupports) -> Bool {
        let leads = leg.side > 0
        guard let support = leads ? supports.leading : supports.trailing, let field = root.parent else { return false }
        let hipHeight = puppet.convert(position: hip, to: field).y
        let height = leads ? support.y : max(support.y, hipHeight - 2.85)
        let depth = puppet.convert(position: [0, 0, leg.side * 0.72], to: field).z
        let sole = puppet.convert(position: [support.x, height, depth], from: field)
        leg.pose(hip: hip, centre: sole - [0.24, -0.64, 0], pitch: 0)
        return true
    }

    private func bracePose(_ brace: MobileDioramaCharge.Brace?, fraction: Float)
        -> (kind: MobileDioramaCharge.Kind, grounded: Bool, pose: DioramaChargeMotion.Brace)? {
        guard let brace else { return nil }
        let motionKind: DioramaChargeMotion.Kind = switch brace.kind {
        case .bomber: .bomber
        case .blastBomber: .blastBomber
        case .stoner: .stoner
        }
        var poseFrame = Float(brace.frame)
        if !reducedEffects, let prior = braceFrom, prior.kind == brace.kind, prior.grounded == brace.grounded,
           prior.releaseFrame == brace.releaseFrame, (0...1).contains(brace.frame - prior.frame) {
            poseFrame = DioramaTickMotion.frame(from: prior.frame, to: brace.frame, cycle: nil, fraction: fraction)
        }
        return (brace.kind, brace.grounded,
                DioramaChargeMotion.brace(motionKind, frame: poseFrame, releaseFrame: brace.releaseFrame,
                                           grounded: brace.grounded, reducedMotion: reducedEffects))
    }

    private func drawFuse(_ seconds: Int?) {
        guard let seconds else {
            fuseLabel?.root.isEnabled = false
            return
        }
        if fuseLabel == nil {
            let label = DioramaFuseLabel()
            root.addChild(label.root)
            fuseLabel = label
        }
        let crown = head.convert(position: [0, 3.9, 0], to: root)
        fuseLabel?.draw(seconds: seconds, at: crown + [0, 2.1, 1.9])
    }

    private func mood(for gesture: DioramaPuppetAction?) -> DioramaPuppetExpression.Mood {
        switch gesture {
        case .digging, .mining, .bashing, .building, .climbing, .swimming, .cutting, .placing, .operating: .working
        case .blocking: .watchful
        case .falling, .drowning, .ohno, .splatting, .vaporizing, .bracing: .worried
        case .exiting, .floating, .shrugging, .dancing, .soaring: .delighted
        default: reliefAge < 0.82 && reliefStrength > 0 ? .delighted : .curious
        }
    }

    private func identityBeat(for sample: Sample, subframe: Float) -> DioramaIdentityMotion.Beat {
        guard let cue = sample.identityCue, sample.walking || sample.gesture == .falling,
              !sample.isWarping, sample.flight == nil, sample.jump == nil, sample.launch == nil,
              sample.hazardContact?.tick != sample.tick else { return .rest }
        let side = Float(cue.source.x - cue.point.x) * sample.facing
        return DioramaIdentityMotion.beat(cue.kind.motion, age: Float(sample.tick - cue.tick) + subframe,
                                         duration: NeoLemmixIdentityCue.lifetime, airborne: sample.airborne,
                                         sourceSide: side, reducedMotion: reducedEffects)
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
        leftArm.pose(toward: nearTarget)
        rightArm.pose(toward: farTarget)
    }

    private static func blockerPost(for sample: Sample, frame: Float, fraction: Float, reducedMotion: Bool) -> DioramaBlockerMotion.Post {
        let near = sample.blocker?.left
        let far = sample.blocker?.right
        let nearAge = near.map { Float(sample.tick - $0.tick) + fraction }
        let farAge = far.map { Float(sample.tick - $0.tick) + fraction }
        return DioramaBlockerMotion.post(frame: frame, nearTurn: nearAge, farTurn: farAge, reducedMotion: reducedMotion)
    }

    private func guideTorso(to grip: SIMD3<Float>, in field: Entity, limit: Float) -> SIMD2<Float> {
        let goal = puppet.convert(position: grip, from: field)
        let shoulder = body.position + body.orientation.act([0.31, 1.96 * body.scale.y, 0])
        let difference = SIMD2(goal.x - shoulder.x, goal.y - shoulder.y)
        let reach = simd_length(difference)
        guard reach > 1.18 else { return .zero }
        let shift = difference * (min(limit, reach - 1.18) / reach)
        body.position += [shift.x, shift.y, 0]
        return shift
    }

    private func poseWrench(turn: Float?) {
        guard let turn else {
            wrench?.isEnabled = false
            return
        }
        if wrench == nil {
            let tool = DioramaPuppetTools.wrench.clone(recursive: true)
            body.addChild(tool)
            wrench = tool
        }
        wrench?.isEnabled = true
        wrench?.position = leftArm.grip.position(relativeTo: body)
        wrench?.orientation = .init(angle: -1.47 + turn, axis: [0, 0, 1])
    }

    private func poseTool(_ grip: DioramaPuppetAction.Grip?, lean: Float) {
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
            case .mallet, .canopy: puppet.addChild(tool)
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
        case .mallet:
            tool.position = leftArm.grip.position(relativeTo: puppet)
            tool.orientation = .init(angle: grip.pitch + lean, axis: [0, 0, 1])
        }
    }

    private func poseClod(in stroke: DioramaDiggerStroke?) {
        guard let stroke, stroke.holdsLeftClod || stroke.holdsRightClod else {
            heldClod?.isEnabled = false
            return
        }
        let hand = stroke.holdsLeftClod ? leftArm.grip : rightArm.grip
        let clay = heldClod ?? DioramaPuppetTools.clod()
        if clay.parent !== hand { hand.addChild(clay) }
        heldClod = clay
        clay.position = [0.25, 0.12, 0]
        clay.isEnabled = true
    }

    private func poseHair(_ section: Entity, angles: SIMD2<Float>) {
        section.orientation = .init(angle: angles.x, axis: [0, 0, 1])
            * .init(angle: angles.y, axis: [1, 0, 0])
    }

    private func rebuildFeedback(_ state: MobileAssignmentState?, cue: DioramaTargetCue) {
        feedback.children.removeAll()
        feedback.isEnabled = cue != .hidden
        switch cue {
        case .hidden: return
        case .confirmed:
            feedback.isEnabled = confirmationAge < 0.24
            let light = mark([1.9, 0.47, 0.47], UIColor(red: 0.79, green: 0.96, blue: 0.51, alpha: 1))
            light.position.y = 4.76
            feedback.addChild(light)
        case .focused:
            let ready = state == .eligible
            let color = UIColor(red: 1, green: ready ? 0.89 : 0.66, blue: 0.39, alpha: 1)
            for side: Float in [-1, 1] {
                let tab = mark([ready ? 1.42 : 0.65, 0.42, 0.37], color)
                tab.position = [side * 3.44, -4.13, 0]
                tab.orientation = .init(angle: side * (ready ? 0.61 : 1.10), axis: [0, 0, 1])
                feedback.addChild(tab)
            }
        }
    }

    private func mark(_ size: SIMD3<Float>, _ color: UIColor) -> ModelEntity {
        ModelEntity(mesh: .generateBox(size: size), materials: [UnlitMaterial(color: color)])
    }

}
