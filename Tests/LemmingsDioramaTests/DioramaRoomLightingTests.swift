import LemmingsDiorama
import simd
import XCTest

final class DioramaRoomLightingTests: XCTestCase {
    private let size = 8

    private func room(ambient: Float, light: SIMD3<Float>? = nil, colour: SIMD3<Float> = [1, 0.8, 0.6]) -> [[SIMD3<Float>]] {
        (0..<6).map { face in
            (0..<(size * size)).map { index in
                let ray = simd_normalize(DioramaRoomLighting.direction(face: face, x: index % size, y: index / size, size: size))
                guard let light, simd_dot(ray, simd_normalize(light)) > 0.94 else { return .init(repeating: ambient) }
                return colour * 40
            }
        }
    }

    func testCubeFacesPointOutward() {
        XCTAssertGreaterThan(DioramaRoomLighting.direction(face: 0, x: 3, y: 3, size: 8).x, 0.9)
        XCTAssertLessThan(DioramaRoomLighting.direction(face: 1, x: 3, y: 3, size: 8).x, -0.9)
        XCTAssertGreaterThan(DioramaRoomLighting.direction(face: 2, x: 3, y: 3, size: 8).y, 0.9)
        XCTAssertLessThan(DioramaRoomLighting.direction(face: 3, x: 3, y: 3, size: 8).y, -0.9)
        XCTAssertGreaterThan(DioramaRoomLighting.direction(face: 4, x: 3, y: 3, size: 8).z, 0.9)
        XCTAssertLessThan(DioramaRoomLighting.direction(face: 5, x: 3, y: 3, size: 8).z, -0.9)
    }

    func testFindsAStrongWindowAndItsColour() throws {
        let window = simd_normalize(SIMD3<Float>(0.7, 0.6, -0.4))
        let light = try XCTUnwrap(DioramaRoomLighting.dominantLight(faces: room(ambient: 0.2, light: window), size: size))
        XCTAssertGreaterThan(simd_dot(light.direction, window), 0.95)
        XCTAssertEqual(light.colour.x, 1, accuracy: 0.05)
        XCTAssertLessThan(light.colour.z, light.colour.x)
        XCTAssertGreaterThan(light.confidence, 0.5)
    }

    func testEvenRoomKeepsTheAuthoredLight() {
        XCTAssertNil(DioramaRoomLighting.dominantLight(faces: room(ambient: 0.5), size: size))
        XCTAssertNil(DioramaRoomLighting.dominantLight(faces: room(ambient: 0), size: size))
        XCTAssertNil(DioramaRoomLighting.dominantLight(faces: [], size: size))
    }

    func testBrightFloorDoesNotLightFromBelow() {
        XCTAssertNil(DioramaRoomLighting.dominantLight(faces: room(ambient: 0.2, light: [0.1, -1, 0.1]), size: size))
    }

    func testKeyDirectionBlendsAndStaysAboveTheTable() {
        let authored = simd_normalize(SIMD3<Float>(-0.82, 0.98, 0.60))
        XCTAssertEqual(DioramaRoomLighting.keyDirection(room: [1, 0.2, 0], authored: authored, weight: 0,
                                                        minimumElevation: 0.5), authored)
        let low = DioramaRoomLighting.keyDirection(room: [1, 0.05, 0], authored: authored, weight: 1, minimumElevation: 0.5)
        XCTAssertEqual(low.y, sin(0.5), accuracy: 1e-5)
        XCTAssertEqual(simd_length(low), 1, accuracy: 1e-5)
        XCTAssertGreaterThan(low.x, 0.8)
        let overhead = DioramaRoomLighting.keyDirection(room: [0, 1, 0], authored: authored, weight: 1, minimumElevation: 0.5)
        XCTAssertEqual(overhead.y, 1, accuracy: 1e-5)
    }
}
