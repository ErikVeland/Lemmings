public struct Lemmings2RideContact: Equatable, Sendable {
    public enum Kind: Sendable { case skier, roller }
    public enum Outcome: Sendable { case land, rebound, wall }

    public let kind: Kind
    public let outcome: Outcome
    public let tick: Int
    public let lemmingID: Int
    public let x: Int
    public let y: Int
    /// Velocity uses sixteenths of a level cell per tick. Positive y points down.
    public let velocityX: Int
    public let velocityY: Int

    static func record(_ contact: Self, in history: inout [Self]?) {
        if history == nil { history = [] }
        history?.append(contact)
    }

    static func prune(_ history: inout [Self]?, at tick: Int) {
        let oldest = tick - 7
        guard let first = history?.first, first.tick < oldest else { return }
        history?.removeAll { $0.tick < oldest }
        if history?.isEmpty == true { history = nil }
    }
}
