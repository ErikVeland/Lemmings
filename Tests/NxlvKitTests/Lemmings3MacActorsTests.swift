import Testing
@testable import NxlvKit

struct Lemmings3MacActorsTests {
    @Test func diagonalUsesOnlyOpaquePaletteNeighbours() throws {
        var palette = [UInt8](repeating: 0, count: 1024)
        for i in 0..<32 { palette[i * 4] = UInt8(i) }
        palette[4..<7] = [0x00, 0x20, 0x50]
        var rgba = [UInt8](repeating: 0, count: 16 * 16 * 4)
        func put(_ x: Int, _ y: Int, _ red: UInt8, alpha: UInt8 = 255) {
            let offset = (y * 16 + x) * 4
            rgba[offset..<(offset + 4)] = [red, 0, 0, alpha]
        }
        for x in [2, 6, 10] {
            put(x, 2, 3)
            put(x - 1, 2, 9)
        }
        put(2, 1, 9)
        put(6, 1, 9, alpha: 0)
        put(10, 1, 99)
        let frame = try SequelMacFrame(width: 16, height: 16, rgba: rgba, sourcePalette: palette)
        var output = [UInt8](repeating: 255, count: 32 * 32 * 4)
        Lemmings3MacActors.refine(frame, output: &output)
        func corner(_ x: Int) -> UInt8 { output[(4 * 32 + x * 2) * 4] }
        #expect(corner(2) == 9)
        #expect(corner(6) == 255)
        #expect(corner(10) == 255)
    }
}
