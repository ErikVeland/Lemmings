public struct AttemptScore: Codable, Equatable, Sendable {
    public let rescue: Int
    public let proximity: Int
    public let solved: Int

    public var total: Int { rescue + proximity + solved }

    public init(rescue: Int, proximity: Int, solved: Int) {
        self.rescue = rescue
        self.proximity = proximity
        self.solved = solved
    }
}

struct AttemptScoring: Codable, Equatable, Sendable {
    struct Exit: Codable, Equatable, Sendable {
        let left: Int
        let top: Int
        let right: Int
        let bottom: Int

        init?(left: Int, top: Int, right: Int, bottom: Int) {
            guard left < right, top < bottom else { return nil }
            self.left = left
            self.top = top
            self.right = right - 1
            self.bottom = bottom - 1
        }

        func distance(x: Int, y: Int) -> Int {
            max(left - x, 0, x - right) + max(top - y, 0, y - bottom)
        }
    }

    private static let unitsPerPoint = 10_000
    private let population: Int
    private let halfValueTick: Int
    private let exits: [Exit]
    // Keep the checkpoint key. Older saves supply each lemming's best distance as its baseline.
    private var closestDistances: [Int: Int] = [:]
    private var distanceAboveRecord: Int?
    private var previousSaved = 0
    private var rescueUnits = 0
    private var proximityUnits = 0
    private var solvedPoints = 0

    init(population: Int, ticksPerSecond: Double, exits: [Exit]) {
        self.population = max(1, population)
        halfValueTick = Int(120 * ticksPerSecond)
        self.exits = exits
    }

    var score: AttemptScore {
        .init(rescue: rescueUnits / Self.unitsPerPoint,
              proximity: proximityUnits / Self.unitsPerPoint / population,
              solved: solvedPoints)
    }

    private func value(at tick: Int) -> Int {
        Self.unitsPerPoint * halfValueTick / (halfValueTick + tick)
    }

    mutating func observe(id: Int, x: Int, y: Int) {
        guard !exits.isEmpty else { return }
        var closest = Int.max
        for exit in exits {
            closest = min(closest, exit.distance(x: x, y: y))
            if closest == 0 { break }
        }
        let previous = closestDistances[id]
        guard previous != closest else { return }
        closestDistances[id] = closest
        if let previous {
            distanceAboveRecord = (distanceAboveRecord ?? 0) + closest - previous
        }
    }

    mutating func finishTick(saved: Int, required: Int, tick: Int) {
        // Sum all movement before testing the record. Divide by the fixed population only for display.
        if let delta = distanceAboveRecord, delta < 0 {
            proximityUnits += -delta * value(at: tick)
            distanceAboveRecord = 0
        }
        guard saved > previousSaved else { return }
        rescueUnits += 100 * (saved - previousSaved) * value(at: tick)
        if previousSaved < required, saved >= required {
            solvedPoints = 2 * (rescueUnits / Self.unitsPerPoint)
        }
        previousSaved = saved
    }
}
