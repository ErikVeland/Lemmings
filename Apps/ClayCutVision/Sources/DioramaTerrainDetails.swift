import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
enum DioramaTerrainDetails {
    private static let mossBody = DioramaCraft.finish(
        UIColor(red: 0.28, green: 0.32, blue: 0.12, alpha: 1), roughness: 0.98)
    private static let mossTips = DioramaCraft.finish(
        UIColor(red: 0.45, green: 0.46, blue: 0.20, alpha: 1), roughness: 0.97)
    private static let grass = DioramaCraft.finish(
        UIColor(red: 0.48, green: 0.43, blue: 0.20, alpha: 1), roughness: 0.95)
    private static let aggregate = DioramaCraft.finish(
        UIColor(red: 0.55, green: 0.48, blue: 0.40, alpha: 1), roughness: 0.95)

    static func add(to entity: Entity, chunk: DioramaChunk, section: DioramaSection,
                    map: MobileDioramaTerrain, visibleSolid: [UInt8]) {
        var turf = DioramaCraftMesh(), paleTurf = DioramaCraftMesh(), sprouts = DioramaCraftMesh()
        var roots = DioramaCraftMesh(), stone = DioramaCraftMesh()
        func solid(_ x: Int, _ y: Int) -> Bool {
            (0..<section.width).contains(x) && (0..<section.height).contains(y)
                && visibleSolid[y * section.width + x] != 0
        }
        func wasCut(_ x: Int, _ y: Int) -> Bool {
            guard (0..<section.width).contains(x), (0..<section.height).contains(y), !solid(x, y) else {
                return false
            }
            let index = (y + section.y) * map.width + section.x + x
            return map.initialSolid.indices.contains(index) && map.initialSolid[index] != 0
        }

        let frontFaces = chunk.faces.filter { $0.isFrontOf(x: Int($0.a.x), y: Int($0.a.y)) }
        var depths: [Int: Float] = [:]
        depths.reserveCapacity(chunk.frontCellCount)
        for face in frontFaces {
            let y = Int(face.a.y)
            let leftDepth = (face.a.z + face.d.z) / 2
            let rightDepth = (face.b.z + face.c.z) / 2
            for x in Int(face.a.x)..<Int(face.b.x) {
                let u = (Float(x) + 0.5 - face.a.x) / (face.b.x - face.a.x)
                depths[y * section.width + x] = leftDepth + (rightDepth - leftDepth) * u
            }
        }
        func depth(at point: SIMD2<Float>) -> Float? {
            let x = Int(floor(point.x)), y = Int(floor(point.y))
            return solid(x, y) ? depths[y * section.width + x] : nil
        }

        for face in frontFaces {
            let y = Int(face.a.y)
            for x in Int(face.a.x)..<Int(face.b.x) {
                let seed = mix(x + section.x, y + section.y)
                let centre = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                let clay = face.material == .earth || face.material == .strata
                if clay, seed % 281 == 0, let z = depth(at: centre) {
                    let scale = 2.1 + 3.6 * unit(seed &+ 19)
                    let reach = Int(ceil(scale))
                    if solid(x - reach, y - 2), solid(x + reach, y - 2),
                       solid(x - reach, y + 2), solid(x + reach, y + 2) {
                        addPebble(at: [centre.x, -centre.y, z], scale: scale, seed: seed, to: &stone)
                    }
                }

                if clay, seed % 17 == 0 {
                    for cutSide in [-1, 1] where wasCut(x + cutSide, y) {
                        guard !wasCut(x + cutSide, y - 1) || seed % 119 == 0 else { continue }
                        addCutRoot(x: x, y: y, side: cutSide, seed: seed, to: &roots)
                    }
                }

                guard face.material == .turf, !solid(x, y - 1), !wasCut(x, y - 1) else { continue }
                let leftOpen = !solid(x - 1, y), rightOpen = !solid(x + 1, y)
                let nearCut = wasCut(x - 1, y) || wasCut(x + 1, y)
                let edgeWidth: Float = leftOpen || rightOpen ? 0.32 : 0.49
                let shift = (unit(seed &+ 7) - 0.5) * 0.22
                let bed = SIMD3(centre.x + shift, -Float(y) - 0.10, -0.19 - unit(seed &+ 3) * 1.45)
                let pocket = mix((x + section.x) / 4, y + section.y)
                if seed % 5 != 0, unit(pocket) > 0.28 {
                    addMoss(at: bed, width: edgeWidth, seed: seed, to: &turf)
                    if seed % 4 == 0 {
                        let setback = SIMD3(0.08, -0.06, -0.43 - unit(seed &+ 17) * 2.1)
                        addMoss(at: bed + setback, width: edgeWidth * 0.72, seed: seed &+ 47, to: &paleTurf)
                    }
                }
                if seed % 29 == 0, !leftOpen, !rightOpen {
                    addGrass(at: bed + [0, 0.02, -7 - unit(seed &+ 29) * 4], seed: seed, to: &sprouts)
                }
                if seed % 43 == 0 || (nearCut && seed % 3 == 0) {
                    let anchor = SIMD2(centre.x, Float(y) + 0.43)
                    addRoots(at: anchor, seed: seed, surface: depth(at:), to: &roots)
                }
            }
        }
        for (detail, material) in [(turf, mossBody), (paleTurf, mossTips), (sprouts, grass),
                                   (roots, DioramaCraft.root), (stone, aggregate)] {
            if let mesh = detail.resource() { entity.addChild(DioramaCraft.form(mesh, material)) }
        }
    }

    private static func addMoss(at centre: SIMD3<Float>, width: Float, seed: UInt64,
                                to mesh: inout DioramaCraftMesh) {
        for stem in 0..<(4 + Int(seed % 4)) {
            let drift = seed &+ UInt64(stem * 73)
            let length = 0.16 + unit(drift &+ 7) * 0.34
            let x = (unit(drift &+ 13) * 2 - 1) * width * 0.68
            let z = (unit(drift &+ 11) - 0.5) * 1.15
            let bend = (unit(drift &+ 33) - 0.5) * width * 0.47
            let tip = SIMD3(bend, length, (unit(drift &+ 37) - 0.5) * 0.49)
            let base = centre + SIMD3(x, 0, z)
            let knee = base + SIMD3(tip.x * 0.37, tip.y * 0.68, tip.z * 0.28)
            let thickness = 0.026 + unit(drift &+ 15) * 0.025
            mesh.tube([base, knee, base + tip], radii: [thickness, thickness * 0.65, 0.006], sides: 4)
        }
    }

    private static func addGrass(at base: SIMD3<Float>, seed: UInt64, to mesh: inout DioramaCraftMesh) {
        for leaf in 0..<6 {
            let phase = Float(leaf) * 2.399
            let size = 1.65 + 2.8 * unit(seed &+ UInt64(leaf * 7 + 13))
            let sweep = 0.48 + 1.65 * unit(seed &+ UInt64(leaf * 17 + 11))
            let out = SIMD3(cos(phase) * sweep, size, sin(phase) * sweep)
            let plant = base + SIMD3(cos(phase) * 0.35, 0, sin(phase) * 0.29)
            let bend = plant + SIMD3(out.x * 0.29, out.y * 0.67, out.z * 0.31)
            mesh.tube([plant, bend, plant + out], radii: [0.115, 0.070, 0.006], sides: 4)
        }
    }

    private static func addRoots(at anchor: SIMD2<Float>, seed: UInt64, surface: (SIMD2<Float>) -> Float?,
                                 to mesh: inout DioramaCraftMesh) {
        let length = 4.8 + 6.5 * unit(seed &+ 9)
        let lean = (unit(seed &+ 6) - 0.5) * 4.5
        var points: [SIMD3<Float>] = []
        var radii: [Float] = []
        for index in 0...5 {
            let progress = Float(index) / 5
            let bend = sin(progress * .pi * 1.7) * 0.64
            let place = anchor + SIMD2(lean * progress + bend, length * progress)
            guard let depth = surface(place) else { break }
            points.append([place.x, -place.y, depth + 0.31])
            radii.append(0.028 + 0.31 * pow(1 - progress, 1.5))
        }
        guard points.count > 1 else { return }
        mesh.tube(points, radii: radii, sides: 5)
        for branch in 1..<min(points.count, 4) {
            let joint = points[branch]
            let side: Float = branch.isMultiple(of: 2) ? -1 : 1
            let end = SIMD2(joint.x + side * (1.3 + unit(seed &+ UInt64(branch * 7))), -joint.y + 2.25)
            if let depth = surface(end) {
                let tip = SIMD3(end.x, -end.y, depth + 0.25)
                mesh.tube([joint, (joint + tip) / 2 + [0, -0.22, 0.07], tip],
                          radii: [radii[branch] * 0.68, 0.055, 0.009], sides: 5)
            }
        }
    }

    private static func addCutRoot(x: Int, y: Int, side: Int, seed: UInt64, to mesh: inout DioramaCraftMesh) {
        let edge = Float(x + (side > 0 ? 1 : 0))
        let direction = Float(side)
        let z = -2.7 - 4.1 * unit(seed &+ 3)
        let rise = -Float(y) - 0.50
        let anchor = SIMD3(edge - direction * 0.30, rise, z)
        let elbow = SIMD3(edge + direction * 0.25, rise - 0.91, z + 0.32)
        let end = SIMD3(edge + direction * 0.40, rise - 2.9, z - 0.47)
        mesh.tube([anchor, elbow, end], radii: [0.18, 0.11, 0.012], sides: 5)
        mesh.tube([elbow, elbow + [direction * 0.22, -0.72, 0.59]], radii: [0.088, 0.012], sides: 5)
    }

    private static func addPebble(at centre: SIMD3<Float>, scale: Float, seed: UInt64,
                                  to mesh: inout DioramaCraftMesh) {
        let width = scale * (0.66 + unit(seed &+ 17) * 0.34)
        let height = scale * (0.30 + unit(seed &+ 23) * 0.15)
        let crown = centre + [width * (0.38 - unit(seed &+ 31) * 0.75), height * 0.29, 0.42 + width * 0.37]
        let points = (0..<9).map { index -> SIMD3<Float> in
            let angle = Float(index) * 2 * .pi / 9
            let radius = 0.67 + unit(seed &+ UInt64(index * 19 + 41)) * 0.38
            return centre + [width * radius * cos(angle), height * radius * sin(angle), -0.35]
        }
        for index in points.indices {
            let next = (index + 1) % points.count
            let shoulder = (points[index] + points[next]) * 0.5 + [0, 0.12, 0.27 + width * 0.12]
            let inside = centre - [0, 0, 0.7]
            mesh.facet(points[index], shoulder, crown, centre: inside)
            mesh.facet(shoulder, points[next], crown, centre: inside)
            mesh.facet(points[index], points[next], shoulder, centre: inside)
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
