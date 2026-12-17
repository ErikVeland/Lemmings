import CoreGraphics
import Foundation
import ImageIO
import Testing
import LemmingsGameArt

struct MobileProfileDisplayTests {
    private func profile(_ scale: CGFloat, contrast: Bool = false) -> GameFrontEnd.Page {
        MobileCareerArt.firstPlayer(initials: "LEM", portrait: 2, status: "", busy: false,
                                    textScale: scale, increasedContrast: contrast)
    }

    @Test func largerLabelsReflowAndKeepEveryInputReachable() throws {
        for size in [CGSize(width: 280, height: 568), .init(width: 390, height: 844),
                     .init(width: 744, height: 1133), .init(width: 568, height: 320),
                     .init(width: 495, height: 720), .init(width: 320, height: 720)] {
            let standard = GameFrontEnd.layout(profile(1), width: size.width, minimumHeight: size.height)
            let large = GameFrontEnd.layout(profile(2), width: size.width, minimumHeight: size.height)
            #expect(large.targets[0].frame.height > standard.targets[0].frame.height)
            #expect(large.targets.map(\.action.id) == standard.targets.map(\.action.id))
            for target in large.targets {
                let frame = target.frame
                #expect(frame.height >= 44 && frame.width >= 44)
                #expect(CGRect(origin: .zero, size: large.size).contains(frame))
                #expect(large.action(at: CGPoint(x: frame.midX, y: frame.midY)) == target.action.id)
                #expect(large.targets.filter { $0.frame.intersects(frame) }.count == 1)
            }
        }
    }

    private static let artwork = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build/mac-artwork/export/lemmings")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: artwork.path)))
    func contrastAndTextSizeChangeTheRenderedProfileIndependently() throws {
        let type = try #require(GameMenuTypography(directory: Self.artwork))
        func pixels(_ page: GameFrontEnd.Page, _ name: String) throws -> Data {
            let layout = GameFrontEnd.layout(page, width: 390, minimumHeight: 844)
            let context = try #require(CGContext(data: nil, width: 390, height: 844, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: 844)
            context.scaleBy(x: 1, y: -1)
            GameFrontEnd.draw(page, layout: layout, typography: type, highlighted: "firstPlay", in: context)
            let image = try #require(context.makeImage())
            if let path = ProcessInfo.processInfo.environment["LEMMINGS_PROFILE_RENDER_DIR"] {
                let url = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
                let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(file, image, nil)
                #expect(CGImageDestinationFinalize(file))
            }
            return try #require(image.dataProvider?.data) as Data
        }
        let normal = try pixels(profile(1), "default")
        let contrast = try pixels(profile(1, contrast: true), "contrast")
        let large = try pixels(profile(2), "large")
        #expect(normal != contrast)
        #expect(normal != large)
    }
}
