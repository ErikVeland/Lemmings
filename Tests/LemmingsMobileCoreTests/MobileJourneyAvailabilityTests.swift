import Foundation
import LemmingsAppCore
import LemmingsMobileCore
import NxlvKit
import Testing

struct MobileJourneyAvailabilityTests {
    private func entry(engine: LevelSourceEngine = .classic, number: Int = 1) throws -> LevelPlaylistEntry {
        try LevelPlaylistEntry(
            identity: .init(engine: engine, packID: "lemmings-LEVEL-120",
                            levelID: "\(number - 1):Fun:\(number):9:\(number)"),
            catalogueRevision: "availability-test", sourceRevision: "fixture-revision",
            packNameSnapshot: "Classic Lemmings",
            levelNameSnapshot: number == 1 ? "Just dig!" : "Second lesson",
            levelNumberSnapshot: number)
    }

    @MainActor @Test(arguments: [77, 78, 79])
    func withdrawnJourneyLessonDoesNotChangeOtherSavedProgress(position: Int) throws {
        let temporary = try AppStorage.temporary(named: "withdraw-journey-level-79")
        defer { temporary.removeTemporaryFiles() }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let storage = AppStorage(applicationSupport: temporary.applicationSupport,
            resources: root.appendingPathComponent("Resources"), defaults: temporary.defaults)
        let source = try JSONDecoder().decode(LearningJourney.self, from: Data(contentsOf:
            storage.resources.appendingPathComponent("Progression/learning.json")))
        let currentEntries = source.lessons.map(\.entry)
        let withdrawn = try LevelPlaylistEntry(
            identity: .init(engine: .classic, packID: "fan:lldb-317", levelID: "joem1.dat#6"),
            catalogueRevision: "1.2-runtime-v2", sourceRevision: "v1",
            packNameSnapshot: "joem1", levelNameSnapshot: "Mind your step", levelNumberSnapshot: 7)
        let excluded = LearningJourneyLibrary.excludedIdentities(storage: storage)
        var entries = currentEntries
        entries.insert(withdrawn, at: 78)
        let previous = entries[77], next = entries[79]
        #expect(excluded.contains(withdrawn.identity))
        let playable = try #require(LearningJourneyLibrary.journey(storage: storage))
        #expect(playable.lessons.map(\.entry) == currentEntries)
        #expect(playable.lessons.contains { $0.entry.levelNameSnapshot == "The Land of the Bizarre" })

        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: source.version, summary: LearningJourney.title), entries: entries, currentIndex: position)
        let snapshot = JourneySessionSnapshot(run: run, l2Progress: ["carry": Data([3])])
        let expected = position == 77 ? previous : next
        let seat = "saved-seat"
        let profile = "test-profile"
        let oldStore = try LevelPlaylistStore(file: LevelPlaylistStore.fileURL(profileID: profile, storage: storage))
        #expect(try oldStore.importJourneySession(snapshot, hotSeatID: seat))
        var progress = LearningJourneyProgress()
        progress.record(entries[0].identity, won: true)
        try oldStore.mergeLearningProgress(progress, hotSeatID: seat)

        let reopened = try LevelPlaylistStore(profileID: profile, storage: storage)
        let migrated = try #require(reopened.resumableLearningJourney(hotSeatID: seat))
        #expect(migrated.run.id == run.id)
        #expect(migrated.run.currentEntry == expected)
        #expect(migrated.run.entries == playable.lessons.map(\.entry))
        #expect(migrated.hotSeatID == seat && migrated.l2Progress == snapshot.l2Progress)
        #expect(reopened.learningProgress(hotSeatID: seat) == progress)
        let incoming = JourneySessionSnapshot(run: run, l2Progress: snapshot.l2Progress, updatedAt: .distantFuture)
        #expect(try reopened.importJourneySession(incoming, hotSeatID: seat))
        #expect(reopened.resumableLearningJourney(hotSeatID: seat)?.run == migrated.run)

        var mobile = MobileLearningState()
        mobile.run = run
        mobile.progress = progress
        mobile.refreshJourneySession()
        try mobile.removeExcludedJourneyLessons(excluded)
        #expect(mobile.run == migrated.run)
        #expect(mobile.progress == progress)
        mobile.importJourneySession(incoming, excluding: excluded)
        #expect(mobile.run == migrated.run)
        #expect(mobile.journeySession?.updatedAt == incoming.updatedAt)
        #expect(mobile.journeySession?.l2Progress == snapshot.l2Progress)

        let personal = try LevelSequenceRun(source: .playlist(UUID()), pool: run.pool,
            entries: [previous, withdrawn, next], currentIndex: 1)
        #expect(try personal.removingExcludedJourneyLessons(excluded) == personal)
    }

    @MainActor @Test func savedJourneyRetiresItsFormerFinale() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let temporary = try AppStorage.temporary(named: "withdraw-journey-finale")
        defer { temporary.removeTemporaryFiles() }
        let storage = AppStorage(applicationSupport: temporary.applicationSupport,
            resources: root.appendingPathComponent("Resources"), defaults: temporary.defaults)
        let journey = try #require(LearningJourneyLibrary.journey(storage: storage))
        let previous = try #require(journey.lessons.last?.entry)
        let withdrawn = try LevelPlaylistEntry(
            identity: .init(engine: .classic, packID: "ohNoMoreLemmings-DLVEL-100",
                            levelID: "32:Crazy:13:0:4"),
            catalogueRevision: previous.catalogueRevision, sourceRevision: previous.sourceRevision,
            packNameSnapshot: previous.packNameSnapshot,
            levelNameSnapshot: "It`s a trade off", levelNumberSnapshot: 33)
        let oldRun = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: "learning-32", summary: LearningJourney.title),
            entries: [previous, withdrawn], currentIndex: 1)
        let excluded = LearningJourneyLibrary.excludedIdentities(storage: storage)
        let saved = JourneySessionSnapshot(run: oldRun, l2Progress: ["carry": Data([3])])
        let migrated = try saved.removingExcludedJourneyLessons(excluded)
        #expect(previous.levelNameSnapshot == "This Corrosion")
        #expect(migrated.run?.id == oldRun.id)
        #expect(migrated.run?.entries == [previous])
        #expect(migrated.run?.currentEntry == previous)
        #expect(migrated.l2Progress == saved.l2Progress)
    }

    @Test func metadataWithoutGameDataCannotPrepareABlankLevel() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let lesson = try entry()
        let catalogue = MobileCatalogue(portsRoot: root)
        #expect(MobileJourneyLibrary.sourcePack(for: lesson.identity, in: catalogue) == nil)
        let library = MobileJourneyLibrary(entries: [lesson], name: LearningJourney.title, catalogue: catalogue)
        #expect(library.levels.first?.title == "Just dig!")
        let loader = MobileMenuPreviewLoader {
            MobileJourneyLibrary(entries: [lesson], name: LearningJourney.title,
                                 catalogue: MobileCatalogue(portsRoot: root))
        }
        await #expect(throws: MobileSessionError.changedLevel) { try await loader.load(0) }
        await #expect(throws: MobileSessionError.changedLevel) { try await loader.prepare(0) }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test(arguments: [false, true])
    func incompleteReleaseCannotProduceOrCacheAPreview(withLevelFile: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let release = root.appendingPathComponent("lemmings_dos_1991-07-30")
        try FileManager.default.createDirectory(at: release, withIntermediateDirectories: true)
        if withLevelFile {
            try Data([0, 0, 0, 0]).write(to: release.appendingPathComponent("LEVEL000.DAT"))
        }
        let lesson = try entry()
        let loader = MobileMenuPreviewLoader {
            MobileJourneyLibrary(entries: [lesson], name: LearningJourney.title,
                                 catalogue: MobileCatalogue(portsRoot: root))
        }
        await #expect(throws: (any Error).self) { try await loader.load(0) }
        await #expect(throws: (any Error).self) { try await loader.prepare(0) }
    }

    @Test(arguments: [false, true])
    func failedCurrentEntryPreservesSavedJourneyAndHotSeat(withReleaseFolder: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let ports = root.appendingPathComponent("Ports")
        if withReleaseFolder {
            try FileManager.default.createDirectory(
                at: ports.appendingPathComponent("lemmings_dos_1991-07-30"), withIntermediateDirectories: true)
        }
        var state = MobileLearningState()
        try state.start([entry(), entry(number: 2)], name: LearningJourney.title, poolID: "learning-availability")
        state.record(won: true)
        try state.select(1)
        state.record(won: false)
        state.refreshJourneySession()
        var seats = MobileHotSeatStore()
        let started = seats.start(roster: .init(host: "host", players: ["guest"]))
        var seat = try #require(started)
        seat.pass(to: "guest")
        seats.update(seat)
        let originalSeats = seats
        let files = MobileStorage(directory: root.appendingPathComponent(seat.scope))
        try files.save(state, name: "learning")
        let savedFile = files.directory.appendingPathComponent("learning.json")
        let savedBytes = try Data(contentsOf: savedFile)
        let resume = try #require(MobileLearningResume.find(owner: "host", seats: seats,
            storage: { scope in MobileStorage(directory: root.appendingPathComponent(scope)) }))
        let run = try #require(resume.state.run)
        let loader = MobileMenuPreviewLoader {
            MobileJourneyLibrary(entries: run.entries, name: run.pool.summary,
                                 catalogue: MobileCatalogue(portsRoot: ports))
        }
        await #expect(throws: (any Error).self) { try await loader.load(run.currentIndex) }
        #expect(try Data(contentsOf: savedFile) == savedBytes)
        #expect(files.load(MobileLearningState.self, name: "learning") == state)
        #expect(resume.state == state)
        #expect(resume.seat == seat && resume.seat?.turn == "guest")
        #expect(seats == originalSeats)
    }

    @Test(arguments: [LevelSourceEngine.lemmings2, .lemmings3, .neolemmix])
    func unsupportedJourneyEnginesKeepTheirSpecificFailure(engine: LevelSourceEngine) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("lemmings_dos_1991-07-30"), withIntermediateDirectories: true)
        let lesson = try entry(engine: engine)
        let catalogue = MobileCatalogue(portsRoot: root)
        #expect(MobileJourneyLibrary.sourcePack(for: lesson.identity, in: catalogue) == nil)
        let loader = MobileMenuPreviewLoader {
            MobileJourneyLibrary(entries: [lesson], name: LearningJourney.title,
                                 catalogue: MobileCatalogue(portsRoot: root))
        }
        await #expect(throws: MobileSessionError.journeyEngineUnavailable) { try await loader.load(0) }
    }
}
