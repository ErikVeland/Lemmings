extension Lemmings3Runtime {
    /// Short actions can begin and end on the same simulation tick. Replays
    /// reproduce these cues from commands and contacts, without extra inputs.
    struct AnimationCue: Sendable {
        enum Action: Sendable {
            case turn, releaseBlock, land, foldUmbrella
            case pickUp(atFeet: Bool), putDown(atFeet: Bool), throwTool, palmStrike
            case enterWater, swimTurn, leaveWater, climbOver(rise: Int)
            case finishBricks(vertical: Bool)
            case trap(Int?, dx: Int, dy: Int)
        }
        let action: Action
        let start: Int

        func pose(for actor: Lemming, at tick: Int) -> Lemmings3ActorPose? {
            switch action {
            case .trap: guard actor.state == .trapped else { return nil }
            case .enterWater, .swimTurn: guard actor.state == .swimming else { return nil }
            default: guard actor.state == .walking else { return nil }
            }
            return pose(at: tick, side: actor.direction < 0 ? 1 : 0)
        }

        // LEMDATA3.DAT stores the samples in countdown order. The numbers
        // below are zero-based frame positions within each TRIBE strip.
        func pose(at tick: Int, side: Int) -> Lemmings3ActorPose? {
            let t = tick - start
            guard t >= 0 else { return nil }
            func sample(_ strip: Int, _ frame: Int, y: Int = 0) -> Lemmings3ActorPose {
                .init(animation: strip, frame: frame, offsetX: 0, offsetY: y)
            }
            switch action {
            case .turn where t < 8:
                return t == 7 ? sample(side, 0) : sample(2, (1 - side) * 7 + t)
            case .releaseBlock where t < 6:
                return sample(14, 8 * side + t)
            case .land where t < 6:
                return t == 5 ? sample(side, 4) : sample(4, 5 * side + t)
            case .foldUmbrella where t < 7:
                if t < 3 { return sample(41 + side, 10 + t) }
                return t == 6 ? sample(side, 4) : sample(4, 5 * side + t - 1)
            case .pickUp(true) where t < 14:
                return t == 13 ? sample(side, 4) : sample(20 + side, t)
            case .pickUp(false) where t < 16:
                return t == 15 ? sample(side, 4) : sample(18 + side, t)
            case .putDown(true) where t < 14:
                if t == 0 { return sample(side, 5) }
                return t == 13 ? sample(side, 4) : sample(20 + side, 13 - t)
            case .putDown(false) where t < 16:
                return sample(18 + side, t == 15 ? 16 : 14 - t)
            case .throwTool where t < 13:
                return sample(45 + side, t)
            case .palmStrike where t < 11:
                return sample(34, side * 4 + min(3, max(0, t - 2)))
            case .enterWater where t < 11:
                return sample(56 + side, t, y: [3, 7, 9, 11, 12, 12, 12, 11, 9, 7, 6][t])
            case .swimTurn where t < 8:
                return sample(53, (1 - side) * 8 + t, y: 4)
            case .leaveWater where t < 21:
                let strip = 49 + 2 * side
                if t >= 16 { return sample(strip + 1, t - 16) }
                return sample(strip, t, y: [11, 9, 11, 10, 10, 10, 11, 11, 9, 8, 6, 5, 1, 0, 0, 0][t])
            case .climbOver(let rise) where t < 16:
                let lift = [0, 1, 3, 4, 6, 8, 10][min(t, 6)]
                let strip = 36 + 3 * side
                return sample(t == 0 ? strip : strip + 1, max(0, t - 1), y: max(0, rise - lift))
            case .finishBricks(false) where t < 8:
                return sample(22, 8 * side + t)
            case .finishBricks(true) where t < 9:
                if t == 0 { return sample(23, 15) }
                return sample(22, [2, 3, 4, 4, 5, 5, 6, 2][t - 1])
            case .trap(let subtype, let dx, let dy):
                guard let pose = Self.victim(subtype, side: side, elapsed: t) else { return nil }
                return .init(animation: pose.animation, frame: pose.frame,
                             offsetX: dx + pose.offsetX, offsetY: dy + pose.offsetY)
            default: return nil
            }
        }

        // The object cycle controls rearming. The victim has a separate
        // sequence and can disappear before the object returns to rest.
        private static func victim(_ subtype: Int?, side: Int, elapsed t: Int) -> Lemmings3ActorPose? {
            let anchor = side == 0 ? -4 : 4
            func sample(_ strip: Int, _ frame: Int, x: Int) -> Lemmings3ActorPose {
                .init(animation: strip, frame: frame, offsetX: x, offsetY: 0)
            }
            switch subtype {
            case 2, 4, nil:
                return t < 3 ? sample(11, side * 6 + t, x: anchor) : nil
            case 3 where t < 11:
                return sample(84 + side, t, x: anchor)
            case 5 where t < 27:
                let strip = 86 + side * 2
                if t >= 15 { return sample(strip + 1, t - 15, x: anchor) }
                let frame = [1, 2, 4, 6, 7, 8, 9, 10, 11, 12, 13, 13, 13, 14, 15][t]
                return sample(strip, frame, x: anchor + (t < 11 ? 0 : [1, 1, 3, 5][t - 11]))
            case 6 where t < 11:
                return sample(84 + side, t < 7 ? t : t + 1, x: anchor)
            case 7 where t < 24:
                return sample(80 + 2 * side + t / 18, t % 18, x: anchor)
            case 8:
                let x = side == 0 ? [-3, -2, -1, 0, 1, 2, 3, 5, 6, 7, 6, 7] : [2, 1, 0, 1, 2, 4, 8, 8]
                guard t < x.count else { return nil }
                if side == 0 && t == 0 { return sample(0, 0, x: x[t]) }
                return sample(84 + side, t - 1 + side, x: x[t])
            case 9 where t < 29:
                if t >= 19 { return sample(83, (t - 19) / 2, x: 0) }
                return sample(80 + 2 * side, t, x: t < 2 ? 2 - 4 * side : 0)
            case 10 where t < 20:
                return sample(86 + 2 * side + t / 16, t % 16, x: anchor)
            default: return nil
            }
        }
    }
}

extension Lemmings3Runtime.Fireball {
    public static let animation = 90
    public var animationFrame: Int {
        (direction < 0 ? 3 : 0) + [0, 1, 2, 1][(age / 2) % 4]
    }
}
