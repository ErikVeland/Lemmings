public struct LemmingHazardContact: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case waterEntry, waterExit, waterDistress, fire }

    public let kind: Kind
    public let lemmingID: Int
    public let tick: Int
    public let x: Int
    public let y: Int
    public let surfaceY: Int
    public let facing: Int
    public let fallDistance: Int

    static func record(_ contact: Self, in contacts: inout [Self]?) {
        if contacts == nil { contacts = [] }
        contacts?.append(contact)
    }

    static func prune(_ contacts: inout [Self]?, at tick: Int) {
        let oldest = max(0, tick) - 24
        guard let first = contacts?.first, first.tick < oldest else { return }
        contacts?.removeAll { $0.tick < oldest }
        if contacts?.isEmpty == true { contacts = nil }
    }
}
