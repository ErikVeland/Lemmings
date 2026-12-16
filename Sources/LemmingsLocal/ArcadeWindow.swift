#if os(macOS)
import AppKit
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit
import UniformTypeIdentifiers

@MainActor final class ArcadeWindow {
    static let shared = ArcadeWindow()
    let arcadeView = ArcadeView()
    var confirmSessionChange: ((@escaping () -> Void) -> Void)?
    var requestReturnToSolo: (() -> Void)?
    var prepareSession: (() -> NSWindow?)?
    var finishSession: (() -> Void)?
    var actionReplayContext: (() -> LeaderboardReplayContext?)?
    lazy var goldenPathMarkerFeed = HostedRankings.shared.endpoint.map {
        GoldenPathMarkerFeed(endpoint: $0, defaults: HostedRankings.shared.defaults)
    }
    private var resultStatsTask: Task<Void, Never>?
    private var nextResultStatsRefresh: TimeInterval = 0
    private var latestResultMarker: GoldenPathMarkerFeed.Snapshot = .unavailable
    private init() { arcadeView.onClose = { [weak self] in self?.close() } }
    static func captureScene(_ view: NSView) -> CGImage? {
        let size = CGSize(width: max(1, view.bounds.width), height: max(1, view.bounds.height))
        return ReplayFrameCapture.image(size: size) { ReplayFrameCapture.draw(view, in: CGRect(origin: .zero, size: size)) }
    }
    func close() { if arcadeView.mode == .hotSeat { finishSession?() }; arcadeView.finishCelebration(); arcadeView.affinityPopover?.close(); GameScreen.shared.dismiss(arcadeView) }
    private func present(owner: NSWindow? = nil) {
        arcadeView.needsDisplay = true
        GameScreen.shared.present(arcadeView, owner: owner)
    }
    func showResult(_ report: ArcadeReport, attemptScore: AttemptScore? = nil, hotSeatID: String? = nil,
                    owner: NSWindow? = nil, retry: @escaping () -> Void,
                    next: @escaping () -> Void, replay: ((Bool) -> Void)?, storedReplay: ((URL, String) -> Void)? = nil, continueTitle: String = L10n.text("Next level"), background: CGImage? = nil, rewardVolume: Double = 0,
                    rewardVolumeProvider: (() -> Double)? = nil,
                    continueHandlesHandover: Bool = false, keepsTurn: Bool = false, skip: (() -> Void)? = nil,
                    prepareSkip: (() throws -> Void)? = nil,
                    later: (() -> Void)? = nil, hints: (() -> Void)? = nil,
                    status: String? = nil, sideAction: (String, () -> Void)? = nil,
                    menuTitle: String? = nil, menu: (() -> Void)? = nil) {
        arcadeView.rewardVolume = rewardVolume
        arcadeView.rewardVolumeProvider = rewardVolumeProvider
        arcadeView.mode = .result; arcadeView.report = report; arcadeView.level = report.run.level
        arcadeView.resultAttemptScore = attemptScore
        arcadeView.assisted = report.run.assisted; arcadeView.board = .fastestAllSaved; arcadeView.trolleyBoard = .fastestAllSaved
        arcadeView.boardScope = .level
        arcadeView.continueTitle = continueTitle; arcadeView.background = background
        arcadeView.resultStatus = status
        arcadeView.continueHandlesHandover = continueHandlesHandover
        arcadeView.resultKeepsTurn = keepsTurn
        arcadeView.onRetry = { [weak self] in self?.close(); retry() }
        arcadeView.onContinue = { [weak self] in
            if !keepsTurn { self?.close() }
            next()
        }
        arcadeView.onPrepareSkip = prepareSkip
        arcadeView.onSkip = skip.map { skip in { [weak self] in self?.close(); skip() } }
        arcadeView.onLater = later.map { action in { [weak self] in self?.close(); action() } }
        arcadeView.onHints = hints
        arcadeView.resultSideAction = sideAction
        arcadeView.resultMenuTitle = menuTitle
        arcadeView.onMenu = menu.map { action in
            { [weak self] in
                if !keepsTurn { self?.close() }
                action()
            }
        }
        arcadeView.onReplay = replay
        arcadeView.onStoredReplay = storedReplay
        let route = LearningJourneyLibrary.journey.flatMap { journey in
            GoldenPathRoute(manifestRevision: journey.version, entries: journey.lessons.map(\.entry),
                            rulesRevision: "classic-dos-v1")
        }
        let position = route.map {
            Self.scopedResultPosition(route: $0, profileID: report.run.profileID, hotSeatID: hotSeatID)
        }
        let marker = currentResultMarker
        arcadeView.resultProgress = resultProgress(position: position, hotSeat: hotSeatID != nil, marker: marker)
        Task { [weak self] in
            guard let self else { return }
            await refreshResultStats()
            guard arcadeView.report?.run.id == report.run.id, GameScreen.shared.contains(arcadeView) else { return }
            let updated = resultProgress(position: position, hotSeat: hotSeatID != nil, marker: currentResultMarker)
            if arcadeView.resultProgress != updated { arcadeView.resultProgress = updated }
        }
        arcadeView.announceEarnedRewards()
        present(owner: owner)
        if arcadeView.mode == .result { arcadeView.startCelebration() }
        GameCenterScores.shared.onChange = { [weak self] in self?.arcadeView.needsDisplay = true }
    }
    static func scopedResultPosition(route: GoldenPathRoute, profileID: String, hotSeatID: String?,
                                     defaults: UserDefaults = .standard) -> GoldenPathPosition {
        route.position(for: GameProgressPreferences.learning(profileID: profileID, sessionID: hotSeatID, defaults: defaults))
    }

    private var currentResultMarker: GoldenPathMarkerFeed.Snapshot {
        let cached = goldenPathMarkerFeed?.cached
        if case let .current(marker) = latestResultMarker, cached == marker { return latestResultMarker }
        return cached.map(GoldenPathMarkerFeed.Snapshot.cached) ?? .unavailable
    }

    private func resultProgress(position: GoldenPathPosition?, hotSeat: Bool,
                                marker: GoldenPathMarkerFeed.Snapshot) -> MobileResultProgress {
        .init(cleared: position, marker: marker, hotSeat: hotSeat,
              counters: .init(local: AnonymousTelemetry.shared.localSavedTotal, global: arcadeView.worldwideSaved))
    }

    private func refreshResultStats() async {
        if let work = resultStatsTask { await work.value; return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextResultStatsRefresh,
              ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" else { return }
        nextResultStatsRefresh = now + 60
        let work = Task { [weak self] in
            guard let self else { return }
            defer { resultStatsTask = nil }
            async let marker: GoldenPathMarkerFeed.Snapshot? = goldenPathMarkerFeed?.refresh()
            async let total = try? AnonymousTelemetry.shared.publicSavedTotal()
            let (updated, worldwide) = await (marker, total)
            if let updated { latestResultMarker = updated }
            if let worldwide, arcadeView.worldwideSaved != worldwide { arcadeView.worldwideSaved = worldwide }
        }
        resultStatsTask = work
        await work.value
    }

    func showRecords(level: ArcadeLevel?, owner: NSWindow? = nil, background: CGImage? = nil,
                     levels: [ArcadeLevel] = [], assisted: Bool = false) {
        arcadeView.background = background
        arcadeView.mode = .records; arcadeView.report = nil
        arcadeView.level = level ?? ArcadeStore.shared.records.runs.last?.level
        arcadeView.recordLevels = levels.isEmpty ? RecordLevelNavigation.savedLevels(current: arcadeView.level) : levels
        arcadeView.assisted = assisted; arcadeView.board = .fastestAllSaved; arcadeView.trolleyBoard = .fastestAllSaved
        arcadeView.boardScope = .level
        arcadeView.onLater = nil; arcadeView.onHints = nil; arcadeView.onStoredReplay = nil
        arcadeView.onRetry = nil; arcadeView.onContinue = nil; arcadeView.onSkip = nil; arcadeView.onReplay = nil
        present(owner: owner)
    }
    /// Home's Leaderboards opens straight onto the World ranking.
    func showLeaderboards(owner: NSWindow? = nil, background: CGImage? = nil) {
        arcadeView.background = background
        arcadeView.mode = .records; arcadeView.report = nil; arcadeView.assisted = false
        arcadeView.onLater = nil; arcadeView.onHints = nil; arcadeView.onStoredReplay = nil
        arcadeView.onRetry = nil; arcadeView.onContinue = nil; arcadeView.onSkip = nil; arcadeView.onReplay = nil
        arcadeView.openWorldwideBoard()
        present(owner: owner)
    }
    func showSession(owner: NSWindow? = nil, fresh: Bool = false) {
        let show = { [weak self] in self?.presentSession(owner: owner, fresh: fresh) }
        if let confirmSessionChange { confirmSessionChange { show() } }
        else { show() }
    }
    private func presentSession(owner: NSWindow?, fresh: Bool) {
        let owner = prepareSession?() ?? owner
        arcadeView.sessionReturnMode = nil
        arcadeView.report = nil; arcadeView.onLater = nil; arcadeView.onHints = nil; arcadeView.onStoredReplay = nil
        arcadeView.onRetry = nil; arcadeView.onContinue = nil; arcadeView.onSkip = nil
        arcadeView.prepareSessionRoster(fresh: fresh)
        arcadeView.mode = .hotSeat
        present(owner: owner)
    }
    func showSavedSessions(owner: NSWindow?) {
        let store = ArcadeStore.shared
        let active = store.libraryHotSeats.first { $0.id == store.hotSeatID }
        let sessions = [active].compactMap { $0 } + store.savedHotSeats
        let page = GameMenuPage(title: L10n.text("Saved Hot Seats"))
        let carousel = LevelCoverFlowView(frame: page.body.bounds)
        carousel.autoresizingMask = [.width, .height]
        page.body.addSubview(carousel)
        let resume = page.addPrimaryAction(L10n.text("Resume")) { [weak self, weak page, weak carousel] in
            guard let self, let page, let id = carousel?.selectedItem?.id else { return }
            guard store === ArcadeStore.shared, store.resumeHotSeat(id: id) else {
                GameScreen.shared.message(L10n.text("Session not resumed"), detail: store.storageError ?? L10n.text("This session is no longer available."))
                return
            }
            GameScreen.shared.dismiss(page)
            self.finishSession?()
            self.arcadeView.needsDisplay = true
        }
        resume.isEnabled = !sessions.isEmpty
        if store.newSessionError != nil {
            let host = store.records.activeProfileID
            page.addSecondaryAction(L10n.text("Export progress") + " · " + store.records.activeProfile.initials) {
                Task {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.json]
                    panel.nameFieldStringValue = "Hot Seat progress.json"
                    guard let file = await GameScreen.shared.chooseSave(panel),
                          store === ArcadeStore.shared, store.records.activeProfileID == host else { return }
                    do {
                        let data = try store.exportHotSeatProgress()
                        try await Task.detached { try data.write(to: file, options: .atomic) }.value
                    } catch {
                        GameScreen.shared.message(L10n.text("Cannot export progress"), detail: error.localizedDescription)
                    }
                }
            }
        } else {
            page.addSecondaryAction(L10n.text("New Hot Seat")) { [weak self, weak page] in
                if let page { GameScreen.shared.dismiss(page) }
                self?.showSession(owner: owner, fresh: true)
            }
        }
        carousel.configure(items: sessions.map { saved in
            let count = store.savedGoldenPathClearCount(saved)
            let turn = store.records.profile(saved.turn ?? saved.host)?.initials ?? L10n.text("LEM")
            let label = L10n.text("Next turn: \(turn)")
            let date = saved.savedAt.map { $0.formatted(date: .abbreviated, time: .shortened) }
            let detail = [SavedGoldenPathProgress.caption(count), date].compactMap { $0 }.joined(separator: "\n")
            return LevelCoverFlowItem(id: saved.id,
                title: saved.players.compactMap { store.records.profile($0)?.initials }.joined(separator: " + "),
                subtitle: saved.id == store.hotSeatID ? L10n.text("This Hot Seat") + "  " + label : label,
                detail: detail)
        }, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        carousel.onStart = { [weak resume] _ in resume?.performClick(nil) }
        page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
        GameScreen.shared.present(page, owner: owner, focus: carousel)
    }
    func showProfiles(canSwitch: Bool, owner: NSWindow? = nil, beforeSwitch: @escaping () throws -> Void, afterSwitch: @escaping () -> Void, background: CGImage? = nil) {
        arcadeView.background = background
        arcadeView.highlightedAwards = []; arcadeView.focusedNewAward = nil
        arcadeView.mode = .profiles; arcadeView.canSwitch = canSwitch; arcadeView.profilesReturnToHotSeat = false
        arcadeView.beforeSwitch = beforeSwitch; arcadeView.afterSwitch = afterSwitch
        arcadeView.selectProfile(ArcadeStore.shared.records.activeProfile)
        present(owner: owner)
    }
}

/// Results lead with the rescue. Records and details are separate game pages.
@MainActor final class ArcadeView: NSView, GameDialogCustomNavigation, GameLoadingIntroHost {
    var loadingIntroBackdrop: GameLoadingIntroBackdrop? { didSet { needsDisplay = true } }
    enum Mode { case result, resultReview, profiles, records, awards, details, goals, career, hotSeat, achievement, earnedRewards }
    var worldwideSaved: Int? { didSet { needsDisplay = true } }
    enum BoardScope { case level, career, worldwide }
    var mode = Mode.records {
        didSet {
            if !changingPage { pageHistory.removeAll() }
            if mode != oldValue { keyboardButton = nil }
        }
    }
    private struct PageVisit {
        let mode: Mode
        let scope: BoardScope
        let focus: Int?
    }
    private var pageHistory: [PageVisit] = []
    private var changingPage = false
    var report: ArcadeReport? {
        didSet {
            finishCelebration()
            resultAttemptScore = nil
            highlightedAwards = []; focusedNewAward = nil; featuredAwardIndex = 0; careerPage = 0
            achievementDetails = []; achievementDetailIndex = 0
            // Focus is an index into buttons rebuilt per layout; a new result starts on its primary action.
            keyboardButton = nil
            celebration = report.map { TrolleyCelebration(report: $0, history: ArcadeStore.shared.records.trolley) }
        }
    }
    var resultAttemptScore: AttemptScore?
    var earnedRewardPage = 0
    private var announcedRewardRuns: Set<UUID> = []
    var celebratesNewRewards = false
    var savedEarnedRewards: [ResultAwards.EarnedReward] {
        guard let report, let celebration, ArcadeStore.shared.storageError == nil,
              ArcadeStore.shared.records.runs.contains(where: { $0.id == report.run.id })
                || ArcadeStore.shared.records.trolley.attempts.contains(where: { $0.id == report.run.id }) else { return [] }
        return ResultAwards.earnedRewards(report: report, celebration: celebration)
    }
    func announceEarnedRewards() {
        celebratesNewRewards = report.map { report in
            !savedEarnedRewards.isEmpty && announcedRewardRuns.insert(report.run.id).inserted
        } ?? false
    }
    var celebration: TrolleyCelebration?
    var celebrationTask: Task<Void, Never>?
    var celebrationGeneration = UUID()
    let rewardChimes = ResultChimes()
    var rewardVolume: Double = 0
    var rewardVolumeProvider: (() -> Double)?
    var celebrationFocusObservers: [NSObjectProtocol] = []
    var onReadySound: (() -> Void)?
    var revealedStars = 3
    var stampedStar: Int?
    var glowingPerks: Set<EarnedPerk.Kind> = []
    var perkGlowAmount: CGFloat = 0
    var perkGlowTask: Task<Void, Never>?
    var featuredAwardIndex = 0
    var careerPage = 0
    var boardScope = BoardScope.level
    var usesGameCenter = false
    var hostedCategory = HostedCategory.stars
    var hostedPage = 0
    var level: ArcadeLevel?
    var recordLevels: [ArcadeLevel] = []
    var assisted = false
    var board = ArcadeBoard.fastestAllSaved
    var trolleyBoard = TrolleyBoard.fastestAllSaved
    var awardGroup = TrolleyAchievementGroup.rescue
    var awardPage = 0
    var highlightedAwards: Set<TrolleyAchievement> = []
    var focusedNewAward: TrolleyAchievement?
    var affinityPopover: NSPopover?
    var achievementDetails: [(title: String, detail: String)] = []
    var achievementDetailIndex = 0
    var achievementHints: [(label: String, rect: CGRect, title: String, detail: String)] = []
    var awardsPerPage: Int { 4 }
    var awardPageCount: Int {
        let count = level?.conditions == nil ? careerAwards.count
            : (awardGroup == .rescue ? careerAwards.count : 0) + offeredAwards.count
        return max(1, (count + awardsPerPage - 1) / awardsPerPage)
    }
    var careerAwards: [ArcadeLevelAchievement] {
        let earned = ArcadeStore.shared.records.careerAchievements(profileID: player.id)
        // A completed hands-free clear establishes that this challenge is possible.
        return ArcadeLevelAchievement.allCases.filter { $0 != .noSkills || earned.contains($0) }
    }
    var offeredAwards: [TrolleyAchievement] {
        let earned = Set(ArcadeStore.shared.records.trolley.attempts.filter { $0.run.profileID == player.id }.flatMap(\.achievements))
        return TrolleyAchievement.allCases.filter { $0.group == awardGroup && ($0.isOffered || earned.contains($0)) }
    }
    var sessionReturnMode: Mode?
    private struct NewSession {
        let previousID: String?
        let host: String
        var players: [String]
        var policy: ArcadeStore.TurnPolicy
    }
    private var newSession: NewSession?
    var canSwitch = true
    var beforeSwitch: (() throws -> Void)?
    var afterSwitch: (() -> Void)?
    var onRetry: (() -> Void)?
    var onContinue: (() -> Void)?
    /// Set by a campaign or Learning journey when this failed level can take a skip.
    var onSkip: (() -> Void)?
    var onPrepareSkip: (() throws -> Void)?
    var onLater: (() -> Void)?
    var onHints: (() -> Void)?
    var onReplay: ((Bool) -> Void)?
    var onStoredReplay: ((URL, String) -> Void)?
    var onClose: (() -> Void)?
    var resultMenuTitle: String?
    var resultSideAction: (String, () -> Void)?
    var onMenu: (() -> Void)?
    var continueTitle = L10n.text("Next level")
    var resultStatus: String?
    var resultProgress: MobileResultProgress? { didSet { if oldValue != resultProgress { needsDisplay = true } } }
    private var resultTypographySource: MacInterfaceRenderer?
    private var resultTypography: GameMenuTypography?
    var resultProgressTypography: GameMenuTypography? {
        let source = font
        if resultTypographySource !== source {
            resultTypographySource = source
            resultTypography = source.map { GameMenuTypography(interface: $0.interface) }
        }
        return resultTypography
    }
    var continueHandlesHandover = false
    var resultKeepsTurn = false
    var cleared: Bool { report?.run.qualifies == true }
    var nextSessionPlayer: ArcadeProfile? { resultKeepsTurn ? nil : ArcadeStore.shared.nextSessionProfile(after: player.id) }
    /// Every level hands over after a clear too. At first fail keeps the winner in.
    var passesTurnOnClear: Bool { ArcadeStore.shared.turnPolicy == .everyLevel }
    var handsOverAfterClear: ArcadeProfile? { passesTurnOnClear ? nextSessionPlayer : nil }
    /// A win keeps the seat: retrying is how a player improves their own score.
    /// A loss gives it up, so retrying hands the Mac to the next player.
    var retryOwner: ArcadeProfile? { cleared ? player : nextSessionPlayer }
    var primaryResultTitle: String {
        if cleared { return handsOverAfterClear.map { "\(continueTitle): \($0.initials)" } ?? continueTitle }
        return nextSessionPlayer.map { L10n.text("Retry as \($0.initials)") } ?? L10n.text("Try again")
    }
    func showHandover(_ next: ArcadeProfile, owner: NSWindow?) {
        guard let owner else { return }
        let page = GameMenuPage(title: L10n.text("\(next.initials)'s turn"), subtitle: L10n.text("PASS THE CONTROLS"))
        page.controllerBackButton.isHidden = true
        page.setDetail(L10n.text("Get settled. The game waits until you choose Ready."))
        page.addPrimaryAction(L10n.text("Ready, \(next.initials)")) { [weak self, weak page] in
            guard let page, GameScreen.shared.contains(page) else { return }
            GameScreen.shared.dismiss(page)
            self?.onReadySound?()
        }
        GameScreen.shared.present(page, owner: owner)
    }
    func retryAsNextProfile() {
        guard let next = nextSessionPlayer else { return }
        let owner = window
        guard ArcadeStore.shared.passSessionTurn(after: player.id) else { needsDisplay = true; return }
        onRetry?()
        showHandover(next, owner: owner)
    }
    func continueAsNextProfile() {
        let next = handsOverAfterClear, owner = window
        let handlesHandover = continueHandlesHandover
        if next != nil, !ArcadeStore.shared.passSessionTurn(after: player.id) { needsDisplay = true; return }
        onContinue?()
        if let next, !handlesHandover { showHandover(next, owner: owner) }
    }
    /// The attempt owner's skips, when this failed campaign level can take one.
    var availableSkips: Int {
        guard !cleared, onSkip != nil else { return 0 }
        return ArcadeStore.shared.records.levelSkips(profileID: player.id).available
    }
    var offersSkip: Bool { !cleared && onSkip != nil }
    var canSpendSkip: Bool {
        offersSkip && availableSkips > 0 && ArcadeStore.shared.profilesAreWritable
            && ArcadeStore.shared.storageError == nil
            && report.map { !ArcadeStore.shared.records.hasSkipped($0.run.level, profileID: player.id) } == true
    }
    var skipTitle: String { nextSessionPlayer.map { _ in L10n.text("Skip as \(player.initials) (\(availableSkips))") } ?? L10n.text("Skip level (\(availableSkips))") }
    /// The owner pays. In Hot Seat a skip passes the turn, as a loss does.
    func skipLevel() {
        guard canSpendSkip, let level = report?.run.level else { return }
        let next = nextSessionPlayer, owner = window
        if next != nil, !(ArcadeStore.shared.profilesAreWritable && ArcadeStore.shared.storageError == nil) { needsDisplay = true; return }
        guard ArcadeStore.shared.spendLevelSkip(on: level, profileID: player.id) else { needsDisplay = true; return }
        do { try onPrepareSkip?() }
        catch {
            let returned = ArcadeStore.shared.returnLevelSkip(on: level, profileID: player.id)
            resultStatus = returned ? error.localizedDescription
                : (ArcadeStore.shared.storageError ?? error.localizedDescription)
            needsDisplay = true
            return
        }
        if next != nil { _ = ArcadeStore.shared.passSessionTurn(after: player.id) }
        onSkip?()
        if let next, !continueHandlesHandover { showHandover(next, owner: owner) }
    }
    func performDefaultResultAction() { if cleared { continueAsNextProfile() } else if nextSessionPlayer != nil { retryAsNextProfile() } else { onRetry?() } }
    private(set) var selectedProfileID: String?
    private(set) var initials = L10n.text("LEM")
    private(set) var portrait = 0
    private var replaceInitials = true
    private var artwork: ClassicMacArtwork?
    private var fontRevision = GameResources.revision
    private var selectedFont: MacInterfaceRenderer?
    var font: MacInterfaceRenderer? {
        get { fontRevision == GameResources.revision ? (selectedFont ?? GameMenuArtwork.renderer()) : GameMenuArtwork.renderer() }
        set { fontRevision = GameResources.revision; selectedFont = newValue }
    }
    var background: CGImage?
    private var portraits: [Int: NSImage] = [:]
    private var buttons: [(String, CGRect, () -> Void)] = []
    private var disabledButtons: [(String, CGRect)] = []
    private let accessibleElements = GameAccessibleElements()
    private var accessibleText: [(String, CGRect)] = []
    private var primaryButtonIndex: Int?
    private var keyboardButton: Int?
    func registerAchievementTarget(_ title: String, rect: CGRect, action: @escaping () -> Void) {
        buttons.append((title, rect, action))
    }
    func registerAchievementText(_ value: String, rect: CGRect) {
        accessibleText.append((value, rect))
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        let pageScale = scale, pageOffset = offset
        func mapped(_ rect: CGRect) -> CGRect { CGRect(x: pageOffset.x + rect.minX * pageScale, y: pageOffset.y + rect.minY * pageScale, width: rect.width * pageScale, height: rect.height * pageScale) }
        var result: [Any] = accessibleText.enumerated().map { index, item in
            accessibleElements.element(id: "text-\(index)", owner: self, label: item.0, frame: mapped(item.1))
        }
        result += buttons.enumerated().map { index, item in
            var name = item.0
            if name.hasPrefix("player-"), !name.hasPrefix("player-new"), let profile = ArcadeStore.shared.records.profile(String(name.dropFirst(7))) { name = L10n.text("Select player \(profile.initials)") }
            if name.hasPrefix("portrait-"), let index = Int(name.dropFirst(9)), ArcadeProfile.portraitNames.indices.contains(index) { name = L10n.text("Portrait: \(ArcadeProfile.portraitNames[index])") }
            let element = accessibleElements.element(id: "button-\(index)", owner: self, label: name, frame: mapped(item.1), press: item.2)
            element.setAccessibilityHelp(achievementHints.first { $0.label == item.0 }?.detail)
            element.onFocus = { [weak self] in self?.keyboardButton = index; self?.needsDisplay = true }
            return element
        }
        result += disabledButtons.enumerated().map { index, item in
            let element = accessibleElements.element(id: "disabled-button-\(index)", owner: self, label: item.0, frame: mapped(item.1))
            element.setAccessibilityRole(.button); element.setAccessibilityEnabled(false)
            return element
        }
        if mode == .profiles {
            let field = accessibleElements.element(id: "initials", owner: self, label: L10n.text("Player initials"), frame: mapped(initialsRect))
            field.setAccessibilityRole(.textField)
            field.readValue = { [weak self] in self?.initials ?? "" }
            field.writeValue = { [weak self] value in
                self?.initials = String(value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(3))
                self?.replaceInitials = false; self?.keyboardButton = nil; self?.saveEdits(); self?.needsDisplay = true
            }
            result.insert(field, at: 0)
        }
        return result
    }
    var hover: String?
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        useArtwork(GameArtworkResources.originalArtwork)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    func useArtwork(_ artwork: ClassicMacArtwork?) {
        self.artwork = artwork
        font = artwork.flatMap(ClassicMacUserInterface.init(artwork:)).map(MacInterfaceRenderer.init(interface:))
        portraits.removeAll(); needsDisplay = true
    }
    func selectProfile(_ profile: ArcadeProfile) {
        selectedProfileID = profile.id; initials = profile.initials; portrait = profile.portrait
        replaceInitials = true; needsDisplay = true
    }
    private var scale: CGFloat { min(GamePageLayout.scale(in: bounds.size), bounds.height / pageContentHeight) }
    private var offset: CGPoint {
        CGPoint(x: (bounds.width - 1120 * scale) / 2,
                y: (bounds.height - max(720, pageContentHeight) * scale) / 2 + max(0, 720 - pageContentHeight) * scale)
    }
    override func draw(_ dirtyRect: NSRect) {
        if fontRevision != GameResources.revision { useArtwork(GameArtworkResources.originalArtwork) }
        NSColor.black.setFill(); bounds.fill(); buttons = []; disabledButtons = []; primaryButtonIndex = nil; accessibleText = []; achievementHints = []
        if let loadingIntroBackdrop {
            loadingIntroBackdrop.draw(in: bounds)
        } else if let background {
            let image = NSImage(cgImage: background, size: CGSize(width: background.width, height: background.height))
            let fit = max(bounds.width / image.size.width, bounds.height / image.size.height)
            let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
            image.draw(in: CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height),
                from: .zero, operation: .sourceOver, fraction: 0.6, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
        }
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform(); transform.translateX(by: offset.x, yBy: offset.y)
        transform.scale(by: scale); transform.concat()
        let panel = CGRect(x: 44, y: 20, width: 1032, height: pageContentHeight - 44)
        if loadingIntroBackdrop == nil {
            GameStyle.fill(panel, NSColor.black.withAlphaComponent(0.94))
            GameMenuFrame.draw(panel)
        }
        if mode == .result, report?.run.qualifies == true, let context = NSGraphicsContext.current?.cgContext {
            RescueCelebration.draw(in: panel.insetBy(dx: 3, dy: 3), amount: 1, context: context)
        }
        switch mode {
        case .result: drawResult()
        case .resultReview: drawResultReview()
        case .profiles: drawProfiles()
        case .hotSeat: drawSession()
        case .records: drawRecords()
        case .awards: drawAwards()
        case .details: drawDetails()
        case .goals: drawLevelGoals()
        case .career: drawCareerProgress()
        case .achievement: drawAchievementExplanation()
        case .earnedRewards: drawEarnedRewards()
        }
        if let error = ArcadeStore.shared.storageError {
            text(error, 64, pageContentHeight - (mode == .result ? 21 : 25), 814, height: 20)
            let rect = CGRect(x: 886, y: pageContentHeight - (mode == .result ? 26 : 32), width: 170, height: mode == .result ? 26 : 30)
            if ArcadeStore.shared.profilesAreWritable {
                button(L10n.text("Retry save"), rect) { [weak self] in
                    guard let self else { return }
                    if self.onFirstPlay != nil { self.performProfilePrimaryAction() }
                    else if self.mode == .profiles { self.saveEdits() }
                    else { ArcadeStore.shared.save() }
                    self.needsDisplay = true
                }
            } else {
                button(L10n.text("Fix records"), rect) { [weak self] in self?.fixRecords() }
            }
        } else if let notice = ArcadeStore.shared.storageNotice {
            text(notice, 64, pageContentHeight - (mode == .result ? 21 : 25), 980, height: 20)
        }
        setAccessibilityHelp(ArcadeStore.shared.storageError ?? ArcadeStore.shared.storageNotice)
        if keyboardButton == nil || !buttons.indices.contains(keyboardButton!) {
            keyboardButton = primaryButtonIndex ?? buttons.firstIndex(where: { $0.0.hasPrefix(L10n.text("Back")) || $0.0 == L10n.text("Close") }) ?? (buttons.isEmpty ? nil : 0)
        }
        if let keyboardButton, buttons.indices.contains(keyboardButton) {
            NSColor.systemYellow.setStroke()
            let outline = NSBezierPath(rect: buttons[keyboardButton].1.insetBy(dx: -2, dy: -2))
            outline.lineWidth = 2; outline.stroke()
        }
        drawAchievementHover()
        NSGraphicsContext.restoreGraphicsState()
    }
    func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
        alignment: NSTextAlignment = .left, height: CGFloat = 36, alpha: CGFloat = 1, palette: MacInterfaceRenderer.Palette = .blue) {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        accessibleText.append((value, rect))
        if let font { font.menuLine(value, in: rect, alignment: alignment, alpha: alpha, palette: palette) }
        else {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(alpha)
            GamePixelText.draw(value, in: rect, palette: palette)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    func rowText(_ value: String, x: CGFloat, width: CGFloat, row: CGRect,
                 alignment: NSTextAlignment = .left, palette: MacInterfaceRenderer.Palette = .blue) {
        let lineHeight = font?.height(face: .small, scale: 1) ?? 18
        text(value, x, row.midY - lineHeight / 2, width, alignment: alignment, height: lineHeight, palette: palette)
    }
    func title(_ value: String, x: CGFloat = 64, y: CGFloat, width: CGFloat = 992, height: CGFloat = 36) {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        accessibleText.append((value, rect))
        if let font {
            let scale = max(1, min(Int(height / 20), Int(width / max(1, font.width(of: MacInterfaceRenderer.menuText(value), face: .large, scale: 1)))))
            font.menuLine(value, in: rect, face: .large, scale: scale, palette: .green)
        } else { GamePixelText.draw(value, in: rect, palette: .green) }
    }
    func button(_ label: String, _ rect: CGRect, primary: Bool = false, selected: Bool = false,
        enabled: Bool = true, titleRuns: [GameFrontEnd.TextRun] = [], icon: GameFrontEnd.Action.Icon? = nil,
        action: @escaping () -> Void) {
        let chosen = enabled && (primary || selected || hover == label)
        GameStyle.fill(rect, chosen ? NSColor(calibratedRed: 0.06, green: 0.16, blue: 0.035, alpha: 1) : NSColor(calibratedWhite: 0.025, alpha: 1))
        (chosen ? NSColor(calibratedRed: 0.48, green: 0.80, blue: 0.24, alpha: 1) : NSColor(calibratedWhite: 0.29, alpha: 1)).setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
        border.lineWidth = enabled && (primary || selected) ? 2 : 1
        border.stroke()
        if selected {
            GameStyle.fill(CGRect(x: rect.minX + 8, y: rect.maxY - 6, width: rect.width - 16, height: 3), GameStyle.accent)
        }
        if primary && enabled {
            GameStyle.accent.setFill()
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: rect.minX + 12, y: rect.midY - 6))
            arrow.line(to: CGPoint(x: rect.minX + 20, y: rect.midY))
            arrow.line(to: CGPoint(x: rect.minX + 12, y: rect.midY + 6))
            arrow.close(); arrow.fill()
        }
        let caption = CGRect(x: rect.minX + 12, y: rect.midY - 10, width: rect.width - 24, height: 20)
        if icon == .favourite, let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.setAlpha(enabled ? 1 : 0.45)
            GameStarArt.draw(in: rect, earned: selected, context: context)
            context.restoreGState()
        } else if let font, !titleRuns.isEmpty, let context = NSGraphicsContext.current?.cgContext {
            GameSemanticText.draw(titleRuns, in: caption, typography: GameMenuTypography(interface: font.interface),
                alpha: enabled ? 1 : 0.45, context: context)
        } else if let font {
            font.menuLine(label, in: caption, face: .small, alpha: enabled ? 1 : 0.45, palette: .blue)
        } else { GamePixelText.draw(label, in: caption) }
        if enabled {
            if primary { primaryButtonIndex = buttons.count }
            buttons.append((label, rect, action))
        } else if offersSkip && label == skipTitle { disabledButtons.append((label, rect)) }
    }
    func link(_ label: String, _ rect: CGRect, alpha: CGFloat = 1, alignment: NSTextAlignment = .center, palette: MacInterfaceRenderer.Palette = .blue, action: @escaping () -> Void) {
        text(label, rect.minX, rect.midY - 9, rect.width, alignment: alignment, alpha: hover == label ? 1 : alpha, palette: palette)
        if hover == label {
            NSColor(calibratedWhite: 0.6, alpha: 1).setFill()
            CGRect(x: rect.minX + 8, y: rect.maxY - 3, width: rect.width - 16, height: 1).fill()
        }
        buttons.append((label, rect, action))
    }
    func rewindFilter(y: CGFloat = 212) {
        text(L10n.text("Rewinds"), 786, y - 21, 270, alignment: .center, alpha: 0.7)
        button(L10n.text("Unused"), CGRect(x: 786, y: y, width: 135, height: 44), selected: !assisted) { [weak self] in
            self?.assisted = false; self?.hostedPage = 0; self?.refreshHostedBoard(); self?.needsDisplay = true
        }
        button(L10n.text("Used"), CGRect(x: 921, y: y, width: 135, height: 44), selected: assisted) { [weak self] in
            self?.assisted = true; self?.hostedPage = 0; self?.refreshHostedBoard(); self?.needsDisplay = true
        }
    }
    func affinityLink(_ id: String, in rect: CGRect, forRun: Bool = true, alignment: NSTextAlignment = .center) {
        let affinity = TrolleyAnalyser.archetype(id)
        link(affinity.name, rect, alpha: 0.8, alignment: alignment) { [weak self] in
            self?.showAffinity(id, at: rect, forRun: forRun)
        }
    }
    func showAffinity(_ id: String, at rect: CGRect, forRun: Bool = true) {
        guard window != nil else { return }
        affinityPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.appearance = NSAppearance(named: .darkAqua)
        let controller = NSViewController()
        controller.view = AffinityPopoverView(affinity: TrolleyAnalyser.archetype(id), font: font, forRun: forRun)
        popover.contentViewController = controller
        popover.contentSize = controller.view.frame.size
        affinityPopover = popover
        let anchor = CGRect(x: offset.x + rect.minX * scale, y: offset.y + rect.minY * scale,
                            width: rect.width * scale, height: rect.height * scale)
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }
    var player: ArcadeProfile {
        let records = ArcadeStore.shared.records
        return records.profile(report?.run.profileID ?? records.activeProfileID) ?? records.activeProfile
    }
    func header(_ heading: String, subtitle: String? = nil) {
        title(heading, x: 96, y: 48, width: 928, height: 40)
        text(subtitle ?? level?.game ?? L10n.text("Ultimate Lemmings"), 96, 106, 928, alignment: .center)
    }
    func page(_ next: Mode, scope: BoardScope? = nil) {
        guard next != mode else { return }
        pageHistory.append(PageVisit(mode: mode, scope: boardScope, focus: keyboardButton))
        if let scope { boardScope = scope }
        displayPage(next)
    }
    func returnToPage(_ previous: Mode) {
        if let index = pageHistory.lastIndex(where: { $0.mode == previous }) {
            let visit = pageHistory[index]
            pageHistory.removeSubrange(index...)
            restorePage(visit)
        } else {
            pageHistory.removeAll()
            displayPage(previous)
        }
    }
    private func restorePage(_ visit: PageVisit) {
        boardScope = visit.scope
        displayPage(visit.mode)
        keyboardButton = visit.focus
    }
    private func displayPage(_ next: Mode) {
        finishCelebration(); affinityPopover?.close()
        changingPage = true
        mode = next
        changingPage = false
        hover = nil; needsDisplay = true
    }
    var backTitle: String { pageHistory.last?.mode == .result ? L10n.text("Back to result") : L10n.text("Back") }
    func back() {
        if mode == .earnedRewards { returnFromEarnedRewards(); return }
        if mode == .result, let onMenu { onMenu(); return }
        if mode == .hotSeat {
            let owner = newSession == nil ? nil : window
            closeSession()
            if let owner { ArcadeWindow.shared.showSavedSessions(owner: owner) }
            return
        }
        if mode == .profiles { closeProfiles(); return }
        if let previous = pageHistory.popLast() { restorePage(previous); return }
        if mode != .result && mode != .profiles && report != nil { returnToPage(.result) }
        else { onClose?() }
    }
    func pageFooter() {
        button(backTitle, CGRect(x: 64, y: 634, width: 240, height: 48)) { [weak self] in self?.back() }
        if report == nil && mode == .records && boardScope == .level {
            let index = recordLevels.firstIndex { $0.boardID == level?.boardID }
            button(L10n.text("< Previous level"), CGRect(x: 544, y: 634, width: 244, height: 48), enabled: index.map { $0 > 0 } ?? false) { [weak self] in self?.changeLevel(-1) }
            button(L10n.text("Next level >"), CGRect(x: 812, y: 634, width: 244, height: 48), enabled: index.map { $0 + 1 < recordLevels.count } ?? false) { [weak self] in self?.changeLevel(1) }
        }
    }
    func tabs() {
        let items: [(Mode, String)] = [(.records, L10n.text("Leaderboards")), (.awards, L10n.text("Achievements")), (.details, L10n.text("Run details"))]
        let gap: CGFloat = 16
        let width = (1056 - 64 - gap * CGFloat(items.count - 1)) / CGFloat(items.count)
        for (index, item) in items.enumerated() {
            button(item.1, CGRect(x: 64 + CGFloat(index) * (width + gap), y: 141, width: width, height: 46), selected: mode == item.0) { [weak self] in self?.page(item.0) }
        }
    }
    private func drawResult() {
        guard let report else { page(.records); return }
        drawGameResult(report)
    }
    private var portraitUsesLix = GameArtworkSkin.lixEnabled
    func portraitImage(_ index: Int) -> NSImage? {
        if portraitUsesLix != GameArtworkSkin.lixEnabled { portraitUsesLix = GameArtworkSkin.lixEnabled; portraits.removeAll() }
        if let cached = portraits[index] { return cached }
        let poses: [ClassicLemmingPose] = [.walking, .climbing, .floating, .building, .bashing, .mining, .digging, .blocking]
        guard poses.indices.contains(index) else { return nil }
        if GameArtworkSkin.lixEnabled || artwork == nil,
           let frame = LixArtworkRenderer.shared.frame(pose: poses[index], animationFrame: 3, facingLeft: false) {
            portraits[index] = frame.image
            return frame.image
        }
        guard let frame = artwork?.lemming(pose: poses[index], left: false, tick: 3),
              let provider = CGDataProvider(data: frame.rgba as CFData),
              let cg = CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: frame.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: frame.width, height: frame.height))
        portraits[index] = image; return image
    }
    func drawPortrait(_ index: Int, in rect: CGRect) {
        guard let image = portraitImage(index) else {
            text(ArcadeProfile.portraitNames[max(0, min(7, index))], rect.minX, rect.midY - 10, rect.width); return
        }
        let scale = max(1, floor(min(rect.width / image.size.width, rect.height / image.size.height)))
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.none.rawValue])
    }
    enum FirstDestination { case play, guide, library }
    var onFirstPlay: (() -> Void)?
    var offersIntroduction = false
    private(set) var firstDestination: FirstDestination = .play
    private var editorOffset: CGFloat { onFirstPlay == nil ? 0 : -176 }
    private var initialsRect: CGRect { CGRect(x: 564 + editorOffset, y: 204, width: 430, height: 60) }
    var profilesReturnToHotSeat = false
    var isNewProfile: Bool { selectedProfileID == nil }
    /// A run in progress keeps its player. Other players can still be added, edited or removed.
    private var runInProgress: Bool { !canSwitch }
    /// Edits to an existing player save at once. A new player is saved by Add player.
    func saveEdits() {
        guard onFirstPlay == nil, let id = selectedProfileID, !initials.isEmpty else { return }
        ArcadeStore.shared.updateProfile(id, initials: initials, portrait: portrait)
        needsDisplay = true
    }
    func addNewProfile() {
        let store = ArcadeStore.shared
        guard isNewProfile, let added = store.addProfile(initials: initials, portrait: portrait, select: false) else { needsDisplay = true; return }
        if profilesReturnToHotSeat {
            if newSession != nil {
                newSession?.players.append(added.id)
            } else {
                if !store.hotSeatIsActive { store.prepareHotSeat() }
                if !store.sessionProfileIDs.contains(added.id) { store.toggleSessionProfile(added.id) }
            }
            profilesReturnToHotSeat = false
            returnToPage(.hotSeat); return
        }
        selectProfile(added)
    }
    func playAsSelected() {
        let store = ArcadeStore.shared
        guard canSwitch, let id = selectedProfileID, id != store.records.activeProfileID else { return }
        if store.hotSeatIsActive {
            let sessionID = store.hotSeatID
            GameScreen.shared.confirm(L10n.text("Switch player?"), detail: L10n.text("Your Hot Seat stays saved. Continue with this player's solo progress."),
                actionTitle: L10n.text("Play as \(initials)"), owner: window) { [weak self] in
                    guard let self, store === ArcadeStore.shared, store.hotSeatID == sessionID,
                          self.selectedProfileID == id else { return }
                    self.switchToSelectedProfile(id, store: store)
                }
        } else { switchToSelectedProfile(id, store: store) }
    }
    private func switchToSelectedProfile(_ id: String, store: ArcadeStore) {
        do { try beforeSwitch?() }
        catch { GameScreen.shared.message(L10n.text("Cannot switch player"), detail: error.localizedDescription); return }
        guard store.saveProfile(id: id, initials: initials.isEmpty ? store.records.profile(id)?.initials ?? L10n.text("LEM") : initials,
                                portrait: portrait, select: true) != nil else {
            GameScreen.shared.message(L10n.text("Cannot switch player"), detail: store.storageError ?? L10n.text("The player is no longer available."))
            return
        }
        afterSwitch?()
        onClose?()
    }
    var profilePrimaryTitle: String {
        if isNewProfile { return L10n.text("Add player") }
        if canSwitch, selectedProfileID != ArcadeStore.shared.records.activeProfileID { return L10n.text("Play as \(initials.isEmpty ? L10n.text("LEM") : initials)") }
        return L10n.text("Done")
    }
    func performProfilePrimaryAction(firstDestination: FirstDestination = .play) {
        if let onFirstPlay {
            let store = ArcadeStore.shared
            guard !initials.isEmpty, selectedProfileID == store.records.activeProfileID,
                  store.saveProfile(id: selectedProfileID, initials: initials, portrait: portrait, select: false) != nil else {
                needsDisplay = true
                return
            }
            self.firstDestination = firstDestination
            onFirstPlay()
            return
        }
        if isNewProfile { addNewProfile() }
        else if profilePrimaryTitle == L10n.text("Done") {
            guard ArcadeStore.shared.storageError == nil else { needsDisplay = true; return }
            closeProfiles()
        } else { playAsSelected() }
    }
    func closeProfiles() {
        guard onFirstPlay == nil else { return }
        if profilesReturnToHotSeat { profilesReturnToHotSeat = false; returnToPage(.hotSeat) } else { onClose?() }
    }
    func startNewProfile(returnToHotSeat: Bool = false) {
        guard ArcadeStore.shared.records.profiles.count < 8 else { return }
        profilesReturnToHotSeat = returnToHotSeat
        selectedProfileID = nil; initials = ""; portrait = ArcadeStore.shared.records.profiles.count % 8; replaceInitials = true
        page(.profiles)
    }
    func confirmDeleteSelectedProfile() {
        let store = ArcadeStore.shared
        guard let id = selectedProfileID, let profile = store.records.profile(id),
              store.canDeleteProfile(id, runInProgress: runInProgress) else { return }
        GameScreen.shared.confirm(L10n.text("Delete \(profile.initials)?"),
            detail: L10n.text("This removes \(profile.initials)'s progress, saved runs, scores and achievements. You cannot undo this."),
            actionTitle: L10n.text("Delete \(profile.initials)"), owner: window) { [weak self] in self?.deleteProfile(id) }
    }
    func deleteProfile(_ id: String) {
        let store = ArcadeStore.shared
        guard store.canDeleteProfile(id, runInProgress: runInProgress) else { return }
        let switching = id == store.records.activeProfileID
        if switching {
            do { try beforeSwitch?() }
            catch { GameScreen.shared.message(L10n.text("Cannot delete player"), detail: error.localizedDescription); return }
        }
        let deleted = store.deleteProfile(id, backgroundCleanup: true)
        if switching && deleted { afterSwitch?() }
        if deleted { selectProfile(store.records.activeProfile) }
        needsDisplay = true
    }
    func fixRecords() {
        let store = ArcadeStore.shared
        if store.reloadRecords() {
            if mode == .profiles { selectProfile(store.records.activeProfile) }
            afterSwitch?(); needsDisplay = true; return
        }
        GameScreen.shared.confirm(L10n.text("Records cannot be read"),
            detail: L10n.text("\((store.storageError ?? "")) Start new records to save again. The unreadable files stay in the records folder."),
            actionTitle: L10n.text("Start new records"), owner: window) { [weak self] in
                guard let self else { return }
                if store.startNewRecords() {
                    self.selectProfile(store.records.activeProfile)
                    self.afterSwitch?()
                } else { GameScreen.shared.message(L10n.text("Cannot start new records"), detail: store.storageError ?? "") }
                self.needsDisplay = true
            }
    }
    func openSession() {
        guard mode != .profiles || canSwitch || ArcadeStore.shared.hotSeatIsActive else { return }
        if ArcadeWindow.shared.prepareSession != nil { ArcadeWindow.shared.showSession(owner: window); return }
        prepareSessionRoster(fresh: false); sessionReturnMode = mode; page(.hotSeat)
    }
    func prepareSessionRoster(fresh: Bool) {
        let store = ArcadeStore.shared
        keyboardButton = nil
        newSession = nil
        guard fresh else { store.prepareHotSeat(); return }
        let host = store.records.activeProfileID
        let guest = store.records.profiles.first { $0.id != host }
        let players = store.hotSeatIsActive ? store.sessionProfileIDs : [host] + (guest.map { [$0.id] } ?? [])
        newSession = NewSession(previousID: store.hotSeatID, host: host, players: players, policy: store.turnPolicy)
    }
    func closeSession() {
        newSession = nil
        if let previous = sessionReturnMode { returnToPage(previous) } else { onClose?() }
    }
    private func chooseSessionGame() {
        let store = ArcadeStore.shared
        if let draft = newSession {
            guard draft.previousID == store.hotSeatID, draft.host == store.records.activeProfileID,
                  store.startNewHotSeat(players: draft.players, policy: draft.policy) else {
                GameScreen.shared.message(L10n.text("Cannot start Hot Seat"), detail: store.storageError
                    ?? store.newSessionError ?? L10n.text("Choose at least two players, then try again."))
                return
            }
        }
        closeSession()
    }
    private func drawSession() {
        let store = ArcadeStore.shared
        let roster = newSession?.players ?? store.sessionProfileIDs
        let rule = newSession?.policy ?? store.turnPolicy
        header(newSession == nil ? L10n.text("Hot Seat") : L10n.text("New Hot Seat"), subtitle: L10n.text("TAKE TURNS ON THIS MAC"))
        let players = store.records.profiles
        let slots = players.count + (players.count < 8 ? 1 : 0)
        for (index, profile) in players.enumerated() {
            let turn = roster.firstIndex(of: profile.id)
            let chosen = turn != nil
            let rect = CGRect(x: 64 + (index % 2) * 506, y: 150 + (index / 2) * 70, width: 486, height: 58)
            let host = profile.id == store.records.activeProfileID
            let status = (turn.map { L10n.text("  Turn \($0 + 1)") } ?? "") + (host ? "  " + L10n.text("Host") : "")
            let label = "\(index + 1). \(profile.initials)" + status
            let runs: [GameFrontEnd.TextRun] = [.init("\(index + 1). ", .blue), .init(profile.initials, .green),
                .init(status, .blue)]
            button(label, rect, selected: chosen, titleRuns: runs) { [weak self] in self?.changeSessionPlayer(profile.id) }
        }
        let needsPlayer = players.count < 2
        if players.count < 8 {
            let index = players.count
            let rect = CGRect(x: 64 + (index % 2) * 506, y: 150 + (index / 2) * 70, width: 486, height: 58)
            button(L10n.text("+ New player"), rect, primary: needsPlayer) { [weak self] in self?.startNewProfile(returnToHotSeat: true) }
        }
        var y = 150 + CGFloat((slots + 1) / 2) * 70 + 16
        text(L10n.text("Pass the turn"), 64, y + 10, 300, palette: .green)
        for (index, policy) in ArcadeStore.TurnPolicy.allCases.enumerated() {
            button(policy.title, CGRect(x: 370 + CGFloat(index) * 348, y: y, width: 336, height: 44),
                   selected: rule == policy) { [weak self] in
                guard let self else { return }
                if newSession != nil { newSession?.policy = policy } else { store.turnPolicy = policy }
                needsDisplay = true
            }
        }
        y += 54
        button(store.hotSeatGhostsVisible ? L10n.text("Ghosts on") : L10n.text("Ghosts off"),
               CGRect(x: 64, y: y, width: 280, height: 44), selected: store.hotSeatGhostsVisible) { [weak self] in
            store.hotSeatGhostsVisible.toggle(); self?.needsDisplay = true
        }
        if y + 30 <= 620 { text(rule.detail, 370, y, 686, alpha: 0.8); y += 48 }
        if y + 30 <= 620 {
            if roster.count >= 2 {
                let name = store.records.profile(newSession?.host ?? store.playingProfileID)?.initials ?? L10n.text("LEM")
                if let font, let context = NSGraphicsContext.current?.cgContext {
                    let runs = GameSemanticText.named(L10n.text("Next turn: \(name)"), name: name)
                    GameSemanticText.draw(runs, in: CGRect(x: 64, y: y, width: 992, height: 36),
                        typography: GameMenuTypography(interface: font.interface), alignment: .left, context: context)
                    accessibleText.append((L10n.text("Next turn: \(name)"), CGRect(x: 64, y: y, width: 992, height: 36)))
                } else { text(L10n.text("Next turn: \(name)"), 64, y, 992) }
            } else if !needsPlayer {
                text(L10n.text("Choose a second player"), 64, y, 992, palette: .blue)
            }
        }
        if newSession != nil {
            button(L10n.text("Back"), CGRect(x: 64, y: 634, width: 220, height: 48)) { [weak self] in self?.back() }
            let names = roster.compactMap { store.records.profile($0)?.initials }.joined(separator: ", ")
            setAccessibilityLabel([L10n.text("New Hot Seat"), names, rule.detail].joined(separator: ". "))
        } else {
            button(L10n.text("Return to solo"), CGRect(x: 64, y: 634, width: 220, height: 48)) { [weak self] in self?.confirmReturnToSolo() }
            if store.hotSeatIsActive {
                button(L10n.text("New Hot Seat"), CGRect(x: 300, y: 634, width: 236, height: 48)) { [weak self] in self?.confirmNewHotSeat() }
            }
            if !store.savedHotSeats.isEmpty {
                button(L10n.text("Saved Hot Seats"), CGRect(x: 552, y: 634, width: 240, height: 48)) { [weak self] in
                    ArcadeWindow.shared.showSavedSessions(owner: self?.window)
                }
            }
            setAccessibilityLabel(L10n.text("Hot seat. \(store.sessionProfiles.map(\.initials).joined(separator: ", ")). Pass the turn \(store.turnPolicy.title). \(store.turnPolicy.detail) Number keys add or remove players. N adds a new player. Choose a game continues this shared campaign. New Hot Seat starts from the beginning."))
        }
        button(L10n.text("Choose a game"), CGRect(x: 808, y: 634, width: 248, height: 48), primary: !needsPlayer,
               enabled: roster.count >= 2) { [weak self] in self?.chooseSessionGame() }
    }
    func changeSessionPlayer(_ id: String) {
        let store = ArcadeStore.shared
        guard id != store.records.activeProfileID else { return }
        if var draft = newSession {
            if let index = draft.players.firstIndex(of: id) { draft.players.remove(at: index) }
            else { draft.players.append(id) }
            newSession = draft
            needsDisplay = true
            return
        }
        if store.hotSeatIsActive && store.sessionProfiles.count == 2 && store.sessionProfiles.contains(where: { $0.id == id }) {
            confirmReturnToSolo()
            return
        }
        store.toggleSessionProfile(id)
        needsDisplay = true
    }
    func confirmReturnToSolo() {
        if let requestReturnToSolo = ArcadeWindow.shared.requestReturnToSolo {
            requestReturnToSolo()
            return
        }
        GameScreen.shared.confirm(L10n.text("Leave Hot Seat?"), detail: L10n.text("Your shared campaign stays saved for later."),
            actionTitle: L10n.text("Return to solo"), owner: window) { [weak self] in
                ArcadeStore.shared.endHotSeat()
                self?.closeSession()
            }
    }
    func confirmNewHotSeat() {
        let store = ArcadeStore.shared
        let previousSession = store.hotSeatID
        GameScreen.shared.confirm(L10n.text("Start a new Hot Seat?"),
            detail: L10n.text("Start with these players. Your current Hot Seat will stay saved."),
            actionTitle: L10n.text("Start new Hot Seat"), owner: window) { [weak self] in
                guard store === ArcadeStore.shared, store.hotSeatID == previousSession,
                      store.startNewHotSeat() else {
                    GameScreen.shared.message(L10n.text("Cannot start Hot Seat"), detail: store.storageError
                        ?? store.newSessionError
                        ?? L10n.text("Choose at least two players, then try again."))
                    return
                }
                self?.closeSession()
            }
    }
    private func drawProfiles() {
        let store = ArcadeStore.shared
        let records = store.records
        if onFirstPlay != nil {
            header(L10n.text("Create profile"), subtitle: "")
            drawProfileEditor()
            button(L10n.text("Play"), CGRect(x: 400, y: 627, width: 320, height: 55), primary: true,
                   enabled: store.profilesAreWritable && !initials.isEmpty) { [weak self] in self?.performProfilePrimaryAction() }
            if offersIntroduction {
                let enabled = store.profilesAreWritable && !initials.isEmpty
                button(L10n.text("Guided play"), CGRect(x: 108, y: 627, width: 272, height: 55),
                       enabled: enabled) { [weak self] in self?.performProfilePrimaryAction(firstDestination: .guide) }
                button(L10n.text("Library"), CGRect(x: 740, y: 627, width: 272, height: 55),
                       enabled: enabled) { [weak self] in self?.performProfilePrimaryAction(firstDestination: .library) }
            }
            setAccessibilityLabel(L10n.text("Create profile"))
            return
        }
        header(L10n.text("Players"), subtitle: isNewProfile ? L10n.text("NEW PLAYER") : L10n.text("PLAYER SELECT"))
        for (index, profile) in records.profiles.enumerated() {
            let rect = CGRect(x: 64, y: 160 + index * 46, width: 264, height: 40)
            let selected = profile.id == selectedProfileID
            GameStyle.fill(rect, selected ? NSColor(calibratedWhite: 0.22, alpha: 1) : .clear)
            if selected { GameStyle.fill(CGRect(x: rect.minX, y: rect.maxY - 3, width: rect.width, height: 3), GameStyle.accent) }
            drawPortrait(profile.portrait, in: CGRect(x: 73, y: rect.minY + 3, width: 30, height: 34))
            rowText(profile.initials, x: 119, width: 94, row: rect, palette: .green)
            if profile.id == store.playingProfileID { rowText(L10n.text("Playing"), x: 216, width: 104, row: rect) }
            else if profile.id == records.activeProfileID { rowText(L10n.text("Host"), x: 216, width: 104, row: rect) }
            buttons.append(("player-" + profile.id, rect, { [weak self] in self?.selectProfile(profile) }))
        }
        if records.profiles.count < 8 {
            let rect = CGRect(x: 64, y: 160 + records.profiles.count * 46, width: 264, height: 40)
            if isNewProfile {
                GameStyle.fill(rect, NSColor(calibratedWhite: 0.22, alpha: 1))
                GameStyle.fill(CGRect(x: rect.minX, y: rect.maxY - 3, width: rect.width, height: 3), GameStyle.accent)
            }
            link(L10n.text("+ New player"), rect, palette: .blue) { [weak self] in
                self?.startNewProfile(returnToHotSeat: self?.profilesReturnToHotSeat ?? false)
            }
        }
        GameStyle.fill(CGRect(x: 364, y: 158, width: 1, height: 440), GameStyle.muted.withAlphaComponent(0.2))
        drawProfileEditor()
        button(L10n.text("Back"), CGRect(x: 64, y: 627, width: 200, height: 55)) { [weak self] in self?.closeProfiles() }
        if let id = selectedProfileID {
            button(L10n.text("Delete"), CGRect(x: 280, y: 627, width: 200, height: 55),
                   enabled: store.canDeleteProfile(id, runInProgress: runInProgress)) { [weak self] in self?.confirmDeleteSelectedProfile() }
        }
        if !profilesReturnToHotSeat {
            let sessionTitle = store.hotSeatIsActive ? L10n.text("Return to solo") : L10n.text("Hot Seat")
            button(sessionTitle, CGRect(x: 496, y: 627, width: 224, height: 55),
                   enabled: canSwitch || store.hotSeatIsActive) { [weak self] in
                if store.hotSeatIsActive { self?.confirmReturnToSolo() }
                else { self?.openSession() }
            }
        }
        button(profilePrimaryTitle, CGRect(x: 736, y: 627, width: 320, height: 55), primary: true,
               enabled: store.profilesAreWritable) { [weak self] in self?.performProfilePrimaryAction() }
        setAccessibilityLabel(L10n.text("Players. \(records.profiles.map(\.initials).joined(separator: ", ")). Type initials. Arrow keys choose a portrait. Changes save automatically. Enter: \(profilePrimaryTitle). Escape goes back."))
    }
    private func drawProfileEditor() {
        drawPortrait(portrait, in: CGRect(x: 417 + editorOffset, y: 153, width: 108, height: 136))
        text(L10n.text("INITIALS"), 564 + editorOffset, 167, 440)
        title(initials.padding(toLength: 3, withPad: "_", startingAt: 0), x: initialsRect.minX, y: initialsRect.minY, width: initialsRect.width, height: initialsRect.height)
        for index in 0..<8 {
            let rect = CGRect(x: CGFloat(418 + index % 4 * 160) + editorOffset, y: CGFloat(318 + index / 4 * 124), width: 144, height: 110)
            GameStyle.fill(rect, index == portrait ? NSColor(calibratedWhite: 0.22, alpha: 1) : NSColor.clear)
            if index == portrait { GameStyle.fill(CGRect(x: rect.minX, y: rect.maxY - 3, width: rect.width, height: 3), GameStyle.accent) }
            drawPortrait(index, in: CGRect(x: rect.midX - 30, y: rect.minY + 8, width: 60, height: 64))
            text(ArcadeProfile.portraitNames[index], rect.minX, rect.minY + 80, rect.width, alignment: .center)
            buttons.append(("portrait-\(index)", rect, { [weak self] in
                self?.portrait = index; self?.saveEdits(); self?.needsDisplay = true
            }))
        }
    }
    private func drawRecords() {
        if boardScope == .career { drawCareerBoard(); return }
        if boardScope == .worldwide { drawWorldwideBoard(); return }
        if let conditions = level?.conditions { drawTrolleyRecords(conditions); return }
        header(level?.title ?? L10n.text("Level records")); tabs()
        guard let level else {
            text(L10n.text("Your first rescue starts the story."), 64, 293, 992)
            text(L10n.text("Play a level to set a record."), 64, 346, 992)
            pageFooter(); return
        }
        let categories = ArcadeBoard.levelMetrics, index = categories.firstIndex(of: board) ?? 0
        button("‹", CGRect(x: 64, y: 212, width: 66, height: 44)) { [weak self] in
            self?.board = categories[(index + categories.count - 1) % categories.count]; self?.needsDisplay = true
        }
        text(board.title, 153, 218, 520)
        button("›", CGRect(x: 687, y: 212, width: 66, height: 44)) { [weak self] in
            self?.board = categories[(index + 1) % categories.count]; self?.needsDisplay = true
        }
        rewindFilter()
        text(L10n.text("PLAYER"), 113, 276, 295)
        text(L10n.text("RESCUED"), 493, 276, 240)
        text(L10n.text("SKILLS"), 793, 276, 95)
        text(L10n.text("TIME"), 918, 276, 140)
        let entries = ArcadeStore.shared.records.leaderboard(level: level, board: board, assisted: assisted)
        if entries.isEmpty {
            text(L10n.text("No records"), 64, 368, 992, alignment: .center)
        }
        for (index, run) in entries.prefix(5).enumerated() {
            let y = CGFloat(307 + index * 53)
            let current = run.profileID == player.id
            GameStyle.fill(CGRect(x: 64, y: y, width: 992, height: 47), current ? NSColor(calibratedWhite: 0.22, alpha: 1) : NSColor.clear)
            let row = CGRect(x: 64, y: y, width: 992, height: 47)
            rowText("\(index + 1)", x: 78, width: 40, row: row)
            let owner = ArcadeStore.shared.records.profile(run.profileID)
            drawPortrait(owner?.portrait ?? 0, in: CGRect(x: 132, y: y + 4, width: 32, height: 39))
            rowText(owner?.initials ?? "???", x: 187, width: 290, row: row, palette: .green)
            rowText("\(run.saved)", x: 493, width: 240, row: row)
            rowText("\(run.skillCount)", x: 800, width: 90, row: row)
            rowText(Self.time(run.seconds), x: 918, width: 132, row: row)
        }
        pageFooter()
        setAccessibilityLabel(L10n.text("\(level.title). \(board.title). Rewinds: \(assisted ? L10n.text("used") : L10n.text("unused")). W switches the rewind filter. \(entries.count) local records. Escape returns. A opens achievements. D opens run details."))
    }
    private func drawAwards() {
        if level?.conditions != nil { drawTrolleyAwards(); return }
        header(L10n.text("Achievements"), subtitle: L10n.text("All levels")); tabs()
        let earned = ArcadeStore.shared.records.careerAchievements(profileID: player.id)
        text(L10n.text("\(careerAwards.filter(earned.contains).count) / \(careerAwards.count) earned"), 64, 216, 768)
        drawAwardEntries(careerAwards.map { ($0.title, $0.detail, earned.contains($0)) })
        pageFooter()
        let summary = careerAwards.map {
            "\(earned.contains($0) ? L10n.text("Earned") : L10n.text("Locked")): \($0.title). \($0.detail)"
        }.joined(separator: " ")
        setAccessibilityLabel(L10n.text("Achievements across all levels. \(summary)"))
    }
    private func drawDetails() {
        if let conditions = level?.conditions { drawTrolleyDetails(conditions); return }
        header(level?.title ?? L10n.text("Run details")); tabs()
        guard let level else { pageFooter(); return }
        let records = ArcadeStore.shared.records
        let run = report?.run ?? records.runs.last { $0.level.boardID == level.boardID && $0.profileID == player.id && $0.assisted == assisted }
        let stats = records.stats(level: level, profileID: player.id, assisted: assisted)
        let best = records.leaderboard(level: level, board: .rescue, assisted: assisted).first
        text(L10n.text("This run"), 64, 221, 480, palette: .green)
        let rows: [(String, String)] = [(L10n.text("Rescued"), run.map { String($0.saved) } ?? "-"),
                    (L10n.text("Not rescued"), run.map { String($0.population - $0.saved) } ?? "-"),
                    (L10n.text("Skills used"), run.map { String($0.skillCount) } ?? "-"),
                    (L10n.text("Time"), run.map { Self.time($0.seconds) } ?? "-")]
        for (index, row) in rows.enumerated() {
            let y = CGFloat(270 + index * 34)
            text(row.0, 64, y, 245, palette: .green)
            text(row.1, 344, y, 248)
        }
        text(L10n.text("This level"), 654, 221, 402, palette: .green)
        let levelRows = [(L10n.text("Required"), String(level.required)),
                         (L10n.text("Best known"), best.map { String($0.saved) } ?? L10n.text("Unknown")),
                         (L10n.text("Attempts"), String(stats.attempts)), (L10n.text("Clears"), String(stats.clears))]
        for (index, row) in levelRows.enumerated() {
            let y = CGFloat(270 + index * 34)
            text(row.0, 654, y, 248, palette: .green)
            text(row.1, 910, y, 146, alignment: .right)
        }
        pageFooter()
    }
    private func changeLevel(_ direction: Int) {
        guard report == nil, mode == .records, boardScope == .level else { return }
        guard let index = recordLevels.firstIndex(where: { $0.boardID == level?.boardID }),
              recordLevels.indices.contains(index + direction) else { return }
        affinityPopover?.close(); affinityPopover = nil
        level = recordLevels[index + direction]
        keyboardButton = nil
        hostedPage = 0
        needsDisplay = true
    }
    static func time(_ seconds: Double) -> String { String(format: "%d:%05.2f", Int(seconds) / 60, seconds.truncatingRemainder(dividingBy: 60)) }
    private func localPoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale)
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        buttons.first { $0.1.contains(localPoint(event)) }?.2()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseMoved(with event: NSEvent) {
        let next = buttons.first { $0.1.contains(localPoint(event)) }?.0
        if next != hover { hover = next; needsDisplay = true }
        if next != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true; NSCursor.arrow.set() }
    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { super.keyDown(with: event); return }
        if mode == .result, event.charactersIgnoringModifiers?.lowercased() == "q", let onMenu {
            if !event.isARepeat { onMenu() }
            return
        }
        // Pages with their own arrow navigation keep it; Tab still moves button focus.
        let horizontal = [123, 124].contains(event.keyCode), vertical = [125, 126].contains(event.keyCode)
        let pageOwnsArrow = ([.awards, .career, .profiles].contains(mode) && horizontal)
            || (mode == .awards && level?.conditions != nil && vertical)
            || (mode == .records && report == nil && boardScope == .level && horizontal)
        if [48, 123, 124, 125, 126].contains(event.keyCode), !pageOwnsArrow, !buttons.isEmpty {
            let direction = event.keyCode == 48 ? (event.modifierFlags.contains(.shift) ? -1 : 1) : ([123, 126].contains(event.keyCode) ? -1 : 1)
            keyboardButton = ((keyboardButton ?? (direction > 0 ? -1 : 0)) + direction + buttons.count) % buttons.count
            let item = buttons[keyboardButton!]
            scrollToVisible(CGRect(x: offset.x + item.1.minX * scale, y: offset.y + item.1.minY * scale, width: item.1.width * scale, height: item.1.height * scale))
            if let element = accessibilityChildren()?.compactMap({ $0 as? GameAccessibleElement }).first(where: { $0.localFrame == CGRect(x: offset.x + item.1.minX * scale, y: offset.y + item.1.minY * scale, width: item.1.width * scale, height: item.1.height * scale) }) {
                NSAccessibility.post(element: element, notification: .focusedUIElementChanged)
            }
            needsDisplay = true; return
        }
        if [36, 76, 49].contains(event.keyCode), !event.isARepeat, let keyboardButton, buttons.indices.contains(keyboardButton) {
            buttons[keyboardButton].2(); return
        }

        if event.keyCode == 53, affinityPopover?.isShown == true { affinityPopover?.close(); return }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { super.keyDown(with: event); return }
        if event.isARepeat && [36, 76, 49, 53].contains(event.keyCode) { return }
        if event.keyCode == 53 { back(); return }
        let key = event.charactersIgnoringModifiers?.uppercased() ?? ""
        if mode == .earnedRewards {
            if [36, 76, 49].contains(event.keyCode), !event.isARepeat { advanceEarnedRewards() }
            return
        }
        if mode == .hotSeat {
            if [36, 76].contains(event.keyCode) {
                if (newSession?.players ?? ArcadeStore.shared.sessionProfileIDs).count >= 2 { chooseSessionGame() }
                else if ArcadeStore.shared.records.profiles.count < 2 { startNewProfile(returnToHotSeat: true) }
                return
            }
            if key == "N" { startNewProfile(returnToHotSeat: true); return }
            if let number = Int(key), (1...ArcadeStore.shared.records.profiles.count).contains(number) {
                changeSessionPlayer(ArcadeStore.shared.records.profiles[number - 1].id)
                needsDisplay = true
            }
            return
        }
        if mode == .profiles {
            if [36, 76].contains(event.keyCode) { performProfilePrimaryAction(); return }
            if event.keyCode == 123 || event.keyCode == 124 { portrait = (portrait + (event.keyCode == 123 ? 7 : 1)) % 8 }
            else if event.keyCode == 51 { if !initials.isEmpty { initials.removeLast() }; replaceInitials = false }
            else if !key.isEmpty, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                if replaceInitials { initials = ""; replaceInitials = false }
                initials = String((initials + key).prefix(3))
            } else { return }
            if onFirstPlay != nil { keyboardButton = nil }
            saveEdits(); needsDisplay = true; return
        }
        if mode == .awards, level?.conditions != nil {
            if let number = Int(key), (1...TrolleyAchievementGroup.allCases.count).contains(number) {
                awardGroup = TrolleyAchievementGroup.allCases[number - 1]; awardPage = 0; needsDisplay = true; return
            }
            if [125, 126].contains(event.keyCode) {
                let groups = TrolleyAchievementGroup.allCases, index = groups.firstIndex(of: awardGroup)!
                awardGroup = groups[(index + (event.keyCode == 126 ? groups.count - 1 : 1)) % groups.count]
                awardPage = 0; needsDisplay = true; return
            }
        }
        if mode == .awards && [123, 124].contains(event.keyCode) {
            awardPage = (awardPage + (event.keyCode == 123 ? awardPageCount - 1 : 1)) % awardPageCount
            needsDisplay = true; return
        }
        if mode == .career && [123, 124].contains(event.keyCode) {
            let count = max(1, ((celebration?.awards.filter { $0.after.goal > 1 }.count ?? 0) + 3) / 4)
            careerPage = (careerPage + (event.keyCode == 123 ? count - 1 : 1)) % count
            needsDisplay = true; return
        }
        if event.keyCode == 36 || event.keyCode == 76 || (event.keyCode == 49 && mode == .result) {
            if mode == .result { performDefaultResultAction() } else if report != nil { returnToPage(.result) }
            return
        }
        if let number = Int(key), (1...TrolleyBoard.levelMetrics.count).contains(number), level?.conditions != nil, boardScope == .level {
            trolleyBoard = TrolleyBoard.levelMetrics[number - 1]; needsDisplay = true; return
        }
        switch key {
        case "W": if mode == .records { assisted.toggle(); hostedPage = 0; refreshHostedBoard() }
        case "N": if mode == .result { retryAsNextProfile() }
        case "P": if mode == .result { openSession() }
        case "R": onRetry?()
        case "K": if mode == .result { skipLevel() }
        case "V": onReplay?(false)
        case "S": onReplay?(true)
        case "B": page(.records)
        case "A": if mode == .result { showNewAwards() } else { page(.awards) }
        case "D": page(.details)
        case "G": page(.goals)
        case "C": page(.career)
        case "1", "2", "3", "4": board = ArcadeBoard.levelMetrics[Int(key)! - 1]
        default:
            if event.keyCode == 123 { changeLevel(-1) }
            if event.keyCode == 124 { changeLevel(1) }
        }
        needsDisplay = true
    }
}
#endif
