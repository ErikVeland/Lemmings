import LemmingsDiorama
import XCTest

final class DioramaTerrainWorkPoseTests: XCTestCase {
    func testTheContactPoseAimsAlongEachNativeDirection() {
        let directions: [SIMD2<Float>] = [[0, 1], [1, 1], [1, 0], [1, -1], [0, -1]]
        for direction in directions {
            let contact = DioramaSkillPose.terrainWork(direction: direction, frame: 1, cycle: 8,
                                                      placing: false, impact: .terrain, reducedMotion: false)
            XCTAssertEqual(contact.toolPitch, atan2(direction.y, direction.x), accuracy: 0.001)
            let quiet = DioramaSkillPose.terrainWork(direction: direction, frame: 1, cycle: 8,
                                                    placing: false, impact: .terrain, reducedMotion: true)
            XCTAssertEqual(contact.near, quiet.near)
            XCTAssertEqual(contact.far, quiet.far)
            XCTAssertLessThan(quiet.crouch, contact.crouch)
        }
    }

    func testTheLongerBrickCycleDelaysTheWindUp() {
        let short = DioramaSkillPose.terrainWork(direction: [0, 1], frame: 7, cycle: 8,
                                                placing: true, impact: nil, reducedMotion: false)
        let long = DioramaSkillPose.terrainWork(direction: [0, 1], frame: 7, cycle: 16,
                                               placing: true, impact: nil, reducedMotion: false)
        XCTAssertLessThan(short.near.y, long.near.y)
    }

    func testTheBuilderLowersBothHandsWhenTheBrickBecomesSupport() {
        let contact = DioramaSkillPose.terrainWork(direction: [0, 1], frame: 1, cycle: 16,
                                                  placing: true, impact: .terrain, reducedMotion: false)
        XCTAssertLessThan(contact.near.y, 0.5)
        XCTAssertEqual(contact.near.y, contact.far.y)
    }
}
