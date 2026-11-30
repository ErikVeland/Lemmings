#if os(macOS)
import AppKit
import LemmingsGameArt
import NxlvKit
import XCTest
@testable import LemmingsLocal

final class MacSpeedTierTests: XCTestCase {
    @MainActor func testForwardMarkUsesDoubleBitmapResolution() throws {
        let image = try XCTUnwrap(ReplayFrameCapture.image(size: CGSize(width: 42, height: 30)) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.scaleBy(x: 2, y: 2)
            SpeedPanelArt.drawForwardMark(centredIn: CGRect(x: 0, y: 0, width: 21, height: 15), in: context)
        })
        let bitmap = NSBitmapImageRep(cgImage: image)
        let rowWidths = (0..<bitmap.pixelsHigh).map { y in
            (0..<bitmap.pixelsWide).filter { x in
                (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5
            }.count
        }
        XCTAssertEqual(rowWidths, [12, 18, 24, 30, 36, 36, 30, 24, 18, 12].flatMap {
            Array(repeating: $0, count: 3)
        })
    }

    @MainActor func testSpeedTiersUsePanelLettering() throws {
        let directory = repository.appendingPathComponent(".build/mac-artwork/export/lemmings")
        guard FileManager.default.fileExists(atPath: directory.path) else {
            throw XCTSkip("The Macintosh artwork export is unavailable.")
        }
        let artwork = try ClassicMacArtwork(directory: directory)
        let interface = try XCTUnwrap(ClassicMacUserInterface(artwork: artwork))
        let panel = PanelView(frame: CGRect(x: 0, y: 0, width: 1024, height: 300))
        panel.interfaceArtwork = artwork
        let speed = GameSpeedControl()
        speed.ridiculousEnabled = true
        panel.timeline.speedState = { speed.state }
        let targets = panel.accessibleControls(owner: panel).compactMap { $0 as? GameAccessibleElement }
        let actual = try XCTUnwrap(ReplayFrameCapture.image(size: panel.bounds.size) {
            ReplayFrameCapture.draw(panel, in: panel.bounds)
        })
        for (label, selected) in [("1×", true), ("25×", false)] {
            let target = try XCTUnwrap(targets.first {
                panel.timeline.tierFrame.contains($0.localFrame) && $0.accessibilityLabel()?.hasPrefix("Game speed \(label)") == true
            })
            let cell = target.localFrame
            let caption = cell.insetBy(dx: 3, dy: 5)
            let expected = try XCTUnwrap(ReplayFrameCapture.image(size: panel.bounds.size) {
                guard let context = NSGraphicsContext.current?.cgContext else { return }
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(panel.bounds)
                GameControlGroupArt.draw(in: context, frame: cell, group: panel.timeline.tierFrame,
                    selected: selected, face: .speed)
                XCTAssertTrue(GameLemmingsTypography.draw(label, in: caption, height: 16,
                    interface: interface, face: .small, palette: selected ? .green : .blue, halo: true, context: context))
            })
            let crop = caption.insetBy(dx: 1, dy: 3).integral
            let actualInk = NSBitmapImageRep(cgImage: try XCTUnwrap(actual.cropping(to: crop)))
            let expectedInk = NSBitmapImageRep(cgImage: try XCTUnwrap(expected.cropping(to: crop)))
            XCTAssertEqual(actualInk.representation(using: .png, properties: [:]),
                expectedInk.representation(using: .png, properties: [:]), label)
        }
    }

    @MainActor func testMacintoshNukeDithersFireWithoutChangingItsContourOrPalette() throws {
        let directory = repository.appendingPathComponent(".build/mac-artwork/export/lemmings")
        guard FileManager.default.fileExists(atPath: directory.path) else {
            throw XCTSkip("The Macintosh artwork export is unavailable.")
        }
        let artwork = try ClassicMacArtwork(directory: directory)
        let source = try XCTUnwrap(MacNukeArtwork.foreground(from: artwork))
        let image = try XCTUnwrap(MacNukeArtwork.image(from: artwork))
        let bitmap = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(bitmap.width, 64)
        XCTAssertEqual(bitmap.height, 88)
        let bytes = [UInt8](try XCTUnwrap(bitmap.dataProvider?.data as Data?))
        let raster = stride(from: 0, to: bytes.count, by: 4).map { p in
            UInt32(bytes[p]) << 16 | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2])
        }
        let doubled = (0..<88).flatMap { y in (0..<64).map { x in source[(y / 2) * 32 + x / 2] } }
        XCTAssertTrue(raster.map { $0 != 0 } == doubled.map { $0 != 0 })
        XCTAssertEqual(Dictionary(grouping: raster, by: { $0 }).mapValues(\.count),
                       Dictionary(grouping: doubled, by: { $0 }).mapValues(\.count))
        XCTAssertFalse(raster == doubled)
    }

    @MainActor func testFastMovieBatchComposesOnceAndKeepsEachTick() {
        let movie = RunMovie()
        movie.begin(ticksPerSecond: 17, title: "Fast-forward fixture")
        defer { movie.discard() }
        var draws = 0
        func frame() -> CGImage? {
            draws += 1
            return ReplayFrameCapture.image(size: CGSize(width: 16, height: 16)) {
                NSColor.black.setFill()
                CGRect(x: 0, y: 0, width: 16, height: 16).fill()
            }
        }

        movie.beginCaptureBatch(reuseFrames: true)
        for _ in 0..<24 { movie.capture(frame()) }
        XCTAssertEqual(draws, 1)
        XCTAssertEqual(movie.captureProfile.frames, 24)
        XCTAssertGreaterThan(movie.batchCompositionSeconds, 0)
        movie.capture(frame(), finalTick: true)
        XCTAssertEqual(draws, 2)
        movie.endCaptureBatch()
        XCTAssertEqual(movie.batchCompositionSeconds, 0)
        movie.capture(frame())
        XCTAssertEqual(draws, 3)
        XCTAssertEqual(movie.recorder?.encodingProfile.submittedFrames, 26)
    }

    @MainActor func testWideDeckFillsTheWindowWithoutReducingControlTargets() throws {
        let terrain = try ClassicDOSTerrain(width: 320, height: 96, solidMask: Data(repeating: 0, count: 30_720),
            steelMask: Data(repeating: 0, count: 30_720))
        let classic = ClassicSession(simulation: try ClassicDOSSimulation(terrain: terrain,
            configuration: .init(totalLemmings: 10, requiredToSave: 10, timeLimitTicks: nil, initialReleaseRate: 50,
                entrances: [.init(x: 40, y: 20)], initialSkills: [:], maximumX: 319, maximumY: 95)), width: 320, height: 96)
        let neo = NeoLemmixSession(simulation: try NeoLemmixSimulation(terrain: NeoLemmixTerrain(width: 320, height: 96),
            configuration: .init(totalLemmings: 10, requiredToSave: 10, spawnInterval: 50,
                entrances: [.init(id: 0, position: .init(x: 40, y: 20))],
                skills: Dictionary(uniqueKeysWithValues: NeoLemmixSkill.allCases.map { ($0, .finite(2)) }))), width: 320, height: 96)
        let panel = PanelView(frame: .zero)
        let speed = GameSpeedControl()
        panel.timeline.speedState = { speed.state }
        for (name, session) in [("classic", classic as any GameSession), ("neo", neo as any GameSession)] {
            panel.session = session
            var previousSkill = CGRect.zero
            var previousRewind = CGRect.zero
            for width in [CGFloat(1600), 2558, 3440] {
                panel.setFrameSize(CGSize(width: width, height: panel.height(for: width, maximumScale: 3)))
                let targets = panel.accessibleControls(owner: panel).compactMap { $0 as? GameAccessibleElement }
                let pause = try XCTUnwrap(targets.first { $0.accessibilityLabel() == "Pause" })
                let rewind = panel.timeline.rect(for: .rewind)
                for action in TimelinePanelControls.Action.allCases {
                    XCTAssertEqual(panel.timeline.rect(for: action).size, pause.localFrame.size)
                }
                let skill = panel.controlBounds
                XCTAssertEqual(skill.minX, 8, accuracy: 0.01)
                XCTAssertEqual(pause.localFrame.maxX, width - 8, accuracy: 0.01)
                XCTAssertEqual(panel.timeline.tierFrame.maxX, width - 8, accuracy: 0.01)
                XCTAssertFalse(panel.minimapBounds.intersects(panel.timeline.tierFrame))
                XCTAssertGreaterThanOrEqual(skill.width, previousSkill.width)
                XCTAssertGreaterThanOrEqual(skill.height, previousSkill.height)
                XCTAssertGreaterThanOrEqual(rewind.width, previousRewind.width)
                previousSkill = skill
                previousRewind = rewind

                var buttons: [PanelButton] = []
                panel.onButton = { buttons.append($0) }
                for (frame, x) in [(skill, skill.minX + 1), (pause.localFrame, pause.localFrame.maxX - 1)] {
                    panel.handlePointerDown(at: CGPoint(x: x, y: frame.midY))
                    panel.handlePointerUp()
                }
                XCTAssertEqual(buttons, [.skill(0), .pause])
                var timelineActions: [TimelinePanelControls.Action] = []
                panel.timeline.enabled = { $0 != .hints }
                panel.timeline.perform = { timelineActions.append($0) }
                for action in TimelinePanelControls.Action.allCases {
                    let rect = panel.timeline.rect(for: action)
                    panel.handlePointerDown(at: CGPoint(x: rect.maxX - 1, y: rect.midY))
                    panel.handlePointerUp()
                }
                XCTAssertEqual(timelineActions, [.rewind, .backward, .forward])

                panel.timeline.enabled = { _ in true }
                let hint = try XCTUnwrap(targets.first { $0.accessibilityLabel() == "Level hints" })
                let hintTarget = panel.timeline.rect(for: .hints)
                panel.handlePointerDown(at: CGPoint(x: hintTarget.midX, y: hintTarget.midY))
                panel.handlePointerUp()
                XCTAssertEqual(timelineActions.last, .hints)
                XCTAssertEqual(hint.localFrame, hintTarget)
            }
            panel.isPaused = true
            panel.speedLabel = "10×"
            try capture(panel, as: "mac-wide-\(name)-controls.png")
            panel.isPaused = false
        }

        if let artwork = try? ClassicMacArtwork(directory: repository.appendingPathComponent(".build/mac-artwork/export/lemmings")),
           let graphics = try? ClassicMainDATAssets.load(from: repository.appendingPathComponent("Content/lemming1.pc")).panel {
            let bytes = graphics.rgba(using: ClassicLemmingPalette.panelVGA)
            let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
            panel.panelImage = try XCTUnwrap(CGImage(width: graphics.width, height: graphics.height,
                bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: graphics.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            panel.session = classic
            panel.levelSize = CGSize(width: 320, height: 96)
            panel.macArtwork = artwork
            panel.interfaceArtwork = artwork
            panel.selectedSkillIndex = 7
            panel.isPaused = true
            panel.isFastForward = true
            panel.setFrameSize(CGSize(width: 1440, height: panel.height(for: 1440, maximumScale: 3)))
            try capture(panel, as: "mac-wide-classic-retina.png", scale: 2)
        }
    }

    @MainActor func testShiftNumberSelectsAndSurvivesKeyRelease() throws {
        _ = NSApplication.shared
        let speed = GameSpeedControl()
        speed.ridiculousEnabled = true
        let keys: [UInt16] = [18, 19, 20, 21, 23, 22]
        for (index, tier) in speed.state.availableSteps.enumerated() {
            let now = Double(index) + 10
            speed.press(.shift, at: now)
            speed.update(at: now + 0.4, active: true)
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift],
                timestamp: now + 0.5, windowNumber: 0, context: nil, characters: String(Array("!@#$%^")[index]),
                charactersIgnoringModifiers: String(index + 1), isARepeat: false, keyCode: keys[index]))
            XCTAssertTrue(speed.handleTierShortcut(event))
            speed.release(.shift, at: now + 0.6)
            XCTAssertEqual(speed.target, tier)
        }
        speed.variableEnabled = false
        let digit = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift],
            timestamp: 20, windowNumber: 0, context: nil, characters: "@",
            charactersIgnoringModifiers: "2", isARepeat: false, keyCode: 19))
        XCTAssertFalse(speed.handleTierShortcut(digit))
    }

    @MainActor func testNarrowPedalKeepsAccessibleAndPointerTargetsAcrossResize() throws {
        _ = NSApplication.shared
        let panel = PanelView(frame: CGRect(x: 0, y: 0, width: 699, height: 400))
        let window = NSWindow(contentRect: panel.bounds, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = panel
        defer { window.close() }
        let speed = GameSpeedControl()
        panel.variableSpeedEnabled = true
        panel.timeline.speedState = { speed.state }
        panel.onSpeedStep = { direction, time in speed.step(direction, at: time) }
        panel.onSpeedPress = { speed.pointerDown(at: $0, clickCount: $1) }
        panel.onSpeedRelease = { time in speed.release(.mouse, at: time) }
        panel.onSpeedClick = { time, _ in speed.tap(at: time) }
        var originalPedal: GameAccessibleElement?
        for width in [699, 1024, 480] {
            panel.setFrameSize(CGSize(width: width, height: 400))
            let targets = panel.accessibleControls(owner: panel).compactMap { $0 as? GameAccessibleElement }
            let pedal = try XCTUnwrap(targets.first { $0.accessibilityLabel() == "Game speed 1×" })
            if let originalPedal { XCTAssertTrue(pedal === originalPedal) }
            originalPedal = pedal
            let down = try XCTUnwrap(targets.first { $0.accessibilityLabel() == "Decrease fast speed" })
            let up = try XCTUnwrap(targets.first { $0.accessibilityLabel() == "Increase fast speed" })
            for button in [down, pedal, up] {
                XCTAssertTrue(panel.bounds.contains(button.localFrame))
                XCTAssertFalse(panel.timeline.tierFrame.intersects(button.localFrame))
            }
            XCTAssertTrue(up.accessibilityPerformPress())
            XCTAssertEqual(speed.target, 2)
            let point = CGPoint(x: pedal.localFrame.midX, y: pedal.localFrame.midY)
            panel.handlePointerDown(at: point, time: 10)
            panel.handlePointerUp(time: 10.05)
            XCTAssertEqual(speed.target, 1)
            XCTAssertTrue(pedal.accessibilityPerformPress())
            XCTAssertEqual(speed.target, 2)
            let arrow = CGPoint(x: down.localFrame.midX, y: down.localFrame.midY)
            panel.handlePointerDown(at: arrow, time: 11)
            panel.handlePointerUp(time: 11.05)
            XCTAssertEqual(speed.target, 1)
        }
        try capture(panel, as: "mac-narrow-speed-pedal.png")
    }

    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @MainActor private func capture(_ panel: PanelView, as filename: String, scale: CGFloat = 1) throws {
        let size = CGSize(width: panel.bounds.width * scale, height: panel.bounds.height * scale)
        let image = try XCTUnwrap(ReplayFrameCapture.image(size: size) {
            ReplayFrameCapture.draw(panel, in: CGRect(origin: .zero, size: size))
        })
        let render = NSBitmapImageRep(cgImage: image)
        let output = repository.appendingPathComponent(".build/status-strip-renders")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try XCTUnwrap(render.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent(filename))
    }

    @MainActor func testStripTargetsAndRenders() throws {
        _ = NSApplication.shared
        let speed = GameSpeedControl()
        let panel = PanelView(frame: CGRect(x: 0, y: 0, width: 1024, height: 300))
        let window = NSWindow(contentRect: panel.bounds, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = panel
        defer { window.close() }
        let timeline = panel.timeline
        timeline.speedState = { speed.state }
        timeline.chooseSpeed = { speed.select($0, at: 1) }
        func elements() -> [GameAccessibleElement] {
            panel.accessibleControls(owner: panel).compactMap { $0 as? GameAccessibleElement }
                .filter { $0.accessibilityLabel()?.hasPrefix("Game speed ") == true && timeline.tierFrame.contains($0.localFrame) }
        }
        for optional in [false, true] {
            speed.ridiculousEnabled = optional
            let targets = elements()
            XCTAssertEqual(targets.count, speed.state.availableSteps.count)
            XCTAssertFalse(panel.minimapBounds.intersects(timeline.tierFrame))
            let original = targets.map(\.localFrame)
            for (tier, button) in zip(speed.state.availableSteps, targets) {
                let rect = button.localFrame
                XCTAssertGreaterThanOrEqual(rect.width, 44)
                for x in [rect.minX + 0.25, rect.midX, rect.maxX - 0.25] {
                    for y in [rect.minY + 0.25, rect.midY, rect.maxY - 0.25] {
                        speed.select(tier == 1 ? 2 : 1, at: 0)
                        panel.handlePointerDown(at: CGPoint(x: x, y: y))
                        panel.handlePointerUp()
                        XCTAssertEqual(speed.target, tier)
                    }
                }
                XCTAssertEqual(elements().map(\.localFrame), original)
                XCTAssertTrue(button.accessibilityLabel()?.contains("selected") == true)
            }
        }
        try capture(panel, as: "mac-speed-tiers.png")
        var enabled = false
        timeline.canChooseSpeed = { enabled }
        let disabled = try XCTUnwrap(elements().first)
        XCTAssertFalse(disabled.isAccessibilityEnabled())
        let point = CGPoint(x: disabled.localFrame.midX, y: disabled.localFrame.midY)
        XCTAssertTrue(timeline.click(at: point))
        XCTAssertEqual(speed.target, 25)
        enabled = true
        let first = try XCTUnwrap(elements().first)
        XCTAssertTrue(first.accessibilityPerformPress())
        XCTAssertEqual(speed.target, 1)
        for width in [699, 700, 1440] {
            timeline.layoutSequelFooter(in: CGRect(x: 0, y: 0, width: width, height: 600))
            XCTAssertEqual(timeline.tierFrame.isEmpty, width < 700)
            XCTAssertFalse(timeline.frame.intersects(timeline.tierFrame))
            if width >= 700 {
                XCTAssertTrue(timeline.click(at: CGPoint(x: timeline.tierFrame.maxX - 1, y: timeline.tierFrame.midY)))
                XCTAssertEqual(speed.target, 25)
            }
            panel.setFrameSize(CGSize(width: width, height: 300))
            XCTAssertEqual(elements().count, width < 700 ? 0 : 6)
        }
        speed.variableEnabled = false
        XCTAssertTrue(elements().isEmpty)
        panel.isCRTSource = true
        speed.variableEnabled = true
        XCTAssertTrue(elements().isEmpty)
        panel.isCRTSource = false
        speed.select(25, at: 1)
        speed.update(at: 2, active: true)
        for _ in 0..<4 {
            speed.observeThroughput(elapsed: 0.25, ticks: 31, ticksPerSecond: 17)
        }
        XCTAssertEqual(speed.target, 5)
        let cappedTargets = elements()
        XCTAssertEqual(cappedTargets.count, 4)
        let fastest = try XCTUnwrap(cappedTargets.last)
        XCTAssertTrue(fastest.accessibilityLabel()?.contains("5×") == true)
        try capture(panel, as: "mac-speed-cap.png")
        speed.reset(at: 3)
        panel.handlePointerDown(at: CGPoint(x: fastest.localFrame.midX, y: fastest.localFrame.midY))
        panel.handlePointerUp()
        XCTAssertEqual(speed.target, 5)
    }
}
#endif
