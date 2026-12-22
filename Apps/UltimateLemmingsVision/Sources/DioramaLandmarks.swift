import CoreGraphics
import LemmingsDiorama
import LemmingsMobileCore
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

    struct HatchFinish {
        enum Material: CaseIterable { case timber, mineral, iron }
        let material: Material
        let tint: SIMD3<Float>

        static let timber = Self(material: .timber, tint: [0.52, 0.34, 0.19])

        static func sample(in terrain: MobileDioramaTerrain, around bounds: MobileRect, chronicles: Bool = false) -> Self {
            let centreX = Int(bounds.midX), top = Int(bounds.minY), floor = Int(bounds.maxY)
            var metal = 0, solids = 0, coloured = 0, coolNeutral = 0, industrialAccent = 0
            var colour = SIMD3<Float>.zero
            for x in stride(from: centreX - 28, through: centreX + 28, by: 4) where (0..<terrain.width).contains(x) {
                for y in stride(from: top - 22, through: floor + 34, by: 4) where (0..<terrain.height).contains(y) {
                    let i = y * terrain.width + x
                    guard terrain.initialSolid.indices.contains(i), terrain.initialSolid[i] != 0 else { continue }
                    solids += 1
                    if terrain.steel.indices.contains(i), terrain.steel[i] != 0 { metal += 1 }
                    let pixel = i * 4
                    guard terrain.artwork.indices.contains(pixel + 3), terrain.artwork[pixel + 3] > 0 else { continue }
                    let rgb = SIMD3(Float(terrain.artwork[pixel]), Float(terrain.artwork[pixel + 1]),
                                    Float(terrain.artwork[pixel + 2])) / 255
                    guard max(rgb.x, rgb.y, rgb.z) > 0.15 else { continue }
                    colour += rgb
                    coloured += 1
                    let high = max(rgb.x, rgb.y, rgb.z), low = min(rgb.x, rgb.y, rgb.z)
                    if high > 0.36 && high - low < 0.14 { coolNeutral += 1 }
                    if rgb.y > max(rgb.x, rgb.z) * 1.22 && rgb.y > 0.32 { industrialAccent += 1 }
                }
            }
            let pigment = coloured > 0 ? colour / Float(coloured) : SIMD3<Float>(0.57, 0.47, 0.32)
            // Chronicles has painted metal scenery that is not always a steel collision tile.
            // Neutral lit panels with green accents identify the visible material rather than
            // making every Chronicles entrance an industrial one.
            let paintedIndustrial = chronicles && coloured > 8 && coolNeutral * 5 >= coloured
                && industrialAccent * 12 >= coloured
            if (metal >= 4 && metal * 3 >= solids) || paintedIndustrial {
                return .init(material: .iron, tint: [0.39, 0.40, 0.40] + pigment * 0.25)
            }
            if terrain.authoredSurface == .masonry || terrain.style == 2 || terrain.style == 3 {
                return .init(material: .mineral, tint: [0.33, 0.25, 0.17] + pigment * 0.53)
            }
            return .init(material: .timber, tint: [0.37, 0.25, 0.13] + pigment * 0.26)
        }
    }

    private static let hatchTextures: [HatchFinish.Material: (albedo: TextureResource, normal: TextureResource)] = {
        Dictionary(uniqueKeysWithValues: HatchFinish.Material.allCases.compactMap { kind in
            guard let maps = hatchTextureMaps(kind) else { return nil }
            return (kind, maps)
        })
    }()

    private static func hatchTextureMaps(_ kind: HatchFinish.Material) -> (TextureResource, TextureResource)? {
        let size = 128
        func heights(_ ix: Int, _ iy: Int) -> Float {
            let u = Float((ix + size) % size) / Float(size), v = Float((iy + size) % size) / Float(size)
            let a = u * 2 * Float.pi, b = v * 2 * Float.pi
            let worn = sin(13 * a + 9 * b) * sin(9 * a - 11 * b)
            switch kind {
            case .timber:
                let weave = b + 0.069 * sin(2 * a + b) + 0.032 * sin(5 * a - 3 * b)
                let fibre = sin(12 * weave + 0.71 * sin(4 * a)) * 0.15 + sin(31 * weave) * 0.052
                return 0.58 + fibre + 0.064 * sin(4 * b + 2 * a) + 0.034 * worn
            case .mineral:
                let bed = pow(abs(sin(4 * b + 0.18 * sin(3 * a))), 0.26)
                return 0.32 + 0.22 * bed + 0.082 * worn + 0.045 * sin(17 * a - 23 * b)
            case .iron:
                let tooling = sin(29 * b + 0.14 * sin(2 * a)) * 0.035
                let patina = sin(2 * a + 3 * b) * sin(7 * a - 2 * b)
                return 0.64 + tooling + 0.095 * patina + 0.026 * worn
            }
        }
        func byte(_ v: Float) -> UInt8 { UInt8((max(0, min(1, v)) * 255).rounded()) }
        var colours: [UInt8] = [], normals: [UInt8] = []
        colours.reserveCapacity(size * size * 4)
        normals.reserveCapacity(size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let grain = heights(x, y)
                let shade = byte(0.50 + 0.48 * grain)
                colours.append(contentsOf: [shade, shade, shade, 255])
                let gain: Float = kind == .iron ? 0.32 : 0.48
                let normal = simd_normalize(SIMD3<Float>((heights(x - 1, y) - heights(x + 1, y)) * gain,
                                              (heights(x, y + 1) - heights(x, y - 1)) * gain, 1))
                normals.append(contentsOf: [byte(normal.x * 0.5 + 0.5), byte(normal.y * 0.5 + 0.5),
                                            byte(normal.z * 0.5 + 0.5), 255])
            }
        }
        func image(_ bytes: [UInt8], space: CGColorSpace) -> CGImage? {
            guard let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
            return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                           space: space, bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                           provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        guard let colour = image(colours, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),
              let relief = image(normals, space: CGColorSpace(name: CGColorSpace.linearSRGB) ?? CGColorSpaceCreateDeviceRGB()),
              let albedo = try? TextureResource(image: colour, options: .init(semantic: .color)),
              let normal = try? TextureResource(image: relief, options: .init(semantic: .normal)) else { return nil }
        return (albedo, normal)
    }

    private static func hatchMaterial(_ kind: HatchFinish.Material, tint: SIMD3<Float>) -> PhysicallyBasedMaterial {
        let value = simd_clamp(tint, .zero, .one)
        let colour = UIColor(red: CGFloat(value.x), green: CGFloat(value.y), blue: CGFloat(value.z), alpha: 1)
        var surface = DioramaCraft.finish(colour, roughness: kind == .iron ? 0.57 : 0.87, metal: kind == .iron ? 0.62 : 0)
        if let maps = hatchTextures[kind] {
            surface.baseColor = .init(tint: colour, texture: .init(maps.albedo))
            surface.normal = .init(texture: .init(maps.normal))
        }
        return surface
    }

    static func hatch(halfWidth: Float, height: Float, supports: [SIMD2<Float>], opening: Range<Int>?,
                      finish: HatchFinish = .timber) -> Hatch {
        let hatch = Entity()
        let frame = hatchMaterial(finish.material, tint: finish.tint)
        let fascia = hatchMaterial(finish.material, tint: finish.tint * 1.14)
        let boardKind: HatchFinish.Material = finish.material == .iron ? .iron : .timber
        let doorColour = finish.material == .mineral ? finish.tint * SIMD3<Float>(0.85, 0.74, 0.59) : finish.tint
        let shutter = hatchMaterial(boardKind, tint: doorColour * 0.90)
        let shutterLight = hatchMaterial(boardKind, tint: doorColour * 1.09)
        let hardware = hatchMaterial(.iron, tint: finish.material == .iron ? [0.38, 0.43, 0.46] : [0.63, 0.44, 0.23])
        let bottom: Float = 2.1
        let slotDepth: Float = 9.0
        let width = halfWidth * 2
        let chamberHeight = height - bottom
        let middle = (height + bottom) * 0.5
        let side: Float = (supports.last?.y ?? 0) > (supports.first?.y ?? 0) ? -1 : 1
        hatch.addChild(DioramaCraft.box([width + 2.5, 1.38, slotDepth + 2.2], frame, radius: 0.42,
                                        at: [0, height + 0.2, -0.12]))
        hatch.addChild(DioramaCraft.box([width + 1.9, chamberHeight, 1.2], frame, radius: 0.36,
                                        at: [0, middle, -slotDepth / 2 - 0.53]))
        for edge: Float in [-1, 1] {
            let x = edge * (halfWidth + 0.64)
            hatch.addChild(DioramaCraft.box([1.38, chamberHeight + 0.55, slotDepth + 0.7],
                fascia, radius: 0.36, at: [x, middle - 0.18, -0.15]))
            hatch.addChild(DioramaCraft.box([1.76, 0.9, slotDepth + 1.1], hardware, radius: 0.21,
                                            at: [x, bottom - 0.04, 0]))
        }
        for (index, edge) in [Float(-1), 1].enumerated() {
            let plank = DioramaCraft.box([halfWidth + 0.48, chamberHeight - 0.34 + Float(index) * 0.34, 1.14],
                index == 0 ? fascia : frame, radius: 0.27,
                at: [edge * (halfWidth * 0.5 + 0.13), middle + Float(index) * 0.1, slotDepth / 2 + 0.5])
            hatch.addChild(plank)
        }
        for y in [bottom + 0.34, height - 1.05] {
            hatch.addChild(DioramaCraft.box([width + 1.52, 0.60, 0.55], hardware, radius: 0.14,
                                            at: [0, y, slotDepth / 2 + 1.00]))
            for x in [-halfWidth * 0.73, 0, halfWidth * 0.73] {
                hatch.addChild(DioramaCraft.oval([0.42, 0.42, 0.26], hardware,
                                                at: [x, y, slotDepth / 2 + 1.30]))
            }
        }
        let door = Entity()
        door.position = [side * halfWidth, bottom - 0.16, 0]
        hatch.addChild(door)
        for board in 0..<5 {
            let span = width / 5
            let x = -side * (Float(board) + 0.5) * span
            let material = board.isMultiple(of: 2) ? shutter : shutterLight
            door.addChild(DioramaCraft.box([span - 0.13, 0.76, slotDepth - 0.38], material, radius: 0.22, at: [x, 0, 0]))
        }
        for z in [-slotDepth * 0.41, slotDepth * 0.41] {
            door.addChild(DioramaCraft.box([width - 0.25, 0.37, 0.62], hardware, radius: 0.11,
                                           at: [-side * halfWidth, -0.30, z]))
            hatch.addChild(DioramaCraft.oval([1.14, 1.14, 1.31], hardware, at: door.position + [0, 0, z]))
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
                let brace = DioramaCraft.box([1.69, simd_length(span), 1.90], shutter, radius: 0.27,
                                              at: (start + toe) * 0.5)
                brace.orientation = .init(from: [0, 1, 0], to: simd_normalize(span))
                hatch.addChild(brace)
                let joist = DioramaCraft.box([2.94, 0.85, 3.9], DioramaCraft.stone, radius: 0.30, at: toe)
                hatch.addChild(joist)
            }
            hatch.addChild(DioramaCraft.oval([1.12, 0.99, 1.25], hardware, at: start))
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
