/// Recognises slender, authored plant silhouettes independently of simulation state.
/// Compact leaves and fine roots get measured depth, rather than a rock wall
/// projected backwards from every coloured pixel. Broad terrain is left alone.
public enum DioramaVegetation {
    public static func thickness(width: Int, height: Int, solid: [UInt8], artwork: [UInt8],
                                 columns: Range<Int>, rows: Range<Int>, protected: [UInt8] = []) -> [Float] {
        guard width > 0, height > 0, height <= Int.max / width / 4,
              solid.count == width * height, artwork.count == solid.count * 4,
              protected.isEmpty || protected.count == solid.count,
              columns.lowerBound >= 0, columns.upperBound <= width,
              rows.lowerBound >= 0, rows.upperBound <= height else { return [] }

        func occupied(_ x: Int, _ y: Int) -> Bool {
            (0..<width).contains(x) && (0..<height).contains(y) && solid[y * width + x] != 0
        }
        func span(_ x: Int, _ y: Int, limit: Int = 9) -> Int {
            guard occupied(x, y) else { return 0 }
            var count = 1
            for direction in [-1, 1] {
                for distance in 1..<limit where count < limit {
                    guard occupied(x + direction * distance, y) else { break }
                    count += 1
                }
            }
            return count
        }

        var result: [Float] = []
        result.reserveCapacity(columns.count * rows.count)
        for y in rows {
            for x in columns {
                var thickness: Float = 0
                let widthHere = span(x, y)
                if (1...7).contains(widthHere), protected.isEmpty || protected[y * width + x] == 0 {
                    let pigment = tone(x, y, width: width, height: height, artwork: artwork)
                    if pigment.leaf || pigment.root {
                        // Look along the silhouette, not a box of nearby colour.
                        // This stops a neighbouring field of moss from classifying a rock edge.
                        var substrateDistance: Int?
                        var hasGreen = pigment.leaf
                        for sign in [-1, 1] {
                            var axis = x
                            for distance in 1...12 {
                                let row = y + sign * distance
                                guard let next = [axis, axis - 1, axis + 1].first(where: { occupied($0, row) })
                                else { break }
                                axis = next
                                if distance <= 8 { hasGreen = hasGreen || tone(axis, row, width: width, height: height, artwork: artwork).leaf }
                                if span(axis, row) == 9 {
                                    substrateDistance = min(substrateDistance ?? distance, distance)
                                    break
                                }
                            }
                        }
                        if let distance = substrateDistance, (hasGreen || (widthHere <= 3 && distance >= 3)) {
                            let near = max(0, 1 - Float(distance) / 8)
                            thickness = 0.48 + 0.26 * Float(widthHere) + near * near * 2.7
                        }
                    }
                }
                result.append(thickness)
            }
        }
        return result
    }


    public struct Tendril: Equatable, Sendable {
        public let anchor: SIMD2<Int>
        public let points: [SIMD2<Float>]
        public let leaf: Bool
    }

    /// Some source styles paint fine non-colliding prop pixels around the
    /// terrain. Recover only small connected strands with a real anchor.
    public static func decorations(width: Int, height: Int, solid: [UInt8], artwork: [UInt8],
                                   columns: Range<Int>, rows: Range<Int>) -> [Tendril] {
        guard width > 0, height > 0, height <= Int.max / width / 4,
              solid.count == width * height, artwork.count == solid.count * 4,
              columns.lowerBound >= 0, columns.upperBound <= width,
              rows.lowerBound >= 0, rows.upperBound <= height else { return [] }
        func occupied(_ x: Int, _ y: Int) -> Bool {
            (0..<width).contains(x) && (0..<height).contains(y) && solid[y * width + x] != 0
        }
        func decorative(_ x: Int, _ y: Int) -> Bool {
            guard columns.contains(x), rows.contains(y), !occupied(x, y) else { return false }
            let pigment = tone(x, y, width: width, height: height, artwork: artwork)
            return pigment.leaf || pigment.root
        }
        func decorativeWidth(_ x: Int, _ y: Int) -> Int {
            var count = 1
            for direction in [-1, 1] {
                for i in 1...4 {
                    guard decorative(x + i * direction, y) else { break }
                    count += 1
                }
            }
            return count
        }

        var used: Set<SIMD2<Int>> = []
        var plants: [Tendril] = []
        for y in rows {
            for x in columns where occupied(x, y) {
                for direction in [-1, 1] {
                    let stem = y + direction
                    guard decorative(x, stem), decorativeWidth(x, stem) <= 5,
                          !(occupied(x - 1, y) && decorative(x - 1, stem)) else { continue }
                    var axis = x
                    var hasLeaf = false
                    var coordinates: [SIMD2<Int>] = []
                    for distance in 1...12 {
                        let row = y + direction * distance
                        guard let next = [axis, axis - 1, axis + 1].first(where: { decorative($0, row) }),
                              decorativeWidth(next, row) <= 5 else { break }
                        axis = next
                        let index = SIMD2(axis, row)
                        guard !used.contains(index) else { break }
                        coordinates.append(index)
                        hasLeaf = hasLeaf || tone(axis, row, width: width, height: height, artwork: artwork).leaf
                    }
                    guard coordinates.count >= (hasLeaf ? 2 : 4) else { continue }
                    used.formUnion(coordinates)
                    let anchor = SIMD2(x - columns.lowerBound, y - rows.lowerBound)
                    let base = SIMD2(Float(anchor.x) + 0.5, Float(anchor.y) + 0.5 + Float(direction) * 0.38)
                    let strand = coordinates.map {
                        SIMD2(Float($0.x - columns.lowerBound) + 0.5, Float($0.y - rows.lowerBound) + 0.5)
                    }
                    plants.append(.init(anchor: anchor, points: [base] + strand, leaf: hasLeaf))
                }
            }
        }
        return plants
    }

    private static func tone(_ x: Int, _ y: Int, width: Int, height: Int, artwork: [UInt8])
        -> (leaf: Bool, root: Bool) {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return (false, false) }
        let offset = (y * width + x) * 4
        guard artwork[offset + 3] >= 156 else { return (false, false) }
        let r = Int(artwork[offset]), g = Int(artwork[offset + 1]), b = Int(artwork[offset + 2])
        let green = g >= 45 && g >= r && g - b >= 15 && (g - r >= 6 || g - b >= 32)
        let umber = r >= 28 && r < 139 && r - g >= 4 && r - g < 34 && g - b >= 4 && g - b < 37
        return (green, umber)
    }
}
