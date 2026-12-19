import NxlvKit

public struct MobileDioramaMechanism: Equatable, Sendable {
    public enum Kind: String, Sendable { case trampoline, launcher, valve }
    public enum Phase: Sendable { case ready, cycling, powered, off }
    public enum Direction: Sendable { case left, right, relative, vertical }

    public struct ValveTurn: Equatable, Sendable {
        public let actorID: Int
        public let frame: Int
        public var frames: Int { Lemmings2Runtime.valveTurnFrames }
    }

    public let id: Int
    public let kind: Kind
    public let phase: Phase
    public let frame: Int
    public let frames: Int
    public let regions: [MobileRect]
    public let direction: Direction
    public let verticalSpeed: Int
    public let circuitID: Int?
    public let contact: LemmingGadgetCue?
    public let regionContacts: [LemmingGadgetCue?]
    public let turn: ValveTurn?

    init?(_ object: Lemmings2InteractiveObject, in runtime: Lemmings2Runtime,
          controlled: Bool, contacts: [LemmingGadgetCue], operator actor: Lemmings2Runtime.Lemming?) {
        let active = runtime.isInteractiveObjectActive(id: object.id)
        switch object.kind {
        case .trampoline:
            kind = .trampoline
            phase = active ? .cycling : .ready
            circuitID = nil
        case .launcher:
            kind = .launcher
            if object.flags & 2 != 0 { phase = active ? .cycling : .ready }
            else { phase = active ? .powered : .off }
            circuitID = controlled ? object.id : nil
        case .valve:
            guard let link = object.linkedID else { return nil }
            kind = .valve
            phase = runtime.isInteractiveObjectActive(id: link) ? .powered : .off
            circuitID = link
        case .trap, .timedTrap, .teleporter, .autoFiller: return nil
        }
        id = object.id
        frame = runtime.objectFrames[id] ?? 0
        frames = object.frameCount
        regions = object.triggers.map {
            .init(x: Double($0.x), y: Double($0.y), width: Double($0.width), height: Double($0.height))
        }
        if object.velocityX == 0 { direction = .vertical }
        else if object.flags & 1 == 0 { direction = .relative }
        else { direction = object.velocityX < 0 ? .left : .right }
        verticalSpeed = object.velocityY
        contact = contacts.last
        regionContacts = kind == .launcher ? object.triggers.map { region in
            contacts.last { region.contains($0.x, $0.y) }
        } : []
        turn = actor.map { .init(actorID: $0.id, frame: $0.age) }
    }
}

public struct MobileDioramaLaunch: Equatable, Sendable {
    public let contact: LemmingGadgetCue
    public let impulse: LemmingGadgetCue.Impulse
    public let velocity: LemmingGadgetCue.Impulse
    public let age: Int

    static func tribes(_ actor: Lemmings2Runtime.Lemming, cue: LemmingGadgetCue?, tick: Int) -> Self? {
        guard [.jumping, .tumbling, .hopping].contains(actor.state),
              let air = actor.air, let cue, let impulse = cue.impulse, cue.tick <= tick else { return nil }
        return .init(contact: cue, impulse: impulse,
                     velocity: .init(x: Int(air.velocityX), y: Int(air.velocityY)), age: tick - cue.tick)
    }
}
