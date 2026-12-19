import NxlvKit

public struct MobileDioramaWarpTransit: Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case departing, arriving }

    public let stage: Stage
    public let frame: Int
    public let frames: Int

    static func tribes(_ actor: Lemmings2Runtime.Lemming) -> Self? {
        guard actor.state == .teleporting else { return nil }
        let transfer = Lemmings2Runtime.teleportTransferPose
        if actor.work == 0 { return .init(stage: .departing, frame: actor.pose, frames: transfer) }
        return .init(stage: .arriving, frame: transfer - actor.pose,
                     frames: transfer - Lemmings2Runtime.teleportReleasePose)
    }

    static func portal(_ actor: NeoLemmixLemming) -> Self? {
        guard let frame = actor.portalWarpFrame else { return nil }
        let transfer = NeoLemmixRules.portalTransferFrame
        if frame < transfer { return .init(stage: .departing, frame: frame - 1, frames: transfer - 1) }
        return .init(stage: .arriving, frame: frame - transfer, frames: NeoLemmixRules.portalReleaseFrame - transfer)
    }
}

public struct MobileDioramaWarpGadget: Equatable, Sendable {
    public enum Role: String, Sendable { case sender, receiver, portal, tribes }
    public enum State: Equatable, Sendable { case idle, waiting, sending, receiving, settling }

    public let id: Int
    public let pair: Int
    public let role: Role
    public let anchor: MobilePoint
    public let state: State
    public let frame: Int
    public let frames: Int

    static func tribes(in runtime: Lemmings2Runtime) -> [Int: Self] {
        let teleporters = runtime.configuration.interactiveObjects.filter { $0.kind == .teleporter }
        guard !teleporters.isEmpty else { return [:] }
        let captures = (runtime.warpCues ?? []).reduce(into: [Int: Int]()) { byActor, cue in
            if cue.phase == .capture { byActor[cue.lemmingID] = cue.gadgetID }
        }
        var activity: [Int: MobileDioramaWarpTransit] = [:]
        for actor in runtime.lemmings {
            guard let transit = MobileDioramaWarpTransit.tribes(actor),
                  let endpoint = transit.stage == .arriving ? actor.interactionID : captures[actor.id] else { continue }
            record(transit, at: endpoint, in: &activity)
        }
        return teleporters.reduce(into: [:]) { sites, object in
            guard let linkedID = object.linkedID else { return }
            let anchor = MobilePoint(x: Double(object.destinationX), y: Double(object.destinationY))
            sites[object.id] = Self(id: object.id, pair: min(object.id, linkedID), role: .tribes,
                                    anchor: anchor, activity: activity[object.id])
        }
    }

    static func neo(in simulation: NeoLemmixSimulation) -> [Int: Self] {
        let zones = simulation.configuration.zones.filter { [.portal, .teleporter, .receiver].contains($0.effect) }
        guard !zones.isEmpty else { return [:] }
        var activity: [Int: MobileDioramaWarpTransit] = [:]
        var occupiedReceivers: Set<Int> = []
        for actor in simulation.lemmings where actor.isActive {
            if actor.action == .teleporting, let target = actor.teleportTargetZoneID { occupiedReceivers.insert(target) }
            guard let transit = MobileDioramaWarpTransit.portal(actor), let endpoint = actor.lastPortalZoneID else { continue }
            record(transit, at: endpoint, in: &activity)
        }
        return zones.reduce(into: [:]) { sites, zone in
            let pair = zone.pairing ?? zone.id
            if zone.effect == .portal {
                let foot = zone.portalLanding
                sites[zone.id] = Self(id: zone.id, pair: pair, role: .portal,
                                     anchor: .init(x: Double(foot.x), y: Double(foot.y)), activity: activity[zone.id])
                return
            }
            let isReceiver = zone.effect == .receiver
            let animation = simulation.gadgetAnimation(id: zone.id)
            let frames = max(1, zone.animationFrames ?? 1)
            let key = zone.keyFrame.flatMap { $0 > 0 ? $0 : nil } ?? frames
            let state: State
            if !animation.active { state = animation.busy ? .waiting : .idle }
            else if isReceiver { state = occupiedReceivers.contains(zone.id) ? .receiving : .settling }
            else { state = animation.frame < key ? .sending : .settling }
            let foot = isReceiver ? NeoLemmixPoint(x: zone.bounds.x, y: zone.bounds.y) : zone.portalLanding
            sites[zone.id] = Self(id: zone.id, pair: pair, role: isReceiver ? .receiver : .sender,
                                  anchor: .init(x: Double(foot.x), y: Double(foot.y)), state: state,
                                  frame: animation.frame, frames: state == .sending ? key : frames)
        }
    }

    private init(id: Int, pair: Int, role: Role, anchor: MobilePoint, state: State, frame: Int, frames: Int) {
        self.id = id; self.pair = pair; self.role = role; self.anchor = anchor
        self.state = state; self.frame = frame; self.frames = frames
    }

    private init(id: Int, pair: Int, role: Role, anchor: MobilePoint, activity: MobileDioramaWarpTransit?) {
        let state: State = activity.map { $0.stage == .arriving ? .receiving : .sending } ?? .idle
        self.init(id: id, pair: pair, role: role, anchor: anchor, state: state,
                  frame: activity?.frame ?? 0, frames: activity?.frames ?? 1)
    }

    private static func record(_ transit: MobileDioramaWarpTransit, at id: Int, in activity: inout [Int: MobileDioramaWarpTransit]) {
        if let current = activity[id] {
            if current.stage == .arriving && transit.stage == .departing { return }
            if current.stage == transit.stage && current.frame >= transit.frame { return }
        }
        activity[id] = transit
    }
}
