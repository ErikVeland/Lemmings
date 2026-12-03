import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd

extension MobileDioramaRide {
    var mode: DioramaRideMotion.Mode {
        switch (kind, phase) {
        case (_, .impact): .wall
        case (.skis, .airborne): .skiAir
        case (.skis, _): .ski
        case (.roller, .airborne): .rollerAir
        case (.roller, _): .roller
        case (.skates, _): .skates
        case (.slip, .recovering): .iceRecovery
        case (.slip, _): .slip
        }
    }

    var boards: DioramaRideRig.Equipment? {
        guard phase != .impact else { return nil }
        return switch kind {
        case .skis: .skis
        case .skates: .blades
        default: nil
        }
    }

    func motion(tick: Int, from previousFrame: Int?, fraction: Float, motionReduced: Bool) -> DioramaRideMotion {
        let landing = contact.flatMap { contact -> DioramaRideMotion.Landing? in
            let age = Float(tick - contact.tick) + (motionReduced ? 0 : fraction)
            switch contact.outcome {
            case .wall: return nil
            case .land: return .init(age: age, speed: Float(contact.velocityY) / 16)
            case .rebound: return .init(age: age, speed: Float(contact.velocityX) / 32)
            }
        }
        return .sample(mode, frame: frame, age: age, previousFrame: previousFrame,
                       fraction: fraction, velocity: velocity, landing: landing, reducedMotion: motionReduced)
    }
}

@MainActor
final class DioramaRideRig {
    enum Equipment: String {
        case skis, blades

        var sole: Float { self == .skis ? 0.91 : 1.15 }
        var stations: [Float] {
            self == .skis ? [-1.82, -1.24, -0.62, 0, 0.62, 1.24, 1.92] : [-0.86, -0.43, 0, 0.55, 1.07]
        }
    }

    private let boots: [Entity]
    private var mounted: Equipment?
    private var gear: [Entity] = []
    private static let ski = makeSkis()
    private static let blade = makeBlade()

    init(boots: [Entity]) {
        self.boots = boots
    }

    func draw(_ equipment: Equipment?) {
        guard equipment != mounted else { return }
        for item in gear { item.removeFromParent() }
        gear.removeAll(keepingCapacity: true)
        mounted = equipment
        guard let equipment else { return }
        let model = equipment == .skis ? Self.ski : Self.blade
        for (index, boot) in boots.enumerated() {
            let item = model.clone(recursive: true)
            item.name = "\(equipment.rawValue)-\(index == 0 ? "far" : "near")"
            gear.append(item)
            boot.addChild(item)
        }
    }

    static func bootCentre(_ foot: DioramaRideMotion.Foot, side: Float, equipment: Equipment?,
                           support: Bool, facing: Float, at anchor: SIMD2<Float>,
                           footing: DioramaFooting?) -> SIMD3<Float> {
        let sole = equipment?.sole ?? 0.64
        let rotation = simd_quatf(angle: foot.pitch, axis: [0, 0, 1])
        let base = rotation.act([0, -sole, 0])
        var centre = -base.y + foot.lift
        if foot.planted && support, let footing {
            let stations = equipment?.stations ?? [0.24]
            let preferred = stations.compactMap { x -> Float? in
                let edge = rotation.act([x, -sole, 0])
                let worldX = anchor.x + facing * (foot.stride + edge.x)
                return footing.surface(x: worldX, near: anchor.y + edge.y - base.y).map { $0 - anchor.y - edge.y }
            }.max()
            if let preferred { centre = preferred }
        }
        return [foot.stride, centre, side * foot.spread]
    }

    private static func makeSkis() -> Entity {
        let root = Entity()
        root.addChild(DioramaCraft.box([4.12, 0.27, 0.76], DioramaCraft.wood, radius: 0.11, at: [0.05, -0.775, 0]))
        root.addChild(DioramaCraft.box([3.95, 0.10, 0.72], DioramaCraft.ochre, radius: 0.05, at: [0.04, -0.61, 0]))
        let tip = DioramaCraft.box([0.79, 0.25, 0.73], DioramaCraft.ochre, radius: 0.12, at: [2.30, -0.65, 0])
        tip.orientation = .init(angle: 0.34, axis: [0, 0, 1])
        root.addChild(tip)
        for x: Float in [1.22, 1.60] {
            root.addChild(DioramaCraft.box([0.20, 0.05, 0.73], DioramaCraft.twill, radius: 0.023, at: [x, -0.54, 0]))
        }
        for side: Float in [-1, 1] {
            root.addChild(DioramaCraft.box([0.55, 0.38, 0.15], DioramaCraft.brass, radius: 0.07, at: [-0.29, -0.43, side * 0.43]))
        }
        return root
    }

    private static func makeBlade() -> Entity {
        let root = Entity()
        for x: Float in [-0.48, 0.72] {
            root.addChild(DioramaCraft.box([0.26, 0.45, 0.24], DioramaCraft.iron, radius: 0.07, at: [x, -0.79, 0]))
        }
        root.addChild(DioramaCraft.box([2.02, 0.19, 0.18], DioramaCraft.iron, radius: 0.075, at: [0.09, -1.055, 0]))
        root.addChild(DioramaCraft.box([2.02, 0.065, 0.13], DioramaCraft.brass, radius: 0.029, at: [0.09, -1.07, 0.075]))
        let nose = DioramaCraft.box([0.40, 0.18, 0.18], DioramaCraft.iron, radius: 0.07, at: [1.16, -0.99, 0])
        nose.orientation = .init(angle: 0.39, axis: [0, 0, 1])
        root.addChild(nose)
        return root
    }
}
