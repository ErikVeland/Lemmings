public struct LemmingGadgetCue: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case trapHit, disarm, button, exitFull, trampoline, launcher, valveTurn }
    public struct Impulse: Codable, Hashable, Sendable {
        public let x: Int
        public let y: Int

        public init(x: Int, y: Int) {
            self.x = x
            self.y = y
        }
    }

    public let kind: Kind
    public let tick: Int
    public let lemmingID: Int
    public let gadgetID: Int
    public let x: Int
    public let y: Int
    public let impulse: Impulse?

    init(kind: Kind, tick: Int, lemmingID: Int, gadgetID: Int, x: Int, y: Int, impulse: Impulse? = nil) {
        self.kind = kind
        self.tick = tick
        self.lemmingID = lemmingID
        self.gadgetID = gadgetID
        self.x = x
        self.y = y
        self.impulse = impulse
    }

    static func record(_ cue: Self, in cues: inout [Self]?) {
        if cues == nil { cues = [] }
        cues?.append(cue)
    }

    static func prune(_ cues: inout [Self]?, at tick: Int) {
        let oldest = max(0, tick) - 8
        guard let first = cues?.first, first.tick < oldest else { return }
        cues?.removeAll { $0.tick < oldest }
        if cues?.isEmpty == true { cues = nil }
    }
}
