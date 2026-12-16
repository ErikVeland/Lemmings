import CoreGraphics
import Foundation
import ImageIO
import LemmingsAudio
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

@main struct TVHUDAudit {
    enum Failure: Error { case check(String) }
    static func check(_ value: @autoclosure () -> Bool, _ name: String) throws {
        if !value() { throw Failure.check(name) }
    }

    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = root.appendingPathComponent(".build/tv-hud/renders")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        guard let typography = GameMenuTypography(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings")) else {
            throw Failure.check("Missing shipped bitmap lettering")
        }
        try validateFocus(typography: typography, output: output)
        try validateTactileFocus(output: output)
        try validateDuoHeader(typography: typography)
        let ports = root.appendingPathComponent("Sources/Ports").resolvingSymlinksInPath()
        let library = try ClassicMobileLibrary(directory: ports.appendingPathComponent("lemmings_dos_1991-07-30"))
        let classic = try library.loadLevel(at: 0).session
        let panel = classic.panelFrame.flatMap(MobileBitmapRenderer.image)
        let poses: [(Double, Double, MobileInsets, Bool)] = [
            (1280, 720, .init(top: 36, left: 64, bottom: 36, right: 64), true),
            (1920, 1080, .init(top: 54, left: 96, bottom: 54, right: 96), true),
            (3840, 2160, .init(top: 108, left: 192, bottom: 108, right: 192), true),
            (320, 568, .init(top: 20), false),
            (390, 844, .init(top: 59, bottom: 34), false),
            (844, 390, .init(left: 59, bottom: 21, right: 59), false),
            (768, 1024, .init(top: 20, bottom: 20), false),
            (1024, 768, .init(top: 20, bottom: 20), false)
        ]
        let storage = MobileStorage(directory: output.appendingPathComponent("fixture-saves"))
        let nativeLibraries: [String: any MobileGameLibrary] = [
            "classic": library,
            "lemmings2": try Lemmings2MobileLibrary(directory: ports.appendingPathComponent("Lemm2"), storage: storage),
            "lemmings3": try Lemmings3MobileLibrary(directory: ports.appendingPathComponent("LEM3CD"), storage: storage)
        ]
        var captures = 0
        for (width, height, insets, television) in poses {
            for engine in ["classic", "neolemmix", "lemmings2", "lemmings3"] {
                let native = try nativeLibraries[engine]?.loadLevel(at: 0).session
                let artwork = try native?.render(highlight: nil)
                let playfield = artwork.flatMap(MobileBitmapRenderer.image)
                let nativePanel = native?.panelFrame.flatMap(MobileBitmapRenderer.image)
                let rate = engine == "classic" || engine == "neolemmix" ? 50 : nil
                let skills = engine == "lemmings3" ? 5 : 8
                for state in ["running", "paused", "fraction", "half", "critical", "safe", "failed", "nuking"] {
                    let saved = state == "fraction" ? 1 : state == "half" ? 40 : state == "safe" ? 80 : 0
                    let lost = state == "failed" ? 80 : state == "critical" ? 20 : state == "half" ? 10 : 0
                    let required = engine == "lemmings2" || engine == "lemmings3" ? 1 : 60
                    let score = AttemptScore(rescue: saved * 90, proximity: state == "running" ? 0 : 185,
                        solved: saved >= required ? required * 180 : 0)
                    let snapshot = MobileGameSnapshot(tick: 510, released: 80, total: 80, saved: saved,
                        required: required, remainingSeconds: engine == "neolemmix" ? nil : 97,
                        releaseRate: rate, isComplete: state == "failed" || state == "safe", didWin: state == "safe",
                        isEndingRun: state == "nuking", skills: (0..<skills).map {
                            .init(name: ["Climber", "Floater", "Bomber", "Blocker", "Builder", "Basher", "Miner", "Digger"][$0], count: 10)
                        }, attemptScore: score)
                    let active = max(0, 80 - saved - lost)
                    let death = FailureMoodDecision.deathCounter(saved: saved, active: active, unreleased: 0,
                        required: required, total: 80, isComplete: snapshot.isComplete, didWin: snapshot.didWin)
                    let details = MobileHUDRenderer.StatusDetails(lostCount: lost, deathCounter: death, engineIdentifier: engine)
                    let paused = state == "paused"
                    let speed = state == "nuking" ? 4.0 : 1
                    let layout = MobileHUDLayout.make(container: .init(width: width, height: height),
                        safeArea: insets,
                        hasRate: rate != nil, skillCount: skills, supportsRewind: true, hasPlayer: true,
                        engineIdentifier: engine, showsMenuButton: !television, television: television).addingHintButton()
                    let baseline = MobileHUDLayout.make(container: .init(width: width, height: height),
                        safeArea: insets,
                        hasRate: rate != nil, skillCount: skills, supportsRewind: true, hasPlayer: true,
                        engineIdentifier: engine, showsMenuButton: !television)
                    let lines = MobileHUDRenderer.televisionStatusLines(snapshot: snapshot, details: details,
                        engineIdentifier: engine, paused: paused, speed: speed)
                    let label = "\(Int(width))-\(engine)-\(state)"
                    let header = layout.interface.statusFrame
                    try check(layout.interface.controlFrames.count == baseline.interface.controlFrames.count
                        && layout.panel == baseline.panel, label + " same controls and panel style")
                    try check(!baseline.television && baseline.interface.statusFrame.height == 44 && header.height == 44, label + " single-row header")
                    try check(header.minY == layout.interface.safeFrame.minY && header.maxY == layout.interface.playfieldFrame.minY,
                              label + " status stays above gameplay")
                    try check(lines[0].contains("(\(saved * 100 / 80)%)") && lines[1].contains(death.visible), label + " percent and Mac failure count")
                    try check(lines[0].contains(AttemptScoreText.total(score)), label + " accessible attempt score")
                    try check(lines[1].contains("LOST \(lost)"), label + " actual deaths")
                    try check((rate == nil) == !lines[1].contains("RATE"), label + " native rate support")
                    if engine == "lemmings3" { try check(lines[0].contains("LEFT 0"), label + " reserve") }
                    for line in television ? lines : [] {
                        try check(typography.width(of: GameMenuTypography.menuText(line), face: .small, scale: 1) <= header.width - 16,
                                  label + " complete caption: " + line)
                        try check(typography.height(of: line, face: .small, scale: 1) <= 28, label + " caption height")
                    }
                    let targets = MobileHUDRenderer.targets(layout: layout, snapshot: snapshot, selectedSkill: 0,
                        paused: paused, speed: speed, endRunArmed: false)
                    try check(targets.contains { $0.action == .menu } == !television, label + " platform Menu")
                    try check(targets.filter { $0.action == .hints }.count == (snapshot.isComplete ? 0 : 1),
                              label + " direct Hint target during gameplay")
                    try check(!MobileHUDRenderer.targets(layout: layout, snapshot: snapshot, selectedSkill: 0,
                        paused: paused, speed: speed, endRunArmed: false, readOnly: true).contains { $0.action == .hints },
                        label + " no replay Hint target")
                    if let hint = targets.first(where: { $0.action == .hints }) {
                        try check(!targets.contains { $0.action != .hints && $0.inputFrame.intersects(hint.inputFrame) },
                                  label + " separate Hint target")
                    }
                    if television, let bank = layout.portrait?.skills, let map = layout.minimapFrame,
                       let endRun = targets.first(where: { $0.action == .endRun }),
                       let step = targets.first(where: { $0.action == .step }) {
                        try check(endRun.inputFrame.minX - bank.maxX >= 9.99, label + " skills-to-transport gap")
                        try check(map.minX - step.inputFrame.maxX >= 9.99, label + " steps-to-map gap")
                        try check(bank.minY - map.maxY >= 9.99, label + " gap between HUD rows")
                    }
                    for target in targets {
                        let statusRect = CGRect(x: header.x, y: header.y, width: header.width, height: header.height)
                        try check(!target.inputFrame.intersects(statusRect), label + " header cannot activate controls")
                        try check(target.inputFrame.width >= 44 && target.inputFrame.height >= 44, label + " target size")
                        let centre = CGPoint(x: target.inputFrame.midX, y: target.inputFrame.midY)
                        try check(targets.first(where: { $0.inputFrame.contains(centre) })?.action == target.action,
                                  label + " unambiguous activation centre")
                    }
                    let identity = MobileHUDRenderer.statusFrames(layout: layout, hasPlayer: true)
                    try check(identity.player?.height == 44 && identity.counters.height == 44
                        && identity.player?.midY == identity.counters.midY, label + " owner and counters share one line")
                    let fields = MobileHUDRenderer.statusFields(in: identity.counters, snapshot: snapshot, details: details,
                        engineIdentifier: engine, paused: paused, speed: speed, typography: typography)
                    try check(fields.contains { $0.id == "score" && $0.text.contains("\(saved)/\(required)") }, label + " visible rescue score")
                    try check(fields.contains { $0.id == "points" && $0.text == AttemptScoreText.hud(String(score.total)) },
                              label + " visible attempt score")
                    try check(fields.contains { $0.id == "time" }, label + " visible clock")
                    let rescueMidY = fields.first { $0.id == "score" }?.frame.midY
                    if television {
                        try check(fields.contains { $0.id == "allowance" }, label + " visible failure allowance")
                        try check(rescueMidY == identity.counters.midY, label + " one TV status row")
                    }
                    for (index, field) in fields.enumerated() {
                        try check(identity.counters.contains(field.frame), label + " contained status field")
                        let natural = field.bitmapOnly ? CGFloat(GamePixelTypography.width(of: field.text)) * field.scale
                            : typography.width(of: GameMenuTypography.menuText(field.text), face: field.face, scale: 1)
                        try check(natural <= field.frame.width, label + " complete visible field")
                        if television || field.id != "points" {
                            try check(field.frame.midY == rescueMidY, label + " aligned status fields")
                        }
                        try check(!fields.dropFirst(index + 1).contains { field.frame.intersects($0.frame) }, label + " separate stats")
                    }
                    guard let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                        bytesPerRow: Int(width) * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.check("Bitmap") }
                    context.translateBy(x: 0, y: height); context.scaleBy(x: 1, y: -1)
                    if let native, let playfield {
                        let field = layout.interface.playfieldFrame
                        let viewport = MobileViewport(levelSize: native.levelSize,
                            viewSize: .init(width: field.width, height: field.height),
                            origin: native.initialCameraOrigin, zoom: 2, pixelAspect: 1.2)
                        context.saveGState()
                        context.clip(to: CGRect(x: field.x, y: field.y, width: field.width, height: field.height))
                        context.translateBy(x: field.x, y: field.y)
                        MobileBitmapRenderer.draw(playfield, viewport: viewport, in: context)
                        context.restoreGState()
                    }
                    let renderer = MobileHUDRenderer(layout: layout, snapshot: snapshot, selectedSkill: 0, paused: paused, speed: speed,
                        endRunArmed: false, panelImage: nativePanel ?? (engine == "classic" ? panel : nil), typography: typography,
                        playerName: "ABC", statusDetails: details)
                    renderer.draw(in: context, bounds: CGRect(x: 0, y: 0, width: width, height: height))
                    if let map = layout.minimapFrame, let native {
                        GameMinimapArt.draw(in: context, bounds: map, image: playfield,
                            visible: CGRect(x: 0, y: 0, width: native.levelSize.width / 2, height: native.levelSize.height),
                            levelSize: CGSize(width: native.levelSize.width, height: native.levelSize.height),
                            overlay: layout.portrait != nil, sideBorders: !television)
                    }
                    guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(
                        output.appendingPathComponent(label + ".png") as CFURL, "public.png" as CFString, 1, nil) else { throw Failure.check("PNG") }
                    if let allowance = fields.first(where: { $0.id == "allowance" }),
                       let skull = allowance.text.range(of: "💀"), let font = typography.font(.small) {
                        let prefix = String(allowance.text[..<skull.lowerBound])
                        let offset = allowance.bitmapOnly ? CGFloat(GamePixelTypography.width(of: prefix + " ") - GamePixelTypography.width(of: " "))
                            : typography.width(of: GameMenuTypography.menuText(prefix), face: .small, scale: 1)
                        let glyphFrame = CGRect(x: allowance.frame.minX + offset, y: allowance.frame.minY,
                            width: CGFloat(allowance.bitmapOnly ? 5 : font.cellWidth), height: allowance.frame.height)
                        guard let glyph = image.cropping(to: glyphFrame), let provider = glyph.dataProvider,
                              let bytes = provider.data else { throw Failure.check(label + " allowance crop") }
                        let pixels = Array(bytes as Data)
                        try check(stride(from: 0, to: pixels.count - 3, by: 4).contains {
                            pixels[$0 + 2] > pixels[$0 + 1] && pixels[$0 + 1] > pixels[$0]
                        }, label + " visible blue death allowance")
                    }
                    CGImageDestinationAddImage(destination, image, nil)
                    try check(CGImageDestinationFinalize(destination), label + " PNG")
                    captures += 1
                    if television, width == 1920, paused, let skill = targets.first(where: { $0.action == .skill(0) }) {
                        let frame = skill.frame.intersection(skill.inputFrame)
                        GameStoneArt.drawTactileFocus(in: context, frame: frame, lightPosition: CGPoint(x: 0.68, y: 0.3),
                            contour: renderer.controlContour(for: skill))
                        try save(context, output: output, name: "tactile-\(engine)-1080p")
                    }
                }
            }
        }
        // L3 extras are native actors, but are absent from the released entrance count.
        let attributes = [UInt16](repeating: 0x1000, count: 128 * 64)
        let runtime = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: attributes,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 2, releaseInterval: 20, releaseDelay: 1000,
            extras: [.init(x: 30, y: 40, direction: 1)]))
        let sequel: any MobileGameSession = Lemmings3MobileSession(runtime: runtime, engineFingerprint: "l3",
            levelIdentifier: "l3/extra", levelIndex: 0, levelFingerprint: "extra")
        for _ in 0..<100 { sequel.tick() }
        try check(sequel.snapshot.released == 0 && sequel.lostLemmingCount == 1, "Native L3 counts extra deaths")
        try check(sequel.rewind(seconds: 100 / sequel.ticksPerSecond) && sequel.lostLemmingCount == 0,
                  "Rewind restores native extra deaths")
        try check(classic.lostLemmingCount == max(0, classic.snapshot.released - classic.snapshot.saved - classic.activeLemmingCount), "Classic counts native deaths")
        print("PASS \(captures) iOS/TV HUD bitmap renders with attempt points, rescue progress, game state and input bounds")
    }

    @MainActor static func validateDuoHeader(typography: GameMenuTypography) throws {
        let size = MobileSize(width: 1194, height: 834)
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        let cutout = MobileReservedRegion(kind: .occlusion, frame: .init(x: 1124, y: 0, width: 70, height: 70))
        let hinges: [[MobileReservedRegion]] = [
            [],
            [.init(kind: .division, frame: .init(x: 590, y: 0, width: 14, height: size.height))],
            [.init(kind: .division, frame: .init(x: 0, y: 410, width: size.width, height: 14))]
        ]
        for (engine, rate, skills) in [("classic", true, 8), ("lemmings2", false, 8),
                                       ("lemmings3", false, 5), ("neolemmix", true, 21)] {
            let score = AttemptScore(rescue: 0, proximity: 185, solved: 0)
            let snapshot = MobileGameSnapshot(tick: 90, released: 12, total: 80, saved: 0,
                required: 60, remainingSeconds: 85, releaseRate: rate ? 50 : nil, isComplete: false,
                didWin: false, isEndingRun: false, skills: [], attemptScore: score)
            for hinge in hinges {
                let regions = hinge + [cutout]
                let base = MobileHUDLayout.make(container: size, safeArea: .init(top: 20, bottom: 20),
                    hasRate: rate, skillCount: skills, reservedRegions: regions, supportsRewind: true,
                    hasPlayer: true, engineIdentifier: engine, fillsDisplayWidth: true, menuLeading: true)
                let layout = base.addingHintButton()
                guard let hint = layout.hintFrame else { throw Failure.check(engine + " Duo Hint target") }
                let target = MobileRect(x: hint.minX, y: hint.minY, width: hint.width, height: hint.height)
                try check(hint.size == CGSize(width: 44, height: 44)
                    && !regions.contains(where: { $0.frame.intersects(target) })
                    && !layout.interface.controlFrames.contains(where: { $0.intersects(target) }),
                    engine + " Duo Hint clears the hinge, cutout and other targets")
                try check(layout.interface.playfieldFrame == base.interface.playfieldFrame
                    && layout.interface.controlFrames == base.interface.controlFrames, engine + " Duo controls stay in place")
                let status = MobileHUDRenderer.statusFrames(layout: layout, hasPlayer: true, displayBounds: bounds)
                let fields = MobileHUDRenderer.statusFields(in: status.counters, snapshot: snapshot, details: nil,
                    engineIdentifier: engine, paused: true, speed: 1, typography: typography)
                guard let points = fields.first(where: { $0.id == "points" }) else {
                    throw Failure.check(engine + " Duo attempt score is visible")
                }
                let frame = MobileRect(x: points.frame.minX, y: points.frame.minY,
                    width: points.frame.width, height: points.frame.height)
                try check(!hint.intersects(points.frame) && !regions.contains(where: { $0.frame.intersects(frame) }),
                    engine + " Duo attempt score clears the hinge, cutout and Hint target")
            }
        }
        print("PASS attempt score and Hint target for 12 Duo layouts across Classic, L2, L3 and NeoLemmix")
    }

    @MainActor static func validateFocus(typography: GameMenuTypography, output: URL) throws {
        let page = GameFrontEnd.Page(title: "Settings", rows: [
            .init("gameplay", "Gameplay", selected: true),
            .init("controls", "Controls"),
            .init("unavailable", "Unavailable", enabled: false)
        ], footer: [])
        let viewport = CGSize(width: 640, height: 380)
        let layout = GameFrontEnd.layout(page, width: viewport.width, minimumHeight: viewport.height)
        let idle = try bitmap(page, layout: layout, scale: 1, viewport: viewport, typography: typography, highlighted: nil)
        let focused = try bitmap(page, layout: layout, scale: 1, viewport: viewport, typography: typography, highlighted: "gameplay")
        let disabled = try bitmap(page, layout: layout, scale: 1, viewport: viewport, typography: typography, highlighted: "unavailable")
        guard let idlePixels = idle.data, let focusedPixels = focused.data, let disabledPixels = disabled.data else {
            throw Failure.check("Focus bitmap pixels")
        }
        let pixelCount = Int(viewport.width * viewport.height)
        let before = idlePixels.bindMemory(to: UInt32.self, capacity: pixelCount)
        let after = focusedPixels.bindMemory(to: UInt32.self, capacity: pixelCount)
        let unavailable = disabledPixels.bindMemory(to: UInt32.self, capacity: pixelCount)
        guard let focusedFrame = layout.targets.first(where: { $0.action.id == "gameplay" })?.frame else {
            throw Failure.check("Focus target frame")
        }
        let width = Int(viewport.width)
        for index in 0..<pixelCount {
            let point = CGPoint(x: CGFloat(index % width) + 0.5, y: CGFloat(index / width) + 0.5)
            if !focusedFrame.contains(point) {
                try check(before[index] == after[index], "Focus leaves gaps and neighbouring surfaces unchanged")
            }
            try check(before[index] == unavailable[index], "Disabled target cannot change focus pixels")
        }
        for target in layout.targets {
            let sample = target.frame.integral
            var changed = 0
            for y in Int(sample.minY)..<Int(sample.maxY) {
                for x in Int(sample.minX)..<Int(sample.maxX) {
                    let index = y * Int(viewport.width) + x
                    if before[index] != after[index] { changed += 1 }
                }
            }
            if target.action.id == "gameplay" {
                let centre = Int(sample.midY) * Int(viewport.width) + Int(sample.midX)
                try check(changed > Int(sample.width), "Focus draws a visible rim and reflected light")
                try check(before[centre] == after[centre], "Focus preserves the centre of the stone face")
            } else {
                try check(changed == 0, "Focus leaves neighbouring buttons unchanged")
            }
        }
        try save(idle, output: output, name: "focus-idle")
        try save(focused, output: output, name: "focus-active")
        print("PASS TV focus lights the rim and preserves the stone centre, neighbouring buttons and disabled buttons")
    }

    static func validateTactileFocus(output: URL) throws {
        let width = 200, height = 92
        let target = CGRect(x: 12, y: 16, width: 80, height: 55)
        let neighbour = target.offsetBy(dx: 96, dy: 0)
        let leftPoint = CGPoint(x: 0.18, y: 0.30)
        let rightPoint = CGPoint(x: 0.82, y: 0.30)

        func render(_ light: CGPoint? = nil, reduceFlashes: Bool = false, contour: CGPath? = nil) throws -> CGContext {
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.check("Tactile focus bitmap") }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            GameStoneArt.draw(in: context, frame: target, selected: true, pixel: 1)
            GameStoneArt.draw(in: context, frame: neighbour, selected: false, pixel: 1)
            if let light {
                GameStoneArt.drawTactileFocus(in: context, frame: target, lightPosition: light,
                    reduceFlashes: reduceFlashes, contour: contour)
            }
            return context
        }

        let idle = try render()
        let left = try render(leftPoint)
        let right = try render(rightPoint)
        let reduced = try render(leftPoint, reduceFlashes: true)
        let reducedRight = try render(rightPoint, reduceFlashes: true)
        let rounded = try render(leftPoint, contour: GameControlGroupArt.path(in: target))
        let pictures = [idle, left, right, reduced, reducedRight, rounded]
        defer { withExtendedLifetime(pictures) {} }
        let samples = pictures.compactMap { $0.data?.assumingMemoryBound(to: UInt8.self) }
        try check(samples.count == pictures.count, "Tactile focus pixels")

        func brightness(_ sample: Int, _ index: Int) -> Int {
            let pixel = samples[sample] + index
            return Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])
        }

        var leftDifference = 0, rightDifference = 0
        var litRim = 0, reducedRim = 0, fullLight = 0, reducedLight = 0
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
                let pixel = samples[0] + offset
                if !target.contains(point) {
                    try check(samples.dropFirst().allSatisfy { memcmp(pixel, $0 + offset, 4) == 0 },
                              "Tactile focus stays inside the control bounds")
                    continue
                }
                try check(memcmp(samples[3] + offset, samples[4] + offset, 4) == 0,
                          "Reduce Flashes keeps tactile focus stationary")
                let base = brightness(0, offset)
                let leftLight = brightness(1, offset)
                let rightLight = brightness(2, offset)
                let steadyLight = brightness(3, offset)
                if x < Int(target.midX) { leftDifference += leftLight - rightLight }
                else { rightDifference += rightLight - leftLight }
                if !target.insetBy(dx: 6, dy: 6).contains(point) {
                    if leftLight > base { litRim += 1 }
                    if steadyLight > base { reducedRim += 1 }
                }
                fullLight += max(0, leftLight - base)
                reducedLight += max(0, steadyLight - base)
            }
        }
        try check(leftDifference > 0 && rightDifference > 0, "Tactile lighting follows the pointer")
        try check(litRim > Int(target.width) && reducedRim > Int(target.width), "Both tactile modes light the rim")
        try check(reducedLight < fullLight, "Reduce Flashes softens tactile focus lighting")
        let corner = (Int(target.minY + 2) * width + Int(target.minX + 2)) * 4
        try check(memcmp(samples[0] + corner, samples[5] + corner, 4) == 0, "Tactile light respects rounded stone ends")

        try save(left, output: output, name: "tactile-focus-left")
        try save(right, output: output, name: "tactile-focus-right")
        try save(reduced, output: output, name: "tactile-focus-reduced-flashes")
        print("PASS TV tactile light follows the pointer, stays inside one tile and settles with Reduce Flashes")
    }

    @MainActor static func bitmap(_ page: GameFrontEnd.Page, layout: GameFrontEnd.Layout, scale: CGFloat, viewport: CGSize,
                       typography: GameMenuTypography, highlighted: String?) throws -> CGContext {
        guard let context = CGContext(data: nil, width: Int(viewport.width), height: Int(viewport.height), bitsPerComponent: 8,
            bytesPerRow: Int(viewport.width) * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.check("Bitmap") }
        context.translateBy(x: 0, y: viewport.height); context.scaleBy(x: scale, y: -scale)
        GameFrontEnd.draw(page, layout: layout, typography: typography,
            highlighted: highlighted, fullButtonFocus: true, in: context)
        return context
    }

    static func save(_ context: CGContext, output: URL, name: String) throws {
        guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent(name + ".png") as CFURL,
            "public.png" as CFString, 1, nil) else { throw Failure.check("PNG") }
        CGImageDestinationAddImage(destination, image, nil)
        try check(CGImageDestinationFinalize(destination), "PNG export")
    }
}
