public struct LemmingBurstCue: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case blast, petrify

        public var lifetime: Int { self == .blast ? 16 : 8 }
    }

    public let kind: Kind
    public let tick: Int
    public let x: Int
    public let y: Int

    static func record(_ cue: Self, in cues: inout [Self]?) {
        if cues == nil { cues = [] }
        cues?.append(cue)
    }

    static func prune(_ cues: inout [Self]?, at tick: Int) {
        cues?.removeAll { $0.tick <= tick - $0.kind.lifetime }
        if cues?.isEmpty == true { cues = nil }
    }
}
