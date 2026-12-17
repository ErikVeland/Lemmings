import CoreGraphics
import Foundation
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import Testing

struct HotSeatCapacityArtTests {
    @Test func freshSetupShowsOnlyNewSessionActionsWithTheDraftRule() throws {
        var profiles = MobileProfiles()
        let guest = profiles.add(name: "UVA")
        let roster = MobileHotSeatRoster(host: profiles.activeID, players: [try #require(guest)],
                                         newSessionPolicy: .atFirstFail)
        let page = MobileCareerArt.hotSeat(profiles, subtitle: "", roster: roster, policy: .everyLevel,
                                           active: true, hasSaved: true)
        #expect(page.title == L10n.text("New Hot Seat"))
        #expect(page.rows.first { $0.id == "seatRule" }?.title.contains(MobileHotSeat.TurnPolicy.atFirstFail.title) == true)
        #expect(!page.rows.contains { ["seatRestart", "seatSaved", "seatSolo"].contains($0.id) })
        #expect(page.footer.filter(\.primary).map(\.id) == ["seatStart"])
        for size in [CGSize(width: 320, height: 568), .init(width: 465, height: 700),
                     .init(width: 834, height: 1194), .init(width: 1920, height: 1080)] {
            let layout = GameFrontEnd.layout(page, width: size.width, minimumHeight: size.height)
            for id in ["seatBack", "seatStart", "seatRule", "seat." + roster.players[1]] {
                let target = try #require(layout.targets.first { $0.action.id == id })
                #expect(target.frame.width >= 44 && target.frame.height >= 44)
                #expect(layout.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == id)
            }
        }
    }

    @Test(arguments: [false, true])
    func tvRetryIsRequiredUntilTheHouseholdIsIntact(canContinue: Bool) throws {
        let page = GameRecoveryArt.migrationFailure("Saved data could not be opened.", canContinue: canContinue)
        let layout = GameFrontEnd.layout(page, width: 1920, minimumHeight: 1080)
        #expect(page.footer.map(\.id) == (canContinue ? ["retry", "continue"] : ["retry"]))
        #expect(page.footer.filter(\.primary).map(\.id) == [canContinue ? "continue" : "retry"])
        #expect(layout.targets.contains { $0.action.id == "continue" } == canContinue)
        let retry = try #require(layout.targets.first { $0.action.id == "retry" })
        #expect(layout.action(at: .init(x: retry.frame.midX, y: retry.frame.midY)) == "retry")
    }

    @Test func fullSavedPageOffersExportWithoutHidingResume() throws {
        var players = MobileProfiles()
        let guest = players.add(name: "UVA")
        let second = try #require(guest)
        let seats = try (0..<MobileHotSeatStore.historyLimit).map { index in
            try #require(MobileHotSeat(host: players.activeID, players: [second], id: "seat-\(index)"))
        }
        for full in [false, true] {
            let sessions = full ? seats : Array(seats.dropLast())
            let page = MobileCareerArt.savedHotSeats(players, sessions: sessions, subtitle: "",
                backID: "players", activeID: sessions[0].id, atCapacity: full)
            let footer = full ? "seatExport" : "seatFresh"
            #expect(page.footer.map(\.id) == ["players", footer])
            let action = try #require(page.footer.last)
            #expect(action.title.hasSuffix(" · " + players.active.name) == full)
            #expect(page.rows.filter(\.primary).map(\.id) == ["seatResume.seat-0"])
            for size in [CGSize(width: 320, height: 568), .init(width: 465, height: 700),
                         .init(width: 589, height: 794), .init(width: 834, height: 1194), .init(width: 1920, height: 1080)] {
                let layout = GameFrontEnd.layout(page, width: size.width, minimumHeight: size.height)
                let target = try #require(layout.targets.first { $0.action.id == footer })
                #expect(target.frame.width >= 44 && target.frame.height >= 44)
                #expect(CGRect(origin: .zero, size: layout.size).contains(target.frame))
                #expect(layout.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == footer)
            }
        }
    }
}
