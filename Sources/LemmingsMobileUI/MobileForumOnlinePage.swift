#if os(iOS) || os(tvOS) || os(visionOS)
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

extension MobileLibraryViewController {
    private var forumOnlineBack: GameFrontEnd.Action { .init("forum.online.back",L10n.text("Back"),backNavigation:true) }
    private func rankingDay() -> Int? {
        switch route {
        case .forumDailyDay(let day), .forumOnlineIdentity(let day), .forumOnlineCountry(let day,_,_), .forumOnlineBoard(let day,_): return day
        default: return ClassicForumChallengeCalendar.utcDay(Date())
        }
    }
    func beginForumOnlineIdentity(day:Int) {
        forumOnlineInitialsDraft = ""; forumOnlineCountryDraft = nil
        navigate(.forumOnlineIdentity(day))
    }
    func refreshForumOnlineBoard() {
        forumOnlineBoardTask?.cancel();forumOnlineBoardTask=nil
        forumOnlineBoardState = .unavailable
        guard case .forumOnlineBoard(let day,let country)=route,
              let endpoint=ForumOnlineEndpoint.configured(),
              let event=(try? MobileForumDaily.activeSchedule())?.event(onUTC:day) else{return}
        let expected=route
        let query:ForumOnlineBoardQuery=country.map{.country(challengeID:event.leaderboardID,code:$0)} ?? .worldwide(challengeID:event.leaderboardID)
        forumOnlineBoardState = .loading
        forumOnlineBoardTask=Task { [weak self] in
            let state=(try? await ForumOnlineHTTP(endpoint:endpoint).board(query)) ?? .failed
            guard let self,!Task.isCancelled,self.route==expected else{return}
            self.forumOnlineBoardState=state
            self.rebuild()
        }
    }
    func forumOnlinePage() -> GameFrontEnd.Page {
        let outbox = try? forumArchive.onlineOutbox()
        switch route {
        case .forumOnlineConsent:
            return .init(title:L10n.text("Optional Daily Rankings"),
                rows:[.init("forum.online.yes",L10n.text("Enable Automatic Ranking"),primary:true),
                      .init("forum.online.no",L10n.text("Play Privately"))],
                details:ForumOnlinePresentation.consentText + [ForumOnlinePresentation.status(outbox)],
                footer:[.init("forum.online.back",L10n.text("Not now"),backNavigation:true)])
        case .forumOnlineIdentity:
            let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
            var rows:[GameFrontEnd.Action] = [
                .init("forum.online.save",L10n.text("Save Initials"),enabled:ForumOnlinePresentation.identity(forumOnlineInitialsDraft,country:forumOnlineCountryDraft) != nil,primary:true),
                .init("forum.online.country",ForumOnlinePresentation.countryLabel(forumOnlineCountryDraft)),
                .init("forum.online.erase",L10n.text("Delete Letter"),enabled:!forumOnlineInitialsDraft.isEmpty)
            ]
            rows += letters.map { .init("forum.online.letter."+$0,$0,enabled:forumOnlineInitialsDraft.utf8.count < 3) }
            return .init(title:L10n.text("Public Initials"),subtitle:forumOnlineInitialsDraft.isEmpty ? "—" : forumOnlineInitialsDraft,
                rows:rows,details:[L10n.text("Choose 1–3 uppercase letters. Country is optional. Your verified result waits locally.")],
                footer:[.init("forum.online.back",L10n.text("Later"),backNavigation:true)])
        case .forumOnlineCountry(_,let board,let group):
            var rows:[GameFrontEnd.Action] = [.init("forum.online.select.none",board ? L10n.text("Worldwide") : L10n.text("No country"),primary:true)]
            if let group {
                rows += ForumOnlinePresentation.countries(group:group).map { .init("forum.online.select."+$0,ForumOnlinePresentation.countryLabel($0)) }
            } else {
                rows += ForumOnlinePresentation.countryGroups.map { .init("forum.online.group."+$0,$0) }
            }
            return .init(title:L10n.text("Choose Country"),rows:rows,footer:[forumOnlineBack])
        case .forumOnlineBoard(let day,let country):
            guard let schedule=try? MobileForumDaily.activeSchedule(),let event=schedule.event(onUTC:day) else {
                return .init(title:L10n.text("Daily Rankings"),details:[L10n.text("Challenge unavailable.")],footer:[forumOnlineBack])
            }
            let local=(try? forumArchive.best(event)) ?? L10n.text("No verified finish yet")
            return .init(title:country.map { ForumOnlinePresentation.countryLabel($0) } ?? L10n.text("Worldwide Rankings"),
                subtitle:MobileForumDaily.dateLabel(day)+" · "+MobileForumDaily.mixedTitle(event),
                rows:[.init("forum.online.global", L10n.text("Worldwide"),primary:country == nil),
                      .init("forum.online.filter", L10n.text("Choose Country"),primary:country != nil),
                      .init("forum.online.refresh",L10n.text("Refresh"),enabled:ForumOnlineEndpoint.configured() != nil)],
                details:[L10n.text("Personal best")+": "+local] + forumOnlineBoardState.details(country:country),
                footer:[forumOnlineBack])
        default: return .init(title:L10n.text("Daily Rankings"),footer:[forumOnlineBack])
        }
    }
    func handleForumOnline(_ id:String) -> Bool {
        guard id.hasPrefix("forum.online.") else { return false }
        guard ForumOnlinePresentation.candidateEnabled(),hotSeat == nil, game == nil else { return true }
        let day=rankingDay()
        do {
            switch id {
            case "forum.online.offer":
                forumOnlineConsentReturn=route; navigate(.forumOnlineConsent)
            case "forum.online.yes","forum.online.no":
                try forumArchive.setOnlineConsent(id == "forum.online.yes")
                let next=forumOnlineContinue; forumOnlineContinue=nil
                if let next { next() } else { navigate(forumOnlineConsentReturn) }
            case "forum.online.board","forum.online.global":
                if let day { navigate(.forumOnlineBoard(day,nil)) }
            case "forum.online.refresh":
                refreshForumOnlineBoard();rebuild()
            case "forum.online.filter":
                if let day { navigate(.forumOnlineCountry(day,true,nil)) }
            case "forum.online.identity":
                if let day { beginForumOnlineIdentity(day:day) }
            case "forum.online.country":
                if let day { navigate(.forumOnlineCountry(day,false,nil)) }
            case "forum.online.erase":
                if !forumOnlineInitialsDraft.isEmpty { forumOnlineInitialsDraft.removeLast() }; rebuild()
            case "forum.online.save":
                guard let day, let identity=ForumOnlinePresentation.identity(forumOnlineInitialsDraft,country:forumOnlineCountryDraft) else { return true }
                try forumArchive.setOnlineIdentity(identity); navigate(.forumDailyDay(day))
            case "forum.online.back":
                switch route {
                case .forumOnlineConsent:
                    let next=forumOnlineContinue;forumOnlineContinue=nil
                    if let next { next() } else { navigate(forumOnlineConsentReturn) }
                case .forumOnlineCountry(let day,let board,let group):
                    if group != nil { navigate(.forumOnlineCountry(day,board,nil)) }
                    else if board { navigate(.forumOnlineBoard(day,nil)) }
                    else { navigate(.forumOnlineIdentity(day)) }
                case .forumOnlineIdentity(let day),.forumOnlineBoard(let day,_): navigate(.forumDailyDay(day))
                default: navigate(.home)
                }
            default:
                if id.hasPrefix("forum.online.letter."),case .forumOnlineIdentity = route {
                    forumOnlineInitialsDraft=ForumOnlinePresentation.adding(String(id.dropFirst("forum.online.letter.".count)),to:forumOnlineInitialsDraft); rebuild()
                } else if id.hasPrefix("forum.online.group."),case .forumOnlineCountry(let day,let board,_) = route {
                    let group=String(id.dropFirst("forum.online.group.".count))
                    if ForumOnlinePresentation.countryGroups.contains(group) { navigate(.forumOnlineCountry(day,board,group)) }
                } else if id.hasPrefix("forum.online.select."),case .forumOnlineCountry(let day,let board,_) = route {
                    let value=String(id.dropFirst("forum.online.select.".count))
                    guard value == "none" || ForumOnlineIdentity.countryCodes.contains(value) else { return true }
                    let country=value == "none" ? nil:value
                    if board { navigate(.forumOnlineBoard(day,country)) }
                    else { forumOnlineCountryDraft=country;navigate(.forumOnlineIdentity(day)) }
                }
            }
        } catch { notice=L10n.text("Daily rankings preference could not be saved."); rebuild() }
        return true
    }
}
#endif
