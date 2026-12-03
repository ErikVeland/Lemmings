import LemmingsDiorama
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaLandmarks {
    struct Hatch {
        let entity: Entity
        let hinge: Entity
        let opening: Range<Int>?
        let side: Float

        @MainActor func setFrame(_ frame: Float, reducedMotion: Bool) {
            let swing = DioramaLandmarkMotion.hatchProgress(frame: frame, opening: opening, reducedMotion: reducedMotion)
            hinge.orientation = .init(angle: side * 1.72 * swing, axis: [0, 0, 1])
        }
    }

    static func hatch(halfWidth: Float, height: Float, supports: [SIMD2<Float>], opening: Range<Int>?) -> Hatch {
        let hatch = Entity()
        let bottom: Float = 2.1
        let slotDepth: Float = 9.0
        let width = halfWidth * 2
        let chamberHeight = height - bottom
        let middle = (height + bottom) * 0.5
        let side: Float = (supports.last?.y ?? 0) > (supports.first?.y ?? 0) ? -1 : 1
        hatch.addChild(DioramaCraft.box([width + 2.5, 1.38, slotDepth + 2.2], DioramaCraft.wood, radius: 0.42,
                                        at: [0, height + 0.2, -0.12]))
        hatch.addChild(DioramaCraft.box([width + 1.9, chamberHeight, 1.2], DioramaCraft.wood, radius: 0.36,
                                        at: [0, middle, -slotDepth / 2 - 0.53]))
        for edge: Float in [-1, 1] {
            let x = edge * (halfWidth + 0.64)
            hatch.addChild(DioramaCraft.box([1.38, chamberHeight + 0.55, slotDepth + 0.7],
                DioramaCraft.woodLight, radius: 0.36, at: [x, middle - 0.18, -0.15]))
            hatch.addChild(DioramaCraft.box([1.76, 0.9, slotDepth + 1.1], DioramaCraft.brass, radius: 0.21,
                                            at: [x, bottom - 0.04, 0]))
        }
        for (index, edge) in [Float(-1), 1].enumerated() {
            let plank = DioramaCraft.box([halfWidth + 0.48, chamberHeight - 0.34 + Float(index) * 0.34, 1.14],
                index == 0 ? DioramaCraft.woodLight : DioramaCraft.wood, radius: 0.27,
                at: [edge * (halfWidth * 0.5 + 0.13), middle + Float(index) * 0.1, slotDepth / 2 + 0.5])
            hatch.addChild(plank)
        }
        for y in [bottom + 0.34, height - 1.05] {
            hatch.addChild(DioramaCraft.box([width + 1.52, 0.60, 0.55], DioramaCraft.brass, radius: 0.14,
                                            at: [0, y, slotDepth / 2 + 1.00]))
        }
        let door = Entity()
        door.position = [side * halfWidth, bottom - 0.16, 0]
        hatch.addChild(door)
        for board in 0..<5 {
            let span = width / 5
            let x = -side * (Float(board) + 0.5) * span
            let material = board.isMultiple(of: 2) ? DioramaCraft.wood : DioramaCraft.woodLight
            door.addChild(DioramaCraft.box([span - 0.13, 0.76, slotDepth - 0.38], material, radius: 0.22, at: [x, 0, 0]))
        }
        for z in [-slotDepth * 0.41, slotDepth * 0.41] {
            door.addChild(DioramaCraft.box([width - 0.25, 0.37, 0.62], DioramaCraft.brass, radius: 0.11,
                                           at: [-side * halfWidth, -0.30, z]))
            hatch.addChild(DioramaCraft.oval([1.14, 1.14, 1.31], DioramaCraft.brass, at: door.position + [0, 0, z]))
        }

        var rope = DioramaCraftMesh()
        for support in supports {
            let start = SIMD3<Float>(support.x * 0.72, height + 0.73, -3.6)
            let end = SIMD3<Float>(support.x, support.y, -5.5)
            if support.y > height + 1 {
                for strand in 0..<2 {
                    let points = (0...18).map { index -> SIMD3<Float> in
                        let t = Float(index) / 18
                        let phase = Float(index) * 1.28 + Float(strand) * .pi
                        return start + (end - start) * t + [0.24 * sin(phase), 0, 0.24 * cos(phase)]
                    }
                    rope.tube(points, radii: Array(repeating: 0.18, count: points.count), sides: 5)
                }
            } else {
                let toe = end - [0, 0.35, 4.8]
                let span = start - toe
                let brace = DioramaCraft.box([1.69, simd_length(span), 1.90], DioramaCraft.wood, radius: 0.27,
                                              at: (start + toe) * 0.5)
                brace.orientation = .init(from: [0, 1, 0], to: simd_normalize(span))
                hatch.addChild(brace)
                let joist = DioramaCraft.box([2.94, 0.85, 3.9], DioramaCraft.stone, radius: 0.30, at: toe)
                hatch.addChild(joist)
            }
            hatch.addChild(DioramaCraft.oval([1.12, 0.99, 1.25], DioramaCraft.brass, at: start))
        }
        if let mesh = rope.resource() { hatch.addChild(DioramaCraft.form(mesh, DioramaCraft.rootTip)) }
        return .init(entity: hatch, hinge: door, opening: opening, side: side)
    }

    static func exit(mouth: Float, height: Float, bend: Float) -> Entity {
        let exit = Entity()
        let h = max(17, height)
        let shoulder = h * 0.49
        let crown = h * 0.45
        let collar = max(2.3, h * 0.16)
        let back = -DioramaExitPassage.recessDepth + DioramaExitPassage.thresholdDepth - 3.5
        let floor: Float = -0.32

        let tones: [CGFloat] = [0.66, 0.84, 0.97]
        let shades = tones.map { value -> PhysicallyBasedMaterial in
            var stone = DioramaCraft.stone
            stone.baseColor.tint = UIColor(red: value, green: value * 0.91, blue: value * 0.79, alpha: 1)
            return stone
        }
        for side: Float in [-1, 1] {
            for course in 0..<3 {
                let wobble = sin(Float(course) * 2.09 + side) * 0.38
                let piece = DioramaCraft.box([collar * 1.65, shoulder / 3 + 0.47, 6.8 + wobble],
                    shades[(course + (side > 0 ? 1 : 0)) % 3], radius: 0.72,
                    at: [side * (mouth + collar * 0.57 + wobble), floor + (Float(course) + 0.5) * shoulder / 3, -0.28 + wobble])
                piece.orientation = .init(angle: side * (0.072 - Float(course) * 0.036), axis: [0, 0, 1])
                exit.addChild(piece)
            }
        }
        for index in 0...10 {
            let angle = Float(index) * .pi / 10
            let wobble = sin(Float(index) * 3.71) * 0.44
            let x = cos(angle) * (mouth + collar * 0.47 + wobble)
            let y = floor + shoulder + sin(angle) * (crown + collar * 0.44 + wobble)
            let width = (mouth + collar) * 0.30
            let size = SIMD3(width + wobble, collar * (index == 5 ? 1.65 : 1.37), 6.5 + wobble)
            let block = DioramaCraft.box(size, shades[(index * 5) % 3], radius: 0.67, at: [x, y, -0.8 + wobble])
            block.orientation = .init(angle: angle - .pi / 2 + wobble * 0.10, axis: [0, 0, 1])
            exit.addChild(block)
            if (2...8).contains(index), !index.isMultiple(of: 3) {
                exit.addChild(DioramaCraft.oval([width * 0.95, 0.70 + abs(wobble), 3.2], DioramaCraft.turf,
                    at: [x + 0.5 * wobble, y + collar * 0.65, 0.75 + wobble]))
            }
        }

        func opening(span: Float, height: Float, z: Float, x: Float, base: Float) -> [SIMD3<Float>] {
            let roof = (0...12).map { step -> SIMD3<Float> in
                let angle = .pi - Float(step) * .pi / 12
                return [x + span * cos(angle), base + shoulder + height * sin(angle), z]
            }
            return [[x - span, base, z]] + roof + [[x + span, base, z]]
        }
        let rings = [opening(span: mouth, height: crown, z: 1.5, x: 0, base: floor),
                     opening(span: mouth * 0.93, height: crown * 0.98, z: -4.3, x: bend * 0.16, base: floor - 0.13),
                     opening(span: mouth * 0.80, height: crown * 0.96, z: back, x: bend, base: floor - 0.48)]
        var liner = DioramaCraftMesh()
        let centre = SIMD3<Float>(0, floor + shoulder * 0.75, -6)
        for band in 0..<(rings.count - 1) {
            let leading = rings[band], trailing = rings[band + 1]
            for index in 0..<leading.count {
                let next = (index + 1) % leading.count
                let a = leading[index], b = leading[next], c = trailing[next], d = trailing[index]
                let ringX = (leading[0].x + leading[leading.count - 1].x) * 0.5
                let radial = SIMD3(a.x + b.x - 2 * ringX, a.y + b.y - 2 * centre.y, 0)
                let outside = (a + b) * 0.5 + radial
                liner.facet(a, b, d, centre: outside)
                liner.facet(b, c, d, centre: outside)
            }
        }
        var interior = DioramaCraft.stone
        interior.baseColor.tint = UIColor(red: 0.48, green: 0.36, blue: 0.29, alpha: 1)
        if let mesh = liner.resource() { exit.addChild(DioramaCraft.form(mesh, interior)) }

        var wall = DioramaCraftMesh()
        let backRim = rings[2]
        let middle = SIMD3<Float>(bend, centre.y, back)
        for index in backRim.indices {
            wall.facet(middle, backRim[index], backRim[(index + 1) % backRim.count], centre: middle - [0, 0, 1])
        }
        if let mesh = wall.resource() { exit.addChild(DioramaCraft.form(mesh, DioramaCraft.wood)) }
        for board in -2...2 {
            let x = bend + Float(board) * mouth * 0.275
            let length = shoulder + crown * (1 - abs(Float(board)) * 0.13)
            let plank = DioramaCraft.box([mouth * 0.267, length, 0.35], DioramaCraft.woodLight, radius: 0.12,
                at: [x, floor + length * 0.5, back + 0.31])
            exit.addChild(plank)
        }
        exit.addChild(DioramaCraft.box([mouth * 2.08, 0.74, 5.4], shades[1], radius: 0.30,
            at: [0, floor - 0.16, 2.9]))
        let lanternSide: Float = bend < 0 ? 1 : -1
        addLantern(to: exit, at: [lanternSide * mouth * 0.71, floor + shoulder + 0.72, -4.5])
        return exit
    }

    private static func addLantern(to exit: Entity, at fixture: SIMD3<Float>) {
        let amber = UIColor(red: 1, green: 0.63, blue: 0.24, alpha: 1)
        let pane = DioramaCraft.box([1.77, 2.31, 1.65], UnlitMaterial(color: amber), radius: 0.22, at: fixture)
        exit.addChild(pane)
        for y: Float in [-1.24, 1.24] {
            exit.addChild(DioramaCraft.box([2.13, 0.40, 1.99], DioramaCraft.iron, radius: 0.13, at: fixture + [0, y, 0]))
        }
        for x: Float in [-0.80, 0.80] {
            for z: Float in [-0.71, 0.71] {
                exit.addChild(DioramaCraft.box([0.15, 2.34, 0.15], DioramaCraft.iron, radius: 0.05, at: fixture + [x, 0, z]))
            }
        }
        var hook = DioramaCraftMesh()
        hook.tube((0...12).map { index in
            let angle = Float(index) * .pi / 6
            return fixture + [0.44 * cos(angle), 1.76 + 0.41 * sin(angle), -0.18]
        }, radii: Array(repeating: 0.10, count: 13), sides: 6)
        if let mesh = hook.resource() { exit.addChild(DioramaCraft.form(mesh, DioramaCraft.brass)) }
        let glow = PointLight()
        glow.light.color = amber
        glow.light.intensity = 11
        glow.light.attenuationRadius = 0.075
        glow.position = fixture + [0.64, -0.34, 1.47]
        exit.addChild(glow)
    }
}
