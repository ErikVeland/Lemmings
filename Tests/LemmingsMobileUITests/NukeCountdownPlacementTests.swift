import CoreGraphics
import LemmingsGameArt
import Testing

@MainActor struct NukeCountdownPlacementTests {
    @Test func countdownMovesExactlyOneLevelPixelOnlyDuringNuke() throws {
        let renderer = BombCountdownRenderer()
        let anchor = CGPoint(x: 150, y: 80)
        for scale in [1, 2, 3] {
            for zoom: CGFloat in [1.5, 3, 4] {
                func draw(nuke: Bool) throws -> CGRect {
                    let context = try #require(CGContext(data: nil, width: 300 * scale, height: 100 * scale,
                        bitsPerComponent: 8, bytesPerRow: 300 * scale * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                    context.translateBy(x: 0, y: CGFloat(100 * scale))
                    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
                    return renderer.draw(seconds: 4, above: anchor, zoom: zoom, nukeActive: nuke, in: context)
                }
                let ordinary = try draw(nuke: false)
                let nuke = try draw(nuke: true)
                #expect(abs(ordinary.maxY - anchor.y) < 0.001)
                #expect(abs(nuke.maxY - (anchor.y - zoom)) < 0.001)
                #expect(nuke.midX == ordinary.midX && nuke.size == ordinary.size)
            }
        }
    }
}
