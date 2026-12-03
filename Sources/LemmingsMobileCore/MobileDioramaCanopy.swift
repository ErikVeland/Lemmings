import NxlvKit

public struct MobileDioramaCanopy: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case classic, tribes, chronicles, neo

        public var frameLoop: ClosedRange<Int>? {
            switch self {
            case .classic: ClassicDOSRules.floaterLoop
            case .neo: NeoLemmixRules.floaterLoop
            case .tribes, .chronicles: nil
            }
        }

        public var firstFrame: Int { frameLoop == nil ? 1 : 0 }
    }

    public enum Phase: Equatable, Sendable { case opening, drifting, touchdown }

    public let kind: Kind
    public let phase: Phase
    public let frame: Int
    public let descent: Int

    static func byActor(_ cues: [LemmingCanopyCue]?) -> [Int: LemmingCanopyCue] {
        Dictionary((cues ?? []).map { ($0.lemmingID, $0) }, uniquingKeysWith: { _, last in last })
    }

    init?(kind: Kind, action: String, frame: Int, x: Int, y: Int, cue: LemmingCanopyCue?) {
        let sample = cue.flatMap { $0.x == x && $0.y == y ? $0 : nil }
        switch action {
        case "floating":
            let current = sample.flatMap { $0.landed ? nil : $0 }
            let nativeFrame = current?.frame ?? frame
            let driftStart = kind.frameLoop?.lowerBound ?? (kind == .tribes ? 8 : 5)
            phase = nativeFrame < driftStart ? .opening : .drifting
            self.frame = nativeFrame
            descent = current?.descent ?? 0
        case "walking" where sample?.landed == true:
            guard let sample else { return nil }
            phase = .touchdown
            self.frame = sample.frame
            descent = 0
        default: return nil
        }
        self.kind = kind
    }
}
