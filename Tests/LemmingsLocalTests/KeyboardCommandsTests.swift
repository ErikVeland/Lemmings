#if os(macOS)
import AppKit
import LemmingsAppCore
@testable import LemmingsLocal
import NxlvKit
import XCTest

final class KeyboardCommandsTests: XCTestCase {
    @MainActor func testCompactGuideFitsItsViewportAndWrapsLongCommands() throws {
        let command = KeyboardCommand(keys: "Ctrl + Option + Shift + Cmd + Return",
            action: "Open a system dialog for the selected game, then review the available options before continuing.",
            group: NxlvKit.L10n.text("App menus"))
        let guide = KeyboardCommandsView(commands: [command])
        guide.frame.size = CGSize(width: 256, height: 290)
        guide.layoutSubtreeIfNeeded()
        let table = try XCTUnwrap(descendants(of: guide).compactMap { $0 as? NSTableView }.first)
        let scroll = try XCTUnwrap(table.enclosingScrollView)
        XCTAssertLessThanOrEqual(table.tableColumns.reduce(0) { $0 + $1.width }, scroll.contentSize.width)
        let commandRow = table.numberOfRows - 1
        XCTAssertGreaterThan(table.rect(ofRow: commandRow).height, 80)
    }

    @MainActor func testAudioFilterUsesTheMenuShortcutAndSearchUnderstandsModifierNames() throws {
        let audio = NxlvKit.L10n.text("Audio")
        let menu = NSMenu()
        let audioItem = NSMenuItem(title: audio, action: nil, keyEquivalent: "")
        let audioMenu = NSMenu(title: audio)
        audioItem.submenu = audioMenu
        menu.addItem(audioItem)
        let mute = NSMenuItem(title: "Mute", action: nil, keyEquivalent: "m")
        mute.keyEquivalentModifierMask = [.command, .option]
        audioMenu.addItem(mute)
        let menuRows = KeyboardCommand.menuCommands(in: menu)
        XCTAssertEqual(menuRows.map(\.group), [audio])
        XCTAssertEqual(menuRows.map(\.displayKeys), ["Option + Cmd + M"])

        let guide = KeyboardCommandsView(commands: menuRows + [
            .init(keys: "J", action: "DJ shuffle", group: audio),
            .init(keys: "Space", action: "Pause", group: "Gameplay"),
        ])
        let table = try XCTUnwrap(descendants(of: guide).compactMap { $0 as? NSTableView }.first)
        XCTAssertEqual(table.numberOfRows, 5)
        guide.category.selectItem(withTitle: audio)
        guide.category.sendAction(guide.category.action, to: guide.category.target)
        XCTAssertEqual(table.numberOfRows, 2)
        guide.search.stringValue = "cmd + m"
        guide.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: guide.search))
        XCTAssertEqual(table.numberOfRows, 1)
        guide.search.stringValue = "pause"
        guide.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: guide.search))
        XCTAssertEqual(table.numberOfRows, 0)
        XCTAssertFalse(table.isEnabled)
    }

    @MainActor func testGuideRendersAndRetainsDialogFocusInCompactAndWideWindows() throws {
        _ = NSApplication.shared
        let storage = try AppStorage.temporary(named: "keyboard-commands")
        let previousStore = ArcadeStore.shared
        let previousHome = GameScreen.shared.onMainMenu
        ArcadeStore.shared = ArcadeStore(storage: storage, bundledProofs: nil)
        GameScreen.shared.onMainMenu = {}
        defer {
            GameScreen.shared.dismissAll()
            GameScreen.shared.onMainMenu = previousHome
            ArcadeStore.shared = previousStore
            storage.removeTemporaryFiles()
        }
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let artwork = try ClassicMacArtwork(directory: repository.appendingPathComponent(".build/mac-artwork/export/lemmings"))
        let font = MacInterfaceRenderer(interface: try XCTUnwrap(ClassicMacUserInterface(artwork: artwork)))
        let output = repository.appendingPathComponent(".build/keyboard-commands-renders")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        try GameMenuArtwork.withRenderer(font) {
            for width: CGFloat in [320, 730, 1120] {
                let frame = CGRect(x: 0, y: 0, width: width, height: width == 320 ? 400 : 650)
                let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                let root = NSView(frame: frame)
                window.contentView = root
                let priorFocus = GameActionButton(title: "Resume")
                priorFocus.frame = CGRect(x: 20, y: 20, width: 140, height: 44)
                root.addSubview(priorFocus)
                window.makeFirstResponder(priorFocus)
                defer { GameScreen.shared.dismissAll(); window.close() }
                let keyboard = GameplayKeyboard(window: window)
                keyboard.djShuffle = {}
                keyboard.hints = {}
                keyboard.controllerEnabled = { false }
                keyboard.contextCommands = { [.init(keys: "⌘⇧O", action: "Open a system dialog for the selected game and review the available options before continuing.", group: "App menus")] }
                var opened = 0, closed = 0
                keyboard.pauseForHelp = { opened += 1; return { closed += 1 } }
                XCTAssertTrue(keyboard.commandRows.contains { $0.keys == "J" && $0.group == NxlvKit.L10n.text("Audio") })
                keyboard.showCommandList()
                keyboard.showCommandList()
                XCTAssertEqual(opened, 1)
                XCTAssertNil(window.attachedSheet)
                let page = try XCTUnwrap(GameScreen.shared.controllerPage(in: window) as? GameMenuPage)
                let guide = try XCTUnwrap(page.body.subviews.first as? KeyboardCommandsView)
                let table = try XCTUnwrap(descendants(of: guide).compactMap { $0 as? NSTableView }.first)
                let scroll = try XCTUnwrap(table.enclosingScrollView)
                let navigationRoot = try XCTUnwrap(GameScreen.shared.controllerNavigationRoot(in: window))
                let navigator = GameScreen.shared.keyboardNavigation
                navigator.focus(guide.search, in: window)
                guide.search.stringValue = "system dialog"
                guide.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: guide.search))
                XCTAssertEqual(table.numberOfRows, 2)
                XCTAssertGreaterThan(scroll.frame.height, 20)
                XCTAssertLessThanOrEqual(table.tableColumns[0].width, scroll.contentSize.width)
                for control in [guide.search, guide.category] as [NSControl] {
                    XCTAssertTrue(guide.bounds.contains(control.frame))
                    let center = CGPoint(x: control.frame.midX, y: control.frame.midY)
                    XCTAssertTrue(guide.hitTest(guide.convert(center, to: guide.superview))?.isDescendant(of: control) == true)
                }
                XCTAssertFalse(navigator.controls(in: navigationRoot).contains { $0.accessibilityIdentifier() == "navigation.home" })

                let enter = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
                XCTAssertTrue(navigator.handle(enter, in: navigationRoot, window: window) { GameScreen.shared.goBack(from: page) })
                XCTAssertTrue(window.firstResponder === table)
                XCTAssertEqual(table.selectedRow, 1)

                let bitmap = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
                root.cacheDisplay(in: root.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(
                    to: output.appendingPathComponent("commands-\(Int(width)).png"))
                page.onBack?()
                XCTAssertEqual(closed, 1)
                XCTAssertFalse(GameScreen.shared.contains(page))
                XCTAssertTrue(window.firstResponder === priorFocus)
            }
        }
    }

    @MainActor private func descendants(of root: NSView) -> [NSView] {
        root.subviews + root.subviews.flatMap { descendants(of: $0) }
    }
}
#endif
