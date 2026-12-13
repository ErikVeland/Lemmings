import CoreGraphics
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import Testing

@MainActor struct ResultProgressLayoutTests {
    private func position(_ cleared: Int, manifest: String = "test-route", total: Int? = nil) throws -> GoldenPathPosition {
        let total = ",\"totalClears\":\(total ?? cleared)"
        let json = """
        {"manifestRevision":"\(manifest)","rulesRevision":"classic-dos-v1","slotCount":100,"consecutiveClears":\(cleared)\(total)}
        """
        return try JSONDecoder().decode(GoldenPathPosition.self, from: Data(json.utf8))
    }

    @Test func panelOnlyPlotsAMatchingPublishedMarkerAndNeverInventsTotals() throws {
        let local = try position(8)
        let sameRoute = GoldenPathMarker(id: UUID(), position: try position(19), publishedAt: .distantPast)
        let otherRoute = GoldenPathMarker(id: UUID(), position: try position(19, manifest: "other"), publishedAt: .distantPast)
        let totals = SavedLemmingsCounter(local: 1_234, global: nil)
        let current = MobileResultProgress(cleared: local, marker: .current(sameRoute), hotSeat: true, counters: totals)
        #expect(current.marker?.consecutiveClears == 19)
        #expect(current.markerDate == nil)
        #expect(current.accessibilityText.contains("8/100"))
        #expect(current.accessibilityText.contains("19/100"))
        #expect(current.accessibilityText.contains("1,234"))
        #expect(current.counterLines.last?.hasSuffix("—") == true)

        let cached = MobileResultProgress(cleared: local, marker: .cached(sameRoute), hotSeat: false, counters: totals)
        #expect(cached.markerDate == sameRoute.publishedAt)
        #expect(cached.accessibilityText.contains("19/100"))
        let incompatible = MobileResultProgress(cleared: local, marker: .current(otherRoute), hotSeat: false, counters: totals)
        #expect(incompatible.marker == nil)
        #expect(!incompatible.accessibilityText.contains("19/100"))
    }

    @Test func resultUsesTotalClearsForBothRowsEvenWhenTheFirstSlotIsUncleared() throws {
        let local = try position(0, total: 18)
        let published = GoldenPathMarker(id: UUID(), position: try position(0, total: 74), publishedAt: .now)
        let panel = MobileResultProgress(cleared: local, marker: .current(published), hotSeat: true,
                                         counters: .init(local: 27, global: 177_040))
        #expect(panel.accessibilityText.contains("18/100"))
        #expect(panel.accessibilityText.contains("74/100"))
        #expect(!panel.accessibilityText.contains("0/100"))
    }

    @Test func aLegacyMarkerDoesNotShowItsPrefixAsTheTotal() throws {
        let json = #"{"manifestRevision":"test-route","rulesRevision":"classic-dos-v1","slotCount":100,"consecutiveClears":19}"#
        let legacy = try JSONDecoder().decode(GoldenPathPosition.self, from: Data(json.utf8))
        let panel = MobileResultProgress(cleared: try position(8),
            marker: .cached(.init(id: UUID(), position: legacy, publishedAt: .distantPast)),
            hotSeat: true, counters: .init(local: 27, global: nil))
        #expect(panel.accessibilityText.contains("Erik & Uva"))
        #expect(panel.accessibilityText.contains("8/100"))
        #expect(!panel.accessibilityText.contains("19/100"))
    }

    @Test func desktopColumnsShortenWidePanelAndTVFitsWithinTheDisplay() throws {
        let local = try position(8)
        let published = GoldenPathMarker(id: UUID(), position: try position(19), publishedAt: .now)
        let panel = MobileResultProgress(cleared: local, marker: .cached(published), hotSeat: true,
                                         counters: .init(local: 123_456, global: 123_456_789))
        #expect(panel.height(width: 960, arrangement: .columns) < panel.height(width: 960))
        #expect(panel.height(width: 320, arrangement: .columns) == panel.height(width: 320))
        var page = GameFrontEnd.Page(title: "Level complete", subtitle: "Played: Player One / Fan Pack",
            details: ["Mind Your Step", "Saved 10/10  Goal 8", "Time 1:23.45"],
            footer: [.init("next", "Next level", primary: true), .init("retry", "Retry"),
                     .init("review", "Review"), .init("share", "Share movie"), .init("menu", "Menu"), .init("back", "Back")],
            preview: true)
        page.result = true
        page.resultProgress = panel
        let width: CGFloat = 1712, height: CGFloat = 960
        for preferred: CGFloat in [2, 3, 4] {
            let scale = MobileResultAchievementsArt.resultScale(preferred, page: page, width: width,
                                                                height: height, fillsPane: false)
            let layout = GameFrontEnd.layout(page, width: width / scale, minimumHeight: height / scale)
            #expect(scale > 1)
            #expect(layout.resultProgress.maxY * scale <= height)
            #expect(layout.targets.allSatisfy { $0.frame.maxY * scale <= height && !$0.frame.intersects(layout.resultProgress) })
        }
    }

    @Test func showsProgressBeforeActionsWithoutOverlappingOnPhoneDuoPadAndTV() throws {
        let local = try position(8)
        let published = GoldenPathMarker(id: UUID(), position: try position(19), publishedAt: .now)
        let panel = MobileResultProgress(cleared: local, marker: .cached(published), hotSeat: true,
                                        counters: .init(local: 123_456, global: 123_456_789))
        var page = GameFrontEnd.Page(title: "Level complete", subtitle: "Played: Player One / Fan Pack",
            details: ["Mind Your Step", "Saved 10/10  Goal 8", "Time 1:23.45"],
            footer: [.init("next", "Next level", primary: true), .init("retry", "Retry"),
                     .init("review", "Review"), .init("share", "Share movie"), .init("menu", "Menu"), .init("back", "Back")],
            preview: true)
        page.result = true
        page.resultProgress = panel
        let regions: [(CGFloat, CGFloat, Bool)] = [(320, 460, false), (740, 320, false), (589, 786, true),
                                                    (834, 460, true), (834, 1120, false), (1712, 960, false)]
        for (width, height, split) in regions {
            for preferred: CGFloat in [1, 1.3, 1.65] {
                let scale = split ? MobileResultAchievementsArt.resultScale(preferred, page: page, width: width, height: height) : preferred
                let layout = GameFrontEnd.layout(page, width: width / scale, minimumHeight: height / scale, fillsResultPane: split)
                #expect(!layout.resultProgress.isEmpty)
                #expect(CGRect(origin: .zero, size: layout.size).contains(layout.resultProgress))
                #expect(!layout.resultProgress.intersects(layout.preview))
                #expect(layout.details.allSatisfy { !$0.intersects(layout.resultProgress) })
                #expect(layout.targets.allSatisfy { !$0.frame.intersects(layout.resultProgress) })
                if split { #expect(layout.targets.allSatisfy { $0.frame.maxY * scale <= height + 0.5 }) }
                for target in layout.targets {
                    #expect(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == target.action.id)
                }
            }
        }
    }
}
