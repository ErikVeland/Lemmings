import Foundation
import CoreGraphics
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import Testing
@testable import LemmingsMobileUI

struct NeoLemmixReleaseCatalogueTests {
    static let resources = ProcessInfo.processInfo.environment["LEMMINGS_RELEASE_RESOURCES"]
        ?? ProcessInfo.processInfo.environment["LEMMINGS_NEO_RELEASE_RESOURCES"]

    @Test(.enabled(if: resources != nil, "Requires prepared release resources"))
    @MainActor func actualNeoLemmixToolbarProvidesAllSkillIcons() throws {
        let root = URL(fileURLWithPath: try #require(Self.resources))
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let library = try NeoLemmixMobileLibrary(directory: root.appendingPathComponent("NeoLemmix"),
            storage: MobileStorage(directory: scratch), isolatesProgress: true)
        let index = try #require(library.firstStarterIndex)
        let session = try library.loadLevel(at: index).session
        for control in session.snapshot.skills.indices {
            let frame = try #require(session.skillCursorFrame(control: control))
            #expect(frame.rgba.enumerated().contains { $0.offset % 4 == 3 && $0.element > 0 })
        }
        // Exercise the production HUD entry point, not just sprite extraction.
        let snapshot = session.snapshot
        let icons = snapshot.skills.indices.map { session.skillCursorFrame(control: $0).flatMap(MobileBitmapRenderer.image) }
        for (width, height, television) in [(390, 844, false), (834, 590, false), (1920, 1080, true)] {
            let layout = MobileHUDLayout.make(container: .init(width: Double(width), height: Double(height)),
                safeArea: .init(), hasRate: true, skillCount: snapshot.skills.count,
                engineIdentifier: session.engineIdentifier, television: television)
            func draw(_ images: [CGImage?]) throws -> CGContext {
                let cg = try #require(CGContext(data: nil, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                cg.translateBy(x: 0, y: CGFloat(height)); cg.scaleBy(x: 1, y: -1)
                MobileHUDRenderer(layout: layout, snapshot: snapshot, selectedSkill: 0, paused: false,
                    speed: 1, endRunArmed: false, panelImage: nil, typography: nil,
                    skillIcons: images, statusDetails: .init(lostCount: 0, deathCounter: ("", ""),
                    engineIdentifier: session.engineIdentifier)).draw(in: cg, bounds: CGRect(x: 0, y: 0, width: width, height: height))
                return cg
            }
            let blank = try draw([])
            let actual = try draw(icons)
            let a = try #require(actual.data), b = try #require(blank.data)
            for item in MobileHUDRenderer.targets(layout: layout, snapshot: snapshot, selectedSkill: 0,
                paused: false, speed: 1, endRunArmed: false) {
                guard case .skill = item.action else { continue }
                let box = item.frame.insetBy(dx: 3, dy: 3).integral
                let changed = (Int(box.minY)..<Int(box.maxY)).contains { row in
                    let offset = row * actual.bytesPerRow + Int(box.minX) * 4
                    return memcmp(a.advanced(by: offset), b.advanced(by: offset), Int(box.width) * 4) != 0
                }
                #expect(changed, "NeoLemmix toolbar must draw each real skill at \(width)×\(height)")
            }
        }
        let clone = try #require(session.makeReplayClone())
        for control in session.snapshot.skills.indices { #expect(clone.skillCursorFrame(control: control) == session.skillCursorFrame(control: control)) }
        let all = MobileSkillArtwork.neoSkillIcons(NeoLemmixSkill.allCases, styles: root.appendingPathComponent("NeoLemmix/styles"), theme: "orig_dirt")
        #expect(all.count == NeoLemmixSkill.allCases.count)
        #expect(all.allSatisfy { $0 != nil })
    }

    @Test(.enabled(if: resources != nil, "Requires the prepared release resources"))
    func everyBundledLevelStartsWithoutImports() throws {
        let root = URL(fileURLWithPath: try #require(Self.resources))
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let library = try NeoLemmixMobileLibrary(directory: root.appendingPathComponent("NeoLemmix"),
            storage: MobileStorage(directory: scratch), isolatesProgress: true)
        #expect(library.cataloguePacks.map { $0.count }.sorted() == [80, 120, 160, 514])
        #expect(library.unavailableIndices.isEmpty)
        #expect(library.firstStarterIndex != nil)
        var started = 0
        for index in library.levels.indices {
            let entry = library.levels[index]
            do {
                try autoreleasepool {
                    let session = try library.loadLevel(at: index).session
                    let map = try #require(session.dioramaTerrain, "No spatial terrain. \(entry.title)")
                    #expect(map.artwork.count == map.width * map.height * 4, "No spatial artwork. \(entry.title)")
                    let before = session.snapshot.tick
                    session.tick()
                    #expect(session.snapshot.tick > before, "Did not advance. \(entry.title)")
                    let frame = try session.render(highlight: nil)
                    #expect(frame.width > 0 && frame.height > 0)
                }
                started += 1
            } catch {
                Issue.record("Level \(index + 1) (\(entry.title)) failed to start. \(error)")
            }
        }
        #expect(started == 874)
        #expect(!FileManager.default.fileExists(atPath: scratch.path))
    }
}
