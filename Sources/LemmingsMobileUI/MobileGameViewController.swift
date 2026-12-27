#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsAudio
import NxlvKit
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsTVCore
import UIKit
import GameController
import os

@MainActor enum MobileGameExitAction {
    case library
    case menu
    case retry
    case next
    case easyPuzzles
    case anotherPuzzle
    case doneEasyPuzzles
    case returnFromJourneyBreak
}

/// Who is playing a shared Hot Seat attempt, and what each result can lead to.
struct MobileGameTurn {
    let scope: String
    let owner: String
    let ownerName: String
    let ownerPortrait: Int
    /// The result buttons for a win or a loss, each naming the player who acts next.
    let choices: (Bool) -> [(label: String, choice: MobileHotSeat.Choice)]
}

#if os(tvOS)
typealias MobileGameControllerBase = GCEventViewController
#else
typealias MobileGameControllerBase = UIViewController
#endif
@MainActor final class MobileGameOverlay: MobileMenuScrollView {
    var onVisibilityChanged: (() -> Void)?
    override var isHidden: Bool { didSet { if oldValue != isHidden { onVisibilityChanged?() } } }
}

@MainActor final class MobileGameViewController: MobileGameControllerBase, UIScrollViewDelegate {
    private static let performanceLog = OSLog(subsystem: "com.ultimatelemmings.game", category: .pointsOfInterest)
    lazy var inputAdapter = makeInputAdapter()
    override var canBecomeFirstResponder: Bool { true }
    var onExit: ((MobileGameExitAction) -> Void)?
    var onSaveProgressBeforeExit: ((MobileGameExitAction) throws -> Void)?
    let globalNavigation = MobileNavigationView()
    let settingsTabs = MobileSettingsTabsView()
    #if os(iOS)
    private var menuBackGesture: UIScreenEdgePanGestureRecognizer?
    #endif
    /// Called with the player who acts next, before the game leaves for a retry or the next level.
    var onHandover: ((String) -> Bool)?
    var soloOwnerID: String?
    var journeyContext = MobileCheckpointEnvelope.JourneyContext()
    var canDefer = false
    var onJourneyBreak: (() -> Void)?
    var journeyBreakSourcePage: GameFrontEnd.Page? {
        guard !transitionInFlight, !overlay.isHidden else { return nil }
        return overlayCanvas.page
    }
    var isEasyPuzzle = false
    var isJourneyBreak = false
    var isForumDaily = false
    var onForumIdentityNeeded: (() -> Bool)?
    var onForumChooseIdentity: (() -> Void)?
    var isWeeklyRescue = false
    var onWeeklyResult: (() -> Void)?
    var onWeeklyInvite: (() -> Void)?
    var canContinueEasyPuzzles: (() -> Bool)?
    var onSkipLevel: (() -> Bool)?
    var onSkipBalance: (() -> Int)?
    var onRefundSkip: (() -> Bool)?
    private var skipPending = false
    var onExtraSkillBalance: (() -> Int)?
    var onSpendExtraSkill: ((MobileExtraSkillChoice) -> Bool)?
    var onExtraSkillUse: (() -> ExtraSkillUse?)?
    var onResultRewards: (() -> [ResultAwards.EarnedReward])?
    var winDestination: MobileLevelDestination?
    var onResultProgress: (() -> MobileResultProgress)?
    var onRefreshResultProgress: (@MainActor () async -> MobileResultProgress?)?
    private var resultProgressTask: Task<Void, Never>?
    var onResultAchievements: (() -> [MobileResultAchievementsArt.Item])?
    private let achievementScroll = MobileMenuScrollView()
    private let achievementCanvas = MobileMenuCanvas()
    private var showsSplitResult = false
    var onResultRecord: (() -> GameFrontEnd.Page?)?
    var onResultAwards: (() -> (stars: Int, ornament: Bool))?
    /// This level's worldwide leaderboard: the metric title and its leader and top rows.
    var onLevelLeaderboard: (() -> (metric: String, lines: [String])?)?
    var onLevelLeaderboardMetric: (() -> Void)?
    var onOpenResultDetails: (() -> Void)?
    private var celebrationTask: Task<Void, Never>?
    var onRecordCompletion: ((MobileGameSnapshot) -> (details: [String], error: String?))?
    var onHints: (() -> Void)?
    var onHotSeatGhostsVisible: ((Bool) -> Void)?
    var onControlsHelp: (() -> Void)?
    private var completionActions: [(String, () -> Void)] = []
    private var completionTitle = ""
    private var completionDetails: [String] = []
    private var recordSaveError: String?
    private var achievementTask: Task<Void, Never>?
    private var achievementIndex = 0
    private var resultAchievements: [(title: String, detail: String)] {
        let rewards = onResultRewards?().map { (title: $0.title, detail: $0.reason) } ?? []
        let rewardTitles = Set(rewards.map(\.title))
        return rewards + completionDetails.compactMap { title in
            if rewardTitles.contains(title) { return nil }
            if let award = ArcadeLevelAchievement.allCases.first(where: { $0.title == title }) { return (title, award.detail) }
            if let award = TrolleyAchievement.allCases.first(where: { $0.title == title }) { return (title, ResultAwards.explanation(for: award)) }
            if let award = ClassicAchievement.catalog.first(where: { $0.title == title }) { return (title, award.detail) }
            if title == L10n.text("New rescue record") { return (title, L10n.text("Your best rescue count on this level.")) }
            if title == L10n.text("New skill record") { return (title, L10n.text("Your fewest skills used to complete this level.")) }
            if title == L10n.text("Level skip earned") { return (title, L10n.text("A level skip is now available for a later attempt.")) }
            if title == L10n.text("Bonus skill earned") { return (title, L10n.text("One extra use of an existing level skill is available for a later attempt.")) }
            return nil
        }
    }

    private var resultAchievementDetails: [(title: String, detail: String)] {
        let goals = onResultAchievements?().filter { $0.star != nil } ?? []
        return resultAchievements + goals.map { ($0.title, $0.detail) }
    }

    private func showResultAchievement() {
        let awards = resultAchievementDetails
        guard !awards.isEmpty else { return }
        achievementIndex %= awards.count
        let award = awards[achievementIndex]
        var actions: [(String, () -> Void)] = [(L10n.text("BACK"), { [weak self] in self?.returnToResult() })]
        if awards.count > 1 {
            actions.append((L10n.text("NEXT AWARD"), { [weak self] in
                guard let self else { return }
                self.achievementIndex = (self.achievementIndex + 1) % awards.count
                self.showResultAchievement()
            }))
        }
        showCustomOverlay(title: award.title, details: [award.detail], reading: true, actions: actions)
    }

    func refreshLevelLeaderboard() {
        guard !overlay.isHidden, overlayCanvas.page.rows.contains(where: { $0.id == "levelBoardMetric" }),
              let board = onLevelLeaderboard?() else { return }
        overlayCanvas.page = MobileCareerArt.resultDetails(footer: overlayCanvas.page.footer, board: board,
            attemptScore: session.snapshot.attemptScore)
        layoutOverlay()
    }

    private func showResultDetails() {
        var actions: [(String, () -> Void)] = [(L10n.text("Back"), { [weak self] in self?.returnToResult() })]
        if let record = onResultRecord?() {
            actions.append((L10n.text("Records"), { [weak self] in
                self?.showCustomOverlay(title: record.title, details: [record.subtitle] + record.details,
                    headings: Set(record.detailHeadings.map { $0 + 1 }),
                    actions: [(L10n.text("Back"), { [weak self] in self?.showResultDetails() })])
            }))
        }
        if let data = try? session.replayDocument() {
            actions.append((L10n.text("REVIEW"), { [weak self] in self?.showReplay(document: data) }))
            actions.append((L10n.text("SHARE MOVIE"), { [weak self] in self?.shareReplayMovie(document: data) }))
        }
        onOpenResultDetails?()
        showOverlay(title: L10n.text("Details"), actions: actions)
        let footer = actions.enumerated().map { GameFrontEnd.Action(String($0.offset), $0.element.0) }
        overlayCanvas.page = MobileCareerArt.resultDetails(footer: footer, board: onLevelLeaderboard?(),
            attemptScore: session.snapshot.attemptScore)
        layoutOverlay()
    }

    private func updateResultAchievements() {
        achievementTask?.cancel(); achievementTask = nil
        guard !showsSplitResult else { return }
        let awards = resultAchievementDetails
        guard !awards.isEmpty else { return }
        achievementIndex = 0
        overlayCanvas.actionHelp = ["resultAward": L10n.text("View awards from this attempt.")]
        overlayCanvas.page.rows = [.init("resultAward", L10n.text("Awards (\(awards.count))"))]
    }
    private var rewindHeld = false
    /// The tick where the current rewind began. Nil once play continues forward.
    private var rewindCueOrigin: Int?
    private var rewindStartedAt = 0.0
    private var nextHeldRewindAt = 0.0
    private var rewindQueue = MobileRewindQueue()
    private var rewindPressAcceleration = MobileRewindPressAcceleration()
    #if os(tvOS)
    private let rewindFrameLimit = 2 * 1_048_576
    #else
    private let rewindFrameLimit = 8 * 1_048_576
    #endif
    private var rewindFrames = MobileRewindFrameHistory<MobilePixelFrame>(maximumBytes: {
        #if os(tvOS)
        2 * 1_048_576
        #else
        8 * 1_048_576
        #endif
    }(), maximumFrames: 48)
    private let rewindFrameLease = RuntimePixelCacheLease()
    private var rewindFrameGeometry: (width: Int, height: Int, rect: MobileRect?)?
    private var rewindPresentationTask: Task<Void, Never>?
    var onCompleted: ((MobileGameSnapshot) -> Void)?

    let summary: MobileLevelSummary
    var gameSettings: MobileSettings
    let settingsProfileID: String
    private lazy var populationLimit = session.maximumHUDPopulation
    private lazy var clockLimitSeconds = session.maximumHUDSeconds
    let session: any MobileGameSession
    let checkpointStore: MobileCheckpointStore
    let runID: UUID
    var recordRunID: UUID { runID }
    var musicContext = MobileMusicContext()
    private let turn: MobileGameTurn?
    private let playerProfile: MobileProfile

    #if os(visionOS)
    var makeSpatialPlayfield: ((MobileSpatialGame) -> UIViewController)?
    private var spatialPlayfield: UIViewController?
    private var spatialMountID: UUID?
    private var spatialTerrainReady = false
    private var spatialFailed = false
    private var spatialReadinessTask: Task<Void, Never>?
    private let spatialPlayfieldPreference = "VisionSpatialPlayfield"
    private(set) var spatialRevision = 0
    var spatialCameraPoint: MobilePoint?
    private var spatialAssignmentGeneration = 0
    private lazy var hasSpatialTerrain = session.dioramaTerrain != nil

    var hasMountedSpatialPlayfield: Bool { spatialPlayfield != nil }

    func matchesSpatialMount(_ mountID: UUID) -> Bool { self.spatialMountID == mountID }

    var acceptsSpatialInput: Bool {
        spatialTerrainReady && spatialPlayfield != nil && viewIsVisible && !deskClockVisible && overlay.isHidden
            && lifecycle.isForeground && !lifecycle.isInterrupted && playState.canEdit
    }
    var spatialRunning: Bool { acceptsSpatialInput && !paused && !countdown.isActive }

    private func updateSpatialPlayfield() {
        let enabled = UserDefaults.standard.object(forKey: spatialPlayfieldPreference) as? Bool ?? true
        if !enabled || spatialFailed {
            removeSpatialPlayfield()
            return
        }
        // Start with the already-rendered flat game. Only mount RealityKit when
        // the player is in the level, never while constructing the Ready menu.
        if overlay.isHidden, spatialPlayfield == nil, let makeSpatialPlayfield, hasSpatialTerrain {
            let mountID = UUID()
            spatialMountID = mountID
            let renderer = makeSpatialPlayfield(MobileSpatialGame(self, mountID: mountID))
            spatialPlayfield = renderer
            addChild(renderer)
            renderer.view.frame = playfieldView.frame
            view.insertSubview(renderer.view, belowSubview: playfieldView)
            renderer.didMove(toParent: self)
        }
        applySpatialVisibility()
        if overlay.isHidden, !spatialTerrainReady, let mountID = spatialMountID {
            if spatialReadinessTask == nil {
                spatialReadinessTask = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                    guard let self, self.spatialMountID == mountID, !self.spatialTerrainReady else { return }
                    self.spatialFailed = true
                    self.removeSpatialPlayfield()
                }
            }
        } else {
            spatialReadinessTask?.cancel()
            spatialReadinessTask = nil
        }
    }

    private func applySpatialVisibility() {
        let showSpatial = spatialTerrainReady && spatialPlayfield != nil && overlay.isHidden
        // The pending renderer stays attached behind the opaque flat playfield,
        // but can't steal pointer events or accessibility focus.
        spatialPlayfield?.view.isHidden = !overlay.isHidden
        spatialPlayfield?.view.isUserInteractionEnabled = showSpatial
        spatialPlayfield?.view.accessibilityElementsHidden = !showSpatial
        playfieldView.isHidden = showSpatial
    }

    func spatialTerrainDidMount(_ mountID: UUID) {
        guard mountID == spatialMountID, spatialPlayfield != nil, !spatialTerrainReady else { return }
        spatialTerrainReady = true
        spatialReadinessTask?.cancel()
        spatialReadinessTask = nil
        playfieldView.cancelInteraction(clearHover: true)
        applySpatialVisibility()
    }

    private func removeSpatialPlayfield() {
        spatialReadinessTask?.cancel()
        spatialReadinessTask = nil
        spatialMountID = nil
        spatialTerrainReady = false
        if let renderer = spatialPlayfield {
            renderer.willMove(toParent: nil)
            renderer.view.removeFromSuperview()
            renderer.removeFromParent()
            spatialPlayfield = nil
        }
        playfieldView.isHidden = false
    }

    private func appendSpatialPresentationAction() {
        guard makeSpatialPlayfield != nil, hasSpatialTerrain else { return }
        let enabled = !spatialFailed && (UserDefaults.standard.object(forKey: spatialPlayfieldPreference) as? Bool ?? true)
        let index = overlayActions.count
        overlayActions.append { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(!enabled, forKey: spatialPlayfieldPreference)
            spatialFailed = false
            updateSpatialPlayfield()
            pausePlay(showControls: true)
        }
        overlayCanvas.page.footer.append(.init(String(index),
            enabled ? L10n.text("Flat playfield") : L10n.text("3D playfield")))
        overlayCanvas.page.footer[overlayCanvas.page.footer.count - 1].group = .preferences
    }

    func spatialTarget(_ id: Int) -> Bool {
        guard acceptsSpatialInput, !session.isReadOnly, !isChoosingToolDirection,
              let target = session.targetCandidates(for: selectedControl).first(where: { $0.id == id }) else { return false }
        guard target.assignment == .eligible else {
            showAssignmentRejection(session.assignmentRejection(control: selectedControl, to: id))
            return false
        }
        cancelSeek()
        let before = spatialAssignmentGeneration
        spatialReleasePointer()
        previewPoint = nil
        highlightedTarget = .init(id: target.id, point: target.point, state: target.assignment)
        performCommand(.assign)
        let assigned = before != spatialAssignmentGeneration
        if assigned { saveCheckpoint(reason: .periodic) }
        return assigned
    }

    func spatialTool(_ tool: MobileSpatialGame.PointerTool, at point: MobilePoint, held: Bool) {
        guard acceptsSpatialInput, !session.isReadOnly, !isChoosingToolDirection,
              let tribes = session as? Lemmings2MobileSession else { return }
        let location = playfieldView.gameViewport.viewPoint(fromLevel: point)
        switch tool {
        case .fan:
            if !fanMode { fanMode = true }
            updateFan(at: location, active: held)
        case .aim:
            fanMode = false
            updateL2Aim(at: location, held: held)
        case .machine:
            guard !held, tribes.interact(at: point) else { return }
            effects.update(session: session, viewport: playfieldView.gameViewport)
            saveCheckpoint(reason: .periodic)
        }
        renderCurrentFrame(force: true)
        updateHUD()
    }

    func spatialReleasePointer() {
        (session as? Lemmings2MobileSession)?.releasePointerInput()
        fanMode = false
    }

    func spatialCentre(at point: MobilePoint) {
        var viewport = playfieldView.gameViewport
        viewport.centre(on: point)
        playfieldView.stopAutomaticFitting()
        playfieldView.gameViewport = viewport
        spatialCameraPoint = point
    }
    #endif

    let playfieldView: MobilePlayfieldView
    let hud = MobileHUDView()
    private let touchLoupe = MobileTouchLoupe()
    private let inspectionHover = MobileLemmingInspectionHover()
    private var hoverInspection: LemmingInspection?
    private var hoverInspectionTick: Int?
    let overlayBackdrop = UIView()
    let overlay = MobileGameOverlay()
    let overlayCanvas = MobileMenuCanvas()
    var onOriginalMovies: (() -> Void)?
    private var overlayActions: [() -> Void] = []
    var refreshControllerPage: (() -> Void)?
    private var latestFrame: MobilePixelFrame?

    private var lastHUDLayout: MobileHUDLayout?
    private var hudArtworkSource: ClassicGraphicsSource?
    // A Classic session can decode the installed artwork when it checks these choices.
    private(set) lazy var graphicsChoices = session.availableGraphics
    enum TargetAction: CaseIterable { case previous, next, assign, shuffle, graphics }
    private(set) var targetActions = [TargetAction: UIAccessibilityCustomAction]()
    private struct AccessibilityActions: Equatable {
        let hasTargets: Bool
        let canShuffle: Bool
        let canChangeGraphics: Bool
        let assignmentID: Int?
        let control: Int
        let skill: String
        let language: String
    }
    private var accessibilityActions: AccessibilityActions?
    private struct AccessibilitySummary: Equatable {
        let language: String
        let count: Int
        let selectedIndex: Int?
        let skill: String
        let position: MobilePoint?
        let direction: Int?
    }
    private var accessibilitySummary: AccessibilitySummary?
    private var layoutSuspended = false
    var selectedControl: Int
    var lifecycle = MobileLifecycleState()
    private weak var owningScene: UIWindowScene?
    var clock: MobileTickClock
    private var resumeFramePending = false
    nonisolated(unsafe) private var displayLink: CADisplayLink?
    private var viewIsVisible = false
    private var displayUpdatesSuspended = false
    private(set) var deskClockVisible = false

    /// Keep the exact screen and Ready boundary underneath the clock. Returning never resumes play.
    func setDeskClockVisible(_ visible: Bool) {
        guard deskClockVisible != visible else { return }
        loadViewIfNeeded()
        deskClockVisible = visible
        // Replays and retained solutions can be presented above the live attempt.
        (presentedViewController as? MobileGameViewController)?.setDeskClockVisible(visible)
        if visible {
            if overlay.isHidden && presentedViewController == nil { pausePlay(showControls: true) }
            else { pausePlay(showControls: false) }
            inputAdapter.reset()
            resignFirstResponder()
            suspendAudio()
        }
        view.isUserInteractionEnabled = !visible
        view.accessibilityElementsHidden = visible
        updateDisplayLinkState()
    }
    var isDisplayLinkPaused: Bool { displayLink?.isPaused ?? true }
    private var framePacing = MobileFramePacing()
    private var appliedFrameRate = 0
    private var checkpointSaveTask: Task<Void, Never>?
    private var reportedCheckpointFailure: UUID?
    private var leaveRequestID = UUID()
    var playState = MobilePlayState()
    var paused: Bool { playState.isPaused }
    #if os(iOS) || os(visionOS)
    /// What the Desk Clock trigger sees. A paused Hot Seat turn counts as a handover.
    var deskClockScreen: DeskClockScreen {
        if session.isReadOnly { return .replay }
        guard paused else { return .level }
        return turn == nil ? .pause : .handover
    }
    #endif
    var speed = 1.0
    var fastSpeed = 2.0
    var controllerSpeedResetConsumed = false
    var inputSpeed = GameplaySpeed(legacyMultiplier: 3)
    var hintRequestID = UUID()
    var replayExportRequestID = UUID()
    var lastAssignmentControl: Int?
    var lastInputAssignment: MobileTargetSelection? {
        didSet {
            #if os(visionOS)
            if lastInputAssignment != nil { spatialAssignmentGeneration &+= 1 }
            #endif
        }
    }
    var previewPoint: MobilePoint? {
        didSet { if previewPoint == nil { focusedTargetID = nil } }
    }
    var focusedTargetID: Int?
    var previewInput: MobileTargetInput = .touch
    var hoverAimActive = false
    var highlightedTarget: MobileTargetSelection?
    var touchSelection: MobileTouchSelection?
    var browsingTouchSelection = false
    var fanMode = false
    var l2PrimaryHeld = false

    func updateL2Aim(at point: MobilePoint?, held: Bool) {
        guard !session.isReadOnly, let tribes = session as? Lemmings2MobileSession else { return }
        guard !fanMode, overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted,
              let point else { tribes.releasePointerInput(); return }
        tribes.setAim(at: playfieldView.gameViewport.levelPoint(fromView: point),
            held: held && playState.phase == .running)
    }

    func updateFan(at point: MobilePoint?, active: Bool) {
        guard let tribes = session as? Lemmings2MobileSession else { return }
        let aim = point ?? previewPoint ?? MobilePoint(x: playfieldView.bounds.midX, y: playfieldView.bounds.midY)
        tribes.setFan(at: playfieldView.gameViewport.levelPoint(fromView: aim), active: active)
    }
    private var lastRenderedTick = -1
    private var nextScenePresentation = 0.0
    private var simulationPresentationPending = false
    private var minimapFrame: MobilePixelFrame?
    private var minimapUpdatedAt = -Double.infinity
    private var lastMemoryObservation = -Double.infinity
    private var seekTask: Task<Void, Never>?
    private var seekOperation: MobileSeekOperation?
    private var seekGeneration = UUID()
    private var controllerScenePending = false
    var pollingController = false
    private var controllerRenderPending = false
    private var controllerHUDPending = false
    private var controllerCheckpointPending = false
    private var lastCheckpointTick = -1
    var isChoosingToolDirection: Bool { pendingL3Use != nil }
    #if os(tvOS)
    private var tvControllerBackPress = false
    var tvPointerPoint: CGPoint?
    let tvPointerView = MobileTVPointerView()
    var tvCameraMode = false
    var tvTargetLock = TVTargetLock()
    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if !solutionSelector.isHidden, solutionSelector.focusedIndex != nil { return [solutionSelector] }
        if !overlay.isHidden { return [overlayCanvas] }
        return isChoosingToolDirection ? [hud] : [playfieldView]
    }
    #endif
    private var pendingL3Use: (target: Int, control: Int, selection: MobileTargetSelection)? {
        didSet {
            #if os(tvOS)
            if isViewLoaded { updateTVInputRouting() }
            #endif
        }
    }
    private var selectionFade = SelectionFade<Int>()
    private var completionPresented = false
    private var lastPlayfieldFrame: CGRect?
    private let observers = MobileNotificationObserverBag()
    private let audio = MobileAudioSessionController()
    private var readyCuePending = false
    let effects = MobileEffects()
    private let nowPlaying = MobileNowPlayingView()
    var previouslyPlayed = false
    lazy var controlTips = GameplayControlTips(profileID: settingsProfileID, defaults: .standard, previouslyPlayed: previouslyPlayed)
    private var showingControlTip = false
    private let assignmentNotice = MobilePixelLabel()
    private var assignmentNoticeTask: Task<Void, Never>?
    private let replaySkillInfo = MobileReplaySkillView()
    private let replayMoves = MobileReplayMoveView()
    let solutionSelector = MobileSolutionSwitchView()
    private var solutionPanelContentFrame: CGRect?
    private var retainedSolution: MobileGameViewController?
    private weak var solutionGame: MobileGameViewController?
    private var solutionReturnReady = false
    var hasSolutionPair: Bool { retainedSolution != nil || solutionGame != nil }
    private var countdown = GameplayStartCountdown()
    private let countdownLabel = MobilePixelLabel()
    private var readyActionTitle: String {
        if session.isReadOnly { return L10n.text("PLAY") }
        if turn != nil { return L10n.text("READY") }
        return freshStart ? L10n.text("START") : L10n.text("Resume")
    }
    private let freshStart: Bool
    private var lastVisibleTimestamp: Double?

    init(
        summary: MobileLevelSummary,
        session: any MobileGameSession,
        checkpointStore: MobileCheckpointStore,
        restoredCheckpoint: MobileCheckpointEnvelope?,
        turn: MobileGameTurn? = nil,
        settingsProfileID: String = MobileProfiles.defaultID
    ) {
        self.settingsProfileID = settingsProfileID
        MobileSettings.activateProfile(settingsProfileID, in: .standard)
        freshStart = restoredCheckpoint == nil && !session.isReadOnly
        self.turn = turn
        let profiles = MobileStorage.standard(profile: "_players").load(MobileProfiles.self, name: "players") ?? MobileProfiles()
        playerProfile = profiles.players.first { $0.id == settingsProfileID } ?? profiles.active
        self.summary = summary
        self.session = session
        MobileLixArtwork.activate()
        MobileLixArtwork.install(on: session)
        self.checkpointStore = checkpointStore
        runID = restoredCheckpoint?.runID ?? UUID()
        selectedControl = min(
            max(0, restoredCheckpoint?.selectedControl ?? 0),
            max(0, session.snapshot.skills.count - 1)
        )
        clock = MobileTickClock(ticksPerSecond: session.ticksPerSecond)
        let settings = MobileSettings.load(from: .standard, profileID: settingsProfileID)
        gameSettings = settings
        fastSpeed = Double(settings.fastSpeed)
        inputSpeed = GameplaySpeed(legacyMultiplier: min(10, fastSpeed))
        inputSpeed.ridiculousEnabled = settings.classic.ridiculousSpeedEnabled
        inputSpeed.variableEnabled = settings.classic.variableSpeedEnabled
        inputSpeed.setCruise(fastSpeed)
        session.applySettings(settings.classic)
        let camera = restoredCheckpoint?.camera
        #if os(visionOS)
        spatialCameraPoint = camera?.spatialFocus ?? camera?.origin
        #endif
        let viewport = MobileViewport(
            levelSize: session.levelSize,
            viewSize: MobileSize(width: 1, height: 1),
            origin: camera?.origin ?? session.initialCameraOrigin,
            zoom: camera?.zoom,
            pixelAspect: session.engineIdentifier == "classic-dos" ? 1.2 : 1
        )
        playfieldView = MobilePlayfieldView(viewport: viewport, automaticallyFitsViewport: camera == nil, initialCameraFocus: session.entrancePoint)
        super.init(nibName: nil, bundle: nil)
        #if os(iOS) || os(visionOS)
        modalPresentationCapturesStatusBarAppearance = true
        #endif
    }

    required init?(coder: NSCoder) { nil }

    deinit { displayLink?.invalidate() }

    #if os(iOS) || os(visionOS)
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    #endif
    override var keyCommands: [UIKeyCommand]? { gameplayKeyCommands }

    override func viewDidLoad() {
        super.viewDidLoad()
        overlay.contentInsetAdjustmentBehavior = .never
        achievementScroll.contentInsetAdjustmentBehavior = .never
        overlay.onVisibilityChanged = { [weak self] in
            self?.overlayBackdrop.isHidden = self?.overlay.isHidden ?? true
            self?.updateDisplayLinkState()
            self?.globalNavigation.isHidden = self?.overlay.isHidden ?? true
            if self?.overlay.isHidden == true { self?.settingsTabs.isHidden = true }
            #if os(iOS)
            self?.menuBackGesture?.isEnabled = self?.overlay.isHidden == false
            #endif
            if let self, self.overlay.isHidden { self.clearSplitResult() }
            #if os(visionOS)
            self?.updateSpatialPlayfield()
            #endif
            #if os(tvOS)
            self?.updateTVInputRouting()
            #endif
        }
        #if os(tvOS)
        updateTVInputRouting()
        #endif
        view.backgroundColor = .black
        view.addSubview(playfieldView)
        view.addSubview(hud)
        view.addSubview(touchLoupe)
        view.addSubview(inspectionHover)
        view.addSubview(nowPlaying)
        assignmentNotice.palette = .warning
        assignmentNotice.numberOfLines = 3
        assignmentNotice.backgroundColor = UIColor.black.withAlphaComponent(0.85)
        assignmentNotice.isUserInteractionEnabled = false
        assignmentNotice.isHidden = true
        view.addSubview(assignmentNotice)
        view.addSubview(replaySkillInfo)
        countdownLabel.palette = .green
        countdownLabel.maximumScale = 6
        countdownLabel.face = .large
        countdownLabel.displayHeight = 80
        countdownLabel.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        countdownLabel.isHidden = true
        countdownLabel.isUserInteractionEnabled = false
        view.addSubview(countdownLabel)
        installTrackNoticeCallback()
        hud.playerName = turn?.ownerName ?? playerProfile.name
        hud.playerPortrait = MobileGameArt.portraits?.image(turn?.ownerPortrait ?? playerProfile.portrait)
        overlayCanvas.playerName = turn?.ownerName
        playfieldView.displaySettings = gameSettings.classic
        configureOverlay()
        view.addSubview(solutionSelector)
        view.addSubview(replayMoves)
        replayMoves.onMove = { [weak self] direction in self?.seekSolutionMove(direction, showPlayfield: true) }
        solutionSelector.onSelect = { [weak self] mode in self?.selectSolutionMode(mode) }
        solutionSelector.onToggleGhost = { [weak self] in self?.toggleGhostSolution() }
        hud.onRewindHold = { [weak self] held in self?.setRewindHeld(held) }
        hud.onStepBatch = { [weak self] action, count in self?.handleSteps(action, count: count) }
        hud.onSpeedHold = { [weak self] held, allowTap in self?.setSpeedInput(.mouse, held: held, allowTap: allowTap) }
        onHints = { [weak self] in self?.showHints() }
        onControlsHelp = { [weak self] in self?.showControlsHelp() }
        #if os(tvOS)
        tvPointerView.isUserInteractionEnabled = false
        view.addSubview(tvPointerView)
        #endif
        configureGameplay()
    }

    private func installTrackNoticeCallback() {
        MobileMusic.shared.onTrackChange = { [weak self] title, soundtrack in
            guard let self else { return }
            if self.overlayCanvas.page.pause != nil, !self.overlay.isHidden {
                var page = self.overlayCanvas.page
                let summary = self.pauseSummary()
                page.pause = summary
                page.details = MobilePauseArt.page(summary, actions: page.footer).details
                self.overlayCanvas.page = page
                self.layoutOverlay()
                return
            }
            guard !self.paused, !self.session.snapshot.isComplete, self.overlay.isHidden else { return }
            self.nowPlaying.show(title: title, soundtrack: soundtrack)
        }
    }

    private func configureGameplay() {
        hud.onHold = { [weak self] action in
            guard let self, self.overlay.isHidden, self.playState.canEdit,
                  self.lifecycle.isForeground, !self.lifecycle.isInterrupted else { return }
            if action == .endRun { self.handle(.endRun, endRunConfirmed: true) }
        }
        hud.onAction = { [weak self] action in self?.handle(action) }
        hud.onToolDirection = { [weak self] direction in self?.completeL3ToolDirection(direction) }
        hud.onRateDoubleTap = { [weak self] wasMaximum in
            self?.handle(.releaseRate(wasMaximum ? -99 : 99))
        }
        playfieldView.onTouchEffects = { [weak self] effects in self?.handle(effects) }
        playfieldView.canHoldSelection = { [weak self] point in
            guard let self, !self.session.isReadOnly, self.overlay.isHidden, self.playState.canEdit,
                  self.lifecycle.isForeground, !self.lifecycle.isInterrupted, !self.fanMode,
                  !self.session.snapshot.isComplete else { return false }
            return MobileTargetSelector.select(candidates: self.session.targetCandidates(for: self.selectedControl),
                touch: point, viewport: self.playfieldView.gameViewport, radius: 30, input: .touch) != nil
        }
        hud.onMinimap = { [weak self] point in self?.centreFromMap(point) }
        playfieldView.onViewportChanged = { [weak self] viewport in
            guard let self else { return }
            if let frame = self.minimapFrame, !self.pollingController {
                self.hud.updateMinimap(frame: frame, visible: viewport.visibleLevelRect, levelSize: self.session.levelSize)
            }
            self.renderCurrentFrame(force: true, presentationOnly: true)
        }
        audio.onEvent = { [weak self] event in
            switch event {
            case .interruptionBegan, .outputRouteLost:
                self?.applyLifecycle(.audioInterruptionBegan)
            case .interruptionEnded:
                self?.applyLifecycle(.audioInterruptionEnded)
            }
        }
        audio.prepare()
        observeSystemState()
        startDisplayLink()
        updatePerformanceBudget()
        updateHUD()
        renderCurrentFrame(force: true)
        showOverlay(
            title: summary.title,
            actions: [
                (readyActionTitle, { [weak self] in self?.resumePlay() }),
                (session.isReadOnly ? L10n.text("BACK") : L10n.text("LIBRARY"), { [weak self] in self?.leaveToLibrary() }),
            ]
        )

    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        reportCheckpointFailureIfNeeded()
        #if os(tvOS)
        updateTVInputRouting()
        #endif
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        #if os(tvOS)
        if presses.contains(where: { $0.type == .playPause }) {
            if !controllerUserInteractionEnabled { return }
            if GCController.controllers().contains(where: { $0.microGamepad?.buttonX.isPressed == true }) { return }
            if overlay.isHidden { handle(.pause) }
            else if overlayCanvas.page.pause != nil { resumeSelectedView() }
            return
        }
        if presses.contains(where: { $0.type == .menu }) {
            if !controllerUserInteractionEnabled {
                tvControllerBackPress = true
                return
            }
            // tvOS also delivers Circle as a native Back press. Gameplay polling owns it.
            if overlay.isHidden, GCController.controllers().contains(where: { $0.extendedGamepad?.buttonB.isPressed == true }) {
                tvControllerBackPress = true
                return
            }
            if GCController.controllers().contains(where: { $0.extendedGamepad?.buttonMenu.isPressed == true || $0.microGamepad?.buttonMenu.isPressed == true }) {
                tvControllerBackPress = true
                return
            }
            if solutionGame != nil { returnToSolutionGame(); return }
            if isChoosingToolDirection { completeL3ToolDirection(nil) }
            else if !overlay.isHidden { overlayCanvas.goBack() }
            else { pausePlay(showControls: true) }
            return
        }
        if overlay.isHidden && !isChoosingToolDirection && presses.allSatisfy({ $0.key == nil }) { return }
        #endif
        let handled = inputAdapter.began(presses)
        super.pressesBegan(presses.subtracting(handled), with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        #if os(tvOS)
        if tvControllerBackPress, presses.contains(where: { $0.type == .menu }) {
            tvControllerBackPress = false
            let remaining = presses.filter { $0.type != .menu }
            if !remaining.isEmpty { super.pressesEnded(remaining, with: event) }
            return
        }
        #endif
        let handled = inputAdapter.ended(presses)
        super.pressesEnded(presses.subtracting(handled), with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        #if os(tvOS)
        tvControllerBackPress = false
        // Game Controller owns gameplay buttons and their release events.
        if overlay.isHidden && !isChoosingToolDirection && presses.allSatisfy({ $0.key == nil }) { return }
        #endif
        _ = inputAdapter.ended(presses)
        inputAdapter.reset()
        super.pressesCancelled(presses, with: event)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewIsVisible = true
        synchronizeSceneActivity()
        installTrackNoticeCallback()
        startDisplayLink()
        updateDisplayLinkState()
        updatePerformanceBudget()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewIsVisible = false
        pausePlay(showControls: false)
        updateDisplayLinkState()
        suspendAudio()
        achievementTask?.cancel(); achievementTask = nil
        celebrationTask?.cancel(); celebrationTask = nil
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        synchronizeSceneActivity()
        let insets = MobileSystemRegions.contentInsets(in: view)
        let layout = hudLayout(insets: insets)
        let layoutChanged = lastHUDLayout != layout
#if DEBUG
        if layoutChanged {
            let mode = layout.portrait != nil ? "portrait-two-rows" : layout.panel != nil ? "desktop-panel" : "compact-grid"
            print(L10n.text("[MobileHUD] mode=\(mode) bounds=\(view.bounds) safeInsets=\(insets) controls=\(layout.interface.controlsFrame) reserved=\(layout.reservedRegions)"))
        }
#endif
        if let previous = lastHUDLayout, layoutChanged {
            hud.cancelHeldControls()
            if !layout.preservesPlayfieldInput(from: previous) {
                cancelPendingL3ToolDirection()
                playfieldView.cancelInteraction(clearHover: true)
                previewPoint = nil
                highlightedTarget = nil
                touchLoupe.isHidden = true
            }
        }
        lastHUDLayout = layout
        // A layout transition changes the viewport, never the session or its Ready boundary.
        if !layout.canPlay, !session.snapshot.isComplete {
            if !layoutSuspended, overlay.isHidden {
                layoutSuspended = true
                pausePlay(showControls: false)
                showOverlay(title: L10n.text("Paused"), actions: [(L10n.text("LIBRARY"), { [weak self] in self?.leaveToLibrary() })], pauseOverview: true)
            }
        } else if layoutSuspended {
            layoutSuspended = false
            pausePlay(showControls: true)
        }
        playfieldView.frame = Self.cgRect(layout.interface.playfieldFrame)
        #if os(visionOS)
        spatialPlayfield?.view.frame = playfieldView.frame
        #endif
        playfieldView.blockedInputFrames = layout.reservedRegions.map { playfieldView.convert(Self.cgRect($0.frame), from: view) }
        layoutSolutionSelector()
        layoutReplayMoves(layout: layout)
        countdownLabel.frame = CGRect(x: floor(playfieldView.frame.midX - 40), y: floor(playfieldView.frame.midY - 48), width: 80, height: 96)
        let replayTargets = MobileHUDRenderer.targets(layout: layout, snapshot: session.snapshot,
            selectedSkill: selectedControl, paused: paused, speed: inputSpeed.target,
            endRunArmed: false)
        replaySkillInfo.frame = MobileReplaySkillArt.frame(in: playfieldView.frame,
            below: playfieldView.frame.minY,
            avoiding: replayTargets.map(\.inputFrame) + layout.reservedRegions.map { Self.cgRect($0.frame) }
                + [hud.replayMapFrame ?? layout.minimapFrame].compactMap { $0 }
                + (replayMoves.isHidden ? [] : ReplayMoveArt.frames(in: replayMoves.frame))) ?? .zero
        var musicArea = playfieldView.frame
        if session.isReadOnly || hasSolutionPair {
            let top = min(musicArea.maxY, max(musicArea.minY, solutionSelector.isHidden ? musicArea.minY : solutionSelector.frame.maxY + 8))
            musicArea.size.height = musicArea.maxY - top
            musicArea.origin.y = top
        }
        if session.isReadOnly {
            musicArea.size.width = max(0, replaySkillInfo.frame.minX - musicArea.minX - 8)
        }
        nowPlaying.position(in: musicArea)
        let placeHUD = {
            self.hud.frame = self.view.bounds
            self.updateHUD(layout: layout)
        }
        if (layoutChanged || hud.frame != view.bounds), MobileSystemRegions.isFoldable(in: view) {
            UIView.performWithoutAnimation {
                placeHUD()
                hud.layoutIfNeeded()
            }
        } else {
            placeHUD()
        }
        layoutAssignmentNotice()
        layoutOverlay()
        if previewPoint != nil { renderCurrentFrame(force: true) }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clearAssignmentNotice()
        viewIsVisible = false
        #if os(tvOS)
        inputAdapter.reset()
        controllerUserInteractionEnabled = true
        #endif
        displayLink?.invalidate()
        displayLink = nil
        suspendAudio()
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let target = MobileDisplayLinkTarget { [weak self] in self?.displayFrame($0) }
        let link = CADisplayLink(target: target, selector: #selector(MobileDisplayLinkTarget.frame(_:)))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func updateDisplayLinkState() {
        let active = viewIsVisible && lifecycle.acceptsInput(menuVisible: !overlay.isHidden) && !displayUpdatesSuspended && !deskClockVisible
        displayLink?.isPaused = !active || (!overlay.isHidden && GCController.controllers().isEmpty)
        if isDisplayLinkPaused {
            clock.suspend()
            lastVisibleTimestamp = nil
        }
    }

    private func synchronizeSceneActivity() {
        guard let scene = viewIfLoaded?.window?.windowScene else { return }
        owningScene = scene
        // Level preparation can finish after the scene's deactivation notification.
        if scene.activationState != .foregroundActive, lifecycle.isForeground {
            applyLifecycle(.becameInactive)
        }
    }

    @objc func displayFrame(_ link: CADisplayLink) {
        synchronizeSceneActivity()
        guard viewIsVisible, lifecycle.acceptsInput(menuVisible: !overlay.isHidden), !displayUpdatesSuspended, !deskClockVisible else {
            updateDisplayLinkState()
            return
        }
        #if os(tvOS)
        updateTVInputRouting()
        #endif
        let frameStarted = ProcessInfo.processInfo.systemUptime
        let presentsScene = link.timestamp >= nextScenePresentation || resumeFramePending
        defer {
            #if os(tvOS)
            pollingController = false
            playfieldView.deferFrameUpdates = false
            #endif
            flushControllerFrameUpdates()
            if presentsScene {
                MobileDevicePerformance.recordCPU(ProcessInfo.processInfo.systemUptime - frameStarted, source: "frame")
                framePacing.observe(at: link.timestamp, cpuSeconds: MobileDevicePerformance.cpuFrameCost,
                    gpuSeconds: MobileDevicePerformance.gpuFrameCost,
                    active: !paused && !countdown.isActive && overlay.isHidden && lifecycle.isForeground && !lifecycle.isInterrupted)
                if framePacing.framesPerSecond != appliedFrameRate { updatePerformanceBudget() }
            }
            if resumeFramePending {
                resumeFramePending = false
                // Include deferred controller draws and layout before restarting simulation time.
                view.layoutIfNeeded()
                if !paused, overlay.isHidden, !countdown.isActive {
                    clock.resume(at: CACurrentMediaTime())
                } else {
                    clock.suspend()
                }
            }
        }
        pollingController = true
        playfieldView.deferFrameUpdates = true
        os_signpost(.begin, log: Self.performanceLog, name: "Input polling")
        inputAdapter.poll(context: ObjectIdentifier(overlay.isHidden ? playfieldView : overlayCanvas), at: link.timestamp)
        os_signpost(.end, log: Self.performanceLog, name: "Input polling")
        #if !os(tvOS)
        pollingController = false
        playfieldView.deferFrameUpdates = false
        #endif
        guard !isDisplayLinkPaused, !lifecycle.isInterrupted else { return }
        playfieldView.advanceTouchInput(at: link.timestamp)
        updateInputSpeed(at: link.timestamp)
        if !paused, overlay.isHidden, !countdown.isActive, !rewindHeld, !resumeFramePending,
           !session.isSimulationComplete {
            advanceSimulation(at: link.timestamp, callbackInterval: link.targetTimestamp - link.timestamp)
        }
        guard presentsScene || (simulationPresentationPending && session.isSimulationComplete) else { return }
        nextScenePresentation = link.timestamp + 0.9 / Double(max(1, appliedFrameRate))
        if frameStarted - lastMemoryObservation >= 1 {
            lastMemoryObservation = frameStarted
            let memory = RuntimeMemoryBudget.shared.snapshot()
            os_signpost(.event, log: Self.performanceLog, name: "Runtime memory", "footprint=%{public}llu sampled_peak=%{public}llu caches=%{public}ld",
                memory.footprintBytes, memory.peakFootprintBytes, RuntimeMemoryBudget.shared.retainedCacheBytes)
        }
        MobileMusic.shared.advance()
        playfieldView.setSpeedEffects(multiplier: speed, active: !paused && overlay.isHidden && lifecycle.isForeground && !lifecycle.isInterrupted)
        if selectionFade.isFading(at: link.timestamp) {
            let sample = selectionFade.sample(at: link.timestamp)
            playfieldView.selectionSprite = sample.flatMap { session.spriteHighlight(for: $0.value) }
            playfieldView.selectionOpacity = sample?.opacity ?? 0
            playfieldView.redrawSelection()
        } else if highlightedTarget == nil, playfieldView.selectionSprite != nil, selectionFade.sample(at: link.timestamp) == nil {
            playfieldView.selectionSprite = nil
            playfieldView.selectionOpacity = 1
            playfieldView.redrawSelection()
        }
        if overlay.isHidden { playfieldView.advanceVisualEffects() }
        let elapsed = lastVisibleTimestamp.map { min(0.1, max(0, link.timestamp - $0)) } ?? 0
        lastVisibleTimestamp = link.timestamp
        #if os(tvOS)
        if !countdown.isActive { advanceTVPointerScrolling(seconds: elapsed) }
        #endif
        if countdown.isActive {
            _ = countdown.advance(seconds: elapsed, visible: overlay.isHidden && lifecycle.isForeground && !lifecycle.isInterrupted && !paused)
            countdownLabel.text = countdown.number.map(String.init) ?? ""
            countdownLabel.isHidden = !countdown.isActive
            clock.suspend()
            if countdown.isActive { return }
        }
        MobileMusic.shared.setGameplayState(paused: paused, speed: speed, rewinding: rewindHeld, attemptID: runID)
        if rewindHeld {
            guard lifecycle.isForeground, !lifecycle.isInterrupted, overlay.isHidden else {
                cancelSeek(); setRewindHeld(false); return
            }
            repeatHeldRewind()
            return
        }
        guard overlay.isHidden, simulationPresentationPending else { return }
        simulationPresentationPending = false
        let snapshot = session.snapshot
        // Catch-up ticks accumulate cues; spatial placement and scheduling run once per frame.
        effects.update(session: session, viewport: playfieldView.gameViewport, snapshot: snapshot)
        let candidates = renderCurrentFrame(force: true, snapshot: snapshot)
        updateHUD(snapshot: snapshot, candidates: candidates)
        if snapshot.isComplete {
            presentCompletion()
        } else if snapshot.tick - lastCheckpointTick >= Int(ceil(session.ticksPerSecond * 5)) {
            saveCheckpoint(reason: .periodic)
        }
    }

    private func advanceSimulation(at timestamp: Double, callbackInterval: Double) {
        let ticks = clock.advance(at: timestamp)
        var advanced = 0
        defer {
            if !session.isSimulationComplete,
               inputSpeed.observeThroughput(elapsed: clock.lastAdvanceElapsed, ticks: advanced,
                                            ticksPerSecond: session.ticksPerSecond) {
                lastHUDLayout = nil
                updateInputSpeed(at: timestamp)
                view.setNeedsLayout()
            }
        }
        guard ticks > 0 else { return }
        let interval = max(1.0 / 60, callbackInterval)
        let budget = speed > 1 ? min(0.024, interval) : min(0.020, interval * 0.6)
        let deadline = ProcessInfo.processInfo.systemUptime + budget
        os_signpost(.begin, log: Self.performanceLog, name: "Simulation batch")
        for _ in 0..<ticks {
            session.tick(); advanced += 1
            if session.isSimulationComplete || ProcessInfo.processInfo.systemUptime >= deadline { break }
        }
        os_signpost(.end, log: Self.performanceLog, name: "Simulation batch")
        simulationPresentationPending = true
        if !session.isSimulationComplete { clock.deferTicks(ticks - advanced) }
    }

    private func hudLayout(insets: UIEdgeInsets) -> MobileHUDLayout {
        #if os(tvOS)
        let showsMenuButton = false
        let television = true
        #else
        let showsMenuButton = true
        let television = false
        #endif
        let layout = MobileHUDLayout.make(
            container: MobileSize(width: view.bounds.width, height: view.bounds.height),
            safeArea: MobileInsets(top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right),
            hasRate: session.snapshot.releaseRate != nil,
            skillCount: session.snapshot.skills.count,
            reservedRegions: MobileSystemRegions.read(in: view),
            supportsRewind: session.supportsRewind,
            hasPlayer: true,
            engineIdentifier: session.engineIdentifier,
            showsMenuButton: showsMenuButton, television: television,
            topBarInsets: MobileSystemRegions.topBarInsets(in: view),
            navigationRail: nil,
            fillsDisplayWidth: MobileSystemRegions.usesFullDisplay(in: view),
            menuLeading: MobileSystemRegions.isFoldable(in: view),
            variableSpeed: gameSettings.classic.variableSpeedEnabled
        ).addingSpeedTiers(inputSpeed.variableEnabled && !session.isReadOnly ? inputSpeed.availableSteps : [],
                           atDisplayEdge: MobileSystemRegions.usesFullDisplay(in: view))
        return session.isReadOnly ? layout : layout.addingHintButton()
    }

    func handle(_ action: MobileHUDAction, endRunConfirmed: Bool = false) {
        if action != .rewind && action != .stepBackward { cancelSeek() }
        guard overlay.isHidden, playState.canEdit,
              lifecycle.isForeground, !lifecycle.isInterrupted,
              !session.snapshot.isComplete || (session.isReadOnly && [.pause, .rewind, .stepBackward, .menu].contains(action)) else { return }
        if showingControlTip { clearAssignmentNotice() }
        cancelPendingL3ToolDirection()
        switch action {
        case let .releaseRate(delta):
            if session.adjustReleaseRate(by: delta), let rate = session.snapshot.releaseRate { effects.releaseRate(rate) }
            saveCheckpoint(reason: .periodic)
        case let .skill(index):
            guard session.snapshot.skills.indices.contains(index) else { return }
            if playfieldView.hasActiveTouch { playfieldView.cancelInteraction() }
            updateFan(at: nil, active: false); fanMode = false
            selectedControl = index
            if gameSettings.pauseToAssign {
                let wasRunning = !paused
                pauseForPlanning()
                let previous = gameSettings
                gameSettings.recordSkillSelectionPause(wasRunning: wasRunning, isReadOnly: session.isReadOnly)
                if gameSettings != previous { gameSettings.save(to: .standard, profileID: settingsProfileID) }
            }
            if focusedTargetID == nil { highlightedTarget = previewPoint.flatMap(target) }
            showControlTip(.assignment)
            saveCheckpoint(reason: .periodic)
            renderCurrentFrame(force: true, presentationOnly: true)
        case .pause:
            if speed > 1 || inputSpeed.isHeld {
                inputSpeed.reset(at: ProcessInfo.processInfo.systemUptime)
                updateInputSpeed(at: ProcessInfo.processInfo.systemUptime)
                #if !os(tvOS)
                // While running, the first press only drops to normal speed.
                // While paused (after a rewind, say), the press must also resume.
                if !paused { return }
                #endif
            }
            if session.isReadOnly, session.snapshot.isComplete { resumeSelectedView(); return }
            paused ? resumePlay() : pauseForPlanning()
        case .step:
            handleSteps(.step, count: 1)
            return
        case .stepBackward:
            handleSteps(.stepBackward, count: 1)
            return
        case .rewind:
            rewindFromPress()
            return
        case .menu:
            pausePlay(showControls: true)
        case .hints:
            guard !isForumDaily, !session.isReadOnly else { return }
            showHints { [weak self] in
                guard let self, playState.phase == .planning, lifecycle.isForeground,
                      !lifecycle.isInterrupted, !lifecycle.requiresPlayerResume else { return }
                hintRequestID = UUID()
                revealGameplayHUD()
                updateHUD()
                view.setNeedsLayout()
                #if os(tvOS)
                updateTVPointer()
                #endif
                UIAccessibility.post(notification: .screenChanged, argument: hud.hintButton)
            }
        case .endRun:
            let forumNuke = ((session as? Lemmings2MobileSession)?.forumAllowsNuke == true || (session as? NeoLemmixMobileSession)?.forumAllowsNuke == true || (session as? Lemmings3MobileSession)?.forumAllowsNuke == true)
            guard !session.isReadOnly, !isForumDaily || forumNuke && !session.snapshot.isEndingRun else { return }
            let undo = session.snapshot.isEndingRun
            guard undo || endRunConfirmed else { showEndRunConfirmation(); return }
            guard undo ? session.undoEndRun() : session.beginEndRun() else { return }
            effects.nukeChanged(session)
            renderCurrentFrame(force: true)
        case .speed:
            inputSpeed.variableEnabled = gameSettings.classic.variableSpeedEnabled
            inputSpeed.ridiculousEnabled = gameSettings.classic.ridiculousSpeedEnabled
            inputSpeed.tap(at: ProcessInfo.processInfo.systemUptime)
            updateInputSpeed(at: ProcessInfo.processInfo.systemUptime)
        case .speedPicker:
            let wasRunning = playState.phase == .running
            pauseForPlanning(preservingCountdown: true)
            showSpeedSelection { [weak self] in
                guard let self, playState.phase == .planning, lifecycle.isForeground,
                      !lifecycle.isInterrupted, !lifecycle.requiresPlayerResume, !deskClockVisible else { return }
                if wasRunning { resumePlay(offerSkillSelectionChoice: false) }
                else {
                    revealGameplayHUD()
                    updateHUD()
                    view.setNeedsLayout()
                }
                view.layoutIfNeeded()
                UIAccessibility.post(notification: .screenChanged, argument: hud.speedFocusButton)
            }
        case let .speedTier(tier):
            guard inputSpeed.variableEnabled, !session.isReadOnly else { return }
            let now = ProcessInfo.processInfo.systemUptime
            inputSpeed.select(tier, at: now)
            updateInputSpeed(at: now)
        case let .speedStep(direction):
            inputSpeed.step(direction, at: ProcessInfo.processInfo.systemUptime)
            updateInputSpeed(at: ProcessInfo.processInfo.systemUptime)
        }
        updateHUD()
        if session.snapshot.isComplete, !session.isReadOnly { presentCompletion() }
    }

    private func showEndRunConfirmation() {
        let wasRunning = playState.phase == .running
        pauseForPlanning(preservingCountdown: true)
        showCustomOverlay(title: L10n.text("End run?"), details: [], actions: [
            (L10n.text("CANCEL"), { [weak self] in self?.finishEndRunConfirmation(false, wasRunning: wasRunning) }),
            (L10n.text("END RUN"), { [weak self] in self?.finishEndRunConfirmation(true, wasRunning: wasRunning) }),
        ])
        overlayCanvas.focusAction(globalNavigation.showsBack ? "navigation.back" : "0")
    }

    private func finishEndRunConfirmation(_ confirm: Bool, wasRunning: Bool) {
        guard !overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted, !deskClockVisible else { return }
        guard playState.phase == .planning, !lifecycle.requiresPlayerResume else {
            pausePlay(showControls: true)
            return
        }
        revealGameplayHUD()
        if confirm, !session.snapshot.isEndingRun { handle(.endRun, endRunConfirmed: true) }
        guard !session.snapshot.isComplete, overlay.isHidden else { return }
        if wasRunning { resumePlay(offerSkillSelectionChoice: false) }
        else { updateHUD(); view.setNeedsLayout() }
        view.layoutIfNeeded()
        UIAccessibility.post(notification: .screenChanged, argument: hud.endRunButton)
    }

    @discardableResult
    func beginL3ToolDirectionSelection(control: Int, target: Int,
                                       selection: MobileTargetSelection) -> Bool {
        guard let useIndex = Lemmings3Runtime.Action.allCases.firstIndex(of: .use),
              control == useIndex,
              let chronicles = session as? Lemmings3MobileSession,
              chronicles.directionPickerFrames.count == 8 else { return false }
        let point = playfieldView.gameViewport.viewPoint(fromLevel: selection.point)
        let targetPoint = playfieldView.convert(CGPoint(x: point.x, y: point.y), to: hud)
        let playfield = playfieldView.convert(playfieldView.bounds, to: hud)
        if let reason = chronicles.assignmentRejection(control: control, to: target) {
            showAssignmentRejection(reason)
            return true
        }
        pendingL3Use = (target, control, selection)
        pauseForPlanning()
        guard hud.showToolDirectionPicker(frames: chronicles.directionPickerFrames,
            target: targetPoint, playfield: playfield) else {
            pendingL3Use = nil
            effects.rejectedAssignment()
            return true
        }
        view.bringSubviewToFront(hud)
        layoutAssignmentNotice()
        return true
    }

    func completeL3ToolDirection(_ direction: Lemmings3Runtime.Direction?) {
        guard let pendingL3Use,
              let chronicles = session as? Lemmings3MobileSession else { return }
        guard let direction else {
            self.pendingL3Use = nil
            hud.hideToolDirectionPicker()
            restoreGameplayOverlayOrder()
            updateHUD()
            UIAccessibility.post(notification: .layoutChanged, argument: playfieldView)
            return
        }
        let accepted = chronicles.useTool(direction: direction, to: pendingL3Use.target)
        guard accepted else {
            showAssignmentRejection(chronicles.toolUseRejection(to: pendingL3Use.target, direction: direction))
            return
        }
        clearAssignmentNotice()
        self.pendingL3Use = nil
        hud.hideToolDirectionPicker()
        restoreGameplayOverlayOrder()
        lastInputAssignment = pendingL3Use.selection
        lastAssignmentControl = pendingL3Use.control
        highlightedTarget = pendingL3Use.selection
        effects.update(session: session, viewport: playfieldView.gameViewport)
        saveCheckpoint(reason: .periodic)
        renderCurrentFrame(force: true)
        updateHUD()
        UIAccessibility.post(notification: .layoutChanged, argument: playfieldView)
    }

    func cancelPendingL3ToolDirection() {
        guard pendingL3Use != nil else { return }
        pendingL3Use = nil
        hud.hideToolDirectionPicker()
        restoreGameplayOverlayOrder()
    }

    private func restoreGameplayOverlayOrder() {
        view.bringSubviewToFront(touchLoupe)
        view.bringSubviewToFront(inspectionHover)
        view.bringSubviewToFront(nowPlaying)
        view.bringSubviewToFront(assignmentNotice)
        view.bringSubviewToFront(replaySkillInfo)
        view.bringSubviewToFront(countdownLabel)
        view.bringSubviewToFront(replayMoves)
        view.bringSubviewToFront(solutionSelector)
    }

    func handle(_ touchEffects: [MobileTouchEffect], input: MobileTargetInput? = nil) {
        guard !touchEffects.isEmpty else { return }
        focusedTargetID = nil
        if seekOperation != nil || rewindPresentationTask != nil { cancelSeek() }
        if touchEffects.contains(.cancelPreview) {
            (session as? Lemmings2MobileSession)?.releasePointerInput()
            touchSelection = nil
            browsingTouchSelection = false
        }
        guard overlay.isHidden, lifecycle.isForeground, !lifecycle.isInterrupted else { return }
        if session.isReadOnly {
            for case let .pan(delta) in touchEffects {
                playfieldView.stopAutomaticFitting()
                playfieldView.gameViewport.pan(viewDelta: delta)
            }
            return
        }
        guard playState.canEdit, !session.snapshot.isComplete else { return }
        var needsFrame = false
        let touchInput = input ?? playfieldView.touchInput
        for effect in touchEffects {
            switch effect {
            case let .preview(point), let .movePreview(point):
                updateL2Aim(at: point, held: true)
                hoverAimActive = false
                previewInput = touchInput
                previewPoint = point
                if !browsingTouchSelection { highlightedTarget = target(at: point) }
                needsFrame = true
            case let .holdSelection(point):
                updateL2Aim(at: point, held: false)
                browsingTouchSelection = true
                let candidates = session.targetCandidates(for: selectedControl)
                touchSelection = target(at: point).flatMap {
                    MobileTouchSelection(candidates: candidates, touch: point,
                        viewport: playfieldView.gameViewport, selectedID: $0.id)
                }
                highlightedTarget = touchSelection?.selection(in: candidates)
                needsFrame = true
            case let .browseSelection(steps):
                let candidates = session.targetCandidates(for: selectedControl)
                let previous = highlightedTarget
                touchSelection?.browse(by: steps, candidates: candidates)
                highlightedTarget = touchSelection?.selection(in: candidates)
                needsFrame = needsFrame || highlightedTarget != previous
            case let .commit(point):
                previewInput = touchInput
                commitTouch(at: point, held: false)
                needsFrame = true
            case .commitSelection:
                if let point = previewPoint { commitTouch(at: point, held: true) }
                else { restoreHoverAim() }
                needsFrame = true
            case let .panHoldingSelection(delta):
                guard browsingTouchSelection else { continue }
                playfieldView.stopAutomaticFitting()
                let oldViewport = playfieldView.gameViewport
                playfieldView.gameViewport.pan(viewDelta: delta)
                needsFrame = playfieldView.gameViewport == oldViewport
            case let .pan(delta):
                if lastHUDLayout?.minimapFrame != nil { showControlTip(.map) }
                restoreHoverAim()
                playfieldView.stopAutomaticFitting()
                let oldViewport = playfieldView.gameViewport
                playfieldView.gameViewport.pan(viewDelta: delta)
                needsFrame = playfieldView.gameViewport == oldViewport
            case .cancelPreview:
                restoreHoverAim()
                needsFrame = true
            }
        }
        if needsFrame {
            let commits = touchEffects.contains { effect in
                switch effect { case .commit, .commitSelection: return true; default: return false }
            }
            renderCurrentFrame(force: true, presentationOnly: !commits)
            updateHUD()
        }
    }

    private func commitTouch(at point: MobilePoint, held: Bool) {
        if showingControlTip { clearAssignmentNotice() }
        defer { updateL2Aim(at: point, held: false) }
        if fanMode {
            previewPoint = point
            updateFan(at: point, active: (session as? Lemmings2MobileSession)?.isFanActive != true)
            restoreHoverAim()
            return
        }
        if !held, let tribes = session as? Lemmings2MobileSession,
           tribes.interact(at: playfieldView.gameViewport.levelPoint(fromView: point)) {
            effects.update(session: session, viewport: playfieldView.gameViewport)
            saveCheckpoint(reason: .periodic)
            restoreHoverAim()
            return
        }
        let selection = held
            ? touchSelection?.selection(in: session.targetCandidates(for: selectedControl)) : target(at: point)
        if let selection {
            if selection.state != .eligible {
                if let reason = session.assignmentRejection(control: selectedControl, to: selection.id) {
                    showAssignmentRejection(reason)
                }
            } else if !beginL3ToolDirectionSelection(control: selectedControl,
                target: selection.id, selection: selection) {
                if session.assign(control: selectedControl, to: selection.id) {
                    clearAssignmentNotice()
                    lastInputAssignment = selection; lastAssignmentControl = selectedControl
                    effects.update(session: session, viewport: playfieldView.gameViewport)
                    saveCheckpoint(reason: .periodic)
                } else {
                    showAssignmentRejection(session.assignmentRejection(control: selectedControl, to: selection.id))
                }
            }
        }
        highlightedTarget = selection
        restoreHoverAim()
    }

    func showAssignmentRejection(_ reason: String?) {
        effects.rejectedAssignment()
        displayNotice(reason ?? L10n.text("That lemming cannot use this action now."), tip: false)
    }

    func showControlTip(_ topic: GameplayControlTip) {
        guard !session.isReadOnly, overlay.isHidden, playState.canEdit, lifecycle.isForeground,
              !lifecycle.isInterrupted, controlTips.needs(topic) else { return }
        #if os(tvOS)
        let input = GameplayControlTip.Input.remote
        #else
        let input = GameplayControlTip.Input.touch
        #endif
        displayNotice(topic.text(for: input), tip: true)
        if !assignmentNotice.isHidden { controlTips.didShow(topic) }
    }

    private func displayNotice(_ text: String, tip: Bool) {
        assignmentNoticeTask?.cancel()
        showingControlTip = tip
        assignmentNotice.palette = tip ? .blue : .warning
        assignmentNotice.text = text
        assignmentNotice.isHidden = false
        layoutAssignmentNotice()
        view.bringSubviewToFront(assignmentNotice)
        guard !assignmentNotice.frame.isEmpty else { clearAssignmentNotice(); return }
        UIAccessibility.post(notification: .announcement, argument: assignmentNotice.accessibilityLabel)
        assignmentNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(tip ? 5 : 3))
            guard !Task.isCancelled else { return }
            self?.clearAssignmentNotice()
        }
    }

    private func layoutAssignmentNotice() {
        guard !assignmentNotice.isHidden, let layout = lastHUDLayout else { return }
        let available = playfieldView.frame.insetBy(dx: 8, dy: 8)
        let overlays: [UIView] = [countdownLabel, solutionSelector]
        let frames = hud.noticeObstructions.map { hud.convert($0, to: view) }
            + overlays.filter { !$0.isHidden }.map(\.frame)
            + [playfieldView.rewindCueFrame.map { playfieldView.convert($0, to: view) }].compactMap { $0 }
        let obstructions = frames.filter { available.intersects($0) }.map { frame in
            MobileReservedRegion(kind: .occlusion,
                frame: .init(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
        }
        let regions = MobileDisplayRegions.freeFrames(
            in: .init(x: available.minX, y: available.minY, width: available.width, height: available.height),
            avoiding: layout.reservedRegions + obstructions)
        guard let region = regions.filter({ $0.width >= 160 && $0.height >= 32 }).min(by: { lhs, rhs in
            lhs.minY == rhs.minY ? lhs.width > rhs.width : lhs.minY < rhs.minY
        }) else {
            assignmentNotice.frame = .zero
            return
        }
        let width = min(480, region.width)
        assignmentNotice.maximumScale = width >= 480 ? 2 : 1
        assignmentNotice.frame = CGRect(x: region.minX + (region.width - width) / 2,
            y: region.minY, width: width, height: min(42, region.height))
    }

    func clearAssignmentNotice() {
        showingControlTip = false
        assignmentNoticeTask?.cancel()
        assignmentNoticeTask = nil
        assignmentNotice.isHidden = true
    }

    func target(at point: MobilePoint) -> MobileTargetSelection? {
        target(at: point, control: selectedControl)
    }
    func target(at point: MobilePoint, control: Int) -> MobileTargetSelection? {
        selectTarget(at: point, candidates: session.targetCandidates(for: control), control: control)
    }
    private func selectTarget(at point: MobilePoint, candidates: [MobileTargetCandidate], control requestedControl: Int? = nil) -> MobileTargetSelection? {
        let control = requestedControl ?? selectedControl
        let settings = gameSettings.classic
        let preference = session.targetPreference(for: control, settings: settings)
        #if os(tvOS)
        let retained = TVTargetLock.retain(highlightedTarget, at: point, candidates: candidates,
                                           viewport: playfieldView.gameViewport)?.id
        #else
        let retained: Int? = nil
        #endif
        return MobileTargetSelector.select(
            candidates: candidates,
            touch: point,
            viewport: playfieldView.gameViewport,
            radius: 30,
            preference: preference,
            favourApproaching: settings.favorApproachingLemmings,
            favourActiveWorkers: settings.favorBuilders,
            favourBombBlockers: settings.favorBombBlockers,
            input: previewInput,
            retaining: retained,
            wallDirectionForTarget: session.targetWallDirection
        )
    }

    private func updateInspectionHover(tick: Int) {
        guard overlay.isHidden, playState.phase == .planning,
              lifecycle.isForeground, !lifecycle.isInterrupted,
              gameSettings.classic.inspectWhilePaused, !session.isReadOnly,
              !fanMode, !isChoosingToolDirection,
              previewInput == .precision, let point = previewPoint,
              let target = highlightedTarget else {
            inspectionHover.isHidden = true
            hoverInspection = nil
            hoverInspectionTick = nil
            return
        }
        // Inspection reconstructs action history. Never do that while physics is running,
        // or again for each pointer movement within the same paused state.
        if hoverInspectionTick != tick {
            hoverInspection = session.lemmingInspection
            hoverInspectionTick = tick
        }
        guard let individual = hoverInspection?.individuals.first(where: { $0.id == target.id }) else {
            inspectionHover.isHidden = true
            return
        }
        let pointer = playfieldView.convert(CGPoint(x: point.x, y: point.y), to: view)
        let field = playfieldView.frame.intersection(view.safeAreaLayoutGuide.layoutFrame)
        let free = MobileDisplayRegions.freeFrames(
            in: MobileRect(x: field.minX, y: field.minY, width: field.width, height: field.height),
            avoiding: lastHUDLayout?.reservedRegions ?? [])
        guard let area = free.filter({ $0.contains(.init(x: pointer.x, y: pointer.y)) })
            .max(by: { $0.width * $0.height < $1.width * $1.height }) else {
            inspectionHover.isHidden = true
            return
        }
        inspectionHover.show(individual, area: Self.cgRect(area), pointer: pointer)
    }

    func centreFromMap(_ point: CGPoint) {
        guard overlay.isHidden else { return }
        #if os(visionOS)
        spatialCameraPoint = MobilePoint(x: point.x, y: point.y)
        #endif
        var viewport = playfieldView.gameViewport
        viewport.centre(on: MobilePoint(x: point.x, y: point.y))
        showControlTip(.map)
        playfieldView.stopAutomaticFitting()
        playfieldView.gameViewport = viewport
    }

    @discardableResult func renderCurrentFrame(force: Bool, snapshot suppliedSnapshot: MobileGameSnapshot? = nil, presentationOnly: Bool = false) -> [MobileTargetCandidate]? {
        #if os(tvOS)
        ensureTVPointer()
        updateTVPointer()
        #endif
        if pollingController {
            controllerRenderPending = controllerRenderPending || force
            controllerScenePending = controllerScenePending || !presentationOnly
            return nil
        }
        let snapshot = suppliedSnapshot ?? session.snapshot
        let tick = snapshot.tick
        if !overlay.isHidden || playState.phase != .planning {
            inspectionHover.isHidden = true
            hoverInspection = nil
            hoverInspectionTick = nil
        }
        guard force || tick != lastRenderedTick else { return nil }
        os_signpost(.begin, log: Self.performanceLog, name: "Scene presentation")
        defer { os_signpost(.end, log: Self.performanceLog, name: "Scene presentation") }
        controllerRenderPending = false
        let visible = playfieldView.gameViewport.visibleLevelRect
        let coversViewport = latestFrame?.renderedRect.map { $0.minX <= visible.minX && $0.minY <= visible.minY && $0.maxX >= visible.maxX && $0.maxY >= visible.maxY } ?? true
        let reusesScene = presentationOnly && tick == lastRenderedTick && latestFrame != nil && coversViewport && !controllerScenePending
        controllerScenePending = false
        var needsCandidates = previewPoint != nil || gameSettings.classic.showReticleCount
        #if os(tvOS)
        needsCandidates = needsCandidates || tvTargetLock.id != nil
        #endif
        let candidates = needsCandidates ? session.targetCandidates(for: selectedControl) : []
        if overlay.isHidden, playState.canEdit {
            if hoverAimActive { previewPoint = playfieldView.hoverInputPoint }
            #if os(tvOS)
            if tvTargetLock.id != nil {
                highlightedTarget = tvTargetLock.resolve(candidates: candidates,
                                                        visible: playfieldView.gameViewport.visibleLevelRect)
                // The actor highlight follows the lock. The reticule stays at the input position.
            } else if let previewPoint { highlightedTarget = selectTarget(at: previewPoint, candidates: candidates) }
            else { highlightedTarget = nil }
            #else
            if let focusedTargetID {
                highlightedTarget = MobileTargetSelector.focused(id: focusedTargetID, candidates: candidates,
                    viewport: playfieldView.gameViewport, requireEligible: highlightedTarget?.state == .eligible)
                previewPoint = highlightedTarget.map { playfieldView.gameViewport.viewPoint(fromLevel: $0.point) }
            } else if browsingTouchSelection { highlightedTarget = touchSelection?.selection(in: candidates) }
            else if let previewPoint { highlightedTarget = selectTarget(at: previewPoint, candidates: candidates) }
            else { highlightedTarget = nil }
            #endif
        }
        updateInspectionHover(tick: tick)
        if tick < lastRenderedTick { selectionFade.reset(); playfieldView.resetTransientEffects(preservingTrails: true) }
        do {
            let frame: MobilePixelFrame
            if reusesScene, let latestFrame { frame = latestFrame }
            else {
                frame = try overlay.isHidden ? session.render(highlight: nil, viewport: visible) : session.render(highlight: nil)
                latestFrame = frame
            }
            playfieldView.renderScale = session.renderScale
            playfieldView.explosions = session.explosions
            playfieldView.bombCountdowns = session.bombCountdowns
            playfieldView.selectionPoint = highlightedTarget?.point
            playfieldView.selectionTargetID = overlay.isHidden ? highlightedTarget?.id : nil
            playfieldView.selectionDirection = candidates.first(where: { $0.id == highlightedTarget?.id })?.direction ?? 0
            playfieldView.targetMarker = highlightedTarget
            playfieldView.markerEngine = session.engineIdentifier
            #if os(tvOS)
            updateTVPointer()
            #endif
            playfieldView.cursorPoint = previewPoint.map { playfieldView.gameViewport.levelPoint(fromView: $0) }
            playfieldView.cursorOccupied = highlightedTarget != nil
            playfieldView.cursorEligible = highlightedTarget?.state == .eligible
            playfieldView.cursorIcon = hudArtworkSource == gameSettings.classic.graphics && hud.skillIcons.indices.contains(selectedControl)
                ? hud.skillIcons[selectedControl] : session.skillCursorFrame(control: selectedControl).flatMap(MobileBitmapRenderer.image)
            let cursorSkill = snapshot.skills.indices.contains(selectedControl) ? snapshot.skills[selectedControl] : nil
            playfieldView.cursorSkillName = cursorSkill?.name ?? ""
            if fanMode { playfieldView.cursorIcon = nil; playfieldView.cursorSkillName = L10n.text("Fan") }
            playfieldView.cursorRemaining = session.skillCursorRemaining(control: selectedControl, target: highlightedTarget?.id)
            if fanMode { playfieldView.cursorRemaining = nil }
            playfieldView.cursorUnlimited = session.engineIdentifier != "lemmings3" && cursorSkill?.isUnlimited == true && playfieldView.cursorRemaining == nil
            if gameSettings.classic.showReticleCount, let point = playfieldView.cursorPoint {
                playfieldView.cursorCount = candidates.filter { abs($0.point.x - point.x) <= 8 && abs($0.point.y - point.y) <= 8 }.count
            } else { playfieldView.cursorCount = nil }
            if (gameSettings.classic.lemmingSelectionStyle == .modern || browsingTouchSelection), overlay.isHidden {
                selectionFade.set(highlightedTarget?.id, at: ProcessInfo.processInfo.systemUptime)
            } else { selectionFade.reset() }
            let selection = selectionFade.sample(at: ProcessInfo.processInfo.systemUptime)
            playfieldView.selectionSprite = selection.flatMap { session.spriteHighlight(for: $0.value) }
            playfieldView.selectionOpacity = selection?.opacity ?? 1
            playfieldView.assignmentSprite = session.assignmentSprite
            playfieldView.assignmentProgress = session.assignmentProgress
            playfieldView.setRescueFeedback(saved: snapshot.saved, required: snapshot.required, total: snapshot.total,
                isComplete: snapshot.isComplete, didWin: snapshot.didWin)
            playfieldView.failed = snapshot.isComplete ? !snapshot.didWin : (snapshot.saved + session.activeLemmingCount + max(0, snapshot.total - snapshot.released) < snapshot.required)
            if !reusesScene {
                playfieldView.captureSpriteTrails(session: session)
                try playfieldView.update(frame: frame)
                rememberRewindFrame(frame, tick: tick)
            } else { playfieldView.updatePresentation() }
            if !overlay.isHidden, overlayCanvas.page.preview {
                overlayCanvas.preview = playfieldView.bitmap
                overlayCanvas.previewSource = menuPreviewSource(frame: frame)
            }
            let now = ProcessInfo.processInfo.systemUptime
            if minimapFrame == nil || !reusesScene && (now - minimapUpdatedAt >= 0.25 || tick < lastRenderedTick) {
                // The overview has its own bounded thumbnail; camera/pointer updates never rebuild it.
                minimapFrame = try session.renderMinimap()
                minimapUpdatedAt = now
            }
            if let minimapFrame { hud.updateMinimap(frame: minimapFrame, visible: visible, levelSize: session.levelSize, actors: session.minimapActorPoints) }
            if previewInput == .touch, let point = previewPoint, let target = highlightedTarget {
                let finger = playfieldView.convert(CGPoint(x: point.x, y: point.y), to: view)
                let field = playfieldView.frame
                let free = MobileDisplayRegions.freeFrames(
                    in: MobileRect(x: field.minX, y: field.minY, width: field.width, height: field.height),
                    avoiding: lastHUDLayout?.reservedRegions ?? [])
                let containing = free.filter { $0.contains(MobilePoint(x: finger.x, y: finger.y)) }
                let area = (containing.isEmpty ? free : containing).max { $0.width * $0.height < $1.width * $1.height }
                touchLoupe.update(bitmap: frame, target: .init(x: (target.point.x - (frame.renderedRect?.x ?? 0)) * session.renderScale, y: (target.point.y - (frame.renderedRect?.y ?? 0)) * session.renderScale),
                                  finger: finger,
                                  bounds: area.map(Self.cgRect) ?? .zero,
                                  pixelAspect: session.engineIdentifier == "classic-dos" ? 1.2 : 1,
                                  countdowns: session.bombCountdowns, renderScale: session.renderScale)
            } else {
                touchLoupe.isHidden = true
            }
            lastRenderedTick = tick
            return needsCandidates ? candidates : nil
        } catch {
            pausePlay(showControls: false)
            showOverlay(
                title: error.localizedDescription,
                actions: [(L10n.text("LIBRARY"), { [weak self] in self?.leaveToLibrary() })]
            )
            return nil
        }
    }

    var soloJourney: MobileMusicContext.SoloJourney? {
        musicContext.soloJourney(runID: journeyContext.runID, profileID: settingsProfileID, hotSeat: turn != nil)
    }

    func keepsJourneyMusic(for action: MobileGameExitAction) -> Bool {
        soloJourney != nil && (action == .retry || action == .next)
    }

    private func suspendAudio(keepingMusic: Bool = false) {
        cancelSeek()
        (session as? Lemmings2MobileSession)?.releasePointerInput()
        playfieldView.suspendVisualEffects()
        hud.cancelHeldControls()
        setRewindHeld(false)
        effects.suspend()
        guard !keepingMusic else { return }
        MobileMusic.shared.suspend(attemptID: runID)
        audio.suspend()
    }

    private func pauseGameplayAudio() {
        setRewindHeld(false)
        effects.pause()
        MobileMusic.shared.setGameplayState(paused: true, speed: speed, attemptID: runID)
    }

    /// Reactivates the session, then starts this level's tune or lifts its pause.
    private func resumeAudio() {
        audio.resume { [weak self] succeeded in
            guard let self, succeeded, self.viewIsVisible, self.lifecycle.isForeground,
                  !self.lifecycle.isInterrupted, !self.displayUpdatesSuspended, !self.deskClockVisible, !self.paused, !self.session.isSimulationComplete else { return }
            self.effects.prepare()
            self.effects.resume()
            if self.readyCuePending && !self.paused {
                self.readyCuePending = false
                self.effects.ready()
            }
            MobileMusic.shared.selectProfile(self.settingsProfileID)
            MobileMusic.shared.play(identifier: self.session.levelIdentifier, index: self.session.levelIndex,
                                    title: self.summary.title, attemptID: self.runID, context: self.musicContext,
                                    usesNeoLemmix: self.session.engineIdentifier == "neolemmix")
            MobileMusic.shared.resume()
        }
    }

    func resumeAfterGameCenterAuthentication() {
        guard viewIsVisible, lifecycle.isForeground, !lifecycle.isInterrupted,
              !displayUpdatesSuspended, !deskClockVisible, !paused, overlay.isHidden,
              !session.snapshot.isComplete else { return }
        resumeAudio()
    }

    func pausePlay(showControls: Bool) {
        cancelSeek()
        updateFan(at: nil, active: false)
        hud.cancelHeldControls()
        playState.suspend()
        playfieldView.cancelInteraction()
        hoverAimActive = false
        #if !os(tvOS)
        previewPoint = nil
        #endif
        highlightedTarget = nil
        touchLoupe.isHidden = true
        clock.suspend()
        pauseGameplayAudio()
        updateHUD()
        guard showControls else { return }
        if session.snapshot.isComplete, !session.isReadOnly {
            if completionPresented { returnToResult() }
            else { presentCompletion() }
            return
        }
        if playState.phase == .ready {
            showOverlay(title: summary.title, actions: [
                (readyActionTitle, { [weak self] in self?.resumePlay() }),
                (L10n.text("BACK"), { [weak self] in self?.leaveToLibrary() }),
            ])
            appendExtraSkillAction()
            return
        }
        #if os(tvOS)
        tvCameraMode = false
        showOverlay(title: L10n.text("PAUSED"), actions: [
            (session.isReadOnly ? (session.snapshot.isComplete ? L10n.text("REPLAY") : L10n.text("PLAY")) : L10n.text("RESUME"), { [weak self] in self?.resumeSelectedView() }),
            (session.isReadOnly ? L10n.text("BACK") : L10n.text("Back to library"), { [weak self] in self?.leaveToLibrary() }),
        ] + (session.isReadOnly || isForumDaily ? [] : [
            (L10n.text("HINT"), { [weak self] in self?.onHints?() }),
            (L10n.text("RESTART LEVEL"), { [weak self] in self?.showRestartLevel() }),
        ]) + [(L10n.text("GAME CONTROLS"), { [weak self] in self?.showTVControls() })], pauseOverview: true)
        #else
        showOverlay(
            title: L10n.text("PAUSED"),
            actions: [
                (session.isReadOnly ? (session.snapshot.isComplete ? L10n.text("REPLAY") : L10n.text("PLAY")) : L10n.text("RESUME"), { [weak self] in self?.resumeSelectedView() }),
                (session.isReadOnly ? L10n.text("BACK") : L10n.text("Back to library"), { [weak self] in self?.leaveToLibrary() }),
            ] + (session.isReadOnly ? [(L10n.text("CONTROLS HELP"), { [weak self] in self?.onControlsHelp?() })] : pauseShelfTools()),
            pauseOverview: true
        )
        #endif
        #if !os(tvOS)
        let speedID = String(overlayActions.count)
        overlayActions.append { [weak self] in
            self?.showSpeedSelection { [weak self] in
                self?.pausePlay(showControls: true)
                self?.overlayCanvas.focusAction(speedID)
            }
        }
        var speedAction = GameFrontEnd.Action(speedID, L10n.text("Speed \(Int(inputSpeed.target))X"))
        speedAction.group = .playback
        overlayCanvas.page.footer.append(speedAction)
        #endif
        let help = session.isReadOnly ? 2 : 4
        if overlayCanvas.page.footer.indices.contains(help) { overlayCanvas.page.footer[help].group = .preferences }
        appendExtraSkillAction()
        appendLevelSkipAction()
        if !session.isReadOnly, gameSettings.classic.inspectWhilePaused, ["classic-dos", "lemmings2", "lemmings3"].contains(session.engineIdentifier) {
            let inspectAction = overlayActions.count
            overlayActions.append { [weak self] in self?.showLemmingInspection() }
            overlayCanvas.page.footer.append(.init(String(inspectAction), L10n.text("INSPECT LEMMINGS")))
            overlayCanvas.page.footer[overlayCanvas.page.footer.count - 1].group = .inspection
        }
        if !session.isReadOnly, let ghosts = session.hotSeatGhosts, ghosts.count > 0 {
            let ghostsAction = overlayActions.count
            overlayActions.append { [weak self] in self?.toggleHotSeatGhosts() }
            overlayCanvas.page.footer.append(.init(String(ghostsAction),
                L10n.text("Hot Seat ghosts"), selected: !ghosts.hidden))
            overlayCanvas.page.footer[overlayCanvas.page.footer.count - 1].toggleValue = !ghosts.hidden
            overlayCanvas.page.footer[overlayCanvas.page.footer.count - 1].group = .inspection
        }
        if !session.isReadOnly, let classic = session as? ClassicMobileSession, classic.hasGhostSolution {
            let action = overlayActions.count
            overlayActions.append { [weak self] in
                guard let self, let classic = self.session as? ClassicMobileSession else { return }
                classic.ghostSolutionEnabled.toggle()
                self.renderCurrentFrame(force: true)
                self.pausePlay(showControls: true)
            }
            var toggle = GameFrontEnd.Action(String(action), L10n.text("Ghost solution"), selected: classic.ghostSolutionEnabled)
            toggle.toggleValue = classic.ghostSolutionEnabled
            toggle.group = .inspection
            overlayCanvas.page.footer.append(toggle)
        }
        if let onOriginalMovies {
            let movieAction = overlayActions.count
            overlayActions.append(onOriginalMovies)
            overlayCanvas.page.footer.append(.init(String(movieAction), L10n.text("Original movies")))
        }
        #if os(visionOS)
        appendSpatialPresentationAction()
        #endif
        let settingsAction = overlayActions.count
        overlayActions.append { [weak self] in self?.showInGameSettings() }
        overlayCanvas.page.footer.append(.init(String(settingsAction), L10n.text("SETTINGS")))
        overlayCanvas.page.footer[overlayCanvas.page.footer.count - 1].group = .preferences
        if session.isReadOnly, !session.replayMoveNavigation.ticks.isEmpty {
            let previous = overlayActions.count
            overlayActions += [{ [weak self] in self?.seekSolutionMove(-1) }, { [weak self] in self?.seekSolutionMove(1) }]
            overlayCanvas.page.footer += [
                .init(String(previous), L10n.text("PREVIOUS MOVE"), enabled: session.replayMoveNavigation.target(from: session.snapshot.tick, direction: -1) != nil),
                .init(String(previous + 1), L10n.text("NEXT MOVE"), enabled: session.replayMoveNavigation.target(from: session.snapshot.tick, direction: 1) != nil),
            ]
            for index in overlayCanvas.page.footer.indices.suffix(2) { overlayCanvas.page.footer[index].group = .playback }
        }
        if onJourneyBreak != nil || (isEasyPuzzle && !isJourneyBreak) {
            let action = String(overlayActions.count)
            overlayActions.append { [weak self] in
                guard let self else { return }
                if isEasyPuzzle { finish(.anotherPuzzle) }
                else { onJourneyBreak?() }
            }
            overlayCanvas.page.footer.append(.init(action, isEasyPuzzle ? L10n.text("Another puzzle") : L10n.text("Take a break")))
        }
        overlayCanvas.page = MobilePauseArt.organizingActions(overlayCanvas.page)
        layoutOverlay()
    }

    var levelSkipTitle: String {
        let balance = onSkipBalance?() ?? 0
        return turn.map { L10n.text("Skip as \($0.ownerName) (\(balance))") }
            ?? L10n.text("Skip level (\(balance))")
    }
    var canSpendLevelSkip: Bool {
        !session.isReadOnly && !session.snapshot.didWin && onSkipLevel != nil
            && (onSkipBalance?() ?? 0) > 0 && !transitionInFlight && !skipPending && recordSaveError == nil
    }
    private func appendLevelSkipAction() {
        guard !session.isReadOnly, onSkipLevel != nil else { return }
        let index = overlayActions.count
        overlayActions.append { [weak self] in self?.performLevelSkip() }
        overlayCanvas.page.footer.append(.init(String(index), levelSkipTitle, enabled: canSpendLevelSkip))
    }
    func performLevelSkip() {
        guard canSpendLevelSkip else { return }
        guard onSkipLevel?() == true else {
            showRecoveryOverlay(title: L10n.text("Skip was not saved")) { [weak self] in self?.performLevelSkip() }
            return
        }
        skipPending = true
        finish(.next, handingTo: turn?.choices(false).first?.choice.player)
    }
    private func recoverLevelSkip(_ message: String) {
        let returned = onRefundSkip?() ?? false
        skipPending = false
        resetTransition()
        if returned {
            showRecoveryOverlay(title: message) { [weak self] in self?.performLevelSkip() }
        } else {
            showCustomOverlay(title: L10n.text("Skip could not be returned"), details: [],
                actions: [(L10n.text("BACK"), { [weak self] in self?.pausePlay(showControls: true) })])
        }
    }

    private func appendExtraSkillAction() {
        guard !session.isReadOnly, session.bonusSkillID == nil,
              let available = onExtraSkillBalance?(), available > 0,
              !session.extraSkillChoices.isEmpty else { return }
        let index = overlayActions.count
        overlayActions.append { [weak self] in self?.showExtraSkillChoices() }
        overlayCanvas.page.footer.append(.init(String(index), L10n.text("BONUS SKILL ×\(available)")))
        layoutOverlay()
    }

    private func showExtraSkillChoices() {
        guard paused, !session.isReadOnly, session.bonusSkillID == nil,
              (onExtraSkillBalance?() ?? 0) > 0 else { return }
        let choices = session.extraSkillChoices
        guard !choices.isEmpty else { return }
        showOverlay(title: L10n.text("BONUS SKILL"),
            actions: [(L10n.text("BACK"), { [weak self] in self?.pausePlay(showControls: true) })])
        overlayCanvas.page = MobileExtraSkillArt.page(choices)
        for choice in choices {
            overlayActions.append { [weak self] in
                guard let self, self.session.extraSkillChoices.contains(choice),
                      self.onSpendExtraSkill?(choice) == true,
                      self.session.grantExtraSkill(choice) else { return }
                self.selectedControl = choice.control
                self.lastRenderedTick = -1
                self.renderCurrentFrame(force: true)
                self.updateHUD()
                self.saveCheckpoint(reason: .rewardUse)
                self.pausePlay(showControls: true)
                UIAccessibility.post(notification: .announcement,
                    argument: L10n.text("+1 \(choice.title). Bonus skill used."))
            }
        }
        layoutOverlay()
    }

    private func showLemmingInspection(_ retained: LemmingInspection? = nil, index requested: Int = 0, historyPage: Int = 0) {
        guard paused, playState.phase != .ready, !session.isReadOnly,
              let snapshot = retained ?? session.lemmingInspection else { return }
        let index = min(max(0, requested), max(0, snapshot.individuals.count - 1))
        let page = LemmingInspectionArt.page(snapshot, index: index, historyPage: historyPage)
        let callbacks: [() -> Void] = [
            { [weak self] in self?.pausePlay(showControls: true) },
            { [weak self] in self?.showLemmingInspection(snapshot, index: index - 1) },
            { [weak self] in self?.showLemmingInspection(snapshot, index: index + 1) },
            { [weak self] in
                self?.showLemmingInspection(snapshot, index: index, historyPage: historyPage - 1)
            },
            { [weak self] in
                self?.showLemmingInspection(snapshot, index: index, historyPage: historyPage + 1)
            }
        ]
        showOverlay(title: page.title, actions: page.footer.enumerated().map { ($0.element.title, callbacks[$0.offset]) })
        overlayCanvas.page = page
        layoutOverlay()
    }

    /// Pause tools sit on the pinned shelf beside Resume, one tap from gameplay.
    /// Settings is appended by the caller so every pause variant keeps it.
    func showSpeedSelection(returningTo controls: @escaping () -> Void) {
        let page = SpeedPanelArt.selectionPage(inputSpeed)
        showCustomOverlay(title: page.title, details: [], actions: [])
        overlayCanvas.page = page
        overlayCanvas.onAction = { [weak self] id in
            guard let self else { return }
            if id == "back" { controls(); return }
            guard lifecycle.isForeground, !lifecycle.isInterrupted,
                  !session.snapshot.isComplete || session.isReadOnly, let tier = Double(id), inputSpeed.selectableSteps.contains(tier) else { return }
            let now = ProcessInfo.processInfo.systemUptime
            inputSpeed.select(tier, at: now)
            updateInputSpeed(at: now)
            controls()
        }
        layoutOverlay()
        if let current = page.rows.first(where: \.selected) { overlayCanvas.focusAction(current.id) }
    }

    private func pauseShelfTools() -> [(String, () -> Void)] {
        var actions: [(String, () -> Void)] = [
            (L10n.text("HINT"), { [weak self] in self?.onHints?() }),
            (L10n.text("RESTART LEVEL"), { [weak self] in self?.showRestartLevel() }),
            (L10n.text("CONTROLS HELP"), { [weak self] in self?.onControlsHelp?() }),
        ]
        if isForumDaily { actions.removeFirst() }
        if session is Lemmings2MobileSession {
            actions.append((fanMode ? L10n.text("SKILL MODE") : L10n.text("FAN"), { [weak self] in
                guard let self else { return }
                self.fanMode.toggle()
                self.resumePlay()
            }))
        }
        return actions
    }

    func showRestartLevel() {
        guard !session.isReadOnly else { return }
        let returnToPreviousPage = overlayReturnAction()
        pausePlay(showControls: false)
        showCustomOverlay(title: L10n.text("Restart level?"), details: [summary.locationLabel, summary.title], actions: [
            (L10n.text("CANCEL"), returnToPreviousPage),
            (L10n.text("RESTART LEVEL"), { [weak self] in self?.finish(.retry) }),
        ])
        overlayCanvas.page.footer[0].primary = false
        overlayCanvas.page.footer[1].primary = true
        overlayCanvas.page.footerColumns = 2
        overlayCanvas.page.detailTitles = [1]
    }

    func pauseForPlanning(preservingCountdown: Bool = false) {
        (session as? Lemmings2MobileSession)?.releasePointerInput()
        updateFan(at: nil, active: false)
        if !preservingCountdown {
            countdown.cancel()
            countdownLabel.isHidden = true
        }
        guard playState.pauseForPlanning() else { return }
        let needsSelectionRefresh = highlightedTarget != nil || hoverAimActive
        playfieldView.cancelInteraction()
        // Controller aiming keeps its current position while the game is paused.
        if hoverAimActive { restoreHoverAim() }
        touchLoupe.isHidden = true
        clock.suspend()
        pauseGameplayAudio()
        renderCurrentFrame(force: needsSelectionRefresh)
        updateHUD()
    }

    func resumePlay(offerSkillSelectionChoice: Bool = true) {
        cancelSeek()
        clearRewindCue()
        cancelPendingL3ToolDirection()
        let wasReady = playState.phase == .ready
        guard hudLayout(insets: view.safeAreaInsets).canPlay, !session.snapshot.isComplete,
              playState.phase != .completed, lifecycle.isForeground, !deskClockVisible else { return }
        // Let the tenth planning pause finish before asking on the player's next Play action.
        if offerSkillSelectionChoice, !wasReady, !session.isReadOnly, gameSettings.shouldOfferSkillSelectionPauseChoice {
            showOverlay(title: L10n.text("Skill selection"), actions: [
                (L10n.text("Turn off"), { [weak self] in self?.chooseSkillSelectionPause(false) }),
                (L10n.text("Keep pausing"), { [weak self] in self?.chooseSkillSelectionPause(true) }),
            ])
            overlayCanvas.page = MobileSettingsArt.skillSelectionPauseChoice()
            layoutOverlay()
            return
        }
        let needsLifecycleResume = lifecycle.requiresPlayerResume
        let resumeEffects = lifecycle.handle(.playerRequestedResume)
        guard playState.resume(isForeground: lifecycle.isForeground, isInterrupted: lifecycle.isInterrupted) else { return }
        if wasReady {
            readyCuePending = true
            if freshStart { countdown.arm(); countdownLabel.text = "3"; countdownLabel.isHidden = false }
        }
        if needsLifecycleResume {
            applyEffects(resumeEffects)
        }
        guard lifecycle.isForeground, !lifecycle.isInterrupted else { return }
        overlay.isHidden = true
        if !needsLifecycleResume { resumeAudio() }
        session.resumeFromCurrentTick()
        clock.suspend()
        resumeFramePending = true
        playfieldView.cancelInteraction()
        revealGameplayHUD()
        updateHUD()
        #if os(tvOS)
        renderCurrentFrame(force: true)
        #endif
        UIAccessibility.post(notification: .announcement,
            argument: session.isReadOnly ? L10n.text("Replay resumed") : L10n.text("Game resumed"))
        view.setNeedsLayout()
    }

    private func revealGameplayHUD() {
        overlay.isHidden = true
        view.accessibilityElements = nil
        layoutSolutionSelector()
        overlay.accessibilityViewIsModal = false
        playfieldView.isUserInteractionEnabled = true
        hud.isUserInteractionEnabled = true
        playfieldView.accessibilityElementsHidden = false
        hud.accessibilityElementsHidden = false
    }

    private func chooseSkillSelectionPause(_ enabled: Bool) {
        gameSettings.chooseSkillSelectionPause(enabled)
        gameSettings.save(to: .standard, profileID: settingsProfileID)
        resumePlay()
    }

    private func presentCompletion() {
        guard !completionPresented else { return }
        completionPresented = true
        playState.complete()
        clock.suspend()
        if session.isReadOnly {
            playState = MobilePlayState()
            _ = playState.resume(isForeground: lifecycle.isForeground, isInterrupted: lifecycle.isInterrupted)
            _ = playState.pauseForPlanning()
            updateHUD()
            return
        }
        let snapshot = session.snapshot
        if let report = onRecordCompletion?(snapshot) {
            completionDetails = report.details
            recordSaveError = report.error
        }
        if session.bonusSkillID != nil, !completionDetails.contains(L10n.text("Bonus skill used")) {
            completionDetails.insert(L10n.text("Bonus skill used"), at: 0)
        }
        nowPlaying.hide()
        clearAssignmentNotice()
        effects.result(won: snapshot.didWin)
        onCompleted?(snapshot)
        let result = snapshot.didWin
            ? L10n.text("LEVEL COMPLETE\n\(snapshot.saved) SAVED")
            : L10n.text("LEVEL ENDED\n\(snapshot.saved) SAVED")
        var actions: [(String, () -> Void)]
        if let turn {
            actions = turn.choices(snapshot.didWin).map { entry in
                let label = entry.choice.kind == .next ? winDestination?.turnTitle(entry.label) ?? entry.label : entry.label
                return (label, { [weak self] in
                    self?.finish(entry.choice.kind == .next ? .next : .retry, handingTo: entry.choice.player)
                })
            }
            // The level is over, so the turn passes by the house rule even when the player leaves.
            let following = turn.choices(snapshot.didWin).first(where: { $0.choice.primary })?.choice.player
            actions.append((L10n.text("BACK"), { [weak self] in self?.finish(.library, handingTo: following) }))
        } else if snapshot.didWin {
            actions = [
                (winDestination?.title ?? L10n.text("NEXT LEVEL"), { [weak self] in self?.finish(.next) }),
                (L10n.text("RETRY"), { [weak self] in self?.finish(.retry) }),
                (L10n.text("BACK"), { [weak self] in self?.finish(.library) }),
            ]
        } else {
            actions = [
                (L10n.text("RETRY"), { [weak self] in self?.finish(.retry) }),
                (L10n.text("BACK"), { [weak self] in self?.finish(.library) }),
            ]
        }
        if isForumDaily {
            actions = [(L10n.text("Retry"), { [weak self] in self?.finish(.retry) }),
                       (L10n.text("Daily Challenge"), { [weak self] in self?.finish(.library) })]
            if snapshot.didWin, onForumIdentityNeeded?() == true {
                actions.insert((L10n.text("Choose Public Initials"), { [weak self] in self?.onForumChooseIdentity?() }),at:0)
            }
        } else if isWeeklyRescue {
            actions = [(L10n.text("Retry"), { [weak self] in self?.finish(.retry) }),
                       (L10n.text("Weekly Rescue"), { [weak self] in self?.onWeeklyResult?() })]
            if let onWeeklyInvite { actions.append((L10n.text("Challenge a Friend"), onWeeklyInvite)) }
        } else if isJourneyBreak {
            let returnAction: () -> Void = { [weak self] in self?.finish(.returnFromJourneyBreak) }
            if snapshot.didWin {
                actions = [(L10n.text("Resume journey"), returnAction),
                    (L10n.text("Back"), { [weak self] in self?.finish(.doneEasyPuzzles) })]
            } else {
                actions = [(L10n.text("Retry"), { [weak self] in self?.finish(.retry) }),
                    (L10n.text("Back to journey"), returnAction)]
            }
        } else if isEasyPuzzle {
            if snapshot.didWin {
                let following = turn?.choices(true).first(where: { $0.choice.primary })?.choice.player
                let done: (String, () -> Void) = (L10n.text("Done for tonight"), { [weak self] in self?.finish(.doneEasyPuzzles, handingTo: following) })
                actions = canContinueEasyPuzzles?() == true
                    ? [(L10n.text("Next puzzle"), { [weak self] in self?.finish(.next, handingTo: following) }), done]
                    : [done]
            } else {
                actions.append((L10n.text("Another puzzle"), { [weak self] in self?.finish(.anotherPuzzle) }))
            }
        } else if !snapshot.didWin, onJourneyBreak != nil {
            actions.append((L10n.text("Take a break"), { [weak self] in self?.onJourneyBreak?() }))
        }
        if !snapshot.didWin, canDefer {
            actions.append((L10n.text("LATER"), { [weak self] in
                guard let self else { return }
                self.finish(.next, handingTo: self.turn?.choices(false).first?.choice.player)
            }))
        }
        if !snapshot.didWin, onSkipLevel != nil {
            actions.append((levelSkipTitle, { [weak self] in self?.performLevelSkip() }))
        }
        actions.append((L10n.text("Details"), { [weak self] in self?.showResultDetails() }))
        let following = isJourneyBreak ? nil : turn?.choices(snapshot.didWin).first(where: { $0.choice.primary })?.choice.player
        completionTitle = result
        completionActions = actions
        if let recordSaveError {
            completionTitle = recordSaveError
            completionActions = [
                (L10n.text("TRY AGAIN"), { [weak self] in
                    guard let self else { return }
                    self.completionPresented = false
                    self.presentCompletion()
                }),
                (L10n.text("BACK"), { [weak self] in self?.finish(.library, handingTo: following) }),
            ]
            returnToResult()
            return
        }
        showOverlay(title: result, actions: actions, results: true)
        startResultCelebration()
    }

    private func startResultCelebration() {
        celebrationTask?.cancel()
        guard let award = onResultAwards?(), award.stars > 0 else { return }
        let reduced = gameSettings.classic.reduceMotion || UIAccessibility.isReduceMotionEnabled
        overlayCanvas.revealedStars = reduced ? 3 : 0
        celebrationTask = Task { @MainActor [weak self] in
            for star in 1...min(3, award.stars) {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                guard let self, !self.overlay.isHidden, self.lifecycle.isForeground, !self.lifecycle.isInterrupted else { return }
                if !reduced { self.overlayCanvas.revealedStars = star; self.overlayCanvas.stampedStar = star }
                self.effects.playChime(star: star, ornament: award.ornament && star == award.stars)
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                self.overlayCanvas.stampedStar = nil
            }
        }
    }

    private var transitionInFlight = false
    func resetTransition() {
        transitionInFlight = false
        displayUpdatesSuspended = false
        updateDisplayLinkState()
    }

    private func finish(_ action: MobileGameExitAction, handingTo player: String? = nil) {
        guard !transitionInFlight else { return }
        if recordSaveError != nil {
            if action == .library || action == .menu { leaveKeepingCheckpoint(action) }
            return
        }
        let keepMusic = keepsJourneyMusic(for: action)
        if action == .retry && !keepMusic { MobileMusic.shared.vinylStop() }
        transitionInFlight = true
        celebrationTask?.cancel(); celebrationTask = nil
        displayUpdatesSuspended = true
        updateDisplayLinkState()
        suspendAudio(keepingMusic: keepMusic)
        effects.stop()
        if action == .library || action == .menu { MobileMusic.shared.retireAttempt(runID) }
        Task { [self] in
            do {
                await checkpointSaveTask?.value
                try await MobileResultExitPersistence.prepare {
                    if session.snapshot.didWin { try onSaveProgressBeforeExit?(action) }
                } retireCheckpoint: {
                    try await checkpointStore.retire(runID: runID)
                }
                if let player, onHandover?(player) == false {
                    if skipPending { recoverLevelSkip(L10n.text("Hot Seat was not saved")); return }
                    resetTransition()
                    showRecoveryOverlay(title: L10n.text("HOT SEAT WAS NOT SAVED")) { [weak self] in self?.finish(action, handingTo: player) }
                    return
                }
                onExit?(action)
            } catch MobileResultExitPersistence.Failure.progressSave(let error) {
                resetTransition()
                showRecoveryOverlay(title: error.localizedDescription) { [weak self] in
                    self?.finish(action, handingTo: player)
                }
            } catch {
                if skipPending { recoverLevelSkip(L10n.text("Run was not closed")); return }
                resetTransition()
                showRecoveryOverlay(title: L10n.text("RUN WAS NOT CLOSED")) { [weak self] in self?.finish(action, handingTo: player) }
            }
        }
    }

    func leaveToMainMenu() {
        if let game = solutionGame {
            pausePlay(showControls: false)
            dismiss(animated: false) { [weak game] in game?.leaveToMainMenu() }
            return
        }
        if session.isReadOnly {
            pausePlay(showControls: false)
            let sourceGame = presentingViewController as? MobileGameViewController
            let library = presentingViewController as? MobileLibraryViewController
                ?? parent as? MobileLibraryViewController
            if parent is MobileLibraryViewController { onExit?(.menu); return }
            dismiss(animated: false) { [weak library, weak sourceGame] in
                if let sourceGame { sourceGame.leaveToMainMenu() }
                else { library?.navigate(.home) }
            }
            return
        }
        leaveToLibrary(destination: .menu)
    }

    func leaveToLibrary(destination: MobileGameExitAction = .library) {
        cancelSeek()
        if solutionGame != nil { returnToSolutionGame(); return }
        if session.isReadOnly { dismiss(animated: false); return }
        let returnToPreviousPage = overlayReturnAction()
        playState.suspend()
        clock.suspend()
        displayUpdatesSuspended = true
        updateDisplayLinkState()
        suspendAudio()
        guard !session.snapshot.isComplete else {
            let following = isJourneyBreak ? nil
                : turn?.choices(session.snapshot.didWin).first(where: { $0.choice.primary })?.choice.player
            finish(destination, handingTo: following)
            return
        }
        let request = UUID()
        leaveRequestID = request
        showOverlay(title: L10n.text("SAVING..."), actions: [(L10n.text("CANCEL"), { [weak self] in
            guard let self else { return }
            self.leaveRequestID = UUID()
            self.displayUpdatesSuspended = false
            self.updateDisplayLinkState()
            returnToPreviousPage()
        })])
        do {
            let encoding = try makeCheckpoint()
            let previousSave = checkpointSaveTask
            Task { [self] in
                do {
                    await previousSave?.value
                    let envelope = try await encoding.value
                    guard leaveRequestID == request else { return }
                    try await checkpointStore.save(envelope)
                    guard leaveRequestID == request else { return }
                    MobileMusic.shared.retireAttempt(runID)
                    onExit?(destination)
                } catch {
                    guard leaveRequestID == request else { return }
                    showRecoveryOverlay(title: error.localizedDescription) { [weak self] in self?.leaveToLibrary(destination: destination) }
                }
            }
        } catch {
            showRecoveryOverlay(title: error.localizedDescription) { [weak self] in self?.leaveToLibrary(destination: destination) }
        }
    }

    func leaveForJourneyBreak() {
        if session.snapshot.isComplete { finish(.easyPuzzles) }
        else { leaveToLibrary(destination: .easyPuzzles) }
    }

    func showJourneyBreakMessage(_ message: String) {
        showOverlay(title: message, actions: [(L10n.text("BACK"), overlayReturnAction())])
    }

    @MainActor private final class CheckpointBackgroundTime {
        private var token: UIBackgroundTaskIdentifier = .invalid
        var available: Bool { token != .invalid }

        init() {
            token = UIApplication.shared.beginBackgroundTask(withName: L10n.text("Save Lemmings run")) { [weak self] in
                Task { @MainActor in self?.end() }
            }
        }

        func end() {
            guard available else { return }
            UIApplication.shared.endBackgroundTask(token)
            token = .invalid
        }
    }

    private func saveCheckpoint(reason: MobileCheckpointReason) {
        guard !session.isReadOnly, !session.snapshot.isComplete else { return }
        #if os(tvOS)
        if reason == .periodic, pollingController { controllerCheckpointPending = true; return }
        #endif
        controllerCheckpointPending = false
        if reason == .periodic, checkpointSaveTask != nil { return }
        let generation = lifecycle.beginCheckpoint(reason)
        let previousSave = checkpointSaveTask
        let backgroundTime = reason.suspendsPlay ? CheckpointBackgroundTime() : nil
        let request = MobileCheckpointWrite(prepare: makeCheckpoint)
        lastCheckpointTick = session.snapshot.tick
        checkpointSaveTask = Task {
            defer { backgroundTime?.end() }
            await previousSave?.value
            let saved: Bool
            do {
                try await request.save(canRetry: {
                    reason.suspendsPlay && self.lifecycle.activeCheckpoint == generation
                        && (self.lifecycle.isForeground || backgroundTime?.available == true)
                        && !self.session.isSimulationComplete
                }) { envelope in
                    try await self.checkpointStore.save(envelope)
                }
                saved = true
            } catch { saved = false }
            guard lifecycle.finishCheckpoint(generation, saved: saved) else { return }
            checkpointSaveTask = nil
            if !saved, reason != .periodic { reportCheckpointFailureIfNeeded() }
        }
    }

    private func reportCheckpointFailureIfNeeded() {
        guard let failure = lifecycle.failedCheckpoint, failure != reportedCheckpointFailure,
              lifecycle.activeCheckpoint == nil, lifecycle.isForeground, viewIsVisible,
              !displayUpdatesSuspended, !transitionInFlight, !session.isSimulationComplete else { return }
        reportedCheckpointFailure = failure
        if overlay.isHidden { pausePlay(showControls: false) }
        let title = L10n.text("SAVE FAILED")
        showRecoveryOverlay(title: title) { [weak self] in
            guard let self else { return }
            self.pausePlay(showControls: true)
            self.saveCheckpoint(reason: .suspension)
        }
        UIAccessibility.post(notification: .announcement, argument: title)
    }

    private func makeCheckpoint() throws -> Task<MobileCheckpointEnvelope, Error> {
        let viewport = playfieldView.gameViewport
        let payload = try session.prepareCheckpointPayload()
        let sequelPopulation: Int?
        if session.levelIdentifier.hasPrefix("sequel-fan/") {
            switch session.actionReplayInitial {
            case let .lemmings2(game): sequelPopulation = game.configuration.total
            case let .lemmings3(game): sequelPopulation = game.configuration.total
            default: sequelPopulation = nil
            }
        } else { sequelPopulation = nil }
        let metadata = MobileCheckpointEnvelope(
            runID: runID,
            engine: session.engineIdentifier,
            engineFingerprint: session.engineFingerprint,
            levelIdentifier: session.levelIdentifier,
            levelIndex: session.levelIndex,
            levelFingerprint: session.levelFingerprint,
            tick: session.snapshot.tick,
            selectedControl: selectedControl,
            camera: MobileCameraState(origin: viewport.origin, zoom: viewport.zoom),
            payload: Data(),
            scope: turn?.scope,
            owner: turn?.owner ?? soloOwnerID,
            extraSkillUse: onExtraSkillUse?(), journeyContext: journeyContext, sequelFanPopulation: sequelPopulation
        )
        return Task.detached(priority: .utility) {
            MobileCheckpointEnvelope(runID: metadata.runID, engine: metadata.engine,
                engineFingerprint: metadata.engineFingerprint, levelIdentifier: metadata.levelIdentifier,
                levelIndex: metadata.levelIndex, levelFingerprint: metadata.levelFingerprint,
                tick: metadata.tick, selectedControl: metadata.selectedControl, camera: metadata.camera,
                payload: try payload.encode(), savedAt: metadata.savedAt, scope: metadata.scope, owner: metadata.owner,
                extraSkillUse: metadata.extraSkillUse, journeyContext: metadata.journeyContext,
                sequelFanPopulation: metadata.sequelFanPopulation)
        }
    }

    private func observeSystemState() {
        let centre = NotificationCenter.default
        func observe(_ name: Notification.Name, _ event: MobileLifecycleEvent, sceneOnly: Bool = false) {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let scene = notification.object as? UIWindowScene
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if sceneOnly {
                        guard let scene,
                              scene === (self.viewIfLoaded?.window?.windowScene ?? self.owningScene) else { return }
                    }
                    self.applyLifecycle(event)
                }
            })
        }
        observe(UIScene.willDeactivateNotification, .becameInactive, sceneOnly: true)
        observe(UIScene.didEnterBackgroundNotification, .enteredBackground, sceneOnly: true)
        observe(UIScene.didActivateNotification, .becameActive, sceneOnly: true)
        observe(UIScene.didDisconnectNotification, .sceneDisconnected, sceneOnly: true)
        observe(UIApplication.didReceiveMemoryWarningNotification, .memoryWarning)
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect, .GCControllerDidBecomeCurrent] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.updateDisplayLinkState()
                    if !self.overlay.isHidden { self.refreshControllerPage?() }
                }
            })
        }
        observers.append(centre.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePerformanceBudget()
                self?.renderCurrentFrame(force: true)
            }
        })
        observers.append(centre.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updatePerformanceBudget() } })
        observers.append(centre.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updatePerformanceBudget() } })
    }

    func applyLifecycle(_ event: MobileLifecycleEvent) {
        if event == .enteredBackground || event == .sceneDisconnected { clearRewindFrames() }
        if event == .memoryWarning {
            cancelSeek()
            clearRewindFrames()
            MobileDevicePerformance.memoryWarning()
            updatePerformanceBudget()
            playfieldView.releaseEffectResources()
            minimapFrame = nil
        }
        inputAdapter.reset()
        applyEffects(lifecycle.handle(event))
        if event == .becameActive { reportCheckpointFailureIfNeeded() }
        updateDisplayLinkState()
        if !lifecycle.isForeground || lifecycle.isInterrupted {
            achievementTask?.cancel(); achievementTask = nil
            celebrationTask?.cancel(); celebrationTask = nil
        } else if viewIsVisible, !overlay.isHidden, overlayCanvas.page.result {
            updateResultAchievements()
        }
    }

    private func applyEffects(_ effects: [MobileLifecycleEffect]) {
        for effect in effects {
            switch effect {
            case .pauseSimulation:
                updateFan(at: nil, active: false)
                playState.suspend()
                clock.suspend()
            case .resumeSimulation:
                _ = playState.resume(isForeground: lifecycle.isForeground, isInterrupted: lifecycle.isInterrupted)
                clock.suspend()
            case .cancelInput:
                playfieldView.cancelInteraction()
                previewPoint = nil
                highlightedTarget = nil
                touchLoupe.isHidden = true
            case let .saveCheckpoint(reason):
                saveCheckpoint(reason: reason)
            case .suspendAudio:
                suspendAudio()
            case .prepareAudio:
                if viewIsVisible {
                    audio.prepare()
                    renderCurrentFrame(force: true)
                }
            case .resumeAudio:
                resumeAudio()
            case .showResumeControl:
                if overlay.isHidden { pausePlay(showControls: true) }
            case .purgeTransientResources:
                session.releaseTransientResources()
                // The visible bitmap is the current frame, not a transient cache.
            }
        }
        updateHUD()
    }

    func updatePerformanceBudget() {
        let level: MobileThermalLevel
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: level = .nominal
        case .fair: level = .fair
        case .serious: level = .serious
        case .critical: level = .critical
        @unknown default: level = .serious
        }
        let budget = MobileThermalPolicy.budget(
            for: level,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            reduceMotion: UIAccessibility.isReduceMotionEnabled,
            reduceFlashes: UIAccessibility.isReduceMotionEnabled,
            constrainedDevice: MobileDevicePerformance.constrained
        )
        #if os(visionOS)
        let displayFPS = 60
        #else
        #if os(visionOS)
        let displayFPS = 60
        #else
        let displayFPS = view.window?.screen.maximumFramesPerSecond ?? 60
        #endif
        #endif
        framePacing.setMaximumFramesPerSecond(min(budget.framesPerSecond, displayFPS))
        let framesPerSecond = framePacing.framesPerSecond
        effects.setVoiceLimit(budget.audioVoiceLimit)
        appliedFrameRate = framesPerSecond
        MobileDevicePerformance.update(framesPerSecond: framesPerSecond)
        displayLink?.preferredFrameRateRange = CAFrameRateRange(
            minimum: Float(min(60, displayFPS)),
            maximum: Float(min(60, displayFPS)),
            preferred: Float(min(60, displayFPS))
        )
        let speedCatchUp = Int(ceil(
            session.ticksPerSecond * (inputSpeed.selectableSteps.max() ?? 1) / Double(max(1, framesPerSecond)) * 2
        ))
        clock.maximumCatchUpTicks = max(budget.maximumCatchUpTicks, speedCatchUp)
    }

    func applyGameSettings(_ settings: MobileSettings) {
        applyPresentationSettings(settings)
        (retainedSolution ?? solutionGame)?.applyPresentationSettings(settings)
    }

    private func applyPresentationSettings(_ settings: MobileSettings) {
        if gameSettings.classic != settings.classic {
            cancelSeek()
            clearRewindFrames()
        }
        if inputSpeed.variableEnabled != settings.classic.variableSpeedEnabled {
            inputSpeed.cancelInput(at: ProcessInfo.processInfo.systemUptime)
        }
        if gameSettings.classic.replayMovesAfterRewind && !settings.classic.replayMovesAfterRewind {
            session.finishInteractiveRewind(replayingMoves: false)
        }
        gameSettings = settings
        inputSpeed.variableEnabled = settings.classic.variableSpeedEnabled
        inputSpeed.ridiculousEnabled = settings.classic.ridiculousSpeedEnabled
        updatePerformanceBudget()
        session.applySettings(settings.classic)
        playfieldView.displaySettings = settings.classic
        hudArtworkSource = nil
        renderCurrentFrame(force: true)
        updateHUD()
        view.setNeedsLayout()
    }

    func flushControllerFrameUpdates() {
        let candidates = controllerRenderPending ? renderCurrentFrame(force: true, presentationOnly: !controllerScenePending) : nil
        if controllerHUDPending {
            controllerHUDPending = false
            updateHUD(candidates: candidates)
        }
        if controllerCheckpointPending {
            controllerCheckpointPending = false
            saveCheckpoint(reason: .periodic)
        }
    }

    func updateHUD(layout: MobileHUDLayout? = nil, snapshot: MobileGameSnapshot? = nil, candidates: [MobileTargetCandidate]? = nil) {
        #if os(visionOS)
        spatialRevision += 1
        #endif
        #if os(tvOS)
        if pollingController { controllerHUDPending = true; return }
        #endif
        os_signpost(.begin, log: Self.performanceLog, name: "HUD and music")
        defer { os_signpost(.end, log: Self.performanceLog, name: "HUD and music") }
        let snapshot = snapshot ?? session.snapshot
        if session.isReadOnly {
            let visible = overlay.isHidden
            replaySkillInfo.update(visible ? session.replaySkillUses : [], tick: snapshot.tick,
                rate: session.ticksPerSecond, visible: visible)
            if !replayMoves.isHidden {
                let moves = session.replayMoveNavigation
                replayMoves.update(previous: moves.target(from: snapshot.tick, direction: -1) != nil,
                    next: moves.target(from: snapshot.tick, direction: 1) != nil)
            }
        }
        MobileMusic.shared.update(snapshot, attemptID: runID, active: session.activeLemmingCount, nukeRemainingTicks: session.nukeRemainingTicks, allNukePopped: session.allNukeExplosionsPlayed, ticksPerSecond: session.ticksPerSecond)
        MobileMusic.shared.setGameplayState(paused: paused, speed: speed, rewinding: rewindHeld, attemptID: runID)
        let resolved = layout ?? lastHUDLayout ?? hudLayout(insets: view.safeAreaInsets)
        if hudArtworkSource != gameSettings.classic.graphics {
            hud.skillIcons = snapshot.skills.indices.map { session.skillCursorFrame(control: $0).flatMap(MobileBitmapRenderer.image) }
            hud.authoredSkillIcons = session.authoredSkillIcons.flatMap { frames in
                let images = frames.compactMap(MobileBitmapRenderer.image)
                return images.count == frames.count ? images : nil
            }
            hud.monochrome = (session as? ClassicMobileSession)?.usesMonochromeHUDArtwork == true
            hudArtworkSource = gameSettings.classic.graphics
        }
        hud.replayLevel = session.isReadOnly ? summary : nil
        hud.counterStyle = gameSettings.classic.counterStyle
        hud.statusDetails = .init(lostCount: session.lostLemmingCount,
            deathCounter: FailureMoodDecision.deathCounter(saved: snapshot.saved,
                active: session.activeLemmingCount, unreleased: snapshot.total - snapshot.released,
                required: snapshot.required, total: snapshot.total,
                isComplete: snapshot.isComplete, didWin: snapshot.didWin), engineIdentifier: session.engineIdentifier, clockLimitSeconds: clockLimitSeconds, populationLimit: populationLimit)
        hud.update(
            layout: resolved,
            snapshot: snapshot,
            selectedSkill: selectedControl,
            paused: paused,
            speed: inputSpeed.target,
            endRunArmed: false,
            panel: session.panelFrame,
            pressedPanel: (session as? Lemmings3MobileSession)?.pressedPanelFrame,
            readOnly: session.isReadOnly, forumDaily: isForumDaily,
            forumDailyNukeAllowed: ((session as? Lemmings2MobileSession)?.forumAllowsNuke == true || (session as? NeoLemmixMobileSession)?.forumAllowsNuke == true || (session as? Lemmings3MobileSession)?.forumAllowsNuke == true)
        )
        updatePlayfieldAccessibility(snapshot: snapshot, candidates: candidates)
    }

    /** Keeps non-visual target selection and assignment available to assistive input. */
    func updatePlayfieldAccessibility(snapshot: MobileGameSnapshot? = nil, candidates: [MobileTargetCandidate]? = nil) {
        let snapshot = snapshot ?? session.snapshot
        let candidates = candidates ?? session.targetCandidates(for: selectedControl)
        var eligibleCount = 0, precedingCount = 0, selected: MobileTargetCandidate?
        for candidate in candidates where candidate.assignment == .eligible {
            eligibleCount += 1
            if let highlightedTarget {
                if candidate.id < highlightedTarget.id { precedingCount += 1 }
                if candidate.id == highlightedTarget.id { selected = candidate }
            }
        }
        let skillName = snapshot.skills.indices.contains(selectedControl)
            ? SkillVocabulary.title(snapshot.skills[selectedControl].name) : L10n.text("selected skill")
        #if os(tvOS)
        let selectedIndex = selected.flatMap { actor in
            TVTargetLock.eligibleOrder(candidates).firstIndex { $0.id == actor.id }
        }
        #else
        let selectedIndex = selected == nil ? nil : precedingCount
        #endif
        let language = L10n.interface.language
        let summary = AccessibilitySummary(language: language, count: eligibleCount, selectedIndex: selectedIndex, skill: skillName,
            position: selected?.point, direction: selected?.direction)
        if accessibilitySummary != summary {
            accessibilitySummary = summary
            if let selectedIndex, let selected {
                let facing = selected.direction < 0 ? L10n.text("Left") : L10n.text("Right")
                playfieldView.accessibilityValue = L10n.text("Eligible lemming \(selectedIndex + 1) of \(eligibleCount). Skill: \(skillName).")
                    + " \(facing). X \(Int(selected.point.x)), Y \(Int(selected.point.y))."
            } else {
                playfieldView.accessibilityValue = L10n.text("\(eligibleCount) eligible lemmings. Skill: \(skillName).")
            }
        }
        let active = overlay.isHidden && playState.canEdit && !snapshot.isComplete && !isChoosingToolDirection
            && lifecycle.isForeground && !lifecycle.isInterrupted && !deskClockVisible
        let canAssign = active && !session.isReadOnly && !fanMode && highlightedTarget?.state == .eligible
        let actions = AccessibilityActions(hasTargets: active && eligibleCount > 0,
            canShuffle: active && !paused && playfieldView.djShuffle?.available() == true,
            canChangeGraphics: active && playfieldView.cycleGraphics?.available() == true,
            assignmentID: canAssign ? selected?.id : nil, control: selectedControl, skill: skillName, language: language)
        guard actions != accessibilityActions else { return }
        let previous = accessibilityActions
        accessibilityActions = actions
        if previous?.language != language { targetActions.removeAll(keepingCapacity: true) }
        if !actions.hasTargets {
            targetActions[.previous] = nil
            targetActions[.next] = nil
        } else if targetActions[.previous] == nil {
            targetActions[.previous] = UIAccessibilityCustomAction(name: L10n.text("Previous eligible lemming")) { [weak self] _ in
                self?.moveAccessibleTarget(-1) ?? false
            }
            targetActions[.next] = UIAccessibilityCustomAction(name: L10n.text("Next eligible lemming")) { [weak self] _ in
                self?.moveAccessibleTarget(1) ?? false
            }
        }
        if previous?.control != actions.control || previous?.skill != actions.skill || previous?.assignmentID != actions.assignmentID {
            targetActions[.assign] = nil
        }
        if let id = actions.assignmentID, targetActions[.assign] == nil {
            targetActions[.assign] = UIAccessibilityCustomAction(name: L10n.text("Assign \(skillName)")) { [weak self] _ in
                guard let self, self.selectedControl == actions.control, self.highlightedTarget?.id == id else { return false }
                self.cancelSeek()
                return self.performAssignment(requestedID: id)
            }
        }
        if !actions.canShuffle { targetActions[.shuffle] = nil }
        else if targetActions[.shuffle] == nil {
            targetActions[.shuffle] = UIAccessibilityCustomAction(name: L10n.text("DJ shuffle")) { [weak self] action in
                guard let self, self.targetActions[.shuffle] === action, self.overlay.isHidden, !self.paused else { return false }
                return self.playfieldView.djShuffle?.activate() ?? false
            }
        }
        if !actions.canChangeGraphics { targetActions[.graphics] = nil }
        else if targetActions[.graphics] == nil {
            targetActions[.graphics] = UIAccessibilityCustomAction(name: L10n.text("Graphics")) { [weak self] action in
                guard let self, self.targetActions[.graphics] === action, self.overlay.isHidden else { return false }
                return self.playfieldView.cycleGraphics?.activate() ?? false
            }
        }
        let targets = TargetAction.allCases.compactMap { targetActions[$0] }
        playfieldView.accessibilityCustomActions = targets.isEmpty ? nil : targets
    }

    /** Selects an eligible target and announces its position in the current skill's target list. */
    func moveAccessibleTarget(_ direction: Int) -> Bool {
        cancelSeek()
        guard focusTarget(direction: direction), highlightedTarget?.state == .eligible else { return false }
        UIAccessibility.post(notification: .announcement, argument: playfieldView.accessibilityValue)
        return true
    }

    private func configureOverlay() {
        overlayBackdrop.backgroundColor = .black
        overlayBackdrop.isOpaque = true
        overlayBackdrop.isUserInteractionEnabled = false
        overlayBackdrop.accessibilityElementsHidden = true
        overlayBackdrop.frame = view.bounds
        overlayBackdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlayBackdrop.isHidden = overlay.isHidden
        view.addSubview(overlayBackdrop)
        overlay.delegate = self
        overlay.onViewportChange = { [weak self] in self?.overlayCanvas.viewportDidScroll() }
        overlay.backgroundColor = .black
        overlay.accessibilityViewIsModal = true
        overlay.addSubview(overlayCanvas)
        overlayCanvas.onAction = { [weak self] id in
            if id == "resultAward" { self?.showResultAchievement(); return }
            if id == "levelBoardMetric" { self?.onLevelLeaderboardMetric?(); return }
            guard let self, let index = Int(id), self.overlayActions.indices.contains(index) else { return }
            self.overlayActions[index]()
        }
        view.addSubview(overlay)
        achievementScroll.backgroundColor = .black
        achievementScroll.isHidden = true
        achievementScroll.addSubview(achievementCanvas)
        view.addSubview(achievementScroll)
        globalNavigation.onHome = { [weak self] in self?.leaveToMainMenu() }
        globalNavigation.onBack = { [weak self] in self?.overlayCanvas.goBack() }
        overlayCanvas.globalNavigation = globalNavigation
        globalNavigation.onSecondary = { [weak self] in self?.pausePlay(showControls: true) }
        view.addSubview(globalNavigation)
        settingsTabs.onAction = { [weak self] in self?.overlayCanvas.onAction?($0) }
        overlayCanvas.settingsTabs = settingsTabs
        view.addSubview(settingsTabs)
        #if os(iOS)
        let backGesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(menuEdgeBack(_:)))
        backGesture.edges = .left
        backGesture.isEnabled = !overlay.isHidden
        view.addGestureRecognizer(backGesture)
        menuBackGesture = backGesture
        #endif
    }

    #if os(iOS)
    @objc private func menuEdgeBack(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard gesture.state == .ended, !overlay.isHidden, !displayUpdatesSuspended,
              gesture.translation(in: view).x > 60 || gesture.velocity(in: view).x > 500 else { return }
        overlayCanvas.goBack()
    }
    #endif

    func returnToResult() {
        guard completionPresented else { pausePlay(showControls: true); return }
        guard !completionActions.isEmpty else {
            showRecoveryOverlay(title: L10n.text("SAVE FAILED")) { [weak self] in
                self?.completionPresented = false
                self?.presentCompletion()
            }
            return
        }
        if recordSaveError != nil { showCustomOverlay(title: completionTitle, details: [], actions: completionActions) }
        else { showOverlay(title: completionTitle, actions: completionActions, results: true) }
    }

    func showRecoveryOverlay(title: String, retry: @escaping () -> Void) {
        displayUpdatesSuspended = false
        updateDisplayLinkState()
        showCustomOverlay(title: title, details: [], actions: [])
        overlayCanvas.page = GameRecoveryArt.page(title: title, includesMenu: false)
        overlayCanvas.onAction = { [weak self] id in
            guard let self else { return }
            switch id {
            case "retry": retry()
            case "back": self.pausePlay(showControls: true)
            case "menu": self.leaveKeepingCheckpoint(.menu)
            default: break
            }
        }
        layoutOverlay()
    }

    private func leaveKeepingCheckpoint(_ destination: MobileGameExitAction) {
        leaveRequestID = UUID()
        displayUpdatesSuspended = true
        updateDisplayLinkState()
        suspendAudio()
        MobileMusic.shared.retireAttempt(runID)
        onExit?(destination)
    }

    /// `ghostOnly` reveals the solution as a ghost over the live attempt and stays in the game.
    func showReplay(document: Data, solution: Bool = false, ghostOnly: Bool = false) {
        do {
            if solution, ghostOnly, retainedSolution != nil { showGhostSolution(); return }
            if solution, retainedSolution != nil { selectSolutionMode(.solution); return }
            guard let replay = try session.makeReplaySession(document: document) else { return }
            // Watching an attempt keeps the Hot Seat ghosts it was played against. Solutions have none.
            if !solution { replay.hotSeatGhosts = session.hotSeatGhosts }
            let player = MobileGameViewController(summary: summary, session: replay,
                checkpointStore: checkpointStore, restoredCheckpoint: nil, turn: turn, settingsProfileID: settingsProfileID)
            #if os(visionOS)
            player.makeSpatialPlayfield = makeSpatialPlayfield
            #endif
            player.musicContext = musicContext
            if solution {
                if let classic = session as? ClassicMobileSession {
                    let verifiedReplay = try JSONDecoder().decode(ClassicDOSReplay.self, from: document)
                    _ = classic.installGhostSolution(verifiedReplay)
                }
                retainedSolution = player
                player.solutionGame = self
                if ghostOnly { showGhostSolution() } else { selectSolutionMode(.solution) }
                return
            }
            pausePlay(showControls: false)
            player.modalPresentationStyle = .fullScreen
            present(player, animated: false)
        } catch {
            showOverlay(title: error.localizedDescription,
                actions: [(L10n.text("BACK"), { [weak self] in self?.pausePlay(showControls: true) })])
        }
    }

    func selectSolutionMode(_ mode: SolutionReplayMode) {
        if solutionGame != nil {
            if mode == .game { returnToSolutionGame() }
            return
        }
        guard mode == .solution, let replay = retainedSolution, presentedViewController == nil else { return }
        solutionReturnReady = playState.phase == .ready
        pausePlay(showControls: false)
        if solutionReturnReady { playState = MobilePlayState() }
        inputAdapter.reset()
        solutionSelector.resetActivation()
        replay.loadViewIfNeeded()
        replay.pausePlay(showControls: true)
        replay.inputAdapter.reset()
        replay.solutionSelector.resetActivation()
        replay.modalPresentationStyle = .fullScreen
        present(replay, animated: false)
        view.setNeedsLayout()
    }

    func inheritSolution(from previous: MobileGameViewController) {
        guard let replay = previous.retainedSolution,
              session.engineIdentifier == previous.session.engineIdentifier,
              session.levelIdentifier == previous.session.levelIdentifier,
              session.levelFingerprint == previous.session.levelFingerprint,
              soloOwnerID == previous.soloOwnerID,
              turn?.owner == previous.turn?.owner, turn?.scope == previous.turn?.scope else { return }
        previous.retainedSolution = nil
        retainedSolution = replay
        if let classic = session as? ClassicMobileSession, let previousClassic = previous.session as? ClassicMobileSession {
            classic.inheritGhostSolution(from: previousClassic)
        }
        replay.solutionGame = self
        replay.pausePlay(showControls: false)
        replay.applyPresentationSettings(gameSettings)
        replay.musicContext = musicContext
        replay.inputAdapter.reset()
        replay.solutionSelector.resetActivation()
    }

    private func returnToSolutionGame() {
        guard let game = solutionGame else { return }
        pausePlay(showControls: false)
        inputAdapter.reset()
        solutionSelector.resetActivation()
        dismiss(animated: false) { [weak game] in
            guard let game else { return }
            game.inputAdapter.reset()
            game.solutionSelector.resetActivation()
            if game.solutionReturnReady {
                game.playState = MobilePlayState()
                game.showOverlay(title: game.summary.title, actions: [
                    (game.readyActionTitle, { [weak game] in game?.resumePlay() }),
                    (L10n.text("LIBRARY"), { [weak game] in game?.leaveToLibrary() }),
                ])
            } else { game.pausePlay(showControls: true) }
            game.view.setNeedsLayout()
        }
    }

    /// Turns the ghost on and returns to the paused game, where the selector shows its state.
    func showGhostSolution() {
        guard solutionGame == nil, let classic = session as? ClassicMobileSession, classic.hasGhostSolution else {
            pausePlay(showControls: true); return
        }
        classic.ghostSolutionEnabled = true
        pausePlay(showControls: true)
        renderCurrentFrame(force: true)
    }

    /// Shows or hides earlier Hot Seat turns. The choice is shared with the Hot Seat page and the Mac.
    func toggleHotSeatGhosts() {
        guard session.hotSeatGhosts != nil else { return }
        session.hotSeatGhosts?.hidden.toggle()
        onHotSeatGhostsVisible?(session.hotSeatGhosts?.hidden == false)
        renderCurrentFrame(force: true)
        if overlayCanvas.page.pause != nil { pausePlay(showControls: true) }
    }

    func toggleGhostSolution() {
        guard !solutionSelector.isHidden, solutionGame == nil,
              let classic = session as? ClassicMobileSession, classic.hasGhostSolution else { return }
        classic.ghostSolutionEnabled.toggle()
        solutionSelector.ghostEnabled = classic.ghostSolutionEnabled
        renderCurrentFrame(force: true)
    }

    private func layoutSolutionSelector() {
        let visible = hasSolutionPair && !overlay.isHidden
            && (overlayCanvas.page.pause != nil || playState.phase == .ready)
        solutionSelector.isHidden = !visible
        solutionSelector.accessibilityElementsHidden = !visible
        guard visible else {
            solutionSelector.focusedIndex = nil; solutionSelector.resetActivation()
            solutionPanelContentFrame = nil
            return
        }
        let fullDisplay = MobileSystemRegions.usesFullDisplay(in: view)
        let foldable = MobileSystemRegions.isFoldable(in: view)
        let region = fullDisplay ? view.bounds : MobileSystemRegions.menuFrame(in: view)
        let classic = session as? ClassicMobileSession
        solutionSelector.showsGhost = solutionGame == nil && classic?.hasGhostSolution == true
        solutionSelector.ghostEnabled = classic?.ghostSolutionEnabled == true
        let presentation = MobileSolutionSelectorArt.presentation(in: region,
            showsGhost: solutionSelector.showsGhost, style: MobileSolutionSwitchView.style,
            avoiding: foldable ? MobileSystemRegions.layoutObstructions(in: view) : [])
        solutionSelector.apply(presentation)
        solutionPanelContentFrame = presentation.content
        solutionSelector.mode = solutionGame == nil ? .game : .solution
        playfieldView.blockedInputFrames.append(playfieldView.convert(solutionSelector.frame, from: view))
        view.bringSubviewToFront(solutionSelector)
    }

    private func layoutReplayMoves(layout: MobileHUDLayout) {
        hud.replayMapFrame = nil
        #if os(tvOS)
        replayMoves.isHidden = true
        #else
        replayMoves.isHidden = !session.isReadOnly || !overlay.isHidden || session.replayMoveNavigation.ticks.isEmpty
        guard !replayMoves.isHidden else { return }
        guard let frame = ReplayMoveArt.frame(layout: layout) else { replayMoves.isHidden = true; return }
        replayMoves.frame = frame
        hud.replayMapFrame = ReplayMoveArt.mapFrame(in: frame)
        replayMoves.update(previous: session.replayMoveNavigation.target(from: session.snapshot.tick, direction: -1) != nil,
            next: session.replayMoveNavigation.target(from: session.snapshot.tick, direction: 1) != nil)
        playfieldView.blockedInputFrames.append(playfieldView.convert(replayMoves.frame, from: view))
        view.bringSubviewToFront(replayMoves)
        #endif
    }

    private func clearRewindFrames() {
        rewindFrames.clear()
        rewindFrameGeometry = nil
        rewindFrameLease.release()
    }

    private func rememberRewindFrame(_ frame: MobilePixelFrame, tick: Int) {
        let process = ProcessInfo.processInfo
        guard !MobileDevicePerformance.constrained, !gameSettings.classic.reduceMotion,
              !UIAccessibility.isReduceMotionEnabled,
              !process.isLowPowerModeEnabled, process.thermalState != .serious,
              process.thermalState != .critical else { clearRewindFrames(); return }
        guard !paused, overlay.isHidden else { return }
        if let old = rewindFrameGeometry,
           old.width != frame.width || old.height != frame.height || old.rect != frame.renderedRect {
            clearRewindFrames()
        }
        rewindFrames.discard(after: tick)
        guard tick % 3 == 0 else {
            if !rewindFrameLease.reserve(bytes: rewindFrames.retainedBytes) { clearRewindFrames() }
            return
        }
        let bytes = frame.rgba.count + (frame.arrowGlints?.strength.count ?? 0)
        let memory = RuntimeMemoryBudget.shared
        let otherCaches = max(0, memory.retainedCacheBytes - rewindFrames.retainedBytes)
        let limit = min(rewindFrameLimit, max(0, memory.snapshot().cacheBytes / 2 - otherCaches))
        guard bytes > 0, bytes <= limit else { clearRewindFrames(); return }
        rewindFrames.trim(toBytes: limit - bytes)
        rewindFrames.record(tick: tick, frame: frame, bytes: bytes)
        guard rewindFrameLease.reserve(bytes: rewindFrames.retainedBytes) else { clearRewindFrames(); return }
        rewindFrameGeometry = (frame.width, frame.height, frame.renderedRect)
    }

    func cancelRewindPresentationForInput() {
        if rewindPresentationTask != nil { cancelSeek() }
    }

    func cancelSeek(clearRewindQueue: Bool = true) {
        if let task = rewindPresentationTask {
            task.cancel(); rewindPresentationTask = nil
            if let latestFrame { try? playfieldView.presentRewindFrame(latestFrame) }
        }
        if clearRewindQueue {
            rewindQueue.cancel()
            rewindPressAcceleration.reset()
        }
        seekGeneration = UUID()
        seekTask?.cancel(); seekTask = nil
        seekOperation?.cancel(); seekOperation = nil
    }

    @discardableResult private func startSeek(to tick: Int, backwardSteps: Int = 1, isQueuedRewind: Bool = false, completion: @escaping () -> Void) -> Bool {
        cancelSeek(clearRewindQueue: !isQueuedRewind)
        guard let operation = session.prepareSeek(to: max(session.earliestRewindTick, tick), backwardSteps: backwardSteps) else { return false }
        seekOperation = operation
        let generation = seekGeneration
        do {
            if try operation.advance() {
                seekOperation = nil
                completion()
                return true
            }
        } catch { seekOperation = nil; rewindQueue.cancel(); return false }
        seekTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // Return to the run loop between bounded reconstruction batches.
                do { try await Task.sleep(nanoseconds: 1_000_000) } catch { return }
                guard let self, self.seekGeneration == generation, self.lifecycle.isForeground,
                      !self.lifecycle.isInterrupted else { operation.cancel(); return }
                do {
                    if try operation.advance() {
                        self.seekOperation = nil; self.seekTask = nil
                        completion()
                        return
                    }
                } catch {
                    self.seekOperation = nil; self.seekTask = nil
                    self.rewindQueue.cancel()
                    return
                }
            }
        }
        return true
    }

    func seekSolutionMove(_ direction: Int, showPlayfield: Bool = false) {
        guard session.isReadOnly, let tick = session.replayMoveNavigation.target(from: session.snapshot.tick, direction: direction) else { return }
        pausePlay(showControls: false)
        _ = startSeek(to: tick) { [weak self] in
            guard let self else { return }
            self.completionPresented = false
            self.renderCurrentFrame(force: true)
            if showPlayfield {
                self.revealGameplayHUD()
                self.inputAdapter.reset()
                self.view.setNeedsLayout()
            } else { self.pausePlay(showControls: true) }
        }
    }

    func resumeSelectedView() {
        if session.isReadOnly, session.snapshot.isComplete {
            _ = startSeek(to: 0) { [weak self] in
                self?.completionPresented = false
                self?.resumePlay()
            }
            return
        }
        resumePlay()
    }

    func rewindFromPress(preciseFirstTap: Bool = false) {
        guard session.supportsRewind, overlay.isHidden, playState.canEdit,
              lifecycle.isForeground, !lifecycle.isInterrupted,
              !session.snapshot.isComplete || session.isReadOnly else { return }
        cancelPendingL3ToolDirection()
        if session.isReadOnly { completionPresented = false }
        pauseForPlanning()
        playfieldView.cancelInteraction()
        let ticks = rewindPressAcceleration.ticks(at: ProcessInfo.processInfo.systemUptime,
            ticksPerSecond: session.ticksPerSecond, preciseFirstTap: preciseFirstTap)
        queueRewind(ticks: ticks)
    }

    private func queueRewind(ticks: Int, backwardSteps: Int = 1) {
        if rewindQueue.targetTick == nil && rewindPresentationTask == nil { cancelSeek(clearRewindQueue: false) }
        let startTick = session.snapshot.tick
        guard rewindQueue.append(ticks: ticks, from: startTick,
                                 earliestTick: session.earliestRewindTick, backwardSteps: backwardSteps) else { return }
        let firstPress = rewindCueOrigin == nil
        if firstPress { rewindCueOrigin = startTick }
        updateRewindCue()
        // Show the tip after the cue so the notice can lay out around it.
        if firstPress { showControlTip(.rewind) }
        // Do not throw away reconstruction progress when another press arrives.
        if seekOperation == nil && rewindPresentationTask == nil { drainRewindQueue() }
    }

    private func drainRewindQueue() {
        guard let request = rewindQueue.takePending() else { return }
        let origin = latestFrame
        let geometryMatches = origin.map { frame in
            rewindFrameGeometry.map { $0.width == frame.width && $0.height == frame.height && $0.rect == frame.renderedRect } ?? false
        } ?? false
        let frames = geometryMatches ? rewindFrames.frames(from: session.snapshot.tick, through: request.tick,
                                                            maximumOriginGap: 2, maximumSampleGap: 6) : nil
        let started = startSeek(to: request.tick, backwardSteps: request.backwardSteps, isQueuedRewind: true) { [weak self] in
            guard let self else { return }
            self.rewindQueue.didCommit()
            self.session.finishInteractiveRewind(replayingMoves: self.gameSettings.classic.replayMovesAfterRewind)
            MobileMusic.shared.playRewind()
            self.effects.update(session: self.session, viewport: self.playfieldView.gameViewport, rewinding: true)
            self.clock.suspend()
            self.highlightedTarget = nil
            #if os(tvOS)
            self.tvTargetLock.clear()
            self.ensureTVPointer()
            #else
            self.previewPoint = nil
            #endif
            self.renderCurrentFrame(force: true)
            self.updateHUD()
            self.presentRewindFrames(frames, origin: origin)
        }
        if !started { rewindQueue.cancel() }
    }

    private func presentRewindFrames(_ frames: [MobilePixelFrame]?, origin: MobilePixelFrame?) {
        guard let frames, frames.count > 1, let origin, let destination = latestFrame,
              origin.width == destination.width, origin.height == destination.height,
              origin.renderedRect == destination.renderedRect,
              !MobileDevicePerformance.constrained,
              !gameSettings.classic.reduceMotion, !UIAccessibility.isReduceMotionEnabled,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else { finishRewindPresentation(); return }
        do { try playfieldView.presentRewindFrame(origin) }
        catch { finishRewindPresentation(); return }
        let playback = [origin] + frames + [destination]
        let duration = MobileRewindTiming.duration(frameCount: playback.count)
        rewindPresentationTask = Task { @MainActor [weak self] in
            let began = ProcessInfo.processInfo.systemUptime
            var previous = 0
            while previous < playback.count - 1 {
                do { try await Task.sleep(nanoseconds: 16_666_667) } catch { return }
                guard let self, !Task.isCancelled else { return }
                let process = ProcessInfo.processInfo
                if process.isLowPowerModeEnabled || process.thermalState == .serious || process.thermalState == .critical { break }
                let index = MobileRewindTiming.frameIndex(elapsed: process.systemUptime - began,
                                                         duration: duration, count: playback.count)
                guard index != previous else { continue }
                do { try self.playfieldView.presentRewindFrame(playback[index]) }
                catch { break }
                previous = index
            }
            guard let self, !Task.isCancelled else { return }
            self.rewindPresentationTask = nil
            if let latestFrame = self.latestFrame { try? self.playfieldView.presentRewindFrame(latestFrame) }
            self.finishRewindPresentation()
        }
    }

    /// Shows the destination as soon as a press arrives, then the committed tick.
    private func updateRewindCue() {
        guard let origin = rewindCueOrigin else { playfieldView.rewindCue = nil; return }
        let tick = rewindQueue.targetTick ?? session.snapshot.tick
        guard tick < origin else { clearRewindCue(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let speed = rewindHeld ? MobileHUDPress.rewindCueSpeed(heldFor: now - rewindStartedAt)
            : rewindPressAcceleration.cueSpeed(at: now)
        playfieldView.rewindCue = RewindCue(currentTick: tick, originTick: origin,
                                            ticksPerSecond: session.ticksPerSecond, speed: speed)
    }

    /// Forward play, a forward step or a new attempt ends the rewind cue.
    private func clearRewindCue() {
        rewindCueOrigin = nil
        playfieldView.rewindCue = nil
    }

    private func finishRewindPresentation() {
        updateRewindCue()
        if rewindQueue.targetTick != nil { drainRewindQueue() }
        else if !rewindHeld { saveCheckpoint(reason: .periodic) }
    }

    func setRewindHeld(_ held: Bool) {
        guard held != rewindHeld else { return }
        if held {
            guard session.supportsRewind, overlay.isHidden, playState.canEdit,
                  lifecycle.isForeground, !lifecycle.isInterrupted else { return }
            pauseForPlanning()
            playfieldView.cancelInteraction()
            if session.isReadOnly { completionPresented = false }
            highlightedTarget = nil
            #if os(tvOS)
            tvTargetLock.clear()
            #else
            previewPoint = nil
            #endif
            rewindStartedAt = ProcessInfo.processInfo.systemUptime
            rewindPressAcceleration.reset()
            // The TV trigger has already crossed its hold threshold. Touch begins immediately.
            #if os(tvOS)
            nextHeldRewindAt = rewindStartedAt + 0.08
            #else
            nextHeldRewindAt = rewindStartedAt + 0.35
            #endif
        }
        rewindHeld = held
        MobileMusic.shared.setGameplayState(paused: paused, speed: speed, rewinding: held, attemptID: runID)
        if held {
            queueRewind(ticks: Int((MobileHUDPress.rewindSeconds(heldFor: 0) * session.ticksPerSecond).rounded()))
        } else if rewindQueue.targetTick == nil {
            saveCheckpoint(reason: .periodic)
        }
        // Release stops adding distance; accepted seeks finish unless another action cancels them.
        updateHUD()
    }

    private func repeatHeldRewind() {
        let now = ProcessInfo.processInfo.systemUptime
        guard rewindHeld, now >= nextHeldRewindAt, session.supportsRewind, overlay.isHidden, playState.canEdit,
              lifecycle.isForeground, !lifecycle.isInterrupted else { return }
        nextHeldRewindAt = now + 0.08
        let elapsed = now - rewindStartedAt
        queueRewind(ticks: Int((MobileHUDPress.rewindSeconds(heldFor: elapsed) * session.ticksPerSecond).rounded()))
    }

    private func handleSteps(_ action: MobileHUDAction, count: Int) {
        guard count > 0, overlay.isHidden, playState.canEdit,
              lifecycle.isForeground, !lifecycle.isInterrupted,
              !session.snapshot.isComplete || (session.isReadOnly && action == .stepBackward) else { return }
        cancelPendingL3ToolDirection()
        switch action {
        case .step:
            guard playState.canStep else { return }
            cancelSeek()
            playfieldView.cancelInteraction()
            session.finishInteractiveRewind(replayingMoves: gameSettings.classic.replayMovesAfterRewind)
            var advanced = false
            for _ in 0..<count { guard session.stepForward() else { break }; advanced = true }
            guard advanced else { return }
            updateRewindCue()
            effects.update(session: session, viewport: playfieldView.gameViewport)
            clock.suspend()
            renderCurrentFrame(force: true)
            saveCheckpoint(reason: .periodic)
            updateHUD()
            if session.snapshot.isComplete { presentCompletion() }
        case .stepBackward:
            if session.isReadOnly { completionPresented = false }
            if !paused { pauseForPlanning() }
            playfieldView.cancelInteraction()
            queueRewind(ticks: count, backwardSteps: count)
        default: break
        }
    }

    func showPreparationError(_ message: String) {
        resetTransition()
        showOverlay(title: message, actions: [(L10n.text("LIBRARY"), { [weak self] in guard let self else { return }; MobileMusic.shared.retireAttempt(self.runID); self.onExit?(.library) })])
    }

    private func pauseSummary() -> MobilePauseSummary {
        let music = MobileMusic.shared
        let c = gameSettings.classic
        let musicState = !music.isEnabled ? L10n.text("Music off") : c.musicVolume == 0 ? L10n.text("Music muted")
            : lifecycle.isInterrupted || !lifecycle.isForeground ? L10n.text("Audio suspended")
            : c.gameplayMusicMotionEnabled && c.pauseMusicBeatOnly ? L10n.text("Music: beat only") : L10n.text("Music paused")
        let soundState = c.sound == .silent ? L10n.text("SFX off") : c.soundVolume == 0 ? L10n.text("SFX muted") : L10n.text("SFX \(Int(c.soundVolume * 100))%")
        return MobilePauseSummary(level: summary, snapshot: session.snapshot,
            activeCount: session.activeLemmingCount, ticksPerSecond: session.ticksPerSecond,
            speed: speed, assignedSkills: session.assignedSkillCount, supportsRewind: session.supportsRewind,
            usedRewind: session.usedRewind, isReplay: session.isReadOnly,
            soundtrack: music.currentSoundtrackName ?? music.soundtrack,
            track: music.currentTrackTitle, audio: musicState + "   /   " + soundState,
            usedBonusSkill: session.bonusSkillID != nil)
    }

    func showOverlay(title: String, actions: [(String, () -> Void)], results: Bool = false, pauseOverview: Bool = false,
                     customPage: GameFrontEnd.Page? = nil, previewImage: CGImage? = nil) {
        refreshControllerPage = nil
        hintRequestID = UUID()
        replayExportRequestID = UUID()
        inspectionHover.isHidden = true
        hoverInspection = nil
        hoverInspectionTick = nil
        replayMoves.isHidden = true
        replaySkillInfo.isHidden = true
        cancelPendingL3ToolDirection()
        playfieldView.suspendVisualEffects()
        selectionFade.reset()
        playfieldView.selectionSprite = nil
        hud.cancelHeldControls()
        nowPlaying.hide()
        clearAssignmentNotice()
        achievementTask?.cancel(); achievementTask = nil
        overlayCanvas.actionHelp = [:]
        if !results { celebrationTask?.cancel(); celebrationTask = nil }
        overlayCanvas.resultStars = results ? onResultAwards?().stars : nil
        overlayCanvas.onAction = { [weak self] id in
            if id == "resultAward" { self?.showResultAchievement(); return }
            if id == "levelBoardMetric" { self?.onLevelLeaderboardMetric?(); return }
            guard let self, let index = Int(id), self.overlayActions.indices.contains(index) else { return }
            self.overlayActions[index]()
        }
        overlayActions = actions.map { $0.1 }
        let snapshot = session.snapshot
        let ready = playState.phase == .ready
        let completed = results
        overlayCanvas.playerRole = completed ? .result : ready ? .next : .current
        let details: [String]
        if ready {
            details = [L10n.text("\(snapshot.total) Lemmings   Save \(snapshot.required)"),
                       snapshot.remainingSeconds.map { L10n.text("Time \($0 / 60):\(String(format: "%02d", $0 % 60))") } ?? L10n.text("No time limit")]
                + (session.bonusSkillID == nil ? [] : [L10n.text("Bonus skill used")])
        } else if completed {
            let awards = Set(resultAchievements.map(\.title))
            let elapsed = Double(snapshot.tick) / session.ticksPerSecond
            let time = "\(Int(elapsed) / 60):\(String(format: "%05.2f", elapsed.truncatingRemainder(dividingBy: 60)))"
            let recordTime = completionDetails.first { $0.hasPrefix(L10n.text("New time record")) }
            details = [L10n.text("Saved \(snapshot.saved)/\(snapshot.total)   Goal \(snapshot.required)"), recordTime ?? L10n.text("Time ") + time]
                + completionDetails.filter { !awards.contains($0) && !$0.hasPrefix(L10n.text("New time record")) }
        } else { details = [] }
        let heading = completed ? (snapshot.didWin ? L10n.text("Level complete") : L10n.text("Try again")) : (ready ? (turn?.ownerName ?? title) : title)
        let subtitle = summary.caption
        let wasHidden = overlay.isHidden
        overlayCanvas.page = customPage ?? .init(title: heading, subtitle: subtitle,
                                   details: (ready && turn == nil ? [] : [summary.title]) + details,
                                   footer: actions.enumerated().map { .init(String($0.offset), $0.element.0, enabled: $0.element.0 != levelSkipTitle || canSpendLevelSkip,
                                       primary: $0.offset == 0,
                                       backNavigation: completed && isJourneyBreak && $0.offset == 1 ? true : nil) },
                                   preview: ready || completed, footerColumns: completed && isJourneyBreak ? 3 : nil)
        if customPage == nil, !(ready && turn == nil), !completed { overlayCanvas.page.detailTitles = [0] }
        overlayCanvas.page.result = completed
        if completed {
            overlayCanvas.page.resultProgress = onResultProgress?()
            overlayCanvas.page.detailHeadings = [0]
            resultProgressTask?.cancel()
            if let refresh = onRefreshResultProgress {
                resultProgressTask = Task { [weak self] in
                    guard let progress = await refresh(), !Task.isCancelled, let self,
                          overlayCanvas.page.result, overlayCanvas.page.resultProgress != progress else { return }
                    overlayCanvas.page.resultProgress = progress
                    layoutOverlay()
                }
            }
            updateResultAchievements()
        }
        let isPause = pauseOverview && !ready && !completed
        if isPause {
            overlayCanvas.page = MobilePauseArt.page(pauseSummary(), actions: overlayCanvas.page.footer)
        }
        overlay.bounces = !isPause
        #if os(tvOS)
        // The overview has one Back target, so arrows scroll its noninteractive
        // statistics directly. Action menus retain normal directional focus.
        overlay.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        overlay.panGestureRecognizer.isEnabled = isPause && actions.count == 1
        #endif
        overlay.setContentOffset(.zero, animated: false)
        if let previewImage {
            overlayCanvas.preview = previewImage
            overlayCanvas.previewSource = nil
        } else if let frame = latestFrame {
            overlayCanvas.preview = MobileBitmapRenderer.image(frame)
            overlayCanvas.previewSource = menuPreviewSource(frame: frame)
        }
        overlay.isHidden = false
        if wasHidden {
            solutionSelector.focusedIndex = nil
            solutionSelector.resetActivation()
        }
        overlay.accessibilityViewIsModal = !hasSolutionPair
        playfieldView.isUserInteractionEnabled = false
        hud.isUserInteractionEnabled = false
        playfieldView.accessibilityElementsHidden = true
        hud.accessibilityElementsHidden = true
        layoutOverlay()
        if isPause && wasHidden && !UIAccessibility.isReduceMotionEnabled
            && !gameSettings.classic.reduceMotion && !gameSettings.classic.reduceFlashes {
            overlay.layer.removeAllAnimations()
            overlay.alpha = 0
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.overlay.alpha = 1
            }
        } else {
            overlay.layer.removeAllAnimations()
            overlay.alpha = 1
        }
        #if os(tvOS)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        #endif
        #if os(tvOS)
        updateTVPointer()
        #endif
        UIAccessibility.post(notification: .screenChanged, argument: overlayCanvas)
    }

    private func menuPreviewSource(frame: MobilePixelFrame) -> CGRect {
        if playState.phase == .ready {
            let source = MobileMenuPreview.sourceRect(frame: frame, origin: session.menuPreviewOrigin,
                                                     renderScale: session.renderScale)
            return CGRect(x: source.x, y: source.y, width: source.width, height: source.height)
        }
        let visible = playfieldView.gameViewport.visibleLevelRect
        return CGRect(x: (visible.x - (frame.renderedRect?.x ?? 0)) * session.renderScale,
                      y: (visible.y - (frame.renderedRect?.y ?? 0)) * session.renderScale,
                      width: visible.width * session.renderScale, height: visible.height * session.renderScale)
    }

    /// Keep the caller's page and actions together when opening a temporary page.
    func overlayReturnAction() -> () -> Void {
        guard !overlay.isHidden else { return { [weak self] in self?.pausePlay(showControls: true) } }
        let page = overlayCanvas.page
        let actions = overlayActions
        let controllerPage = refreshControllerPage
        let onAction = overlayCanvas.onAction
        let help = overlayCanvas.actionHelp
        let focus = overlayCanvas.focusedID
        let stars = overlayCanvas.resultStars
        let preview = overlayCanvas.preview
        let previewSource = overlayCanvas.previewSource
        let offset = overlay.contentOffset
        return { [weak self] in
            guard let self else { return }
            self.showOverlay(title: page.title, actions: [])
            self.overlayActions = actions
            self.refreshControllerPage = controllerPage
            self.overlayCanvas.page = page
            if page.result { self.overlayCanvas.page.resultProgress = self.onResultProgress?() }
            self.overlayCanvas.onAction = onAction
            self.overlayCanvas.actionHelp = help
            self.overlayCanvas.focusedID = focus
            self.overlayCanvas.resultStars = stars
            self.overlayCanvas.preview = preview
            self.overlayCanvas.previewSource = previewSource
            self.overlay.bounces = page.pause == nil
            #if os(tvOS)
            self.overlay.panGestureRecognizer.isEnabled = page.pause != nil && page.footer.count == 1
            #endif
            self.layoutOverlay()
            let maximum = max(0, self.overlay.contentSize.height - self.overlay.bounds.height)
            self.overlay.setContentOffset(CGPoint(x: offset.x, y: min(offset.y, maximum)), animated: false)
            #if os(tvOS)
            self.setNeedsFocusUpdate()
            self.updateFocusIfNeeded()
            #endif
            UIAccessibility.post(notification: .screenChanged, argument: self.overlayCanvas)
        }
    }

    func showCustomOverlay(title: String, details: [String], reading: Bool = false, list: Bool = false,
                           headings: Set<Int> = [], previewImage: CGImage? = nil, actions: [(String, () -> Void)]) {
        var page = GameFrontEnd.Page(title: title, details: details,
            footer: actions.enumerated().map { .init(String($0.offset), $0.element.0, primary: $0.offset == 0) },
            preview: previewImage != nil)
        page.previewFitsImage = previewImage != nil
        page.reading = reading; page.listDetails = list; page.detailHeadings = headings
        showOverlay(title: title, actions: actions, customPage: page, previewImage: previewImage)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === overlay, overlayCanvas.page.pause != nil {
            overlayCanvas.setNeedsLayout()
        }
    }

    private func clearSplitResult() {
        if showsSplitResult, overlayCanvas.page.result {
            overlayCanvas.resultStars = onResultAwards?().stars
        }
        achievementScroll.isHidden = true
        showsSplitResult = false
        overlayCanvas.splitResult = false
        hud.isHidden = false
        view.accessibilityElements = nil
    }

    private func layoutSplitResult(navigationBottom: CGFloat) -> CGRect? {
        guard overlayCanvas.page.result, !session.isReadOnly else { clearSplitResult(); return nil }
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let panes = MobileDisplayRegions.resultPanes(in: .init(x: safe.minX, y: safe.minY,
            width: safe.width, height: safe.height), avoiding: MobileSystemRegions.read(in: view)).map { pane in
                let top = max(pane.minY, min(pane.maxY, navigationBottom))
                return MobileRect(x: pane.minX, y: top, width: pane.width, height: pane.maxY - top)
            }
        guard panes.count == 2 else {
            let wasSplit = showsSplitResult
            clearSplitResult()
            if wasSplit { updateResultAchievements() }
            return nil
        }
        let firstPresentation = !showsSplitResult
        showsSplitResult = true
        overlayCanvas.splitResult = true
        overlayCanvas.resultStars = nil
        achievementTask?.cancel(); achievementTask = nil
        if !overlayCanvas.page.rows.isEmpty { overlayCanvas.page.rows = [] }
        overlayCanvas.actionHelp = [:]
        var items = onResultAchievements?() ?? []
        let titles = Set(items.map(\.title))
        let covered = titles.union([
            titles.contains(L10n.text("+1 LEVEL SKIP")) ? L10n.text("Level skip earned") : "",
            titles.contains(ArcadeLevelAchievement.betterRescue.title) ? L10n.text("New rescue record") : "",
            titles.contains(ArcadeLevelAchievement.fewerSkills.title) ? L10n.text("New skill record") : ""
        ])
        items += resultAchievements.filter { !covered.contains($0.title) }.map { .init($0.title, detail: $0.detail) }
        let page = MobileResultAchievementsArt.page(items)
        if achievementCanvas.page != page { achievementCanvas.page = page }
        achievementScroll.setViewportFrame(Self.cgRect(panes[1]))
        let size = achievementCanvas.size(width: achievementScroll.bounds.width, minimumHeight: achievementScroll.bounds.height)
        achievementCanvas.frame = CGRect(origin: .zero, size: size)
        achievementScroll.contentSize = size
        if firstPresentation { achievementScroll.contentOffset = .zero }
        achievementScroll.isHidden = false
        hud.isHidden = true
        overlay.accessibilityViewIsModal = false
        view.accessibilityElements = [globalNavigation, overlay, achievementScroll]
        return Self.cgRect(panes[0])
    }

    func layoutOverlay() {
        guard !overlay.isHidden else { return }
        /**
         * Covers the display while content avoids corners, cutouts and the hinge.
         */
        overlayBackdrop.frame = view.bounds
        let horizontalSettings = overlayCanvas.page.settingsTabs != nil
            && MobileSettingsTabsArt.usesTabs(width: view.bounds.width, height: view.bounds.height)
        if horizontalSettings, overlayCanvas.page.settingsIndex,
           let selected = overlayCanvas.page.settingsTabs?.first(where: { $0.selected }) {
            overlayCanvas.onAction?(selected.id)
            return
        }
        var region = MobileSystemRegions.menuFrame(in: view)
        if MobileSystemRegions.usesFullDisplay(in: view) { region = view.bounds }
        overlayCanvas.obstructionReferenceView = view
        overlayCanvas.viewportObstructions = MobileSystemRegions.isFoldable(in: view)
            ? MobileSystemRegions.layoutObstructions(in: view).map { CGRect(x: $0.frame.x, y: $0.frame.y, width: $0.frame.width, height: $0.frame.height) } : []
        layoutSolutionSelector()
        overlay.accessibilityViewIsModal = solutionSelector.isHidden
        if let content = solutionPanelContentFrame { region = content }
        globalNavigation.isHidden = false
        globalNavigation.isUserInteractionEnabled = !displayUpdatesSuspended
        globalNavigation.secondaryTitle = horizontalSettings || playState.phase == .ready || session.snapshot.isComplete
            || overlayCanvas.page.pause != nil ? nil : L10n.text("Pause menu")
        #if os(iOS) || os(visionOS)
        let staticHeading = MobileSystemRegions.isFoldable(in: view)
            && view.bounds.height > view.bounds.width && !horizontalSettings
        globalNavigation.headingTitle = staticHeading ? overlayCanvas.staticHeadingTitle : nil
        overlayCanvas.showsStaticHeading = staticHeading
        #else
        globalNavigation.headingTitle = nil
        overlayCanvas.showsStaticHeading = false
        #endif
        let previousBottom = region.maxY
        var navigationHeight = globalNavigation.height(for: region.width)
        var navigationFrame = CGRect(x: region.minX, y: horizontalSettings ? region.maxY - navigationHeight : region.minY,
                                     width: region.width, height: navigationHeight)
        if solutionPanelContentFrame != nil {
            navigationFrame = MobileSystemRegions.clearRow(navigationFrame, in: view)
            navigationHeight = globalNavigation.height(for: navigationFrame.width)
            navigationFrame.size.height = navigationHeight
        } else {
            navigationFrame = MobileSystemRegions.clearRow(navigationFrame, in: view)
            navigationHeight = globalNavigation.height(for: navigationFrame.width)
            navigationFrame.size.height = navigationHeight
            if let local = MobileSystemRegions.navigationFrame(in: view, height: navigationHeight, bottom: horizontalSettings) {
                navigationHeight = globalNavigation.height(for: local.width)
                navigationFrame = MobileSystemRegions.navigationFrame(in: view, height: navigationHeight, bottom: horizontalSettings) ?? navigationFrame
            }
        }
        globalNavigation.frame = navigationFrame
        globalNavigation.screenEdge = solutionPanelContentFrame == nil && MobileSystemRegions.usesFullDisplay(in: view)
            ? (horizontalSettings ? .bottom : .top) : []
        view.bringSubviewToFront(globalNavigation)
        if horizontalSettings { region.size.height = max(0, min(previousBottom, navigationFrame.minY) - region.minY) }
        else {
            region.origin.y = max(region.minY, navigationFrame.maxY)
            region.size.height = max(0, previousBottom - region.minY)
        }
        if let resultPane = layoutSplitResult(navigationBottom: region.minY) { region = resultPane }
        overlayCanvas.usesBottomSettingsNavigation = horizontalSettings
        settingsTabs.tabs = overlayCanvas.page.settingsTabs ?? []
        settingsTabs.isHidden = !horizontalSettings || settingsTabs.tabs.isEmpty
        settingsTabs.isUserInteractionEnabled = !displayUpdatesSuspended
        if !settingsTabs.isHidden {
            var height = settingsTabs.height(for: region.width)
            var tabFrame = MobileSystemRegions.clearRow(CGRect(x: region.minX, y: region.minY, width: region.width, height: height), in: view)
            height = settingsTabs.height(for: tabFrame.width)
            tabFrame = MobileSystemRegions.clearRow(CGRect(x: region.minX, y: region.minY, width: region.width, height: height), in: view)
            settingsTabs.frame = tabFrame
            region.origin.y += height
            region.size.height = max(0, region.height - height)
            view.bringSubviewToFront(settingsTabs)
        }
        var scrollFrame = region
        #if os(iOS) || os(visionOS)
        let extendsPortraitViewport = view.bounds.height > view.bounds.width
            && view.bounds.width < 600 && achievementScroll.isHidden
            && !MobileSystemRegions.read(in: view).contains { $0.kind == .division }
        if extendsPortraitViewport {
            let top = staticHeading ? globalNavigation.frame.maxY : view.bounds.minY
            scrollFrame.origin.y = top
            scrollFrame.size.height = max(0, view.bounds.maxY - top)
        }
        #endif
        overlay.setViewportFrame(scrollFrame)
        let size = overlayCanvas.size(width: max(280, region.width), minimumHeight: region.height)
        let contentTop = max(0, region.minY - scrollFrame.minY)
        let contentBottom = max(0, scrollFrame.maxY - region.maxY)
        overlay.unobscuredInsets = UIEdgeInsets(top: contentTop, left: 0, bottom: contentBottom, right: 0)
        overlayCanvas.frame = CGRect(x: 0, y: contentTop, width: size.width, height: size.height)
        overlay.contentSize = CGSize(width: size.width, height: contentTop + size.height + contentBottom)
        #if os(tvOS)
        overlay.isScrollEnabled = !overlayCanvas.page.televisionGrid
        if !overlay.isScrollEnabled { overlay.contentOffset = .zero }
        #endif
        overlay.accessibilityViewIsModal = false
        view.accessibilityElements = horizontalSettings
            ? (settingsTabs.isHidden ? [] : [settingsTabs]) + [overlay, globalNavigation]
            : [globalNavigation] + (solutionSelector.isHidden ? [] : [solutionSelector]) + [overlay]
                + (achievementScroll.isHidden ? [] : [achievementScroll])
    }

    private static func cgRect(_ rect: MobileRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    #if os(iOS)
    override func loadView() {
        if #available(iOS 27.1, *) { view = MobileRegionTrackingView() }
        else { super.loadView() }
    }
    #endif
}
#endif
