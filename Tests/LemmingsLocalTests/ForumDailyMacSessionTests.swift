#if os(macOS)
import Foundation
import Testing
import NxlvKit
import LemmingsMobileCore
#if FORUM_MAC_PROBE
@testable import LemmingsMacSessionProbe
#else
@testable import LemmingsLocal
#endif

struct ForumDailyMacSessionTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_DOS_PATH"] != nil && ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"] != nil))
    @MainActor func realDesktopChallengeRoundTripAndVerifiedFinish() throws {
        let source = try #require(ProcessInfo.processInfo.environment["FORUM_DOS_PATH"])
        let manifest = try #require(ProcessInfo.processInfo.environment["FORUM_MANIFEST_PATH"])
        let schedule = try MobileForumDaily.schedule(data: Data(contentsOf: URL(fileURLWithPath: manifest)))
        let day = MobileForumDaily.firstUTCDay
        let calendar = try #require(schedule.calendar(onUTC: day))
        let event = try #require(calendar.scheduledEvent(onUTC: day))
        let library = try ClassicMobileLibrary(directory: URL(fileURLWithPath: source))
        let original = try #require(try library.loadLevel(at: 0).session as? ClassicMobileSession)
        let base = original.initialSimulation
        let native = try ClassicSession(forumBase: base, calendar: calendar, day: day, saved: nil,
            width: base.terrain.width, height: base.terrain.height)
        #expect(native.forumEvent == event)
        #expect(native.skills.allSatisfy { $0.count == 1 })
        #expect(native.attemptScore == nil)
        native.nuke()
        #expect(native.nukeCount == 0)
        #expect(!native.canGrantExtraSkill(at: 7))

        for _ in 0..<60 { native.tick() }
        #expect(native.assign(skillIndex: 7, to: 0) == nil)
        #expect(native.skills[7].count == 0)
        for _ in 0..<60 { native.tick() }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let archive = MobileForumDailyArchive(directory: temporary)
        let checkpoint = try #require(native.forumCheckpoint)
        try archive.saveDesktopCheckpoint(checkpoint, for: event)
        #expect(try archive.desktopCheckpoint(for: event) == checkpoint)
        let another = try #require(schedule.event(onUTC: day + 99))
        #expect(try archive.desktopCheckpoint(for: another) == nil)
        #expect(throws: ClassicForumChallengeSessionError.wrongEvent) {
            try archive.saveDesktopCheckpoint(checkpoint, for: another)
        }
        let resumed = try ClassicSession(forumBase: base, calendar: calendar, day: day,
            saved: archive.desktopCheckpoint(for: event), width: base.terrain.width, height: base.terrain.height)
        #expect(resumed.forumCheckpoint == checkpoint)
        for _ in 0..<1000 where !resumed.isComplete { resumed.tick() }
        #expect(resumed.didWin)
        let record = try archive.recordFinish(resumed.verifiedForumFinish(), calendar: calendar)
        #expect(record.score.saved == 10)
        #expect(record.score.totalSkills == 1)
        #expect(record.score.ticks == event.entry.provenTicks)
        #expect(record.finalStateHash == event.entry.finalStateHash)
        #expect(try archive.loadLedger().personalBest(for: event) == record)
        try archive.saveDesktopCheckpoint(nil, for: event)
        #expect(try archive.desktopCheckpoint(for: event) == nil)
        #expect(original.snapshot.tick == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORUM_NEO_ROOT"] != nil &&
                      ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"] != nil))
    @MainActor func realDesktopNeoChallengeRoundTripAndVerifiedFinish() throws {
        let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_NEO_ROOT"]))
        let dir = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_CATALOGUE_DIR"]))
        let entries = try JSONDecoder().decode([NeoLemmixForumEntry].self, from: Data(contentsOf: dir.appendingPathComponent("Neo-catalogue-v1.json")))
        let entry = try #require(entries.first(where: { $0.title == "Just dig!" && $0.rules.metric == .totalSkills }))
        let source = try NeoLemmixForumSource(pack: entry.pack, relativePath: entry.relativePath,
            levelURL: root.appendingPathComponent("levels/Original_Lemmings/Lemmings").appendingPathComponent(entry.relativePath),
            stylesRoot: root.appendingPathComponent("styles"))
        let day = MobileForumDaily.firstUTCDay
        let event = try NeoLemmixForumEvent(edition: "desktop-neo-test", utcDay: day, entry: entry, source: source)
        let native = try NeoLemmixSession(forumSource: source, event: event, saved: nil,
            width: source.pristine.terrain.width, height: source.pristine.terrain.height, gadgetSounds: [:])
        let skill = try #require(NeoLemmixSkill.allCases.filter { source.pristine.configuration.skills[$0] != nil }.firstIndex(of: .digger))
        #expect(native.skills[skill].count == 1)
        #expect(!native.supportsRewind)
        #expect(native.attemptScore == nil)
        native.nuke()
        #expect(native.nukeCount == 0)
        while native.simulation.lemmings.first(where: { $0.isActive && $0.action == .walking }) == nil { native.tick() }
        let actor = try #require(native.simulation.lemmings.first(where: { $0.isActive && $0.action == .walking }))
        #expect(native.assign(skillIndex: skill, to: actor.id) == nil)
        #expect(native.assign(skillIndex: skill, to: actor.id) != nil)
        #expect(native.skills[skill].count == 0)
        for _ in 0..<100 { native.tick() }
        let checkpoint = try #require(native.forumCheckpoint)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let archive = MobileForumDailyArchive(directory: temp)
        try archive.saveDesktopCheckpoint(checkpoint, for: event)
        let resumed = try NeoLemmixSession(forumSource: source, event: event, saved: archive.desktopCheckpoint(for: event),
            width: source.pristine.terrain.width, height: source.pristine.terrain.height, gadgetSounds: [:])
        #expect(resumed.simulation == native.simulation)
        let other = try NeoLemmixForumEvent(edition: event.edition, utcDay: day + 1, entry: entry, source: source)
        #expect(throws: NeoLemmixForumError.wrongEvent) { try archive.saveDesktopCheckpoint(checkpoint, for: other) }
        while !resumed.isComplete && resumed.currentTick < 2000 { resumed.tick() }
        #expect(resumed.didWin)
        let result = try archive.recordFinish(resumed.verifiedForumFinish(), event: event)
        #expect(result.score == entry.proven)
        #expect(result.proofDigest == entry.proofDigest)
        #expect(try archive.loadNeoLemmixLedger().personalBest(for:event) == result)
    }
}
#endif
