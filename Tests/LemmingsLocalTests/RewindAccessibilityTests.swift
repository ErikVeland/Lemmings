#if os(macOS)
import AppKit
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import XCTest
@testable import LemmingsLocal

final class RewindAccessibilityTests: XCTestCase {
    @MainActor func testMapReadsVerticalPositionAndStopsAdjustingWhenTheLevelFits() throws {
        let owner = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 320))
        let controls = TimelinePanelControls()
        controls.layoutSequelFooter(in: owner.bounds)
        controls.mapSize = CGSize(width: 1000, height: 600)
        controls.visibleMapRect = CGRect(x: 0, y: 100, width: 1000, height: 200)
        controls.onMap = { [weak controls] point in controls?.visibleMapRect.origin.y = point.y - 100 }
        let map = try XCTUnwrap(controls.accessibleControls(owner: owner)
            .compactMap { $0 as? GameAccessibleElement }.first { $0.accessibilityRole() == .slider })
        XCTAssertEqual(map.accessibilityValue() as? Double, 200)
        XCTAssertTrue(map.accessibilityPerformIncrement())
        XCTAssertEqual(map.accessibilityValue() as? Double, 300)
        controls.visibleMapRect = CGRect(origin: .zero, size: controls.mapSize)
        _ = controls.accessibleControls(owner: owner)
        XCTAssertEqual(map.accessibilityRole(), .staticText)
        XCTAssertFalse(map.accessibilityPerformIncrement())
    }

    @MainActor func testClassicCRTDrawsTheAttemptScoreInThePlayfield() throws {
        let field = PlayfieldView(frame: CGRect(x: 0, y: 0, width: 640, height: 320))
        let size = 160 * 80
        let terrain = try ClassicDOSTerrain(width: 160, height: 80, solidMask: Data(count: size), steelMask: Data(count: size))
        let simulation = try ClassicDOSSimulation(terrain: terrain, configuration: .init(
            totalLemmings: 1, requiredToSave: 1, timeLimitTicks: nil, initialReleaseRate: 50,
            entrances: [.init(x: 20, y: 20)], maximumX: 159, maximumY: 79))
        let session = ClassicSession(simulation: simulation, width: 160, height: 80)
        field.session = session
        let pixels = try XCTUnwrap(CGContext(data: nil, width: 160, height: 80, bitsPerComponent: 8,
            bytesPerRow: 640, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        field.levelImage = try XCTUnwrap(pixels.makeImage())
        field.viewport = Viewport(scrollX: 0, zoom: 2, levelSize: .init(width: 160, height: 80), viewSize: field.bounds.size)
        let score = AttemptScoreText.total(try XCTUnwrap(session.attemptScore))
        func capture() throws -> Data {
            let image = try XCTUnwrap(ReplayFrameCapture.image(size: field.bounds.size) { field.draw(field.bounds) })
            return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        let before = try capture()
        field.showsDeathCountdownOverlay = true
        let status = try XCTUnwrap(field.accessibilityChildren()?.first as? NSAccessibilityElement)
        XCTAssertTrue(status.accessibilityLabel()?.contains(score) == true)
        XCTAssertNotEqual(try capture(), before)
    }

    @MainActor func testPlayfieldReportsOneStepAtItsExistingStatusTarget() throws {
        _ = NSApplication.shared
        let view = PlayfieldView(frame: CGRect(x: 0, y: 0, width: 640, height: 320))
        let original = try XCTUnwrap(view.accessibilityChildren()?.first as? NSAccessibilityElement)
        let label = try XCTUnwrap(original.accessibilityLabel())
        let expected = try XCTUnwrap(RewindCue(currentTick: 19, originTick: 20,
            ticksPerSecond: Double(ClassicDOSRules.ticksPerSecond)))
        view.beginRewindCue(at: 20)
        defer { view.endRewindCue() }
        view.updateRewindCue(at: 19)
        let rewound = try XCTUnwrap(view.accessibilityChildren()?.first as? NSAccessibilityElement)
        XCTAssertTrue(rewound === original)
        XCTAssertEqual(rewound.accessibilityLabel(), label + ". " + expected.accessibilityLabel)
        view.updateRewindCue(at: 20)
        XCTAssertEqual((view.accessibilityChildren()?.first as? NSAccessibilityElement)?.accessibilityLabel(), label)
    }
}
#endif
