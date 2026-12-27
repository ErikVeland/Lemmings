#if os(iOS) || os(tvOS) || os(visionOS)
import AVKit
@preconcurrency import GameKit
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

@MainActor final class MobileGameCenterTransport: GameCenterServiceTransport {
    weak var presenter: UIViewController?
    init(presenter: UIViewController) { self.presenter = presenter }
    var account: GameCenterAccount? { AppleGameCenterAuthentication.shared.account }
    func authenticate(completion: @escaping @MainActor (Result<GameCenterAccount, Error>) -> Void) {
        AppleGameCenterAuthentication.shared.authenticate(present: { [weak self] controller in
            self?.presenter?.present(controller, animated: true)
        }, completion: completion)
    }
    func submit(_ score: Int, boardID: String) async throws {
        try await GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [boardID])
    }
    func weeklyBoard(round: WeeklyRescue.Round, score: Int?, accountID: String) async throws -> WorldwideBoard {
        try await AppleWeeklyRescue.board(round: round, score: score, accountID: accountID)
    }
    func load(_ boardID: String) async throws -> WorldwideBoard {
        let boards = try await GKLeaderboard.loadLeaderboards(IDs: [boardID])
        guard let board = boards.first else { throw URLError(.resourceUnavailable) }
        let (personal, entries, count) = try await board.loadEntries(for: .global, timeScope: .allTime,
                                                                   range: NSRange(location: 1, length: 10))
        func entry(_ value: GKLeaderboard.Entry) -> WorldwideEntry {
            .init(rank: value.rank, name: value.player.displayName, score: value.score)
        }
        return .init(entries: entries.map(entry), personal: personal.map(entry), players: count)
    }
}

@MainActor final class MobileRankingsController {
    enum Provider { case community, gameCenter }
    var provider = Provider.community
    enum CountryScreen: Equatable { case players, board, chooser, privacy }
    var countryScreen = CountryScreen.players
    var countryReturnToPrivacy = false
    var countryInfoReturnToSettings = false
    var countryBoard: CountryRescueLeaderboard?
    var countryLoading = false
    var countryStatus = ""
    /// World ranks shared players; This device ranks local players.
    var world = true
    var category = HostedCategory.stars
    var conditions: TrolleyConditions?
    let community: HostedRankingsService
    let gameCenter: GameCenterService
    init(presenter: UIViewController, store: ArcadeStore) {
        community = HostedRankingsService(countSharing: { AnonymousTelemetry.shared.sharesCounts }, recordsStoreProvider: { store })
        gameCenter = GameCenterService(transport: MobileGameCenterTransport(presenter: presenter), recordsStoreProvider: { store })
    }
    func completed(_ profileID: String, history: TrolleyHistory) {
        community.completed(profileID: profileID)
        gameCenter.completed(profileID: profileID, history: history)
    }
}

extension MobileLibraryViewController {
    func mobileArcadeLevel(session: any MobileGameSession, summary: MobileLevelSummary, pack: String) -> ArcadeLevel {
        mobileArcadeLevel(record: MobileLevelRecord(session: session, summary: summary), pack: pack)
    }

    func mobileArcadeLevel(record: MobileLevelRecord, pack: String) -> ArcadeLevel {
        let parts = record.levelIdentifier.split(separator: "/", maxSplits: 3)
        let fanPackName: String?
        if record.levelIdentifier.hasPrefix("fan/"), parts.count == 4,
           let found = catalogue?.pack(id: String(parts[1])), case let .fan(file) = found.source {
            fanPackName = file.lastPathComponent
        } else {
            fanPackName = nil
        }
        return record.resolved(pack: pack, classicFanPackName: fanPackName,
            canonicalClassicConditions: mobileRankings.gameCenter.configuration?.levels.map(\.conditions) ?? [])
    }

    /// The result screen's level leaderboard. Nil when the level has no ranked conditions.
    func mobileLevelLeaderboard() -> (metric: String, lines: [String])? {
        let community = mobileRankings.community
        guard community.levelConditions != nil else { return nil }
        let category = community.levelCategory
        let rows = community.levelBoard?.entries.prefix(3).map { HostedLeaderboardText.row($0, category: category) } ?? []
        let leaders = HostedLeaderboardText.leaders(community.levelBoard, category: category)
        let lines = (leaders.map { [$0] } ?? []) + rows
        return (category.title, lines.isEmpty ? (community.levelStatus.isEmpty ? [] : [community.levelStatus]) : lines)
    }

    func rankingsPage(subtitle: String) -> GameFrontEnd.Page {
        let rankings = mobileRankings, community = rankings.community
        if rankings.countryScreen != .players { return rescueCountryPage() }
        let rows: [GameFrontEnd.Action]
        if rankings.world {
            let me = profiles.active.name
            rows = (community.board?.entries ?? []).enumerated().map { index, entry in
                let id = entry.runID.map { "rankReplay." + $0.uuidString } ?? "rankEntry.\(index)"
                return .init(id, HostedLeaderboardText.row(entry, category: rankings.category),
                    enabled: entry.runID != nil && entry.replay, selected: entry.name == me)
            }
        } else {
            rows = MobileCareerArt.localLeaderboardRows(records: arcadeStore.records, category: rankings.category, activeID: profiles.activeID)
        }
        var page = MobileCareerArt.leaderboards(world: rankings.world, category: rankings.category, rows: rows,
            busy: rankings.world && community.busy, status: rankings.world ? community.status : "",
            sharing: community.endpoint == nil ? nil : community.sharing(profiles.activeID),
            gameCenter: rankings.gameCenter.available,
            worldwide: SavedLemmingsCounter(local: AnonymousTelemetry.shared.localSavedTotal, global: worldwideSavedTotal).homeCaption)
        if AnonymousTelemetry.shared.sharingAvailable {
            page.footer.append(.init("rankCountry", L10n.text("Rescues by country")))
        }
        if communityPlaylists.available {
            page.footer.append(.init("communityPlaylists", L10n.text("Community Playlists")))
        }
        if rankings.gameCenter.weeklyRound() != nil {
            page.footer.append(.init("weeklyRescue", L10n.text("Weekly Rescue")))
        }
        return page
    }

    func handleRankings(_ id: String) -> Bool {
        let rankings = mobileRankings
        switch id {
        case "worldwide":
            rankings.countryScreen = .players
            rankings.countryReturnToPrivacy = false
            rankings.conditions = arcadeStore.records.runs.last { $0.profileID == profiles.activeID }?.level.conditions
            rankings.community.onChange = { [weak self] in if self?.route == .rankings { self?.rebuild() } }
            rankings.gameCenter.onChange = { [weak self] in if self?.route == .rankings { self?.rebuild() } }
            navigate(.rankings); refreshRankings()
        case "rankCountry", "countrySettings":
            rankings.countryReturnToPrivacy = id == "countrySettings"
            rankings.countryScreen = .board
            if route != .rankings { navigate(.rankings) } else { rebuild() }
            refreshRescueCountries()
        case "rankCountryChoose":
            guard AnonymousTelemetry.shared.sharesCounts else { return true }
            rankings.countryScreen = .chooser
            rebuild()
        case "rankCountryPrivacy", "countryPrivacySettings":
            guard AnonymousTelemetry.shared.sharingAvailable else { return true }
            rankings.countryInfoReturnToSettings = id == "countryPrivacySettings"
            rankings.countryScreen = .privacy
            if route != .rankings { navigate(.rankings) }
            else { scrollView.setContentOffset(.zero, animated: false); rebuild() }
        case "rankCountryRefresh":
            refreshRescueCountries()
        case "rankCountryBack":
            if rankings.countryScreen == .privacy {
                if rankings.countryInfoReturnToSettings {
                    rankings.countryScreen = .players
                    rankings.countryInfoReturnToSettings = false
                    navigate(.settingsGroup(.privacy))
                } else {
                    rankings.countryScreen = .board
                    scrollView.setContentOffset(.zero, animated: false)
                    rebuild()
                }
            } else if rankings.countryScreen == .chooser {
                rankings.countryScreen = .board; rebuild()
            } else if rankings.countryReturnToPrivacy {
                rankings.countryScreen = .players; rankings.countryReturnToPrivacy = false
                navigate(.settingsGroup(.privacy))
            } else {
                rankings.countryScreen = .players; rebuild()
            }
        case "rescueCountry.none":
            guard rankings.countryScreen == .chooser else { return true }
            AnonymousTelemetry.shared.setRescueCountry(nil)
            rankings.countryScreen = .board; rebuild()
        case "rankScope.world": rankings.world = true; refreshRankings(); rebuild()
        case "rankScope.local": rankings.world = false; rebuild()
        case "rankGameCenter": showGameCenterLeaderboards()
        case "rankShare":
            rankings.community.setSharing(!rankings.community.sharing(profiles.activeID), profile: profiles.activeID); rebuild()
        default:
            if id.hasPrefix("rescueCountry.") {
                let code = String(id.dropFirst("rescueCountry.".count))
                guard rankings.countryScreen == .chooser,
                      AnonymousTelemetry.shared.setRescueCountry(code) else { return true }
                rankings.countryScreen = .board; rebuild(); return true
            }
            if id.hasPrefix("rankCategory."), let category = HostedCategory(rawValue: String(id.dropFirst(13))) {
                rankings.category = category
                if rankings.world { refreshRankings() }
                rebuild(); return true
            }
            guard id.hasPrefix("rankReplay."), let runID = UUID(uuidString: String(id.dropFirst("rankReplay.".count))),
                  let entry = rankings.community.board?.entries.first(where: { $0.runID == runID && $0.replay }) else { return false }
            rankings.community.playback(entry) { [weak self] file, _ in
                guard let self else { return }
                do {
                    let preserved = FileManager.default.temporaryDirectory.appendingPathComponent("rank-replay-" + UUID().uuidString + ".mp4")
                    try FileManager.default.copyItem(at: file, to: preserved)
                    let player = AVPlayerViewController(); player.player = AVPlayer(url: preserved)
                    player.player?.isMuted = ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] == "muted"
                    self.present(player, animated: true) { player.player?.play() }
                } catch { self.notice = error.localizedDescription; self.rebuild() }
            }
        }
        return true
    }

    private func rescueCountryPage() -> GameFrontEnd.Page {
        let rankings = mobileRankings, telemetry = AnonymousTelemetry.shared
        let back = GameFrontEnd.Action("rankCountryBack", L10n.text("Back"), backNavigation: true)
        if rankings.countryScreen == .chooser {
            return MobileInformationArt.countryChooser(country: telemetry.rescueCountry,
                                                       prefix: "rescueCountry.", backID: back.id)
        }
        if rankings.countryScreen == .privacy {
            return MobileInformationArt.rescueSharingPrivacy(backID: back.id,
                                                             countryOnly: !rankings.countryInfoReturnToSettings)
        }
        let board = rankings.countryBoard
        let choice = telemetry.rescueCountry.map { RescueCountry.name($0) } ?? L10n.text("No country")
        var details = [L10n.text("Your country") + ": " + choice]
        var rows: [GameFrontEnd.Action] = []
        if let board {
            details += [L10n.text("Worldwide rescues") + ": " + board.saved.formatted(),
                        L10n.text("Country not specified") + ": " + board.unattributed.formatted(),
                        L10n.text("Small country totals grouped") + ": " + board.groupedSmallCountryRescues.formatted()]
            rows = board.ranked.map { rank, row in
                .init("rescueRank." + row.country,
                      "\(rank). \(RescueCountry.name(row.country))  \(row.saved.formatted())",
                      enabled: false, selected: row.country == telemetry.rescueCountry)
            }
            if rows.isEmpty { details.append(L10n.text("No country has reached 100 shared rescues yet.")) }
        } else {
            details.append(rankings.countryLoading ? L10n.text("Loading…") : rankings.countryStatus)
        }
        if !rankings.countryStatus.isEmpty, board != nil { details.append(rankings.countryStatus) }
        if !telemetry.sharesCounts { details.append(L10n.text("Enable optional count sharing in Privacy to take part.")) }
        var page = GameFrontEnd.Page(title: L10n.text("Rescues by country"),
            rows: rows, details: details,
            footer: [back,
                .init("rankCountryPrivacy", L10n.text("Privacy info")),
                .init("rankCountryRefresh", L10n.text("Refresh"), enabled: !rankings.countryLoading),
                .init("rankCountryChoose", L10n.text("Choose a country"), enabled: telemetry.sharesCounts)])
        page.backActionID = back.id
        return page
    }

    private func refreshRescueCountries() {
        let rankings = mobileRankings
        guard !rankings.countryLoading else { return }
        rankings.countryLoading = true
        rankings.countryStatus = ""
        rebuild()
        Task { [weak self] in
            guard let self else { return }
            do {
                rankings.countryBoard = try await AnonymousTelemetry.shared.publicCountryLeaderboard()
            } catch {
                rankings.countryStatus = L10n.text("Country leaderboard unavailable. Try again.")
            }
            rankings.countryLoading = false
            if self.route == .rankings && rankings.countryScreen == .board { self.rebuild() }
        }
    }

    func showRankedActionReplay(_ replay: LeaderboardActionReplay, title: String) {
        Task {
            do {
                let content = try loadMobileRankedContent(replay.conditions)
                let document: Data
                if let classic = content.session as? ClassicMobileSession {
                    let initial = classic.initialSimulation
                    document = try await Task.detached(priority: .userInitiated) {
                        try replay.classicReplay(initial: initial, title: title)
                    }.value
                } else {
                    document = try MobileActionReplayDocument.checked(replay, session: content.session)
                }
                guard let session = try content.session.makeReplaySession(document: document) else {
                    throw MobileSessionError.invalidCheckpoint
                }
                let store = MobileCheckpointStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("leaderboard-replay-" + UUID().uuidString))
                let player = MobileGameViewController(summary: content.summary, session: session, checkpointStore: store, restoredCheckpoint: nil,
                    settingsProfileID: settingsProfileID)
                player.modalPresentationStyle = .fullScreen
                present(player, animated: false)
            } catch { notice = error.localizedDescription; rebuild() }
        }
    }

    func refreshRankings() {
        mobileRankings.community.refresh(conditions: nil, category: mobileRankings.category, assisted: false)
    }

    /// Game Center keeps its own ranking screen. Sign in first when the player has not connected yet.
    func showGameCenterLeaderboards() {
        let rankings = mobileRankings
        guard let config = rankings.gameCenter.configuration, rankings.gameCenter.available else { return }
        rankings.gameCenter.connect(profileID: profiles.activeID, boardID: config.starsID,
                                    history: arcadeStore.records.trolley) { [weak self] in
            self?.presentGameCenterLeaderboards()
        }
    }

    private func presentGameCenterLeaderboards() {
        guard presentedViewController == nil else { return }
        let controller = GKGameCenterViewController(state: .leaderboards)
        controller.gameCenterDelegate = MobileGameCenterDismissal.shared
        present(controller, animated: true)
    }
}

@MainActor final class MobileGameCenterDismissal: NSObject, GKGameCenterControllerDelegate {
    static let shared = MobileGameCenterDismissal()
    nonisolated func gameCenterViewControllerDidFinish(_ controller: GKGameCenterViewController) {
        Task { @MainActor in controller.dismiss(animated: true) }
    }
}
#endif
