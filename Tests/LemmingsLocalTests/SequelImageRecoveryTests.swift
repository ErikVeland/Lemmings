#if os(macOS)
import AppKit
import NxlvKit
import Testing
@testable import LemmingsLocal

@MainActor struct SequelImageRecoveryTests {
    @Test func invalidFramePreservesPreviousPixelsAndRetriesRevision() throws {
        let menu = Lemmings2MenuCanvas(frame: .zero)
        let palette = [UInt8](repeating: 255, count: 1024)
        @MainActor func make(_ pixels: [UInt8]) throws -> NSImage {
            try menu.makeImage(pixels, width: 2, height: 1, palette: palette)
        }
        #expect(throws: (any Error).self) { try make([1]) }
        var terrain = SequelTerrainImage()
        try terrain.update(revision: 1) { try make([1, 1]) }
        let previous = try #require(terrain.image)
        let before = try #require(previous.tiffRepresentation)
        #expect(throws: (any Error).self) {
            try terrain.update(revision: 2) { try make([]) }
        }
        #expect(terrain.image === previous)
        #expect(terrain.revision == 1)
        try terrain.update(revision: 2) { try make([1, 1]) }
        #expect(terrain.revision == 2)
        #expect(terrain.image?.tiffRepresentation == before)
        terrain.invalidate()
        #expect(terrain.revision == nil)
        #expect(terrain.image?.tiffRepresentation == before)
    }
}
#endif
