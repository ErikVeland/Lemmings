#if os(macOS)
import AppKit
import NxlvKit
import XCTest
@testable import LemmingsLocal

final class NeoLemmixHRMacTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @MainActor func testSpriteSwitchAndIcons() throws {
        let styles = root.appendingPathComponent("Content/NeoLemmix/styles")
        guard FileManager.default.fileExists(atPath: styles.appendingPathComponent("default/lemmings-hr/walker.png").path)
            else { throw XCTSkip("Install the default NeoLemmix HR style.") }
        let set = try NeoLemmixSpriteSet(stylesRootURL: styles, themeStyle: "orig_dirt")
        for dir in NeoLemmixDirection.allCases {
            for action in [NeoLemmixAction.swimming, .gliding, .shimmying, .blocking, .building, .walking] {
                func sprite() throws -> NeoLemmixSpriteSet.Frame {
                    try XCTUnwrap(set.frame(action: action, direction: dir, animationFrame: 5, traits: []))
                }
                let normal = try sprite()
                set.usesNeoLemmixHR = true
                let hr = try sprite()
                XCTAssertEqual(hr.pixelScale, 2)
                XCTAssertEqual(hr.image.size, normal.image.size)
                XCTAssertEqual(hr.footX, normal.footX * 2)
                XCTAssertEqual(hr.footY, normal.footY * 2)
                XCTAssertNotEqual(hr.rgba, NeoLemmixMacArtwork.doubled(normal.rgba, width: normal.width, height: normal.height))
                XCTAssertNotNil(set.skillIcon(named: "blocker"))
                set.usesNeoLemmixHR = false
                XCTAssertEqual(try sprite().rgba, normal.rgba)
            }
        }
    }

    @MainActor func testBackpacksFollowPassiveSkills() throws {
        let styles = root.appendingPathComponent("Content/NeoLemmix/styles")
        guard FileManager.default.fileExists(atPath: styles.appendingPathComponent("default/lemmings/walker.png").path)
            else { throw XCTSkip("Install the default style.") }
        let resources = ProcessInfo.processInfo.environment["LEMMINGS_TEST_APP"].map {
            URL(fileURLWithPath: $0).appendingPathComponent("Contents/Resources")
        }
        let mac = resources.flatMap { try? ClassicMacArtwork(directory: $0.appendingPathComponent("MacArtwork/lemmings")) }
        let dos = resources.flatMap { try? ClassicMainDATAssets.load(from: $0.appendingPathComponent("Ports/lemmings_dos_1991-07-30")) }
        let set = try NeoLemmixSpriteSet(stylesRootURL: styles, themeStyle: "orig_dirt", macArtwork: mac, classicAssets: dos)
        for mode in NeoLemmixArtwork.Source.allCases {
            set.usesNeoLemmixHR = mode == .hr
            set.usesMacArtwork = mode == .macintosh
            for dir in NeoLemmixDirection.allCases {
                for (action, skill) in [(NeoLemmixAction.climbing, NeoLemmixTrait.climber), (.falling, .climber),
                    (.floating, .floater), (.gliding, .glider), (.swimming, .swimmer), (.sliding, .slider),
                    (.walking, .disarmer), (.disarming, .disarmer)] {
                    for tick in 0..<20 {
                        func sprite(_ enabled: Bool) throws -> NeoLemmixSpriteSet.Frame {
                            try XCTUnwrap(set.frame(action: action, direction: dir, animationFrame: tick,
                                                    traits: [skill], backpacks: enabled))
                        }
                        let base = try sprite(false), marked = try sprite(true)
                        XCTAssertEqual(marked.footY, base.footY)
                        XCTAssertEqual(marked.footX, base.footX + 2 * base.pixelScale)
                        XCTAssertEqual(try sprite(false).rgba, base.rgba)
                        func area(_ f: NeoLemmixSpriteSet.Frame) -> Int {
                            stride(from: 3, to: f.rgba.count, by: 4).filter { f.rgba[$0] != 0 }.count
                        }
                        XCTAssertGreaterThan(area(marked), area(base), "\(mode) \(dir) \(action) \(tick)")
                        if action == .disarming {
                            let belowFeet = marked.footY * marked.width * 4
                            XCTAssertTrue(stride(from: belowFeet + 3, to: marked.rgba.count, by: 4)
                                .allSatisfy { marked.rgba[$0] == 0 }, "\(mode) \(dir) \(tick)")
                        }
                    }
                }
            }
        }
    }

    @MainActor func testGraphicsSwitch() throws {
        _ = NSApplication.shared
        let directory = root.appendingPathComponent(".build/mac-artwork/export/lemmings")
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("manifest.json").path)
            else { throw XCTSkip("The Macintosh menu artwork is unavailable.") }
        let art = try ClassicMacArtwork(directory: directory)
        let renderer = MacInterfaceRenderer(interface: try XCTUnwrap(ClassicMacUserInterface(artwork: art)))
        try GameMenuArtwork.withRenderer(renderer) {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let previous = GameScreen.shared.gameWindow
            GameScreen.shared.gameWindow = window
            defer { GameScreen.shared.dismissAll(); GameScreen.shared.gameWindow = previous; window.close() }
            let page = SettingsWindow(settings: ClassicSettings(), options: .available(hasDOSData: true,
                hasAmigaDisk: true, hasMacintoshDisk: true, moduleCount: 1))
            page.show()
            let host = try XCTUnwrap(window.contentView)
            @MainActor func children(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(children) }
            host.layoutSubtreeIfNeeded()
            let graphics = try XCTUnwrap(children(host).compactMap { $0 as? GameTabButton }.first { $0.title == NxlvKit.L10n.text("Artwork") })
            graphics.performClick(nil)
            host.layoutSubtreeIfNeeded()
            let menus = children(host).compactMap { $0 as? GamePopUpButton }
            let sprites = try XCTUnwrap(menus.first { $0.itemTitles == NeoLemmixArtwork.Source.allCases.map(\.title) })
            let terrain = try XCTUnwrap(menus.first { $0.itemTitles == NeoLemmixArtwork.Terrain.allCases.map(\.title) })
            for control in [sprites, terrain] {
                control.scrollToVisible(control.bounds)
                host.layoutSubtreeIfNeeded()
                let point = control.convert(.init(x: control.bounds.midX, y: control.bounds.midY), to: host)
                XCTAssertTrue(host.hitTest(point) === control)
                XCTAssertTrue(control.acceptsFirstResponder)
            }
            XCTAssertEqual(sprites.titleOfSelectedItem, NeoLemmixArtwork.Source.macintosh.title)
            XCTAssertEqual(terrain.titleOfSelectedItem, NeoLemmixArtwork.Terrain.macHR.title)
            for pair in [NeoLemmixArtwork(), .init(sprites: .hr, terrain: .standard)] {
                sprites.selectItem(withTitle: pair.sprites.title)
                XCTAssertTrue(sprites.sendAction(sprites.action, to: sprites.target))
                XCTAssertEqual(page.current.neoLemmixArtwork.terrain, .macHR)
                terrain.selectItem(withTitle: pair.terrain.title)
                XCTAssertTrue(terrain.sendAction(terrain.action, to: terrain.target))
                XCTAssertEqual(page.current.neoLemmixArtwork, pair)
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                let folder = root.appendingPathComponent(".build/neohr34")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("mac-\(pair.terrain.rawValue).png"))
            }
        }
    }
}
#endif
