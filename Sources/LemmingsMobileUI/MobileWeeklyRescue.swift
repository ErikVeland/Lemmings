#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

extension MobileLibraryViewController {
    func registerWeeklyActivity() {
        #if compiler(>=6.2) && !os(visionOS)
        if #available(iOS 26, tvOS 26, *), configuration == .ultimateLemmix {
            weeklyActivityListener = WeeklyRescueActivityListener { [weak self] in
                guard let self else { return false }
                waitingForWeeklyActivity = true
                openWaitingWeeklyActivity()
                return true
            }
        }
        #endif
    }

    func openWaitingWeeklyActivity() {
        guard waitingForWeeklyActivity, game == nil, catalogue != nil,
              route != .firstPlayer, mobileRankings.gameCenter.weeklyRound() != nil else { return }
        waitingForWeeklyActivity = false
        openWeeklyRescue()
    }

    private func openWeeklyRescue() {
        let service = mobileRankings.gameCenter
        service.onWeeklyChange = { [weak self] in
            guard let self, route == .weeklyRescue else { return }
            rebuild()
        }
        navigate(.weeklyRescue)
        service.refreshWeekly()
    }

    func weeklyRescuePage() -> GameFrontEnd.Page {
        let service = mobileRankings.gameCenter
        guard let round = service.weeklyRound() else {
            return .init(title: L10n.text("Weekly Rescue"),
                         footer: [.init("weeklyBack", L10n.text("Back"), backNavigation: true)])
        }
        return WeeklyRescueArt.page(round: round, service: service, history: arcadeStore.records.trolley,
                                   profileID: profiles.activeID)
    }

    func handleWeeklyRescue(_ id: String) -> Bool {
        let service = mobileRankings.gameCenter
        switch id {
        case "weeklyRescue":
            guard service.weeklyRound() != nil else { return false }
            openWeeklyRescue()
        case "weeklyBack": handle("worldwide")
        case "weeklyPlay":
            if let round = service.weeklyRound() { playWeeklyRescue(round) }
        case "weeklyConnect":
            if let config = service.configuration {
                service.connect(profileID: profiles.activeID, boardID: config.starsID,
                                history: arcadeStore.records.trolley) { [weak self] in
                    self?.mobileRankings.gameCenter.refreshWeekly()
                    self?.rebuild()
                }
            }
        case "weeklyInvite": Task { await AppleWeeklyRescue.invite() }
        default: return false
        }
        return true
    }

    private func playWeeklyRescue(_ round: WeeklyRescue.Round) {
        let previous = game
        guard hotSeat == nil else {
            notice = L10n.text("Return to solo to play.")
            rebuild()
            return
        }
        guard round.contains(Date()) else {
            previous?.onExit?(.library)
            openWeeklyRescue()
            return
        }
        do {
            guard let directory = NeoLemmixStarter.root(), let source = round.puzzle.source else {
                throw MobileSessionError.changedLevel
            }
            let conditions = round.puzzle.conditions
            let library = try NeoLemmixMobileLibrary(directory: directory, storage: storage)
            guard let index = library.index(of: source, packID: conditions.packID) else { throw MobileSessionError.changedLevel }
            let content = try library.loadPreviewLevel(at: index)
            let owner = profiles.activeID
            let level = ArcadeLevel(id: conditions.gameID + ":" + conditions.levelID, title: content.summary.title,
                game: L10n.text("Weekly Rescue"), rules: conditions.rulesetVersion, total: conditions.population,
                required: conditions.rescueRequirement, conditions: conditions)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("weekly-rescue-" + UUID().uuidString)
            let checkpoint = MobileCheckpointStore(url: folder.appendingPathComponent("checkpoint.json"))
            let next = MobileGameViewController(summary: content.summary, session: content.session, checkpointStore: checkpoint,
                                                restoredCheckpoint: nil, settingsProfileID: settingsProfileID)
            next.soloOwnerID = owner
            next.isWeeklyRescue = true
            bindResultProgress(to: next, ownerID: owner, ghostSeat: nil)
            let attemptID = next.recordRunID
            guard arcadeStore.beginAttempt(id: attemptID, profileID: owner, level: level, previousID: previous?.recordRunID) else {
                throw CocoaError(.fileWriteUnknown)
            }
            next.onRecordCompletion = { [weak self, weak session = content.session] _ in
                guard let self, let session else { return ([], L10n.text("Records are not available.")) }
                let run = MobileGameResult.capture(id: attemptID, profileID: owner, level: level, session: session)
                return recordMobileCompletion(run, session: session)
            }
            next.onWeeklyResult = { [weak next] in next?.onExit?(.library) }
            if AppleWeeklyRescue.canInvite, mobileRankings.gameCenter.weeklyFriends(for: round) != nil {
                next.onWeeklyInvite = { _ = Task { await AppleWeeklyRescue.invite() } }
            }
            next.onExit = { [weak self, weak next] action in
                guard let self, let next, game === next else { return }
                if action == .retry {
                    playWeeklyRescue(round)
                } else {
                    removeWeeklyGame(next)
                    openWeeklyRescue()
                    openWaitingWeeklyActivity()
                }
            }
            if let previous { removeWeeklyGame(previous) }
            weeklyTemporaryFolder = folder
            addChild(next); next.view.frame = view.bounds
            next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(next.view); next.didMove(toParent: self)
            game = next
            rebuild()
        } catch {
            if let previous { previous.showPreparationError(error.localizedDescription) }
            else { notice = error.localizedDescription; rebuild() }
        }
    }

    private func removeWeeklyGame(_ game: MobileGameViewController) {
        MobileMusic.shared.retireAttempt(game.runID)
        game.willMove(toParent: nil); game.view.removeFromSuperview(); game.removeFromParent()
        self.game = nil
        if let folder = weeklyTemporaryFolder { try? FileManager.default.removeItem(at: folder) }
        weeklyTemporaryFolder = nil
    }
}
#endif
