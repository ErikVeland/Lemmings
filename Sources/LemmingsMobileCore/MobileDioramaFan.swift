import NxlvKit

public struct MobileDioramaFan: Equatable, Sendable {
    public struct Draft: Equatable, Sendable {
        public let target: Lemmings2FanState.Target
        public let point: MobilePoint
        public let visualPoint: MobilePoint
        public let force: MobilePoint
    }

    public let anchor: MobilePoint
    public let heldTicks: Int
    public let power: Int
    public let poweredTicks: Double
    public let drafts: [Draft]

    public var pressure: Double { Double(power) / Double(Lemmings2FanPhysics.maximumPower) }

    private static let pressureRamp = (0..<Lemmings2FanPhysics.maximumHold).reduce(into: [0.0]) { ramp, age in
        let power = Double(Lemmings2FanPhysics.power(heldTicks: age)) / Double(Lemmings2FanPhysics.maximumPower)
        ramp.append(ramp[ramp.count - 1] + power)
    }

    init?(_ runtime: Lemmings2Runtime) {
        guard let state = runtime.activeFan else { return nil }
        anchor = .init(x: Double(state.x), y: Double(state.y))
        heldTicks = state.heldTicks
        power = state.power
        poweredTicks = Double(runtime.tick - state.heldTicks) + Self.pressureRamp[state.heldTicks]
        drafts = state.drafts.map { draft in
            let point = MobilePoint(x: Double(draft.gust.x), y: Double(draft.gust.y))
            let maximum: Double
            let visualPoint: MobilePoint
            switch draft.target {
            case .lemming:
                maximum = Double(Lemmings2FanPhysics.maximumForce)
                visualPoint = point
            case .chain(let id):
                maximum = Double(Lemmings2Chain.maximumAmplitude)
                visualPoint = runtime.chains.first { $0.id == id }.map {
                    .init(x: Double($0.x + 7), y: Double($0.y + 11))
                } ?? point
            }
            return Draft(target: draft.target, point: point, visualPoint: visualPoint,
                         force: .init(x: Double(draft.gust.forceX) / maximum, y: Double(draft.gust.forceY) / maximum))
        }
    }
}
