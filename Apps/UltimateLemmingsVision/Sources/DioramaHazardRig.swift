import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaHazardRig {
    let entity = Entity()
    private let isFire: Bool
    private let height: Float
    private var parts: [Entity] = []
    private let startPhase: Float

    private static let deepWater = waterMaterial(.init(red: 0.12, green: 0.40, blue: 0.48, alpha: 1), opacity: 0.47)
    private static let glazedWater = waterMaterial(.init(red: 0.28, green: 0.67, blue: 0.73, alpha: 1), opacity: 0.57)
    private static let foam = DioramaCraft.finish(.init(red: 0.64, green: 0.83, blue: 0.78, alpha: 1), roughness: 0.65)
    private static let coal = DioramaCraft.finish(.init(red: 0.34, green: 0.15, blue: 0.11, alpha: 1), roughness: 0.92)
    private static let flame = DioramaCraft.finish(.init(red: 0.81, green: 0.31, blue: 0.10, alpha: 1), roughness: 0.57)
    private static let ember = DioramaCraft.finish(.init(red: 0.97, green: 0.65, blue: 0.22, alpha: 1), roughness: 0.59)

    init?(_ prop: MobileDioramaProp, section: DioramaSection) {
        let bounds = prop.contact
        let left = max(bounds.minX, Double(section.x))
        let right = min(bounds.maxX, Double(section.x + section.width))
        let top = max(bounds.minY, Double(section.y))
        let bottom = min(bounds.maxY, Double(section.y + section.height))
        guard left < right, top < bottom else { return nil }
        let width = Float(right - left)
        height = Float(bottom - top)
        isFire = prop.kind == .fire
        startPhase = Float(left * 0.13 + top * 0.19)
        entity.position = [Float(left) - Float(section.x) + width * 0.5, Float(section.y) - Float(top), 0.35]
        if isFire { buildFire(width: width) }
        else { buildWater(width: width) }
    }

    func draw(time: Float, reducedMotion: Bool) {
        for (index, part) in parts.enumerated() {
            let phase = startPhase + Float(index) * 1.37
            if isFire {
                let fire = DioramaHazardMotion.flame(time: time, phase: phase, reducedMotion: reducedMotion)
                part.scale.y = height * fire.height
                part.orientation = .init(angle: fire.tilt, axis: [1, 0, 0])
            } else {
                let water = DioramaHazardMotion.water(time: time, phase: phase, reducedMotion: reducedMotion)
                part.position.y = 0.05 + water.lift
                part.position.z = (index.isMultiple(of: 2) ? 2.7 : 0.1) + water.offsetDepth
            }
        }
    }

    private func buildWater(width: Float) {
        let edge = min(0.32, height * 0.45)
        let body = DioramaCraft.box([width, height, 12.2], Self.deepWater,
                                   radius: min(0.15, min(width, height) * 0.30), at: [0, -0.5 * height, -3.2])
        let surface = DioramaCraft.box([width, edge, 12.3], Self.glazedWater,
                                      radius: min(0.12, edge * 0.4), at: [0, -0.5 * edge, -3.2])
        body.components.set(DynamicLightShadowComponent(castsShadow: false))
        surface.components.set(DynamicLightShadowComponent(castsShadow: false))
        surface.name = "water-surface"
        entity.addChild(body)
        entity.addChild(surface)
        let count = min(18, max(1, Int(ceil(width / 6.5))))
        let spacing = width / Float(count)
        for index in 0..<count {
            let x = spacing * (Float(index) + 0.5) - width * 0.5
            let crest = DioramaCraft.oval([spacing * 0.72, 0.16, 0.52], Self.foam, at: [x, 0, 0])
            crest.components.set(DynamicLightShadowComponent(castsShadow: false))
            crest.name = "water-crest-\(index)"
            entity.addChild(crest)
            parts.append(crest)
        }
    }

    private func buildFire(width: Float) {
        let bed = min(1.13, height * 0.35)
        let coals = DioramaCraft.box([width, bed, 8.6], Self.coal,
                                    radius: min(0.26, bed * 0.35), at: [0, -height + bed * 0.5, -1.62])
        coals.name = "fire-bed"
        entity.addChild(coals)
        let count = min(18, max(1, Int(ceil(width / 6))))
        let spacing = width / Float(count)
        for index in 0..<count {
            let licking = Entity()
            licking.name = "fire-tongue-\(index)"
            licking.position = [spacing * (Float(index) + 0.5) - width * 0.5, -height,
                                index.isMultiple(of: 2) ? -0.25 : -1.35]
            let outer = DioramaCraft.form(Self.tongue, Self.flame, scale: [spacing * 0.88, 1, 4.2])
            let inner = DioramaCraft.form(Self.tongue, Self.ember, scale: [spacing * 0.42, 0.68, 2.2], at: [0, 0.03, 1.42])
            let flip: Float = index.isMultiple(of: 2) ? 0 : .pi
            outer.orientation = .init(angle: flip, axis: [0, 1, 0])
            inner.orientation = outer.orientation
            licking.addChild(outer)
            licking.addChild(inner)
            entity.addChild(licking)
            parts.append(licking)
        }
    }

    private static let tongue: MeshResource = {
        var mesh = DioramaCraftMesh()
        mesh.loft([(0.01, 0, 0.45, 0.46), (0.25, -0.05, 0.44, 0.49), (0.53, -0.02, 0.35, 0.32),
                   (0.79, 0.14, 0.18, 0.21), (0.97, 0.39, 0.014, 0.036)], sides: 12)
        return mesh.resource() ?? DioramaCraft.sphere
    }()

    private static func waterMaterial(_ color: UIColor, opacity: Float) -> PhysicallyBasedMaterial {
        var material = DioramaCraft.finish(color, roughness: 0.40)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return material
    }
}
