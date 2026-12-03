public struct NeoLemmixIdentityCue: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable { case clone, infection }
    public static let lifetime = 6

    public let kind: Kind
    public let tick: Int
    public let sourceID: Int
    public let actorID: Int
    public let source: NeoLemmixPoint
    public let point: NeoLemmixPoint
    public let direction: NeoLemmixDirection
    public let isVisible: Bool

    public func isVisible(at tick: Int) -> Bool {
        isVisible && (0..<Self.lifetime).contains(tick - self.tick)
    }

    static func prune(_ cues: inout [Self]?, at tick: Int) {
        let oldest = tick - lifetime + 1
        guard let first = cues?.first, first.tick < oldest else { return }
        cues?.removeAll { $0.tick < oldest }
        if cues?.isEmpty == true { cues = nil }
    }
}
