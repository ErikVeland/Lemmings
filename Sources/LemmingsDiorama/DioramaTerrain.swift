import Foundation
import simd

public enum DioramaMaterial: UInt8, CaseIterable, Sendable {
    case earth, strata, turf, stone, steel, construction, charcoal, ember, marble, plaster, crystal, artwork, ice, petrified, artworkRock, masonry, rootArtwork, boneArtwork, signArtwork, crossArtwork, wellRoof, wellPost, wellBody, markerArtwork, logArtwork, logLashing, steelArtwork

    public var usesTerrainArtwork: Bool {
        self == .artwork || self == .artworkRock || self == .masonry || self == .steelArtwork || isAuthoredDetail
    }

    public var isAuthoredDetail: Bool {
        switch self {
        case .rootArtwork, .boneArtwork, .signArtwork, .crossArtwork, .wellRoof, .wellPost, .wellBody, .markerArtwork, .logArtwork, .logLashing: true
        default: false
        }
    }

    public var roundsAuthoredOutline: Bool {
        self == .rootArtwork || self == .boneArtwork || self == .logArtwork
    }

    fileprivate var isRigidPlanarTerrain: Bool {
        switch self {
        case .artwork, .masonry, .steel, .steelArtwork, .construction, .ice, .petrified: true
        default: false
        }
    }

    fileprivate var canWeatherExterior: Bool {
        switch self {
        case .earth, .strata, .turf, .stone, .charcoal, .ember, .artworkRock: true
        default: false
        }
    }

    fileprivate var carvingStrength: Float {
        switch self {
        case .earth, .strata, .turf: 1
        case .stone, .charcoal, .ember: 0.86
        case .marble: 0.75
        case .plaster: 0.64
        case .artworkRock: 0.55
        case .rootArtwork, .boneArtwork, .wellRoof, .wellBody, .logArtwork, .logLashing: 0.32
        case .crystal: 0.42
        case .artwork, .steel, .steelArtwork, .construction, .ice, .petrified, .masonry, .signArtwork, .crossArtwork, .wellPost, .markerArtwork: 0
        }
    }
}

/// Actual level bounds, not the artificial cut between horizontal display sections.
public struct DioramaExterior: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let left = Self(rawValue: 1 << 0)
    public static let right = Self(rawValue: 1 << 1)
    public static let top = Self(rawValue: 1 << 2)
}

public enum DioramaSurface: Equatable, Sendable { case front, rim, rear }

/// Section-space projection shared by all mesh chunks. The authored front
/// retains its exact source coordinates; repeatable grain continues from the
/// front around the volume instead of switching projection on each bevel ring.
public enum DioramaTerrainUV {
    public static func coordinate(at point: SIMD3<Float>, material: DioramaMaterial,
                                  authoredFront: Bool, width: Int, height: Int) -> SIMD2<Float> {
        if material == .logArtwork, !authoredFront {
            // The near face is end grain, so bark grain runs into tabletop depth,
            // not vertically over the circular caps.
            return [(point.x * 0.56 + point.y * 0.83) * 0.19, point.z * 0.085]
        }
        if authoredFront {
            return [point.x / Float(max(1, width)), 1 - point.y / Float(max(1, height))]
        }
        let tile: Float = material == .turf ? 27 : 39
        return [(point.x - point.y * 0.1 + point.z * 0.62) / tile,
                (-point.y + point.z * 0.78) / tile]
    }
}


public struct DioramaEdge: Equatable, Sendable {
    public enum Side: Equatable, Sendable { case left, right, top, bottom }

    public let x: Int
    public let y: Int
    public let side: Side
    public let material: DioramaMaterial
    public let depth: Float
}

public struct DioramaFace: Equatable, Sendable {
    public let a: SIMD3<Float>
    public let b: SIMD3<Float>
    public let c: SIMD3<Float>
    public let d: SIMD3<Float>
    public let material: DioramaMaterial
    public let surface: DioramaSurface
    public let freshCut: Bool
    public let shaft: DioramaTerrainColumn?

    public func isFrontOf(x: Int, y: Int) -> Bool {
        surface == .front
            && Float(x) >= a.x && Float(x) < b.x && Float(y) >= a.y && Float(y) < d.y
    }
}

public struct DioramaChunk: Equatable, Sendable {
    public let faces: [DioramaFace]
    public let frontCellCount: Int
    public let normals: [SIMD3<Float>: SIMD3<Float>]
    public let edges: [DioramaEdge]
}

public struct DioramaChunkID: Hashable, Sendable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

public struct DioramaPassageClearance: Equatable, Sendable {
    public let columns: ClosedRange<Float>
    public let rows: ClosedRange<Float>
    public let back: Float

    public init(columns: ClosedRange<Float>, rows: ClosedRange<Float>, back: Float) {
        self.columns = columns
        self.rows = rows
        self.back = back
    }

    public func contains(x: Float, y: Float, padding: Float = 0) -> Bool {
        x >= columns.lowerBound - padding && x <= columns.upperBound + padding
            && y >= rows.lowerBound - padding && y <= rows.upperBound + padding
    }

    fileprivate func recess(_ depth: Float, x: Float, y: Float) -> Float {
        let across = max(0, columns.lowerBound - x, x - columns.upperBound) / 5
        let above = max(0, rows.lowerBound - y) / 4
        let below = max(0, y - rows.upperBound) / 1.5
        let margin = min(1, max(across, above, below))
        let blend = 1 - margin * margin * (3 - 2 * margin)
        return depth + (min(depth, back) - depth) * blend
    }
}

/// An existing architectural shaft. Its circular cross-section never changes the solid grid.
public struct DioramaTerrainColumn: Equatable, Sendable {
    public let columns: ClosedRange<Int>
    public let rows: ClosedRange<Int>
    public let flutes: Int
    private let sourceSections: [Int: ClosedRange<Int>]
    private let shaftRows: ClosedRange<Int>
    public var isSourceProfiled: Bool { !sourceSections.isEmpty }
    /// Include wider source collars and capitals when selecting visible sections.
    public var extentColumns: ClosedRange<Int> {
        let left = sourceSections.values.map(\.lowerBound).min() ?? columns.lowerBound
        let right = sourceSections.values.map(\.upperBound).max() ?? columns.upperBound
        return min(columns.lowerBound, left)...max(columns.upperBound, right)
    }

    public init(columns: ClosedRange<Int>, rows: ClosedRange<Int>, flutes: Int = 0) {
        self.init(columns: columns, rows: rows, flutes: flutes, shaftRows: rows, sourceSections: [:])
    }

    private init(columns: ClosedRange<Int>, rows: ClosedRange<Int>, flutes: Int, shaftRows: ClosedRange<Int>,
                 sourceSections: [Int: ClosedRange<Int>]) {
        self.columns = columns
        self.rows = rows
        self.flutes = max(0, flutes)
        self.shaftRows = shaftRows
        self.sourceSections = sourceSections
    }

    public var radius: Float { Float(columns.upperBound - columns.lowerBound) / 2 }
    public var axisX: Float { Float(columns.lowerBound) + radius }

    public func offset(x: Int, y: Int) -> Self {
        func shift(_ range: ClosedRange<Int>, by amount: Int) -> ClosedRange<Int> {
            (range.lowerBound + amount)...(range.upperBound + amount)
        }
        return .init(columns: shift(columns, by: x), rows: shift(rows, by: y), flutes: flutes,
                     shaftRows: shift(shaftRows, by: y),
                     sourceSections: Dictionary(uniqueKeysWithValues: sourceSections.map {
                         ($0.key + y, shift($0.value, by: x))
                     }))
    }

    private static func isShaftTile(_ id: UInt16) -> Bool {
        (24...27).contains(id) || id == 61 || id == 62 || id == 159
    }

    /// The original L2 Classic atlas is built scenery. Its facade donor
    /// families (including the rock/sandstone grain and the plank palette)
    /// determine colour and texture, never shape. Retain authored silhouettes
    /// even for unknown nonempty tiles instead of guessing organic erosion.
    /// Verified fluted shafts get their own geometry in the profile below.
    public static func classicTribesMaterial(tile id: UInt16) -> DioramaMaterial? {
        id == 0 ? nil : .masonry
    }

    private static func isCollarTile(_ id: UInt16) -> Bool {
        switch id {
        case 21...23, 28...48, 63...70, 91...93, 95...96, 124...127, 138...147, 171...176: true
        default: isShaftTile(id)
        }
    }

    private func vertexSpan(at row: Int) -> ClosedRange<Int> {
        guard let current = sourceSections[row] else { return columns }
        guard let previous = sourceSections[row - 1] else { return current }
        // A vertex on any source stair belongs to both incident occupied
        // rows. Dropping the wider row here leaves pinched planar triangles.
        return min(previous.lowerBound, current.lowerBound)...max(previous.upperBound, current.upperBound)
    }

    private func sourceSection(at y: Float) -> SIMD2<Float> {
        func section(_ row: Int) -> SIMD2<Float> {
            let span = vertexSpan(at: row)
            return [(Float(span.lowerBound) + Float(span.upperBound)) * 0.5,
                    Float(span.upperBound - span.lowerBound) * 0.5]
        }
        let row = Int(floor(y))
        let a = section(row), b = section(row + 1)
        return a + (b - a) * (y - Float(row))
    }

    func encloses(x: Int, y: Int) -> Bool {
        rows.contains(y) && vertexSpan(at: y).contains(x)
    }

    private func profileDepthRadius(_ horizontalRadius: Float) -> Float {
        // A broad stone capital is carved across the shaft's depth, not an
        // equally deep sphere. Keep the source width but limit the oval depth.
        isSourceProfiled ? min(horizontalRadius, radius * 1.35) : horizontalRadius
    }

    /// Find actual unbroken vertical runs of recognized L2 shaft tiles
    /// bounded by open air. Braces, bases and capitals stay separate masonry.
    public static func recognizeClassicTribes(tiles: [UInt16], width: Int, height: Int,
                                               solid: [UInt8]) -> [Self] {
        guard width > 0, height > 0, width.isMultiple(of: 16), height.isMultiple(of: 8),
              tiles.count == width / 16 * (height / 8), solid.count == width * height else { return [] }
        let columns = width / 16
        var open: [Range<Int>: Int] = [:], result: [Self] = []
        for y in 0...height {
            var spans: Set<Range<Int>> = []
            var x = 0
            while y < height, x < width {
                guard solid[y * width + x] != 0 else { x += 1; continue }
                let left = x
                var shaft = true
                repeat {
                    shaft = shaft && isShaftTile(tiles[(y / 8) * columns + x / 16])
                    x += 1
                } while x < width && solid[y * width + x] != 0
                if shaft, (12...42).contains(x - left) { spans.insert(left..<x) }
            }
            for span in Array(open.keys) where !spans.contains(span) {
                guard let top = open.removeValue(forKey: span), y - top >= 8 else { continue }
                result.append(.init(columns: span.lowerBound...span.upperBound, rows: top...y,
                                    flutes: span.count >= 24 ? 12 : 8))
            }
            for span in spans where open[span] == nil { open[span] = y }
        }
        let sorted = result.sorted {
            ($0.columns.lowerBound, $0.rows.lowerBound) < ($1.columns.lowerBound, $1.rows.lowerBound)
        }
        return sorted.map { shaft in
            let centre = Int(shaft.axisX)
            // Read actual occupied source rows, not primitive-box dimensions.
            // Require centred known column finishing tiles: a joined beam,
            // foundation or nearby wall cannot be mistaken for a capital.
            func collar(at y: Int) -> ClosedRange<Int>? {
                guard (0..<height).contains(y), solid[y * width + centre] != 0 else { return nil }
                let start = y * width
                var left = centre, right = centre + 1
                while left > 0 && solid[start + left - 1] != 0 { left -= 1 }
                while right < width && solid[start + right] != 0 { right += 1 }
                let r = Float(right - left) * 0.5
                guard r >= shaft.radius * 0.68, r <= shaft.radius * 3.15,
                      abs(Float(left + right) * 0.5 - shaft.axisX) <= 2,
                      (left / 16...(right - 1) / 16).allSatisfy({
                          isCollarTile(tiles[(y / 8) * columns + $0])
                      }) else { return nil }
                return left...right
            }
            var profile: [Int: ClosedRange<Int>] = [:]
            for y in shaft.rows.lowerBound..<shaft.rows.upperBound { profile[y] = shaft.columns }
            let adjacent = sorted.filter { $0.axisX == shaft.axisX && $0.rows != shaft.rows }
            for direction in [-1, 1] {
                let end = direction < 0 ? shaft.rows.lowerBound : shaft.rows.upperBound - 1
                for reach in 1...16 {
                    let y = end + reach * direction
                    guard !adjacent.contains(where: { $0.rows.contains(y) }),
                          let cap = collar(at: y) else { break }
                    profile[y] = cap
                }
            }
            let top = profile.keys.min() ?? shaft.rows.lowerBound
            let last = profile.keys.max() ?? shaft.rows.upperBound - 1
            // Vertex at bottom meets the profile of the last occupied row.
            profile[last + 1] = profile[last]
            return .init(columns: shaft.columns, rows: top...(last + 1), flutes: shaft.flutes,
                         shaftRows: shaft.rows, sourceSections: profile)
        }
    }

    public func wrapCoordinate(at point: SIMD3<Float>) -> SIMD2<Float> {
        let section = sourceSection(at: point.y)
        let depth = profileDepthRadius(section.y)
        let angle = depth > 0 && section.y > 0
            ? atan2((point.x - section.x) / section.y, (point.z + depth) / depth)
            : 0
        let revolution = 2 * Float.pi
        let turn = angle < 0 ? angle + revolution : angle
        return [turn / revolution, -point.y / 32]
    }

    /// Use a single cylindrical texture phase across front, rim and back.
    /// Move its seam to the back, then unwrap each polygon before interpolation.
    public func wrappedFace(_ points: [SIMD3<Float>]) -> [SIMD2<Float>] {
        let coordinates = points.map { point -> SIMD2<Float> in
            let uv = wrapCoordinate(at: point)
            let u = uv.x + 0.5
            return [u - floor(u), uv.y]
        }
        guard let anchor = coordinates.first else { return [] }
        return coordinates.map { [$0.x - ($0.x - anchor.x).rounded(), $0.y] }
    }

    private func arc(at horizontal: Float, side: Float, fluteWeight: Float = 1) -> Float {
        let x = max(-1, min(1, horizontal))
        let round = sqrt(max(0, 1 - x * x))
        guard flutes > 0 else { return round }
        let angle = atan2(x, side * round)
        let groove = max(0, cos(Float(flutes) * angle))
        // Four cardinal tangencies remain closed. The channel terminates in
        // the surface, with a broad crown and real incised normals, not stripes.
        return round * (1 - 0.16 * groove * groove * fluteWeight)
    }

    fileprivate func sample(x: Int, y: Int, pigmentRelief: Float? = nil, pigmentSlope: Float = 0) -> Sample? {
        guard encloses(x: x, y: y), radius > 0 else { return nil }
        let section = sourceSection(at: Float(y))
        let spanRadius = section.y
        let depthRadius = profileDepthRadius(spanRadius)
        let across = (Float(x) - section.x) / spanRadius
        let transition: Float = flutes > 0 ? min(3, Float(rows.upperBound - rows.lowerBound) / 4) : 3
        // At an open level-top edge the cap is closed by the mesh rim itself.
        // Don't pinch it into a flat nine-pixel slab and back over two rows.
        let openCapitalTop = isSourceProfiled && rows.lowerBound == 0 && shaftRows.lowerBound > rows.lowerBound
        let joinDistance = openCapitalTop ? rows.upperBound - y : min(y - rows.lowerBound, rows.upperBound - y)
        let rimJoin = min(1, Float(joinDistance) / transition)
        let blend = rimJoin * rimJoin * (3 - 2 * rimJoin)
        guard blend > 0 else { return nil }
        let shaftMargin = Float(min(y - shaftRows.lowerBound, shaftRows.upperBound - y))
        let fluteWeight = isSourceProfiled ? min(1, max(0, shaftMargin / 2)) : 1
        let hasTextureRelief = isSourceProfiled && pigmentRelief != nil
        func arch(_ at: Float, side: Float) -> Float {
            arc(at: at, side: side, fluteWeight: hasTextureRelief && side > 0 ? 0 : fluteWeight)
        }
        let originalPigment = hasTextureRelief ? pigmentRelief ?? 0 : 0
        let pigmentEnvelope = max(0, 1 - across * across)
        let pigment = originalPigment * pigmentEnvelope
        let pigmentDerivative = pigmentSlope * pigmentEnvelope - originalPigment * 2 * across / spanRadius
        func normal(side: Float) -> SIMD3<Float> {
            if flutes == 0 { return [across, 0, side * arch(across, side: side)] }
            if abs(across) >= 1 { return [across.sign == .minus ? -1 : 1, 0, 0] }
            let step = min(0.028, (1 - abs(across)) / 2)
            let slope = (arch(across + step, side: side) - arch(across - step, side: side)) / (2 * step)
                * (depthRadius / spanRadius)
            return simd_normalize(SIMD3(-slope - (side > 0 && hasTextureRelief ? pigmentDerivative : 0), 0, side))
        }
        // Relief is a bounded local luminance residual and vanishes at the
        // silhouette, not a one-to-one translation of painted illumination.
        return .init(shaft: self, front: depthRadius * (arch(across, side: 1) - 1) + pigment,
                     back: -depthRadius * (arch(across, side: -1) + 1),
                     frontNormal: normal(side: 1), backNormal: normal(side: -1), blend: blend)
    }

    fileprivate struct Sample {
        let shaft: DioramaTerrainColumn
        let front: Float
        let back: Float
        let frontNormal: SIMD3<Float>
        let backNormal: SIMD3<Float>
        let blend: Float
    }
}

public struct DioramaTerrain {
    public static let chunkSize = 32
    private var width = 0
    private var height = 0
    private var solid: [UInt8] = []
    private var authoredSolid: [UInt8] = []
    private var material: [DioramaMaterial] = []
    private var passages: [DioramaPassageClearance] = []
    private var columns: [DioramaTerrainColumn] = []
    private var vegetation: [Float] = []
    private var architectureLight: [UInt8] = []
    private var exterior: DioramaExterior = []
    private var hasRigidArtwork = false
    private var hasAuthoredDetails = false
    private var roofTaper: [Float] = []
    private var tunnelLips: [Float] = []

    public init() {}

    public static func supportRow(solid: [UInt8], width: Int, columns: Range<Int>, rows: Range<Int>) -> Int {
        let fallback = rows.upperBound - 1
        guard width > 0, !columns.isEmpty, columns.lowerBound >= 0, columns.upperBound <= width,
              rows.lowerBound >= 0, rows.upperBound <= solid.count / width else { return fallback }
        for y in rows.reversed() {
            let start = y * width
            if solid[(start + columns.lowerBound)..<(start + columns.upperBound)].contains(where: { $0 != 0 }) {
                return y
            }
        }
        return fallback
    }

    public static func suspendedAnchors(solid: [UInt8], width: Int, height: Int) -> [SIMD2<Int>] {
        guard width > 0, height > 0, solid.count / width == height, solid.count % width == 0,
              let last = solid.lastIndex(where: { $0 != 0 }) else { return [] }
        let floor = last / width
        var visited = solid.map { $0 == 0 }
        var anchors: [(point: SIMD2<Int>, area: Int)] = []
        for start in solid.indices where !visited[start] {
            var cells = [start]
            visited[start] = true
            var next = 0, bottom = 0, left = width, right = 0, totalX = 0
            while next < cells.count {
                let cell = cells[next]
                let x = cell % width, y = cell / width
                bottom = max(bottom, y)
                left = min(left, x)
                right = max(right, x)
                totalX += x
                next += 1
                for row in max(0, y - 1)...min(height - 1, y + 1) {
                    for column in max(0, x - 1)...min(width - 1, x + 1) {
                        let neighbour = row * width + column
                        guard !visited[neighbour] else { continue }
                        visited[neighbour] = true
                        cells.append(neighbour)
                    }
                }
            }
            guard cells.count >= 180, right - left >= 8, bottom < floor - 28 else { continue }
            let centre = totalX / cells.count
            let height = bottom - 9
            func distance(_ cell: Int) -> Int { abs(cell % width - centre) + 2 * abs(cell / width - height) }
            guard let anchor = cells.min(by: { distance($0) < distance($1) }) else { continue }
            anchors.append((SIMD2(anchor % width, anchor / width), cells.count))
        }
        return anchors.sorted { $0.area != $1.area ? $0.area > $1.area : $0.point.x < $1.point.x }
            .prefix(8).map(\.point)
    }

    /// Returns the replacement geometry for each affected chunk, including empty chunks.
    public mutating func update(width: Int, height: Int, solid: [UInt8],
                                material: [DioramaMaterial] = [],
                                passages: [DioramaPassageClearance] = [],
                                authoredSolid: [UInt8] = [],
                                columns: [DioramaTerrainColumn] = [], vegetation: [Float] = [],
                                exterior: DioramaExterior = [],
                                architectureLight: [UInt8] = []) -> [DioramaChunkID: DioramaChunk] {
        guard width > 0, height > 0, height <= Int.max / width,
              solid.count == width * height, material.isEmpty || material.count == solid.count,
              authoredSolid.isEmpty || authoredSolid.count == solid.count,
              vegetation.isEmpty || vegetation.count == solid.count,
              architectureLight.isEmpty || architectureLight.count == solid.count else { return [:] }
        let resized = self.width != width || self.height != height
        let movedPassages = self.passages != passages
        let changedSource = self.authoredSolid != authoredSolid || self.columns != columns || self.vegetation != vegetation
            || self.exterior != exterior || self.architectureLight != architectureLight
        guard resized || movedPassages || changedSource || self.solid != solid || self.material != material else { return [:] }
        var dirty: Set<DioramaChunkID> = []
        if resized || movedPassages || changedSource {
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
                // Vertex profiles and hanging roots sample nearby cells across chunk boundaries.
                for ay in [max(0, y - 16), min(height - 1, y + 16)] {
                    for ax in [max(0, x - 8), min(width - 1, x + 8)] {
                        dirty.insert(.init(x: ax / Self.chunkSize, y: ay / Self.chunkSize))
                    }
                }
            }
        }
        self.width = width
        self.height = height
        self.solid = solid
        self.authoredSolid = authoredSolid
        self.material = material
        self.passages = passages
        self.columns = columns
        self.vegetation = vegetation
        self.exterior = exterior
        self.architectureLight = architectureLight
        hasRigidArtwork = material.contains(where: \.isRigidPlanarTerrain)
        hasAuthoredDetails = material.contains(where: \.isAuthoredDetail)
        roofTaper = makeRoofTaper()
        tunnelLips = makeTunnelLips()
        return Dictionary(uniqueKeysWithValues: dirty.map { ($0, mesh(for: $0)) })
    }

    private func occupied(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && x < width && y >= 0 && y < height && solid[y * width + x] != 0
    }

    private func excavated(_ x: Int, _ y: Int) -> Bool {
        !authoredSolid.isEmpty && (0..<width).contains(x) && (0..<height).contains(y)
            && authoredSolid[y * width + x] != 0 && !occupied(x, y)
    }

    private func depth(_ x: Int, _ y: Int) -> Float {
        guard occupied(x, y) else { return 0 }
        var clearance: Float = 0
        for distance in 1...3 {
            if occupied(x - distance, y), occupied(x + distance, y),
               occupied(x, y - distance), occupied(x, y + distance) {
                clearance += 1
            } else { break }
        }
        let strength = kind(x, y).carvingStrength
        let mass = Self.noise(x, y, span: 24, seed: 4)
        let ledges = Self.noise(x, y, span: 10, seed: 21)
        let grain = Self.noise(x, y, span: 4, seed: 131)
        let rock = 7 + clearance * (5 + 5 * mass) + 8 * mass + 5 * ledges + 2 * grain
        // Preserve mechanical profiles at mixed boundaries, while thicker
        // formations can carry volume well behind the game plane.
        return -(9 + (rock - 9) * strength)
    }

    public func frontDepth(x: Float, y: Float) -> Float {
        let column = Int(floor(x)), row = Int(floor(y))
        let u = x - Float(column), v = y - Float(row)
        let near = relief(column, row), far = relief(column, row + 1)
        let upper = near + (relief(column + 1, row) - near) * u
        let lower = far + (relief(column + 1, row + 1) - far) * u
        return upper + (lower - upper) * v
    }

    private func carvingStrength(_ x: Int, _ y: Int) -> Float {
        let cells = [(x - 1, y - 1), (x, y - 1), (x - 1, y), (x, y)]
        var strength: Float = 1
        for (column, row) in cells where occupied(column, row) {
            strength = min(strength, material[safe: row * width + column]?.carvingStrength ?? 1)
        }
        return strength
    }

    private func relief(_ x: Int, _ y: Int) -> Float {
        if isRigidArtworkVertex(x, y) {
            guard let shaft = shaft(atX: x, y: y) else { return 0 }
            return shaft.front * shaft.blend
        }
        if let detail = authoredDetailVertex(x, y) {
            if let round = wellProfile(x, y, kind: detail) { return round.x }
            if detail == .logArtwork { return 0.66 + logShoulder(x, y) * 0.23 }
            if detail == .logLashing { return -0.30 }
            if detail == .signArtwork || detail == .crossArtwork || detail == .markerArtwork || detail == .wellPost {
                return detail == .wellPost ? -1.3 : 0.38
            }
            let radius = detailRadius(x, y, material: detail)
            return radius * (detail == .boneArtwork ? 1.02 : 0.68)
        }
        let original = uncutRelief(x, y)
        let sample = shaft(atX: x, y: y)
        let natural = sample.map { $0.blend == 1 ? $0.front : original + ($0.front - original) * $0.blend } ?? original
        let taper = roofWeight(x, y)
        let depth = taper > 0 ? natural + (-7.4 + 3.1 * Self.noise(x, y, span: 11, seed: 47) - natural) * taper : natural
        let mouth: Float
        if !tunnelLips.isEmpty, (0...width).contains(x), (0...height).contains(y) {
            mouth = tunnelLips[y * (width + 1) + x]
        } else { mouth = 0 }
        let splayed = depth + (min(depth, -11.0) - depth) * mouth
        return passages.reduce(splayed) { $1.recess($0, x: Float(x), y: Float(y)) }
    }

    private func shaft(atX x: Int, y: Int) -> DioramaTerrainColumn.Sample? {
        guard !columns.isEmpty, !authoredSolid.isEmpty,
              let column = columns.first(where: { $0.encloses(x: x, y: y) }),
              !isNearPassage(x: Float(x), y: Float(y), padding: 5) else { return nil }
        let pigment = column.isSourceProfiled ? architectureResidual(x: x, y: y) : nil
        let slope = pigment.map { _ in
            ((architectureResidual(x: x + 1, y: y) ?? 0) - (architectureResidual(x: x - 1, y: y) ?? 0)) * 0.5
        } ?? 0
        guard let sample = column.sample(x: x, y: y, pigmentRelief: pigment, pigmentSlope: slope) else { return nil }
        // Do not sculpt any surviving vertices beside a new cut, block, ice or petrified lemming.
        // The same vertex profile feeds both caps and rims, so edits cannot leave an independent shell.
        var hasSourceArt = false
        for row in max(0, y - 2)..<min(height, y + 2) {
            for column in max(0, x - 2)..<min(width, x + 2) {
                let i = row * width + column
                if (solid[i] != 0) != (authoredSolid[i] != 0) { return nil }
                if solid[i] != 0 {
                    let kind = material[safe: i]
                    guard kind == .artwork || (sample.shaft.flutes > 0 && kind == .masonry) else { return nil }
                    hasSourceArt = true
                }
            }
        }
        return hasSourceArt ? sample : nil
    }

    private func architectureResidual(x: Int, y: Int) -> Float? {
        guard !architectureLight.isEmpty else { return nil }
        func mean(radius: Int) -> Float? {
            var sum = 0, count = 0
            for dy in -1...0 {
                for dx in -radius...radius where occupied(x + dx, y + dy) {
                    let luma = architectureLight[(y + dy) * width + x + dx]
                    guard luma > 0 else { continue }
                    sum += Int(luma)
                    count += 1
                }
            }
            return count > 0 ? Float(sum) / Float(count) : nil
        }
        guard let ink = mean(radius: 1), let envelope = mean(radius: 5) else { return 0 }
        return max(-0.60, min(0.60, (ink - envelope) * 0.017))
    }

    private func makeTunnelLips() -> [Float] {
        guard !authoredSolid.isEmpty, height > 7, authoredSolid != solid else { return [] }
        let pitch = width + 1
        var lips = Array(repeating: Float.zero, count: pitch * (height + 1))
        for x in 0..<width {
            var row = 1
            while row < height {
                guard !occupied(x, row), occupied(x, row - 1) else { row += 1; continue }
                let roof = row
                while row < height, !occupied(x, row) { row += 1 }
                guard row < height, (4...13).contains(row - roof),
                      kind(x, roof - 1).carvingStrength > 0,
                      (roof..<row).filter({ excavated(x, $0) }).count >= 2 else { continue }
                for rise in 0...min(6, roof) {
                    let t = Float(rise) / 7
                    let depth = 1 - t * t * (3 - 2 * t)
                    for across in [-1, 0, 1, 2] where (0...width).contains(x + across) {
                        let i = (roof - rise) * pitch + x + across
                        let shoulder: Float = (0...1).contains(across) ? 1 : 0.42
                        lips[i] = max(lips[i], depth * shoulder)
                    }
                }
            }
        }
        return lips
    }

    private func roofWeight(_ x: Int, _ y: Int) -> Float {
        guard !roofTaper.isEmpty, (0...width).contains(x), (0...height).contains(y) else { return 0 }
        return roofTaper[y * (width + 1) + x]
    }

    private func makeRoofTaper() -> [Float] {
        let pitch = width + 1
        var weights = Array(repeating: Float.zero, count: pitch * (height + 1))
        guard height > 9 else { return weights }
        for y in 4..<(height - 5) {
            for x in 0..<width where occupied(x, y) && !occupied(x, y + 1) {
                let carving = kind(x, y).carvingStrength
                guard carving > 0, !occupied(x, y + 4), occupied(x, y - 3) else { continue }
                let shoulders = [-5, 5].filter { offset in
                    (0..<width).contains(x + offset) && !occupied(x + offset, y - 2)
                        && (occupied(x + offset, y - 6) || occupied(x + offset, y - 9))
                }
                guard !shoulders.isEmpty else { continue }
                let strength: Float = (shoulders.count == 2 ? 0.93 : 0.57) * (0.52 + 0.48 * carving)
                for step in 0...8 {
                    guard occupied(x, y - step) else { break }
                    let t = Float(step) / 9
                    let taper = strength * (1 - t * t * (3 - 2 * t))
                    let vertex = (y + 1 - step) * pitch + x
                    weights[vertex] = max(weights[vertex], taper)
                    weights[vertex + 1] = max(weights[vertex + 1], taper)
                }
            }
        }
        return weights
    }

    public func isNearPassage(x: Float, y: Float, padding: Float = 0) -> Bool {
        passages.contains { $0.contains(x: x, y: y, padding: padding) }
    }

    public func hasExcavatedRoof(x: Int, above footY: Int) -> Bool {
        guard !tunnelLips.isEmpty, (0...width).contains(x) else { return false }
        return (3...13).contains { rise in
            let row = footY - rise
            return (0...height).contains(row) && tunnelLips[row * (width + 1) + x] > 0.4
        }
    }

    private func uncutRelief(_ x: Int, _ y: Int) -> Float {
        guard occupied(x, y), occupied(x - 1, y), occupied(x - 1, y - 1),
              occupied(x, y - 1) else { return 0 }
        let shape = Self.noise(x, y, span: 24, seed: 13) * 5.5
            + Self.noise(x, y, span: 9, seed: 121) * 2.4
            + Self.noise(x, y, span: 4, seed: 92) * 0.65
        let carving = carvingStrength(x, y)
        guard carving > 0 else { return 0 }
        var clearance: Float = 0
        for step in 1...4 {
            guard occupied(x - 1 - step, y - 1), occupied(x + step, y), occupied(x, y - 1 - step),
                  occupied(x - 1, y + step) else { break }
            clearance += 1
        }
        let fraction = (clearance + 0.68) / 4.68
        let cushion = fraction * fraction * (3 - 2 * fraction)
        let fingerMarks = 1.35 * Self.noise(x, y, span: 6, seed: 98)
        return (1.15 + shape * 1.26 + fingerMarks) * cushion * (0.54 + 0.46 * carving)
    }

    private struct Profile {
        let front: SIMD3<Float>
        let back: Float
        let inward: SIMD2<Float>
        let width: Float
        let sculpted: Bool
        let shelf: Bool
        let reliefBias: Float
        let shaft: DioramaTerrainColumn.Sample?
        var exteriorFlare: SIMD2<Float> = .zero

        func point(depth: Float, taper: Float) -> SIMD3<Float> {
            var shift = inward * width * taper
            if shelf {
                let t = min(1, max(0, (depth - 0.16) / 0.38))
                shift.y *= 0.15 + 0.85 * t * t * (3 - 2 * t)
            }
            // Felled rocks bulge in the middle of the rim and narrow at the rear.
            // The gameplay-facing cap never moves, so exposed or cut pixels stay honest.
            let flareRing = sin(.pi * depth * 0.83)
            shift += exteriorFlare * flareRing
            let sweep = width * taper * depth * (1 - depth)
            let variedDepth = depth + reliefBias * depth * (1 - depth)
            return front + [shift.x - inward.y * sweep * reliefBias,
                            shift.y + inward.x * sweep * reliefBias,
                            (back - front.z) * variedDepth]
        }
    }

    private func isRigidArtworkVertex(_ x: Int, _ y: Int) -> Bool {
        guard hasRigidArtwork else { return false }
        return [(x - 1, y - 1), (x, y - 1), (x - 1, y), (x, y)].contains {
            occupied($0.0, $0.1) && kind($0.0, $0.1).isRigidPlanarTerrain
        }
    }

    /// Details are shaped from their actual surviving pixels, not the rock's
    /// full depth or a duplicate stand-in. Mixed vertices join the rock normally.
    private func authoredDetailVertex(_ x: Int, _ y: Int) -> DioramaMaterial? {
        guard hasAuthoredDetails else { return nil }
        var detail: DioramaMaterial?
        for (cx, cy) in [(x - 1, y - 1), (x, y - 1), (x - 1, y), (x, y)] where occupied(cx, cy) {
            let kind = kind(cx, cy)
            guard kind.isAuthoredDetail else { return nil }
            if let previous = detail, previous != kind {
                if (previous == .logArtwork || previous == .logLashing)
                    && (kind == .logArtwork || kind == .logLashing) {
                    detail = .logArtwork
                    continue
                }
                guard ([.wellRoof, .wellPost, .wellBody] as [DioramaMaterial]).contains(previous),
                      ([.wellRoof, .wellPost, .wellBody] as [DioramaMaterial]).contains(kind) else { return nil }
                if previous == .wellBody || (previous == .wellRoof && kind == .wellPost) { continue }
            }
            detail = kind
        }
        return detail
    }

    private func wellProfile(_ x: Int, _ y: Int, kind: DioramaMaterial) -> SIMD2<Float>? {
        guard kind == .wellBody || kind == .wellRoof else { return nil }
        // Measure the surviving stone or tiles along this source row. The two
        // caps meet at each shoulder instead of leaving a vertical slab edge.
        let row: Int
        if occupied(x, y), self.kind(x, y) == kind { row = y }
        else if occupied(x - 1, y), self.kind(x - 1, y) == kind { row = y }
        else { row = y - 1 }
        var left = x, right = x
        while left > x - 14, occupied(left - 1, row), self.kind(left - 1, row) == kind { left -= 1 }
        while right < x + 14, occupied(right, row), self.kind(right, row) == kind { right += 1 }
        let width = Float(max(1, right - left))
        let radius = width * 0.5
        let across = (Float(x - left) - radius) / radius
        let arch = sqrt(max(0, 1 - across * across))
        let halfDepth = radius * (kind == .wellBody ? 0.95 : 0.64)
        return [-halfDepth + halfDepth * arch, -halfDepth - halfDepth * arch]
    }

    /// Convex and concave right-angle turns are softened in the display mesh,
    /// never the collision raster. Keep diagonal joins at the exact shared
    /// vertex and never shift a vertex shared with rock or player construction.
    private func roundedDetailOffset(_ filled: [Int], material: DioramaMaterial) -> SIMD2<Float> {
        guard material.roundsAuthoredOutline else { return .zero }
        let count = filled.reduce(0, +)
        let corners: [SIMD2<Float>] = [[-1, -1], [1, -1], [-1, 1], [1, 1]]
        if count == 1, let corner = filled.firstIndex(of: 1) {
            return corners[corner] * (material == .logArtwork ? 0.39 : 0.29)
        }
        if count == 3, let corner = filled.firstIndex(of: 0) {
            return corners[corner] * (material == .logArtwork ? 0.17 : 0.21)
        }
        return .zero
    }

    private func logShoulder(_ x: Int, _ y: Int) -> Float {
        var occupiedCount = 0
        for row in (y - 2)...(y + 1) {
            for column in (x - 2)...(x + 1) where occupied(column, row) && kind(column, row) == .logArtwork {
                occupiedCount += 1
            }
        }
        return Float(occupiedCount) / 16
    }

    private func detailRadius(_ x: Int, _ y: Int, material: DioramaMaterial) -> Float {
        var clearance: Float = 0
        for step in 0...2 {
            let fits = [(x - 1 - step, y - 1), (x + step, y), (x - 1, y - 1 - step), (x, y + step)]
                .allSatisfy { occupied($0.0, $0.1) && kind($0.0, $0.1) == material }
            guard fits else { break }
            clearance += 1
        }
        let curl = Self.noise(x, y, span: 10, seed: 202) * 0.12
        return 0.25 + clearance * (material == .boneArtwork ? 0.66 : 0.52) + curl
    }

    private func profile(_ x: Int, _ y: Int) -> Profile {
        let cells = [(x - 1, y - 1), (x, y - 1), (x - 1, y), (x, y)]
        let filled = cells.map { occupied($0.0, $0.1) ? 1 : 0 }
        let samples = cells.indices.filter { filled[$0] != 0 }
        let depths = samples.map { depth(cells[$0].0, cells[$0].1) }
        let strength = carvingStrength(x, y)
        var front = SIMD3(Float(x), Float(y), relief(x, y))
        if isRigidArtworkVertex(x, y) {
            if let shaft = shaft(atX: x, y: y) {
                // The round, fluted portion meets the unchanged planar collars
                // and caps. The same authored cells still drive both surfaces.
                let back = -9 + (shaft.back + 9) * shaft.blend
                return .init(front: front, back: back, inward: .zero, width: 0, sculpted: true,
                             shelf: false, reliefBias: 0, shaft: shaft)
            }
            let hasMasonry = samples.contains { kind(cells[$0].0, cells[$0].1) == .masonry }
            let hasOtherRigid = samples.contains {
                let kind = kind(cells[$0].0, cells[$0].1)
                return kind.isRigidPlanarTerrain && kind != .masonry
            }
            let edge = SIMD2<Float>(Float(filled[1] + filled[3] - filled[0] - filled[2]),
                                    Float(filled[2] + filled[3] - filled[0] - filled[1]))
            // A uniform shallow chamfer keeps the entire authored cap planar.
            // Never deform metal. Bevel only exposed edges of cut stone.
            let bevel = hasMasonry && !hasOtherRigid && edge != .zero
            return .init(front: front, back: -9, inward: bevel ? simd_normalize(edge) : .zero,
                         width: bevel ? 0.54 : 0, sculpted: false, shelf: false, reliefBias: 0, shaft: nil)
        }
        if let detail = authoredDetailVertex(x, y) {
            let offset = roundedDetailOffset(filled, material: detail)
            front.x += offset.x
            front.y += offset.y
            if detail == .logArtwork || detail == .logLashing {
                let direction = SIMD2<Float>(Float(filled[1] + filled[3] - filled[0] - filled[2]),
                                              Float(filled[2] + filled[3] - filled[0] - filled[1]))
                let inward = direction == .zero ? .zero : simd_normalize(direction)
                let isLog = detail == .logArtwork
                return .init(front: front, back: isLog ? -6.6 : -2.1, inward: inward,
                             width: inward == .zero ? 0 : isLog ? 0.43 : 0.14, sculpted: true,
                             shelf: false, reliefBias: isLog ? 0.12 : 0, shaft: nil)
            }
            if let curve = wellProfile(x, y, kind: detail) {
                return .init(front: front, back: curve.y, inward: .zero, width: 0, sculpted: true,
                             shelf: false, reliefBias: 0, shaft: nil)
            }
            if detail == .signArtwork || detail == .crossArtwork || detail == .markerArtwork || detail == .wellPost {
                let back: Float = detail == .wellPost ? -3.6 : detail == .markerArtwork ? -2.8 : -1.2
                return .init(front: front, back: back, inward: .zero, width: 0, sculpted: false,
                             shelf: false, reliefBias: 0, shaft: nil)
            }
            let gx = filled[1] + filled[3] - filled[0] - filled[2]
            let gy = filled[2] + filled[3] - filled[0] - filled[1]
            let direction = SIMD2<Float>(Float(gx), Float(gy))
            let radial = detailRadius(x, y, material: detail)
            let inward = direction == .zero ? .zero : simd_normalize(direction)
            return .init(front: front, back: -radial * 0.84 - 0.34, inward: inward,
                         width: direction == .zero ? 0 : 0.20 + radial * 0.32,
                         sculpted: true, shelf: false, reliefBias: 0.13, shaft: nil)
        }
        let naturalBack = depths.isEmpty ? -5 : depths.reduce(0, +) / Float(depths.count)
        let taper = roofWeight(x, y)
        let narrowedBack = naturalBack + (-10.8 - naturalBack) * taper
        let naturalEnd = min(narrowedBack, front.z - 3)
        if let shaft = shaft(atX: x, y: y) {
            // The tangent shoulders close the cylinder; authored source coordinates stay exact.
            let back = shaft.blend == 1 ? shaft.back : naturalEnd + (shaft.back - naturalEnd) * shaft.blend
            return .init(front: front, back: back, inward: .zero, width: 0, sculpted: true,
                         shelf: false, reliefBias: 0, shaft: shaft)
        }
        // Keep roots and leaves attached to the source silhouette without giving them rock depth.
        let plant = vegetationProfile(cells, filled: filled)
        let leafBack = front.z - plant.thickness
        let back = naturalEnd + (leafBack - naturalEnd) * plant.weight
        let dx = filled[1] + filled[3] - filled[0] - filled[2]
        let dy = filled[2] + filled[3] - filled[0] - filled[1]
        guard strength > 0, samples.count < 4, dx != 0 || dy != 0 else {
            return .init(front: front, back: back, inward: .zero, width: 0, sculpted: strength > 0, shelf: false, reliefBias: 0, shaft: nil)
        }
        let sx = dx.signum(), sy = dy.signum()
        var reach = 1
        for distance in 1...5 {
            guard samples.allSatisfy({ occupied(cells[$0].0 + sx * distance, cells[$0].1 + sy * distance) })
            else { break }
            reach += 1
        }
        let weathering = Self.noise(x, y, span: 12, seed: 77)
        let rockWidth = Float(reach) * (0.31 + weathering * 0.20) * strength
        let width = rockWidth + (min(0.48, plant.thickness * 0.24) - rockWidth) * plant.weight
        let shelf = dy > 0 && !occupied(x, y - 3) && !occupied(x - 1, y - 3)
        let flare = exteriorFlare(x: x, y: y, reach: reach, strength: strength, plant: plant.weight)
        return .init(front: front, back: back - simd_length(flare) * 0.38,
                     inward: simd_normalize(SIMD2(Float(sx), Float(sy))),
                     width: width, sculpted: true, shelf: shelf, reliefBias: (weathering - 0.5) * strength,
                     shaft: nil, exteriorFlare: flare)
    }

    private func exteriorFlare(x: Int, y: Int, reach: Int, strength: Float, plant: Float) -> SIMD2<Float> {
        guard reach >= 3, plant < 0.45, !exterior.isEmpty else { return .zero }
        let edge = SIMD2<Float>((x == width && exterior.contains(.right) ? 1 : 0)
                                - (x == 0 && exterior.contains(.left) ? 1 : 0),
                                y == 0 && exterior.contains(.top) ? -1 : 0)
        guard edge != .zero, !isNearPassage(x: Float(x), y: Float(y), padding: 6) else { return .zero }
        for (cx, cy) in [(x - 1, y - 1), (x, y - 1), (x - 1, y), (x, y)] where occupied(cx, cy) {
            guard kind(cx, cy).canWeatherExterior else { return .zero }
        }
        // Respect the plinth and keep thin growth, new cuts and mechanical pieces crisp.
        let base = min(1, Float(max(0, height - y)) / 18)
        let rock = min(1, Float(reach - 2) / 3)
        let broad = Self.noise(x, y, span: 25, seed: 987)
        let seams = Self.noise(x, y, span: 9, seed: 118)
        let chips = Self.noise(x, y, span: 4, seed: 236)
        let erosion = pow(broad, 1.7) * 18 + seams * 4.5 + chips * 1.5
        return simd_normalize(edge) * (erosion * base * rock * strength)
    }

    private func vegetationProfile(_ cells: [(Int, Int)], filled: [Int]) -> (weight: Float, thickness: Float) {
        guard !vegetation.isEmpty, !authoredSolid.isEmpty else { return (0, 0) }
        var thickness: Float = 0
        var plants: Float = 0
        var neighbours: Float = 0
        for (offset, cell) in cells.enumerated() {
            let (column, row) = cell
            guard (0..<width).contains(column), (0..<height).contains(row) else { continue }
            let index = row * width + column
            // Fresh cuts and newly built/icy terrain retain their original
            // mechanics-specific mesh, and restoring source pixels restores the taper.
            if (authoredSolid[index] != 0) != (filled[offset] != 0) { return (0, 0) }
            guard filled[offset] != 0 else { continue }
            let material = kind(column, row)
            guard material == .artwork || material == .artworkRock || material == .turf || material == .earth || material == .strata
            else { return (0, 0) }
            neighbours += 1
            let value = vegetation[index]
            if value.isFinite, value > 0 {
                plants += 1
                thickness += min(value, 5)
            }
        }
        guard plants > 0 else { return (0, 0) }
        let blend = plants / neighbours
        return (blend * blend, thickness / plants)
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
        let band = y + Int(6 * sin(Float(x) * 0.023) + 2 * sin(Float(x) * 0.078))
        return (18...23).contains(band % 36) ? .strata : .earth
    }

    private func mesh(for chunk: DioramaChunkID) -> DioramaChunk {
        let startX = chunk.x * Self.chunkSize, startY = chunk.y * Self.chunkSize
        let endX = min(startX + Self.chunkSize, width), endY = min(startY + Self.chunkSize, height)
        guard startX < endX, startY < endY else {
            return .init(faces: [], frontCellCount: 0, normals: [:], edges: [])
        }
        var faces: [DioramaFace] = []
        var normals: [SIMD3<Float>: SIMD3<Float>] = [:]
        var edges: [DioramaEdge] = []
        var count = 0
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                  _ material: DioramaMaterial, _ surface: DioramaSurface, freshCut: Bool = false,
                  shaft: DioramaTerrainColumn? = nil) {
            faces.append(.init(a: a, b: b, c: c, d: d, material: material, surface: surface,
                               freshCut: freshCut, shaft: shaft))
        }
        let pitch = endX - startX + 1
        let layers: [(depth: Float, taper: Float, light: Float)] = [
            (0.16, 0.48, 0.55), (0.43, 1.00, 0.02), (0.73, 0.83, -0.46), (1, 0.34, -0.80)
        ]
        var profiles: [Profile] = []
        for y in startY...endY {
            for x in startX...endX {
                let shape = profile(x, y)
                profiles.append(shape)
                guard shape.sculpted else { continue }
                let direction = shape.inward
                let gx = (relief(x + 1, y) - relief(x - 1, y)) * 0.5 + direction.x * 0.30
                let gy = (relief(x, y + 1) - relief(x, y - 1)) * 0.5 + direction.y * 0.30
                let natural = simd_normalize(SIMD3(-gx, -gy, 1))
                if let sample = shape.shaft {
                    normals[shape.front] = simd_normalize(natural * (1 - sample.blend) + sample.frontNormal * sample.blend)
                    let rear = shape.point(depth: 1, taper: 0.34)
                    normals[rear] = sample.blend == 1 ? sample.backNormal
                        : simd_normalize(SIMD3(0, 0, -(1 - sample.blend)) + sample.backNormal * sample.blend)
                } else {
                    normals[shape.front] = natural
                }
                if direction != .zero {
                    for layer in layers {
                        let vertex = shape.point(depth: layer.depth, taper: layer.taper)
                        normals[vertex] = simd_normalize(SIMD3(-direction.x, -direction.y, layer.light))
                    }
                }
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
                if !material.roundsAuthoredOutline,
                   [profiles[i + 1], profiles[i + pitch], profiles[i + pitch + 1]].allSatisfy({ $0.front.z == front }) {
                    repeat { x += 1 } while x < endX && occupied(x, y) && kind(x, y) == material
                        && profiles[i + x - origin + 1].front.z == front
                        && profiles[i + x - origin + pitch + 1].front.z == front
                } else { x += 1 }
                let final = i + x - origin
                count += x - origin
                let corners = [profiles[i], profiles[final], profiles[final + pitch], profiles[i + pitch]]
                let shaft = corners[0].shaft?.shaft
                let wrap = (shaft?.flutes ?? 0) > 0 && corners.allSatisfy { $0.shaft?.shaft == shaft } ? shaft : nil
                quad(corners[0].front, corners[1].front, corners[2].front,
                     corners[3].front, material, .front, shaft: wrap)
            }
            for x in startX..<endX where occupied(x, y) {
                let i = (y - startY) * pitch + x - startX
                let material = kind(x, y)
                let a = profiles[i], b = profiles[i + 1], c = profiles[i + pitch + 1], d = profiles[i + pitch]
                let sharedShaft = a.shaft?.shaft
                let wrap = [b, c, d].allSatisfy { $0.shaft?.shaft == sharedShaft } ? sharedShaft : nil
                quad(b.point(depth: 1, taper: 0.34), a.point(depth: 1, taper: 0.34), d.point(depth: 1, taper: 0.34),
                     c.point(depth: 1, taper: 0.34), material, .rear, shaft: wrap)
                func edge(_ first: Profile, _ end: Profile, _ side: DioramaEdge.Side) {
                    edges.append(.init(x: x, y: y, side: side, material: material, depth: -(first.back + end.back) * 0.5))
                    let cutNeighbour: SIMD2<Int> = switch side {
                    case .left: [-1, 0]
                    case .right: [1, 0]
                    case .top: [0, -1]
                    case .bottom: [0, 1]
                    }
                    let freshCut = material.carvingStrength > 0
                        && excavated(x + cutNeighbour.x, y + cutNeighbour.y)
                    var previousA = first.front, previousB = end.front
                    let smooth = first.width > 0 || end.width > 0
                    let chamfer: [(depth: Float, taper: Float, light: Float)] =
                        [(0.065, 1, 0), (0.935, 1, 0), (1, 0.34, 0)]
                    let rings = material == .masonry && smooth ? chamfer : layers
                    for layer in rings where smooth || layer.depth == 1 {
                        let pointA = first.point(depth: layer.depth, taper: layer.taper)
                        let pointB = end.point(depth: layer.depth, taper: layer.taper)
                        if previousA != pointA || previousB != pointB {
                            let shaft = first.shaft?.shaft == end.shaft?.shaft ? first.shaft?.shaft : nil
                            quad(previousA, previousB, pointB, pointA, material, .rim, freshCut: freshCut,
                                 shaft: freshCut ? nil : shaft)
                        }
                        previousA = pointA
                        previousB = pointB
                    }
                }
                if !occupied(x - 1, y) { edge(a, d, .left) }
                if !occupied(x + 1, y) { edge(c, b, .right) }
                if !occupied(x, y - 1) { edge(b, a, .top) }
                if !occupied(x, y + 1) { edge(d, c, .bottom) }
            }
        }
        return .init(faces: faces, frontCellCount: count, normals: normals, edges: edges)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
