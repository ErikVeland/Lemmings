import LemmingsGameArt
import LemmingsMobileCore
import RealityKit
import SwiftUI
import UIKit

struct DioramaHUDLayout: Equatable {
    static let width: CGFloat = 1248
    static let skillCornerRadius: CGFloat = 16
    let skillCount: Int
    let tierCount: Int

    var desktop: GameDesktopHUDLayout {
        GameDesktopHUDLayout(width: Self.width, skillCount: skillCount, tierWidth: CGFloat(tierCount) * 56)
    }

    var height: CGFloat { desktop.panel.height + 54 }

    var options: CGRect {
        CGRect(x: desktop.panel.minX, y: desktop.minimap.minY, width: 56, height: 44)
    }

    var tiers: [CGRect] {
        guard tierCount > 0 else { return [] }
        let group = desktop.tiers
        let width = group.width / CGFloat(tierCount)
        return (0..<tierCount).map { index in
            CGRect(x: group.minX + CGFloat(index) * width, y: group.minY, width: width, height: group.height)
        }
    }

    var skillBanks: [CGRect] {
        let frames = desktop.skills
        var banks = frames
        for indices in GameHUDControlGroup.groups(frames, maximumGap: 0.01) {
            let bank = indices.reduce(CGRect.null) { $0.union(frames[$1]) }
            for index in indices { banks[index] = bank }
        }
        return banks
    }

    static func skillContour(in bank: CGRect, inset: CGFloat) -> CGPath {
        GameControlGroupArt.path(in: bank, inset: inset, bottomLeft: true, bottomRight: true,
                                 screenEdges: true, topLeft: true, topRight: true, screenRadius: skillCornerRadius)
    }
}

@MainActor
enum DioramaHUDStone {
    private static let depth: Float = 0.004
    private static let bevel: Float = 0.0008
    // Keep the backing inside the bitmap silhouette under close perspective.
    private static let faceInset: CGFloat = 9
    private static let textureRepeat: CGFloat = 128

    private static let maps = (
        albedo: DioramaCraft.surfaceTexture("Strata", extension: "jpg", semantic: .color),
        normal: DioramaCraft.surfaceTexture("HUDStoneNormal", extension: "png", semantic: .normal),
        roughness: DioramaCraft.surfaceTexture("HUDStoneRoughness", extension: "png", semantic: .scalar)
    )
    private static let redStone = finish(
        colour: UIColor(red: 0.54, green: 0.26, blue: 0.26, alpha: 1),
        tint: UIColor(red: 0.77, green: 0.48, blue: 0.80, alpha: 1))
    private static let oliveStone = finish(
        colour: UIColor(red: 0.38, green: 0.41, blue: 0.31, alpha: 1),
        tint: UIColor(red: 0.53, green: 0.80, blue: 0.94, alpha: 1))
    private static let lemmixStone = finish(
        colour: UIColor(red: 0.19, green: 0.32, blue: 0.26, alpha: 1),
        tint: UIColor(red: 0.31, green: 0.63, blue: 0.64, alpha: 1))

    static func models(for layout: DioramaHUDLayout, width: Float, lemmix: Bool = false, omitsSkillBackings: Bool = false) -> [ModelEntity] {
        let desktop = layout.desktop
        let factor = CGFloat(width) / DioramaHUDLayout.width
        let centre = CGPoint(x: DioramaHUDLayout.width / 2, y: layout.height / 2)

        func plate(_ name: String, frame: CGRect, outline: CGPath,
                   finish: PhysicallyBasedMaterial? = nil) -> ModelEntity? {
            var axes = CGAffineTransform(a: factor, b: 0, c: 0, d: -factor,
                                         tx: -frame.midX * factor, ty: frame.midY * factor)
            guard !outline.isEmpty, let contour = outline.copy(using: &axes) else { return nil }
            var extrusion = MeshResource.ShapeExtrusionOptions()
            extrusion.extrusionMethod = .linear(depth: depth - 2 * bevel)
            extrusion.chamferRadius = bevel
            extrusion.chamferMode = .both
            extrusion.boundaryResolution = .uniformSegmentsPerSpan(segmentCount: 6)
            extrusion.chamferResolution = .uniformSegmentsPerSpan(segmentCount: 2)
            guard let mesh = try? MeshResource(extruding: Path(contour), extrusionOptions: extrusion) else { return nil }
            var material = finish ?? (lemmix ? lemmixStone : redStone)
            let repeats = Float(max(frame.width, frame.height) / textureRepeat)
            material.textureCoordinateTransform = .init(
                offset: [Float(frame.minX / textureRepeat), Float(frame.minY / textureRepeat)],
                scale: .init(repeating: repeats))
            let model = ModelEntity(mesh: mesh, materials: [material])
            model.name = "hud-\(name)"
            model.position = [Float((frame.midX - centre.x) * factor),
                              Float((centre.y - frame.midY) * factor), -depth / 2]
            model.components.set(DynamicLightShadowComponent(castsShadow: false))
            return model
        }

        func cell(_ frame: CGRect, in bank: CGPath) -> CGPath {
            bank.intersection(CGPath(rect: frame.insetBy(dx: faceInset, dy: faceInset), transform: nil))
        }

        let skillBanks = layout.skillBanks
        var models: [ModelEntity] = omitsSkillBackings ? [] : desktop.skills.enumerated().compactMap { index, frame in
            let bank = DioramaHUDLayout.skillContour(in: skillBanks[index], inset: faceInset)
            return plate("skill-\(index)", frame: frame, outline: cell(frame, in: bank))
        }
        let release = desktop.rateDown.union(desktop.rateUp)
        let transport = GameControlGroupArt.path(in: release.union(desktop.speed), inset: faceInset)
        let timeline = desktop.timelineGroup ?? desktop.timeline
        models += [
            plate("end-run", frame: desktop.endRun, outline: GameControlGroupArt.path(in: desktop.endRun, inset: faceInset)),
            plate("release-rate", frame: release, outline: cell(release, in: transport)),
            plate("speed", frame: desktop.speed, outline: cell(desktop.speed, in: transport)),
            plate("timeline", frame: timeline, outline: GameControlGroupArt.path(in: timeline, inset: faceInset))
        ].compactMap { $0 }
        let presetBank = GameControlGroupArt.path(in: desktop.tiers, inset: faceInset)
        models += layout.tiers.enumerated().compactMap { index, frame in
            plate("tier-\(index)", frame: frame, outline: cell(frame, in: presetBank))
        }
        let options = layout.options.insetBy(dx: 2, dy: -5)
        // The Options socket leaves two points outside the painted stone.
        let optionsPath = GameControlShape.square.path(in: options, inset: faceInset + 2)
        if let backing = plate("options", frame: options, outline: optionsPath, finish: oliveStone) { models.append(backing) }
        return models
    }

    private static func finish(colour: UIColor, tint: UIColor) -> PhysicallyBasedMaterial {
        var material = DioramaCraft.finish(colour, roughness: 0.90)
        if let albedo = maps.albedo {
            material.baseColor = .init(tint: tint, texture: albedo)
        }
        if let normal = maps.normal {
            material.normal = .init(texture: normal)
        }
        if let roughness = maps.roughness {
            material.roughness = .init(texture: roughness)
        }
        material.specular = 0.38
        return material
    }
}
