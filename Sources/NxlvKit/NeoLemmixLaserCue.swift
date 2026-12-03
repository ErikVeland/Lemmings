public struct NeoLemmixLaserCue: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        case cut, blocked, touch
    }

    public let lemmingID: Int
    public let frame: Int
    public let foot: NeoLemmixPoint
    public let facing: NeoLemmixDirection
    public let target: NeoLemmixPoint
    public let outcome: Outcome

    public var origin: NeoLemmixPoint { Self.origin(at: foot, facing: facing) }

    public static func origin(at foot: NeoLemmixPoint, facing: NeoLemmixDirection) -> NeoLemmixPoint {
        .init(x: foot.x + 2 * facing.rawValue, y: foot.y - 5)
    }
}
