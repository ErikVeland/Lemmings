import CoreGraphics
import LemmingsDiorama
import LemmingsGameArt
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaFuseLabel {
    let root = Entity()
    private let digit = ModelEntity()
    private var seconds: Int?

    private static let mesh = MeshResource.generatePlane(width: 4.8, height: 4.8)
    private static let renderer = BombCountdownRenderer()
    private static var materials: [Int: UnlitMaterial] = [:]

    init() {
        root.name = "fuse-countdown"
        root.components.set(BillboardComponent())
        digit.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(digit)
    }

    func draw(seconds: Int, at point: SIMD3<Float>) {
        if self.seconds != seconds {
            digit.model = Self.material(for: seconds).map { .init(mesh: Self.mesh, materials: [$0]) }
            self.seconds = seconds
        }
        root.isEnabled = digit.model != nil
        root.position = point
    }

    private static func material(for seconds: Int) -> UnlitMaterial? {
        if let cached = materials[seconds] { return cached }
        let size = 48
        guard let colourSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: colourSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(size))
        context.scaleBy(x: 1, y: -1)
        context.setShadow(offset: .init(width: 0, height: -1), blur: 2, color: CGColor(gray: 0.08, alpha: 0.95))
        renderer.draw(seconds: seconds, above: .init(x: 24, y: 40), zoom: 9, in: context)
        guard let image = context.makeImage(),
              let texture = try? TextureResource(image: image, options: .init(semantic: .color)) else { return nil }
        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        material.faceCulling = .none
        materials[seconds] = material
        return material
    }
}

@MainActor
final class DioramaBurstRig {
    let root = Entity()
    private let cloud = Entity()
    private let flecks = Entity()
    private let stone: Bool
    private var chips: [Chip] = []

    private struct Chip {
        let entity: Entity
        let origin: SIMD3<Float>
        let throwVector: SIMD3<Float>
    }

    private static let ochre = DioramaCraft.finish(.init(red: 0.89, green: 0.55, blue: 0.29, alpha: 1), roughness: 0.89)
    private static let cream = DioramaCraft.finish(.init(red: 0.97, green: 0.81, blue: 0.57, alpha: 1), roughness: 0.94)
    private static let clay = DioramaCraft.finish(.init(red: 0.60, green: 0.30, blue: 0.19, alpha: 1), roughness: 0.95)
    private static let chalk = DioramaCraft.finish(.init(red: 0.79, green: 0.83, blue: 0.83, alpha: 1), roughness: 0.97)
    private static let slate = DioramaCraft.finish(.init(red: 0.52, green: 0.60, blue: 0.63, alpha: 1), roughness: 0.97)
    private static let chipMesh = MeshResource.generateBox(size: 1.0, cornerRadius: 0.18)

    init(stone: Bool, seed: Float) {
        self.stone = stone
        root.addChild(cloud)
        root.addChild(flecks)
        let puffs: [(SIMD3<Float>, SIMD3<Float>)] = [
            ([0.2, 0.7, 0.2], [8.4, 6.4, 5.8]), ([-4.2, -0.4, -0.7], [7.1, 5.5, 5.7]),
            ([4.6, 0.6, -1.0], [6.3, 5.8, 6.5]), ([-2.9, 3.6, -1.1], [5.2, 5.6, 5.4]),
            ([2.8, 3.0, 0.8], [5.7, 6.5, 4.8]), ([-0.8, -1.9, 2.0], [6.2, 4.5, 4.4])
        ]
        for (index, puff) in puffs.enumerated() {
            let material = stone ? (index.isMultiple(of: 3) ? Self.chalk : Self.slate)
                : (index.isMultiple(of: 3) ? Self.cream : Self.ochre)
            let model = DioramaCraft.oval(puff.1 * (stone ? 0.56 : 1), material, at: puff.0 * (stone ? 0.52 : 1))
            model.components.set(DynamicLightShadowComponent(castsShadow: false))
            cloud.addChild(model)
        }
        let count = stone ? 6 : 9
        let phase = (seed * 0.618).truncatingRemainder(dividingBy: 2 * .pi)
        for index in 0..<count {
            let angle = 2 * .pi * Float(index) / Float(count) + phase
            let radial = SIMD3<Float>(cos(angle), 0, sin(angle))
            let speed = Float(index % 3 + 1)
            let p = radial * (stone ? 1.7 : 3.7) + [0, 3.5 + speed * 0.65, 2.8]
            let throwVector = radial * (stone ? 2.5 + 0.40 * speed : 4.4 + 0.90 * speed)
                + [0, stone ? 1.8 + speed * 0.42 : 3.3 + 1.35 * speed, 0]
            let size = (stone ? 0.52 : 0.74) + speed * 0.25
            let model = DioramaCraft.form(Self.chipMesh, stone ? Self.chalk : index.isMultiple(of: 2) ? Self.cream : Self.clay,
                                           scale: [size, size * 0.66, size * 0.74])
            model.components.set(DynamicLightShadowComponent(castsShadow: false))
            flecks.addChild(model)
            chips.append(.init(entity: model, origin: p, throwVector: throwVector))
        }
    }

    func draw(age: Float, duration: Int, reducedMotion: Bool) {
        let motion = DioramaChargeMotion.burst(age: age, duration: duration, petrifying: stone,
                                              reducedMotion: reducedMotion)
        cloud.position = [0, (stone ? 5.0 : 5.4) + motion.rise, stone ? 2.7 : 3.2]
        cloud.scale = [motion.spread, motion.height, motion.spread * 0.86]
        cloud.components.set(OpacityComponent(opacity: motion.opacity))
        flecks.isEnabled = motion.fleckOpacity > 0.01
        guard flecks.isEnabled else { return }
        flecks.components.set(OpacityComponent(opacity: motion.fleckOpacity))
        let time = motion.travel
        let hop = 4 * time * (1 - time)
        let fall = time * time
        let spinAxis = simd_normalize(SIMD3<Float>(0.4, 1, 0.6))
        for (index, chip) in chips.enumerated() {
            chip.entity.position = chip.origin + chip.throwVector * [time, hop, time]
                - [0, (stone ? 2.4 : 5.7) * fall, 0]
            let rotation = Float(index) * 0.83 + time * 5
            chip.entity.orientation = .init(angle: rotation, axis: spinAxis)
        }
    }
}
