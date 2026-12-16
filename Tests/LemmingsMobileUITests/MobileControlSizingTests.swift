import CoreGraphics
import Foundation
import ImageIO
import Testing
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

struct MobileControlSizingTests {
    private static var artwork: URL {
        if let path = ProcessInfo.processInfo.environment["LEMMINGS_CONTROLS_ARTWORK_DIR"] {
            return URL(fileURLWithPath: path)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Fonts/LixInterface"),
           FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        return URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/mac-artwork/export/lemmings")
    }

    private var pause: GameFrontEnd.Page {
        let summary = MobilePauseSummary(level: .init(index: 0, rank: "Fun", number: 1, title: "Just dig!"),
            snapshot: .init(tick: 30, released: 4, total: 20, saved: 2, required: 10, remainingSeconds: 120,
                releaseRate: 50, isComplete: false, didWin: false, isEndingRun: false, skills: []),
            activeCount: 2, ticksPerSecond: 17, speed: 1, assignedSkills: 1, supportsRewind: true,
            usedRewind: false, isReplay: false, soundtrack: "Original", track: "Track one", audio: "Music off")
        let page = MobilePauseArt.page(summary, actions: [
            .init("restart", "Restart level"), .init("inspect", "Inspect lemmings"),
            .init("controls", "Controller settings"), .init("resume", "Resume", primary: true)])
        return MobileTurnArt.page(MobilePauseArt.organizingActions(page), playerName: "ANN")
    }

    @Test func compactMenusWrapWithoutLosingAnyTargets() throws {
        let home = GameFrontEnd.Page(title: "Home", home: true, rows: [.init("games", "Choose a game")],
            footer: [.init("settings", "Settings"), .init("about", "About")])
        let long = GameFrontEnd.Page(title: "Controller", rows: [.init("long", "Geschwindigkeit zurücksetzen"),
            .init("unavailable", "Unavailable", enabled: false)], footer: [.init("back", "Back")])
        let poses = [CGSize(width: 280, height: 568), .init(width: 320, height: 568), .init(width: 667, height: 375),
                     .init(width: 667, height: 319),
                     .init(width: 834, height: 1194), .init(width: 317, height: 409), .init(width: 465, height: 261)]
        for pose in poses {
            for size in ClassicInterfaceSize.allCases {
                let scale = MobileSettingsArt.interfaceScale(size, width: pose.width)
                #expect(scale == CGFloat(size.scale))
                #expect(MobilePauseArt.interfaceScale(size, width: pose.width, height: pose.height) == scale)
                let viewport = CGSize(width: pose.width / scale, height: pose.height / scale)
                var settings = MobileSettings()
                settings.classic.interfaceSize = size
                for page in [MobileSettingsArt.page(.accessibility, settings: settings), home, long, pause,
                             MobileSettingsArt.controllerMappings(settings)] {
                    let layout = GameFrontEnd.layout(page, width: viewport.width, minimumHeight: viewport.height)
                    #expect(abs(layout.size.width * scale - pose.width) < 0.01)
                    #expect(Set(layout.targets.map(\.action.id)) == Set((page.rows + page.footer).map(\.id)))
                    for target in layout.targets {
                        let frame = target.frame
                        #expect(frame.width * scale >= 44 && frame.height * scale >= 44)
                        #expect(CGRect(origin: .zero, size: layout.size).contains(frame))
                        #expect(!frame.intersects(layout.heading))
                        #expect(layout.targets.filter { $0.frame.intersects(frame) }.count == 1)
                        let hit = layout.action(at: .init(x: frame.midX, y: frame.midY))
                        #expect(hit == (target.action.enabled ? target.action.id : nil))
                        if !page.home {
                            let inset: CGFloat = target.action.primary ? 48 : target.action.toggleValue == nil ? 24 : 52
                            #expect(GameTextLayout.height(target.action.title, width: frame.width - inset) + 8 <= frame.height)
                        }
                    }
                    if page.pause != nil {
                        for offset in [CGFloat.zero, (layout.size.height - viewport.height) / 2, layout.size.height - viewport.height] {
                            let visible = CGRect(origin: .init(x: 0, y: offset), size: viewport)
                            let pinned = MobilePauseArt.pinningFooter(layout, viewport: visible, actionIDs: ["resume"])
                            let resume = try #require(pinned.targets.first { $0.action.id == "resume" })
                            #expect(visible.contains(resume.frame))
                            #expect(pinned.action(at: .init(x: resume.frame.midX, y: resume.frame.midY)) == "resume")
                            if pose.width == 667 && offset == 0 {
                                let tool = try #require(pinned.targets.first { $0.action.id == "restart" })
                                #expect(tool.frame.maxY <= resume.frame.minY - 8)
                            }
                        }
                    }
                }
            }
        }
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: artwork.path)))
    func freshHotSeatKeepsTheStartTargetVisible() throws {
        let type = try #require(GameMenuTypography(directory: Self.artwork))
        var profiles = MobileProfiles()
        let guest = profiles.add(name: "UVA")
        let roster = MobileHotSeatRoster(host: profiles.activeID, players: [try #require(guest)],
                                         newSessionPolicy: .atFirstFail)
        let page = MobileCareerArt.hotSeat(profiles, subtitle: "", roster: roster, policy: .everyLevel,
                                           active: true, hasSaved: true)
        for (name, size) in [("phone", CGSize(width: 320, height: 568)), ("duo", .init(width: 465, height: 700)),
                             ("pad", .init(width: 834, height: 1194)), ("tv", .init(width: 1920, height: 1080))] {
            let scale = MobileSettingsArt.interfaceScale(.standard, width: size.width, television: name == "tv")
            _ = try render(page, name: name + "-new", size: size, scale: scale, type: type)
        }
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: artwork.path)))
    func renderedCaptionGrowsAtEachBitmapSize() throws {
        let type = try #require(GameMenuTypography(directory: Self.artwork))
        let menu = GameFrontEnd.Page(title: "Controls", rows: [.init("resume", "Resume", primary: true),
            .init("rate", "Decrease release rate"), .init("restart", "Restart level")])
        for (name, page, size) in [("menu", menu, CGSize(width: 320, height: 568)),
                                   ("pause", pause, CGSize(width: 667, height: 375))] {
            var previous = 0
            for setting in [ClassicInterfaceSize.standard, .large, .extraLarge] {
                let scale = page.pause == nil ? MobileSettingsArt.interfaceScale(setting, width: size.width)
                    : MobilePauseArt.interfaceScale(setting, width: size.width, height: size.height)
                let count = try render(page, name: name + "-" + setting.rawValue, size: size, scale: scale, type: type)
                #expect(count > previous)
                previous = count
            }
        }
        var editor = MobileControllerEditor()
        editor.handle("mapping.a")
        editor.handle("role.x")
        for television in [false, true] {
            let preview = MobileSettingsArt.controllerMappings(editor: editor, television: television)
            let size = television ? CGSize(width: 1920, height: 1080) : .init(width: 320, height: 568)
            let scale = MobileSettingsArt.interfaceScale(.extraLarge, width: size.width, television: television)
            let pixels = try render(preview, name: television ? "swap-tv" : "swap-phone", size: size, scale: scale, type: type)
            #expect(pixels > 0)
        }
    }

    private func render(_ page: GameFrontEnd.Page, name: String, size: CGSize, scale: CGFloat,
                        type: GameMenuTypography) throws -> Int {
        let viewport = CGRect(x: 0, y: 0, width: size.width / scale, height: size.height / scale)
        let base = GameFrontEnd.layout(page, width: viewport.width, minimumHeight: viewport.height)
        let layout = page.pause == nil ? base : MobilePauseArt.pinningFooter(base, viewport: viewport, actionIDs: ["resume"])
        let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: scale, y: -scale)
        let target = try #require(layout.targets.first { $0.action.primary })
        let visible = CGRect(x: 0, y: max(0, target.frame.maxY - viewport.height + 12),
                             width: viewport.width, height: viewport.height)
        context.translateBy(x: 0, y: -visible.minY)
        GameFrontEnd.draw(page, layout: layout, typography: type, highlighted: target.action.id, in: context)
        let image = try #require(context.makeImage())
        if let path = ProcessInfo.processInfo.environment["LEMMINGS_CONTROLS_RENDER_DIR"] {
            let url = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
            let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
        let frame = target.frame
        #expect(visible.contains(frame))
        #expect(layout.action(at: .init(x: frame.midX, y: frame.midY)) == target.action.id)
        // Count the green caption pixels inside the stone frame. Exclude the marker and focus border.
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let box = CGRect(x: frame.midX - 40, y: frame.midY - 10 - visible.minY, width: 80, height: 20)
            .applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        var count = 0
        try #require(CGRect(origin: .zero, size: size).contains(box))
        for y in Int(box.minY)..<Int(box.maxY) {
            for x in Int(box.minX)..<Int(box.maxX) {
                let index = y * context.bytesPerRow + x * 4
                let green = pixels[index + 1]
                if green > 120 && green > pixels[index] && green > pixels[index + 2] { count += 1 }
            }
        }
        return count
    }
}
