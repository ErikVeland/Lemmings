#if os(iOS) || os(tvOS) || os(visionOS)
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

extension MobileLibraryViewController {
    var forumArchive: MobileForumDailyArchive { .standard(profileID: profiles.activeID) }

    private func forumDay() -> Int? {
        if case .forumDailyDay(let day) = route { return day }
        return ClassicForumChallengeCalendar.utcDay(Date())
    }

    func forumDailyPage() -> GameFrontEnd.Page {
        let back = GameFrontEnd.Action("forum.back", L10n.text("Back"), backNavigation: true)
        guard let schedule = try? MobileForumDaily.activeSchedule(),
              let today = ClassicForumChallengeCalendar.utcDay(Date()) else {
            return .init(title: L10n.text("Daily Challenge"), details: [L10n.text("Challenge catalogue unavailable.")], footer: [back])
        }
        if route == .forumDailyArchive {
            let start = MobileForumDaily.firstUTCDay
            let rows: [GameFrontEnd.Action] = today < start ? [] : stride(from: min(today, schedule.seasons.last!.endExclusiveUTCDay - 1), through: start, by: -1).compactMap { day in
                guard let event = schedule.event(onUTC: day) else { return nil }
                return .init("forum.day.\(day)", "\(MobileForumDaily.dateLabel(day)) · " + MobileForumDaily.mixedTitle(event))
            }
            return .init(title: L10n.text("Daily Challenge Archive"), rows: rows, footer: [back])
        }
        guard let day = forumDay(), day <= today, let event = schedule.event(onUTC: day) else {
            return .init(title: L10n.text("Daily Challenge"), details: [L10n.text("No challenge scheduled for this date.")],
                         footer: [.init("forum.archive", L10n.text("Archive")), back])
        }
        let score = (try? forumArchive.best(event)) ?? L10n.text("No verified finish yet")
        var details = [MobileForumDaily.mixedTitle(event), L10n.text("Personal best") + ": " + score]
        details += MobileForumDaily.mixedRules(event)
        details.append(ForumOnlinePresentation.status(try? forumArchive.onlineOutbox()))
        let canPlay: Bool
        switch event.variant {
        case .classic(let entry):
            canPlay = MobileFamily.allCases.contains { family in
                catalogue?.packs(in: family).contains { pack in
                    if case .release(_, let title) = pack.source { return title == entry.sourceTitle }; return false
                } == true
            }
        case .lemmings2: canPlay = hasLemmings2Data
        case .neoLemmix: canPlay = hasNeoLemmixData
        case .chronicles: canPlay = hasLemmings3Data
        }
        if !canPlay { details.append(L10n.text("Import the matching original game data to play this challenge.")) }
        var rows: [GameFrontEnd.Action] = [.init("forum.play", L10n.text("Play or Resume"), enabled: canPlay && hotSeat == nil, primary: true)]
        if ForumOnlinePresentation.candidateEnabled(), hotSeat == nil {
            rows.append(.init("forum.online.board", L10n.text("Worldwide & Country Rankings")))
            rows.append(.init("forum.online.offer", L10n.text("Ranking Privacy")))
            if (try? forumArchive.onlineOutbox().needsIdentity) == true {
                rows.append(.init("forum.online.identity", L10n.text("Choose Public Initials")))
            }
        }
        if hotSeat != nil { details.append(L10n.text("Return to solo to play.")) }
        #if !os(tvOS)
        if event.variant.forumSource != nil { rows.append(.init("forum.source", L10n.text("Forum Challenge Source"))) }
        #endif
        return .init(title: L10n.text("Daily Challenge"), subtitle: MobileForumDaily.dateLabel(day) + " UTC",
                     rows: rows, details: details, footer: [.init("forum.archive", L10n.text("Archive")), back])
    }

    func handleForumDaily(_ id: String) -> Bool {
        switch id {
        case "forumDaily": guard game == nil else { return true }; navigate(.forumDaily)
        case "forum.archive": navigate(.forumDailyArchive)
        case "forum.back":
            if case .forumDailyDay = route { navigate(.forumDailyArchive) }
            else if route == .forumDailyArchive { navigate(.forumDaily) }
            else { navigate(.play) }
        case "forum.play":
            guard let day = forumDay() else { return true }
            playForumDaily(day: day)
        case "forum.source":
            #if !os(tvOS)
            if let day = forumDay(), let event = try? MobileForumDaily.activeSchedule().event(onUTC: day),
               let source = event.variant.forumSource, let url = URL(string: source) { UIApplication.shared.open(url) }
            #endif
        default:
            guard id.hasPrefix("forum.day."), let day = Int(id.dropFirst("forum.day.".count)),
                  let today = ClassicForumChallengeCalendar.utcDay(Date()), day <= today else { return false }
            navigate(.forumDailyDay(day))
        }
        return true
    }

    private func playForumDaily(day: Int, fresh: Bool = false) {
        let previous = game
        guard hotSeat == nil, !loading else { return }
        loading = true
        let owner = profiles.activeID
        let archive = forumArchive
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { loading = false; rebuild() }
            do {
                guard let today = ClassicForumChallengeCalendar.utcDay(Date()), day <= today,
                      let event = try MobileForumDaily.activeSchedule().event(onUTC: day) else { throw MobileSessionError.changedLevel }
                let content: MobileLevelContent
                switch event.variant {
                case .classic(let entry):
                    guard let calendar = event.classicCalendar(), let title = entry.sourceTitle,
                          let catalogue, let pack = MobileFamily.allCases.flatMap({ catalogue.packs(in: $0) }).first(where: {
                            if case .release(_, let release) = $0.source { return release == title }; return false }),
                          let library = try catalogue.library(for: pack) as? ClassicMobileLibrary else { throw MobileSessionError.changedLevel }
                    content = try library.loadForumDaily(calendar: calendar, day: day)
                case .lemmings2(let entry):
                    guard let root = store?.resolvedDataDirectory(for: .lemmings2) else { throw MobileSessionError.changedLevel }
                    content = try Lemmings2MobileLibrary(directory: root, storage: archive.sourceStorage).loadForumDaily(entry: entry, day: day, edition: event.edition)
                case .chronicles(let entry):
                    guard let root = store?.resolvedDataDirectory(for: .lemmings3) else { throw MobileSessionError.changedLevel }
                    content = try Lemmings3MobileLibrary(directory: root, storage: archive.sourceStorage).loadForumDaily(entry: entry, day: day, edition: event.edition)
                case .neoLemmix(let entry):
                    guard let root = neoLemmixDirectory ?? bundledNeoLemmixSource?.levelsRoot.deletingLastPathComponent() else { throw MobileSessionError.changedLevel }
                    content = try NeoLemmixMobileLibrary(directory: root, storage: archive.sourceStorage, bundled: bundledNeoLemmixSource).loadForumDaily(entry: entry, day: day, edition: event.edition)
                }
                let native = content.session
                guard native.levelIdentifier == event.leaderboardID || native.levelIdentifier == "forum-daily/" + event.leaderboardID else { throw MobileSessionError.changedLevel }
                let checkpoint = archive.checkpointStore(eventID: event.leaderboardID)
                let saved = fresh ? nil : try await checkpoint.load(owner: owner, scope: nil)
                guard game === previous, owner == profiles.activeID, hotSeat == nil,
                      (previous != nil || forumDay() == day && (route == .forumDaily || route == .forumDailyDay(day))) else { return }
                if let saved {
                    guard saved.engine == native.engineIdentifier, saved.engineFingerprint == native.engineFingerprint,
                          saved.levelIdentifier == native.levelIdentifier, saved.levelIndex == native.levelIndex,
                          saved.levelFingerprint == native.levelFingerprint, saved.extraSkillUse == nil,
                          saved.journeyContext?.runID == nil, saved.journeyContext?.position == nil
                    else { throw MobileSessionError.invalidCheckpoint }
                    try native.restoreCheckpointPayload(saved.payload)
                    guard saved.tick == native.snapshot.tick else { throw MobileSessionError.invalidCheckpoint }
                }
                let next = MobileGameViewController(summary: content.summary, session: native, checkpointStore: checkpoint,
                    restoredCheckpoint: saved, settingsProfileID: settingsProfileID)
                next.soloOwnerID = owner
                next.isForumDaily = true
                next.onForumIdentityNeeded = {
                    ForumOnlinePresentation.candidateEnabled() && (try? archive.onlineOutbox().needsIdentity) == true
                }
                next.onForumChooseIdentity = { [weak self,weak next] in
                    guard let self,let next,game === next,owner == profiles.activeID else{return}
                    removeForumDailyGame(next);beginForumOnlineIdentity(day:day)
                }
                // No ordinary ArcadeStore, journey, telemetry, rescue counters, or rewards.
                next.onRecordCompletion = { [weak native] snapshot in
                    guard snapshot.didWin, let native else { return ([], nil) }
                    do {
                        let result = try archive.recordFinish(session: native, onlineEvent: event)
                        return ([L10n.text("Verified daily finish"), result,
                            ForumOnlinePresentation.status(try? archive.onlineOutbox())], nil)
                    } catch { return ([], L10n.text("Daily result could not be verified or saved.")) }
                }
                next.onLevelLeaderboard = {
                    let best = try? archive.best(event)
                    return (L10n.text("Personal best"), [best ?? L10n.text("No verified finish yet")])
                }
                next.onExit = { [weak self, weak next] action in
                    guard let self, let next, game === next else { return }
                    if action == .retry { playForumDaily(day: day, fresh: true); return }
                    removeForumDailyGame(next)
                    if ForumOnlinePresentation.candidateEnabled(), (try? archive.onlineOutbox().needsIdentity) == true {
                        beginForumOnlineIdentity(day:day)
                    } else { navigate(.forumDailyDay(day)) }
                }
                if let previous { removeForumDailyGame(previous) }
                addChild(next); next.view.frame = view.bounds
                next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                view.addSubview(next.view); next.didMove(toParent: self)
                game = next
                rebuild()
            } catch {
                if let previous { previous.showPreparationError(error.localizedDescription) }
                else { notice = L10n.text("The exact original level or daily save could not be loaded."); rebuild() }
            }
        }
    }

    private func removeForumDailyGame(_ controller: MobileGameViewController) {
        MobileMusic.shared.retireAttempt(controller.runID)
        controller.willMove(toParent: nil)
        controller.view.removeFromSuperview()
        controller.removeFromParent()
        game = nil
    }
}
#endif
