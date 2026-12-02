import Foundation
import Testing
@testable import NxlvKit

struct SequelFanPackTests {
    @Test func looseLemmings2LevelsHavePackScopedIdentity() throws {
        let first = try SequelFanPack(name: "LEVEL040.DAT", data: l2Level(title: "First"))
        let renamed = try SequelFanPack(name: "renamed.dat", data: l2Level(title: "First"))
        let second = try SequelFanPack(name: "LEVEL040.DAT", data: l2Level(title: "Second"))
        #expect(first.engine == .lemmings2)
        #expect(first.id == renamed.id)
        #expect(first.id != second.id)
        let entry = try #require(first.levels.first)
        #expect(entry.title == "First")
        #expect(entry.style == 4)
        #expect(entry.number == 40)
    }

    @Test func chroniclesObjectsResolveWithinTheLevelFolder() throws {
        let level = l3Level()
        let permanent = Data([1, 0, 2, 0, 3, 0])
        let temporary = Data([4, 0, 5, 0, 6, 0])
        let pack = try SequelFanPack(title: "Chronicles", files: [
            "tribe/LEVEL201.DAT": level,
            "tribe/perm011.obs": permanent,
            "tribe/temp012.obs": temporary,
            "other/PERM011.OBS": Data(),
            "other/LEVEL201.DAT": level,
        ])
        #expect(pack.engine == .lemmings3)
        #expect(pack.levels.count == 2)
        let available = try #require(pack.levels.first(where: { $0.path == "tribe/LEVEL201.DAT" }))
        let missing = try #require(pack.levels.first(where: { $0.path == "other/LEVEL201.DAT" }))
        #expect(available.permanentObjects == permanent)
        #expect(available.temporaryObjects == temporary)
        #expect(available.isAvailable)
        #expect(!missing.isAvailable)
        let changed = try SequelFanPack(title: "Chronicles", files: [
            "tribe/LEVEL201.DAT": level,
            "tribe/perm011.obs": permanent,
            "tribe/temp012.obs": Data(),
        ])
        #expect(available.fingerprint != changed.levels.first?.fingerprint)
    }

    @Test func invalidNamesAndMixedEnginesAreRejected() throws {
        #expect(throws: SequelFanPack.Failure.self) {
            try SequelFanPack(title: "Unsafe", files: ["../LEVEL040.DAT": l2Level(title: "First")])
        }
        #expect(throws: SequelFanPack.Failure.self) {
            try SequelFanPack(title: "Mixed", files: [
                "LEVEL040.DAT": l2Level(title: "First"), "LEVEL201.DAT": l3Level(),
            ])
        }
    }

    private func l2Level(title: String) -> Data {
        var header = [UInt8](repeating: 0, count: 74)
        header.replaceSubrange(0..<title.utf8.count, with: title.utf8)
        var chunks = Data("L2LV".utf8)
        for (tag, body) in [("L2LH", header), ("L2MH", [4, 0, 0, 0]), ("L2MP", []), ("L2BO", [])] {
            chunks.append(contentsOf: tag.utf8)
            chunks.append(contentsOf: [0, 0, 0, UInt8(body.count)])
            chunks.append(contentsOf: body)
        }
        return Data("FORM".utf8) + Data([0, 0, 0, UInt8(chunks.count)]) + chunks
    }

    private func l3Level() -> Data {
        Data([5, 0, 0, 0, 0, 0, 12, 0, 11, 0, 3, 0, 40, 0, 40, 0] + [UInt8](repeating: 0, count: 14))
    }
}
