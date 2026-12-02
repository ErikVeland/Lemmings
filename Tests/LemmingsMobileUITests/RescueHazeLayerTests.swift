import CoreGraphics
import LemmingsGameArt
import QuartzCore
import Testing

@MainActor struct RescueHazeLayerTests {
    @Test func hazeFadesInwardOnAllEdgesAndClearsWhenDisabled() throws {
        let haze = RescueBackgroundGlow()
        let viewport = CGRect(x: 10, y: 10, width: 380, height: 280)
        let surface = CALayer()
        surface.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        surface.addSublayer(haze.layer)

        func render() throws -> [UInt8] {
            let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8,
                bytesPerRow: 1600, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(surface.bounds)
            surface.render(in: context)
            return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 480_000))
        }

        let inactive = try render()
        haze.update(in: viewport, amount: 1)
        let earned = try render()
        func rgb(_ pixels: [UInt8], _ x: Int, _ y: Int) -> ArraySlice<UInt8> {
            let start = (y * 400 + x) * 4
            return pixels[start..<start + 3]
        }
        for (x, y, innerX, innerY) in [(12, 150, 16, 150), (387, 150, 383, 150),
                                      (200, 12, 200, 16), (200, 287, 200, 283)] {
            let outer = Array(rgb(earned, x, y))
            #expect(outer[0] > outer[1] && outer[1] > outer[2])
            #expect(outer[0] > rgb(earned, innerX, innerY).first!)
        }
        #expect(rgb(earned, 200, 150) == rgb(inactive, 200, 150))
        #expect(rgb(earned, 9, 150) == rgb(inactive, 9, 150))
        haze.update(in: viewport, amount: 0)
        #expect(try render() == inactive)
    }

    @Test func stableCueAndResizingKeepTheSameTextures() throws {
        let haze = RescueBackgroundGlow()
        let viewport = CGRect(x: 0, y: 0, width: 640, height: 320)
        haze.update(in: viewport, amount: 1)
        let strips = try #require(haze.layer.sublayers)
        let textures = strips.compactMap { $0.contents.map { ObjectIdentifier($0 as AnyObject) } }
        #expect(textures.count == 4)
        for _ in 0..<1_000 { haze.update(in: viewport, amount: 1) }
        haze.update(in: CGRect(x: 20, y: 30, width: 3008, height: 1692), amount: 1)
        #expect(haze.layer.frame == CGRect(x: 20, y: 30, width: 3008, height: 1692))
        #expect(haze.layer.sublayers == strips)
        #expect(strips.compactMap { $0.contents.map { ObjectIdentifier($0 as AnyObject) } } == textures)
    }
}
