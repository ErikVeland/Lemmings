import Foundation
import LemmingsMobileCore
import NxlvKit
import Testing
@testable import LemmingsMobileUI

struct NeoLemmixReleaseCatalogueTests {
    static let resources = ProcessInfo.processInfo.environment["LEMMINGS_RELEASE_RESOURCES"]
        ?? ProcessInfo.processInfo.environment["LEMMINGS_NEO_RELEASE_RESOURCES"]

    @Test(.enabled(if: resources != nil, "Requires prepared release resources"))
    func actualNeoLemmixToolbarProvidesAllSkillIcons() throws {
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
