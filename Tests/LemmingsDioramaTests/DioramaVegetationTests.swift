import XCTest
@testable import LemmingsDiorama

final class DioramaVegetationTests: XCTestCase {
    private let size = 24

    private func fixture() -> (solid: [UInt8], artwork: [UInt8]) {
        var mask = Array(repeating: UInt8(0), count: size * size)
        var artwork = Array(repeating: UInt8(0), count: mask.count * 4)
        func cell(_ x: Int, _ y: Int, _ colour: [UInt8], blocks: Bool = true) {
            let i = y * size + x
            mask[i] = blocks ? 255 : 0
            artwork.replaceSubrange(i * 4..<(i * 4 + 4), with: colour)
        }
        let leaf: [UInt8] = [71, 113, 27, 255]
        let root: [UInt8] = [100, 77, 48, 255]
        for row in 3...8 {
            for column in 3...20 { cell(column, row, row == 8 ? leaf : [194, 98, 39, 255]) }
        }
        for row in 9...16 {
            for column in (row < 13 ? 10...12 : 11...11) { cell(column, row, row < 12 ? leaf : root) }
        }
        // Neutral, narrow hanging rock does not become a plant.
        for row in 9...15 { cell(17, row, [90, 89, 85, 255]) }
        // A true non-colliding strand, plus some unattached matching paint.
        cell(5, 9, leaf, blocks: false)
        cell(5, 10, leaf, blocks: false)
        cell(6, 11, leaf, blocks: false)
        cell(19, 15, leaf, blocks: false)
        cell(19, 16, leaf, blocks: false)
        return (mask, artwork)
    }

    func testAuthoredPlantsTaperButRockAndBroadMossDoNot() {
        let (solid, art) = fixture()
        let thickness = DioramaVegetation.thickness(width: size, height: size, solid: solid, artwork: art,
                                                     columns: 0..<size, rows: 0..<size)
        XCTAssertEqual(thickness[8 * size + 11], 0, "Broad green terrain stays full depth")
        XCTAssertEqual(thickness[15 * size + 17], 0, "A grey icicle is not a root")
        XCTAssertGreaterThan(thickness[9 * size + 11], thickness[16 * size + 11], "Natural narrowing towards the tip")
        XCTAssertGreaterThan(thickness[16 * size + 11], 0, "Brown roots stay connected to authored foliage")
        let split = DioramaVegetation.thickness(width: size, height: size, solid: solid, artwork: art,
                                                 columns: 11..<15, rows: 10..<18)
        XCTAssertEqual(split[6 * 4], thickness[16 * size + 11], "Page edges do not change detection")

        var steel = Array(repeating: UInt8(0), count: solid.count)
        steel[16 * size + 11] = 255
        let protected = DioramaVegetation.thickness(width: size, height: size, solid: solid, artwork: art,
                                                     columns: 0..<size, rows: 0..<size, protected: steel)
        XCTAssertEqual(protected[16 * size + 11], 0, "Painted steel stays full thickness")
    }

    func testRearTapersWithoutChangingFrontAndRewindRestoresSameGeometry() {
        let (solid, art) = fixture()
        let thickness = DioramaVegetation.thickness(width: size, height: size, solid: solid, artwork: art,
                                                     columns: 0..<size, rows: 0..<size)
        let artMaterial = Array(repeating: DioramaMaterial.artwork, count: solid.count)
        let key = DioramaChunkID(x: 0, y: 0)
        var plain = DioramaTerrain()
        var sculpted = DioramaTerrain()
        let unwrapped = plain.update(width: size, height: size, solid: solid, material: artMaterial, authoredSolid: solid)[key]!
        let authored = sculpted.update(width: size, height: size, solid: solid, material: artMaterial,
                                       authoredSolid: solid, vegetation: thickness)[key]!
        XCTAssertEqual(unwrapped.faces.filter { $0.surface == .front }, authored.faces.filter { $0.surface == .front })
        func rearAtTip(_ chunk: DioramaChunk) -> Float? {
            var closest: Float?
            for face in chunk.faces where face.surface == .rear {
                let vertices: [SIMD3<Float>] = [face.a, face.b, face.c, face.d]
                for vertex in vertices {
                    guard vertex.y > 15.5, vertex.x > 10, vertex.x < 13 else { continue }
                    closest = max(closest ?? vertex.z, vertex.z)
                }
            }
            return closest
        }
        XCTAssertGreaterThan(rearAtTip(authored)!, rearAtTip(unwrapped)! + 3)

        var cut = solid
        cut[16 * size + 11] = 0
        let excavated = sculpted.update(width: size, height: size, solid: cut, material: artMaterial,
                                         authoredSolid: solid, vegetation: thickness)[key]!
        XCTAssertEqual(excavated.frontCellCount, authored.frontCellCount - 1)
        XCTAssertFalse(excavated.faces.contains { $0.isFrontOf(x: 11, y: 16) })
        let restored = sculpted.update(width: size, height: size, solid: solid, material: artMaterial,
                                        authoredSolid: solid, vegetation: thickness)[key]!
        XCTAssertEqual(restored, authored)
    }

    func testOnlyAnchoredNonSolidSourceDecorationCreatesTendril() {
        let (solid, art) = fixture()
        let decorations = DioramaVegetation.decorations(width: size, height: size, solid: solid, artwork: art,
                                                         columns: 0..<size, rows: 0..<size)
        XCTAssertEqual(decorations.count, 1)
        XCTAssertEqual(decorations.first?.anchor, .init(5, 8))
        XCTAssertEqual(decorations.first?.points.last, .init(6.5, 11.5))
        XCTAssertEqual(decorations.first?.leaf, true)
    }
}
