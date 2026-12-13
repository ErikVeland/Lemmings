import CoreGraphics
import Foundation
import ImageIO
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsTVCore
import NxlvKit

@main struct TVConsoleAudit {
    enum Failure: Error { case check(String) }
    static func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        if !condition() { throw Failure.check(name) }
    }
    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = root.appendingPathComponent(".build/tv-console/renders")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        guard let original = GameMenuTypography(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings")) else {
            throw Failure.check("Missing bitmap artwork")
        }
        let typography = GameMenuTypography(interface: original.interface,
            homeLogos: GameHomeLogoArt(resources: root.appendingPathComponent(".build/tv-console/runtime/resources")))
        guard let font = typography.font(.small) else { throw Failure.check("Missing bitmap font") }
        let wordWidth = GameTextLayout.width(of: "LEMMINGS", font: font)
        try check(GameTextLayout.lines("CLASSIC LEMMINGS", width: wordWidth, font: font, preservesWords: true)
            == ["CLASSIC", "LEMMINGS"], "Captions wrap between complete words")
        let longCaption = GameTextLayout.lines("EXCEPTIONALLYLONGLEMMINGSWORD", width: wordWidth, font: font, preservesWords: true)
        try check(longCaption.count == 1 && longCaption[0].hasSuffix("..."), "An oversized token is elided on one line")
        try validateStoneDepth(typography: typography)
        let families: [GameFrontEnd.Action] = [
            .init("family.classic", "Classic Lemmings  120/120"), .init("family.ohNo", "Oh No! More Lemmings  100/100"),
            .init("family.holiday", "Holiday Lemmings  64/64"), .init("family.ohYes", "Oh Yes! More Lemmings  60/60"),
            .init("family.fan", "Fan-made Lemmings  10/1000"), .init("family.neo", "NeoLemmix  25/1000"),
            .init("l2", "Lemmings 2", gameLogo: .lemmings2), .init("l3", "All New World of Lemmings", gameLogo: .lemmings3)]
        let viewports: [(String, CGSize)] = [("720", .init(width: 1280, height: 720)), ("1080-safe", .init(width: 1728, height: 972)),
            ("1080", .init(width: 1920, height: 1080)), ("4k-safe", .init(width: 3456, height: 1944))]
        var captures = 0, settingsPages = 0, scrollableSettings = 0
        let longReading = GameFrontEnd.Page(title: "Help", details: [String(repeating: "A long line of game instructions. ", count: 180)],
            footer: [.init("back", "Back")])
        let readingLayout = GameFrontEnd.layout(longReading, width: 720, minimumHeight: 340)
        let stops = TVMenuPresentation.readingStops(in: readingLayout, viewportHeight: 340, pinnedHeight: 0)
        try check(stops.count > 2, "Long paragraphs have intermediate directional targets")
        try check(stops.first?.minY == readingLayout.details.first?.minY
            && stops.last?.maxY == readingLayout.details.last?.maxY, "Reading targets span the whole paragraph")
        try check(stops.allSatisfy { $0.height < 340 / 2 }, "Reading targets leave context on the screen")
        try check(TVMenuPresentation.readingStops(in: readingLayout,
            viewportHeight: readingLayout.size.height, pinnedHeight: 0).isEmpty, "Short pages have no extra focus stops")
        let pinnedStops = TVMenuPresentation.readingStops(in: readingLayout, viewportHeight: 340, pinnedHeight: 150)
        try check(pinnedStops.count > stops.count && pinnedStops.allSatisfy { $0.height <= 64 },
            "The pinned pause footer leaves room to move through its content")
        for (name, viewport) in viewports {
            for size in ClassicInterfaceSize.allCases {
                let preferred = MobileSettingsArt.interfaceScale(size, width: viewport.width, television: true)
                for saved in 0...3 {
                    for disabled in [false, true] {
                        let libraries = families.map { action in var action = action; action.enabled = !disabled; return action }
                        let resume = (0..<saved).map { GameFrontEnd.Action("resume.\($0)", ["Resume journey - ABC", "Resume level - ABC", "Resume playlist  12/120"][$0]) }
                        let continuation = resume.first ?? .init("journey", "Start journey", enabled: !disabled)
                        var page = TVMenuPresentation.homePage(MobileHomeArt.page(continueAction: continuation,
                            initials: saved == 3 ? "ABC v DEF v GHI v JKL" : "LEM", subtitle: "Catalogue ready",
                            television: true, quickPlayAvailable: !libraries.allSatisfy { !$0.enabled }))
                        page.footer.append(.init("about", "About"))
                        let scale = TVMenuPresentation.homeScale(preferred, page: page, width: viewport.width, height: viewport.height)
                        let layout = TVMenuPresentation.homeLayout(page, width: viewport.width / scale, height: viewport.height / scale)
                        let label = "\(name)-home-\(size.rawValue)-saved\(saved)-disabled\(disabled)"
                        try validate(page, layout: layout, viewport: viewport, scale: scale, name: label)
                        let primary = layout.targets.first
                        try check(primary?.action.primary == true && layout.targets.dropFirst().allSatisfy {
                            $0.frame.minY >= primary?.frame.maxY ?? .zero
                        }, label + " primary action appears above its destinations")
                        try render(page, layout: layout, scale: scale, viewport: viewport, typography: typography, output: output, name: label)
                        captures += 1
                    }
                }
                let play = MobileHomeArt.playPage(journey: .init("journey", "Start journey"),
                    resume: [.init("resume", "Resume level"), .init("resumePlaylist", "Resume playlist  12/120")],
                    families: families, television: true)
                let playScale = TVMenuPresentation.homeScale(preferred, page: play, width: viewport.width, height: viewport.height)
                let playLayout = TVMenuPresentation.homeLayout(play, width: viewport.width / playScale, height: viewport.height / playScale)
                let playLabel = "\(name)-play-\(size.rawValue)"
                try validate(play, layout: playLayout, viewport: viewport, scale: playScale, name: playLabel, scrolls: true)
                try check(Set(playLayout.targets.map(\.action.id)) == Set((play.rows + play.footer).map(\.id)), playLabel + " includes all routes")
                for target in playLayout.targets where target.action.gameLogo == nil {
                    let width = target.frame.width - (target.action.primary ? 48 : 24)
                    try check(target.action.title.split(whereSeparator: \.isWhitespace).allSatisfy {
                        GameTextLayout.width(of: String($0), font: font) <= width
                    }, playLabel + " keeps whole words in " + target.action.id)
                }
                try render(play, layout: playLayout, scale: playScale, viewport: viewport, typography: typography, output: output, name: playLabel)
                captures += 1
                let welcome = MobileCareerArt.firstPlayer(initials: "", portrait: 0, status: "", busy: false, television: true)
                let welcomeLayout = GameFrontEnd.layout(welcome, width: viewport.width / preferred, minimumHeight: viewport.height / preferred)
                let welcomeLabel = "\(name)-welcome-\(size.rawValue)"
                try validate(welcome, layout: welcomeLayout, viewport: viewport, scale: preferred, name: welcomeLabel, scrolls: true)
                try check(welcomeLayout.targets.contains { $0.action.id == "firstPlay" && $0.action.primary && $0.action.enabled }, welcomeLabel + " can play with default initials")
                try render(welcome, layout: welcomeLayout, scale: preferred, viewport: viewport, typography: typography, output: output, name: welcomeLabel)
                captures += 1
                var settings = MobileSettings()
                settings.classic.interfaceSize = size
                var sources = [MobileSettingsArt.groups(television: true)]
                for group in MobileSettingsGroup.allCases where group != .deskClock {
                    var page = MobileSettingsArt.page(group, settings: settings, displayAvailable: true, television: true)
                    page.televisionGrid = true
                    if group == .controller {
                        page.rows += [.init("setting.tvAim", "Aim sensitivity: 200%"), .init("setting.tvDeadZone", "Stick dead zone: 35%"),
                            .init("setting.tvTriggerFeedback", "Adaptive triggers", selected: true)]
                    }
                    sources.append(page)
                }
                var mappings = MobileSettingsArt.controllerMappings(settings, television: true)
                mappings.televisionGrid = true
                sources.append(mappings)
                var soundtrack = GameFrontEnd.Page(title: "Soundtrack", subtitle: "8/12", rows: (0..<12).map {
                    .init("lib.\($0)", "Original soundtrack \($0)  Included", enabled: $0 >= 8, selected: $0 < 8)
                }, details: ["Original soundtrack credits"], footer: [.init("settingsGroup.audio", "Back")])
                soundtrack.televisionGrid = true
                sources.append(soundtrack)
                for (sourceIndex, source) in sources.enumerated() {
                    let page = MobileTurnArt.page(source, playerName: "ABC")
                    let layout = GameFrontEnd.layout(page, width: viewport.width / preferred, minimumHeight: viewport.height / preferred)
                    let label = "\(name)-settings-\(sourceIndex)-\(size.rawValue)"
                    try validate(page, layout: layout, viewport: viewport, scale: preferred, name: label, scrolls: true)
                    let ids = layout.targets.map(\.action.id)
                    try check(ids == source.rows.map(\.id) + source.orderedFooter.map(\.id), label + " all settings and their actions in order")
                    try check(layout.details.count == page.details.count, label + " keeps its notes and credits")
                    try render(page, layout: layout, scale: preferred, viewport: viewport, typography: typography, output: output, name: label)
                    if layout.size.height * preferred > viewport.height { scrollableSettings += 1 }
                    captures += 1; settingsPages += 1
                }
            }
        }
        try check(scrollableSettings > 0, "Long settings lists use the scroll viewport")
        print("PASS \(captures) TV renders, including \(settingsPages) settings views (\(scrollableSettings) scrollable). Captions, focus stops, disabled states and hit targets checked.")
    }

    static func validateStoneDepth(typography: GameMenuTypography) throws {
        let width = 270, height = 88
        let target = CGRect(x: 14, y: 13, width: 114, height: 58)
        let neighbour = target.offsetBy(dx: 124, dy: 0)
        let caption = target.insetBy(dx: 14, dy: 14)
        for shape in [GameControlShape.square, .rounded] {
            let silhouette = shape.path(in: target)
            let innerFace = shape.path(in: target, inset: 10)

            func sample(television: Bool = false, raised: Bool = false, recessed: Bool = false) throws -> CGContext {
                guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.check("Depth bitmap") }
                context.translateBy(x: 0, y: CGFloat(height))
                context.scaleBy(x: 1, y: -1)
                GameStoneArt.draw(in: context, frame: neighbour, selected: false, pixel: 1, shape: shape, television: true)
                GameStoneArt.draw(in: context, frame: target, selected: true, pixel: 1, shape: shape, television: television)
                if raised { GameStoneArt.drawTVDepth(in: context, frame: target, shape: shape, raised: true) }
                if recessed { GameDisplayArt.drawTVRecess(in: context, frame: target, shape: shape) }
                GameTextLayout.draw("PLAY", in: caption, typography: typography, palette: .green, context: context)
                return context
            }

            let samples = [try sample(), try sample(television: true), try sample(raised: true), try sample(recessed: true)]
            defer { withExtendedLifetime(samples) {} }
            let pixels = samples.compactMap { $0.data?.assumingMemoryBound(to: UInt32.self) }
            try check(pixels.count == samples.count, "Depth bitmap pixels")
            var idleChanges = 0, raisedChanges = 0, recessChanges = 0
            for y in 0..<height {
                for x in 0..<width {
                    let index = y * width + x
                    let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
                    let idleChanged = pixels[0][index] != pixels[1][index]
                    let raisedChanged = pixels[1][index] != pixels[2][index]
                    let recessChanged = pixels[0][index] != pixels[3][index]
                    if !silhouette.contains(point) || innerFace.contains(point) || caption.contains(point) {
                        try check(!idleChanged && !raisedChanged && !recessChanged,
                                  "Depth preserves the caption, face, gaps and neighbouring button")
                    } else {
                        if idleChanged { idleChanges += 1 }
                        if raisedChanged { raisedChanges += 1 }
                        if recessChanged { recessChanges += 1 }
                    }
                }
            }
            try check(idleChanges >= Int(target.width), "TV stone has visible side walls at rest")
            try check(raisedChanges >= Int(target.width), "Focus raises the TV stone")
            try check(recessChanges >= Int(target.width), "TV readouts have visible recessed walls")
        }
        print("PASS square and rounded TV controls and recesses preserve captions, faces, gaps and neighbours")
    }

    static func validate(_ page: GameFrontEnd.Page, layout: GameFrontEnd.Layout, viewport: CGSize, scale: CGFloat, name: String,
                         scrolls: Bool = false) throws {
        try check(scrolls || layout.size.height * scale <= viewport.height + 0.01, name + " fits screen: \(layout.size.height * scale) > \(viewport.height)")
        let visible = CGRect(origin: .zero, size: layout.size)
        try check(visible.contains(layout.heading), name + " title")
        if !page.subtitle.isEmpty { try check(visible.contains(layout.subtitle), name + " subtitle") }
        for (index, target) in layout.targets.enumerated() {
            try check(visible.contains(target.frame) && layout.board.contains(target.frame), name + " contains " + target.action.id)
            try check(target.frame.width * scale >= 44 && target.frame.height * scale >= 44, name + " target size")
            try check(!layout.targets.dropFirst(index + 1).contains { target.frame.intersects($0.frame) }, name + " target overlap")
            try check(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == (target.action.enabled ? target.action.id : nil), name + " hit test")
            if target.action.gameLogo == nil && !["settings", "whatsNew"].contains(target.action.id) {
                let height = GameTextLayout.height(target.action.title, width: target.frame.width - (target.action.primary ? 48 : 24))
                try check(height <= target.frame.height - 4, name + " complete caption " + target.action.id)
            }
        }
    }
    static func render(_ page: GameFrontEnd.Page, layout: GameFrontEnd.Layout, scale: CGFloat, viewport: CGSize,
                       typography: GameMenuTypography, output: URL, name: String) throws {
        guard let context = CGContext(data: nil, width: Int(viewport.width), height: Int(viewport.height), bitsPerComponent: 8,
            bytesPerRow: Int(viewport.width) * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.check("Bitmap") }
        context.translateBy(x: 0, y: viewport.height); context.scaleBy(x: scale, y: -scale)
        GameFrontEnd.draw(page, layout: layout, typography: typography,
            highlighted: layout.targets.first { $0.action.enabled && $0.action.primary }?.action.id
                ?? layout.targets.first { $0.action.enabled }?.action.id, fullButtonFocus: true, in: context)
        guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent(name + ".png") as CFURL,
            "public.png" as CFString, 1, nil) else { throw Failure.check("PNG") }
        CGImageDestinationAddImage(destination, image, nil)
        try check(CGImageDestinationFinalize(destination), "PNG export")
    }
}
