#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

/// Home and Play share one view of the selected session's saved routes.
extension MobileLibraryViewController {
    struct HomeContinuations {
        /// The Journey row. Always present so the Journey stays reachable from Play.
        var journey: GameFrontEnd.Action?
        /// Saved level, sequence and playlist rows, in their established order.
        var resume: [GameFrontEnd.Action]
        /// The single action Home offers first.
        var continueAction: GameFrontEnd.Action?
    }

    func homeContinuations() -> HomeContinuations {
        var resume: [GameFrontEnd.Action] = []
        var candidates: [ContinueResolver.Candidate] = []
        let savedLevel = pendingCheckpoint.flatMap { checkpointMatchesSession($0) ? $0 : nil }
        let journeyAttempt = savedLevel.flatMap { checkpointResumesLearningRun($0, journeyOnly: true) ? $0.savedAt : nil }
        let sequenceAttempt = savedLevel.flatMap { checkpointResumesLearningRun($0) ? $0.savedAt : nil }
        if let saved = savedLevel, sequenceAttempt == nil, journeyAttempt == nil {
            let owner = saved.owner ?? profiles.activeID
            // Name the owner only when it is not obvious: Hot Seat, or another profile's save.
            let showsOwner = hotSeat != nil || owner != profiles.activeID
            resume.append(.init("resume", showsOwner ? L10n.text("Resume level - \(playerName(owner))") : L10n.text("Resume")))
            candidates.append(.savedLevel(savedAt: saved.savedAt, owner: owner))
        }
        if catalogue != nil, let saved = resumableLearningRun, let run = saved.state.run,
           run.source != .playlist(LearningJourney.playlistID) {
            let session = saved.seat?.id != hotSeat?.id ? saved.seat.map { " - " + $0.players.map(playerName).joined(separator: " vs ") } ?? " - " + profiles.active.name : ""
            resume.append(.init("learningRunResume", saved.resumeTitle + session))
            candidates.append(.sequence(title: run.pool.summary, position: run.currentIndex + 1,
                                        total: run.entries.count, attemptSavedAt: sequenceAttempt))
        }
        if catalogue != nil, let run = playlists.run,
           run.playlist != LearningJourney.playlistID {
            resume.append(.init("runResume", L10n.text("Resume \(run.name)  \(run.position + 1)/\(run.entries.count)")))
            candidates.append(.playlist(name: run.name, position: run.position + 1, total: run.entries.count))
        }
        let journeyRun = resumableLearningJourney?.state.run
        let journeyAvailable = bundledJourney != nil && (journeyRun.map { hasJourneySource($0.currentEntry) } ?? canStartJourney)
        if journeyAvailable, let run = journeyRun {
            candidates.append(.journey(position: run.currentIndex + 1, total: run.entries.count,
                                       attemptSavedAt: journeyAttempt))
        }
        var journey = MobileHomeArt.journeyAction(run: journeyRun, enabled: catalogue != nil && bundledJourney != nil && !loading)
        if !journeyAvailable { journey.title += L10n.text(" - No data") }
        let continueAction: GameFrontEnd.Action? = switch ContinueResolver.resolve(candidates, journeyAvailable: journeyAvailable) {
        case let .resume(candidate):
            candidate.actionID == "journey" ? journey : resume.first { $0.id == candidate.actionID }
        case .startJourney: journey
        case .none: firstPlayerStarterRoot == nil ? nil : .init("neoStarter", NeoLemmixStarter.menuTitle(for: introductionDestination))
        }
        return HomeContinuations(journey: journey, resume: resume, continueAction: continueAction)
    }

    private var introductionDestination: NeoLemmixStarter.Destination? {
        guard let introductionPack else {
            if !requestedIntroduction {
                requestedIntroduction = true
                Task { [weak self] in
                    guard let intro = await NeoLemmixMobileLibrary.Introduction.loadBundled(),
                          let self, self.introductionPack == nil else { return }
                    self.introductionPack = intro
                    if self.game == nil, self.route == .home || self.route == .play { self.rebuild() }
                }
            }
            return nil
        }
        let wins = arcadeStore.records.clearedNeoLemmixLevels(profileID: hotSeat?.turn ?? profiles.activeID)
        let saved = pendingCheckpoint.flatMap { checkpointMatchesSession($0) ? $0 : nil }
        return introductionPack.destination(wins: wins, checkpoint: saved)
    }

    /// One row per game. A missing game offers its import instead of disappearing.
    func gameFamilyActions() -> [GameFrontEnd.Action] {
        let count = library?.levels.count ?? 0
        var lessons: [GameFrontEnd.Action] = []
        if firstPlayerStarterRoot != nil {
            let destination = introductionDestination
            lessons.append(.init("neoStarter", NeoLemmixStarter.menuTitle(for: destination)))
            if destination != .browse { lessons.append(.init("neoReplay", L10n.text("Replay a lesson"))) }
        }
        let neoTitle: String
        if hasNeoLemmixData {
            let wins = arcadeStore.records.clearedNeoLemmixLevels(profileID: hotSeat?.turn ?? profiles.activeID)
            let count = neoInventory?.progress(cleared: wins) ?? L10n.text("Counting levels")
            neoTitle = L10n.text("NeoLemmix") + "  " + count
        } else {
            neoTitle = L10n.text("Import NeoLemmix data")
        }
        return lessons + MobileFamily.allCases.map { family in
            let packs = catalogue?.packs(in: family) ?? []
            if catalogue == nil, family == .classic {
                return .init("classic", L10n.text("Classic Lemmings  \(solved.count)/\(count)"), enabled: count > 0)
            }
            let total = packs.reduce(0) { $0 + ($1.levelCount ?? 0) }
            let passed = packs.reduce(0) { $0 + solvedLevels(for: $1.id).count }
            let title = family.title + (packs.isEmpty
                ? (family == .fan ? "" : L10n.text(" - No data")) : "  \(passed)/\(total)")
            return .init("family." + family.rawValue, title,
                         enabled: family == .fan || !packs.isEmpty || (MobileResourceAccess.isStore && catalogue != nil && !loading))
        } + [.init("neolemmix", neoTitle),
             .init("l2", hasLemmings2Data ? L10n.text("Lemmings 2") : L10n.text("Import Lemmings 2 data"), gameLogo: .lemmings2),
             .init("l3", hasLemmings3Data ? Lemmings3Brand.current.displayName : L10n.text("Import \(Lemmings3Brand.current.displayName) data"), enabled: true, gameLogo: .lemmings3)]
    }

    /// Back from a page under Play returns to Play. Main menu still goes straight Home.
    func navigateToBrowseRoot() {
        navigate(cameFromPlay ? .play : .home)
    }

    func handleHome(_ id: String) -> Bool {
        switch id {
        case "play" where route == .home: navigate(.play)
        case "quickPlayBack" where route == .shortGames && previousRoute == .home: navigate(.home)
        case "playBack": navigate(.home)
        case "profile": navigate(.progress)
        case "neoStarter", "neoReplay":
            guard let starter = firstPlayerStarterRoot else { return false }
            openNeoLemmix(starterRoot: starter, back: route, browseLessons: id == "neoReplay")
        default: return false
        }
        return true
    }
}
#endif
