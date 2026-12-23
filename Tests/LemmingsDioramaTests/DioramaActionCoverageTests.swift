import LemmingsDiorama
import NxlvKit
import XCTest

final class DioramaActionCoverageTests: XCTestCase {
    func testEveryActiveNativeActionHasAGaitOrAPose() throws {
        let engines = [
            ("Classic", ClassicDOSAction.allCases.map(\.rawValue), Set<String>()),
            ("Tribes", Lemmings2Runtime.State.allCases.map(\.rawValue), Set(["saved", "dead"])),
            ("Chronicles", Lemmings3Runtime.State.allCases.map(\.rawValue), Set(["saved", "dead"])),
            ("NeoLemmix", NeoLemmixAction.allCases.map(\.rawValue), Set(["removed"]))
        ]
        for (engine, states, finished) in engines {
            for state in states where !finished.contains(state) && !DioramaPuppetAction.usesGait(state) {
                let action = try XCTUnwrap(DioramaPuppetAction.resolve(state), "\(engine) \(state) needs a pose")
                var distinctPoses = Set<[Float]>()
                for frame in 0..<action.frames {
                    let pose = action.pose(at: Float(frame) + 0.5)
                    let joints = [pose.nearArm, pose.farArm, pose.lean, pose.height, pose.flare]
                    XCTAssertTrue(joints.allSatisfy(\.isFinite), "\(engine) \(state) at \(frame)")
                    distinctPoses.insert(joints)
                }
                XCTAssertGreaterThan(distinctPoses.count, 1, "\(engine) \(state) must not collapse into a static pose")
            }
        }
    }
}
