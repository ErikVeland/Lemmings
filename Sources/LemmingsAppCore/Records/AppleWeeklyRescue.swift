#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS)
import Foundation
@preconcurrency import GameKit

@MainActor public enum AppleWeeklyRescue {
    public static func board(round: WeeklyRescue.Round, score: Int?, accountID: String) async throws -> WorldwideBoard {
        let player = GKLocalPlayer.local
        guard player.isAuthenticated, player.gamePlayerID == accountID else {
            throw URLError(.userAuthenticationRequired)
        }
        let boards = try await GKLeaderboard.loadLeaderboards(IDs: [WeeklyRescue.boardID])
        guard let board = boards.first, round.matchesOccurrence(start: board.startDate, duration: board.duration),
              round.contains(Date()), !Task.isCancelled,
              player.isAuthenticated, player.gamePlayerID == accountID else {
            throw URLError(.resourceUnavailable)
        }
        if let score {
            try await board.submitScore(score, context: 0, player: player)
        }
        let (personal, entries, count) = try await board.loadEntries(for: .friendsOnly, timeScope: .allTime,
            range: NSRange(location: 1, length: 5))
        func entry(_ value: GKLeaderboard.Entry) -> WorldwideEntry {
            .init(rank: value.rank, name: value.player.displayName, score: value.score)
        }
        return .init(entries: entries.map(entry), personal: personal.map(entry), players: count)
    }

    public static var canInvite: Bool {
        #if compiler(>=6.2) && (os(macOS) || os(iOS))
        if #available(macOS 26, iOS 26, *) { return true }
        #endif
        return false
    }

    public static func invite() async {
        #if compiler(>=6.2) && (os(macOS) || os(iOS))
        if #available(macOS 26, iOS 26, *),
           let definitions = try? await GKChallengeDefinition.all,
           definitions.contains(where: { $0.identifier == WeeklyRescue.challengeID }) {
            await GKAccessPoint.shared.trigger(challengeDefinitionID: WeeklyRescue.challengeID)
        }
        #endif
    }
}

#if compiler(>=6.2) && !os(visionOS)
@available(macOS 26, iOS 26, tvOS 26, *)
@MainActor public final class WeeklyRescueActivityListener: NSObject, GKLocalPlayerListener {
    private let open: @MainActor () -> Bool

    public init(open: @escaping @MainActor () -> Bool) {
        self.open = open
        super.init()
        GKLocalPlayer.local.register(self)
    }

    nonisolated public func player(_ player: GKPlayer, wantsToPlay activity: GKGameActivity) async -> Bool {
        guard activity.activityDefinition.identifier == WeeklyRescue.activityID else { return false }
        return await open()
    }
}
#endif
#endif
