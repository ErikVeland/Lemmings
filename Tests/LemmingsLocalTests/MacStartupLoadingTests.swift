#if os(macOS)
import AppKit
import XCTest
@testable import LemmingsLocal

final class MacStartupLoadingTests: XCTestCase {
    @MainActor func testStartupCoversGameAndDelaysCracktro() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
                              styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = try XCTUnwrap(window.contentView)
        let hud = NSButton(frame: NSRect(x: 20, y: 20, width: 180, height: 40))
        root.addSubview(hud)
        let target = NSPoint(x: hud.frame.midX, y: hud.frame.midY)
        XCTAssertTrue(root.hitTest(target) === hud)

        let screen = GameScreen.shared
        let previousWindow = screen.gameWindow
        screen.gameWindow = window
        defer {
            screen.clearLoading()
            screen.gameWindow = previousWindow
            window.close()
        }

        let fast = screen.beginLoading(owner: window, message: "Checking game files", coversGameAtStartup: true)
        let cover = try XCTUnwrap(root.subviews.last)
        XCTAssertEqual(cover.frame, root.bounds)
        hud.removeFromSuperview()
        root.addSubview(hud)
        screen.reattach()
        XCTAssertTrue(root.hitTest(target) === cover)
        let host = try XCTUnwrap(cover as? any GameLoadingIntroHost)
        XCTAssertNil(host.loadingIntroBackdrop)
        let bitmap = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: bitmap)
        let pixel = try XCTUnwrap(bitmap.colorAt(x: 100, y: bitmap.pixelsHigh - 40)?.usingColorSpace(.deviceRGB))
        XCTAssertEqual(pixel.redComponent, 0, accuracy: 0.01)
        XCTAssertEqual(pixel.greenComponent, 0, accuracy: 0.01)
        XCTAssertEqual(pixel.blueComponent, 0, accuracy: 0.01)
        screen.endLoading(fast)
        XCTAssertTrue(root.hitTest(target) === hud)

        let slow = screen.beginLoading(owner: window, coversGameAtStartup: true)
        let slowCover = try XCTUnwrap(root.subviews.last as? any GameLoadingIntroHost)
        XCTAssertNil(slowCover.loadingIntroBackdrop)
        let deadline = ProcessInfo.processInfo.systemUptime + 3
        while slowCover.loadingIntroBackdrop == nil, ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertNotNil(slowCover.loadingIntroBackdrop)
        XCTAssertNil(host.loadingIntroBackdrop)
        screen.endLoading(slow)
        XCTAssertNil(slowCover.loadingIntroBackdrop)
        XCTAssertTrue(root.hitTest(target) === hud)
    }
}
#endif
