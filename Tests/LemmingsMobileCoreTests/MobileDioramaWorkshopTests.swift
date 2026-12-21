import NxlvKit
import Testing
@testable import LemmingsMobileCore

struct MobileDioramaWorkshopTests {
    @Test func workshopUsesDescriptiveTitlesWithoutChangingLevelIdentity() throws {
        let expectedTitles = [NxlvKit.L10n.text("Dig Down"), NxlvKit.L10n.text("Across the Gap")]
        #expect(MobileDioramaWorkshop.levels.map(\.title) == expectedTitles)

        for (index, title) in expectedTitles.enumerated() {
            let level = try MobileDioramaWorkshop.open(index: index)
            #expect(level.summary.title == title)
            #expect(level.session.levelIdentifier == "vision/workshop/\(index)")
        }
    }
}
