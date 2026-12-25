import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LemmingsGameArt

struct MenuHolidayTests {
    @Test func holidayWindowsUseLocalCalendarAndInclusiveBoundaries() throws {
        let zone = try #require(TimeZone(identifier: "Australia/Brisbane"))
        let parser = ISO8601DateFormatter()
        func holiday(_ timestamp: String) throws -> GameMenuHoliday? {
            GameMenuHoliday.current(at: try #require(parser.date(from: timestamp)), timeZone: zone)
        }
        #expect(try holiday("2026-12-23T13:59:59Z") == nil)
        #expect(try holiday("2026-12-23T14:00:00Z") == .christmas)
        #expect(try holiday("2026-12-26T13:59:59Z") == .christmas)
        #expect(try holiday("2026-12-26T14:00:00Z") == nil)
        #expect(try holiday("2026-12-30T13:59:59Z") == nil)
        #expect(try holiday("2026-12-30T14:00:00Z") == .newYear)
        #expect(try holiday("2027-01-01T13:59:59Z") == .newYear)
        #expect(try holiday("2027-01-01T14:00:00Z") == nil)
        #expect(try holiday("2027-12-24T00:00:00Z") == .christmas)
    }

    @Test func newYearOverridesDecemberTraditionOnAllPlatforms() throws {
        let zone = try #require(TimeZone(identifier: "Australia/Brisbane"))
        let parser = ISO8601DateFormatter()
        let christmas = try #require(parser.date(from: "2026-12-25T00:00:00Z"))
        let ordinary = try #require(parser.date(from: "2026-12-20T00:00:00Z"))
        let eve = try #require(parser.date(from: "2026-12-31T00:00:00Z"))
        let day = try #require(parser.date(from: "2027-01-01T00:00:00Z"))
        for tradition in [false, true] {
            #expect(GameMenuHoliday.logoFamily(at: christmas, timeZone: zone, decemberTradition: tradition) == "holiday")
            #expect(GameMenuHoliday.logoFamily(at: eve, timeZone: zone, decemberTradition: tradition) == "new-year")
            #expect(GameMenuHoliday.logoFamily(at: day, timeZone: zone, decemberTradition: tradition) == "new-year")
        }
        #expect(GameMenuHoliday.logoFamily(at: ordinary, timeZone: zone, decemberTradition: true) == "holiday")
        #expect(GameMenuHoliday.logoFamily(at: ordinary, timeZone: zone, decemberTradition: false) == nil)
    }

    @Test func newYearDecoratesTransparentSpaceWithoutObscuringWordmark() throws {
        let context = try #require(CGContext(data: nil, width: 320, height: 100,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.8, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 80, y: 20, width: 160, height: 60))
        let original = try #require(context.makeImage())
        let decorated = try #require(GameHolidayArt.decorate(original, holiday: .newYear))
        #expect(decorated.width == original.width && decorated.height == original.height)
        let originalData = try #require(original.dataProvider?.data) as Data
        let decoratedData = try #require(decorated.dataProvider?.data) as Data
        #expect(originalData != decoratedData)
        #expect(originalData.count == decoratedData.count)
        let pixelsIntact = (0..<100).allSatisfy { row in
            (0..<320).allSatisfy { column in
                let i = row * original.bytesPerRow + column * 4
                return originalData[i + 3] != 255 || originalData[i..<i + 4] == decoratedData[i..<i + 4]
            }
        }
        #expect(pixelsIntact)
    }
}
