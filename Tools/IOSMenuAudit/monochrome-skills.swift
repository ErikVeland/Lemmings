import CoreGraphics
import Foundation
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

extension MenuAudit {
    @MainActor static func checkMonochromeSkills(output: URL) throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let skills = ["climber", "floater", "bomber", "blocker", "builder", "basher", "miner", "digger"]
        let captions = ["CLIMB", "FLOAT", "BOMB", "BLOCK", "BUILD", "BASH", "MINE", "DIG"]
            .map { L10n.text(.init(stringLiteral: $0)) }
        let snapshot = MobileGameSnapshot(tick: 0, released: 0, total: 20, saved: 0, required: 10,
            remainingSeconds: 120, releaseRate: 30, isComplete: false, didWin: false, isEndingRun: false,
            skills: skills.enumerated().map { MobileSkillState(name: $0.element, count: $0.offset, isUnlimited: $0.offset == 7) })

        let iconContext = try bitmapContext(size: CGSize(width: 7, height: 9))
        iconContext.setFillColor(CGColor(gray: 1, alpha: 1))
        iconContext.fill([CGRect(x: 2, y: 0, width: 3, height: 3), CGRect(x: 0, y: 4, width: 7, height: 2),
            CGRect(x: 2, y: 3, width: 3, height: 4), CGRect(x: 1, y: 7, width: 2, height: 2),
            CGRect(x: 4, y: 7, width: 2, height: 2)])
        guard let icon = iconContext.makeImage() else { throw Failure.missingArtwork }

        for (pose, size) in [("portrait", CGSize(width: 495, height: 720)), ("landscape", CGSize(width: 720, height: 495))] {
            let bounds = CGRect(origin: .zero, size: size)
            let layout = MobileHUDLayout.make(container: .init(width: size.width, height: size.height),
                safeArea: .init(), hasRate: true, skillCount: skills.count, engineIdentifier: "classic",
                fillsDisplayWidth: true)
            guard layout.portrait != nil else { throw invalidTargets(line: #line) }
            @MainActor func capture(selected: Int) throws -> CGContext {
                let context = try bitmapContext(size: size)
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(bounds)
                MobileHUDRenderer(layout: layout, snapshot: snapshot, selectedSkill: selected, paused: false, speed: 1,
                    endRunArmed: false, panelImage: nil, typography: nil, skillIcons: skills.map { _ in icon },
                    duoCorners: true, displayBounds: bounds, displayCornerRadius: 40, monochrome: true)
                    .draw(in: context, bounds: bounds)
                return context
            }
            let standard = try capture(selected: 3)
            let other = try capture(selected: 4)
            let targets = MobileHUDRenderer.targets(layout: layout, snapshot: snapshot, selectedSkill: 3,
                paused: false, speed: 1, endRunArmed: false)
            let expectedIndices = Set(skills.indices)
            guard Set(targets.compactMap { item -> Int? in if case .skill(let index) = item.action { index } else { nil } }) == expectedIndices
            else { throw invalidTargets(line: #line) }

            for item in targets {
                guard case .skill(let index) = item.action else { continue }
                guard item.inputFrame.width >= 44, item.inputFrame.height >= 44, !item.accessibilityLabel.isEmpty
                else { throw invalidTargets(line: #line) }
                // The centre skills avoid the rounded outer corners and share the same scene in both selection states.
                guard (1...6).contains(index) else { continue }
                let tile = item.frame.integral
                guard let ink = standard.data?.assumingMemoryBound(to: UInt8.self),
                      let shifted = other.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.missingArtwork }
                func sample(_ pixels: UnsafePointer<UInt8>, _ x: Int, _ y: Int) -> UInt8 {
                    pixels[y * standard.bytesPerRow + x * 4]
                }
                let midX = Int(tile.midX), top = Int(tile.minY), bottom = Int(tile.maxY)
                let innerX = (Int(tile.minX) + 6)..<(Int(tile.maxX) - 6)
                let readingArea = (top + 4)..<(bottom - 4)
                guard readingArea.allSatisfy({ y in innerX.allSatisfy({ x in
                    let value = sample(ink, x, y)
                    return (value == 0 || value == 255) && value == sample(shifted, x, y)
                }) }) else { throw invalidTargets(line: #line) }
                guard (top + 12..<bottom - 20).allSatisfy({ sample(ink, innerX.lowerBound, $0) == 0 }),
                      (top + 4..<top + 20).contains(where: { sample(ink, midX, $0) == 255 }),
                      (top + 24..<bottom - 20).contains(where: { sample(ink, midX, $0) == 255 })
                else { throw invalidTargets(line: #line) }

                // Detect the full word, not a few letters or an ellipsis. Compare the exact glyph
                // pixels to a separate full-caption draw, ignoring translation of the tight ink bounds.
                if index == 3 || index == 4 {
                    let selected = index == 3 ? ink : shifted
                    let idle = index == 3 ? shifted : ink
                    func standsOut(at x: Int, _ y: Int) -> Bool {
                        sample(selected, x, y) == 255 && sample(idle, x, y) == 0
                    }
                    let rim = (top..<top + 4).contains { standsOut(at: midX, $0) }
                        || (bottom - 4..<min(bottom + 2, standard.height)).contains { standsOut(at: midX, $0) }
                        || (Int(tile.minX)..<Int(tile.minX) + 6).contains { standsOut(at: $0, top + 21) }
                    guard rim else { throw invalidTargets(line: #line) }
                }
                let labelRows = (bottom - 21)..<(bottom - 3)
                let reference = try bitmapContext(size: CGSize(width: 160, height: 24))
                guard let referencePixels = reference.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.missingArtwork }
                func mask(x: Range<Int>, y: Range<Int>, pixel: (Int, Int) -> UInt8) -> Set<[Int]> {
                    let points = y.flatMap { row in x.compactMap { column in pixel(column, row) == 255 ? [column, row] : nil } }
                    guard let left = points.map({ $0[0] }).min(), let top = points.map({ $0[1] }).min() else { return [] }
                    return Set(points.map { [$0[0] - left, $0[1] - top] })
                }
                let labelColumns = (Int(tile.minX) + 3)..<(Int(tile.maxX) - 3)
                let actual = mask(x: labelColumns, y: labelRows) { sample(ink, $0, $1) }
                let name = captions[index]
                let possible = [1.0, 2.0].contains { scale in
                    // Even/odd tile widths can place a centred glyph half a pixel apart.
                    [0.0, 0.5].contains { offset in
                        reference.clear(CGRect(x: 0, y: 0, width: 160, height: 24))
                        GamePixelTypography.draw(name, in: CGRect(x: offset, y: 0, width: 160, height: 24), context: reference,
                            typography: nil, maximumScale: scale, bitmapOnly: true, monochrome: true)
                        return actual == mask(x: 0..<160, y: 0..<24) { referencePixels[$1 * reference.bytesPerRow + $0 * 4] }
                    }
                }
                guard possible else {
                    try save(context: standard, to: output.appendingPathComponent("failed-\(pose).png"))
                    FileHandle.standardError.write(Data("Unexpected \(pose) caption \(name), tile \(tile), mask \(actual.count) \(actual.map { $0[0] }.max() ?? 0)x\(actual.map { $0[1] }.max() ?? 0)\n".utf8))
                    throw invalidTargets(line: #line)
                }
            }

            try save(context: standard, to: output.appendingPathComponent("duo-1bit-\(pose).png"))
            guard let pixels = standard.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.missingArtwork }
            // Simulate an inverted display by swapping black/white after compositing.
            for i in stride(from: 0, to: standard.bytesPerRow * standard.height, by: 4) {
                for component in 0..<3 { pixels[i + component] = 255 - pixels[i + component] }
            }
            try save(context: standard, to: output.appendingPathComponent("duo-1bit-\(pose)-inverted.png"))
        }
        print("PASS: Duo 1-bit skill captions, counts, icons, selection and touch targets; four offscreen captures.")
    }
}
