import CoreGraphics
import Foundation
import ImageIO
import LemmingsGameArt
import Testing

struct MobileCheckpointRecoveryArtTests {
    @Test func failedSaveOffersRetryAndBackOnEveryScreen() throws {
        let page = GameRecoveryArt.page(title: "SAVE FAILED", includesMenu: false)
        #expect(page.footer.filter(\.primary).map(\.id) == ["retry"])
        #expect(page.backAction?.id == "back")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let typography = GameMenuTypography(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings"))
        for (name, width, height) in [("phone", 320.0, 568.0), ("duo", 589, 794), ("tablet", 834, 1194), ("tv", 1920, 1080)] {
            let layout = GameFrontEnd.layout(page, width: width, minimumHeight: height)
            #expect(Set(layout.targets.map { $0.action.id }) == ["retry", "back"])
            for target in layout.targets {
                #expect(target.frame.width >= 44 && target.frame.height >= 44)
                #expect(CGRect(origin: .zero, size: layout.size).contains(target.frame))
                #expect(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == target.action.id)
            }
            guard let typography else { continue }
            let context = try #require(CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: layout.size.height)
            context.scaleBy(x: 1, y: -1)
            GameFrontEnd.draw(page, layout: layout, typography: typography, highlighted: "retry",
                              fullButtonFocus: name == "tv", in: context)
            let image = try #require(context.makeImage())
            if let output = ProcessInfo.processInfo.environment["LEMMINGS_CHECKPOINT_RENDER_DIR"] {
                let url = URL(fileURLWithPath: output).appendingPathComponent(name + ".png")
                let writer = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(writer, image, nil)
                #expect(CGImageDestinationFinalize(writer))
            }
        }
    }
}
