/// One presentation sample from the original TRIBE animation bank.
/// Offsets adjust the bottom centre of the canvas relative to the actor.
public struct Lemmings3ActorPose: Equatable, Sendable {
    public let animation: Int
    public let frame: Int
    public let offsetX: Int
    public let offsetY: Int

    // LEMDATA3.DAT includes repeated holds in the suction cup cycle.
    private static let climb = [0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 7, 7, 7, 7, 7, 8, 9, 10, 11, 0]

    /// The Mac and mobile renderers supply their own decoded frame counts.
    /// A partial bank can still show the walker for the requested direction.
    public static func select(_ actor: Lemmings3Runtime.Lemming, in game: Lemmings3Runtime? = nil,
                              frameCount: (Int) -> Int) -> Self? {
        guard actor.active else { return nil }
        let left = actor.direction < 0
        let side = left ? 1 : 0
        let age = max(0, actor.age)
        let phase = max(0, age - 1)
        if let game, let cue = game.animationCues[actor.id],
           let pose = cue.pose(for: actor, at: game.tick), pose.frame < frameCount(pose.animation) {
            return pose
        }
        var animation = side
        var frame = age
        var x = 0, y = 0
        switch actor.state {
        case .walking:
            if actor.charmedBy != nil { animation = 72 + side }
        case .falling:
            // Hold the last falling pose until the simulation records contact.
            animation = 3
            frame = 4 + side * 5 + min(4, phase)
        case .blocking:
            if age < 6 {
                animation = 11
                frame = side * 6 + age
            } else {
                animation = 12
                frame = age - 6
            }
        case .jumping:
            if actor.mobilityTool == .shimmy {
                animation = left ? 62 : 60
                frame = min(9, age)
            } else {
                animation = 16 + side
                frame = min(17, age)
            }
        case .floating:
            // Hold the open canopy instead of replaying the landing.
            animation = 41 + side
            frame = phase < 9 ? phase : 8 + phase % 2
        case .climbing:
            let start = left ? 38 : 35
            animation = phase < 11 ? start : start + 1
            if phase < 11 { frame = phase }
            else if phase < 15 { frame = phase - 3 }
            else { frame = climb[(phase - 15) % climb.count] }
            x = left ? 2 : -2
        case .shimmying:
            animation = left ? 63 : 61
            frame = (phase % 16 + 4) % 16
            // The hands touch the ceiling 16 pixels above the foot anchor.
            y = 2
        case .swimming:
            animation = 47 + side
            frame = phase
            y = 8 + [0, 0, 1, 1, 2, 2, 1, 1][phase % 8]
        case .drowning:
            // Strip 53 turns a swimmer. The struggle and final sink use 54 and 55.
            let sink = 3 * Int(Lemmings3Runtime.ticksPerSecond) - 17
            animation = phase < sink ? 54 : 55
            let cycle = phase < sink ? phase % 14 : min(16, phase - sink)
            frame = [0, 1, 2, 3, 4, 5, 6, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14][cycle]
            y = 7
        case .building:
            if actor.workDirection == .up {
                animation = 23
                frame = age % 16
            } else {
                animation = 18 + side
                frame = 14 - (age % 8) * 12 / 7
            }
        case .digging:
            // Wind up, strike and recover once per terrain edit.
            let tick = age % 8
            let down = actor.workDirection == .down || (actor.workDirection.dy > 0 && (age / 8).isMultiple(of: 2))
            let up = actor.workDirection.dy < 0
            animation = (tick < 3 ? 24 : down && tick < 5 ? 26 : 28) + side
            if tick < 3 {
                frame = [age < 8 ? 0 : 4, age < 8 ? 3 : 5, up ? 8 : 6][tick]
            } else {
                frame = down ? [1, 5, 7, 9, 12][tick - 3] : [0, 3, 6, 9, 12][tick - 3]
            }
        case .exiting:
            animation = 32 + side
            frame = min(7, phase) * 17 / 7
        case .trapped:
            // The trap can still be moving after its victim has disappeared.
            return nil
        case .saved, .dead:
            return nil
        }
        let count = frameCount(animation)
        if count > 0 {
            return Self(animation: animation, frame: frame % count, offsetX: x, offsetY: y)
        }
        let walkers = frameCount(side)
        guard walkers > 0 else { return nil }
        return Self(animation: side, frame: age % walkers, offsetX: 0, offsetY: 0)
    }
}
