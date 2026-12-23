import Foundation
import Testing
import LemmingsMobileCore

struct SharedSkillArtworkTests {
    @Test func chroniclesRetainsOnlyAuthoredSilhouette() throws {
        var pixels = [UInt8](repeating: 255, count: 35*40*4)
        for y in 0..<40 { for x in 0..<35 {
            let i = (y*35+x)*4
            let colour: [UInt8] = (12...21).contains(x) && (9...25).contains(y)
                ? [12, 55, 123, 255] : [187, 176, 8, 255]
            pixels.replaceSubrange(i..<i+4, with: colour)
        }}
        let tile = try MobilePixelFrame(width: 35, height: 40, rgba: Data(pixels))
        let icon = try #require(MobileSkillArtwork.chroniclesSkillArt(tile))
        #expect(icon.width == 10)
        #expect(icon.height == 17)
        #expect(icon.rgba == Data(Array(repeating: [UInt8(12),55,123,255], count: 170).flatMap { $0 }))
    }
}
