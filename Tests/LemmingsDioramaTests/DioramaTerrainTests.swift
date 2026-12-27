import XCTest
@testable import LemmingsDiorama

final class DioramaTerrainTests: XCTestCase {
    func testAuthoredShaftIsCylindricalWithClosedShouldersAndWrappedSides() throws {
        let width = 32
        let original: [UInt8] = (0..<(width * width)).map { (8..<24).contains($0 % width) ? 1 : 0 }
        let artwork = Array(repeating: DioramaMaterial.artwork, count: original.count)
        let shaft = DioramaTerrainColumn(columns: 8...24, rows: 4...28)
        var terrain = DioramaTerrain()
        let mesh = try XCTUnwrap(terrain.update(width: width, height: width, solid: original, material: artwork,
            authoredSolid: original, columns: [shaft]).values.first)
        let centreRear = SIMD3<Float>(16, 14, -16)
        let centreFront = SIMD3<Float>(16, 14, 0)
        let leftShoulder = SIMD3<Float>(8, 14, -8)
        let rightShoulder = SIMD3<Float>(24, 14, -8)
        XCTAssertEqual(mesh.normals[centreFront], SIMD3(0, 0, 1))
        XCTAssertEqual(mesh.normals[centreRear], SIMD3(0, 0, -1))
        XCTAssertEqual(mesh.normals[leftShoulder], SIMD3(-1, 0, 0))
        XCTAssertEqual(mesh.normals[rightShoulder], SIMD3(1, 0, 0))
        let rear = mesh.faces.filter { $0.surface == .rear && $0.shaft == shaft }
        let rearVertices: [SIMD3<Float>] = rear.flatMap { face in
            [face.a, face.b, face.c, face.d]
        }
        let vertices = rearVertices.filter { point in
            point.y == Float(14) || point.y == Float(19)
        }
        XCTAssertGreaterThan(vertices.count, 20)
        for point in vertices {
            let dx = point.x - shaft.axisX, dz = point.z + shaft.radius
            XCTAssertEqual(dx * dx + dz * dz, shaft.radius * shaft.radius, accuracy: 0.002)
        }
        XCTAssertEqual(shaft.wrapCoordinate(at: rightShoulder).x, 0.25, accuracy: 0.001)
        XCTAssertEqual(shaft.wrapCoordinate(at: centreRear).x, 0.5, accuracy: 0.001)
        XCTAssertEqual(shaft.wrapCoordinate(at: leftShoulder).x, 0.75, accuracy: 0.001)
        XCTAssertFalse(mesh.faces.contains { $0.surface == .rim && [$0.a, $0.b, $0.c, $0.d].allSatisfy {
            $0.x == 8 && $0.y >= 14 && $0.y <= 19
        } }, "tangent shoulders must not keep their old box-like vertical rim")
    }

    func testTribesShaftRecognitionUsesSourceTileAndOpenSilhouette() throws {
        let width = 64, height = 48
        var solid = [UInt8](repeating: 0, count: width * height)
        var ids = [UInt16](repeating: 0, count: width / 16 * (height / 8))
        for y in 0..<height {
            ids[y / 8 * 4 + 1] = 159
            ids[y / 8 * 4 + 3] = 97 // equally rectangular but stone, not a shaft
            for x in 16..<32 { solid[y * width + x] = 1 }
            for x in 48..<64 { solid[y * width + x] = 1 }
            if (16..<24).contains(y) { for x in 0..<16 { solid[y * width + x] = 1 } }
        }
        let shafts = DioramaTerrainColumn.recognizeClassicTribes(tiles: ids, width: width, height: height, solid: solid)
        XCTAssertEqual(shafts.map(\.columns), [16...32, 16...32])
        XCTAssertEqual(shafts.map(\.rows), [0...16, 24...48])
        XCTAssertTrue(shafts.allSatisfy { $0.flutes == 8 && $0.isSourceProfiled })
        XCTAssertEqual(DioramaTerrainColumn.classicTribesMaterial(tile: 97), .masonry)
        for tile: UInt16 in [10, 63, 66, 80, 97, 124, 138, 148, 159, 217] {
            XCTAssertEqual(DioramaTerrainColumn.classicTribesMaterial(tile: tile), .masonry)
        }
        XCTAssertNil(DioramaTerrainColumn.classicTribesMaterial(tile: 0))
    }

    func testFlutesAreGeometryAndWrappingDoesNotCrossTextureSeam() throws {
        let size = 32
        let mask: [UInt8] = (0..<(size * size)).map { (8..<24).contains($0 % size) ? 1 : 0 }
        let masonry = try XCTUnwrap(DioramaTerrainColumn.classicTribesMaterial(tile: 159))
        let materials = mask.map { _ in masonry }
        let shaft = DioramaTerrainColumn(columns: 8...24, rows: 2...29, flutes: 8)
        var terrain = DioramaTerrain()
        let mesh = try XCTUnwrap(terrain.update(width: size, height: size, solid: mask,
            material: materials, authoredSolid: mask, columns: [shaft]).values.first)
        let row: Float = 16
        let front = mesh.faces.filter { $0.surface == .front && $0.shaft == shaft }
        let points = front.flatMap { [$0.a, $0.b, $0.c, $0.d] }.filter { $0.y == row }
        let groove = try XCTUnwrap(points.first { $0.x == 16 })
        let ridge = try XCTUnwrap(points.first { $0.x == 19 })
        XCTAssertLessThan(groove.z, -0.9)
        XCTAssertGreaterThan(ridge.z, groove.z + 0.3)
        XCTAssertNotNil(mesh.normals[groove])
        let rear = mesh.faces.filter { $0.surface == .rear && $0.shaft == shaft }
        let rearAtSeam = try XCTUnwrap(rear.first { face in
            let all = [face.a, face.b, face.c, face.d]
            return all.contains { $0.x == 16 } && all.contains { $0.x == 17 } && all.contains { $0.y == row }
        })
        let uv = shaft.wrappedFace([rearAtSeam.a, rearAtSeam.b, rearAtSeam.c, rearAtSeam.d]).map(\.x)
        let minU = try XCTUnwrap(uv.min())
        let maxU = try XCTUnwrap(uv.max())
        XCTAssertLessThan(maxU - minU, 0.15, "Do not interpolate through a full revolution at the seam")
        XCTAssertEqual(mesh.frontCellCount, mask.filter { $0 != 0 }.count)
    }

    func testSourceCollarShapeAndLumaResidualNeverDeformAdjoiningStone() throws {
        let width = 64, height = 40
        var mask = [UInt8](repeating: 0, count: width * height)
        var tiles = [UInt16](repeating: 0, count: width / 16 * (height / 8))
        for y in 0..<height {
            for x in 16..<32 { mask[y * width + x] = 1 }
            tiles[(y / 8) * 4 + 1] = 159
            if y < 8 {
                let rise = min(4, y)
                for x in (10 + rise)..<(38 - rise) { mask[y * width + x] = 1 }
                for tile in 0...2 { tiles[(y / 8) * 4 + tile] = 124 }
            }
            if y >= 32 {
                for x in 3..<53 { mask[y * width + x] = 1 }
                for tile in 0...3 { tiles[(y / 8) * 4 + tile] = 97 }
            }
        }
        let sections = DioramaTerrainColumn.recognizeClassicTribes(tiles: tiles, width: width, height: height, solid: mask)
        let shaft = try XCTUnwrap(sections.first)
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(shaft.rows, 0...32)
        XCTAssertTrue(shaft.isSourceProfiled)
        var terrain = DioramaTerrain()
        let material = mask.map { _ in DioramaMaterial.masonry }
        let flat = mask.map { $0 == 0 ? UInt8(0) : 128 }
        let base = terrain.update(width: width, height: height, solid: mask, material: material,
                                  authoredSolid: mask, columns: sections, architectureLight: flat)
        let four = terrain.frontDepth(x: 24, y: 4)
        XCTAssertEqual(terrain.frontDepth(x: 24, y: 37), 0)
        let fittedVertices: [SIMD3<Float>] = base.values.flatMap(\.faces).filter {
            $0.shaft?.isSourceProfiled == true && $0.surface == .front
        }.flatMap { [$0.a, $0.b, $0.c, $0.d] }
        XCTAssertTrue(fittedVertices.contains { $0.x < 16 && $0.y < 8 })
        let cap = base.values.flatMap(\.faces).filter { $0.shaft?.isSourceProfiled == true }
        let capPoints: [SIMD3<Float>] = cap.flatMap { [$0.a, $0.b, $0.c, $0.d] }.filter { $0.y <= 8 }
        XCTAssertTrue(capPoints.contains { $0.x == 10 && $0.y == 1 && $0.z < -4 },
                      "The stair vertex must remain profiled from the wider incident row")
        XCTAssertTrue(capPoints.contains { $0.y == 0 && $0.z < -9 },
                      "An exposed source-top capital must not collapse into the planar slab")
        XCTAssertTrue(capPoints.allSatisfy { $0.z >= -21.61 },
                      "The capital width must not determine equivalent spherical depth")
        var lit = flat
        for y in 0..<8 { for x in 23...25 { lit[y * width + x] = 235 } }
        _ = terrain.update(width: width, height: height, solid: mask, material: material,
                           authoredSolid: mask, columns: sections, architectureLight: lit)
        let delta = terrain.frontDepth(x: 24, y: 4) - four
        XCTAssertGreaterThan(delta, 0)
        XCTAssertLessThanOrEqual(delta, 0.601)
        XCTAssertEqual(terrain.frontDepth(x: 24, y: 37), 0)
    }

    func testOriginalArtworkPillarReliefDoesNotChangeTerrainOrHideNewCuts() throws {
        let size = 32
        let original: [UInt8] = (0..<(size * size)).map { i in (8..<24).contains(i % size) ? 1 : 0 }
        let artwork = Array(repeating: DioramaMaterial.artwork, count: original.count)
        let columns: [DioramaTerrainColumn] = [.init(columns: 8...24, rows: 4...28)]
        var rounded = DioramaTerrain()
        var unmodified = DioramaTerrain()
        let baseline = try XCTUnwrap(unmodified.update(width: size, height: size, solid: original,
            material: artwork, authoredSolid: original).values.first)
        let mesh = try XCTUnwrap(rounded.update(width: size, height: size, solid: original,
            material: artwork, authoredSolid: original, columns: columns).values.first)
        // Rounded fronts can split the same cell span into more triangles. Coverage, not tessellation, must match.
        func coverage(_ chunk: DioramaChunk) -> Set<Int> {
            Set(chunk.faces.filter { $0.surface == .front }.flatMap { face in
                (Int(face.a.y)..<Int(face.d.y)).flatMap { row in
                    (Int(face.a.x)..<Int(face.b.x)).map { row * size + $0 }
                }
            })
        }
        XCTAssertEqual(mesh.frontCellCount, baseline.frontCellCount)
        XCTAssertEqual(coverage(mesh), coverage(baseline))
        XCTAssertEqual(rounded.frontDepth(x: 16, y: 12), 0, accuracy: 0.01)
        XCTAssertEqual(rounded.frontDepth(x: 8, y: 12), -8, accuracy: 0.01)
        XCTAssertEqual(rounded.frontDepth(x: 20, y: 12), rounded.frontDepth(x: 12, y: 12), accuracy: 0.01)
        XCTAssertEqual(rounded.frontDepth(x: 16, y: 4), unmodified.frontDepth(x: 16, y: 4), accuracy: 0.01)
        XCTAssertTrue(rounded.update(width: size, height: size, solid: original, material: artwork,
            authoredSolid: original, columns: columns).isEmpty)

        var cut = original
        cut[12 * size + 16] = 0
        _ = unmodified.update(width: size, height: size, solid: cut, material: artwork, authoredSolid: original)
        let edited = try XCTUnwrap(rounded.update(width: size, height: size, solid: cut,
            material: artwork, authoredSolid: original, columns: columns).values.first)
        XCTAssertEqual(edited.frontCellCount, mesh.frontCellCount - 1)
        XCTAssertFalse(edited.faces.contains { $0.isFrontOf(x: 16, y: 12) })
        XCTAssertEqual(rounded.frontDepth(x: 16, y: 12), unmodified.frontDepth(x: 16, y: 12), accuracy: 0.01)
        _ = rounded.update(width: size, height: size, solid: original, material: artwork,
            authoredSolid: original, columns: columns)
        XCTAssertEqual(rounded.frontDepth(x: 16, y: 12), 0, accuracy: 0.01)
    }

    func testTunnelLipTracksTheRealCutAndRestoresOnRewind() throws {
        let width = 32, height = 24
        let original = Array(repeating: UInt8(1), count: width * height)
        let stone = Array(repeating: DioramaMaterial.charcoal, count: original.count)
        var solid = original
        for y in 9..<18 {
            for x in 6..<18 { solid[y * width + x] = 0 }
        }
        var terrain = DioramaTerrain()
        _ = terrain.update(width: width, height: height, solid: original, material: stone, authoredSolid: original)
        let closedRoof = terrain.frontDepth(x: 12, y: 9)
        let untouchedWall = terrain.frontDepth(x: 21, y: 9)
        let chunks = terrain.update(width: width, height: height, solid: solid, material: stone, authoredSolid: original)
        let slice = try XCTUnwrap(chunks.values.first)
        XCTAssertEqual(slice.frontCellCount, solid.filter { $0 != 0 }.count)
        XCTAssertEqual(terrain.frontDepth(x: 12, y: 9), -11, accuracy: 0.001)
        XCTAssertEqual(terrain.frontDepth(x: 21, y: 9), untouchedWall, accuracy: 0.001)
        XCTAssertEqual(terrain.frontDepth(x: 12, y: 18), 0, accuracy: 0.001)
        XCTAssertFalse(slice.faces.contains { $0.isFrontOf(x: 12, y: 12) })
        XCTAssertTrue(slice.faces.contains { $0.isFrontOf(x: 18, y: 12) })
        XCTAssertTrue(slice.faces.contains { $0.freshCut && $0.surface == .rim })
        let rewound = terrain.update(width: width, height: height, solid: original, material: stone, authoredSolid: original)
        XCTAssertEqual(terrain.frontDepth(x: 12, y: 9), closedRoof, accuracy: 0.001)
        XCTAssertFalse(rewound.values.flatMap(\.faces).contains(where: \.freshCut))
    }

    func testPassageRecessKeepsPlayableCellsAndFloor() {
        var terrain = DioramaTerrain()
        let size = 32
        let solid = Array(repeating: UInt8(1), count: size * size)
        let original = terrain.update(width: size, height: size, solid: solid)
        let farFront = terrain.frontDepth(x: 5, y: 7)
        let floorFront = terrain.frontDepth(x: 16, y: 22)
        let passage = DioramaPassageClearance(columns: 12...20, rows: 4...19, back: -24)
        let recessed = terrain.update(width: size, height: size, solid: solid, passages: [passage])

        XCTAssertEqual(original.values.map(\.frontCellCount), recessed.values.map(\.frontCellCount))
        XCTAssertEqual(terrain.frontDepth(x: 16, y: 11), -24, accuracy: 0.001)
        XCTAssertEqual(terrain.frontDepth(x: 5, y: 7), farFront, accuracy: 0.001)
        XCTAssertEqual(terrain.frontDepth(x: 16, y: 22), floorFront, accuracy: 0.001)
        XCTAssertTrue(recessed.values.flatMap(\.faces).contains { $0.surface == .rear && $0.a.z <= -27 })
        XCTAssertTrue(terrain.update(width: size, height: size, solid: solid, passages: [passage]).isEmpty)
    }

    func testHangingRockTapersBehindItsAuthoredSilhouette() throws {
        var terrain = DioramaTerrain()
        let size = 32
        let solid: [UInt8] = (0..<(size * size)).map { index in
            let x = index % size, y = index / size
            return ((2...29).contains(x) && (2...6).contains(y))
                || ((12...16).contains(x) && (7...14).contains(y))
                || ((2...29).contains(x) && (26...30).contains(y)) ? 1 : 0
        }
        for rock: DioramaMaterial in [.earth, .marble, .charcoal, .plaster] {
            let chunks = terrain.update(width: size, height: size, solid: solid,
                                        material: Array(repeating: rock, count: solid.count))
            let mesh = try XCTUnwrap(chunks.values.first)
            XCTAssertEqual(mesh.frontCellCount, solid.filter { $0 != 0 }.count)
            XCTAssertTrue(mesh.faces.contains { $0.isFrontOf(x: 14, y: 14) })
            XCTAssertFalse(mesh.faces.contains { $0.isFrontOf(x: 14, y: 15) })
            XCTAssertLessThan(terrain.frontDepth(x: 14, y: 15), -3, "\(rock)")
            XCTAssertEqual(terrain.frontDepth(x: 14, y: 26), 0, accuracy: 0.001)
            XCTAssertTrue(mesh.faces.contains {
                $0.surface == .rim && $0.a.x == 14 && $0.a.y == 26
                    && $0.d.z < -1 && $0.d.y < 26.45
            }, "\(rock)")
        }
    }

    func testPlinthSeatsUnderTheLowestAuthoredCellInTheSection() {
        var solid = Array(repeating: UInt8(0), count: 48)
        solid[2 * 8 + 2] = 1
        solid[4 * 8 + 3] = 1
        solid[5 * 8 + 7] = 1
        XCTAssertEqual(DioramaTerrain.supportRow(solid: solid, width: 8, columns: 1..<5, rows: 1..<6), 4)
        XCTAssertEqual(DioramaTerrain.supportRow(solid: solid, width: 8, columns: 5..<6, rows: 1..<6), 5)
    }

    func testOnlySuspendedLargeTerrainGetsAMount() throws {
        let width = 90, height = 100
        let solid: [UInt8] = (0..<(width * height)).map { index in
            let x = index % width, y = index / width
            return ((12...31).contains(x) && (3...23).contains(y))
                || ((46...68).contains(x) && (63...99).contains(y))
                || ((73...75).contains(x) && (33...36).contains(y)) ? 1 : 0
        }
        let anchors = DioramaTerrain.suspendedAnchors(solid: solid, width: width, height: height)
        XCTAssertEqual(anchors.count, 1)
        let anchor = try XCTUnwrap(anchors.first)
        XCTAssertTrue((12...31).contains(anchor.x))
        XCTAssertTrue((3...23).contains(anchor.y))
        XCTAssertEqual(solid[anchor.y * width + anchor.x], 1)
    }

    func testRockHasFrontReliefWhileTheEdgesStayOnTheGamePlane() {
        let width = 13
        let frame = Array(repeating: UInt8(1), count: width * width)
        var terrain = DioramaTerrain()
        let faces = terrain.update(width: width, height: width, solid: frame).values.flatMap(\.faces)
        XCTAssertTrue(faces.contains { $0.isFrontOf(x: 6, y: 6) && $0.a.z > 0 })
        XCTAssertTrue(faces.contains { $0.isFrontOf(x: 6, y: 0) && $0.a.z == 0 })
        XCTAssertFalse(faces.contains { $0.isFrontOf(x: width, y: 6) })
    }

    func testClayBevelAndNormalsAgreeAcrossChunkEdges() throws {
        let width = 65, height = 22
        let solid = Array(repeating: UInt8(1), count: width * height)
        var terrain = DioramaTerrain()
        let chunks = terrain.update(width: width, height: height, solid: solid)
        let left = try XCTUnwrap(chunks[.init(x: 0, y: 0)])
        let right = try XCTUnwrap(chunks[.init(x: 1, y: 0)])
        let seam = SIMD3<Float>(32, 0, 0)
        XCTAssertEqual(left.normals[seam], right.normals[seam])
        XCTAssertNotNil(left.normals[seam])
        XCTAssertTrue(left.faces.contains {
            $0.surface == .rim && $0.a.z < 0 && $0.b.y > 0 && $0.b.y < 3
        })
        XCTAssertTrue(right.edges.contains { $0.side == .top && $0.x == 32 && $0.y == 0 })
        XCTAssertEqual(chunks.values.reduce(0) { $0 + $1.frontCellCount }, solid.count)
    }

    func testSourceArtworkUsesItsOriginalPixelCoordinatesAtAnyDepth() {
        let point = SIMD3<Float>(11, 9, 0)
        let displaced = SIMD3<Float>(11, 9, -14)
        func uv(_ p: SIMD3<Float>, authored: Bool) -> SIMD2<Float> {
            DioramaTerrainUV.coordinate(at: p, material: .artwork, authoredFront: authored, width: 40, height: 20)
        }
        let expected = SIMD2<Float>(Float(11) / Float(40), Float(1) - Float(9) / Float(20))
        XCTAssertEqual(uv(point, authored: true), expected)
        XCTAssertEqual(uv(point, authored: true), uv(displaced, authored: true))
        XCTAssertNotEqual(uv(point, authored: false).x, uv(displaced, authored: false).x)
        XCTAssertNotEqual(uv(point, authored: false).y, uv(displaced, authored: false).y)
    }

    func testArtworkRockIsSculptedWithoutChangingFrontCoverageOrChunkSeams() throws {
        let width = 46, height = 13
        let solid: [UInt8] = (0..<(width * height)).map { index in
            let x = index % width, y = index / width
            return (2..<44).contains(x) && (2..<11).contains(y) && !(x == 8 && y == 4) ? 1 : 0
        }
        var terrain = DioramaTerrain()
        let materials = Array(repeating: DioramaMaterial.artworkRock, count: solid.count)
        let chunks = terrain.update(width: width, height: height, solid: solid, material: materials)
        let left = try XCTUnwrap(chunks[.init(x: 0, y: 0)])
        let right = try XCTUnwrap(chunks[.init(x: 1, y: 0)])
        let faces = left.faces + right.faces
        for i in solid.indices {
            XCTAssertEqual(faces.contains { $0.isFrontOf(x: i % width, y: i / width) }, solid[i] != 0)
        }
        XCTAssertGreaterThan(terrain.frontDepth(x: 21, y: 6), 0)
        XCTAssertEqual(terrain.frontDepth(x: 21, y: 2), 0)
        let seam = SIMD3<Float>(32, 2, 0)
        XCTAssertEqual(left.normals[seam], right.normals[seam])
        let leftRim = Set(left.faces.filter { $0.surface == .rim }.flatMap { [$0.a, $0.b, $0.c, $0.d] })
        let rightRim = Set(right.faces.filter { $0.surface == .rim }.flatMap { [$0.a, $0.b, $0.c, $0.d] })
        XCTAssertTrue(leftRim.intersection(rightRim).contains { $0.z < -2 && $0.y > 2 && $0.y < 3 })
        var second = DioramaTerrain()
        XCTAssertEqual(chunks, second.update(width: width, height: height, solid: solid, material: materials))
    }

    func testRemovingTurfProducesAnExposedClayEdge() {
        let width = 13
        let solid = Array(repeating: UInt8(1), count: width * 6)
        let materials = Array(repeating: DioramaMaterial.turf, count: width)
            + Array(repeating: .earth, count: width * 5)
        var edited = solid
        var terrain = DioramaTerrain()
        _ = terrain.update(width: width, height: 6, solid: solid, material: materials)
        edited[5] = 0
        let chunks = terrain.update(width: width, height: 6, solid: edited, material: materials)
        let edges = chunks.values.flatMap(\.edges)
        XCTAssertTrue(edges.contains { $0.x == 5 && $0.y == 1 && $0.side == .top && $0.material == .earth })
        XCTAssertFalse(edges.contains { $0.x == 5 && $0.y == 0 && $0.side == .top })
    }

    func testDigExposesClayWithoutGrowingFreshTurf() {
        let width = 4
        var solid = Array(repeating: UInt8(1), count: width * width)
        let materials = Array(repeating: DioramaMaterial.turf, count: width)
            + Array(repeating: .earth, count: solid.count - width)
        var terrain = DioramaTerrain()
        _ = terrain.update(width: width, height: width, solid: solid, material: materials)
        solid[1] = 0
        let cut = terrain.update(width: width, height: width, solid: solid, material: materials)
        let exposed = cut.values.flatMap(\.faces).filter { $0.isFrontOf(x: 1, y: 1) }
        XCTAssertEqual(exposed.map(\.material), [.earth])
    }

    func testTerrainProjectionPreservesGapsAndEditsAcrossChunks() {
        let width = DioramaTerrain.chunkSize + 2
        var solid = Array(repeating: UInt8(1), count: width * 3)
        solid[4] = 0
        var terrain = DioramaTerrain()
        let initial = terrain.update(width: width, height: 3, solid: solid)
        XCTAssertEqual(initial.count, 2)
        XCTAssertEqual(initial.values.reduce(0) { $0 + $1.frontCellCount }, solid.filter { $0 != 0 }.count)
        XCTAssertTrue(initial.values.flatMap(\.faces).contains { $0.a.z < 0 })
        XCTAssertTrue(terrain.update(width: width, height: 3, solid: solid).isEmpty)

        let edge = DioramaTerrain.chunkSize - 1
        solid[edge] = 0
        let cut = terrain.update(width: width, height: 3, solid: solid)
        XCTAssertEqual(cut.count, 2)
        XCTAssertFalse(cut.values.flatMap(\.faces).contains { $0.isFrontOf(x: edge, y: 0) })
        solid[edge] = 1
        XCTAssertEqual(terrain.update(width: width, height: 3, solid: solid), initial)
    }
}
