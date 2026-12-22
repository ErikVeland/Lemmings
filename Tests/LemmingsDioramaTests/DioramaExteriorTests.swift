import XCTest
@testable import LemmingsDiorama

final class DioramaExteriorTests: XCTestCase {
    func testRockRimBreaksTrueMapSilhouetteWithoutChangingTheGameplayFace() {
        let width = 48, height = 48
        let mask = Array(repeating: UInt8(1), count: width * height)
        let artwork = Array(repeating: DioramaMaterial.artworkRock, count: mask.count)
        var weathered = DioramaTerrain()
        var unweathered = DioramaTerrain()
        let edited = weathered.update(width: width, height: height, solid: mask, material: artwork,
                                       authoredSolid: mask, exterior: [.left, .top])
        let plain = unweathered.update(width: width, height: height, solid: mask, material: artwork,
                                        authoredSolid: mask)
        func fronts(_ chunks: [DioramaChunkID: DioramaChunk]) -> [DioramaFace] {
            chunks.keys.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
                .flatMap { (chunks[$0]?.faces ?? []).filter { $0.surface == .front } }
        }
        XCTAssertEqual(fronts(edited), fronts(plain))
        let rims = edited.values.flatMap(\.faces).filter { $0.surface == .rim }
        let points = rims.flatMap { [$0.a, $0.b, $0.c, $0.d] }
        let left = points.filter { $0.x < -1 }
        XCTAssertGreaterThan(left.count, 30)
        XCTAssertGreaterThan(Set(left.map { Int($0.x * 4) }).count, 8)
        XCTAssertTrue(points.contains { $0.y < -1 })
        XCTAssertFalse(points.contains { $0.x > Float(width) || $0.y > Float(height) })
        XCTAssertFalse(points.contains { $0.x < -1 && $0.y >= Float(height) })
        let reverted = weathered.update(width: width, height: height, solid: mask, material: artwork,
                                         authoredSolid: mask, exterior: [])
        XCTAssertEqual(reverted, plain)
    }

    func testWeatheringRespectsPassagesAndSteelAtTheEdge() {
        let size = 32
        let mask = Array(repeating: UInt8(1), count: size * size)
        var material = Array(repeating: DioramaMaterial.artworkRock, count: mask.count)
        for y in 18..<24 { material[y * size] = .steel }
        let clearance = DioramaPassageClearance(columns: 0...3, rows: 8...11, back: -12)
        var terrain = DioramaTerrain()
        let mesh = terrain.update(width: size, height: size, solid: mask, material: material,
                                  passages: [clearance], authoredSolid: mask, exterior: [.left])
        let exterior = mesh.values.flatMap(\.faces).filter { $0.surface == .rim }
            .flatMap { [$0.a, $0.b, $0.c, $0.d] }.filter { $0.x < -0.01 }
        XCTAssertFalse(exterior.isEmpty)
        XCTAssertFalse(exterior.contains { (8...11).contains($0.y) || (19...23).contains($0.y) })
    }

    func testMasonryIsPlanarEvenBesideWeatheredRock() {
        let width = 48, height = 40
        let mask = Array(repeating: UInt8(1), count: width * height)
        let materials: [DioramaMaterial] = mask.indices.map { $0 % width < 16 ? .masonry : .artworkRock }
        var terrain = DioramaTerrain()
        let mesh = terrain.update(width: width, height: height, solid: mask, material: materials,
                                  authoredSolid: mask, exterior: [.left, .right, .top])
        let faces = mesh.values.flatMap(\.faces)
        let brick = faces.filter { $0.material == .masonry }
        XCTAssertFalse(brick.isEmpty)
        for face in brick {
            for point in [face.a, face.b, face.c, face.d] {
                if face.surface == .front { XCTAssertEqual(point.z, 0) }
                else if face.surface == .rear { XCTAssertEqual(point.z, -9) }
                else { XCTAssertTrue((-9...0).contains(point.z)) }
                XCTAssertGreaterThanOrEqual(point.x, 0)
                XCTAssertGreaterThanOrEqual(point.y, 0)
            }
        }
        XCTAssertTrue(brick.contains { face in
            face.surface == .rim && [face.a, face.b, face.c, face.d].contains { $0.z < 0 && $0.z > -1 }
        }, "cut masonry should have a shallow uniform edge bevel, not an organic face")
        XCTAssertTrue(faces.filter { $0.material == .artworkRock && $0.surface == .rim }
            .contains { $0.a.x > Float(width) })
    }

    func testUnidentifiedArtworkRemainsPlanarBesideKnownOrganicStone() {
        let width = 48, height = 40
        let mask = [UInt8](repeating: 1, count: width * height)
        let materials: [DioramaMaterial] = mask.indices.map { $0 % width < 16 ? .artwork : .artworkRock }
        var terrain = DioramaTerrain()
        let chunks = terrain.update(width: width, height: height, solid: mask, material: materials,
            authoredSolid: mask, exterior: [.left, .right, .top])
        XCTAssertEqual(chunks.values.reduce(0) { $0 + $1.frontCellCount }, mask.count)
        let faces = chunks.values.flatMap(\.faces)
        let authored = faces.filter { $0.material == .artwork }
        XCTAssertFalse(authored.isEmpty)
        let points: [SIMD3<Float>] = authored.flatMap { [$0.a, $0.b, $0.c, $0.d] }
        XCTAssertTrue(points.allSatisfy {
            $0.x >= 0 && $0.x <= 16 && $0.y >= 0 && ($0.z == 0 || $0.z == -9)
        })
        XCTAssertTrue(faces.contains { $0.material == .artworkRock && $0.surface == .rim && $0.a.x > Float(width) })
    }

    func testTribesSteelArtworkStaysFlatBesideWeatheredRock() {
        let size = 32
        let mask = Array(repeating: UInt8(1), count: size * size)
        let materials: [DioramaMaterial] = mask.indices.map { $0 % size < 8 ? .steelArtwork : .artworkRock }
        var terrain = DioramaTerrain()
        let chunks = terrain.update(width: size, height: size, solid: mask, material: materials,
                                    authoredSolid: mask, exterior: [.left, .right, .top])
        let faces = chunks.values.flatMap(\.faces)
        let steel = faces.filter { $0.material == .steelArtwork }
        XCTAssertFalse(steel.isEmpty)
        XCTAssertTrue(DioramaMaterial.steelArtwork.usesTerrainArtwork)
        XCTAssertTrue(steel.contains { $0.surface == .rim })
        for face in steel {
            for point in [face.a, face.b, face.c, face.d] {
                XCTAssertTrue(point.z == 0 || point.z == -9)
                XCTAssertTrue(point.x >= 0 && point.x <= 8)
                XCTAssertTrue(point.y >= 0 && point.y <= Float(size))
            }
        }
        XCTAssertTrue(faces.contains { $0.material == .artworkRock && $0.surface == .rim && $0.a.x > Float(size) })
        XCTAssertEqual(chunks.values.reduce(0) { $0 + $1.frontCellCount }, mask.count)
    }
}
