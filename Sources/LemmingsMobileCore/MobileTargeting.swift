import Foundation

public enum MobileAssignmentState: String, Codable, Equatable, Sendable {
    case eligible
    case alreadyAssigned
    case unavailable
}

public struct MobileTargetCandidate: Codable, Equatable, Sendable {
    public let id: Int
    public let point: MobilePoint
    /// `-1` faces left and `1` faces right.
    public let direction: Int
    public let assignment: MobileAssignmentState
    public let isBuilding: Bool
    public let isBuilderContinuation: Bool
    public let isBlocking: Bool
    public let isPerformingSkill: Bool
    /// A blocker receiving a native bomb action, including L3's carried explosives.
    public let isBombBlocker: Bool
    public let hasTool: Bool
    /// Level-space pick bounds relative to the candidate's sprite centre.
    public let pointerBounds: MobileRect?

    public init(
        id: Int,
        point: MobilePoint,
        direction: Int,
        assignment: MobileAssignmentState,
        isBuilding: Bool = false,
        isBuilderContinuation: Bool? = nil,
        isBlocking: Bool = false,
        isPerformingSkill: Bool = false,
        isBombBlocker: Bool = false,
        hasTool: Bool = false,
        pointerBounds: MobileRect? = nil
    ) {
        self.id = id
        self.point = point
        self.direction = direction < 0 ? -1 : 1
        self.assignment = assignment
        self.isBuilding = isBuilding
        self.isBuilderContinuation = isBuilderContinuation ?? isBuilding
        self.isBlocking = isBlocking
        self.isPerformingSkill = isPerformingSkill || self.isBuilderContinuation || isBlocking
        self.isBombBlocker = isBombBlocker
        self.hasTool = hasTool
        self.pointerBounds = pointerBounds
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(Int.self, forKey: .id),
            point: try values.decode(MobilePoint.self, forKey: .point),
            direction: try values.decode(Int.self, forKey: .direction),
            assignment: try values.decode(MobileAssignmentState.self, forKey: .assignment),
            isBuilding: try values.decode(Bool.self, forKey: .isBuilding),
            isBuilderContinuation: try values.decodeIfPresent(Bool.self, forKey: .isBuilderContinuation),
            isBlocking: try values.decode(Bool.self, forKey: .isBlocking),
            isPerformingSkill: try values.decodeIfPresent(Bool.self, forKey: .isPerformingSkill) ?? false,
            isBombBlocker: try values.decodeIfPresent(Bool.self, forKey: .isBombBlocker) ?? false,
            hasTool: try values.decode(Bool.self, forKey: .hasTool),
            pointerBounds: try values.decodeIfPresent(MobileRect.self, forKey: .pointerBounds)
        )
    }
}

public enum MobileTargetInput: Equatable, Sendable {
    case touch
    case precision
}

public enum MobileTargetPreference: Equatable, Sendable {
    case assignable
    case toolHolder
    case toolUser
    case builder
    case bombBlocker
}

public struct MobileTargetSelection: Codable, Equatable, Sendable {
    public let id: Int
    public let point: MobilePoint
    public let state: MobileAssignmentState

    public init(id: Int, point: MobilePoint, state: MobileAssignmentState) {
        self.id = id
        self.point = point
        self.state = state
    }
}

public enum MobileTargetSelector {
    public static func nextEligible(_ candidates: [MobileTargetCandidate], after id: Int?,
                                    direction: Int, viewport: inout MobileViewport) -> MobileTargetSelection? {
        let sorted = candidates.filter { $0.assignment == .eligible }.sorted { $0.id < $1.id }
        guard !sorted.isEmpty, direction != 0 else { return nil }
        let current = sorted.firstIndex { $0.id == id } ?? (direction > 0 ? -1 : 0)
        let candidate = sorted[(current + direction.signum() + sorted.count) % sorted.count]
        return reveal(candidate, viewport: &viewport)
    }

    /// Move only the camera axes that hide the actor. Leave room for the sprite.
    public static func reveal(_ candidate: MobileTargetCandidate, viewport: inout MobileViewport) -> MobileTargetSelection {
        let visible = viewport.visibleLevelRect
        func offset(_ point: Double, _ lower: Double, _ upper: Double) -> Double {
            let margin = min(12, (upper - lower) / 2)
            if point < lower { return point - lower - margin }
            if point > upper { return point - upper + margin }
            return 0
        }
        viewport.origin.x += offset(candidate.point.x, visible.minX, visible.maxX)
        viewport.origin.y += offset(candidate.point.y, visible.minY, visible.maxY)
        viewport.clamp()
        return .init(id: candidate.id, point: candidate.point, state: candidate.assignment)
    }

    /// An explicit choice follows one actor. A neighbour cannot inherit a lost selection.
    public static func focused(id: Int, candidates: [MobileTargetCandidate], viewport: MobileViewport,
                               requireEligible: Bool = true) -> MobileTargetSelection? {
        guard let candidate = candidates.first(where: { $0.id == id }),
              !requireEligible || candidate.assignment == .eligible,
              viewport.visibleLevelRect.contains(candidate.point) else { return nil }
        return .init(id: candidate.id, point: candidate.point, state: candidate.assignment)
    }

    /// Fingers use a screen-space allowance. Precision input uses each game's
    /// level-space pick box, which follows zoom and pixel aspect.
    public static func select(
        candidates: [MobileTargetCandidate],
        touch: MobilePoint,
        viewport: MobileViewport,
        radius: Double = 26,
        preference: MobileTargetPreference = .assignable,
        favourApproaching: Bool = true,
        favourActiveWorkers: Bool = false,
        favourBombBlockers: Bool = false,
        input: MobileTargetInput = .touch,
        retaining: Int? = nil,
        wallDirectionForTarget: ((Int) -> Int?)? = nil
    ) -> MobileTargetSelection? {
        guard radius > 0, radius.isFinite else { return nil }
        guard viewport.contentFrame.contains(touch) else { return nil }
        let levelPoint = viewport.levelPoint(fromView: touch)
        let projected = candidates.compactMap { candidate -> (MobileTargetCandidate, Double)? in
            let viewPoint = viewport.viewPoint(fromLevel: candidate.point)
            let dx = viewPoint.x - touch.x
            let dy = viewPoint.y - touch.y
            let distance = dx * dx + dy * dy
            if input == .precision {
                // Classic's Mac pick box extends 14 pixels above the foot and 5 below it.
                let box = candidate.pointerBounds ?? MobileRect(x: -6, y: -9, width: 12, height: 19)
                let relative = MobilePoint(x: levelPoint.x - candidate.point.x, y: levelPoint.y - candidate.point.y)
                return box.contains(relative) ? (candidate, distance) : nil
            }
            return distance <= radius * radius ? (candidate, distance) : nil
        }
        guard !projected.isEmpty else { return nil }

        func preferred(_ candidate: MobileTargetCandidate) -> Int {
            switch preference {
            case .assignable:
                return candidate.assignment == .eligible ? 1 : 0
            case .toolHolder:
                return candidate.hasTool ? 1 : 0
            case .toolUser:
                guard candidate.hasTool else { return 0 }
                if candidate.assignment == .eligible {
                    if favourBombBlockers && candidate.isBombBlocker { return 3 }
                    if favourActiveWorkers && candidate.isBuilderContinuation { return 2 }
                }
                return 1
            case .builder:
                return candidate.assignment == .eligible && candidate.isBuilderContinuation ? 1 : 0
            case .bombBlocker:
                return candidate.assignment == .eligible && candidate.isBlocking ? 1 : 0
            }
        }
        func preferredWorker(_ candidate: MobileTargetCandidate) -> Bool {
            favourActiveWorkers && candidate.assignment == .eligible && candidate.isPerformingSkill
                && (!candidate.isBombBlocker || favourBombBlockers || preference == .bombBlocker)
        }
        func precedes(
            _ lhs: (MobileTargetCandidate, Double),
            _ rhs: (MobileTargetCandidate, Double)
        ) -> Bool {
            let leftPreferred = preferred(lhs.0)
            let rightPreferred = preferred(rhs.0)
            if leftPreferred != rightPreferred { return leftPreferred > rightPreferred }
            if lhs.0.assignment != rhs.0.assignment {
                if lhs.0.assignment == .eligible { return true }
                if rhs.0.assignment == .eligible { return false }
            }
            let leftWorker = preferredWorker(lhs.0)
            let rightWorker = preferredWorker(rhs.0)
            if leftWorker != rightWorker { return leftWorker }
            if (lhs.0.id == retaining) != (rhs.0.id == retaining) { return lhs.0.id == retaining }
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.0.id < rhs.0.id
        }

        let sorted = projected.sorted(by: precedes)
        guard var chosen = sorted.first?.0 else { return nil }
        if favourApproaching, chosen.assignment == .eligible, preference != .builder, preference != .bombBlocker,
           !preferredWorker(chosen), !(preference == .toolUser && preferred(chosen) > 1) {
            let wallDirection = wallDirectionForTarget?(chosen.id)
            // Retain an ordinary crowd pick, but reconsider it when it turns away from a wall.
            if chosen.id == retaining, wallDirection == nil {
                return MobileTargetSelection(id: chosen.id, point: chosen.point, state: chosen.assignment)
            }
            func isApproaching(_ candidate: MobileTargetCandidate) -> Bool {
                if let wallDirection { return candidate.direction == wallDirection }
                return (levelPoint.x - candidate.point.x) * Double(candidate.direction) > 0
            }
            func isBehind(_ candidate: MobileTargetCandidate, builder: MobileTargetCandidate) -> Bool {
                guard candidate.direction == builder.direction else { return false }
                return builder.direction > 0
                    ? candidate.point.x < builder.point.x
                    : candidate.point.x > builder.point.x
            }
            if chosen.isBuilding,
               let follower = sorted.map(\.0).first(where: {
                   $0.id != chosen.id && $0.assignment == .eligible
                       && preferred($0) == preferred(chosen)
                       && isApproaching($0) && isBehind($0, builder: chosen)
               }) {
                chosen = follower
            } else if !isApproaching(chosen),
                      let approaching = sorted.map(\.0).first(where: {
                          $0.assignment == .eligible && $0.direction != chosen.direction
                              && preferred($0) == preferred(chosen)
                              && isApproaching($0)
                      }) {
                chosen = approaching
            }
        }
        return MobileTargetSelection(id: chosen.id, point: chosen.point, state: chosen.assignment)
    }
}
