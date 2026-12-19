public struct LemmingTerrainContact: Codable, Hashable, Sendable {
    public enum Outcome: String, Codable, Sendable { case cut, place, steel }

    public let tick: Int
    public let lemmingID: Int
    public let action: String
    public let frame: Int
    public let facing: Int
    public let x: Int
    public let y: Int
    public let pixelCount: Int
    public let outcome: Outcome

    static func record(_ contact: Self, in contacts: inout [Self]?) {
        if contacts == nil { contacts = [] }
        contacts?.append(contact)
    }

    static func prune(_ contacts: inout [Self]?, at tick: Int) {
        let oldest = max(0, tick) - 8
        guard let first = contacts?.first, first.tick < oldest else { return }
        contacts?.removeAll { $0.tick < oldest }
        if contacts?.isEmpty == true { contacts = nil }
    }
}

struct TerrainChangedCells {
    private let targetX: Int
    private let targetY: Int
    private var nearestDistance = Int.max
    private var x = 0
    private var y = 0
    private(set) var count = 0

    init(nearX x: Int, y: Int) {
        targetX = x
        targetY = y
    }

    mutating func include(x: Int, y: Int) {
        count += 1
        let distance = abs(x - targetX) + abs(y - targetY)
        if distance < nearestDistance {
            nearestDistance = distance
            self.x = x
            self.y = y
        }
    }

    func contact(at tick: Int, actor: Int, action: String, frame: Int, facing: Int,
                 outcome: LemmingTerrainContact.Outcome) -> LemmingTerrainContact? {
        guard count > 0 else { return nil }
        return .init(tick: tick, lemmingID: actor, action: action, frame: frame, facing: facing,
                     x: x, y: y, pixelCount: count, outcome: outcome)
    }
}
