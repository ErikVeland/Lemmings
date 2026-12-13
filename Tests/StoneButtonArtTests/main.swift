import AppKit
import CoreGraphics
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

// PanelGlyphs also supplies the native socket adapter. These types belong to its host app.
enum PanelButton: Equatable { case nuke, pause, fastForward, rateDown, rateUp, skill(Int) }
@MainActor enum GamePixelText {
    static func draw(_ text: String, in rect: CGRect, maxScale: CGFloat) {}
}

enum Failure: Error { case invalid(String) }
func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw Failure.invalid(message) }
}
func surface(_ size: CGSize) throws -> CGContext {
    guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
        bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.invalid("Bitmap") }
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    return context
}
func bytes(_ context: CGContext) -> [UInt8] {
    Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
        count: context.bytesPerRow * context.height))
}
func save(_ context: CGContext, _ name: String, to output: URL) throws {
    guard let image = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw Failure.invalid("PNG") }
    try png.write(to: output.appendingPathComponent(name + ".png"))
}

@main struct StoneButtonAudit {
    @MainActor static func main() async throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try checkSkillShadow()
        try checkMacintoshBevel()
        let artwork = Bundle.main.resourceURL!.appendingPathComponent("MacArtwork/lemmings")
        guard let typography = GameMenuTypography(directory: artwork) else { throw Failure.invalid("Mac artwork") }
        try checkAuthoredMacintoshSkillIcons(artwork)
        try checkMacintoshCounters(typography)
        try await checkLoadingIntroDelay()
        try checkLoadingIntro(output: output)
        try checkDownloadButton(typography: typography, output: output)
        try checkSoundtrackButtons(typography: typography, output: output)
        if CommandLine.arguments.contains("--download") { return }
        let gameplayIcons = try checkGameplayButtons(typography: typography, artwork: artwork, output: output)

        // NSImage materialisation requires application registration on this host.
        // Check the shared source colours without opening an AppKit image context.
        for glyph in [PanelGlyphArt.pause, .nuke] {
            for mark in glyph.rows.flatMap(Array.init) {
                let colour = glyph.colour(for: mark, transparentRock: true)
                if "9abcde".contains(mark) { try check(colour == nil, "Old rock remains around symbol") }
                if glyph == .pause && mark == "0" {
                    try check((colour?.0 ?? 0) >= 190 && (colour?.1 ?? 0) >= 220, "Pause is lost against dark rock")
                }
            }
        }

        // Resizing may expose more rock, but must never magnify its grain or change its contrast.
        for selected in [false, true] {
            for pixel: CGFloat in [1, 2] {
                let narrow = try surface(CGSize(width: 44, height: 44))
                GameStoneArt.drawSocket(in: narrow, frame: CGRect(x: 0, y: 0, width: 44, height: 44),
                    selected: selected, pixel: pixel)
                let reference = bytes(narrow)
                for size in [CGSize(width: 128, height: 44), .init(width: 320, height: 44),
                             .init(width: 656, height: 44), .init(width: 1200, height: 180)] {
                    let wide = try surface(size)
                    GameStoneArt.drawSocket(in: wide, frame: CGRect(origin: .zero, size: size),
                        selected: selected, pixel: pixel)
                    let result = bytes(wide)
                    let inset = Int(4 * pixel)
                    for y in inset..<44 - inset {
                        for x in inset..<44 - inset {
                            let a = (y * narrow.width + x) * 4
                            let b = (y * wide.width + x) * 4
                            if reference[a..<a + 4] != result[b..<b + 4] {
                                throw Failure.invalid("Button size changed grain at \(x),\(y), bevel \(pixel), selected \(selected), \(size): \(Array(reference[a..<a + 4])) vs \(Array(result[b..<b + 4]))")
                            }
                            let idle = selected ? (56, 80, 34) : (22, 30, 19)
                            try check(abs(Int(result[b]) - idle.0) <= 24
                                && abs(Int(result[b + 1]) - idle.1) <= 24
                                && abs(Int(result[b + 2]) - idle.2) <= 24, "Rock contrast overwhelms the socket")
                        }
                    }
                }
            }
        }

        // The native adapter must use exactly the same surface, including Retina-sized bevels.
        for size in [CGSize(width: 44, height: 44), .init(width: 128, height: 48),
                     .init(width: 320, height: 56), .init(width: 656, height: 46)] {
            for pixel: CGFloat in [1, 2] {
                for selected in [false, true] {
                    for monochrome in [false, true] {
                        let frame = CGRect(origin: .zero, size: size)
                        let shared = try surface(size), native = try surface(size)
                        GameStoneArt.drawSocket(in: shared, frame: frame, selected: selected, pixel: pixel, monochrome: monochrome)
                        GameStoneArt.drawAccent(in: shared, frame: frame, selected: selected, pixel: pixel, monochrome: monochrome)
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(cgContext: native, flipped: true)
                        GameStoneButton.draw(frame, selected: selected, pixel: pixel, monochrome: monochrome)
                        NSGraphicsContext.restoreGraphicsState()
                        let rgba = bytes(shared)
                        try check(rgba == bytes(native), "Native/shared socket mismatch")
                        var colours = Set<UInt32>()
                        let well = GameStoneArt.well(frame, pixel: pixel).insetBy(dx: 3 * pixel, dy: 3 * pixel)
                        for y in Int(well.minY)..<Int(well.maxY) {
                            for x in Int(well.minX)..<Int(well.maxX) {
                                let i = ((shared.height - 1 - y) * shared.width + x) * 4
                                colours.insert(UInt32(rgba[i]) << 16 | UInt32(rgba[i + 1]) << 8 | UInt32(rgba[i + 2]))
                            }
                        }
                        try check(monochrome ? colours.count == 1 : colours.count >= 4,
                            "Missing original rock or changed monochrome face: \(size), bevel \(pixel), selected \(selected), mono \(monochrome), \(colours.count) colours")
                        // The former reconstructed stamp repeated every 26 pixels.
                        if size.width >= 128 && !monochrome {
                            let y = shared.height / 2
                            let matches = (12..<100).allSatisfy { x in
                                let a = (y * shared.width + x) * 4, b = a + 26 * 4
                                return rgba[a..<a + 4] == rgba[b..<b + 4]
                            }
                            try check(!matches, "Repeated panel stamp")
                        }
                        try check(stride(from: 3, to: rgba.count, by: 4).allSatisfy {
                            let p = $0 / 4, x = p % shared.width, y = p / shared.width
                            return (x > 0 && x < shared.width - 1 && y > 0 && y < shared.height - 1) || rgba[$0] == 0
                        }, "Stone escaped its input bounds")
                    }
                }
            }
        }

        let page = GameFrontEnd.Page(title: "Stone controls", rows: [
            .init("normal", "Normal"), .init("selected", "Selected", selected: true),
            .init("disabled", "Unavailable", enabled: false)], footer: [
                .init("back", "Back"), .init("retry", "Retry", primary: true)])
        for (name, size) in [("iphone", CGSize(width: 390, height: 763)),
                             ("narrow-phone", .init(width: 320, height: 548)),
                             ("ipad", .init(width: 834, height: 1092)),
                             ("mac", .init(width: 720, height: 520))] {
            let layout = GameFrontEnd.layout(page, width: size.width, minimumHeight: size.height)
            let context = try surface(layout.size)
            GameFrontEnd.draw(page, layout: layout, typography: typography, highlighted: "normal", in: context)
            for target in layout.targets {
                try check(target.frame.height >= 44, "Short menu input target")
                try check(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY))
                    == (target.action.enabled ? target.action.id : nil), "Incorrect menu target")
            }
            try save(context, name, to: output)
        }
        let tv = try surface(TVMenuArt.size)
        TVMenuArt.draw(page, focused: "normal", typography: typography, in: tv)
        try save(tv, "tv", to: output)
        for target in TVMenuArt.layout(page).targets {
            try check(target.frame.height >= 44, "Short TV input target")
        }

        for engine in ["classic", "neolemmix", "lemmings2", "lemmings3"] {
            let names = engine == "lemmings3" ? ["Walker", "Builder", "Blocker"]
                : ["Climber", "Floater", "Bomber", "Blocker", "Builder", "Basher", "Miner", "Digger"]
            let hasRate = engine == "classic" || engine == "neolemmix"
            let snapshot = MobileGameSnapshot(tick: 120, released: 10, total: 20, saved: 4, required: 10,
                remainingSeconds: 120, releaseRate: hasRate ? 50 : nil, isComplete: false,
                didWin: false, isEndingRun: false, skills: names.map { .init(name: $0, count: 5) })
            for (name, size) in [("phone", MobileSize(width: 390, height: 763)),
                                 ("landscape", .init(width: 844, height: 390)),
                                 ("tablet", .init(width: 1112, height: 814)),
                                 ("tv", .init(width: 1920, height: 1080))] {
                let layout = MobileHUDLayout.make(container: size, safeArea: .init(), hasRate: snapshot.releaseRate != nil,
                    skillCount: names.count, supportsRewind: true, engineIdentifier: engine, television: name == "tv")
                let targets = MobileHUDRenderer.targets(layout: layout, snapshot: snapshot, selectedSkill: 0,
                    paused: true, speed: 1, endRunArmed: false)
                for target in targets {
                    try check(target.inputFrame.width >= 44 && target.inputFrame.height >= 44, "Short HUD input target")
                    try check(!target.accessibilityLabel.isEmpty, "Unnamed HUD input target")
                }
                for paused in [false, true] {
                    let context = try surface(CGSize(width: size.width, height: size.height))
                    context.setFillColor(CGColor(gray: 0.025, alpha: 1))
                    context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
                    let renderer = MobileHUDRenderer(layout: layout, snapshot: snapshot, selectedSkill: 0,
                        paused: paused, speed: 1, endRunArmed: false, panelImage: nil, typography: typography,
                        skillIcons: engine == "classic" ? gameplayIcons : [])
                    renderer.draw(in: context, bounds: CGRect(x: 0, y: 0, width: size.width, height: size.height))
                    try save(context, "hud-\(engine)-\(name)-\(paused ? "paused" : "playing")", to: output)
                }
            }
        }

        let proof = try surface(CGSize(width: 720, height: 300))
        proof.setFillColor(CGColor(gray: 0.025, alpha: 1)); proof.fill(CGRect(x: 0, y: 0, width: 720, height: 300))
        for (row, label) in ["NORMAL", "SELECTED", "DISABLED"].enumerated() {
            for (column, width) in [CGFloat(44), 128, 320].enumerated() {
                let frame = CGRect(x: [CGFloat(20), 84, 232][column], y: CGFloat(20 + row * 88), width: width, height: 64)
                proof.saveGState()
                proof.setAlpha(row == 2 ? 0.45 : 1)
                GameStoneArt.draw(in: proof, frame: frame, selected: row == 1, pixel: 1)
                if column == 0, let image = PanelGlyphArt.settings.cgImage(scale: 1) {
                    GameStoneArt.drawImage(image, in: CGRect(x: frame.midX - 7.5, y: frame.midY - 7.5, width: 15, height: 15), context: proof)
                } else if column > 0 {
                    GameTextLayout.draw(label, in: frame.insetBy(dx: 8, dy: 4), typography: typography,
                        palette: row == 1 ? .green : .blue, context: proof)
                }
                proof.restoreGState()
            }
        }
        try save(proof, "button-states", to: output)
        let grainProof = try surface(CGSize(width: 720, height: 290))
        grainProof.setFillColor(CGColor(gray: 0.025, alpha: 1))
        grainProof.fill(CGRect(x: 0, y: 0, width: 720, height: 290))
        for (index, width) in [CGFloat(44), 128, 320, 656].enumerated() {
            let frame = CGRect(x: 20, y: 16 + CGFloat(index) * 66, width: width, height: 44)
            GameStoneArt.draw(in: grainProof, frame: frame, selected: false, pixel: 1)
        }
        try save(grainProof, "fixed-rock-grain", to: output)
        print("PASS 32 native/shared socket comparisons, 16 fixed-grain resize comparisons, subtle contrast, original rock, monochrome, clipping, 5 menu renders and 32 HUD renders across Classic, NeoLemmix, Lemmings 2 and Lemmings 3, with input targets")
    }
}

private func checkSkillShadow() throws {
    let sprite = try surface(CGSize(width: 5, height: 7))
    sprite.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    sprite.fill(CGRect(x: 2, y: 2, width: 1, height: 1))
    guard let image = sprite.makeImage() else { throw Failure.invalid("Skill sprite") }

    for scale in [1, 2] {
        let context = try surface(CGSize(width: 20, height: 20))
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        GameSkillSelectionArt.drawSprite(image, in: CGRect(x: 2, y: 2, width: 5, height: 7),
            selected: false, hardShadow: true, context: context)
        let rgba = bytes(context)
        for y in 0..<context.height {
            for x in 0..<context.width {
                let offset = (y * context.width + x) * 4
                let art = (4 * scale)..<(5 * scale)
                let edge = (art.lowerBound - 1)..<(art.upperBound + 1)
                let expected: [UInt8]
                if art.contains(x) && art.contains(y) { expected = [255, 0, 0, 255] }
                else if edge.contains(x) && edge.contains(y) { expected = [0, 0, 0, 255] }
                else { expected = [0, 0, 0, 0] }
                try check(rgba[offset..<offset + 4].elementsEqual(expected), "Skill shadow at \(x),\(y) at \(scale)×")
            }
        }
    }
    let halo = try surface(CGSize(width: 20, height: 20))
    GameSkillSelectionArt.drawSprite(image, in: CGRect(x: 5, y: 5, width: 5, height: 7),
        selected: false, halo: true, context: halo)
    let rgba = bytes(halo)
    func alpha(_ x: Int) -> UInt8 { rgba[(7 * halo.width + x) * 4 + 3] }
    try check(alpha(7) == 255 && alpha(6) > alpha(5) && alpha(5) > 0 && alpha(4) == 0, "Skill halo falloff")
    let selected = try surface(CGSize(width: 32, height: 40))
    let unselected = try surface(CGSize(width: 32, height: 40))
    let frame = CGRect(x: 4, y: 4, width: 20, height: 28)
    GameSkillSelectionArt.drawSprite(image, in: frame,
        selected: true, halo: true, context: selected)
    GameSkillSelectionArt.drawSprite(image, in: frame,
        selected: false, halo: true, context: unselected)
    let glow = bytes(selected)
    let dark = bytes(unselected)
    let edge = (13 * selected.width + 16) * 4
    try check(glow[edge..<edge + 8] == dark[edge..<edge + 8], "Phosphor covers the dark edge")
    try check(glow[edge + 9] > glow[edge + 8] && glow[edge + 9] > glow[edge + 13]
        && glow[edge + 13] > 0, "Green phosphor does not fall off beyond the dark edge")
    print("PASS one-pixel skill shadow at 1× and 2×, two-pixel halo falloff and green selection glow")
}

private func checkMacintoshBevel() throws {
    let frame = CGRect(x: 8, y: 8, width: 80, height: 40)
    for selected in [false, true] {
        let context = try surface(CGSize(width: 96, height: 56))
        GamePlayButtonArt.draw(in: context, frame: frame, selected: selected, pixel: 1, face: .speed, shape: .rounded)
        let rgba = bytes(context)
        func red(_ x: Int, _ y: Int) -> UInt8 { rgba[(y * context.width + x) * 4] }
        try check(rgba[(8 * context.width + 8) * 4 + 3] == 0, "Macintosh bevel escaped the rounded corner")
        try check(red(48, 8) == 102 && red(48, 47) == 102, "Macintosh bevel has no outer seam")
        let top = red(48, 9), bottom = red(48, 46)
        let left = red(9, 28), right = red(86, 28)
        try check(selected ? top < bottom && right < left : top > bottom && right > left,
            "Macintosh bevel has incorrect light direction")
    }
    let joined = try surface(CGSize(width: 96, height: 56))
    for x in [8, 48] {
        GameControlGroupArt.draw(in: joined, frame: CGRect(x: x, y: 8, width: 40, height: 40),
            group: frame, selected: false, face: .speed)
    }
    let rgba = bytes(joined)
    let seam = (28 * joined.width + 48) * 4
    try check(rgba[seam - 4..<seam].elementsEqual([204, 102, 102, 255])
        && rgba[seam..<seam + 4].elementsEqual([102, 0, 17, 255]), "Joined bevel lights the wrong side of the seam")
    GameControlGroupArt.draw(in: joined, frame: CGRect(x: 48, y: 8, width: 40, height: 40),
        group: frame, selected: true, face: .speed)
    let selected = bytes(joined)
    func red(_ x: Int, _ y: Int) -> UInt8 { selected[(y * joined.width + x) * 4] }
    let top = red(64, 9), bottom = red(64, 46), left = red(49, 28), right = red(86, 28)
    try check(top < bottom && right < left,
        "A selected button must reverse its bevel inside a joined row (top \(top), bottom \(bottom), left \(left), right \(right))")
    try check(selected[seam - 4..<seam] == rgba[seam - 4..<seam], "Selection changed the neighbouring button")
    let near = seam + 2 * 4, far = seam + 10 * 4
    try check(selected[near + 1] > rgba[near + 1] + 20 && selected[far] < rgba[far],
        "A selected button must keep its edge glow and darken its stone face")

    let stacked = try surface(CGSize(width: 96, height: 96))
    GameControlGroupArt.draw(in: stacked, frame: CGRect(x: 8, y: 48, width: 40, height: 40),
        group: CGRect(x: 8, y: 8, width: 80, height: 80), selected: true, face: .pause,
        continuous: true, screenEdges: true)
    let pressed = bytes(stacked)
    try check(pressed[(49 * stacked.width + 28) * 4] < pressed[(86 * stacked.width + 28) * 4],
        "A selected button must reverse its bevel in a stacked continuous group")

    let monochrome = try surface(CGSize(width: 96, height: 56))
    let middle = CGRect(x: 32, y: 8, width: 32, height: 40)
    GameControlGroupArt.draw(in: monochrome, frame: middle, group: frame, selected: true,
        face: .skill(1), monochrome: true)
    let mono = bytes(monochrome)
    func ink(_ x: Int, _ y: Int) -> UInt8 { mono[(y * monochrome.width + x) * 4] }
    try check(ink(48, 9) == 0 && ink(48, 46) == 255 && ink(33, 28) == 255 && ink(62, 28) == 0,
        "A selected monochrome button must show a recessed rim")
    print("PASS Macintosh bevel reverses on selected single and joined controls, including monochrome")
}

private func checkMacintoshCounters(_ typography: GameMenuTypography) throws {
    guard let panel = typography.interface.counterPanel else { throw Failure.invalid("Original counter art") }
    let raw = Array(panel.rgba)
    let box = CGRect(x: 8, y: 7, width: 64, height: 20)
    for value in ["9", "100", "9999", "∞"] {
        let context = try surface(CGSize(width: 80, height: 34))
        try check(typography.drawCounter(value, in: box, panelScale: 2, context: context), "Macintosh counter \(value)")
        let pixels = bytes(context)
        var hasInk = false
        for y in 0..<18 {
            for x in 0..<23 {
                let p = ((y + 8) * context.width + x + 28) * 4
                let source = ((y + 2) * panel.width + x + 38) * 4
                if y == 0 || y == 17 || x < 2 || x >= 21 {
                    try check(pixels[p..<p + 4] == raw[source..<source + 4], "Macintosh counter bevel changed at \(x),\(y)")
                } else if pixels[p] < 20 && pixels[p + 1] < 20 && pixels[p + 2] < 20 {
                    hasInk = true
                }
            }
        }
        try check(hasInk && pixels[(7 * context.width + 40) * 4 + 3] == 0
            && pixels[(26 * context.width + 40) * 4 + 3] == 0, "Macintosh counter ink or vertical alignment")
    }
    print("PASS original Macintosh counter bevel and alignment for single, wide and unlimited values")
}

private func checkAuthoredMacintoshSkillIcons(_ directory: URL) throws {
    for (family, populations) in [("lemmings", [166, 309, 331, 238, 211, 213, 220, 254]),
                                  ("holiday", [168, 303, 331, 253, 213, 229, 222, 249])] {
        let familyDirectory = directory.deletingLastPathComponent().appendingPathComponent(family)
        if family == "holiday", !FileManager.default.fileExists(atPath: familyDirectory.path) { continue }
        let artwork = try ClassicMacArtwork(directory: familyDirectory)
        guard let bank = artwork.bank(named: "Charset2"), let panel = artwork.frame(bank, 107) else {
            throw Failure.invalid("Macintosh skill panel")
        }
        let panelPixels = Array(panel.rgba)
        for (index, population) in populations.enumerated() {
            guard let icon = artwork.skillPanelIcon(index) else { throw Failure.invalid("Macintosh skill icon \(index)") }
            let pixels = Array(icon.rgba)
            let opaque = stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] != 0 }
            try check(opaque.count == population, "Macintosh \(family) skill \(index) silhouette has \(opaque.count) pixels")
            for alpha in opaque {
                let pixel = alpha / 4
                let source = ((icon.y + pixel / icon.width) * panel.width + icon.x + pixel % icon.width) * 4
                try check(pixels[alpha - 3...alpha] == panelPixels[source..<source + 4], "Changed authored skill pixel")
            }
        }
    }
    print("PASS original Macintosh skill icons and outlines")
}

private func checkLoadingIntroDelay() async throws {
    let startedAt = DispatchTime.now()
    let cancelled = Task { try await GameLoadingIntroArt.waitForPresentation(since: startedAt) }
    cancelled.cancel()
    do {
        try await cancelled.value
        throw Failure.invalid("A cancelled load became eligible for the cracktro")
    } catch is CancellationError {}
    try await GameLoadingIntroArt.waitForPresentation(since: startedAt)
    let elapsed = DispatchTime.now().uptimeNanoseconds - startedAt.uptimeNanoseconds
    try check(elapsed >= 1_500_000_000, "The cracktro became eligible before 1.5 seconds")
}

private func checkLoadingIntro(output: URL) throws {
    let size = CGSize(width: 320, height: 200)
    let frame = CGRect(origin: .zero, size: size)
    func statusPixels(_ message: String, elapsed: TimeInterval, reducesMotion: Bool = false) throws -> Set<Int> {
        let scene = try surface(size), background = try surface(size)
        GameLoadingIntroArt.draw(in: frame, title: "Ultimate Lemmix", message: message,
            elapsed: elapsed, context: scene, reducesMotion: reducesMotion)
        GameLoadingIntroArt.draw(in: frame, title: "Ultimate Lemmix", message: " ",
            elapsed: elapsed, context: background, reducesMotion: reducesMotion)
        let pixels = bytes(scene), base = bytes(background)
        return Set(stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0..<$0 + 4] != base[$0..<$0 + 4] })
    }
    for message in ["Loading...", "Laster inn …", "ஏற்றப்படுகிறது..."] {
        let one = try statusPixels(message, elapsed: 0.1)
        let two = try statusPixels(message, elapsed: 0.5)
        let three = try statusPixels(message, elapsed: 0.9)
        let loop = try statusPixels(message, elapsed: 1.3)
        let steady = try statusPixels(message, elapsed: 0.1, reducesMotion: true)
        let columns: (Set<Int>) -> Set<Int> = { Set($0.map { ($0 / 4) % Int(size.width) }) }
        try check(one.isStrictSubset(of: two) && two.isStrictSubset(of: three), "Loading label moves or loses ink as dots appear")
        let secondDot = columns(two.subtracting(one)), thirdDot = columns(three.subtracting(two))
        try check(secondDot.count == 3 && thirdDot.count == 3,
            "Each phase must add one dot")
        try check(columns(one).max() == secondDot.max().map { $0 - 6 }, "The first phase must show one dot")
        try check(one == loop && three == steady, "Incorrect ellipsis loop or reduced-motion frame")
    }
    for (index, elapsed) in [0.1, 0.5, 0.9].enumerated() {
        let context = try surface(CGSize(width: 960, height: 600))
        GameLoadingIntroArt.draw(in: CGRect(x: 0, y: 0, width: 960, height: 600),
            title: "Ultimate Lemmix", message: "Loading...", elapsed: elapsed, context: context)
        try save(context, "loading-intro-\(index + 1)-dots", to: output)
    }
}

private func checkDownloadButton(typography: GameMenuTypography, output: URL) throws {
    for (name, width, shape) in [("narrow-phone", 320.0, GameControlShape.square), ("mac", 720.0, .square),
                                ("ipad", 834.0, .square), ("duo", 620.0, .rounded), ("tv", 960.0, .square)] {
        var page = GameFrontEnd.Page(title: "Game Data",
            rows: [.init("download.gameAssets", GameAssetPack.actionTitle, primary: true),
                   .init("import.resources", "Restore original assets"), .init("import.classic", "Import Classic")],
            footer: [.init("dataBack", "Back", backNavigation: true)])
        let idle = GameFrontEnd.layout(page, width: width, minimumHeight: 360)
        let button = idle.targets[0]
        let centre = CGPoint(x: button.frame.midX, y: button.frame.midY)
        try check(idle.action(at: centre) == "download.gameAssets", "Idle download is unavailable")
        for index in page.rows.indices { page.rows[index].enabled = false }
        page.footer[0] = .init("dataBack", "Cancel", backNavigation: true)
        var previous = [UInt8]()
        for (nameSuffix, progress) in [("zero", GameAssetPack.Progress.downloading(0)), ("partial", .downloading(50)),
                                       ("retry", .downloading(0)), ("complete", .downloading(100)), ("installing", .installing)] {
            page.rows[0].downloadProgress = GameButtonProgress(progress)
            let downloading = progress != .installing
            if !downloading { page.footer[0] = .init("dataBack", "Back", enabled: false, backNavigation: true) }
            let layout = GameFrontEnd.layout(page, width: width, minimumHeight: 360)
            let download = layout.targets[0]
            let back = layout.targets[3]
            try check(download.frame == button.frame, "Progress moved the download button")
            try check(layout.action(at: centre) == nil, "Transfer accepts another download")
            try check(layout.action(at: CGPoint(x: back.frame.midX, y: back.frame.midY)) ==
                      (downloading ? "dataBack" : nil), "Incorrect transfer navigation target")
            let context = try surface(layout.size)
            GameFrontEnd.draw(page, layout: layout, typography: typography, shape: shape, in: context)
            try save(context, "download-\(name)-\(nameSuffix)", to: output)
            let pixels = bytes(context)
            func pixel(_ x: CGFloat, _ y: CGFloat, in data: [UInt8]) -> ArraySlice<UInt8> {
                let index = Int(y) * context.bytesPerRow + Int(x) * 4
                return data[index..<index + 4]
            }
            if !previous.isEmpty {
                let left = button.frame.minX + 24, right = button.frame.maxX - 24, y = button.frame.minY + 9
                let leftChanged = pixel(left, y, in: pixels) != pixel(left, y, in: previous)
                let rightChanged = pixel(right, y, in: pixels) != pixel(right, y, in: previous)
                try check(leftChanged == downloading && rightChanged == (nameSuffix == "complete"),
                    "Incorrect \(name) \(nameSuffix) fill at y=\(y): left changed \(leftChanged), right changed \(rightChanged)")
            }
            previous = pixels
            if !downloading {
                let backdrop = try surface(layout.size)
                GameLoadingIntroArt.draw(in: CGRect(origin: .zero, size: layout.size), title: "",
                    message: "", elapsed: 1, context: backdrop)
                let introPixels = bytes(backdrop)
                GameFrontEnd.draw(page, layout: layout, typography: typography, shape: shape, drawsBackdrop: false, in: backdrop)
                let combined = bytes(backdrop)
                try check(pixel(4, 4, in: combined) == pixel(4, 4, in: introPixels), "Menu hides the cracktro background")
                let x = button.frame.minX + 24, y = button.frame.minY + 9
                try check(pixel(x, y, in: combined) == pixel(x, y, in: pixels), "Cracktro covers the progress button")
                try save(backdrop, "download-\(name)-cracktro", to: output)
            }
        }
    }
}

private func checkSoundtrackButtons(typography: GameMenuTypography, output: URL) throws {
    var batch = GameFrontEnd.Action("soundtrack.downloadAll", "Download All", enabled: false, primary: true)
    batch.downloadProgress = GameButtonProgress(0.25, label: "Downloading")
    var library = GameFrontEnd.Action("lib.remix", "Remix")
    library.downloadProgress = GameButtonProgress(0.75, label: library.title)
    try check(batch.downloadProgress?.title == "Downloading 25%", "Missing soundtrack batch percentage")
    try check(library.downloadProgress?.title == "Remix 75%", "Progress hides the soundtrack name")
    try check(library.downloadProgress?.value == "75%", "Missing accessible soundtrack percentage")
    for (name, width) in [("phone", 320.0), ("tv", 960.0)] {
        var page = GameFrontEnd.Page(title: "Soundtracks", rows: [batch, library],
            footer: [.init("soundtrack.back", "Continue", backNavigation: true)])
        page.televisionGrid = name == "tv"
        let layout = GameFrontEnd.layout(page, width: width, minimumHeight: 400)
        for target in layout.targets {
            let centre = CGPoint(x: target.frame.midX, y: target.frame.midY)
            let expected = target.action.id == batch.id ? nil : target.action.id
            try check(layout.action(at: centre) == expected, "Incorrect soundtrack target: \(target.action.id)")
        }
        let context = try surface(layout.size)
        GameFrontEnd.draw(page, layout: layout, typography: typography, highlighted: library.id, in: context)
        try save(context, "download-soundtracks-\(name)", to: output)
    }
}
