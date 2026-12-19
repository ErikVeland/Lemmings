import NxlvKit

public struct MobileDioramaTraversal: Equatable, Sendable {
    public enum Kind: Sendable {
        case climb, rock, sucker, shimmy, hook, hang, transfer, hoist, lower, slide, reach, hookReach
    }

    public struct Contact: Equatable, Sendable {
        public enum Face: Sendable {
            case left, right, underside, top

            public var outward: SIMD2<Int> {
                switch self {
                case .left: [-1, 0]
                case .right: [1, 0]
                case .underside: [0, 1]
                case .top: [0, -1]
                }
            }
        }

        public let x: Int
        public let y: Int
        public let face: Face

        public var point: MobilePoint {
            let normal = face.outward
            return .init(x: Double(x) + 0.5 + 0.5 * Double(normal.x),
                         y: Double(y) + 0.5 + 0.5 * Double(normal.y))
        }
    }

    public let kind: Kind
    public let frame: Int
    public let startFrame: Int
    public let cycle: Int
    public let slope: Int
    public let grip: Contact?
    public let boot: Contact?
    public let ledgeInward: Int

    private typealias Solid = (Int, Int) -> Bool

    static func classic(_ actor: ClassicDOSLemming, in terrain: ClassicDOSTerrain) -> Self? {
        guard actor.action == .climbing || actor.action == .hoisting else { return nil }
        let x = actor.foot.x, y = actor.foot.y, direction = actor.direction.delta
        let solid: Solid = { terrain.isSolid(x: $0, y: $1) }
        let frame = actor.animationFrame
        if actor.action == .hoisting {
            return ledge(.hoist, frame: frame, x: x, row: y, inward: direction, solid: solid)
        }
        return wall(.climb, frame: frame, x: x, y: y, inward: direction, solid: solid)
    }

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime) -> Self? {
        let x = actor.x, y = actor.y, direction = actor.direction, frame = actor.age
        switch actor.state {
        case .climbing:
            return wall(.climb, frame: frame, x: x, y: y, inward: direction, solid: runtime.isSolid)
        case .rockClimbing:
            return wall(.rock, frame: frame, x: x, y: y, inward: direction, slope: actor.pose, solid: runtime.isSolid)
        case .hoisting:
            return ledge(.hoist, frame: frame, x: x, row: y, inward: direction, solid: runtime.isSolid)
        case .sliding:
            if frame < 9, exposed(x - direction, y, face: .top, solid: runtime.isSolid) != nil {
                return ledge(.lower, frame: frame, x: x - direction, row: y, inward: -direction, solid: runtime.isSolid)
            }
            return wall(.slide, frame: actor.pose, cycle: 3, x: x - direction, y: y, inward: -direction,
                        solid: runtime.isSolid)
        case .shimming:
            return ceiling(.shimmy, frame: frame, startFrame: 5, cycle: 20, x: x, y: y, probes: [9, 10, 8, 11, 12],
                           solid: runtime.isSolid)
        case .hanging:
            return ceiling(.hang, frame: frame, x: x, y: y, probes: [10, 9, 11], solid: runtime.isSolid)
        case .climbingTransfer:
            return ceiling(.transfer, frame: frame, cycle: 5, x: x, y: y, probes: [9, 8, 10], solid: runtime.isSolid)
        case .shimmyJump:
            return .init(.reach, frame: frame)
        default: return nil
        }
    }

    static func chronicles(_ actor: Lemmings3Runtime.Lemming, in runtime: Lemmings3Runtime) -> Self? {
        switch actor.state {
        case .climbing:
            return wall(actor.mobilityTool == .sucker ? .sucker : .climb, frame: actor.age, cycle: 5,
                        x: actor.x + actor.direction, y: actor.y, inward: actor.direction, solid: runtime.isSolid)
        case .shimmying:
            return ceiling(.hook, frame: actor.age, x: actor.x, y: actor.y, probes: [16], solid: runtime.isSolid)
        case .jumping where actor.mobilityTool == .shimmy:
            return .init(.hookReach, frame: actor.age, cycle: 12)
        default: return nil
        }
    }

    static func neo(_ actor: NeoLemmixLemming, in terrain: NeoLemmixTerrain) -> Self? {
        guard actor.portalWarpFrame == nil else { return nil }
        let x = actor.position.x, y = actor.position.y, direction = actor.direction.rawValue
        let solid: Solid = { terrain.isSolid(x: $0, y: $1) }
        let frame = actor.animationFrame
        switch actor.action {
        case .climbing:
            return wall(.climb, frame: frame, x: x, y: y, inward: direction, solid: solid)
        case .shimmying:
            return ceiling(.shimmy, frame: frame, cycle: 20, x: x, y: y, probes: [9, 10, 8], solid: solid)
        case .hoisting:
            return ledge(.hoist, frame: frame, x: x, row: y, inward: direction, solid: solid)
        case .dehoisting:
            return ledge(.lower, frame: frame, x: x, row: actor.dehoistPinY ?? y, inward: direction, solid: solid)
        case .sliding:
            return wall(.slide, frame: frame, cycle: 3, x: x, y: y, inward: direction, solid: solid)
        case .reaching:
            return .init(.reach, frame: frame)
        default: return nil
        }
    }

    private init(_ kind: Kind, frame: Int, startFrame: Int = 0, cycle: Int = 8, slope: Int = 0,
                 grip: Contact? = nil, boot: Contact? = nil, ledgeInward: Int = 0) {
        self.kind = kind
        self.frame = frame
        self.startFrame = startFrame
        self.cycle = cycle
        self.slope = slope
        self.grip = grip
        self.boot = boot
        self.ledgeInward = ledgeInward
    }

    private static func exposed(_ x: Int, _ y: Int, face: Contact.Face, solid: Solid) -> Contact? {
        let normal = face.outward
        guard solid(x, y), !solid(x + normal.x, y + normal.y) else { return nil }
        return .init(x: x, y: y, face: face)
    }

    private static func wall(_ kind: Kind, frame: Int, cycle: Int = 8, x: Int, y: Int, inward: Int,
                             slope: Int = 0, solid: Solid) -> Self {
        let face: Contact.Face = inward > 0 ? .left : .right
        let offsets = kind == .rock ? [0, 1, 2, -1] : [0, -1, 1]
        let step = frame % cycle
        let shoulder = kind == .slide ? 4 : step < (cycle + 1) / 2 ? 5 : 6
        let sole = kind == .slide ? 1 : step < (cycle + 1) / 2 ? 2 : 1
        func contact(at height: Int) -> Contact? {
            for rise in [0, 1, -1, 2, -2] {
                for offset in offsets {
                    if let hit = exposed(x + offset * inward, y - height - rise, face: face, solid: solid) { return hit }
                }
            }
            return nil
        }
        return .init(kind, frame: frame, cycle: cycle, slope: slope, grip: contact(at: shoulder), boot: contact(at: sole))
    }

    private static func ceiling(_ kind: Kind, frame: Int, startFrame: Int = 0, cycle: Int = 8,
                                x: Int, y: Int, probes: [Int], solid: Solid) -> Self {
        let grip = probes.compactMap { exposed(x, y - $0, face: .underside, solid: solid) }.first
        return .init(kind, frame: frame, startFrame: startFrame, cycle: cycle, grip: grip)
    }

    private static func ledge(_ kind: Kind, frame: Int, x: Int, row: Int, inward: Int, solid: Solid) -> Self {
        var nearestShelf: Contact?
        for shift in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6, 7, -7, 8, -8, 9, -9, -10] {
            for offset in [0, 1, -1, 2] {
                let column = x + offset * inward
                guard let top = exposed(column, row + shift, face: .top, solid: solid) else { continue }
                if !solid(column - inward, row + shift) {
                    return .init(kind, frame: frame, grip: top, boot: top, ledgeInward: inward)
                }
                if nearestShelf == nil { nearestShelf = top }
            }
        }
        return .init(kind, frame: frame, grip: nearestShelf, boot: nearestShelf, ledgeInward: inward)
    }
}
