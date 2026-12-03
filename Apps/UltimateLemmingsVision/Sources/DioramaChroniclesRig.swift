import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

extension MobileDioramaChroniclesTool {
    var handTool: Kind? {
        if let work {
            if work.tool == .bricks && work.contact?.outcome == .terrain { return nil }
            return work.tool
        }
        if let gesture, gesture.age == 0, case .release = gesture.motion { return nil }
        return carried == worn ? nil : carried
    }

    var releaseFacing: Float? {
        guard let gesture, gesture.age < 2, case let .release(facing) = gesture.motion else { return nil }
        return facing < 0 ? -1 : 1
    }

    func pose(reducedMotion: Bool) -> DioramaSkillPose? {
        if let work {
            let impact: DioramaSkillPose.WorkImpact? = work.contact.map { $0.outcome == .steel ? .steel : .terrain }
            return .terrainWork(direction: [abs(work.direction.x), work.direction.y], frame: work.frame,
                                cycle: work.cycle, placing: work.tool == .bricks, impact: impact,
                                reducedMotion: reducedMotion)
        }
        guard let gesture else { return nil }
        let motion: DioramaSkillPose.ToolGesture = switch gesture.motion {
        case .collect: .collect
        case .drop: .drop
        case .release: gesture.tool == .bomb ? .putDown : gesture.tool == .grenade ? .throwItem : .push
        }
        return .equipmentGesture(motion, age: gesture.age, reducedMotion: reducedMotion)
    }

}

@MainActor
final class DioramaChroniclesRig {
    private let puppet: Entity
    private let body: Entity
    private let near: Entity
    private let far: Entity
    private let held = Entity()
    private let worn = Entity()
    private var handTool: MobileDioramaChroniclesTool.Kind?
    private var aidTool: MobileDioramaChroniclesTool.Kind?

    init(puppet: Entity, body: Entity, near: Entity, far: Entity) {
        self.puppet = puppet
        self.body = body
        self.near = near
        self.far = far
        puppet.addChild(held)
        puppet.addChild(worn)
    }

    func draw(_ gear: MobileDioramaChroniclesTool?, pose: DioramaSkillPose?, mount: SIMD3<Float>?, stowsUmbrella: Bool) {
        let equipped = gear?.handTool
        let visible = stowsUmbrella && equipped == .umbrella ? nil : equipped
        if handTool != visible {
            handTool = visible
            held.children.removeAll()
            if let handTool {
                let item = DioramaChroniclesTools.make(handTool)
                item.name = "chronicles-held-\(handTool)"
                held.addChild(item)
            }
        }
        let aid = gear?.worn == .umbrella ? nil : gear?.worn
        if aidTool != aid {
            aidTool = aid
            worn.children.removeAll()
            if let aid {
                let item = DioramaChroniclesTools.make(aid)
                item.name = "chronicles-worn-\(aid)"
                worn.addChild(item)
            }
        }
        guard handTool != nil || aid != nil else { return }
        let front = near.position(relativeTo: puppet)
        let back = far.position(relativeTo: puppet)
        if let handTool {
            let twoHands = gear?.work?.tool == .bricks
            held.position = twoHands ? (front + back) * 0.5 : front
            let pitch = gear?.work != nil ? pose?.toolPitch ?? 0 : handTool == .spade ? 0.47 : 0
            held.orientation = .init(angle: pitch, axis: [0, 0, 1])
        }
        switch aid {
        case .sucker, .shimmy:
            if let mount {
                worn.position = mount
                worn.orientation = .init(angle: 0, axis: [0, 1, 0])
            } else {
                worn.position = (front + back) * 0.5
                let span = front - back
                if simd_length_squared(span) > 0.001 {
                    worn.orientation = .init(from: [0, 0, 1], to: simd_normalize(span))
                }
            }
        case .swimmer:
            worn.position = body.position + [0, 0.37, 0]
            worn.orientation = body.orientation * .init(angle: .pi / 2, axis: [1, 0, 0])
        default: break
        }
    }
}
