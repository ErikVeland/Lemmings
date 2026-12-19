import NxlvKit

public struct MobileDioramaChroniclesTool: Equatable, Sendable {
    public typealias Kind = Lemmings3Runtime.Tool

    public struct Work: Equatable, Sendable {
        public struct Contact: Equatable, Sendable {
            public let bounds: MobileRect
            public let outcome: Lemmings3Runtime.WorkContact.Outcome
        }

        public let tool: Kind
        public let direction: SIMD2<Float>
        public let frame: Int
        public let cycle: Int
        public let contact: Contact?
    }

    public struct Gesture: Equatable, Sendable {
        public enum Motion: Equatable, Sendable { case collect, drop, release(facing: Int) }
        public let tool: Kind
        public let motion: Motion
        public let age: Int
    }

    public let carried: Kind?
    public let quantity: Int
    public let worn: Kind?
    public let work: Work?
    public let gesture: Gesture?

    static func sample(_ actor: Lemmings3Runtime.Lemming, tick: Int, motion: Lemmings3Runtime.ToolMotion?) -> Self? {
        let worn = actor.mobilityTool ?? (actor.state == .floating ? .umbrella : actor.state == .swimming ? .swimmer : nil)
        var work: Work?
        var gesture: Gesture?
        if let motion {
            let age = tick - motion.tick
            switch motion.event {
            case let .work(contact):
                let bounds = MobileRect(x: Double(contact.x), y: Double(contact.y),
                                        width: Double(contact.width), height: Double(contact.height))
                work = Self.work(tool: motion.tool, direction: contact.direction, frame: actor.age,
                                 contact: .init(bounds: bounds, outcome: contact.outcome))
            case .collect: gesture = .init(tool: motion.tool, motion: .collect, age: age)
            case .drop: gesture = .init(tool: motion.tool, motion: .drop, age: age)
            case let .release(facing): gesture = .init(tool: motion.tool, motion: .release(facing: facing), age: age)
            }
        }
        if work == nil, let tool = actor.tool, actor.state == .building || actor.state == .digging {
            work = Self.work(tool: tool, direction: actor.workDirection, frame: actor.age, contact: nil)
        }
        guard actor.tool != nil || worn != nil || work != nil || gesture != nil else { return nil }
        return Self(carried: actor.tool, quantity: actor.quantity, worn: worn, work: work, gesture: gesture)
    }

    private static func work(tool: Kind, direction: Lemmings3Runtime.Direction, frame: Int, contact: Work.Contact?) -> Work {
        .init(tool: tool, direction: [Float(direction.dx), -Float(direction.dy)], frame: frame,
              cycle: tool.workCycleTicks(in: direction), contact: contact)
    }
}
