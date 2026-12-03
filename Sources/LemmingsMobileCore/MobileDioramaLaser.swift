import NxlvKit

public struct MobileDioramaLaser: Equatable, Sendable {
    public let lemmingID: Int
    public let frame: Int
    public let foot: MobilePoint
    public let facing: Int
    public let origin: MobilePoint
    public let target: MobilePoint
    public let outcome: NeoLemmixLaserCue.Outcome

    static func neo(_ simulation: NeoLemmixSimulation) -> [Self] {
        if let cues = simulation.laserCues {
            return cues.map {
                .init(lemmingID: $0.lemmingID, frame: $0.frame, foot: point($0.foot), facing: $0.facing.rawValue,
                      origin: point($0.origin), target: point($0.target), outcome: $0.outcome)
            }
        }
        return simulation.lemmings.compactMap { lemming in
            guard lemming.action == .lasering, lemming.portalWarpFrame == nil,
                  let target = lemming.laserHitPoint else { return nil }
            let origin = NeoLemmixLaserCue.origin(at: lemming.position, facing: lemming.direction)
            let distance = Double(origin.y) - Double(target.y)
            let forward = (Double(target.x) - Double(origin.x)) * Double(lemming.direction.rawValue)
            guard (0..<Double(NeoLemmixRules.laserProbeLimit)).contains(distance), forward == distance else { return nil }
            return .init(lemmingID: lemming.id, frame: lemming.animationFrame, foot: point(lemming.position),
                         facing: lemming.direction.rawValue, origin: point(origin), target: point(target), outcome: .touch)
        }
    }

    private static func point(_ point: NeoLemmixPoint) -> MobilePoint {
        .init(x: Double(point.x), y: Double(point.y))
    }
}
