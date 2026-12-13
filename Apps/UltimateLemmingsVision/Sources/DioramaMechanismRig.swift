import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaMechanismRig {
    struct ValveGrip: Equatable {
        let pivot: SIMD3<Float>
        let turn: MobileDioramaMechanism.ValveTurn
        let powered: Bool

        func target(fraction: Float, reducedMotion: Bool) -> SIMD3<Float> {
            let frame = min(Float(turn.frames - 1), Float(turn.frame) + fraction)
            let angle = DioramaMechanismMotion.valveAngle(powered: powered, frame: frame, reducedMotion: reducedMotion)
            let tip = DioramaMechanismMotion.valveTip(angle: angle)
            return pivot + [tip.x, tip.y, 0]
        }
    }

    private enum Model {
        case pad(Pad)
        case launcher([Outlet])
        case valve(Valve)
    }

    let root: Entity
    private let model: Model
    private let bounds: MobileRect

    private static let canvas = DioramaCraft.finish(UIColor(red: 0.73, green: 0.25, blue: 0.16, alpha: 1), roughness: 0.87)
    private static let circuitFinishes = [
        DioramaCraft.finish(UIColor(red: 0.21, green: 0.66, blue: 0.61, alpha: 1), roughness: 0.54),
        DioramaCraft.finish(UIColor(red: 0.79, green: 0.39, blue: 0.18, alpha: 1), roughness: 0.56),
        DioramaCraft.finish(UIColor(red: 0.51, green: 0.41, blue: 0.70, alpha: 1), roughness: 0.54)
    ]

    init(_ device: MobileDioramaMechanism, bounds: MobileRect, in section: DioramaSection) {
        let root = Entity()
        self.root = root
        self.bounds = bounds
        root.name = "\(device.kind.rawValue)-\(device.id)"
        let pivotX = device.kind == .valve ? bounds.minX : bounds.midX
        root.position = [Float(pivotX) - Float(section.x), Float(section.y) - Float(bounds.minY), DioramaExitPassage.walkingDepth]
        let finish = device.circuitID.map { Self.circuitFinishes[Int($0.magnitude % UInt(Self.circuitFinishes.count))] }
        switch device.kind {
        case .trampoline:
            model = .pad(Pad(root: root, width: Float(bounds.width), canvas: Self.canvas))
        case .launcher:
            if device.regions.count > 1 {
                let width = Float(bounds.width), height = Float(bounds.height)
                let upright = height > width
                let size: SIMD3<Float> = upright ? [0.78, height, 1.20] : [width, 0.78, 1.20]
                for side: Float in [-1, 1] {
                    let x = upright ? side * (width / 2 - 0.15) : 0
                    let y = -height / 2 + (upright ? 0 : side * (height / 2 - 0.15))
                    root.addChild(DioramaCraft.box(size, DioramaCraft.brass, radius: 0.31, at: [x, y, -3.30]))
                }
            }
            model = .launcher(device.regions.enumerated().map { index, region in
                let outlet = Outlet(device, index: index, region: region, finish: finish ?? DioramaCraft.ochre)
                outlet.root.position = [Float(region.midX - bounds.midX), Float(bounds.minY - region.midY), -2.58]
                root.addChild(outlet.root)
                return outlet
            })
        case .valve:
            model = .valve(Valve(root: root, finish: finish ?? DioramaCraft.brass))
        }
    }

    func draw(_ device: MobileDioramaMechanism, tick: Int, fraction: Float, reducedMotion: Bool) {
        switch model {
        case let .pad(pad):
            let impact = device.contact.map { Float($0.x) - Float(bounds.midX) } ?? 0
            let depth = device.contact.map { Float($0.y) - Float(bounds.minY) } ?? 0
            let speed = device.contact?.impulse.map { abs($0.y) } ?? 0
            let flex = device.phase == .cycling ? DioramaMechanismMotion.padFlex(
                frame: Float(device.frame) + fraction, frames: device.frames, impactDepth: depth, impulse: speed,
                reducedMotion: reducedMotion) : 0
            pad.draw(flex: flex, impact: impact, reducedMotion: reducedMotion)
        case let .launcher(outlets):
            for (outlet, contact) in zip(outlets, device.regionContacts) {
                let recoil = contact.map {
                    DioramaMechanismMotion.launcherRecoil(age: Float(tick - $0.tick) + fraction,
                                                          reducedMotion: reducedMotion)
                } ?? 0
                let cycle = (Float(device.frame) + fraction) / Float(max(1, device.frames))
                outlet.draw(phase: device.phase, cycle: cycle, recoil: recoil, reducedMotion: reducedMotion)
            }
        case let .valve(valve):
            valve.draw(powered: device.phase == .powered, turn: device.turn, fraction: fraction,
                       reducedMotion: reducedMotion)
        }
    }

    func grip(for device: MobileDioramaMechanism) -> ValveGrip? {
        guard case let .valve(valve) = model, let turn = device.turn else { return nil }
        return .init(pivot: root.position + valve.lever.position, turn: turn, powered: device.phase == .powered)
    }

    @MainActor
    private final class Pad {
        private let deck = Entity()
        private let width: Float
        private let links: [ModelEntity]

        init(root: Entity, width: Float, canvas: PhysicallyBasedMaterial) {
            self.width = max(2.4, width)
            let span = self.width
            root.addChild(DioramaCraft.box([span, 0.55, 5.5], DioramaCraft.wood, radius: 0.23, at: [0, -3.70, 0]))
            links = [Float(-0.39), 0.39].map { side in
                let pin = DioramaCraft.oval([0.94, 3.72, 0.94], DioramaCraft.brass, at: [span * side, -1.82, 0.64])
                root.addChild(pin)
                return pin
            }
            deck.name = "trampoline-deck"
            deck.addChild(DioramaCraft.box([span, 0.65, 6.1], DioramaCraft.iron, radius: 0.28, at: [0, -0.42, 0]))
            deck.addChild(DioramaCraft.box([span * 0.94, 0.46, 5.7], canvas, radius: 0.22, at: [0, -0.16, 0]))
            for side: Float in [-1, 1] {
                deck.addChild(DioramaCraft.box([span * 0.88, 0.17, 0.20], DioramaCraft.thread, radius: 0.07,
                                              at: [0, 0.066, side * 2.39]))
                for col: Float in [-0.43, -0.22, 0, 0.22, 0.43] {
                    deck.addChild(DioramaCraft.oval([0.48, 0.24, 0.36], DioramaCraft.brass,
                                                   at: [span * col, -0.04, side * 2.64]))
                }
            }
            root.addChild(deck)
        }

        func draw(flex: Float, impact: Float, reducedMotion: Bool) {
            let tilt = reducedMotion ? 0 : -0.14 * min(1, max(-1, impact / (width * 0.5))) * flex
            let centreSeat = flex + impact * sin(tilt)
            deck.position.y = -centreSeat
            deck.orientation = .init(angle: tilt, axis: [0, 0, 1])
            for link in links {
                let length = max(0.4, 3.6 - centreSeat + link.position.x * sin(tilt))
                link.position.y = -3.6 + length / 2
                link.scale.y = length
            }
        }
    }

    @MainActor
    private final class Outlet {
        let root = Entity()
        private let spring = Entity()
        private let stop = Entity()
        private let face = Entity()

        init(_ device: MobileDioramaMechanism, index: Int, region: MobileRect, finish: PhysicallyBasedMaterial) {
            root.name = "launcher-strip-\(index)"
            let width = max(4.1, Float(region.width) * 0.94)
            let height = max(3.9, Float(region.height) * 0.94)
            root.addChild(DioramaCraft.box([width, height, 1.5], DioramaCraft.iron, radius: 0.44))
            root.addChild(DioramaCraft.box([width * 0.86, height * 0.82, 0.51], DioramaCraft.woodLight, radius: 0.21,
                                          at: [0, 0, 0.81]))
            let tilt: Float = switch device.direction {
            case .left: 0.73
            case .right: -0.73
            case .relative, .vertical: 0
            }
            spring.name = "launcher-piston"
            spring.position.z = 1.14
            let mount = Entity()
            mount.orientation = .init(angle: tilt + (device.verticalSpeed > 0 ? .pi : 0), axis: [0, 0, 1])
            let bore = DioramaCraft.oval([1.42, 1.90, 1.12], DioramaCraft.brass)
            mount.addChild(bore)
            let sleeve = DioramaCraft.box([1.03, 1.42, 1.12], finish, radius: 0.31, at: [0, 0.65, 0.13])
            face.name = "launcher-mouth"
            face.addChild(sleeve)
            for side: Float in [-1, 1] {
                let horn = DioramaCraft.box([0.28, 0.94, 0.44], DioramaCraft.brass, radius: 0.12,
                                               at: [side * 0.51, 1.19, 0.38])
                let fork: Float = device.direction == .relative ? 0.29 : 0.09
                horn.orientation = .init(angle: -side * fork, axis: [0, 0, 1])
                face.addChild(horn)
            }
            mount.addChild(face)
            spring.addChild(mount)
            root.addChild(spring)
            stop.name = "launcher-stop"
            let bar = DioramaCraft.box([2.06, 0.55, 0.55], DioramaCraft.brass, radius: 0.20, at: [0, 0.53, 2.10])
            bar.orientation = .init(angle: .pi / 5, axis: [0, 0, 1])
            stop.addChild(bar)
            root.addChild(stop)
        }

        func draw(phase: MobileDioramaMechanism.Phase, cycle: Float, recoil: Float, reducedMotion: Bool) {
            stop.isEnabled = phase == .off
            face.isEnabled = phase != .off
            let pump = phase == .powered && !reducedMotion ? 0.16 * sin(2 * .pi * cycle) : 0
            let retracted: Float = phase == .cycling ? 0.42 : 0
            face.position.y = pump - retracted - 0.79 * recoil
            spring.scale = [1 + 0.10 * recoil, 1 - 0.28 * recoil - 0.37 * retracted, 1]
        }
    }

    @MainActor
    private final class Valve {
        let lever = Entity()
        private let cap = Entity()

        init(root: Entity, finish: PhysicallyBasedMaterial) {
            root.addChild(DioramaCraft.box([4.42, 0.63, 3.42], DioramaCraft.wood, radius: 0.24, at: [0, 0.35, -1.05]))
            root.addChild(DioramaCraft.box([1.09, 2.64, 1.14], DioramaCraft.iron, radius: 0.31, at: [0, 1.53, -0.92]))
            root.addChild(DioramaCraft.oval([2.28, 2.28, 1.64], finish, at: [0, 2.42, -0.36]))
            root.addChild(DioramaCraft.oval([1.12, 1.12, 1.54], DioramaCraft.brass, at: [0, 2.42, 0.85]))
            lever.name = "valve-lever"
            lever.position = [0, 2.42, 1.56]
            let length = DioramaMechanismMotion.valveLeverLength
            lever.addChild(DioramaCraft.box([0.32, length, 0.30], DioramaCraft.iron, radius: 0.13, at: [0, length / 2, 0]))
            let handle = DioramaCraft.oval([0.80, 0.70, 0.90], DioramaCraft.brass, at: [0, length, 0])
            handle.name = "valve-grip"
            lever.addChild(handle)
            root.addChild(lever)

            cap.name = "valve-powered"
            cap.position = [0, 0.92, 0.41]
            cap.addChild(DioramaCraft.oval([1.17, 0.58, 0.85], finish))
            root.addChild(cap)
        }

        func draw(powered: Bool, turn: MobileDioramaMechanism.ValveTurn?, fraction: Float, reducedMotion: Bool) {
            let frame = turn.map { min(Float($0.frames - 1), Float($0.frame) + fraction) }
            let angle = DioramaMechanismMotion.valveAngle(powered: powered, frame: frame, reducedMotion: reducedMotion)
            lever.orientation = .init(angle: angle, axis: [0, 0, 1])
            cap.isEnabled = powered
        }
    }
}
