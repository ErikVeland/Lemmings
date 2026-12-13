#if os(macOS)
import AppKit
import NxlvKit
import XCTest
@testable import LemmingsLocal

final class MacReleaseRateTests: XCTestCase {
    @MainActor private func rateControls(in panel: PanelView, labels: (String, String)) throws -> (CGRect, CGRect) {
        let controls = panel.accessibleControls(owner: panel).compactMap { $0 as? GameAccessibleElement }
        let down = try XCTUnwrap(controls.first { $0.accessibilityLabel() == labels.0 })
        let up = try XCTUnwrap(controls.first { $0.accessibilityLabel() == labels.1 })
        return (down.localFrame, up.localFrame)
    }

    @MainActor func testReleaseRateDoubleClicksOnFlatAndCRTControls() throws {
        let terrain = try ClassicDOSTerrain(width: 320, height: 96, solidMask: Data(repeating: 0, count: 30_720),
            steelMask: Data(repeating: 0, count: 30_720))
        let session = ClassicSession(simulation: try ClassicDOSSimulation(terrain: terrain,
            configuration: .init(totalLemmings: 10, requiredToSave: 10, timeLimitTicks: nil, initialReleaseRate: 50,
                entrances: [.init(x: 40, y: 20)], initialSkills: [:], maximumX: 319, maximumY: 95)), width: 320, height: 96)
        let panel = PanelView(frame: .zero)
        panel.session = session
        panel.onButton = { button in session.adjustRate(by: button == .rateDown ? -1 : 1) }
        panel.onRateLimit = { session.setRateLimit(maximum: $0) }

        for crt in [false, true] {
            panel.isCRTSource = crt
            panel.setFrameSize(crt ? CGSize(width: 640, height: 80) : CGSize(width: 1024, height: 280))
            let (down, up) = try rateControls(in: panel, labels: ("Decrease release rate", "Increase release rate"))
            let increase = CGPoint(x: up.midX, y: up.midY)
            let decrease = CGPoint(x: down.midX, y: down.midY)
            let readout = CGPoint(x: (down.maxX + up.minX) / 2, y: up.midY)
            func click(_ point: CGPoint, count: Int = 1) {
                panel.handlePointerDown(at: point, clickCount: count)
                panel.handlePointerUp()
            }

            click(increase)
            XCTAssertEqual(session.rate, 51)
            click(increase, count: 2)
            XCTAssertEqual(session.rate, 99)
            if !crt {
                click(readout)
                XCTAssertEqual(session.rate, 99)
                click(readout, count: 2)
                XCTAssertEqual(session.rate, 50)
                click(readout)
                click(readout, count: 2)
                XCTAssertEqual(session.rate, 99)
            }
            click(decrease)
            XCTAssertEqual(session.rate, 98)
            click(decrease, count: 2)
            XCTAssertEqual(session.rate, 50)
        }
    }

    @MainActor func testNeoLemmixDoubleClicksRespectSpawnIntervalDirectionAndLock() throws {
        for locked in [false, true] {
            let session = NeoLemmixSession(simulation: try NeoLemmixSimulation(
                terrain: NeoLemmixTerrain(width: 320, height: 96),
                configuration: .init(totalLemmings: 10, requiredToSave: 10, spawnInterval: 50, spawnIntervalLocked: locked,
                    entrances: [.init(id: 0, position: .init(x: 40, y: 20))], skills: [:])), width: 320, height: 96)
            let panel = PanelView(frame: CGRect(x: 0, y: 0, width: 1024, height: 280))
            panel.session = session
            var limits: [Bool] = []
            panel.onButton = { button in session.adjustRate(by: button == .rateDown ? -1 : 1) }
            panel.onRateLimit = { maximum in
                limits.append(maximum)
                session.setRateLimit(maximum: maximum)
            }
            let (down, up) = try rateControls(in: panel, labels: ("Decrease spawn interval", "Increase spawn interval"))
            let readout = CGPoint(x: (down.maxX + up.minX) / 2, y: up.midY)
            for (point, expected) in [(CGPoint(x: down.midX, y: down.midY), NeoLemmixRules.minimumSpawnInterval),
                                      (CGPoint(x: up.midX, y: up.midY), 50),
                                      (readout, NeoLemmixRules.minimumSpawnInterval), (readout, 50)] {
                panel.handlePointerDown(at: point)
                panel.handlePointerUp()
                panel.handlePointerDown(at: point, clickCount: 2)
                panel.handlePointerUp()
                session.tick()
                XCTAssertEqual(session.rate, locked ? 50 : expected)
            }
            XCTAssertEqual(limits, locked ? [] : [true, false, true, false])
        }
    }
}
#endif
