import Foundation
import Testing

@testable import NxlvKit

@Suite("NeoLemmix bundled and player libraries")
struct NeoLemmixLibraryTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("NeoLibraryTests-\(UUID().uuidString)")

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// A style with one terrain piece, enough for a complete resolution.
    private func style(_ name: String, in styles: URL) throws {
        let folder = styles.appendingPathComponent(name)
        try write("", to: folder.appendingPathComponent("terrain/block.png"))
    }

    private func pack(_ folder: String, title: String, levels: [(id: String, style: String)],
                      in levelsRoot: URL) throws {
        let pack = levelsRoot.appendingPathComponent(folder)
        try write("TITLE \(title)\n", to: pack.appendingPathComponent("info.nxmi"))
        for level in levels {
            try write("""
            TITLE Level \(level.id)
            ID \(level.id)
            WIDTH 160
            HEIGHT 80
            LEMMINGS 1
            SAVE_REQUIREMENT 1
            $TERRAIN
              STYLE \(level.style)
              PIECE block
              X 0
              Y 0
            $END
            """, to: pack.appendingPathComponent("\(level.id).nxlv"))
        }
    }

    @Test("Bundled packs win, and each level uses a styles root that resolves it")
    func bundledFirst() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = NeoLemmixLibrary.Source(
            levelsRoot: root.appendingPathComponent("bundle/levels"),
            stylesRoot: root.appendingPathComponent("bundle/styles"))
        let player = NeoLemmixLibrary.Source(
            levelsRoot: root.appendingPathComponent("player/levels"),
            stylesRoot: root.appendingPathComponent("player/styles"))
        try style("orig_dirt", in: bundled.stylesRoot!)
        try style("orig_dirt", in: player.stylesRoot!)
        try style("community", in: player.stylesRoot!)
        try pack("Redux", title: "Redux",
                 levels: [("x0000000000000001", "orig_dirt"), ("x0000000000000002", "community")],
                 in: bundled.levelsRoot)
        try pack("Redux", title: "Redux", levels: [("x0000000000000009", "orig_dirt")],
                 in: player.levelsRoot)
        try pack("Mine", title: "Mine", levels: [("x0000000000000003", "orig_dirt")],
                 in: player.levelsRoot)

        let bundleOnly = NeoLemmixLibrary.discover([bundled])
        #expect(bundleOnly.count == 1)
        let redux = try #require(bundleOnly.first)
        #expect(redux.stylesRoot(for: redux.pack.levels[0]) == bundled.stylesRoot)
        #expect(redux.stylesRoot(for: redux.pack.levels[1]) == nil)

        let combined = NeoLemmixLibrary.discover([bundled, player])
        #expect(combined.map(\.pack.title) == ["Redux", "Mine"])
        #expect(combined[0].pack.levels.count == 2, "The player copy must not replace the bundled pack")
        #expect(combined[0].stylesRoot(for: combined[0].pack.levels[1]) == player.stylesRoot)
        #expect(combined[1].stylesRoot(for: combined[1].pack.levels[0]) == player.stylesRoot)
    }

    @Test("Incomplete bundled style pieces fall back to the player's styles")
    func partialStyles() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = NeoLemmixLibrary.Source(
            levelsRoot: root.appendingPathComponent("bundle/levels"),
            stylesRoot: root.appendingPathComponent("bundle/styles"), hasPartialStyles: true)
        let player = NeoLemmixLibrary.Source(
            levelsRoot: root.appendingPathComponent("player/levels"),
            stylesRoot: root.appendingPathComponent("player/styles"))
        try write("", to: bundled.stylesRoot!.appendingPathComponent("dirt/terrain/other.png"))
        try style("dirt", in: player.stylesRoot!)
        let id = "x0000000000000001"
        try pack("Release", title: "Fiat Lem!", levels: [(id, "dirt")], in: bundled.levelsRoot)

        let pack = try #require(NeoLemmixLibrary.discover([bundled]).first)
        #expect(pack.stylesRoots.isEmpty)
        let found = try #require(NeoLemmixLibrary.discover([bundled, player]).first)
        #expect(found.stylesRoots[id] == player.stylesRoot)
        #expect(NeoLemmixLibrary.locate(packID: pack.pack.id, levelID: id, in: [bundled, player])?.stylesRoot
                == player.stylesRoot)
    }

    @Test("An imported style directory cannot hide missing pieces or replace a complete root")
    func importedPieceCoverageAndRevision() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let player = NeoLemmixLibrary.Source(levelsRoot: root.appendingPathComponent("player/levels"),
            stylesRoot: root.appendingPathComponent("player/styles"))
        let other = NeoLemmixLibrary.Source(levelsRoot: root.appendingPathComponent("bundle/levels"),
            stylesRoot: root.appendingPathComponent("bundle/styles"))
        let first = "x0000000000000001", second = "x0000000000000002"
        try pack("Mine", title: "Mine", levels: [(first, "dirt"), (second, "dirt")], in: player.levelsRoot)
        let file = player.levelsRoot.appendingPathComponent("Mine/\(second).nxlv")
        let original = try String(contentsOf: file, encoding: .utf8)
        try write(original + "\n$TERRAIN\n STYLE dirt\n PIECE grass\n X 40\n Y 0\n$END\n", to: file)
        try style("dirt", in: player.stylesRoot!)
        try write("collision A", to: player.stylesRoot!.appendingPathComponent("dirt/terrain/block.png"))
        try write("collision B", to: other.stylesRoot!.appendingPathComponent("dirt/terrain/block.png"))
        try write("grass", to: other.stylesRoot!.appendingPathComponent("dirt/terrain/grass.png"))
        let partial = try #require(NeoLemmixLibrary.discover([player]).first)
        #expect(partial.stylesRoots[first] == player.stylesRoot && partial.stylesRoots[second] == nil)
        #expect(partial.styleErrors[second]?.contains("dirt/grass") == true)
        for sources in [[player, other], [other, player]] {
            let found = try #require(NeoLemmixLibrary.discover(sources).first)
            #expect(found.stylesRoots[first] == player.stylesRoot)
            #expect(found.stylesRoots[second] == other.stylesRoot)
            #expect(found.styleErrors.isEmpty)
            #expect(NeoLemmixLibrary.locate(packID: found.pack.id, levelID: second, in: sources)?.stylesRoot == other.stylesRoot)
            #expect(NeoLemmixLibrary.stylesRoot(for: file, candidates: sources.compactMap(\.stylesRoot)) == other.stylesRoot)
        }
        try FileManager.default.removeItem(at: other.stylesRoot!.appendingPathComponent("dirt/terrain/block.png"))
        #expect(NeoLemmixLibrary.stylesRoot(for: file, candidates: [player.stylesRoot!, other.stylesRoot!]) == nil)
        let missing = try #require(NeoLemmixLibrary.discover([player, other]).first)
        #expect(missing.stylesRoots[second] == nil)
        try write(original, to: file)
        let changed = try #require(NeoLemmixLibrary.discover([player, other]).first)
        #expect(changed.stylesRoots[second] == player.stylesRoot)
        #expect(changed.stylesRoot(for: missing.pack.levels[1]) == nil)
    }

    @Test("Default style aliases can resolve a piece without a folder named after the old style")
    func aliasRoot() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = NeoLemmixLibrary.Source(levelsRoot: root.appendingPathComponent("levels"),
            stylesRoot: root.appendingPathComponent("styles"))
        try pack("Mine", title: "Mine", levels: [("x0000000000000001", "legacy")], in: source.levelsRoot)
        try style("new", in: source.stylesRoot!)
        try write("$STYLE\n FROM legacy\n TO new\n$END", to: source.stylesRoot!.appendingPathComponent("default/alias.nxmi"))
        let library = try #require(NeoLemmixLibrary.discover([source]).first)
        #expect(library.stylesRoots.count == 1)
    }

    @Test("A saved run finds its level by IDs after its old path is gone")
    func locateByIDs() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = NeoLemmixLibrary.Source(
            levelsRoot: root.appendingPathComponent("levels"),
            stylesRoot: root.appendingPathComponent("styles"))
        try style("orig_dirt", in: bundled.stylesRoot!)
        try pack("Redux", title: "Redux", levels: [("x0000000000000001", "orig_dirt")],
                 in: bundled.levelsRoot)
        let packID = try #require(NeoLemmixLibrary.discover([bundled]).first).pack.id

        let found = try #require(NeoLemmixLibrary.locate(
            packID: packID, levelID: "x0000000000000001", in: [bundled]))
        #expect(found.level.url.lastPathComponent == "x0000000000000001.nxlv")
        #expect(found.stylesRoot == bundled.stylesRoot)
        #expect(NeoLemmixLibrary.locate(packID: packID, levelID: "x0000000000000002", in: [bundled]) == nil)
        #expect(NeoLemmixLibrary.locate(packID: "other", levelID: "x0000000000000001", in: [bundled]) == nil)
    }
}
