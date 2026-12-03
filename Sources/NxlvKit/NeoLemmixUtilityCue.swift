public struct NeoLemmixUtilityCue: Codable, Hashable, Sendable {
    public static let lifetime = 6

    public let effect: NeoLemmixZoneEffect
    public let tick: Int
    public let zoneID: Int
    public let lemmingID: Int
    public let position: NeoLemmixPoint
    public let direction: NeoLemmixDirection?

    static func prune(_ cues: inout [Self]?, at tick: Int) {
        let oldest = tick - lifetime + 1
        guard let first = cues?.first, first.tick < oldest else { return }
        cues?.removeAll { $0.tick < oldest }
        if cues?.isEmpty == true { cues = nil }
    }
}
