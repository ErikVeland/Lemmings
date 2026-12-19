public struct LemmingWarpCue: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case teleporter, portal, tribes }
    public enum Phase: String, Codable, Sendable { case capture, transfer, release }

    public let kind: Kind
    public let phase: Phase
    public let tick: Int
    public let lemmingID: Int
    public let gadgetID: Int
    public let x: Int
    public let y: Int

    static func record(_ cue: Self, in cues: inout [Self]?) {
        if cues == nil { cues = [] }
        cues?.append(cue)
    }

    static func prune(_ cues: inout [Self]?, at tick: Int) {
        // Keep the capture until the longest visible transit has released.
        let visibleTransit = 2 * Lemmings2Runtime.teleportTransferPose - Lemmings2Runtime.teleportReleasePose
        let oldest = max(0, tick) - visibleTransit - 3
        guard let first = cues?.first, first.tick < oldest else { return }
        cues?.removeAll { $0.tick < oldest }
        if cues?.isEmpty == true { cues = nil }
    }
}
