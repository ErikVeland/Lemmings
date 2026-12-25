import Testing
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

struct HomeContinueTests {
    private let resume: [GameFrontEnd.Action] = [.init("resume", "Resume level - EKV"),
                                                 .init("runResume", "Resume Favourites  2/5")]
    private let journey = GameFrontEnd.Action("journey", "Resume journey (4/120)")
    private let families: [GameFrontEnd.Action] = [.init("family.classic", "Classic Lemmings  0/120"),
                                                   .init("l2", "Lemmings 2", gameLogo: .lemmings2)]

    @Test func homeIsContinueThenDestinations() {
        let page = MobileHomeArt.page(continueAction: resume[0], initials: "EKV")
        #expect(page.rows.map(\.id) == ["resume"] + MobileHomeArt.destinationIDs)
        #expect(page.rows.filter(\.primary).map(\.id) == ["resume"])
        #expect(page.footer.map(\.id) == ["settings"])
    }

    @Test func withoutContinuePlayIsPrimary() {
        let page = MobileHomeArt.page(continueAction: nil, initials: "EKV")
        #expect(page.rows.map(\.id) == MobileHomeArt.destinationIDs)
        #expect(page.rows.filter(\.primary).map(\.id) == ["play"])
    }

    @Test func homeOffersImportBesidePlayAndOnlyWhenAvailable() throws {
        let page = MobileHomeArt.page(continueAction: resume[0], initials: "")
        let ids = page.rows.map(\.id)
        #expect(ids.firstIndex(of: "data") == ids.firstIndex(of: "play").map { $0 + 1 })
        #expect(page.rows.first { $0.id == "data" }?.title == L10n.text("Import & Convert"))
        #expect(page.rows.first { $0.id == "data" }?.primary == false)
        for (width, height) in [(320.0, 568.0), (390, 720), (744, 422), (820, 1000)] {
            let layout = GameFrontEnd.layout(page, width: width, minimumHeight: height)
            let target = try #require(layout.targets.first { $0.action.id == "data" })
            #expect(layout.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == "data")
            #expect(target.frame.height >= 44)
            #expect(target.frame.maxY <= layout.size.height)
        }
        let busy = MobileHomeArt.page(continueAction: nil, initials: "", importAvailable: false)
        #expect(busy.rows.first { $0.id == "data" }?.enabled == false)
        let ready = MobileHomeArt.page(continueAction: nil, initials: "", conversionComplete: true)
        #expect(!ready.rows.contains { $0.id == "data" })
        #expect(ready.rows.filter(\.primary).map(\.id) == ["play"])
        let failed = MobileHomeArt.page(continueAction: nil, initials: "", importAvailable: true, conversionComplete: false)
        #expect(failed.rows.first { $0.id == "data" }?.enabled == true)
        let tv = MobileHomeArt.page(continueAction: nil, initials: "", television: true)
        #expect(!tv.rows.contains { $0.id == "data" })
    }

    @Test func originalConversionRequiresRealCampaignAndArtworkFiles() {
        let required = Set(MobileResourceAccess.conversionRequiredResources)
        #expect(!MobileResourceAccess.completeOriginalConversion { _ in false })
        let starterOnly = Set(["Ports/ultimate_lemmix_starter/MAIN.DAT", "FanRuntime/lemmings_dos_1991-07-30/MAIN.DAT"])
        #expect(!MobileResourceAccess.completeOriginalConversion(contains: starterOnly.contains))
        for missing in required {
            let partial = required.subtracting([missing])
            #expect(!MobileResourceAccess.completeOriginalConversion(contains: partial.contains))
        }
        #expect(MobileResourceAccess.completeOriginalConversion(contains: required.contains))
    }

    @Test func gamesAndCommunityCountersStayOffHome() {
        let page = MobileHomeArt.page(resume: resume, journey: journey, families: families, initials: "EKV")
        let ids = Set((page.rows + page.footer).map(\.id))
        #expect(ids.isDisjoint(with: families.map(\.id)))
        #expect(ids.isDisjoint(with: ["players", "records", "collections", "donate", "whatsNew", "deskClock"]))
    }

    @Test func hotSeatNamesTheNextPlayer() {
        let page = MobileHomeArt.page(continueAction: nil, hotSeatTurn: "UVA", initials: "EKV v UVA")
        #expect(page.rows.first { $0.id == "hotSeat" }?.title == "Hot Seat: UVA")
    }

    @Test func goldenPathStartsFromTheSharedHomeAndMap() {
        #expect(LearningJourney.title == "Golden Path")
        let action = MobileHomeArt.journeyAction(run: nil)
        #expect(action.id == "journey")
        #expect(action.title == L10n.text("Start \(LearningJourney.title)"))
        let map = MobileHomeArt.journeyPage(title: LearningJourney.title, completed: 0,
            solved: 0, total: 3, revisit: 0, resume: nil, canContinue: true)
        #expect(map.footer.filter(\.primary).map(\.id) == ["learningStart"])
        #expect(map.footer.first { $0.id == "learningStart" }?.title == action.title)

        let home = MobileHomeArt.page(continueAction: action, initials: "EKV")
        for width in [320.0, 390.0, 744.0, 960.0, 1920.0] {
            let layout = GameFrontEnd.layout(home, width: width, minimumHeight: 650)
            let target = layout.targets.first { $0.action.id == "journey" }
            #expect(target?.action.primary == true)
            if let target {
                #expect(layout.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == "journey")
            }
        }
    }

    @Test func goldenPathResumesAnExistingRunWithItsOriginalPosition() throws {
        let entries = try (1...3).map { number in
            try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "classic", levelID: "level-\(number)"),
                catalogueRevision: "catalogue", sourceRevision: "source",
                packNameSnapshot: "Classic", levelNameSnapshot: "Level \(number)", levelNumberSnapshot: number)
        }
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: LearningJourney.version, summary: "Oh My! All Lemmings!"),
            entries: entries, currentIndex: 1)
        let action = MobileHomeArt.journeyAction(run: run)
        #expect(action.id == "journey")
        #expect(action.title == L10n.text("Resume \(LearningJourney.title) (\(2)/\(3))"))
        #expect(run.currentEntry == entries[1])
        #expect(run.pool.summary == "Oh My! All Lemmings!")
    }

    @Test func playKeepsEveryRouteAndGame() {
        let page = MobileHomeArt.playPage(journey: journey, resume: resume, families: families)
        #expect(page.rows.map(\.id) == ["journey", "resume", "runResume", "family.classic", "l2"])
        #expect(page.rows.filter(\.primary).map(\.id) == ["journey"])
        #expect(page.footer.map(\.id) == ["playBack", "collections"])
        #expect(page.backAction?.id == "playBack")
    }

    @Test func adapterPicksTheRequestedContinue() {
        let page = MobileHomeArt.page(resume: resume, journey: journey, continueID: "runResume", initials: "EKV")
        #expect(page.rows.first?.id == "runResume")
        let disabled = GameFrontEnd.Action("journey", "Start journey", enabled: false)
        let fallback = MobileHomeArt.page(resume: [], journey: disabled, continueID: "journey", initials: "EKV")
        #expect(fallback.rows.map(\.id) == MobileHomeArt.destinationIDs)
    }
}
