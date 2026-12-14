import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LemmingsGameArt

struct DecemberLogoTests {
    @Test func localDecemberIncludesBothBoundaryDays() throws {
        let zone = try #require(TimeZone(identifier: "Australia/Brisbane"))
        let parser = ISO8601DateFormatter()
        func family(_ timestamp: String) throws -> String? {
            let date = try #require(parser.date(from: timestamp))
            return GameMenuLogo.decemberFamily(at: date, timeZone: zone)
        }
        #expect(try family("2026-11-30T13:59:59Z") == nil)
        #expect(try family("2026-11-30T14:00:00Z") == "xmas")
        #expect(try family("2026-12-25T00:00:00Z") == "holiday")
        #expect(try family("2026-12-31T13:59:59Z") == "xmas")
        #expect(try family("2026-12-31T14:00:00Z") == nil)
        #expect(try family("2027-12-01T00:00:00Z") == "xmas")
    }

    @Test func storeMarkFitsTheSameHomeHeader() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/UltimateLemmix/MenuArtwork/ultimate-lemmix.png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let original = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let winter = try #require(GameMenuLogo.winterMark(original))
        let size = GameMenuLogo.logicalSize(of: winter)
        #expect(size == GameMenuLogo.logicalSize(of: original))
        for width: CGFloat in [320, 390, 768, 1024, 1440] {
            let header = CGRect(x: 0, y: 0, width: width, height: GameMenuLogo.preferredHeight(width: width))
            let frame = GameMenuLogo.frame(canvasSize: size, originalWidth: size.width,
                in: header, wholeNumberScale: false)
            #expect(header.insetBy(dx: -1, dy: -1).contains(frame))
        }
    }
}
