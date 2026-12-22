import XCTest
@testable import LemmingsDiorama

final class DioramaAuthoredDetailTests: XCTestCase {
    func testBoneRootAndCrossPreserveCoverageWithoutRockSlabs() {
        let width = 40, height = 24
        var mask = Array(repeating: UInt8(0), count: width * height)
        var materials = Array(repeating: DioramaMaterial.artworkRock, count: mask.count)
        for y in 5..<19 {
            for (columns, material) in [(5..<9, DioramaMaterial.rootArtwork), (14..<19, .boneArtwork), (28..<30, .crossArtwork)] {
                for x in columns { mask[y * width + x] = 1; materials[y * width + x] = material }
            }
        }
        for y in 8..<10 {
            for x in 24..<34 { mask[y * width + x] = 1; materials[y * width + x] = .crossArtwork }
        }
        var terrain = DioramaTerrain()
        let mesh = terrain.update(width: width, height: height, solid: mask, material: materials, authoredSolid: mask)
        XCTAssertEqual(mesh.values.map(\.frontCellCount).reduce(0, +), mask.filter { $0 != 0 }.count)
        for kind in [DioramaMaterial.rootArtwork, .boneArtwork, .crossArtwork] {
            let faces = mesh.values.flatMap(\.faces).filter { $0.material == kind }
            let points = faces.flatMap { [$0.a, $0.b, $0.c, $0.d] }
            XCTAssertFalse(points.isEmpty)
            XCTAssertGreaterThan(points.map(\.z).min() ?? -100, -3.5, "A suspended detail became a thick rock extrusion")
            let cap = faces.filter { $0.surface == .front }.flatMap { [$0.a.z, $0.b.z, $0.c.z, $0.d.z] }
            if kind == .crossArtwork { XCTAssertEqual(Set(cap), [0.38]) }
            else { XCTAssertGreaterThan(Set(cap).count, 6, "Roots and bones should curve through depth") }
        }
    }

    func testWellBodyHasCircularShouldersAndDistinctRoofBeamAndBasin() {
        let width = 36, height = 24
        var mask = Array(repeating: UInt8(0), count: width * height)
        var materials = Array(repeating: DioramaMaterial.artworkRock, count: mask.count)
        func mark(_ x: Int, _ y: Int, _ kind: DioramaMaterial) {
            mask[y * width + x] = 1; materials[y * width + x] = kind
        }
        for y in 11..<18 { for x in 10..<22 { mark(x, y, .wellBody) } }
        for y in 6..<11 { mark(12,y,.wellPost); mark(19,y,.wellPost) }
        for y in 3..<6 { for x in 10..<22 { mark(x,y,.wellRoof) } }
        var terrain = DioramaTerrain()
        let mesh = terrain.update(width: width, height: height, solid: mask, material: materials, authoredSolid: mask)
        let faces = mesh.values.flatMap(\.faces)
        XCTAssertEqual(mesh.values.map(\.frontCellCount).reduce(0, +), mask.filter { $0 != 0 }.count)
        XCTAssertEqual(terrain.frontDepth(x: 16, y: 14), 0, accuracy: 0.01)
        XCTAssertEqual(terrain.frontDepth(x: 10, y: 14), -5.7, accuracy: 0.01)
        XCTAssertEqual(terrain.frontDepth(x: 22, y: 14), -5.7, accuracy: 0.01)
        let rear = faces.filter { $0.material == .wellBody && $0.surface == .rear }.flatMap { [$0.a, $0.b, $0.c, $0.d] }
        XCTAssertTrue(rear.contains { $0.x == 16 && $0.y == 14 && abs($0.z + 11.4) < 0.01 })
        XCTAssertTrue(faces.contains { $0.material == .wellRoof })
        XCTAssertTrue(faces.contains { $0.material == .wellPost })
        XCTAssertFalse(faces.contains { $0.isFrontOf(x: 16, y: 8) }, "The open well must not fill with rock")
    }

    func testWoodRoundsDisplayCornersWithoutMovingStoneOrLogicCells() {
        let width = 32, height = 16
        var solid = [UInt8](repeating: 0, count: width * height)
        var materials = [DioramaMaterial](repeating: .artworkRock, count: solid.count)
        func mark(_ x: Int, _ y: Int, _ kind: DioramaMaterial) {
            solid[y * width + x] = 1
            materials[y * width + x] = kind
        }
        for y in 4..<12 {
            for x in 5..<10 { mark(x,y,.rootArtwork) }
            for x in 15..<23 { mark(x,y,.logArtwork) }
            for x in 25..<29 { mark(x,y,.masonry) }
        }
        mark(23,8,.logLashing)
        var terrain = DioramaTerrain()
        let mesh = terrain.update(width: width, height: height, solid: solid, material: materials, authoredSolid: solid)
        let faces = mesh.values.flatMap(\.faces)
        XCTAssertEqual(mesh.values.map(\.frontCellCount).reduce(0,+), solid.filter { $0 != 0 }.count)
        func vertices(_ kind: DioramaMaterial, _ surface: DioramaSurface) -> [SIMD3<Float>] {
            faces.filter { $0.material == kind && $0.surface == surface }.flatMap { [$0.a,$0.b,$0.c,$0.d] }
        }
        XCTAssertTrue(vertices(.rootArtwork,.front).contains { abs($0.x - 5.29) < 0.001 && abs($0.y - 4.29) < 0.001 })
        XCTAssertTrue(vertices(.logArtwork,.front).contains { abs($0.x - 15.39) < 0.001 && abs($0.y - 4.39) < 0.001 })
        XCTAssertTrue(vertices(.masonry,.front).contains { $0.x == 25 && $0.y == 4 })
        XCTAssertTrue(vertices(.logArtwork,.rim).contains { $0.z < -6 })
        XCTAssertFalse(vertices(.logLashing,.front).isEmpty)
        let axis = DioramaTerrainUV.coordinate(at: [12, 9, -6], material: .logArtwork,
                                               authoredFront: false, width: width, height: height)
        let cap = DioramaTerrainUV.coordinate(at: [12, 9, 0], material: .logArtwork,
                                              authoredFront: false, width: width, height: height)
        XCTAssertEqual(axis.x, cap.x, accuracy: 0.0001, "Bark grooves should not rotate across the length of each log")
        XCTAssertNotEqual(axis.y, cap.y)
    }

}
