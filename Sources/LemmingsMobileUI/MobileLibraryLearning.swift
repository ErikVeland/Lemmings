#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

extension MobileLibraryViewController {
    var learningStorage: MobileStorage { .standard(profile: hotSeat?.scope ?? profiles.activeID) }
    var learning: MobileLearningState {
        get {
            var saved: MobileLearningState
            do { saved = try learningStorage.loadChecked(MobileLearningState.self, name: "learning") ?? .init() }
            catch {
                notice = error.localizedDescription
                return .init()
            }
            let original = saved
            if let snapshot = GameProgressPreferences.journeySession(profileID: profiles.activeID, sessionID: hotSeat?.id) {
                saved.importJourneySession(snapshot)
            }
            saved.progress = GameProgressValue.mergeLearning(saved.progress,
                GameProgressPreferences.learning(profileID: profiles.activeID, sessionID: hotSeat?.id))
            if saved.journeySession == nil, saved.run?.source == .playlist(LearningJourney.playlistID) {
                saved.refreshJourneySession()
            }
            if let run = saved.run, let journey = bundledJourney {
                do {
                    let completed = saved.progress.completed
                    let campaign = LevelPlaylistStore.classicCampaignWins { [self] in solvedLevels(for: "release/" + $0) }
                    let migration = try journey.migration(of: run) { completed.contains($0) || campaign($0) }
                    let migrated = migration.run
                    if migrated != run {
                        var updated = saved; updated.run = migrated
                        // Skipped earlier lessons stay available in "Come back to these".
                        for identity in migration.deferred { updated.progress.record(identity, won: false) }
                        updated.refreshJourneySession()
                        saved = updated
                    }
                } catch { notice = error.localizedDescription }
            }
            if saved != original {
                do { try learningStorage.save(saved, name: "learning") }
                catch { notice = error.localizedDescription }
            }
            do {
                try GameProgressPreferences.saveLearning(saved.progress, profileID: profiles.activeID, sessionID: hotSeat?.id,
                    entries: saved.run?.entries ?? [])
            } catch { notice = error.localizedDescription }
            return saved
        }
        set {
            do { try saveLearningState(newValue) }
            catch { notice = error.localizedDescription }
        }
    }
    func saveLearningState(_ value: MobileLearningState) throws {
        var saved = value; saved.refreshJourneySession()
        try learningStorage.save(saved, name: "learning")
        try GameProgressPreferences.saveLearning(saved.progress, profileID: profiles.activeID, sessionID: hotSeat?.id,
            entries: saved.run?.entries ?? [])
        if let snapshot = saved.journeySession {
            try GameProgressPreferences.saveJourneySession(snapshot, profileID: profiles.activeID, sessionID: hotSeat?.id)
        }
        arcadeStore.notifyProgressChanged()
    }
    var bundledJourney: LearningJourney? { LearningJourneyLibrary.journey }
    var shownJourneyProgress: LearningJourneyProgress { learning.progress }
    var sharedCampaignProgress: GameProgressPreferences {
        GameProgressPreferences.capture(defaults: .standard, profileID: profiles.activeID,
            profileIDs: profiles.players.map(\.id), sessionID: hotSeat?.id)
    }
    var completedJourneyLevelCount: Int {
        var extra = GameProgressPreferences()
        do {
            extra = try MobileCampaignProgress.capture(storage: learningStorage)
        } catch { notice = error.localizedDescription }
        let saved = learning
        let entries = (saved.run?.entries ?? []) + (bundledJourney?.lessons.map(\.entry) ?? []) + EasyPuzzleCatalogue.puzzles.map(\.entry)
        return JourneyCompletionSummary.count(profileID: profiles.activeID, hotSeatID: hotSeat?.id,
            learning: saved.progress, entries: entries, profileIDs: profiles.players.map(\.id),
            additionalProgress: extra)
    }
    var canStartJourney: Bool {
        guard let journey = bundledJourney else { return false }
        let entry = learning.progress.startingEntries(in: journey, unlocksAll: mobileSettings.classic.unlockAllClassicLevels).first
        return entry.map(hasJourneySource) ?? false
    }
    func hasJourneySource(_ entry: LevelPlaylistEntry) -> Bool {
        guard let catalogue else { return false }
        if entry.identity.engine == .neolemmix { return journeyNeoLemmixLoader() != nil }
        return MobileJourneyLibrary.sourcePack(for: entry.identity, in: catalogue) != nil
    }
    func requireJourneySource(_ entry: LevelPlaylistEntry, action: String = "journey") -> Bool {
        guard entry.identity.engine == .classic || entry.identity.engine == .neolemmix else {
            notice = MobileSessionError.journeyEngineUnavailable.localizedDescription
            rebuild()
            return false
        }
        if hasJourneySource(entry) { return true }
        let release = entry.identity.packID.split(separator: "-").first.map(String.init) ?? ""
        if ClassicTitle(rawValue: release) != nil {
            showMissingGameData(for: action)
        } else {
            notice = MobileSessionError.changedLevel.localizedDescription
            rebuild()
        }
        return false
    }
    var resumableLearningJourney: MobileLearningResume? {
        _ = learning
        return MobileLearningResume.find(owner: profiles.activeID, seats: hotSeats, storage: MobileStorage.standard,
            snapshot: { GameProgressPreferences.journeySession(profileID: profiles.activeID, sessionID: $0) })
    }

    var resumableLearningRun: MobileLearningResume? {
        _ = learning
        return MobileLearningResume.find(owner: profiles.activeID, seats: hotSeats, storage: MobileStorage.standard,
            journeyOnly: false, currentSessionOnly: true,
            snapshot: { GameProgressPreferences.journeySession(profileID: profiles.activeID, sessionID: $0) })
    }

    /// All engines compare the saved level identity before resuming a route.
    func checkpointResumesLearningRun(_ checkpoint: MobileCheckpointEnvelope, journeyOnly: Bool = false) -> Bool {
        guard checkpointMatchesSession(checkpoint),
              let saved = journeyOnly ? resumableLearningJourney : resumableLearningRun, let run = saved.state.run,
              let catalogue else { return false }
        let queue = MobileJourneyLibrary(entries: run.entries, name: run.pool.summary, catalogue: catalogue,
            openNeoLemmix: journeyNeoLemmixLoader())
        guard let identifier = try? queue.checkpointLevelIdentifier(at: run.currentIndex) else { return false }
        if run.source == .playlist(LearningJourney.playlistID), run.pool.id.hasPrefix("learning-") {
            // The same source level and run can move when an earlier lesson is withdrawn.
            return checkpoint.matchesCuratedJourney(runID: run.id, levelIdentifier: identifier)
        }
        return checkpoint.matchesJourney(runID: run.id, position: run.currentIndex, levelIdentifier: identifier)
    }

    func bindResultProgress(to next: MobileGameViewController, ownerID: String, ghostSeat: MobileHotSeat?) {
        next.onResultProgress = { [weak self] in
            self?.mobileResultProgress(profileID: ownerID, seat: ghostSeat)
                ?? .init(cleared: nil, marker: .unavailable, hotSeat: ghostSeat != nil,
                         counters: .init(local: AnonymousTelemetry.shared.localSavedTotal, global: nil))
        }
        next.onRefreshResultProgress = { [weak self, weak next] in
            guard let self, let next, game === next else { return nil }
            await refreshResultStats()
            guard game === next, !Task.isCancelled else { return nil }
            return mobileResultProgress(profileID: ownerID, seat: ghostSeat)
        }
    }

    func mobileResultProgress(profileID: String, seat: MobileHotSeat?) -> MobileResultProgress {
        let local = MobileStorage.standard(profile: seat?.scope ?? profileID)
            .load(MobileLearningState.self, name: "learning")?.progress ?? .init()
        let saved = GameProgressValue.mergeLearning(local,
            GameProgressPreferences.learning(profileID: profileID, sessionID: seat?.id))
        let cleared = bundledJourney.flatMap { journey in
            GoldenPathRoute(manifestRevision: journey.version, entries: journey.lessons.map(\.entry),
                            rulesRevision: "classic-dos-v1")?.position(for: saved)
        }
        let marker = goldenPathMarker == .unavailable
            ? goldenPathMarkerFeed?.cached.map(GoldenPathMarkerFeed.Snapshot.cached) ?? .unavailable
            : goldenPathMarker
        return .init(cleared: cleared, marker: marker, hotSeat: seat != nil,
                     counters: .init(local: AnonymousTelemetry.shared.localSavedTotal, global: worldwideSavedTotal))
    }

    private func refreshResultStats() async {
        if let task = resultStatsRefresh { await task.value; return }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { resultStatsRefresh = nil }
            async let marker: Void = self.refreshResultMarker()
            async let counter: Void = self.refreshResultSavedTotal()
            _ = await (marker, counter)
        }
        resultStatsRefresh = task
        await task.value
    }

    private func refreshResultMarker() async {
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextResultMarkerRefresh, let feed = goldenPathMarkerFeed else { return }
        nextResultMarkerRefresh = now + 60
        goldenPathMarker = await feed.refresh()
    }

    private func refreshResultSavedTotal() async {
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextSavedTotalRefresh, AnonymousTelemetry.shared.sharingAvailable else { return }
        nextSavedTotalRefresh = now + 60
        if let total = try? await AnonymousTelemetry.shared.publicSavedTotal() { worldwideSavedTotal = total }
    }

    func learningPage(subtitle: String) -> GameFrontEnd.Page {
        guard let journey = bundledJourney else { return .init(title: L10n.text("Journey"), details: [L10n.text("Journey is unavailable")], footer: [.init("home", L10n.text("Back"))]) }
        let saved = learning
        let resume = resumableLearningJourney?.state.run
        let unseen = saved.progress.unseen(in: journey), revisit = saved.progress.revisit(in: journey)
        return MobileHomeArt.journeyPage(title: LearningJourney.title, subtitle: subtitle,
            completed: completedJourneyLevelCount, solved: saved.progress.solvedCount(in: journey),
            total: journey.lessons.count, revisit: revisit.count,
            resume: resume.map { ($0.currentIndex + 1, $0.entries.count) },
            canContinue: !unseen.isEmpty || MobileSettings.current(from: .standard).classic.unlockAllClassicLevels,
            comparison: GoldenPathComparisonText.line(journey: journey, progress: saved.progress, snapshot: goldenPathMarker))
    }
    func progressionPage(subtitle: String) -> GameFrontEnd.Page {
        .init(title: L10n.text("Progression"), subtitle: subtitle,
              rows: ProgressionPolicy.allCases.map { .init("policy." + $0.rawValue, $0.name) },
              footer: [.init(progressionBackID, L10n.text("Back"))])
    }
    func techniquePage(subtitle: String) -> GameFrontEnd.Page {
        .init(title: L10n.text("Techniques"), subtitle: subtitle,
              rows: LevelHintDeck.jobs.keys.sorted().map { .init("technique." + $0, SkillVocabulary.title($0)) },
              footer: [.init("progression", L10n.text("Back"))])
    }
    func handleLearning(_ id: String) -> Bool {
        switch id {
        case "journey":
            guard resumableLearningJourney != nil || bundledJourney != nil else { return true }
            if resumableLearningJourney != nil { resumeLearningJourney() }
            else { return handleLearning("learningStart") }
        case "learningResume": resumeLearningJourney()
        case "learningBrowse": resumeLearningJourney(browse: true)
        case "learningRunResume": resumeLearningJourney(journeyOnly: false)
        case "learningStart", "learningRevisit":
            if id == "learningStart", resumableLearningJourney != nil { resumeLearningJourney(browse: true); return true }
            guard let journey = bundledJourney else { return true }
            let entries = id == "learningStart"
                ? learning.progress.startingEntries(in: journey, unlocksAll: mobileSettings.classic.unlockAllClassicLevels)
                : learning.progress.revisit(in: journey)
            guard let first = entries.first, requireJourneySource(first, action: id) else { return true }
            do {
                var saved = learning
                try saved.start(entries, name: LearningJourney.title, poolID: journey.version)
                openLearningRun(pendingState: saved)
            } catch { notice = error.localizedDescription; rebuild() }
        case "progression":
            if route == .collections { progressionBackID = "collections" } else if route == .journey { progressionBackID = "journey" }
            navigate(.progression)
        default:
            if id.hasPrefix("policy."), let policy = ProgressionPolicy(rawValue: String(id.dropFirst(7))) {
                if policy == .techniqueCurriculum { navigate(.techniques) }
                else { prepareProgression(policy: policy, technique: nil) }
            } else if id.hasPrefix("technique.") { prepareProgression(policy: .techniqueCurriculum, technique: String(id.dropFirst(10))) }
            else { return false }
        }
        return true
    }
    func resumeLearningJourney(journeyOnly: Bool = true, browse: Bool = false) {
        guard let saved = journeyOnly ? resumableLearningJourney : resumableLearningRun,
              saved.owner == profiles.activeID, saved.seat?.id == hotSeat?.id,
              let run = saved.state.run, requireJourneySource(run.currentEntry) else { return }
        if let seat = saved.seat {
            guard seat.players.allSatisfy({ id in profiles.players.contains { $0.id == id } }) else {
                notice = L10n.text("A saved player is unavailable"); rebuild(); return
            }
        }
        guard saveHotSeats() else { rebuild(); return }
        do { try saveLearningState(saved.state) }
        catch { notice = error.localizedDescription; rebuild(); return }
        hotSeatRoster = nil; activeRun = nil
        reloadPlayerData()
        let owner = profiles.activeID, scope = hotSeat?.scope, sequence = saved.state.run?.id
        learningTask?.cancel()
        learningTask = Task { [weak self] in
            guard let self, let checkpointStore else { return }
            do {
                let checkpoint: MobileCheckpointEnvelope?
                if let sequence { checkpoint = try await checkpointStore.load(owner: owner, scope: scope, sequenceID: sequence) }
                else { checkpoint = nil }
                guard !Task.isCancelled, profiles.activeID == owner, hotSeat?.scope == scope else { return }
                let matching = checkpoint.flatMap { checkpointResumesLearningRun($0, journeyOnly: journeyOnly) ? $0 : nil }
                var pendingState: MobileLearningState?
                if browse, matching == nil, MobileSettings.current(from: .standard).classic.unlockAllClassicLevels,
                   let journey = bundledJourney, let current = learning.run,
                   current.pool.id.hasPrefix("learning-"),
                   let position = journey.lessons.firstIndex(where: { $0.entry.identity == current.currentEntry.identity }) {
                    var expanded = learning
                    expanded.run = try LevelSequenceRun(id: current.id, source: current.source, pool: current.pool,
                        entries: journey.lessons.map(\.entry), currentIndex: position, seed: current.seed,
                        algorithm: current.algorithm, createdAt: current.createdAt)
                    pendingState = expanded
                }
                openLearningRun(pendingState: pendingState, checkpoint: browse ? nil : matching, startImmediately: !browse)
            } catch { notice = error.localizedDescription; rebuild() }
        }
    }
    func openLearningRun(pendingState: MobileLearningState? = nil,
                         checkpoint: MobileCheckpointEnvelope? = nil, startImmediately: Bool = false) {
        let previousState = learning
        guard let catalogue, let run = (pendingState ?? previousState).run,
              requireJourneySource(run.currentEntry) else { return }
        let ports = catalogue.portsRoot, fan = catalogue.fanFolders, entries = run.entries, name = run.pool.summary
        let openNeoLemmix = journeyNeoLemmixLoader()
        let loader = MobileMenuPreviewLoader {
            MobileJourneyLibrary(entries: entries, name: name,
                catalogue: MobileCatalogue(portsRoot: ports, fanFolders: fan), openNeoLemmix: openNeoLemmix)
        }
        let owner = profiles.activeID, scope = hotSeat?.scope, settings = mobileSettings.classic
        learningTask?.cancel()
        learningPreparing = true; loading = true; notice = ""
        rebuild()
        learningTask = Task { [weak self] in
            do {
                let preview = try await loader.load(run.currentIndex, settings: settings)
                guard let self, !Task.isCancelled, profiles.activeID == owner, hotSeat?.scope == scope else { return }
                learningTask = nil; learningPreparing = false; loading = false
                guard learning == previousState else {
                    notice = L10n.text("The player or saved session changed. Choose the playlist again.")
                    rebuild()
                    return
                }
                if let pendingState { try saveLearningState(pendingState) }
                library = MobileJourneyLibrary(entries: entries, name: name, catalogue: catalogue, openNeoLemmix: openNeoLemmix)
                currentPack = nil; activeRun = nil
                previewLoader = loader
                selectedIndex = run.currentIndex; selectedPreview = preview; browserShown = false
                levelsBackRoute = run.source == .easyPuzzles && !EasyPuzzleCatalogue.isJourneyBreak(run) ? .shortGames : .journey
                navigate(.levels)
                if checkpoint != nil || startImmediately {
                    startLevel(run.currentIndex, checkpoint: checkpoint, restoringMatchingCheckpoint: checkpoint != nil)
                }
            } catch {
                guard let self, !Task.isCancelled, profiles.activeID == owner, hotSeat?.scope == scope else { return }
                learningTask = nil; learningPreparing = false; loading = false
                notice = error.localizedDescription
                rebuild()
            }
        }
    }
    private func journeyNeoLemmixLoader() -> (@Sendable () throws -> NeoLemmixMobileLibrary)? {
        guard let directory = store?.resolvedDataDirectory(for: .neoLemmix) else { return nil }
        let progressStorage = storage
        return { try NeoLemmixMobileLibrary(directory: directory, storage: progressStorage) }
    }

    func prepareJourneyBreak(from game: MobileGameViewController, runID: UUID,
                             onReady: @escaping (LevelPlaylistEntry) -> Void) {
        guard !learningPreparing, let sourcePage = game.journeyBreakSourcePage, let catalogue, let run = learning.run,
              run.id == runID, run.source == .playlist(LearningJourney.playlistID) else { return }
        let profile = profiles.activeID, seat = hotSeat?.id
        let ports = catalogue.portsRoot, folders = catalogue.fanFolders
        let installedFan = Set(catalogue.packs(in: .fan).map { "fan:" + $0.id })
        let fan = EasyPuzzleCatalogue.journeyBreakPuzzles.filter { installedFan.contains($0.entry.identity.packID) }
        let excluded = journeyBreakExclusions(for: fan.map(\.entry), current: run.currentEntry.identity)
        let lessons = bundledJourney
        let openNeoLemmix = journeyNeoLemmixLoader()
        let seed = UInt64.random(in: UInt64.min...UInt64.max)
        learningTask?.cancel()
        learningPreparing = true
        learningTask = Task { [weak self, weak game] in
            let worker = Task.detached(priority: .userInitiated) { () -> LevelPlaylistEntry? in
                guard let score = EasyPuzzleCatalogue.journeyBreakScore(for: run.currentEntry, in: lessons)
                else { return nil }
                let neo = try? openNeoLemmix?()
                let puzzles = fan + (neo?.journeyBreakPuzzles() ?? [])
                let order = EasyPuzzleCatalogue.journeyBreakQueue(from: puzzles, currentScore: score,
                    excluding: excluded, seed: seed, limit: puzzles.count)
                let queue = MobileJourneyLibrary(entries: order, name: EasyPuzzleCatalogue.title,
                    catalogue: MobileCatalogue(portsRoot: ports, fanFolders: folders),
                    openNeoLemmix: neo.map { opened in { opened } })
                for index in order.indices {
                    guard !Task.isCancelled else { return nil }
                    if (try? queue.loadPreviewLevel(at: index)) != nil { return order[index] }
                }
                return nil
            }
            let entry = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self, !Task.isCancelled else { return }
            learningTask = nil
            learningPreparing = false
            guard let game, self.game === game, game.journeyBreakSourcePage == sourcePage,
                  profiles.activeID == profile, hotSeat?.id == seat,
                  learning.run?.id == runID, learning.run?.currentIndex == run.currentIndex else { return }
            guard let entry,
                  !journeyBreakExclusions(for: [entry], current: run.currentEntry.identity).contains(entry.identity) else {
                game.showJourneyBreakMessage(L10n.text("No new easy puzzles"))
                return
            }
            onReady(entry)
        }
    }

    private func journeyBreakExclusions(for entries: [LevelPlaylistEntry],
                                        current: LevelCatalogueIdentity) -> Set<LevelCatalogueIdentity> {
        let profile = profiles.activeID
        let players = Set(hotSeat?.players ?? [profile])
        let recent = (collectionsBridge?.store.recentlyPlayed ?? []) + players.filter { $0 != profile }.flatMap {
            (try? LevelPlaylistStore(profileID: $0).recentlyPlayed) ?? []
        }
        return EasyPuzzleCatalogue.journeyBreakExclusions(from: entries, current: current, profileID: profile,
            sessionID: hotSeat?.id, players: players, records: arcadeStore.records, recentlyPlayed: recent)
            .union(learning.progress.completed)
    }

    func easyPuzzleExclusions(for run: LevelSequenceRun) -> Set<LevelCatalogueIdentity> {
        guard EasyPuzzleCatalogue.isJourneyBreak(run) else { return [] }
        return journeyBreakExclusions(for: run.entries, current: run.currentEntry.identity)
    }

    func startJourneyBreak(_ entry: LevelPlaylistEntry, from origin: LevelSequenceRun) throws {
        var saved = learning
        guard saved.run == origin, origin.source == .playlist(LearningJourney.playlistID) else {
            throw MobileSessionError.changedLevel
        }
        try saved.startEasyPuzzles([entry], journeyBreak: true)
        openLearningRun(pendingState: saved, startImmediately: true)
    }

    func finishJourneyBreak(runID: UUID) throws {
        var state = learning
        guard let run = state.run, run.id == runID, EasyPuzzleCatalogue.isJourneyBreak(run) else {
            throw MobileSessionError.changedLevel
        }
        state.endEasyPuzzles()
        try saveLearningState(state)
    }

    func startEasyPuzzles() {
        guard !learningPreparing, let catalogue else { return }
        let profile = profiles.activeID, scope = hotSeat?.scope, seat = hotSeat?.id
        let state = learning
        var resumed = state
        if resumed.resumeEasyPuzzles() {
            do {
                if resumed != state { try saveLearningState(resumed) }
                resumeLearningJourney(journeyOnly: false)
            } catch { notice = error.localizedDescription; rebuild() }
            return
        }
        let current = state.run?.currentEntry.identity
        let familiar = Set(bundledJourney?.lessons.first { $0.entry.identity == current }?.concepts ?? [])
        let excluded = EasyPuzzleCatalogue.exclusions(profileID: profile, sessionID: seat, current: current)
        let shortlist = EasyPuzzleCatalogue.queue(from: EasyPuzzleCatalogue.puzzles, familiarSkills: familiar,
            excluding: excluded, seed: .random(in: UInt64.min...UInt64.max), limit: EasyPuzzleCatalogue.puzzles.count)
        let ports = catalogue.portsRoot, fan = catalogue.fanFolders
        learningTask?.cancel()
        learningPreparing = true
        rebuild()
        learningTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                let catalogue = MobileCatalogue(portsRoot: ports, fanFolders: fan)
                let queue = MobileJourneyLibrary(entries: shortlist, name: EasyPuzzleCatalogue.title, catalogue: catalogue)
                var entries: [LevelPlaylistEntry] = []
                for index in shortlist.indices {
                    if (try? queue.origin(of: index)) != nil { entries.append(shortlist[index]) }
                    if entries.count == EasyPuzzleCatalogue.queueSize { break }
                }
                return entries
            }
            let entries = await worker.value
            guard let self, !Task.isCancelled, profiles.activeID == profile, hotSeat?.scope == scope else { return }
            learningPreparing = false
            guard !entries.isEmpty else { notice = L10n.text("No new easy puzzles"); rebuild(); return }
            do {
                var saved = learning
                guard saved.run?.id == state.run?.id else { rebuild(); return }
                try saved.startEasyPuzzles(entries)
                openLearningRun(pendingState: saved, startImmediately: true)
            } catch { notice = error.localizedDescription; rebuild() }
        }
    }

    func finishEasyPuzzles() throws {
        var state = learning
        state.endEasyPuzzles()
        try saveLearningState(state)
        navigate(.home)
    }

    func recordLearningResult(_ snapshot: MobileGameSnapshot) throws {
        guard library is MobileJourneyLibrary else { return }
        var saved = learning; saved.record(won: snapshot.didWin); try saveLearningState(saved)
        arcadeStore.notifyProgressChanged()
    }
    func advanceLearningRun() throws -> Bool {
        var saved = learning
        let excluded = saved.run.map { easyPuzzleExclusions(for: $0) } ?? []
        let moved = saved.advance(excluding: excluded)
        try saveLearningState(saved)
        return moved
    }

    /// The same scorer and policy generator serve the Mac and iPad.
    private func prepareProgression(policy: ProgressionPolicy, technique: String?) {
        guard bundledJourney != nil, !learningPreparing else { return }
        learningTask?.cancel()
        learningPreparing = true; notice = L10n.text("Loading..."); rebuild()
        guard let catalogue else { learningPreparing = false; return }
        let ports = catalogue.portsRoot, folders = catalogue.fanFolders
        let owner = profiles.activeID, scope = hotSeat?.scope
        learningTask = Task {
            let result: Result<ProgressionResult, Error>
            do {
                result = .success(try await MobileProgressionBuilder.generate(portsRoot: ports, fanFolders: folders,
                    policy: policy, technique: technique, storage: .current(), progress: { _, _ in }))
            } catch { result = .failure(error) }
            guard !Task.isCancelled else { return }
            guard profiles.activeID == owner, hotSeat?.scope == scope else { learningPreparing = false; return }
            learningPreparing = false
            do {
                let result = try result.get()
                var saved = learning
                try saved.start(result.entries, name: result.policy.name, poolID: ProgressionModel.version, playlistID: UUID())
                openLearningRun(pendingState: saved)
            } catch { notice = error.localizedDescription; rebuild() }
        }
    }

    func loadMobileRankedContent(_ conditions: TrolleyConditions) throws -> MobileLevelContent {
        let isolated = MobileStorage(directory: FileManager.default.temporaryDirectory.appendingPathComponent("replay-" + UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: isolated.directory) }
        if conditions.gameID == "lemmings2" {
            guard let root = store?.resolvedDataDirectory(for: .lemmings2) else { throw MobileSessionError.changedLevel }
            let library = try Lemmings2MobileLibrary(directory: root, storage: isolated)
            if conditions.levelID.hasPrefix("practice-"), let choice = Int(conditions.levelID.dropFirst(9)) {
                let skills = (conditions.modifiers["practiceSkills"] ?? "").split(separator: ",").compactMap { Int($0).flatMap(Lemmings2Runtime.Skill.init(rawValue:)) }
                return try library.loadPractice(at: choice, skills: skills)
            }
            let parts = conditions.levelID.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0..<12).contains(parts[0]), (0..<10).contains(parts[1]) else { throw MobileSessionError.changedLevel }
            return try library.loadLevel(at: parts[0] * 10 + parts[1], population: conditions.population)
        }
        if conditions.gameID == "lemmings3" {
            guard let root = store?.resolvedDataDirectory(for: .lemmings3), let number = Int(conditions.levelID) else { throw MobileSessionError.changedLevel }
            let library = try Lemmings3MobileLibrary(directory: root, storage: isolated)
            let reserves = conditions.modifiers["reserves"].flatMap(Int.init)
                ?? conditions.population - (conditions.modifiers["extras"].flatMap(Int.init) ?? 0)
            return try library.loadLevel(at: number / 100 * 30 + number % 100 - 1, population: reserves)
        }
        if conditions.gameID == "neolemmix" {
            guard let root = neoLemmixDirectory else { throw MobileSessionError.changedLevel }
            let library = try NeoLemmixMobileLibrary(directory: root, storage: isolated,
                bundled: bundledNeoLemmixSource)
            guard let index = library.levels.indices.first(where: {
                library.levelKey(at: $0).contains("/" + conditions.packID + "/" + conditions.levelID + "/")
            }) else { throw MobileSessionError.changedLevel }
            return try library.loadLevel(at: index)
        }
        let location = try mobileRankedLocation(conditions)
        let content = try location.library.loadLevel(at: location.index)
        guard let classic = content.session as? ClassicMobileSession,
              TrolleyCapture.classicFingerprint(classic.initialSimulation) == conditions.levelFingerprint else {
            throw MobileSessionError.changedLevel
        }
        return content
    }
    /// The catalogue pack and level index that recorded conditions name.
    func mobileRankedLocation(_ conditions: TrolleyConditions) throws -> (pack: MobileContentPack, index: Int, library: any MobileGameLibrary) {
        guard let catalogue else { throw MobileSessionError.changedLevel }
        let pack: MobileContentPack?
        if conditions.gameID == "fan" {
            let id = ClassicFanPack.catalogueID(URL(fileURLWithPath: conditions.packID))
            pack = catalogue.pack(id: conditions.packID) ?? catalogue.pack(id: id)
        } else { pack = catalogue.pack(id: "release/" + conditions.gameID) }
        guard let pack else { throw MobileSessionError.changedLevel }
        let source = try catalogue.library(for: pack)
        let index: Int?
        if let fan = source as? ClassicFanMobileLibrary {
            let parts = conditions.levelID.split(separator: ":", omittingEmptySubsequences: false)
            let key = parts.count == 2 ? String(parts[0]) + "#" + (parts[1] == "whole-file" ? "-1" : String(parts[1])) : conditions.levelID
            index = fan.entries.firstIndex { $0.key == key || conditions.levelID.hasSuffix("/" + $0.key) }
        } else if conditions.levelID.hasPrefix("level-") { index = Int(conditions.levelID.dropFirst(6)) }
        else { index = source.levels.indices.first { conditions.levelID.hasSuffix("/" + source.levelKey(at: $0)) } }
        guard let index, source.levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        return (pack, index, source)
    }
}
#endif
