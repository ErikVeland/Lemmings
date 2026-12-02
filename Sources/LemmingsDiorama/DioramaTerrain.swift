import Foundation

public enum DioramaMaterial: UInt8, CaseIterable, Sendable {
    case earth, strata, turf, stone, steel, construction, charcoal, ember, marble, plaster, crystal, artwork
}

public struct DioramaFace: Equatable, Sendable {
    public let a: SIMD3<Float>
    public let b: SIMD3<Float>
    public let c: SIMD3<Float>
    public let d: SIMD3<Float>
    public let material: DioramaMaterial
    public let vertexNormals: [SIMD3<Float>]?

    public func isFrontOf(x: Int, y: Int) -> Bool {
        a.z >= 0 && b.z >= 0 && c.z >= 0 && d.z >= 0
            && a.y == b.y && c.y == d.y
            && Float(x) >= a.x && Float(x) < b.x && Float(y) >= a.y && Float(y) < d.y
    }
}

public struct DioramaChunk: Equatable, Sendable {
    public let faces: [DioramaFace]
    public let frontCellCount: Int
}

public struct DioramaChunkID: Hashable, Sendable {
    public let x: Int
    public let y: Int
}

public struct DioramaTerrain {
    public static let chunkSize = 32
    private static let profileReach = 6
    private var width = 0
    private var height = 0
    private var solid: [UInt8] = []
    private var material: [DioramaMaterial] = []

    public init() {}

    /// Returns the replacement geometry for each affected chunk, including empty chunks.
    public mutating func update(width: Int, height: Int, solid: [UInt8],
                                material: [DioramaMaterial] = []) -> [DioramaChunkID: DioramaChunk] {
        guard width > 0, height > 0, height <= Int.max / width,
              solid.count == width * height, material.isEmpty || material.count == solid.count else { return [:] }
        let resized = self.width != width || self.height != height
        guard resized || self.solid != solid || self.material != material else { return [:] }
        var dirty: Set<DioramaChunkID> = []
        if resized {
            func addChunks(width: Int, height: Int) {
                for y in stride(from: 0, to: height, by: Self.chunkSize) {
                    for x in stride(from: 0, to: width, by: Self.chunkSize) {
                        dirty.insert(.init(x: x / Self.chunkSize, y: y / Self.chunkSize))
                    }
                }
            }
            addChunks(width: self.width, height: self.height)
            addChunks(width: width, height: height)
        } else {
            for i in solid.indices where self.solid[i] != solid[i] || (solid[i] != 0 && self.material[safe: i] != material[safe: i]) {
                let x = i % width, y = i / width
                // A normal samples the relief next to its vertex.
                let reach = Self.profileReach
                for ay in [max(0, y - reach), min(height - 1, y + reach)] {
                    for ax in [max(0, x - reach), min(width - 1, x + reach)] {
                        dirty.insert(.init(x: ax / Self.chunkSize, y: ay / Self.chunkSize))
                    }
                }
            }
        }
        self.width = width
        self.height = height
        self.solid = solid
        self.material = material
        return Dictionary(uniqueKeysWithValues: dirty.map { ($0, mesh(for: $0)) })
    }

    private func occupied(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && x < width && y >= 0 && y < height && solid[y * width + x] != 0
    }

    private func depth(_ x: Int, _ y: Int) -> Float {
        var clearance: Float = 0
        for distance in 1...3 {
            if occupied(x - distance, y), occupied(x + distance, y),
               occupied(x, y - distance), occupied(x, y + distance) {
                clearance += 1
            } else { break }
        }
        let shape = Self.noise(x, y, span: 51, seed: 4) * 13 + Self.noise(x, y, span: 16, seed: 21) * 4
        return -(12 + clearance * 5.5 + shape)
    }

    private func relief(_ x: Int, _ y: Int) -> Float {
        guard occupied(x, y), occupied(x - 1, y), occupied(x - 1, y - 1),
              occupied(x, y - 1) else { return 0 }
        var clearance: Float = 1
        for step in 1...4 {
            let left = x - step - 1, right = x + step
            let top = y - step - 1, bottom = y + step
            guard occupied(left, top), occupied(right, top), occupied(left, bottom), occupied(right, bottom),
                  occupied(x, top), occupied(x - 1, bottom), occupied(left, y), occupied(right, y - 1) else { break }
            clearance += 1
        }
        let roundness = clearance / 5
        let ramp = roundness * (2 - roundness)
        let broad = Self.noise(x, y, span: 37, seed: 13) * 4.3
        let clayFolds = Self.noise(x, y * 2, span: 17, seed: 121) * 2.5
        let pits = Self.noise(x, y, span: 6, seed: 92) * 0.9
        return (0.8 + broad + clayFolds + pits) * ramp
    }

    private static func noise(_ x: Int, _ y: Int, span: Int, seed: UInt64) -> Float {
        let lx = x / span, ly = y / span
        let u = Float(x % span) / Float(span), v = Float(y % span) / Float(span)
        let a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v)
        func sample(_ x: Int, _ y: Int) -> Float {
            var bits = UInt64(x) &* 0xD6E8FEB86659FD93 ^ UInt64(y) &* 0xA0761D6478BD642F ^ seed
            bits ^= bits >> 32
            bits = bits &* 0x9E3779B185EBCA87
            bits ^= bits >> 29
            return Float(bits & 0xFFFF) / 65_535
        }
        let p = sample(lx, ly), q = sample(lx, ly + 1)
        let upper = p + (sample(lx + 1, ly) - p) * a
        let lower = q + (sample(lx + 1, ly + 1) - q) * a
        return upper + (lower - upper) * b
    }

    private func kind(_ x: Int, _ y: Int) -> DioramaMaterial {
        let supplied = material[safe: y * width + x]
        if let supplied, supplied != .earth { return supplied }
        if supplied == nil, !occupied(x, y - 1), occupied(x, y + 1),
           occupied(x - 1, y) || occupied(x + 1, y) {
            return .turf
        }
        let height = Float(y) + 8 * sin(Float(x) * 0.022)
            + 2.4 * sin(Float(x) * 0.074) + 4 * Self.noise(x, y, span: 35, seed: 51) - 2
        let band = height - 51 * floor(height / 51)
        let thickness = 6 + 4 * Self.noise(x, y, span: 32, seed: 114)
        return band >= 24 && band <= 24 + thickness ? .strata : .earth
    }

    private struct Profile {
        let front: SIMD3<Float>
        let frontNormal: SIMD3<Float>
        let inset: SIMD2<Float>
        let shoulder: SIMD3<Float>
        let flank: SIMD3<Float>
        let rear: SIMD3<Float>
    }

    private func profile(_ x: Int, _ y: Int, front: Float, normal: SIMD3<Float>) -> Profile {
        var average = SIMD2<Float>.zero
        var back: Float = 0
        var neighbours: Float = 0
        for dy in -1...0 {
            for dx in -1...0 where occupied(x + dx, y + dy) {
                average += [Float(dx) + 0.5, Float(dy) + 0.5]
                back += depth(x + dx, y + dy)
                neighbours += 1
            }
        }
        let inward = average / max(neighbours, 1)
        let deep = neighbours > 0 ? back / neighbours : -12
        let bend = Self.noise(x, y, span: 10, seed: 68)
        func at(_ fraction: Float, width: Float) -> SIMD3<Float> {
            [Float(x) + width * inward.x, Float(y) + width * inward.y, deep * fraction]
        }
        return .init(front: [Float(x), Float(y), front], frontNormal: normal, inset: inward,
                     shoulder: at(0.14 + bend * 0.08, width: 0.10 + bend * 0.12),
                     flank: at(0.73 + bend * 0.07, width: 0.27 + bend * 0.17),
                     rear: at(1, width: 0.73 + bend * 0.17))
    }

    private static func unitNormal(_ direction: SIMD3<Float>) -> SIMD3<Float> {
        let length = (direction.x * direction.x + direction.y * direction.y + direction.z * direction.z).squareRoot()
        return length > 0 ? direction / length : [0, 0, 1]
    }

    private func mesh(for chunk: DioramaChunkID) -> DioramaChunk {
        let startX = chunk.x * Self.chunkSize
        let startY = chunk.y * Self.chunkSize
        let endX = min(startX + Self.chunkSize, width)
        let endY = min(startY + Self.chunkSize, height)
        guard startX < endX, startY < endY else { return .init(faces: [], frontCellCount: 0) }
        let containsSolid = (startY..<endY).contains { y in
            (startX..<endX).contains { occupied($0, y) }
        }
        guard containsSolid else { return .init(faces: [], frontCellCount: 0) }
        var faces: [DioramaFace] = []
        var count = 0
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                  _ material: DioramaMaterial, normals: [SIMD3<Float>]? = nil) {
            faces.append(.init(a: a, b: b, c: c, d: d, material: material, vertexNormals: normals))
        }
        func wall(_ a: Profile, _ b: Profile, _ material: DioramaMaterial) {
            let edge = b.front - a.front
            let outward = SIMD3(-edge.y, edge.x, 0)
            func normal(_ profile: Profile, depth: Float) -> SIMD3<Float> {
                let turn = SIMD3(-profile.inset.x, -profile.inset.y, 0) * 1.5 + outward * 0.5
                return Self.unitNormal(turn + [0, 0, depth])
            }
            let shoulderA = normal(a, depth: 0.36), shoulderB = normal(b, depth: 0.36)
            let flankA = normal(a, depth: -0.13), flankB = normal(b, depth: -0.13)
            let rearA = normal(a, depth: -0.95), rearB = normal(b, depth: -0.95)
            quad(a.shoulder, a.front, b.front, b.shoulder, material,
                 normals: [shoulderA, a.frontNormal, b.frontNormal, shoulderB])
            quad(a.flank, a.shoulder, b.shoulder, b.flank, material,
                 normals: [flankA, shoulderA, shoulderB, flankB])
            quad(a.rear, a.flank, b.flank, b.rear, material, normals: [rearA, flankA, flankB, rearB])
        }
        let pitch = endX - startX + 1
        let samplePitch = pitch + 2
        var samples: [Float] = []
        for y in (startY - 1)...(endY + 1) {
            for x in (startX - 1)...(endX + 1) { samples.append(relief(x, y)) }
        }
        var profiles: [Profile] = []
        for y in startY...endY {
            for x in startX...endX {
                let index = (y - startY + 1) * samplePitch + x - startX + 1
                let dx = (samples[index - 1] - samples[index + 1]) * 0.5
                let dy = (samples[index - samplePitch] - samples[index + samplePitch]) * 0.5
                profiles.append(profile(x, y, front: samples[index], normal: Self.unitNormal([dx, dy, 1])))
            }
        }
        for y in startY..<endY {
            var x = startX
            while x < endX {
                guard occupied(x, y) else { x += 1; continue }
                let i = (y - startY) * pitch + x - startX
                let material = kind(x, y)
                let origin = x
                let front = profiles[i].front.z
                if [i + 1, i + pitch, i + pitch + 1].allSatisfy({ profiles[$0].front.z == front }) {
                    repeat { x += 1 } while x < endX && occupied(x, y) && kind(x, y) == material
                        && profiles[i + x - origin + 1].front.z == front
                        && profiles[i + x - origin + pitch + 1].front.z == front
                } else { x += 1 }
                let final = i + x - origin
                count += x - origin
                let a = profiles[i], b = profiles[final], c = profiles[final + pitch], d = profiles[i + pitch]
                quad(a.front, b.front, c.front, d.front, material,
                     normals: [a.frontNormal, b.frontNormal, c.frontNormal, d.frontNormal])
            }
            for x in startX..<endX where occupied(x, y) {
                let i = (y - startY) * pitch + x - startX
                let material = kind(x, y)
                let a = profiles[i], b = profiles[i + 1], c = profiles[i + pitch + 1], d = profiles[i + pitch]
                let soil = material == .turf ? .earth : material
                quad(b.rear, a.rear, d.rear, c.rear, soil)
                if !occupied(x - 1, y) { wall(a, d, soil) }
                if !occupied(x + 1, y) { wall(c, b, soil) }
                if !occupied(x, y - 1) { wall(b, a, material) }
                if !occupied(x, y + 1) { wall(d, c, soil) }
            }
        }
        return .init(faces: faces, frontCellCount: count)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
