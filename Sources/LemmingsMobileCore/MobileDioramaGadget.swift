import NxlvKit

public struct MobileDioramaTrap: Equatable, Sendable {
    public enum Style: Equatable, Sendable { case classic, tribes, timedTribes, chronicles, neo, oneShot }
    public enum Phase: Equatable, Sendable {
        case ready, opening, open, closing, reopening, striking, spent, disarmed
    }

    public let id: Int
    public let style: Style
    public let phase: Phase
    public let frame: Int
    public let frames: Int
    public let progress: Float

    static func classic(_ trigger: ClassicDOSTrigger, cooldown: Int, hitThisTick: Bool) -> Self {
        let striking = cooldown > 0 || hitThisTick
        let frame = striking ? max(0, trigger.trapResetTicks - cooldown - 1) : 0
        let frames = max(1, trigger.trapResetTicks - 1)
        return .init(id: trigger.id, style: .classic, phase: striking ? .striking : .ready,
                     frame: frame, frames: frames, progress: gadgetProgress(frame, over: frames - 1))
    }

    static func tribes(_ object: Lemmings2InteractiveObject, in runtime: Lemmings2Runtime) -> Self {
        let frame = runtime.objectFrames[object.id] ?? 0
        if object.kind == .timedTrap, let trap = runtime.timedTraps[object.id] {
            let phase: Phase
            switch trap.mode {
            case 2: phase = .opening
            case 3: phase = .open
            case 4: phase = .closing
            case 5: phase = .reopening
            default: phase = .ready
            }
            let openness = frame < object.minimumFrame ? gadgetProgress(frame, over: object.minimumFrame)
                : 1 - gadgetProgress(frame - object.maximumFrame, over: object.frameCount - object.maximumFrame)
            return .init(id: object.id, style: .timedTribes, phase: phase,
                         frame: frame, frames: object.frameCount, progress: openness)
        }
        return .init(id: object.id, style: .tribes,
                     phase: runtime.isInteractiveObjectActive(id: object.id) ? .striking : .ready,
                     frame: frame, frames: object.frameCount,
                     progress: gadgetProgress(frame - 1, over: object.frameCount - 2))
    }

    static func chronicles(_ trap: Lemmings3Runtime.Trap, in runtime: Lemmings3Runtime) -> Self {
        let frame = runtime.trapFrame(id: trap.id)
        return .init(id: trap.id, style: .chronicles, phase: runtime.trapAge(trap) == nil ? .ready : .striking,
                     frame: frame, frames: trap.frameCount,
                     progress: gadgetProgress(frame - trap.startFrame, over: trap.frameCount - trap.startFrame - 1))
    }

    static func neo(_ zone: NeoLemmixZone, in simulation: NeoLemmixSimulation, hitThisTick: Bool) -> Self {
        let animation = simulation.gadgetAnimation(id: zone.id)
        let frames = zone.animationFrames ?? 1
        let oneShot = zone.effect == .oneShotTrap
        let phase: Phase
        if animation.active || animation.busy || hitThisTick {
            phase = .striking
        } else if simulation.disabledZoneIDs.contains(zone.id) {
            // Older saves include the native idle frame and any actor still fixing the trap.
            let disarmed = !oneShot || simulation.disarmedTrapIDs?.contains(zone.id) == true || animation.frame > 0
                || (zone.isDisarmable && simulation.lemmings.contains { $0.action == .disarming && $0.targetZoneID == zone.id })
            phase = disarmed ? .disarmed : .spent
        } else {
            phase = .ready
        }
        let cycleEnded = animation.frame == 0 && animation.busy && !animation.active && !hitThisTick
        let progress = cycleEnded ? 1 : gadgetProgress(animation.frame - 1, over: frames - 2)
        return .init(id: zone.id, style: oneShot ? .oneShot : .neo, phase: phase,
                     frame: animation.frame, frames: frames, progress: progress)
    }
}

public struct MobileDioramaButton: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case ready, pressing, pressed }

    public let id: Int
    public let phase: Phase
    public let frame: Int
    public let frames: Int

    public var progress: Float {
        switch phase {
        case .ready: 0
        case .pressing: gadgetProgress(frame - 2, over: frames - 2)
        case .pressed: 1
        }
    }

    init(_ zone: NeoLemmixZone, in simulation: NeoLemmixSimulation) {
        let animation = simulation.gadgetAnimation(id: zone.id)
        id = zone.id
        phase = simulation.disabledZoneIDs.contains(id) ? (animation.active ? .pressing : .pressed) : .ready
        frame = animation.frame
        frames = zone.animationFrames ?? 1
    }
}

public struct MobileDioramaExitGate: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case locked, opening, open, exhausted }

    public let id: Int
    public let phase: Phase
    public let frame: Int
    public let frames: Int
    public let remaining: Int?
    public let isLockable: Bool

    public var progress: Float {
        switch phase {
        case .locked: 0
        case .opening: gadgetProgress(frame - 2, over: frames - 2)
        case .open, .exhausted: 1
        }
    }

    init(_ zone: NeoLemmixZone, in simulation: NeoLemmixSimulation, locked: Bool, remaining: Int?) {
        let animation = simulation.gadgetAnimation(id: zone.id)
        id = zone.id
        self.remaining = remaining
        isLockable = zone.effect == .lockedExit
        frame = animation.frame
        frames = zone.animationFrames ?? 1
        if remaining == 0 { phase = .exhausted }
        else if locked { phase = .locked }
        else { phase = animation.active ? .opening : .open }
    }
}

public struct MobileDioramaDisarming: Equatable, Sendable {
    public let frame: Int
    public var frames: Int { NeoLemmixRules.disarmTicks }

    init?(_ actor: NeoLemmixLemming) {
        guard actor.action == .disarming else { return nil }
        frame = actor.actionProgress
    }
}

private func gadgetProgress(_ frame: Int, over duration: Int) -> Float {
    Float(min(max(0, frame), max(1, duration))) / Float(max(1, duration))
}
