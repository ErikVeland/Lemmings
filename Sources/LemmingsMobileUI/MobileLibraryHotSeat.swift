#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit
import LemmingsMobileCore
import UIKit

/// Hot Seat: two or more players take turns in one shared campaign.
extension MobileLibraryViewController {
    var hotSeat: MobileHotSeat? { hotSeats.current }

    /// Progress follows Home's highlighted turn owner. A temporary selector can inspect another seat.
    var progressDisplayProfileID: String {
        guard let seat = hotSeat else { return profiles.activeID }
        if let selected = progressProfileID, seat.players.contains(selected), profiles.players.contains(where: { $0.id == selected }) {
            return selected
        }
        return seat.turn
    }

    var defaultHotSeatPlayers: [String] {
        hotSeat?.players ?? [profiles.activeID] + profiles.players.filter { $0.id != profiles.activeID }.prefix(1).map(\.id)
    }

    /// Appended to a progress key. A shared campaign has its own, apart from every solo player.
    var progressSuffix: String { hotSeat.map { "." + $0.scope } ?? profiles.suffix }

    @discardableResult func saveHotSeats() -> Bool {
        let storage = MobileStorage.standard(profile: "_players")
        do { try hotSeats.save(to: storage); arcadeStore.notifyProgressChanged(); return true }
        catch {
            hotSeats = MobileHotSeatStore.load(from: storage)
            notice = error.localizedDescription
            return false
        }
    }

    func playerName(_ id: String) -> String { profiles.players.first { $0.id == id }?.name ?? L10n.text("Player") }

    /// Names the player on a result button. The bitmap lettering is wide, so long names are clipped.
    private func short(_ id: String) -> String { String(playerName(id).prefix(9)) }

    /// The turn a level is played under, or nil in solo play.
    func currentTurn() -> MobileGameTurn? {
        guard let seat = hotSeat else { return nil }
        return MobileGameTurn(scope: seat.scope, owner: seat.turn, ownerName: playerName(seat.turn),
                              ownerPortrait: profiles.players.first { $0.id == seat.turn }?.portrait ?? 0) { [weak self] win in
            seat.choices(didWin: win).map { choice in
                let name = self?.short(choice.player) ?? ""
                let label = choice.kind == .next ? L10n.text("Next: \(name)") : L10n.text("Retry: \(name)")
                return (label, choice)
            }
        }
    }

    /// Hands the turn to a player and saves it, so a relaunch resumes with them.
    @discardableResult func handOver(to player: String) -> Bool {
        guard arcadeStore.storageError == nil, var seat = hotSeat else { return false }
        seat.pass(to: player)
        hotSeats.update(seat)
        guard saveHotSeats() else { return false }
        MobileSettings.activateProfile(seat.turn, in: .standard)
        libraryInput.reset()
        return true
    }

    // MARK: - Pages

    func hotSeatPage(subtitle: String) -> GameFrontEnd.Page {
        let roster = hotSeatRoster ?? MobileHotSeatRoster(host: profiles.activeID, players: defaultHotSeatPlayers)
        return MobileCareerArt.hotSeat(profiles, subtitle: subtitle, roster: roster, policy: hotSeats.policy,
            active: hotSeat != nil, hasSaved: !hotSeats.savedSessions.isEmpty,
            confirmingRestart: confirmingRestart, ghostsVisible: arcadeStore.hotSeatGhostsVisible)
    }

    func savedHotSeatsPage(subtitle: String) -> GameFrontEnd.Page {
        let sessions = hotSeats.visibleSessions(retiredInto: libraryCloud.retiredHotSeatTargets)
        let cleared = sessions.reduce(into: [String: Int]()) { counts, seat in
            let storage = MobileStorage.standard(profile: seat.scope)
            var state = storage.readOnly(MobileLearningState.self, name: "learning") ?? .init()
            if let snapshot = GameProgressPreferences.journeySession(profileID: seat.host, sessionID: seat.id) {
                state.importJourneySession(snapshot)
            }
            state.resumeJourney()
            let progress = GameProgressValue.mergeLearning(state.progress,
                GameProgressPreferences.learning(profileID: seat.host, sessionID: seat.id))
            counts[seat.id] = SavedGoldenPathProgress.cleared(run: state.run, progress: progress)
        }
        return MobileCareerArt.savedHotSeats(profiles, sessions: sessions, subtitle: subtitle,
            backID: savedSeatsBackID, activeID: hotSeat?.id, cleared: cleared, atCapacity: hotSeatCapacityError != nil)
    }

    private var hotSeatCapacityError: String? { hotSeats.newSessionError ?? arcadeStore.cloudCapacityError }

    private func exportHotSeatProgress() {
        guard route == .hotSeats, hotSeatCapacityError != nil, game == nil,
              presentedViewController == nil, arcadeStore.records.activeProfileID == profiles.activeID else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("Hot Seat progress.json")
        do {
            let data = try arcadeStore.exportHotSeatProgress(sessions: libraryCloud.captureSeats()) { owner, id in
                try libraryCloud.captureExtra(owner, id)
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            #if os(tvOS)
            MobileTVFileTransfer.exportFile(file, from: self) { try? FileManager.default.removeItem(at: folder) }
            #else
            let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            sheet.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: folder) }
            present(sheet, animated: true)
            #endif
        } catch {
            try? FileManager.default.removeItem(at: folder)
            notice = error.localizedDescription
            rebuild()
        }
    }

    // MARK: - Actions

    /// Handles the Hot Seat actions. Returns false for any other action.
    func handleHotSeat(_ id: String) -> Bool {
        switch id {
        case "hotSeat":
            if route != .hotSeat && route != .hotSeats { hotSeatBackRoute = route }
            confirmingRestart = false
            // Choose the session first: every saved Hot Seat stays visible, not only the latest one.
            if hotSeat == nil, !hotSeats.savedSessions.isEmpty {
                savedSeatsBackID = "seatBack"
                navigate(.hotSeats)
            } else {
                navigate(.hotSeat)
            }
        case "seatExport": exportHotSeatProgress()
        case "seatFresh":
            hotSeatRoster = MobileHotSeatRoster(host: profiles.activeID, players: defaultHotSeatPlayers,
                                                newSessionPolicy: hotSeats.policy)
            confirmingRestart = false
            navigate(.hotSeat)
        case "seatBack":
            let backToSaved = route == .hotSeat && (hotSeatRoster?.newSessionPolicy != nil || previousRoute == .hotSeats)
            hotSeatRoster = nil
            confirmingRestart = false
            navigate(backToSaved ? .hotSeats : hotSeatBackRoute)
        case "seatNew":
            newPlayer()
        case "seatRule":
            if let policy = hotSeatRoster?.newSessionPolicy {
                hotSeatRoster?.newSessionPolicy = policy.other
            } else {
                hotSeats.policy = hotSeats.policy.other
                if var seat = hotSeat { seat.policy = hotSeats.policy; hotSeats.update(seat) }
                saveHotSeats()
            }
            rebuild()
        case "seatGhosts":
            arcadeStore.hotSeatGhostsVisible.toggle()
            rebuild()
        case "seatSaved":
            if route == .players { savedSeatsBackID = "players" } else if route == .hotSeat { savedSeatsBackID = "hotSeat" }
            navigate(.hotSeats)
        case "seatStart": startHotSeat()
        case "seatRestart":
            if let error = hotSeatCapacityError { notice = error; confirmingRestart = false; rebuild(); break }
            if !confirmingRestart { confirmingRestart = true; rebuild(); break }
            confirmingRestart = false
            guard hotSeats.restart() != nil else {
                notice = hotSeats.newSessionError ?? L10n.text("That Hot Seat is no longer saved.")
                rebuild()
                break
            }
            guard saveHotSeats() else { rebuild(); break }
            leaveHotSeatPage(to: .play)
        case "seatSolo":
            hotSeats.endSession()
            guard saveHotSeats() else { rebuild(); break }
            hotSeatRoster = nil
            reloadPlayerData()
            navigate(.home)
        case "seatOther": resumeOtherSession()
        default:
            if id.hasPrefix("seat."), case let key = String(id.dropFirst(5)), profiles.players.contains(where: { $0.id == key }) {
                if hotSeatRoster == nil {
                    hotSeatRoster = MobileHotSeatRoster(host: profiles.activeID, players: defaultHotSeatPlayers)
                }
                hotSeatRoster?.toggle(key)
                confirmingRestart = false
                rebuild()
            } else if id.hasPrefix("seatResume.") {
                let saveID = String(id.dropFirst(11))
                guard saveID == hotSeat?.id || resumeSharedSeat(saveID) else { rebuild(); return true }
                hotSeatRoster = nil
                leaveHotSeatPage()
            } else { return false }
        }
        return true
    }
    func resumeSharedSeat(_ id: String) -> Bool {
        let previousSeats = hotSeats, previousProfiles = profiles
        guard let seat = hotSeat?.id == id ? hotSeat : hotSeats.resume(id: id) else { return false }
        profiles.select(seat.host)
        guard saveProfiles(), saveHotSeats() else {
            hotSeats = previousSeats; profiles = previousProfiles
            _ = saveProfiles()
            return false
        }
        reloadPlayerData()
        return true
    }

    private func startHotSeat() {
        guard let roster = hotSeatRoster, roster.canStart else { return }
        let continuing = roster.continues(hotSeat)
        if !continuing {
            if let error = hotSeatCapacityError { notice = error; rebuild(); return }
            guard hotSeats.start(roster: roster) != nil else {
                notice = hotSeats.newSessionError ?? L10n.text("Choose at least two players for Hot Seat.")
                rebuild()
                return
            }
        }
        guard saveHotSeats() else { rebuild(); return }
        // A continued session resumes from Home's Continue. A new session chooses its game on Play.
        leaveHotSeatPage(to: continuing ? .home : .play)
    }

    private func leaveHotSeatPage(to destination: Route = .home) {
        hotSeatRoster = nil
        pendingCheckpoint = nil
        reloadPlayerData()
        navigate(destination)
    }

    /// A saved level belongs to another session. Switching to that session lets it resume.
    private func resumeOtherSession() {
        guard let checkpoint = pendingCheckpoint else { return }
        if let scope = checkpoint.scope, scope.hasPrefix("hotseat.") {
            guard resumeSharedSeat(String(scope.dropFirst(8))) else {
                if notice.isEmpty { notice = L10n.text("That Hot Seat is no longer saved.") }
                rebuild(); return
            }
        } else {
            hotSeats.endSession()
            let owner = checkpoint.owner ?? MobileProfiles.defaultID
            guard profiles.players.contains(where: { $0.id == owner }) else {
                notice = L10n.text("That player is no longer saved."); rebuild(); return
            }
            profiles.select(owner)
            guard saveProfiles() else { rebuild(); return }
        }
        guard saveHotSeats() else { rebuild(); return }
        reloadPlayerData()
        pendingCheckpoint = checkpoint
        resumeSavedRun()
    }

    /// True when a saved level can resume in the session that is open now.
    func checkpointMatchesSession(_ checkpoint: MobileCheckpointEnvelope) -> Bool {
        guard checkpoint.scope == hotSeat?.scope else { return false }
        if let seat = hotSeat { return checkpoint.owner.map(seat.players.contains) ?? true }
        return checkpoint.owner.map { $0 == profiles.activeID } ?? (profiles.activeID == MobileProfiles.defaultID)
    }

    func otherSessionTitle(for checkpoint: MobileCheckpointEnvelope) -> String {
        checkpoint.scope == nil ? L10n.text("Resume solo run") : L10n.text("Resume Hot Seat run")
    }

    /// Players who were deleted leave the sessions they were in.
    func removeFromHotSeats(_ player: String) {
        hotSeats.removePlayer(player)
        hotSeatRoster = nil
        saveHotSeats()
    }
}
#endif
