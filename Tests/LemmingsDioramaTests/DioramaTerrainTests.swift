import XCTest
@testable import LemmingsDiorama

final class DioramaTerrainTests: XCTestCase {
    func testRockHasFrontReliefWhileTheEdgesStayOnTheGamePlane() {
        let width = 13
        let frame = Array(repeating: UInt8(1), count: width * width)
        var terrain = DioramaTerrain()
        let faces = terrain.update(width: width, height: width, solid: frame).values.flatMap(\.faces)
        XCTAssertTrue(faces.contains { $0.isFrontOf(x: 6, y: 6) && $0.a.z > 0 })
        XCTAssertTrue(faces.contains { $0.isFrontOf(x: 6, y: 0) && $0.a.z == 0 })
        XCTAssertFalse(faces.contains { $0.isFrontOf(x: width, y: 6) })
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

    func testClayWallRollsInwardBehindTheExactPlayableEdge() {
        let width = 19
        let height = 16
        let solid = Array(repeating: UInt8(1), count: width * height)
        var terrain = DioramaTerrain()
        let faces = terrain.update(width: width, height: height, solid: solid).values.flatMap(\.faces)
        let points = faces.flatMap { [$0.a, $0.b, $0.c, $0.d] }
        XCTAssertTrue(faces.contains { $0.isFrontOf(x: 8, y: 0) && $0.a.z == 0 })
        XCTAssertTrue(points.contains { $0.x == 8 && $0.y > 0 && $0.y < 1 && $0.z < 0 })
        XCTAssertTrue(points.allSatisfy { $0.x >= 0 && $0.x <= Float(width) && $0.y >= 0 && $0.y <= Float(height) })
    }

    func testClayIncludesBroadContinuousStrata() {
        let width = 16
        let height = 50
        let solid = Array(repeating: UInt8(1), count: width * height)
        var terrain = DioramaTerrain()
        let faces = terrain.update(width: width, height: height, solid: solid).values.flatMap(\.faces)
        let strata = (0..<height).filter { y in
            faces.contains { $0.isFrontOf(x: 8, y: y) && $0.material == .strata }
        }
        XCTAssertGreaterThanOrEqual(strata.count, 5)
        XCTAssertEqual(strata, strata.first.map { Array($0..<($0 + strata.count)) })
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

    func testCutWithinNormalSamplingReachRefreshesBothSidesOfASeam() throws {
        let seam = DioramaTerrain.chunkSize
        let width = seam + 9
        let height = 18
        let y = 8
        var solid = Array(repeating: UInt8(1), count: width * height)
        var terrain = DioramaTerrain()
        _ = terrain.update(width: width, height: height, solid: solid)
        solid[y * width + seam - 6] = 0
        let cut = terrain.update(width: width, height: height, solid: solid)

        let left = try XCTUnwrap(cut[.init(x: 0, y: 0)]?.faces.first { $0.isFrontOf(x: seam - 1, y: y) })
        let right = try XCTUnwrap(cut[.init(x: 1, y: 0)]?.faces.first { $0.isFrontOf(x: seam, y: y) })
        let leftNormals = try XCTUnwrap(left.vertexNormals)
        let rightNormals = try XCTUnwrap(right.vertexNormals)
        XCTAssertEqual(left.b, right.a)
        XCTAssertEqual(left.c, right.d)
        XCTAssertEqual(leftNormals[1], rightNormals[0])
        XCTAssertEqual(leftNormals[2], rightNormals[3])
    }
}
