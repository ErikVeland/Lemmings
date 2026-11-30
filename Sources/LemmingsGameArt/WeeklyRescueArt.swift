import Foundation
import LemmingsAppCore
import NxlvKit

@MainActor public enum WeeklyRescueArt {
    public static func page(round: WeeklyRescue.Round, service: GameCenterService, history: TrolleyHistory,
                            profileID: String) -> GameFrontEnd.Page {
        let friends = service.weeklyFriends(for: round)
        let best = round.bestScore(history: history, profileID: profileID)
        var details = [
            L10n.text("Save \(round.puzzle.rescueTarget)"),
            L10n.text("Fewest skills"),
            L10n.text("Ends \(round.end.formatted(date: .abbreviated, time: .shortened))"),
        ]
        if let best { details.append(L10n.text("Your best: \(best)")) }
        if let friends, let personal = friends.personal { details.append(L10n.text("Friends rank: #\(personal.rank)")) }
        if let friends {
            details += friends.entries.map { "\($0.rank). \($0.name)  \($0.score)" }
        }
        var rows: [GameFrontEnd.Action] = [.init("weeklyPlay", L10n.text("Play"), primary: true)]
        var footer: [GameFrontEnd.Action] = [.init("weeklyBack", L10n.text("Back"), backNavigation: true)]
        if service.account == nil {
            rows.append(.init("weeklyConnect", L10n.text("Connect Game Center"), enabled: !service.busy))
        } else if friends != nil {
            #if os(macOS) || os(iOS)
            if AppleWeeklyRescue.canInvite { footer.append(.init("weeklyInvite", L10n.text("Challenge a Friend"))) }
            #endif
        }
        return .init(title: L10n.text("Weekly Rescue"), subtitle: round.puzzle.title,
                     rows: rows, details: details, footer: footer)
    }
}
