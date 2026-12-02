import RealityKit
import UIKit

@MainActor
enum DioramaLandmarks {
    private static let chippedStones: [MeshResource] = (0..<4).map { index in
        let offset = Float(index) * 0.04 - 0.06
        var sculpt = DioramaCraftMesh()
        sculpt.loft([(-0.51, -offset, 0.31, 0.38), (-0.38, -0.065, 0.5, 0.41),
                     (-0.19, offset, 0.49, 0.49), (0.32, -offset, 0.43 + offset, 0.48 - offset),
                     (0.49, offset, 0.29, 0.36)], sides: 7)
        return sculpt.resource() ?? .generateBox(size: [1, 1, 1], cornerRadius: 0.12)
    }

    static func hatch(width: Float, height: Float) -> Entity {
        let hatch = Entity()
        let mount = DioramaCraft.box([width * 0.82, 1.18, 9.4], DioramaCraft.brass, radius: 0.37,
                                     at: [0, height + 0.8, -2.4])
        hatch.addChild(mount)
        let door = Entity()
        door.orientation = .init(angle: -0.71, axis: [1, 0, 0])
        door.position = [0, height * 0.12 - 0.65, -0.8]
        hatch.addChild(door)
        for board in 0..<5 {
            let span = width * 0.174
            let x = (Float(board) - 2) * span
            let material = board.isMultiple(of: 2) ? DioramaCraft.wood : DioramaCraft.woodLight
            door.addChild(DioramaCraft.box([span - 0.13, 0.86, 8.4], material, radius: 0.22, at: [x, 0, 0]))
        }
        for z: Float in [-3.86, 3.86] {
            door.addChild(DioramaCraft.box([width * 0.94, 0.37, 0.68], DioramaCraft.brass, radius: 0.11, at: [0, -0.35, z]))
            for x: Float in [-0.38, -0.20, 0.20, 0.38] {
                door.addChild(DioramaCraft.oval([0.49, 0.44, 0.49], DioramaCraft.brass, at: [x * width, -0.61, z]))
            }
        }
        var rope = DioramaCraftMesh()
        for side: Float in [-1, 1] {
            let x = side * width * 0.35
            for strand in 0..<2 {
                let points = (0...15).map { index -> SIMD3<Float> in
                    let t = Float(index) / 15
                    let phase = Float(index) * 0.9 + Float(strand) * .pi
                    return [x + 0.34 * sin(phase) + side * t * 0.63,
                            height + 0.4 - t * height * 0.91,
                            -2.1 + t * 3.8 + 0.27 * cos(phase)]
                }
                rope.tube(points, radii: Array(repeating: 0.175, count: points.count), sides: 5)
            }
            door.addChild(DioramaCraft.oval([1.32, 0.89, 1.02], DioramaCraft.brass, at: [x, 0.57, 2.8]))
        }
        if let mesh = rope.resource() { hatch.addChild(DioramaCraft.form(mesh, DioramaCraft.rootTip)) }
        return hatch
    }

    static func exit(width: Float, height: Float) -> Entity {
        let exit = Entity()
        let stone = DioramaCraft.stone
        var shades: [PhysicallyBasedMaterial] = []
        for value: CGFloat in [0.75, 0.88, 1.03] {
            var shade = stone
            shade.baseColor.tint = UIColor(white: min(value, 1), alpha: 1)
            shades.append(shade)
        }
        for side: Float in [-1, 1] {
            for course in 0..<3 {
                let wobble = Float(course % 2) * 0.31
                let size = SIMD3(width * (course == 0 ? 0.27 : 0.23), height * 0.19, 13)
                let variant = course + (side > 0 ? 1 : 0)
                let stone = DioramaCraft.form(chippedStones[variant % 4], shades[variant % 3], scale: size,
                    at: [side * (width * 0.36 + wobble), height * (Float(course) + 0.5) * 0.164, -3.4 - wobble])
                stone.orientation = .init(angle: side * (0.065 - Float(course) * 0.06), axis: [0, 0, 1])
                exit.addChild(stone)
            }
        }
        for index in 0...8 {
            let angle = Float(index) * .pi / 8
            let centre = SIMD3(cos(angle) * width * 0.36, height * (0.51 + sin(angle) * 0.32), -3.35)
            let size = SIMD3(width * (index == 4 ? 0.20 : 0.18), height * (index == 4 ? 0.23 : 0.18), 13.4)
            let stone = DioramaCraft.form(chippedStones[index % 4], shades[(index * 5) % 3], scale: size, at: centre)
            stone.orientation = .init(angle: angle - .pi / 2, axis: [0, 0, 1])
            exit.addChild(stone)
        }
        let fixture: SIMD3<Float> = [0, height * 0.54, -2.6]
        let amber = UIColor(red: 1, green: 0.65, blue: 0.22, alpha: 1)
        let pane = DioramaCraft.box([1.94, 2.50, 1.85], UnlitMaterial(color: amber), radius: 0.33, at: fixture)
        exit.addChild(pane)
        for y: Float in [-1.33, 1.34] {
            exit.addChild(DioramaCraft.box([2.32, 0.31, 2.16], DioramaCraft.iron, radius: 0.14, at: fixture + [0, y, 0]))
        }
        for x: Float in [-0.80, 0.80] {
            for z: Float in [-0.71, 0.71] {
                exit.addChild(DioramaCraft.box([0.17, 2.64, 0.17], DioramaCraft.iron, radius: 0.06, at: fixture + [x, 0, z]))
            }
        }
        let glow = PointLight()
        glow.light.color = amber
        exit.addChild(DioramaCraft.box([0.26, 2.5, 0.26], DioramaCraft.iron, radius: 0.07, at: fixture + [0, 2.5, 0]))
        exit.addChild(DioramaCraft.oval([1.5, 0.58, 1.4], DioramaCraft.brass, at: fixture + [0, 1.53, 0]))
        glow.light.intensity = 1.85
        glow.light.attenuationRadius = 0.075
        glow.position = fixture + [0, -0.28, 1.47]
        exit.addChild(glow)
        return exit
    }
}
