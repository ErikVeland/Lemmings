public struct LemmingBlockerContact: Codable, Equatable, Sendable {
    public static let lifetime = 5

    public let tick: Int
    public let lemmingID: Int
    public let blockerID: Int
    public let x: Int
    public let y: Int
    public let facing: Int

    static func record(_ contact: Self, in contacts: inout [Self]?) {
        if contacts == nil { contacts = [] }
        contacts?.append(contact)
    }

    static func prune(_ contacts: inout [Self]?, at tick: Int) {
        let oldest = tick - lifetime + 1
        guard let first = contacts?.first, first.tick < oldest else { return }
        contacts?.removeAll { $0.tick < oldest }
        if contacts?.isEmpty == true { contacts = nil }
    }
}
