import Foundation
import LemmingsAppCore
import Testing
@testable import LemmingsMobileCore

struct MobileSeatCapacityTests {
    private func seats(_ count: Int) throws -> [MobileHotSeat] {
        try (0..<count).map { index in
            var seat = try #require(MobileHotSeat(host: "host", players: ["guest"], policy: .atFirstFail,
                                                   id: UUID().uuidString))
            seat.pass(to: "guest")
            seat.savedAt = Date(timeIntervalSinceReferenceDate: Double(index))
            return seat
        }
    }

    @Test func activeAndArchivedSessionsShareTheCloudLimit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = MobileStorage(directory: root)
        let prior = try seats(199)
        var library = MobileHotSeatStore()
        let roster = MobileHotSeatRoster(host: "host", players: ["guest"])
        library.importLegacySessions(prior, activeScope: nil)
        #expect(library.newSessionError == nil)
        let started = library.start(roster: roster)
        let current = try #require(started)
        #expect(library.saved.count == 199)
        #expect(library.newSessionError == CloudLibraryArchive.seatLimitMessage)
        let full = library
        let rejected = library.start(roster: roster)
        let rejectedDraft = library.start(roster: .init(host: "host", players: ["guest"],
                                                        newSessionPolicy: full.policy.other))
        let restarted = library.restart()
        let incoming = library.importCloudSessions(try seats(1))
        #expect(rejected == nil && rejectedDraft == nil && restarted == nil && !incoming)
        #expect(library == full)
        library.endSession()
        #expect(library.saved.count == 200)
        let resumed = library.resume(id: prior[0].id)
        #expect(resumed?.turn == "guest")
        try library.save(to: storage)
        let reopened = MobileHotSeatStore.load(from: storage)
        #expect(reopened == library)
        #expect(reopened.saved.contains(current))
        #expect(reopened.current?.policy == .atFirstFail)
    }

    @Test func oversizedLegacyLibraryNeverTrimsExistingSessions() throws {
        let prior = try seats(201)
        var library = MobileHotSeatStore()
        library.importLegacySessions(prior, activeScope: prior[0].scope)
        #expect(library.current == prior[0] && library.saved.count == 200)
        library.endSession()
        #expect(Set(library.saved.map(\.id)) == Set(prior.map(\.id)))
        let resumed = library.resume(id: prior[1].id)
        #expect(resumed == prior[1] && library.saved.count == 200)
        let rejected = library.restart()
        #expect(rejected == nil && library.current == resumed)
    }
}
