import NxlvKit

public struct MobileDioramaBlocker: Equatable, Sendable {
    public private(set) var turn: LemmingBlockerContact?
    public private(set) var left: LemmingBlockerContact?
    public private(set) var right: LemmingBlockerContact?

    static func byActor(_ contacts: [LemmingBlockerContact]?, at tick: Int) -> [Int: Self] {
        guard let contacts else { return [:] }
        var result: [Int: Self] = [:]
        for contact in contacts where contact.tick >= 0 && contact.tick <= tick
            && tick - contact.tick < LemmingBlockerContact.lifetime {
            result[contact.lemmingID, default: .init()].turn = contact
            if contact.facing < 0 {
                result[contact.blockerID, default: .init()].left = contact
            } else {
                result[contact.blockerID, default: .init()].right = contact
            }
        }
        return result
    }
}
