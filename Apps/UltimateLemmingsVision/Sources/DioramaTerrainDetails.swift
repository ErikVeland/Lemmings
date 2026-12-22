import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaTerrainDetails {
    private static let grass = DioramaCraft.finish(UIColor(red: 0.33, green: 0.40, blue: 0.13, alpha: 1), roughness: 0.97)
    private static let dryGrass = DioramaCraft.finish(UIColor(red: 0.66, green: 0.53, blue: 0.25, alpha: 1), roughness: 0.95)
    private static let riverStone: PhysicallyBasedMaterial = {
        var material = DioramaCraft.stone
        material.baseColor.tint = UIColor(red: 0.61, green: 0.68, blue: 0.80, alpha: 1)
        return material
    }()

    static func add(to entity: Entity, chunk: DioramaChunk, section: DioramaSection,
                    map: MobileDioramaTerrain, terrain: DioramaTerrain, visibleSolid: [UInt8],
                    authoredTendrils: [DioramaVegetation.Tendril] = []) {
        let originX = section.x, originY = section.y
        var moss = DioramaCraftMesh(), flax = DioramaCraftMesh(), roots = DioramaCraftMesh(), tips = DioramaCraftMesh()
        var carpet = DioramaCraftMesh(), embedded = DioramaCraftMesh()
        func solid(_ x: Int, _ y: Int) -> Bool {
            (0..<section.width).contains(x) && (0..<section.height).contains(y)
                && visibleSolid[y * section.width + x] != 0
        }
        func wasCut(_ x: Int, _ y: Int) -> Bool {
            guard (0..<section.width).contains(x), (0..<section.height).contains(y), !solid(x, y) else { return false }
            let index = (y + originY) * map.width + originX + x
            return map.initialSolid.indices.contains(index) && map.initialSolid[index] != 0
        }
        func ledge(_ x: Int, near y: Int, within reach: Int) -> Int? {
            (-reach...reach).filter { solid(x, y + $0) && !solid(x, y + $0 - 1) }
                .min { abs($0) < abs($1) }.map { y + $0 }
        }
        func supportsWalking(_ x: Int, _ y: Int) -> Bool {
            guard (1...8).allSatisfy({ !solid(x, y - $0) }) else { return false }
            return [-2, 2].contains { ledge(x + $0, near: y, within: 2) != nil }
        }
        for face in chunk.faces where face.surface == .front && (face.material == .earth || face.material == .strata) {
            let x = Int(face.a.x), y = Int(face.a.y)
            guard !terrain.isNearPassage(x: Float(x), y: Float(y), padding: 3) else { continue }
            let seed = mix(x + originX, y + originY)
            if seed % 93 == 0, solid(x - 2, y - 2), solid(x + 2, y + 2) {
                let px = Float(x) + 0.41, py = Float(y) + 0.36
                let size: Float = seed % 5 == 0 ? 1.85 : 1.12
                let front = terrain.frontDepth(x: px, y: py)
                addPebble(at: [px, -py, front - 0.29], seed: seed, scale: size, to: &embedded)
            }
        }
        for edge in chunk.edges {
            let x = edge.x, y = edge.y
            guard !terrain.isNearPassage(x: Float(x), y: Float(y), padding: 3),
                  !terrain.isNearPassage(x: Float(x), y: Float(y + 8), padding: 3) else { continue }
            let seed = mix(x + originX, y + originY)
            if edge.side == .top, edge.material == .turf, edge.depth > 2 {
                let walking = supportsWalking(x, y)
                let ends = [-1, 1].map { offset -> Float in
                    guard walking, let adjoining = ledge(x + offset, near: y, within: 1) else { return Float(y) }
                    return Float(y + adjoining) * 0.5
                }
                addMossLip(x: x, ends: ends, originX: originX, depth: edge.depth, walking: walking,
                           terrain: terrain, to: &carpet)
                let clumps = seed % 5 == 0 ? 4 : 1
                for clump in 0..<clumps {
                    let jitter = unit(seed &+ UInt64(clump * 13))
                    let px = Float(x) + 0.13 + jitter * 0.77
                    let z = clump < 2 ? 1.85 + jitter * 1.35 : -max(4.25, edge.depth * (0.33 + 0.30 * jitter))
                    guard clump < 2 || edge.depth > 5.5 else { continue }
                    let at = SIMD3(px, -Float(y) + 0.16, z)
                    for leaf in 0..<3 {
                        let bend = (unit(seed &+ UInt64(clump * 7 + leaf * 31 + 11)) - 0.48) * 1.55
                        let length = (clumps > 1 ? 0.72 : 0.24)
                            + unit(seed &+ UInt64(leaf * 23 + 13)) * (clumps > 1 ? 1.45 : 0.49)
                        let curl = SIMD3(bend, length, 0.28 - jitter * 0.53)
                        let points = [at, at + curl * 0.46, at + curl]
                        if (clump + leaf) % 4 == 0 {
                            flax.tube(points, radii: [0.12, 0.075, 0.005], sides: 4)
                        } else {
                            moss.tube(points, radii: [0.14, 0.085, 0.008], sides: 4)
                        }
                    }
                }
                if seed % 31 == 0, solid(x - 1, y), solid(x + 1, y) {
                    addPebble(at: [Float(x) + 0.38, -Float(y) + 0.29, 2.55],
                              seed: seed, scale: 1.18, to: &embedded)
                }
                if seed % 13 == 0 {
                    let length = 6.3 + 7.6 * unit(seed &+ 9)
                    addRoot(x: Float(x) + 0.31, y: Float(y) + 0.45, z: 2.05,
                            length: length, lean: (unit(seed &+ 7) - 0.5) * 2.3, seed: seed,
                            terrain: terrain, roots: &roots, tips: &tips)
                }
            } else if edge.side == .bottom, edge.depth > 5 {
                let growth: UInt64
                switch edge.material {
                case .earth, .strata, .turf: growth = 14
                case .stone, .marble, .plaster: growth = 24
                default: continue
                }
                guard seed % growth == 0 else { continue }
                let gap = (1...13).first { solid(x, y + $0) } ?? 14
                guard gap > 7 else { continue }
                let px = Float(x) + 0.42
                let py = Float(y) + 0.67
                let front = terrain.frontDepth(x: px, y: py)
                let z = min(front - 2.25, -4.8)
                let length = min(Float(gap - 2), 3.8 + 6.2 * unit(seed &+ 17))
                addCeilingGrowth(at: [px, -py, z], length: length, seed: seed, roots: &roots, leaves: &moss)
            } else if edge.side == .left || edge.side == .right {
                guard edge.material == .earth || edge.material == .strata || edge.material == .turf else { continue }
                guard !terrain.hasExcavatedRoof(x: x, above: y + 2) else { continue }
                let left = edge.side == .left
                let emptyX = left ? x - 1 : x + 1
                guard wasCut(emptyX, y), !wasCut(emptyX, y - 1) || seed % 9 == 0 else { continue }
                let lip = Float(left ? x : x + 1)
                let lean: Float = left ? -1.48 : 1.48
                addRoot(x: lip, y: Float(y) + 0.1, z: 0.85, length: 4.5 + 5.6 * unit(seed &+ 9),
                        lean: lean, seed: seed, terrain: terrain, roots: &roots, tips: &tips)
            }
        }
        for strand in authoredTendrils {
            let anchor = (originY + strand.anchor.y) * map.width + originX + strand.anchor.x
            // Tagged source roots are already rounded and textured on the mesh itself.
            if map.spatialTerrainDetails.indices.contains(anchor), map.spatialTerrainDetails[anchor] != 0 { continue }
            guard solid(strand.anchor.x, strand.anchor.y),
                  let start = strand.points.first,
                  !strand.points.dropFirst().contains(where: {
                      solid(Int($0.x), Int($0.y)) || terrain.isNearPassage(x: $0.x, y: $0.y, padding: 1)
                  }) else { continue }
            let attachment = terrain.frontDepth(x: start.x, y: start.y)
            let count = Float(strand.points.count - 1)
            let points = strand.points.enumerated().map { i, point -> SIMD3<Float> in
                let fraction = Float(i) / count
                return [point.x, -point.y, attachment - 0.22 + sin(fraction * .pi * 0.82) * 1.65]
            }
            let radii = strand.points.indices.map { index -> Float in
                let remaining = 1 - Float(index) / count
                return 0.07 + remaining * remaining * (strand.leaf ? 0.74 : 0.50)
            }
            if strand.leaf { moss.tube(points, radii: radii, sides: 6) }
            else { roots.tube(points, radii: radii, sides: 6) }
        }
        if let mesh = carpet.resource() { entity.addChild(DioramaCraft.form(mesh, DioramaCraft.turf)) }
        if let mesh = moss.resource() { entity.addChild(DioramaCraft.form(mesh, grass)) }
        if let mesh = flax.resource() { entity.addChild(DioramaCraft.form(mesh, dryGrass)) }
        if let mesh = roots.resource() { entity.addChild(DioramaCraft.form(mesh, DioramaCraft.root)) }
        if let mesh = tips.resource() { entity.addChild(DioramaCraft.form(mesh, DioramaCraft.rootTip)) }
        if let mesh = embedded.resource() { entity.addChild(DioramaCraft.form(mesh, riverStone)) }
    }

    private static func addMossLip(x: Int, ends: [Float], originX: Int, depth: Float, walking: Bool, terrain: DioramaTerrain,
                                  to mesh: inout DioramaCraftMesh) {
        func section(_ column: Int, row: Float) -> [SIMD3<Float>] {
            let worldX = Float(column + originX)
            let bulge = 0.5 + 0.25 * sin(worldX * 0.35 + 1.15 * sin(worldX * 0.108))
                + 0.17 * sin(worldX * 0.76 + 0.62 * sin(worldX * 0.21))
            let drape = 1.85 + 1.12 * bulge
            let tuck = terrain.frontDepth(x: Float(column), y: row + drape) - 0.22
            let width = 0.69 * bulge
            let back = -min(8.2, max(2.9, depth * 0.68))
            let lane: Float = walking ? 0.08 + bulge * 0.12 : 0.31 + bulge * 0.36
            let section: [(Float, Float)] = [
                (back, -0.17), (max(back + 0.44, -3.4), 0.26 + width * 0.52),
                (-2.05, lane), (-0.30, lane * 0.86),
                (1.37, 0.31 + width), (2.46 + width, -0.34), (2.68 + width, -drape * 0.53),
                (1.42 + width, -drape * 0.80), (tuck, -drape)
            ]
            return section.map { [Float(column), -row + $0.1, $0.0] }
        }
        let a = section(x, row: ends[0]), b = section(x + 1, row: ends[1])
        let base = UInt32(mesh.positions.count)
        for points in [a, b] {
            var distance: Float = 0
            for index in points.indices {
                if index > 0 { distance += simd_distance(points[index], points[index - 1]) }
                let slope = points[min(index + 1, points.count - 1)] - points[max(0, index - 1)]
                let normal = simd_normalize(SIMD3<Float>(0, slope.z, -slope.y))
                mesh.vertex(points[index], normal: normal,
                            uv: [(points[index].x + Float(originX)) / 16, distance / 16])
            }
        }
        for index in 0..<(a.count - 1) {
            let start = base + UInt32(index), end = start + UInt32(a.count)
            mesh.indices += [start, start + 1, end, start + 1, end + 1, end]
        }
    }

    private static func addCeilingGrowth(at anchor: SIMD3<Float>, length: Float, seed: UInt64,
                                         roots: inout DioramaCraftMesh, leaves: inout DioramaCraftMesh) {
        for stem in 0..<3 {
            let number = UInt64(stem)
            let reach = length * (1 - Float(stem) * 0.22)
            let drift = (unit(seed &+ 19 &+ number * 7) - 0.5) * 3.1
            let start = anchor + [(Float(stem) - 1) * 0.50, 0.16 * Float(stem), -0.54 * Float(stem)]
            let points = (0...6).map { step -> SIMD3<Float> in
                let t = Float(step) / 6
                return start + [drift * t * t, -reach * t, -0.44 * sin(t * .pi) - 0.48 * t]
            }
            roots.tube(points, radii: (0...6).map { 0.19 * (1 - Float($0) / 7) }, sides: 5)
            for step in [2, 4, 5] where (seed &+ number &+ UInt64(step)) % 3 != 0 {
                let leaf = points[step]
                let side: Float = step.isMultiple(of: 2) ? -1 : 1
                let curl: SIMD3<Float> = [side * 0.92, -0.74, -0.32]
                leaves.tube([leaf, leaf + curl * 0.52, leaf + curl], radii: [0.10, 0.21, 0.02], sides: 5)
            }
        }
    }

    private static func addRoot(x: Float, y: Float, z: Float, length: Float, lean: Float, seed: UInt64,
                                terrain: DioramaTerrain, roots: inout DioramaCraftMesh,
                                tips: inout DioramaCraftMesh) {
        let steps = 7
        let trunk = (0...steps).map { index -> SIMD3<Float> in
            let t = Float(index) / Float(steps)
            let px = x + lean * t + 0.52 * sin(3.7 * t)
            let py = y + length * t
            let drape = z + 0.38 * sin(.pi * t) + 0.47 * t
            let front = terrain.frontDepth(x: px, y: py) + 0.51
            return [px, -py, max(front, drape)]
        }
        let width = 0.27 + 0.16 * unit(seed &+ 43)
        let radii = (0...steps).map { width * pow(1 - Float($0) / Float(steps), 0.91) + 0.018 }
        roots.tube(trunk, radii: radii, sides: 7)
        for index in 0..<3 {
            let joint = trunk[index + 2]
            let side: Float = index.isMultiple(of: 2) ? -1 : 1
            let branch = (0...4).map { step -> SIMD3<Float> in
                let t = Float(step) / 4
                let px = joint.x + side * (0.78 + Float(index) * 0.45) * t
                let py = -joint.y + length * (0.34 - Float(index) * 0.042) * t
                return [px, -py, max(joint.z + 0.37 * t, terrain.frontDepth(x: px, y: py) + 0.45)]
            }
            tips.tube(branch, radii: [width * 0.60, width * 0.47, width * 0.31, width * 0.15, 0.012], sides: 6)
        }
    }

    private static func addPebble(at centre: SIMD3<Float>, seed: UInt64, scale: Float = 1,
                                  to mesh: inout DioramaCraftMesh) {
        let width = (0.86 + unit(seed &+ 7) * 1.44) * scale
        let height = (0.66 + unit(seed &+ 19) * 0.99) * scale
        let crown = centre + [0.22 - unit(seed &+ 31) * 0.44, 0.15 * scale, 0.44 + width * 0.52]
        let skirt = (0..<8).map { index -> SIMD3<Float> in
            let angle = Float(index) * .pi / 4
            let radius = 0.72 + unit(seed &+ UInt64(index * 19 + 41)) * 0.30
            return centre + [width * radius * cos(angle), height * radius * sin(angle), -0.55]
        }
        let shoulder = skirt.enumerated().map { index, point in
            let bulge = 0.10 + 0.21 * unit(seed &+ UInt64(index * 11 + 14))
            return point + (crown - point) * 0.43 + [0, 0, bulge * scale]
        }
        let interior = centre - [0, 0, 0.5]
        for i in skirt.indices {
            let next = (i + 1) % skirt.count
            mesh.facet(skirt[i], skirt[next], shoulder[i], centre: interior)
            mesh.facet(shoulder[i], skirt[next], shoulder[next], centre: interior)
            mesh.facet(shoulder[i], shoulder[next], crown, centre: interior)
        }
    }

    private static func mix(_ x: Int, _ y: Int) -> UInt64 {
        var value = UInt64(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663)
        value ^= value >> 17
        return value &* 0x9E3779B185EBCA87
    }

    private static func unit(_ value: UInt64) -> Float {
        Float(((value &* 0xBF58476D1CE4E5B9) >> 37) & 1023) / 1023
    }
}

/// Pure display-only material replacement for the Classic tribe's authored tile IDs.
/// Macintosh Grounds4 is the visually corresponding Pillar set, not a native L2 port.
enum DioramaMacTribesFacade {
    enum Kind: Hashable, CaseIterable {
        case rock, masonry, ashlar, shaft, capital, wood, steel

        var frames: [Int] {
            switch self {
            case .rock: [31, 32, 33, 34, 21, 22]
            case .masonry: [38, 39, 31, 32]
            case .ashlar: [51, 52, 53]
            case .shaft: [1, 28, 37, 40]
            case .capital: [2, 3, 6, 7, 26, 35, 28]
            case .wood: [42, 43, 44, 45, 46, 47]
            case .steel: [27, 48, 49, 50]
            }
        }

        var repeatFrame: Int {
            switch self {
            case .rock: 31
            case .masonry: 38
            case .ashlar: 51
            case .shaft: 1
            case .capital: 26
            case .wood: 44
            case .steel: 27
            }
        }
    }

    static func kind(tile: UInt16) -> Kind? {
        switch tile {
        case 1...15: .masonry
        case 49...60: .ashlar
        case 24...27, 61...62, 64...65, 90, 94, 103...106, 109...114, 136...137, 159: .shaft
        case 21...23, 28...48, 91...93, 95...96, 107...108, 115...123,
             128...135, 142...147, 171...176: .capital
        case 16...20, 63, 66...89, 97...102, 124...127, 138...141: .rock
        case 148...158, 160...170, 177...206, 209...217: .wood
        default: nil
        }
    }

    private struct Pixels {
        let width: Int
        let height: Int
        let rgba: [UInt8]
        init(_ frame: ClassicMacArtwork.Frame) {
            width = frame.width; height = frame.height; rgba = [UInt8](frame.rgba)
        }
    }

    private struct Cut {
        let image: Pixels
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    private struct Component {
        let image: Pixels
        let originX: Int
        let originY: Int
        let cropX: Int
        let repeatsY: Bool

        func offset(x: Int, y: Int) -> Int? {
            let sx = x - originX + cropX
            let localY = y - originY
            guard sx >= 0, sx < image.width, localY >= 0 else { return nil }
            let sy = repeatsY ? localY % image.height : localY
            guard sy < image.height else { return nil }
            let i = (sy * image.width + sx) * 4
            return image.rgba[i + 3] != 0 ? i : nil
        }
    }

    private static func opaque(_ image: Pixels, x: Int, y: Int, w: Int, h: Int) -> Bool {
        for row in y..<(y + h) {
            for column in x..<(x + w) {
                if image.rgba[(row * image.width + column) * 4 + 3] != 255 { return false }
            }
        }
        return true
    }

    private static func compactPatch(_ kind: Kind, artwork: ClassicMacArtwork) -> Cut? {
        let candidates = [kind.repeatFrame] + kind.frames.filter { $0 != kind.repeatFrame }
        for n in candidates {
            guard let frame = artwork.frame(1503, n), frame.width >= 8, frame.height >= 8 else { continue }
            let p = Pixels(frame)
            for (w, h) in [(min(40, p.width), min(24, p.height)), (24, 12), (16, 12), (8, 8)]
                where w <= p.width && h <= p.height {
                for y in stride(from: 0, through: p.height - h, by: 2) {
                    for x in stride(from: 0, through: p.width - w, by: 2)
                        where opaque(p, x: x, y: y, w: w, h: h) {
                        return Cut(image: p, x: x, y: y, width: w, height: h)
                    }
                }
            }
        }
        return nil
    }

    static func materialPatch(_ kind: Kind, artwork: ClassicMacArtwork) -> (width: Int, height: Int, rgba: [UInt8])? {
        guard !artwork.monochrome, let cut = compactPatch(kind, artwork: artwork) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(cut.width * cut.height * 4)
        for y in 0..<cut.height {
            let start = ((y + cut.y) * cut.image.width + cut.x) * 4
            bytes.append(contentsOf: cut.image.rgba[start..<(start + cut.width * 4)])
        }
        return (cut.width, cut.height, bytes)
    }

    static func make(map: MobileDioramaTerrain, tiles: [UInt16], artwork: ClassicMacArtwork,
                     section: DioramaSection) -> [UInt8]? {
        guard !artwork.monochrome, map.width > 0, map.height > 0,
              map.width.isMultiple(of: 16), map.height.isMultiple(of: 8),
              tiles.count == (map.width / 16) * (map.height / 8),
              map.artwork.count == map.width * map.height * 4,
              section.width > 0, section.height > 0, section.x >= 0, section.y >= 0,
              section.x + section.width <= map.width, section.y + section.height <= map.height else { return nil }

        let fullWidth = map.width * 2
        let useFallback = map.highResolutionArtwork.count == map.width * map.height * 16
        let width = section.width * 2, height = section.height * 2
        let tileColumns = map.width / 16
        var output = [UInt8](repeating: 0, count: width * height * 4)
        var sources: [Kind: [Pixels]] = [:]
        var repeats: [Kind: Cut] = [:]
        for kind in Kind.allCases {
            sources[kind] = kind.frames.compactMap { artwork.frame(1503, $0) }.map(Pixels.init)
            repeats[kind] = compactPatch(kind, artwork: artwork)
        }
        guard !repeats.isEmpty else { return nil }

        // Match coarse colour and light/dark structure only inside the correct
        // material bank. The selected 2× crop is then copied pixel-for-pixel.
        func match(kind: Kind, tx: Int, ty: Int) -> Cut? {
            var samples: [(x: Int, y: Int, index: Int)] = []
            for sy in stride(from: 0, to: 8, by: 2) {
                for sx in stride(from: 0, to: 16, by: 3) {
                    let i = ((ty * 8 + sy) * map.width + tx * 16 + sx) * 4
                    if map.artwork[i + 3] > 127 { samples.append((sx * 2, sy * 2, i)) }
                }
            }
            if samples.isEmpty { return repeats[kind] }
            var winner: Cut?
            var best = Int.max
            for p in sources[kind] ?? [] where p.width >= 32 && p.height >= 16 {
                for y in stride(from: 0, through: p.height - 16, by: 4) {
                    for x in stride(from: 0, through: p.width - 32, by: 4) {
                        var error = 0
                        for a in samples {
                            let j = ((y + a.y) * p.width + x + a.x) * 4
                            if p.rgba[j + 3] < 128 { error += 115_000 }
                            else {
                                for c in 0..<3 {
                                    let d = Int(p.rgba[j + c]) - Int(map.artwork[a.index + c])
                                    error += d * d
                                }
                            }
                            if error >= best { break }
                        }
                        if error < best {
                            best = error
                            winner = Cut(image: p, x: x, y: y, width: 32, height: 16)
                        }
                    }
                }
            }
            return winner ?? repeats[kind]
        }

        // These are whole native L2 component signatures. Register once at
        // authored 2× density, so adjacent tiles never choose independent
        // phases, palette bands or photographic crops.
        let rows = map.height / 8
        let ornaments: [(pattern: [[UInt16]], frame: Int, x: Int, y: Int)] = [
            ([[171,172,173], [174,175,176]], 30, 15, 2),
            ([[142,143,144], [145,146,147]], 29, 15, 2),
            ([[63,64,65,66], [67,68,69,70]], 35, 10, 6),
            ([[91,92,93,0], [24,94,95,96]], 3, 30, -11)
        ]
        let componentFrames = Dictionary(uniqueKeysWithValues: [1,3,29,30,35,37,40].compactMap {
            n in artwork.frame(1503, n).map { (n, Pixels($0)) }
        })
        var components: [Int: Component] = [:]
        func matches(_ mask: [[UInt16]], x: Int, y: Int) -> Bool {
            for (dy, row) in mask.enumerated() {
                for (dx, id) in row.enumerated() {
                    guard tiles[(y + dy) * tileColumns + x + dx] == id else { return false }
                }
            }
            return true
        }
        func register(_ part: Component, x: Int, y: Int, columns: Int, rows: Int) {
            for dy in 0..<rows {
                for dx in 0..<columns { components[(y + dy) * tileColumns + x + dx] = part }
            }
        }
        for y in 0..<rows {
            for x in 0..<tileColumns {
                let grid = y * tileColumns + x
                if tiles[grid] == 159, let frame = componentFrames[37] ?? componentFrames[40] {
                    components[grid] = Component(image: frame, originX: x * 32,
                        originY: 0, cropX: 1, repeatsY: true)
                }
                if x + 4 <= tileColumns, let frame = componentFrames[1],
                   matches([[24,25,61,62]], x: x, y: y) || matches([[24,25,26,27]], x: x, y: y) {
                    let part = Component(image: frame, originX: x * 32 + 30,
                        originY: 0, cropX: 0, repeatsY: true)
                    register(part, x: x, y: y, columns: 4, rows: 1)
                }
                for ornament in ornaments {
                    let w = ornament.pattern[0].count, h = ornament.pattern.count
                    guard x + w <= tileColumns, y + h <= rows,
                          let frame = componentFrames[ornament.frame],
                          matches(ornament.pattern, x: x, y: y) else { continue }
                    let part = Component(image: frame, originX: x * 32 + ornament.x,
                        originY: y * 16 + ornament.y, cropX: 0, repeatsY: false)
                    register(part, x: x, y: y, columns: w, rows: h)
                }
            }
        }

        var bestCuts: [Int: Cut] = [:]
        let firstX = section.x / 16, lastX = (section.x + section.width - 1) / 16
        let firstY = section.y / 8, lastY = (section.y + section.height - 1) / 8
        for ty in firstY...lastY {
            for tx in firstX...lastX {
                let grid = ty * tileColumns + tx
                guard let material = kind(tile: tiles[grid]) else { continue }
                bestCuts[grid] = match(kind: material, tx: tx, ty: ty)
            }
        }
        guard !bestCuts.isEmpty else { return nil }
        for y in 0..<height {
            let wy = 2 * section.y + y
            for x in 0..<width {
                let wx = 2 * section.x + x
                let i = (wy / 2 * map.width + wx / 2) * 4
                let alpha = map.artwork[i + 3]
                guard alpha > 0 else { continue }
                let j = (y * width + x) * 4
                let grid = wy / 16 * tileColumns + wx / 32
                if map.steel.indices.contains(i / 4), map.steel[i / 4] != 0, let fill = repeats[.steel] {
                    let f = ((fill.y + wy % fill.height) * fill.image.width + fill.x + wx % fill.width) * 4
                    for c in 0..<3 { output[j + c] = fill.image.rgba[f + c] }
                } else if let part = components[grid] {
                    if let pixel = part.offset(x: wx, y: wy) {
                        for c in 0..<3 { output[j + c] = part.image.rgba[pixel + c] }
                    } else if let fill = repeats[.rock] {
                        let f = ((fill.y + wy % fill.height) * fill.image.width + fill.x + wx % fill.width) * 4
                        for c in 0..<3 { output[j + c] = fill.image.rgba[f + c] }
                    } else {
                        for c in 0..<3 { output[j + c] = map.artwork[i + c] }
                    }
                } else if let selected = bestCuts[grid], let kind = kind(tile: tiles[grid]) {
                    let sx = wx % 32, sy = wy % 16
                    let p = ((selected.y + sy % selected.height) * selected.image.width
                        + selected.x + sx % selected.width) * 4
                    if selected.image.rgba[p + 3] != 0 {
                        for c in 0..<3 { output[j + c] = selected.image.rgba[p + c] }
                    } else if let fill = repeats[kind] {
                        let f = ((fill.y + wy % fill.height) * fill.image.width + fill.x + wx % fill.width) * 4
                        for c in 0..<3 { output[j + c] = fill.image.rgba[f + c] }
                    } else {
                        for c in 0..<3 { output[j + c] = map.artwork[i + c] }
                    }
                } else if useFallback {
                    let f = (wy * fullWidth + wx) * 4
                    for c in 0..<3 { output[j + c] = map.highResolutionArtwork[f + c] }
                } else {
                    for c in 0..<3 { output[j + c] = map.artwork[i + c] }
                }
                output[j + 3] = alpha
            }
        }
        return output
    }
}
