import CoreGraphics
import Foundation
import ImageIO
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import Testing
@testable import LemmingsMobileUI

struct NeoLemmixIntroductionTests {
    private func lesson(_ text: String) throws -> NeoLemmixLesson {
        let source = """
        TITLE First rescue
        AUTHOR Course author
        LEMMINGS 1
        SAVE_REQUIREMENT 1
        WIDTH 160
        HEIGHT 80
        $SKILLSET
          DIGGER 5
        $END
        $PRETEXT
          LINE Walk to the exit.
          LINE
          LINE Press [HOTKEY:Pause].
          LINE
          LINE \(text)
        $END
        $POSTTEXT
          LINE Secret solution.
        $END
        """
        let level = try #require(NxlvLevel(text: source))
        return try #require(NeoLemmixLesson(level: level))
    }

    @Test func openingUsesTheActiveInputAndKeepsSpoilersOutOfSpeech() throws {
        let notes = try lesson("Press [HOTKEY:Unsupported].")
        var settings = ClassicSettings()
        settings.controllerMappings = ControllerBindings.swapping([:], physical: .b, role: .a)
        let pad = NeoLemmixLessonArt.controller(settings, device: .init(names: [.a: "South", .b: "East"]),
                                                 television: false)
        let inputs: [(NeoLemmixLesson.Input, String, String)] = [
            (.mouse, "Click", "Space"), (.touch, "Tap", "Pause"),
            (.remote, "Select", "Play/Pause"), (pad, "East", "South")
        ]
        for (input, assignment, pause) in inputs {
            let stage = try #require(notes.stage(for: input))
            let deck = LevelHintDeck.practice(title: "First rescue", skills: ["digger"]).addingLesson(stage)
            let spoken = deck.presentation(at: 0).accessibilityText.lowercased()
            for expected in ["Course author", "Walk to the exit", "Digger", "lemming", assignment, pause, "retry"] {
                #expect(spoken.contains(expected.lowercased()), "\(expected) missing from \(spoken)")
            }
            #expect(!spoken.contains("hotkey") && !spoken.contains("secret") && !spoken.contains("no level-specific"))
            #expect(!deck.checked && deck.stages.count > 1 && stage.moves.isEmpty)
        }
        let long = try lesson(String(repeating: "x\u{202E}", count: 10_000))
        let bounded = try #require(long.stage(for: .touch)).body
        #expect(bounded.utf8.count < 4096 && !bounded.contains("\u{202E}"))
    }

    @Test func firstUnfinishedUsesStableIDsAndKeepsResumeSeparateFromReplay() throws {
        let root = FileManager.default.temporaryDirectory
        func pack(_ id: String, _ ids: [String]) -> NeoLemmixPack {
            .init(rootURL: root, id: id, title: NeoLemmixStarter.title, author: nil, sourceRevision: "rev",
                  levels: ids.map { .init(url: root, relativePath: $0, groups: [], title: $0, levelID: $0,
                                            sourceRevision: "revision-\($0)") })
        }
        let original = pack("intro", ["one", "two", "three"])
        let ids = original.levels.map { LevelCatalogueIdentity(engine: .neolemmix, packID: original.id, levelID: $0.levelID) }
        let wins = Set([ids[0], ids[2]])
        func destination(_ pack: NeoLemmixPack, _ wins: Set<LevelCatalogueIdentity>,
                         saved: LevelCatalogueIdentity? = nil, missing: String? = nil) -> NeoLemmixStarter.Destination {
            NeoLemmixStarter.destination(in: pack, wins: wins, saved: saved, available: { $0.levelID != missing })
        }
        #expect(destination(original, []) == .play(0))
        #expect(destination(original, wins) == .play(1))
        #expect(destination(original, wins, saved: ids[2]) == .resume(2))
        #expect(destination(original, Set(ids)) == .browse)
        #expect(destination(original, wins, missing: "two") == .browse)
        #expect(destination(original, wins, saved: ids[2], missing: "three") == .browse)
        #expect(destination(pack("intro", ["two", "one"]), wins) == .play(0))
        #expect(destination(pack("other", ["one", "three"]), wins, saved: ids[0]) == .play(0))
    }

    @Test func coldIntroductionMenuMatchesTheBundledLessonOrder() async throws {
        let resources = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: resources) }
        let root = resources.appendingPathComponent("NeoLemmix")
        let pack = root.appendingPathComponent("levels/" + NeoLemmixStarter.directoryName)
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("styles/default"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("License.txt"))
        try "TITLE \(NeoLemmixStarter.title)\n".write(to: pack.appendingPathComponent("info.nxmi"), atomically: true, encoding: .utf8)
        try "LEVEL b.nxlv\nLEVEL a.nxlv\n".write(to: pack.appendingPathComponent("levels.nxmi"), atomically: true, encoding: .utf8)
        for name in ["a", "b"] {
            let level = "TITLE \(name)\nWIDTH 160\nHEIGHT 80\nLEMMINGS 1\nSAVE_REQUIREMENT 1\n"
            try level.write(to: pack.appendingPathComponent(name + ".nxlv"), atomically: true, encoding: .utf8)
        }
        let unrelated = root.appendingPathComponent("levels/Sibling")
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: true)
        try "TITLE Not the introduction\n".write(to: unrelated.appendingPathComponent("info.nxmi"),
            atomically: true, encoding: .utf8)
        try "LEVEL other.nxlv\n".write(to: unrelated.appendingPathComponent("levels.nxmi"),
            atomically: true, encoding: .utf8)
        try "TITLE Other lesson\nWIDTH 160\nHEIGHT 80\nLEMMINGS 1\nSAVE_REQUIREMENT 1\n".write(
            to: unrelated.appendingPathComponent("other.nxlv"), atomically: true, encoding: .utf8)
        #expect(NeoLemmixStarter.menuTitle(for: nil) == GameLocalisation.text("Introduction"))
        let source = try #require(NeoLemmixStarter.librarySource(in: resources))
        let discovered = NeoLemmixLibrary.discover([source])
        let desktop = try #require(NeoLemmixStarter.bundledPack(in: discovered, resources: resources))
        let loaded = await NeoLemmixMobileLibrary.Introduction.loadBundled(in: resources)
        let mobile = try #require(loaded)
        #expect(desktop.pack == mobile.pack)
        #expect(discovered.count == 2)
        let isolated = try NeoLemmixMobileLibrary(bundledIntroductionIn: resources,
            storage: MobileStorage(directory: resources.appendingPathComponent("TestProgress")), isolatesProgress: true)
        #expect(isolated.levels.map(\.title) == ["b", "a"])
        #expect(isolated.cataloguePacks.count == 1)
        #expect(isolated.introduction?.pack == desktop.pack)
        #expect(try isolated.checkpointLevelIdentifier(at: 0) == "neolemmix/\(desktop.pack.id)/\(desktop.pack.levels[0].levelID)")
        let ids = mobile.pack.levels.map { LevelCatalogueIdentity(engine: .neolemmix, packID: mobile.pack.id, levelID: $0.levelID) }
        let next = mobile.destination(wins: [ids[0]], checkpoint: nil)
        #expect(next == .play(1))
        #expect(NeoLemmixStarter.menuTitle(for: next) == NeoLemmixStarter.Destination.play(1).title)
        #expect(mobile.destination(wins: [], checkpoint: nil) == .play(0))
        #expect(mobile.destination(wins: Set(ids), checkpoint: nil) == .browse)
    }

    @Test func optionalGuideKeepsDirectPlayAndLibraryAvailableAtAllSizes() throws {
        let stage = try #require(lesson("Choose a skill.").stage(for: .touch))
        for scale: CGFloat in [1, 2] {
            let guide = NeoLemmixLessonArt.guidedPage(stage, textScale: scale)
            #expect(guide.backActionID == "1" && guide.footer.map(\.id) == ["0", "1"])
            let profile = MobileCareerArt.firstPlayer(initials: "LEM", portrait: 2, status: "", busy: false,
                                                       textScale: scale, offersIntroduction: true)
            #expect(profile.footer.map(\.id) == ["firstPlay", "firstGuide", "firstLibrary"])
            #expect(profile.footer.filter(\.primary).map(\.id) == ["firstPlay"])
            #expect(profile.rows.contains { $0.id == "cloudSaves" && $0.enabled })
            for size in [CGSize(width: 320, height: 568), .init(width: 390, height: 844), .init(width: 495, height: 720),
                         .init(width: 744, height: 1133), .init(width: 1920, height: 1080)] {
                for page in [profile, guide] {
                    let layout = GameFrontEnd.layout(page, width: size.width, minimumHeight: size.height)
                    for action in page.footer {
                        let frame = try #require(layout.targets.first { $0.action.id == action.id }?.frame)
                        #expect(frame.height >= 44 && frame.width >= 44)
                        #expect(CGRect(origin: .zero, size: layout.size).contains(frame))
                        #expect(layout.action(at: CGPoint(x: frame.midX, y: frame.midY)) == action.id)
                        #expect(layout.targets.filter { $0.frame.intersects(frame) }.count == 1)
                    }
                }
            }
        }
        let busy = MobileCareerArt.firstPlayer(initials: "LEM", portrait: 2, status: "", busy: true, offersIntroduction: true)
        #expect((busy.footer + busy.rows).allSatisfy { !$0.enabled })
        let other = MobileCareerArt.firstPlayer(initials: "LEM", portrait: 2, status: "", busy: false)
        #expect(other.footer.map(\.id) == ["firstPlay"])
    }

    private static let resources = ProcessInfo.processInfo.environment["LEMMINGS_MOBILE_BUNDLED_RESOURCES"]

    @Test(.enabled(if: resources != nil, "Requires bundled NeoLemmix resources"))
    func bundledLessonsPreserveTheCheckpointAndOpenAtTheRightCatalogueOffset() throws {
        let resources = URL(fileURLWithPath: try #require(Self.resources))
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let library = try NeoLemmixMobileLibrary(directory: resources.appendingPathComponent("NeoLemmix"),
            storage: MobileStorage(directory: scratch), isolatesProgress: true)
        let intro = try #require(library.introduction).pack
        #expect(intro.levels.count == 120)
        let first = try #require(library.firstStarterIndex)
        let wins = Set([LevelCatalogueIdentity(engine: .neolemmix, packID: intro.id, levelID: intro.levels[0].levelID)])
        #expect(library.introductionDestination(wins: wins, checkpoint: nil) == .play(first + 1))
        #expect(library.introductionDestination(wins: [], checkpoint: nil) == .play(first))
        let session = try #require(library.loadPreviewLevel(at: first).session as? NeoLemmixMobileSession)
        let start = session.snapshot
        let saved = MobileCheckpointEnvelope(runID: UUID(), engine: session.engineIdentifier,
            engineFingerprint: session.engineFingerprint, levelIdentifier: session.levelIdentifier, levelIndex: first,
            levelFingerprint: session.levelFingerprint, tick: start.tick, selectedControl: 0,
            camera: .init(origin: .init(x: 13, y: 3), zoom: 1.5), payload: try session.checkpointPayload())
        #expect(library.introductionDestination(wins: wins, checkpoint: saved) == .resume(first))
        var queued = saved
        queued.journeyContext = .init(runID: UUID(), position: 1)
        #expect(library.introductionDestination(wins: wins, checkpoint: queued) == .play(first + 1))
        let lesson = try #require(session.lesson?.stage(for: .touch))
        #expect(lesson.body.contains("IchoTolot"))
        #expect(lesson.body.lowercased().contains("digger"))
        let page = NeoLemmixLessonArt.guidedPage(lesson)
        try render(page, name: "lesson")
        try render(MobileCareerArt.firstPlayer(initials: "LEM", portrait: 2, status: "", busy: false,
                                               offersIntroduction: true), name: "profile")
        #expect(start == session.snapshot)
        let restored = try library.loadPreviewLevel(at: first).session
        try restored.restoreCheckpointPayload(saved.payload)
        session.tick()
        restored.tick()
        #expect(session.snapshot == restored.snapshot)
        #expect(!FileManager.default.fileExists(atPath: scratch.path))
        var count = 0
        for level in intro.levels {
            let parsed = try #require(NxlvLevel(text: String(contentsOf: level.url, encoding: .utf8)))
            guard !parsed.preTextBlocks.isEmpty else { continue }
            count += 1
            let opening = try #require(NeoLemmixLesson(level: parsed, packAuthor: intro.author))
            for input in [NeoLemmixLesson.Input.mouse, .touch, .remote] {
                if let stage = opening.stage(for: input) {
                    #expect(!stage.body.lowercased().contains("hotkey"))
                }
            }
        }
        #expect(count == 104)
    }

    private func render(_ page: GameFrontEnd.Page, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["LEMMINGS_INTRO_RENDER_DIR"] else { return }
        let artwork = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/mac-artwork/export/lemmings")
        let type = try #require(GameMenuTypography(directory: artwork))
        let layout = GameFrontEnd.layout(page, width: 390, minimumHeight: 844)
        let height = Int(layout.size.height.rounded(.up))
        let context = try #require(CGContext(data: nil, width: 390, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        GameFrontEnd.draw(page, layout: layout, typography: type, highlighted: page.footer.first?.id, in: context)
        let url = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
        let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(file, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(file))
    }
}
