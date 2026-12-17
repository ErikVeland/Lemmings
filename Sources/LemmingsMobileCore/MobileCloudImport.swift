import Foundation
import LemmingsAppCore
import NxlvKit

/// The cloud coordinator keeps its import journal until both mobile files commit.
public struct MobileCloudImport {
    public let profiles: MobileProfiles
    public let hotSeats: MobileHotSeatStore
    public let removed: Set<String>

    public static func saveResolvedJourney(_ snapshot: JourneySessionSnapshot, to storage: MobileStorage) throws {
        var local = try storage.loadChecked(MobileLearningState.self, name: "learning") ?? .init()
        // The archive already selected this turn and queue together. Comparing
        // device clocks here could put the new owner on the previous lesson.
        let incoming = try snapshot.removingExcludedJourneyLessons(LearningJourneyLibrary.excludedIdentities)
        let previous = local
        if local.run == nil || local.run?.source == .playlist(LearningJourney.playlistID) {
            local.run = incoming.run
        }
        local.journeySession = incoming
        if local != previous { try storage.save(local, name: "learning") }
    }

    public static func save(players: [MobileProfile], active: String, sessions: [ArcadeStore.SavedHotSeat],
                            profiles: MobileProfiles, hotSeats: MobileHotSeatStore, storage: MobileStorage) throws -> Self {
        let previousPlayers = try storage.loadChecked(MobileProfiles.self, name: "players")
        let previousSeats = try storage.loadChecked(MobileHotSeatStore.self, name: "hotseat")
        var nextProfiles = profiles
        nextProfiles.importCloudProfiles(players, active: active)
        guard nextProfiles.players == players, nextProfiles.activeID == active else {
            throw SequelDataError.invalid(L10n.text("Players were not saved."))
        }
        let ids = Set(players.map(\.id))
        let removed = Set(profiles.players.map(\.id)).subtracting(ids)
        var nextSeats = hotSeats
        for id in removed { nextSeats.removePlayer(id) }
        let incoming = try sessions.map { saved -> MobileHotSeat in
            guard var seat = MobileHotSeat(host: saved.host, players: saved.players,
                policy: saved.policy == .atFirstFail ? .atFirstFail : .everyLevel,
                id: saved.id, savedAt: saved.savedAt ?? .distantPast),
                seat.players.allSatisfy(ids.contains), seat.players.contains(saved.turn ?? saved.host) else {
                throw SequelDataError.invalid(L10n.text("The shared campaign players are missing."))
            }
            seat.pass(to: saved.turn ?? saved.host)
            seat.savedAt = saved.savedAt ?? .distantPast
            return seat
        }
        guard nextSeats.importCloudSessions(incoming) else {
            throw SequelDataError.invalid(CloudLibraryArchive.seatLimitMessage)
        }
        if previousSeats != nextSeats { try nextSeats.save(to: storage) }
        if previousPlayers != nextProfiles { try storage.save(nextProfiles, name: "players") }
        return Self(profiles: nextProfiles, hotSeats: nextSeats, removed: removed)
    }
}
