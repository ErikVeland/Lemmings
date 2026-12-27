#if os(macOS)
import AppKit
import AVFoundation
import GameController
import LemmingsAppCore
import LemmingsAudio
import LemmingsGameArt
import LemmingsMobileCore
import WidgetKit
import UniformTypeIdentifiers
import NxlvKit
#if !ULTIMATE_LEMMIX_STORE
import Sparkle
#endif

let displayInterval = 1.0 / 60.0
let contentPathKey = "ClassicDataDirectory"
let gamePathsKey = "ClassicGameDirectories"
let stylesPathKey = "NeoLemmixStylesDirectory"
let neoLevelsPathKey = "NeoLemmixLevelsDirectory"
let progressKey = "ModernCampaignProgress"
let musicPathKey = "MusicDirectory"
let musicPresetKey = "MusicUsesModernPreset"
let macImageKey = "MacintoshDiskImage"
let flowProgressKey = "ClassicGameProgress"
let settingsKey = "ClassicSettings"
let achievementProgressKey = "ClassicAchievementProgress"

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let launchStartedAt = ProcessInfo.processInfo.systemUptime
  private var preparingLaunch = false
  private var launchContentReady = false
  private var launchLoadingID: UUID?
  private var launchTask: Task<Void, Never>?
  private static let firstProfileKey = "FirstLaunchProfileCompleteV1"
  private weak var firstProfilePage: ArcadeView?
  private var introductionPack: NeoLemmixLibrary.Pack?

  private func traceLaunch(_ stage: String) {
    guard ProcessInfo.processInfo.environment["LEMMINGS_LAUNCH_TRACE"] == "1" else { return }
    let elapsed = ProcessInfo.processInfo.systemUptime - launchStartedAt
    FileHandle.standardError.write(Data(String(format: "LAUNCH %.3f %@\n", elapsed, stage).utf8))
  }

  private static let allLemmingsMenuTitle = LearningJourney.title
  private let updates = AppUpdates()
  private let releaseWelcome = ReleaseWelcome()
  private var window: NSWindow!
  private let playfield = PlayfieldView()
  private let supportEntitlements = SupportPurchaseEntitlements()
  private let panel = PanelView()
  private let crtView = CRTView()
  /// The plain view hierarchy, used when the tube is off.
  private var plainRoot: NSView?
  private var panelHeightConstraint: NSLayoutConstraint?
  private var tubeIsActive = false
  private let picker = GamePopUpButton()

  private var campaign: ClassicCampaign?
  private var grounds: [Int: ClassicGroundSet] = [:]
  private var specials: [Int: ClassicSpecialGraphic] = [:]
  private var loadedArtworkDirectory: URL?
  private var portArtworkFamily: String?
  /// Every imported game, in the order they were added.
  private var dataSets: [(set: ClassicDataSet, directory: URL)] = []
  private var dataSetIdentityCache: [String: String] = [:]
  private let gamePicker = GamePopUpButton()
  private var assets: ClassicMainDATAssets?
  private var macArtworkCache: [String: ClassicMacArtwork] = [:]
  private lazy var neoMacArtwork = GameResources.resourceURL.map { NeoLemmixMacArtwork(resources: $0) }
  private lazy var neoClassicSprites = GameResources.resourceURL.flatMap {
    try? ClassicMainDATAssets.load(from: $0.appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
  }
  private var contentDirectory: URL?
  private var stylesDirectory: URL?
  private var neoLevelsDirectory: URL?
  private var currentNeoStylesRoot: URL?
  /// The bundled CE packs come first, so a player's copy cannot replace them.
  private var neoLemmixSources: [NeoLemmixLibrary.Source] {
    [(try? BundledGameResources.neoLemmix(in: GameResources.bundle))
        ?? NeoLemmixStarter.librarySource(in: GameResources.resourceURL)].compactMap { $0 }
      + [neoLevelsDirectory.map { NeoLemmixLibrary.Source(levelsRoot: $0, stylesRoot: stylesDirectory) }]
        .compactMap { $0 }
  }

  private struct ForumDailyDesktop {
    let calendar: ClassicForumChallengeCalendar?
    let mixed: ForumMixedEvent
    let event: ClassicForumChallengeEvent?
    let archive: MobileForumDailyArchive
    let previousFlow: ClassicGameFlow?
    let previousGameIndex: Int
    let previousLevelIndex: Int
  }
  private var forumDaily: ForumDailyDesktop?
  private var session: (any GameSession)?
  private var timer: Timer?
  private var rewindTimer: Timer?
  private var rewindHeld = false
  private var backwardKeyTimer: Timer?
  private var backwardKeyHeld = false
  private var rewindOriginTick: Int?
  private var forwardTimer: Timer?
  private var forwardHeld = false
  private var forwardKeyTimer: Timer?
  private var forwardKeyHeld = false
  private var accumulator = 0.0
  private var lastStepTime: TimeInterval?
  private var isPaused = false {
    didSet { if isPaused && !oldValue { haptics.pause() } }
  }
  private var userPausedMusic = false
  private let speedControl = GameSpeedControl()
  private var isFastForward: Bool {
    get { speedControl.isFast }
    set { speedControl.setFast(newValue) }
  }
  private var countdownWarning = LastSecondsWarning()
  private let runMovie = RunMovie()
  private var replaySize = CGSize(width: 1280, height: 720)
  private let pointerCapture = GamePointerCapture()
  private let screenFlash = ExplosionHDRView(frame: .zero)
  /// True only for the transition that takes the launch straight to full screen.
  private var launchingFullScreen = false
  private var phase: GamePhase = .briefing {
    didSet { if phase != oldValue && phase != .playing { screenFlash.clear() } }
  }
  /// The whole game, from title to end.
  private var flow: ClassicGameFlow?
  // Keep loaded progress attached to its owner while the session selection changes.
  private var loadedFlowProgressKey: String?
  private var classicSelectionRecordsCampaignProgress = true
  private var launchChoice = 0
  private var launchMode: UnifiedGameLibrary.Mode = .quest
  private var library = UnifiedGameLibrary(entries: [])
  /// The player-facing families on the home screen. These group releases for
  /// browsing only. Saved progress and quest order keep their ClassicTitle
  /// identities.
  private enum HomeContentFamily: CaseIterable, Equatable {
    case classic
    case ohNo
    case holiday
    case ohYes
    case fan
    case neolemmix
    case lemmings2
    case lemmings3

    var displayName: String {
      switch self {
      case .classic: return L10n.text("Classic Lemmings")
      case .ohNo: return L10n.text("Oh No! More Lemmings")
      case .holiday: return L10n.text("Holiday Lemmings")
      case .ohYes: return L10n.text("Oh Yes! More Lemmings")
      case .fan: return L10n.text("Fan Lemmings")
      case .neolemmix: return L10n.text("NeoLemmix")
      case .lemmings2: return L10n.text("Lemmings 2")
      case .lemmings3: return Lemmings3Brand.current.displayName
      }
    }

    var menuName: String {
      let name = displayName
      if self == .ohNo, !name.hasSuffix("!") { return name + "!" }
      return name
    }

    var titles: [ClassicTitle] {
      switch self {
      case .classic: return [.lemmings]
      case .ohNo: return [.ohNoMoreLemmings]
      case .holiday:
        return [.xmasLemmings1991, .xmasLemmings1992,
          .holidayLemmings1993, .holidayLemmings1994]
      case .ohYes: return [.ohYesMoreLemmings]
      case .fan, .neolemmix: return []
      case .lemmings2: return [.lemmings2TheTribes]
      case .lemmings3: return [.lemmings3TheChronicles]
      }
    }

    static func family(
      for title: ClassicTitle?,
      kind: ClassicDataSet.Kind? = nil
    ) -> HomeContentFamily {
      if title == .ohYesMoreLemmings { return .ohYes }
      if let kind, case .scanned = kind { return .fan }
      guard let title else { return .fan }
      switch title {
      case .lemmings: return .classic
      case .ohNoMoreLemmings: return .ohNo
      case .xmasLemmings1991, .xmasLemmings1992,
           .holidayLemmings1993, .holidayLemmings1994:
        return .holiday
      case .ohYesMoreLemmings: return .ohYes
      case .lemmings2TheTribes: return .lemmings2
      case .lemmings3TheChronicles: return .lemmings3
      }
    }
  }
  private enum HomeMenuAction: Equatable {
    case resume
    case resumeSequence
    case fullQuest
    case neoStarter, neoReplay
    case collections
    case forumDaily
    case browse(HomeContentFamily)
    case play
    case hotSeat
    case profile
    case community
    case support
  }
  /// The title screen shows Play's routes and games instead of Home's destinations.
  private var homeShowsPlay = false
  private struct HomeMenuItem {
    let title: String
    let action: HomeMenuAction
    var gameStatus: String? = nil

    var menuTitle: String {
      switch action {
      case .fullQuest: return LearningJourney.title
      case .resumeSequence: return L10n.text("Resume route")
      case .resume: return L10n.text("Resume level")
      case .hotSeat: return L10n.text("Hot Seat")
      case let .browse(family): return family.menuName
      default: return title
      }
    }
  }
  private var homeGlobalSaved: Int?
  private var homeSavedRefreshTask: Task<Void, Never>?
  private var homeSavedLastRefreshAt = -Double.infinity
  private var activeTitle: ClassicTitle?
  private var sequelIsActive: Bool { nativeL2Window != nil || nativeL3Window != nil }
  private var classicContent: NSView?
  private var sequelCompletion: [ClassicTitle: Int] = [:]
  private var sequelProgressScope: (profile: String, seat: String?)?
  private var sequelProgressTask: Task<Void, Never>?
  private var settingsWindow: SettingsWindow?
  private lazy var ownedGameImport = OwnedGameImportWindow(
    library: OwnedGameLibrary(root: AppDistribution.ownedGamesDirectory),
    resourceLibrary: AppDistribution.ownedResourceLibrary)
  private var settings = ClassicSettings()
  private var settingsProfileID: String?
  private var audioMuted = false
  private var audioIsSleeping = false
  private var rankChoice = 0
  private var progress = ModernCampaignProgress()
  private var achievements = ClassicAchievementProgress()
  private let achievementsWindow = AchievementsWindow()
  private var arcadeBaseLevel: ArcadeLevel?
  private var arcadeLevel: ArcadeLevel? {
    get { arcadeBaseLevel.map { ExtraSkillMac.level($0, attemptID: arcadeRunID, profileID: arcadeProfileID) } }
    set { arcadeBaseLevel = newValue }
  }
  private var hintMap: CGImage?
  private var arcadeProfileID = ArcadeProfile.legacyID
  private var arcadeHotSeatID: String?
  private var arcadeRunID = UUID()
  private var arcadeReport: ArcadeReport?
  private var arcadeAutoPresent = true
  private let music = ModuleMusicPlayer()
  private let failureMood = FailureMoodTransition()
  private let completionGlow = RescueCelebrationTransition()
  private let failureMusic = FailureMusicTransition()
  private let nukeMood = NukeMusicSweep()
  /// Plays recordings the player supplied, as an alternative to the modules.
  private let soundtrack = SoundtrackPlayer()
  /// Mixes across the supplied soundtracks, moving on what the game does.
  private let dj = AdaptiveDJPlayer()
  /// Soundtracks found next to the modules, keyed by folder name.
  private var soundtrackLibrary: [String: [URL]] = [:]
  /// The artwork this level is drawn with. It differs from the chosen setting
  /// only while shuffle is on.
  private var levelGraphics: ClassicGraphicsSource?
  /// The soundtrack this level plays, on the same basis.
  private var levelMusic: ClassicMusicSource?
  private lazy var resultMusic = ResultMusicFade(module: music, recordings: soundtrack, dj: dj)
  private var needsAttemptMusic = false
  private var startedMusicIdentity: String?
  private var legacyMusicHandoffTask: Task<Void, Never>?
  private var legacyMusicHandoffPosition: Double?
  private var legacyMusicHandoffReversing = false
  private var legacyMusicRetryRunID: UUID?
  private let effects = SoundEffectPlayer()
  private let haptics = GameplayHaptics()

  /// Which fan level screen is showing, if any.
  ///
  /// Browsing sits on top of the title screen rather than inside the game
  /// flow. The flow tracks progress through the finished releases and is
  /// saved; wandering through hundreds of fan packs is not progress and does
  /// not belong in it.
  private enum FanScreen { case off, packs, levels }
  private var fanScreen: FanScreen = .off
  private var fanPacks: [URL] = []
  private var fanUpdateStatus = L10n.text("CHECKING FOR NEW PACKS")
  private var fanUpdateTask: Task<Void, Never>?
  private var fanEntries: [FanLevelLibrary.Entry] = []
  private var fanPack: URL?
  private var fanChoice = 0
  /// First row of the visible window, so a click maps back to the right item.
  private var fanWindowStart = 0
  /// Rows on screen at once. The menu font shrinks to fit whatever it is
  /// given, and hundreds of rows would shrink it to nothing.
  private static let fanRowsPerScreen = 12
  /// True while a fan level is on screen, which keeps the campaign flow from
  /// redrawing over it. A fan level has no flow: it is not part of any run.
  private var fanPlaying = false
  /// Levels still to play, when a whole pack was started at once.
  private var fanQueue: [FanLevelLibrary.Entry] = []
  private var fanQueueIndex = 0
  private enum LevelBrowserRoute {
    case classic(
      dataSetDirectory: URL,
      dataSet: ClassicDataSet,
      levelIndex: Int,
      sourceFingerprint: String?,
      sourceRevision: String)
    case fan(pack: URL, entry: FanLevelLibrary.Entry, archiveFingerprint: String)
    case neolemmix(
      level: NeoLemmixPackLevel,
      packRoot: URL,
      packID: String,
      packName: String,
      packRevision: String,
      stylesRoot: URL?)
    case lemmings2(
      root: URL,
      selection: Lemmings2PlayWindow.LevelSelection,
      expectedLevelID: String,
      sourceRevision: String)
    case lemmings3(
      root: URL,
      selection: Lemmings3PlayWindow.LevelSelection,
      expectedLevelID: String,
      sourceRevision: String)
  }
  private struct LevelBrowserClassicSource: Sendable {
    let dataSet: ClassicDataSet
    let directory: URL
    let sourceFingerprint: String?
    let sourceRevision: String?
    let isVerified: Bool
    var canonicalPackID: String? = nil
  }
  struct NativeBrowserProgressSnapshot: Equatable, Sendable {
    let profileID: String
    let hotSeatID: String?
    let lemmings2Root: URL?
    let lemmings2Progress: Data?
    let lemmings3Root: URL?
    let lemmings3Progress: [Int: Data]

    func matchesPersonalScope(for profileID: String, current: Self) -> Bool {
      hotSeatID == nil && current.hotSeatID == nil
        && self.profileID == profileID && current.profileID == profileID
        && lemmings2Root == current.lemmings2Root && lemmings3Root == current.lemmings3Root
    }
  }
  private struct LevelBrowserDiscovery: Sendable {
    let classic: [LevelBrowserClassicSource]
    let neoLemmixRoot: URL?
    let neoLemmix: [NeoLemmixLibrary.Pack]
    let lemmings2Root: URL?
    let lemmings2: [Lemmings2PlayWindow.BrowserLevel]
    let lemmings3Root: URL?
    let lemmings3: [Lemmings3PlayWindow.BrowserLevel]
    let nativeProgress: NativeBrowserProgressSnapshot
    let tribesCatalogue: Lemmings2PlayWindow.BrowserCatalogue?
    let chroniclesCatalogue: Lemmings3PlayWindow.BrowserCatalogue?

    init(
      classic: [LevelBrowserClassicSource],
      neoLemmixRoot: URL? = nil,
      neoLemmix: [NeoLemmixLibrary.Pack] = [],
      lemmings2Root: URL?,
      lemmings2: [Lemmings2PlayWindow.BrowserLevel],
      lemmings3Root: URL?,
      lemmings3: [Lemmings3PlayWindow.BrowserLevel],
      nativeProgress: NativeBrowserProgressSnapshot,
      tribesCatalogue: Lemmings2PlayWindow.BrowserCatalogue?,
      chroniclesCatalogue: Lemmings3PlayWindow.BrowserCatalogue?
    ) {
      self.classic = classic
      self.neoLemmixRoot = neoLemmixRoot
      self.neoLemmix = neoLemmix
      self.lemmings2Root = lemmings2Root
      self.lemmings2 = lemmings2
      self.lemmings3Root = lemmings3Root
      self.lemmings3 = lemmings3
      self.nativeProgress = nativeProgress
      self.tribesCatalogue = tribesCatalogue
      self.chroniclesCatalogue = chroniclesCatalogue
    }
  }
  private struct LevelBrowserFanDiscovery: Sendable {
    let fingerprint: String
    let entries: [FanLevelLibrary.Entry]
  }
  private struct LevelBrowserFanPackDiscovery: Sendable {
    let packID: String
    let fingerprint: String
    let entries: [FanLevelLibrary.Entry]
  }
  private struct PreparedClassicArtwork: Sendable {
    let grounds: [Int: ClassicGroundSet]
    let specials: [Int: ClassicSpecialGraphic]
    let assets: ClassicMainDATAssets?
    let directory: URL
    let portArtworkFamily: String?
  }
  private enum LevelBrowserClassicPreparation: Sendable {
    case ready(PreparedClassicArtwork)
    case failed(String)
  }
  private struct PreparedFanLevel: Sendable {
    let level: ClassicLevel
    let ground: ClassicGroundSet
    let special: ClassicSpecialGraphic?
    let assets: ClassicMainDATAssets
  }
  private enum LevelBrowserFanPreparation: Sendable {
    case ready(PreparedFanLevel)
    case failed(String)
  }
  private enum PlaylistEntryResolution {
    case available(LevelCatalogueEntry)
    case locked(LevelCatalogueEntry)
    case unavailable(LevelCatalogueEntry)
    case changed
    case missing

    var canStart: Bool {
      if case .available = self { return true }
      return false
    }
    var stateLabel: String {
      switch self {
      case .available: L10n.text("Available")
      case .locked: L10n.text("Locked")
      case .unavailable: L10n.text("Unavailable")
      case .changed: L10n.text("Changed")
      case .missing: L10n.text("Missing")
      }
    }
  }
  private static let levelCatalogueRevision = "1.2-runtime-v2"
  private var levelCatalogue = LevelCatalogue(revision: "1.2-runtime-v2", packs: [])
  private var levelBrowserRoutes: [LevelCatalogueIdentity: LevelBrowserRoute] = [:]
  private var neoInventory: NeoLemmixLibrary.Inventory?
  private var levelPreviewRequests: [LevelCatalogueIdentity: LevelPreviewRequest] = [:]
  private var levelBrowserPackFamilies: [String: HomeContentFamily] = [:]
  private var levelBrowserFanPacks: [String: URL] = [:]
  private var levelBrowserFanEntries: [String: [FanLevelLibrary.Entry]] = [:]
  private var levelBrowserInvalidFanPacks: Set<String> = []
  private var levelBrowserInvalidFanPackRevisions: [String: String] = [:]
  private var neoFanPacks: [FanLevelOrganisation.Pack] = []
  private var fanGroupPages: [FanLevelGroupPage] = []
  private var levelBrowserPackSelection: String?
  private var levelBrowserLevelSelections: [String: String] = [:]
  private var levelBrowserLoadTask: Task<Void, Never>?
  private var levelBrowserDiscoveryTask: Task<LevelBrowserDiscovery?, Never>?
  private var homeBackdropTask: Task<Void, Never>?
  private var homeBackdropKey: String?
  private var levelBrowserWarmTask: Task<LevelBrowserDiscovery?, Never>?
  private var levelBrowserWarmGeneration = UUID()
  private var preparedLevelBrowserDiscovery: LevelBrowserDiscovery?
  private var levelBrowserNativeProgress: (snapshot: NativeBrowserProgressSnapshot,
    completed: Set<LevelCatalogueIdentity>, tribes: Lemmings2PlayWindow.BrowserCatalogue?,
    chronicles: Lemmings3PlayWindow.BrowserCatalogue?)?
  private var levelBrowserFanLoadTask: Task<Void, Never>?
  private var levelBrowserFanDiscoveryTask: Task<LevelBrowserFanDiscovery?, Never>?
  private var levelBrowserLaunchTask: Task<Void, Never>?
  private var levelBrowserLaunchID: UUID?
  private weak var levelBrowserCurrentLevelPage: GameMenuPage?
  private weak var levelBrowserPackFilter: CatalogueFilterBar?
  private weak var levelBrowserPackPage: GameMenuPage?
  private weak var levelBrowserPackCarousel: LevelCoverFlowView?
  private var levelBrowserVisiblePackKeys: Set<String> = []
  private var communityPlaylists: CommunityPlaylists { HostedRankings.shared.playlists }
  private var playlistFanLoadTask: Task<Void, Never>?
  private var playlistFanDiscoveryTask: Task<([LevelBrowserFanPackDiscovery], Set<String>), Never>?
  private weak var playlistLibraryPage: GameMenuPage?
  private weak var playlistEditorPage: GameMenuPage?
  private var difficultyTask: Task<Void, Never>?
  private var difficultyCacheLoaded = false
  private var difficultyProfiles: [LevelCatalogueIdentity: DifficultyProfile] = [:]
  private var playlistEditorID: UUID?
  private var playlistLibrarySelection: String?
  private var playlistStoreCache: (profileID: String, store: LevelPlaylistStore)?
  private var playlistEntrySelections: [UUID: UUID] = [:]
  private var sequencePlaylistStore: LevelPlaylistStore?
  private var sequenceLaunchRunID: UUID?
  private var sequencePlayingIdentity: LevelCatalogueIdentity?
  private var muteItem: NSMenuItem?
  private var presetItem: NSMenuItem?
  private var resumeSavedRunItem: NSMenuItem?
  private var gamesMenu: NSMenu?
  private var levelsMenu: NSMenu?
  /// Set while an unofficial level is loaded, so retry reloads that file.
  private var currentNxlvURL: URL?
  private var neoArtworkContext: (level: NxlvLevel, resolution: NxlvStyleResolution)?
  private var neoArtworkGeneration = 0
  private var loadedNeoArtwork = NeoLemmixArtwork.Terrain.standard
  private var requestedNeoArtwork: NeoLemmixArtwork.Terrain { settings.neoLemmixArtwork.terrain }
  private var currentNeoCatalogueIdentity: LevelCatalogueIdentity?
  private var currentNeoPackName: String?
  private var nativeL2Window: Lemmings2PlayWindow?
  private var nativeL3Window: Lemmings3PlayWindow?

  private let recoveryStore = RunRecoveryStore()
  private var lastCheckpointTime = 0.0
  private var restoringCheckpoint = false
  #if PERFORMANCE_TESTS
  private var replayCaptureSeconds = 0.0
  #endif
  private var checkpointFan: FanRunRecovery?
  private var fanPackGraphics = true
  private var fanTextSteel = true
  private var fanLocalStyles = true
  private var fanHolidayStyles = true
  private var checkpointSourceURL: URL?
  private var checkpointLocation: (dataSetID: String, levelIndex: Int)?
  private var arcadeSequenceRecovery: SequenceRunRecovery?
  private var weeklyPlaying: WeeklyRescue.Round?
  private var weeklyActivityListener: AnyObject?
  private var pendingCommunityPlaylist: UUID?
  private var waitingForWeeklyActivity = false
  private var sequenceRecoveryFailed = false

  private var recoveryEngine: String { RunRecovery.bundledEngine }

  private func saveRunCheckpoint(immediately: Bool = false, waitForDisk: Bool = true) {
    if forumDaily != nil {
      let now = ProcessInfo.processInfo.systemUptime
      guard immediately || now - lastCheckpointTime >= 5 else { return }
      do { try saveForumDailyCheckpoint(); lastCheckpointTime = now }
      catch { setStatus(L10n.text("Daily challenge save failed: \(error.localizedDescription)")) }
      return
    }
    guard !sequenceRecoveryFailed, weeklyPlaying == nil else { return }
    if let nativeL2Window { nativeL2Window.saveCheckpoint(immediately: immediately, waitForDisk: waitForDisk); return }
    if let nativeL3Window { nativeL3Window.saveCheckpoint(immediately: immediately, waitForDisk: waitForDisk); return }
    let atBriefing: Bool
    if case .briefing? = flow?.screen { atBriefing = true } else { atBriefing = false }
    guard !restoringCheckpoint, !sequelIsActive, (phase == .playing || atBriefing),
      let session, !session.isComplete, session.currentTick >= 0, !recoveryEngine.isEmpty,
      let fingerprint = arcadeLevel?.conditions?.levelFingerprint else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard immediately || now - lastCheckpointTime >= 5 else { return }
    var checkpoint: RunRecovery
    var prepareStateHash: (@Sendable () throws -> String)?
    if let classic = session as? ClassicSession, let location = checkpointLocation {
      let captured = classic.simulation
      prepareStateHash = { ClassicDOSReplayRecorder.stateHash(of: captured) }
      checkpoint = RunRecovery(engine: recoveryEngine, profileID: arcadeProfileID, runID: arcadeRunID,
        dataSetID: location.dataSetID, levelIndex: location.levelIndex,
        levelFingerprint: fingerprint, initialStateHash: classic.initialStateHash, tick: classic.currentTick,
        events: classic.recoveryEvents, stateHash: "",
        usedRewind: classic.usedRewind, nukeCount: classic.nukeCount, rewindCount: classic.rewindCount,
        undoCount: classic.undoCount, selectedSkill: panel.selectedSkillIndex,
        scrollX: playfield.viewport.scrollX, scrollY: playfield.viewport.scrollY)
      checkpoint.classicState = captured
      checkpoint.fan = checkpointFan
      if checkpointFan != nil {
        checkpoint.fanPackGraphics = fanPackGraphics
        checkpoint.fanTextSteel = fanTextSteel
        checkpoint.fanLocalStyles = fanLocalStyles
        checkpoint.fanHolidayStyles = fanHolidayStyles
      }
      if checkpointFan != nil { checkpoint.sourcePath = checkpointSourceURL?.path }
    } else if let neo = session as? NeoLemmixSession, let url = checkpointSourceURL {
      checkpoint = RunRecovery(engine: recoveryEngine, profileID: arcadeProfileID, runID: arcadeRunID,
        dataSetID: "neolemmix", levelIndex: 0, levelFingerprint: fingerprint,
        initialStateHash: "verified-by-state-equality", tick: neo.currentTick, events: [], stateHash: "verified-by-state-equality",
        usedRewind: neo.usedRewind, nukeCount: neo.nukeCount, rewindCount: neo.rewindCount,
        undoCount: neo.undoCount, selectedSkill: panel.selectedSkillIndex,
        scrollX: playfield.viewport.scrollX, scrollY: playfield.viewport.scrollY)
      checkpoint.neo = neo.recovery; checkpoint.sourcePath = url.path
      checkpoint.neoPackID = currentNeoCatalogueIdentity?.packID
      checkpoint.neoLevelID = currentNeoCatalogueIdentity?.levelID
      checkpoint.neoPackName = currentNeoPackName
    } else { return }
    lastCheckpointTime = now
    checkpoint.hotSeatID = arcadeHotSeatID
    checkpoint.extraSkillUse = ArcadeStore.shared.records.extraSkillUse(attemptID: arcadeRunID, profileID: arcadeProfileID)
    checkpoint.sequence = arcadeSequenceRecovery
    checkpoint.fullQuest = launchMode == .quest
    recoveryStore.save(checkpoint, immediately: immediately && waitForDisk, coalescing: !immediately,
      prepareStateHash: prepareStateHash) { [weak self] message in
      self?.setStatus(L10n.text("Run recovery save failed: \(message)"))
    }
  }

  private var menuRecoveryHeader: RunRecoveryFile.Header?
  private var preparedRecovery: RunRecovery?
  private var menuRecovery: RunRecovery? {
    get {
      guard let header = menuRecoveryHeader else { return nil }
      if let preparedRecovery { return preparedRecovery }
      return try? recoveryStore.load(header, profileID: ArcadeStore.shared.playingProfileID,
                                     hotSeatID: ArcadeStore.shared.hotSeatID)
    }
    set {
      preparedRecovery = newValue
      menuRecoveryHeader = newValue.map { RunRecoveryFile.Header($0) }
    }
  }

  private func resumeMenuCheckpoint() {
    do {
      guard let header = menuRecoveryHeader,
            let checkpoint = try recoveryStore.load(header, profileID: ArcadeStore.shared.playingProfileID,
                                                     hotSeatID: ArcadeStore.shared.hotSeatID) else {
        throw RunRecoveryError.changed
      }
      restoreRun(checkpoint)
    } catch {
      renderScreen()
      GameScreen.shared.message(L10n.text("Cannot read saved run"), detail: error.localizedDescription)
    }
  }

  @objc private func resumeSavedRun() {
    guard allowNavigationAwayFromSequence() else { return }
    saveRunCheckpoint(immediately: true)
    do {
      guard let checkpoint = try recoveryStore.latest(profileID: ArcadeStore.shared.playingProfileID, hotSeatID: ArcadeStore.shared.hotSeatID) else {
        GameScreen.shared.message(L10n.text("No saved run"), detail: L10n.text("A checkpoint is saved every five seconds during Classic, fan-level, NeoLemmix, sequel campaign or L2 practice play."))
        return
      }
      if phase == .playing && session?.isComplete == false && !panel.isMenuMode {
        GameScreen.shared.confirm(L10n.text("Resume saved run?"), detail: L10n.text("Your current attempt stays saved. The restored run starts paused."),
          actionTitle: L10n.text("Resume run"), owner: window) { [weak self] in self?.restoreRun(checkpoint) }
      } else { restoreRun(checkpoint) }
    } catch RunRecoveryError.busy {
      GameScreen.shared.message(L10n.text("Cannot read saved run"), detail: RunRecoveryError.busy.localizedDescription)
    } catch {
      // A run that can never load must not block Resume forever. Its bytes are moved aside, not deleted.
      GameScreen.shared.confirm(L10n.text("Cannot read saved run"), detail: error.localizedDescription,
        actionTitle: L10n.text("Discard saved run"), owner: window) { [weak self] in
          guard let self else { return }
          do { try self.recoveryStore.setAsideUnreadable() }
          catch { GameScreen.shared.message(L10n.text("Cannot discard saved run"), detail: error.localizedDescription) }
          self.renderScreen()
        }
    }
  }

  private func restoreRun(_ checkpoint: RunRecovery, fromBrowser identity: LevelCatalogueIdentity? = nil) {
    do {
      _ = try checkpoint.validated()
      // A newer engine must not strand a saved run. The session restores from
      // the saved inputs or state, and rejects only a state it cannot reproduce.
      guard checkpoint.profileID == ArcadeStore.shared.playingProfileID,
        checkpoint.hotSeatID == ArcadeStore.shared.hotSeatID else { throw RunRecoveryError.differentSession }
      if let fan = checkpoint.sequelFan {
        let selection = try SequelFanSelection.restore(fan)
        guard (selection.pack.engine == .lemmings2 && checkpoint.l2 != nil)
          || (selection.pack.engine == .lemmings3 && checkpoint.l3 != nil) else { throw RunRecoveryError.differentGame }
        saveRunCheckpoint(immediately: true)
        startSequelFanLevel(selection, recovery: checkpoint)
        return
      }
      if checkpoint.l2 != nil {
        guard let path = checkpoint.sourcePath else { throw RunRecoveryError.invalid }
        let next = try Lemmings2PlayWindow(root: URL(fileURLWithPath: path), recovery: checkpoint)
        saveRunCheckpoint(immediately: true)
        openNativeL2(recovered: next)
        return
      }
      if checkpoint.l3 != nil {
        guard let path = checkpoint.sourcePath else { throw RunRecoveryError.invalid }
        let next = try Lemmings3PlayWindow(root: URL(fileURLWithPath: path), recovery: checkpoint)
        saveRunCheckpoint(immediately: true)
        openNativeL3(recovered: next)
        return
      }
      let classicIndex = dataSetIndex(matching: checkpoint.dataSetID)
      if let fan = checkpoint.fan {
        if let base = fan.baseDataSetID, dataSetIndex(matching: base) == nil {
          throw RunRecoveryError.differentGame
        }
        guard let path = checkpoint.sourcePath, FileManager.default.fileExists(atPath: path) else {
          throw RunRecoveryError.differentGame
        }
        let entry = fan.queue[fan.index]
        _ = try FanLevelLibrary.level(.init(file: entry.file, section: entry.section, label: entry.label),
            in: URL(fileURLWithPath: path), includeTextSteel: checkpoint.fanTextSteel ?? false)
      } else if checkpoint.neo == nil {
        guard let index = classicIndex,
          dataSets[index].set.campaign.levels.indices.contains(checkpoint.levelIndex) else { throw RunRecoveryError.differentGame }
      } else {
        guard neoCheckpointLevel(checkpoint) != nil else { throw RunRecoveryError.differentGame }
      }
      saveRunCheckpoint(immediately: true)
      restoringCheckpoint = true
      defer {
        restoringCheckpoint = false
        refreshClassicLevelPickerAvailability()
      }
      if let identity {
        retainBrowserForReturn()
        browserPlayingIdentity = identity
        browserPlayingFingerprint = checkpoint.levelFingerprint
        browserResume = nil
        LevelHintWindow.shared.clearSolution()
        prepareLibrary(preservingMusic: true)
        sequencePlaylistStore = nil
      } else {
        returnToLibrary()
      }
      if let fan = checkpoint.fan, let path = checkpoint.sourcePath {
        if let base = fan.baseDataSetID, let index = dataSetIndex(matching: base) {
          gamePicker.selectItem(at: index); selectDataSet()
        }
        fanPack = URL(fileURLWithPath: path)
        let retained = try FanLevelLibrary.restoredQueue(
          fan.queue.map { .init(file: $0.file, section: $0.section, label: $0.label) },
          index: fan.index, in: fanPack!)
        fanQueue = retained.entries
        fanQueueIndex = retained.index
        fanEntries = FanLevelLibrary.entries(in: fanPack!)
        fanScreen = .off
        fanPackGraphics = checkpoint.fanPackGraphics ?? false
        fanTextSteel = checkpoint.fanTextSteel ?? false
        fanLocalStyles = checkpoint.fanLocalStyles ?? false
        fanHolidayStyles = checkpoint.fanHolidayStyles ?? false
        loadCurrentFanLevel()
        guard fanPlaying, phase == .briefing, let classic = session as? ClassicSession else { throw RunRecoveryError.differentGame }
        guard arcadeLevel?.conditions?.levelFingerprint == checkpoint.levelFingerprint
        else { throw RunRecoveryError.differentGame }
        _ = advanceFanPlay()
        try classic.restore(checkpoint)
      } else if checkpoint.neo != nil, let located = neoCheckpointLevel(checkpoint) {
        let identity = checkpoint.neoPackID.flatMap { packID in
          checkpoint.neoLevelID.map {
            LevelCatalogueIdentity(engine: .neolemmix, packID: packID, levelID: $0)
          }
        }
        loadNxlv(
          located.url,
          stylesDirectory: located.styles,
          catalogueIdentity: identity,
          packName: checkpoint.neoPackName)
        guard let neo = session as? NeoLemmixSession else { throw RunRecoveryError.differentGame }
        guard arcadeLevel?.conditions?.levelFingerprint == checkpoint.levelFingerprint
        else { throw RunRecoveryError.differentGame }
        try neo.restore(checkpoint)
      } else if let index = classicIndex {
        launchMode = .singleTitle; activeTitle = dataSets[index].set.title
        gamePicker.selectItem(at: index); selectDataSet()
        picker.selectItem(at: checkpoint.levelIndex); levelChanged()
        guard arcadeLevel?.conditions?.levelFingerprint == checkpoint.levelFingerprint
        else { throw RunRecoveryError.differentGame }
        if phase == .briefing { advancePhase() }
        guard let classic = session as? ClassicSession else { throw RunRecoveryError.differentGame }
        try classic.restore(checkpoint)
      }
      guard let restored = session else { throw RunRecoveryError.invalid }
      runMovie.discard()
      launchMode = checkpoint.fullQuest == true ? .quest : .singleTitle
      arcadeRunID = checkpoint.runID; arcadeProfileID = checkpoint.profileID; arcadeHotSeatID = checkpoint.hotSeatID
      try ExtraSkillMac.restore(checkpoint, level: arcadeBaseLevel)
      PrecisionZoomController.shared.start(attemptID: arcadeRunID, profileID: arcadeProfileID)
      syncPrecisionZoom()
      LevelCollections.record(currentCollectionEntry(), profileID: arcadeProfileID, attemptID: arcadeRunID)
      panel.selectedSkillIndex = checkpoint.selectedSkill
      playfield.viewport.scrollX = max(0, min(checkpoint.scrollX, Double(restored.levelWidth)))
      playfield.viewport.scrollY = max(0, min(checkpoint.scrollY, Double(restored.levelHeight)))
      isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
      lastCheckpointTime = 0
      syncPanelViewport(); playfield.needsDisplay = true; panel.needsDisplay = true
      updateStatus()
      window.makeFirstResponder(playfield)
    } catch {
      isPaused = true; panel.isPaused = true
      if case RunRecoveryError.differentSession = error {
        GameScreen.shared.message(L10n.text("Cannot restore run"), detail: error.localizedDescription)
        return
      }
      if case RunRecoveryError.busy = error {
        GameScreen.shared.message(L10n.text("Cannot restore run"), detail: error.localizedDescription)
        return
      }
      GameScreen.shared.confirm(L10n.text("Cannot restore run"), detail: error.localizedDescription,
        actionTitle: L10n.text("Discard saved run"), owner: window) { [weak self] in
          guard let self else { return }
          do { try self.recoveryStore.setAside(checkpoint.runID) }
          catch { GameScreen.shared.message(L10n.text("Cannot discard saved run"), detail: error.localizedDescription) }
          self.renderScreen()
        }
    }
  }

  private var cloudQuitPending = false
  private var cloudQuitStatusID: UUID?
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    saveRunCheckpoint(immediately: true); ClassicRouteRecorder.flush(); ArcadeStore.shared.flushPendingSaves()
    guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted",
          let libraryCloud, libraryCloud.enabled else { return .terminateNow }
    guard !cloudQuitPending else { return .terminateLater }
    cloudQuitPending = true
    cloudQuitStatusID = GameScreen.shared.beginLoading(owner: window,
      message: L10n.text("Syncing iCloud..."), showsIntro: false)
    let sync = Task { await libraryCloud.syncForLifecycle() }
    let deadline = Task {
      try? await Task.sleep(nanoseconds: 3_000_000_000)
      guard !Task.isCancelled, self.cloudQuitPending else { return }
      sync.cancel()
      libraryCloud.stop()
      self.cloudQuitPending = false
      if let statusID = self.cloudQuitStatusID { GameScreen.shared.endLoading(statusID) }
      self.cloudQuitStatusID = nil
      sender.reply(toApplicationShouldTerminate: true)
    }
    Task {
      await sync.value
      guard self.cloudQuitPending else { return }
      deadline.cancel()
      self.cloudQuitPending = false
      if let statusID = self.cloudQuitStatusID { GameScreen.shared.endLoading(statusID) }
      self.cloudQuitStatusID = nil
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  func applicationWillTerminate(_ notification: Notification) {
    launchTask?.cancel()
    GameScreen.shared.clearLoading()
    saveRunCheckpoint(immediately: true); ClassicRouteRecorder.flush(); ArcadeStore.shared.flushPendingSaves()
    UserResourceAccess.shared.stopAll()
  }

  private let cloudTransport = AppleGameProgressTransport()
  private var cloudProgress: GameCenterProgressSync?
  private let libraryCloudTransport = AppleCloudLibraryTransport()
  private var libraryCloud: CloudLibrarySync?
  private var libraryCloudView: CloudLibraryView?
  private var cloudAuthentication: NSViewController?
  private var cloudAuthenticationSheet: NSWindow?
  private func presentCloudAuthentication() {
    guard cloudCanImport, !preparingLaunch, window.attachedSheet == nil, let controller = cloudAuthentication else { return }
    cloudAuthentication = nil
    let sheet = NSWindow(contentViewController: controller)
    cloudAuthenticationSheet = sheet
    window.beginSheet(sheet)
  }
  private var cloudCanImport: Bool { firstProfilePage == nil && cloudGameIsIdle }
  private var cloudGameIsIdle: Bool {
    guard !sequelIsActive, phase != .playing else { return false }
    switch flow?.screen {
    case .title, .rankSelect, nil: return true
    default: return false
    }
  }
  private func classicWins(profileID: String, sessionID: String? = nil) -> GameProgressPreferences {
    var extra = GameProgressPreferences()
    for entry in dataSets {
      let set = entry.set
      guard let title = set.title, !dataSetID(entry).contains(":source-") else { continue }
      let legacy = dataSetClaimCount(for: set.legacyIdentifierKey) == 1
        ? "\(flowProgressKey).\(set.legacyIdentifierKey)" : nil
      extra.captureClassicWins(defaults: .standard, profileID: profileID, sessionID: sessionID,
        key: "\(flowProgressKey).\(set.identifierKey)", legacyKey: legacy, pack: "release/" + title.rawValue,
        ranks: ClassicGameFlow(campaign: set.campaign).ranks)
    }
    return extra
  }
  private func startCloudProgress() {
    let service = GameCenterProgressSync(store: ArcadeStore.shared, transport: cloudTransport)
    cloudProgress = service
    service.canImport = { [weak self] in self?.cloudCanImport == true }
    service.captureExtra = { [weak self] profileID in
      self?.classicWins(profileID: profileID) ?? .init()
    }
    service.onImported = { [weak self] in
      guard let self else { return }
      self.progress = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(progressKey))
        .flatMap { try? ModernCampaignProgress(encoded: $0) } ?? self.progress
      self.achievements = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(achievementProgressKey))
        .flatMap { try? JSONDecoder().decode(ClassicAchievementProgress.self, from: $0) } ?? self.achievements
      if self.dataSets.indices.contains(self.gamePicker.indexOfSelectedItem) {
        let entry = self.dataSets[self.gamePicker.indexOfSelectedItem]
        if let data = self.savedClassicProgressData(for: entry),
          let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) {
          self.flow?.restore(entry.set.migrateProgress(saved))
        }
      }
      self.refreshSequelProgress(); self.renderScreen()
    }
    let library = CloudLibrarySync(store: ArcadeStore.shared, transport: libraryCloudTransport)
    libraryCloud = library
    service.isEnabled = { [weak library] in library?.enabled == true }
    library.canImport = { [weak self] in
      guard let self, self.cloudGameIsIdle, self.window.attachedSheet == nil else { return false }
      let screen = GameScreen.shared
      if let page = self.firstProfilePage, screen.controllerPage(in: self.window) === page { return true }
      return !screen.isPresented || self.libraryCloudView.map { screen.contains($0) } == true
    }
    library.captureExtra = { [weak self] profileID, seatID in
      self?.classicWins(profileID: profileID, sessionID: seatID) ?? .init()
    }
    library.importSeats = { [weak self] seats in
      guard let self else { throw CancellationError() }
      for (host, sessions) in Dictionary(grouping: seats, by: \.host) {
        let queues = sessions.compactMap { seat in
          GameProgressPreferences.journeySession(profileID: host, sessionID: seat.id).map { (seat.id, $0) }
        }
        guard !queues.isEmpty else { continue }
        let store: LevelPlaylistStore
        if let cached = self.playlistStoreCache, cached.profileID == host { store = cached.store }
        else {
          store = try LevelPlaylistStore(profileID: host, recoveryHotSeatIDs: sessions.map(\.id),
            won: self.learningWins(profileID: host))
        }
        let notify = store.onChange
        store.onChange = nil
        defer { store.onChange = notify }
        for (id, queue) in queues {
          try store.importJourneySession(queue, hotSeatID: id, resolvedHandover: true)
        }
      }
    }
    library.onImported = { [weak self, weak service] restoredPrimary in
      if restoredPrimary, let self, let page = self.firstProfilePage {
        UserDefaults.standard.set(true, forKey: Self.firstProfileKey)
        self.firstProfilePage = nil
        GameScreen.shared.dismiss(page)
      }
      service?.onImported?()
    }
    library.onChange = { [weak self] in self?.libraryCloudView?.needsDisplay = true }
    ArcadeStore.shared.onProgressChanged = { [weak self, weak service, weak library] in
      self?.refreshPlayerControls()
      if self?.browserReturn == nil, self?.levelBrowserLaunchID == nil,
         self?.sequenceLaunchRunID == nil { self?.refreshBrowserProgress?() }
      library?.requestSync()
      if library?.enabled == true { service?.requestSync() }
    }
    cloudTransport.onChange = { [weak self, weak service] in
      if let sheet = self?.cloudAuthenticationSheet {
        sheet.sheetParent?.endSheet(sheet); sheet.close(); self?.cloudAuthenticationSheet = nil
      }
      service?.requestSync()
    }
    cloudTransport.start { [weak self] controller in self?.cloudAuthentication = controller; self?.presentCloudAuthentication() }
    library.start()
  }
  @objc private func showCloudSaves() {
    guard let libraryCloud else { return }
    let page = libraryCloudView ?? CloudLibraryView(sync: libraryCloud)
    libraryCloudView = page
    page.onBack = { [weak page] in
      if let page { GameScreen.shared.dismiss(page) }
      ArcadeWindow.shared.arcadeView.selectProfile(ArcadeStore.shared.records.activeProfile)
      ArcadeWindow.shared.arcadeView.needsDisplay = true
    }
    GameScreen.shared.present(page, owner: nativeL2Window?.window ?? nativeL3Window?.window ?? window, focus: page)
    libraryCloud.requestSync()
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    libraryCloud?.requestSync(immediately: true)
    openWaitingWeeklyActivity()
    if libraryCloud?.enabled != false { cloudProgress?.requestSync() }
    if AppDistribution.isStore { Task { await supportEntitlements.refresh() } }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    if AppDistribution.isStore { _ = DeveloperTipService.shared }
    preparingLaunch = true
    launchContentReady = false
    migrateStandaloneSaves()
    let needsFirstProfile = Self.needsFirstProfile(in: .current())
    traceLaunch("begin")
    if AppDistribution.isStore {
      UserResourceAccess.shared.restore()
      supportEntitlements.onChange = { [weak self] in
        guard let self, self.flow == nil, self.playfield.overlayTitle == L10n.text("LEMMINGS") else { return }
        self.playfield.overlayHomeIcons = self.homeSupportIcons(for: self.homeMenuItems())
        self.playfield.needsDisplay = true
      }
      supportEntitlements.start()
    }
    buildLaunchMenu()
    buildInterface()
    restoreSettings()
    launchLoadingID = GameScreen.shared.beginLoading(owner: window,
      message: L10n.text("Checking game files"), coversGameAtStartup: true)
    window.contentView?.layoutSubtreeIfNeeded()
    window.makeKeyAndOrderFront(nil)
    window.contentView?.displayIfNeeded()
    CATransaction.flush()
    traceLaunch("opening-screen-visible")
    #if APP_INTEGRATION_TESTS
    let permitsLaunchFullScreen = ProcessInfo.processInfo.environment["LEMMINGS_TEST_WINDOWS"] == "foreground"
    #else
    let permitsLaunchFullScreen = true
    #endif
    if permitsLaunchFullScreen && !window.styleMask.contains(.fullScreen) {
      launchingFullScreen = true
      traceLaunch("fullscreen-requested")
      window.toggleFullScreen(nil)
    }
    let resourceLibrary = AppDistribution.ownedResourceLibrary
    launchTask = Task { [weak self] in
      let installed = await Task.detached(priority: .userInitiated) {
        try? resourceLibrary.refreshBaseIfNeeded()
      }.value
      guard let self, !Task.isCancelled else { return }
      if let installed { try? GameResources.activate(bundleURL: installed.bundleURL) }
      await completeApplicationLaunch(needsFirstProfile: needsFirstProfile)
    }
  }

  private func completeApplicationLaunch(needsFirstProfile: Bool) async {
    AppDistribution.publishDeskClockArtwork()
    // Start scheduled update checks without waiting for the menu action.
    updates.onChange = { [weak self] in
      guard let self else { return }
      self.playfield.overlayAvailableUpdate = self.updates.availableVersion.map {
        let state = self.updates.isDownloading ? L10n.text("Downloading")
          : self.updates.isUpdateRequested ? L10n.text("Loading")
          : self.updates.isDownloaded ? L10n.text("ready to install") : L10n.text("available to download")
        return L10n.text("Version \($0) \(state)")
      }
      self.playfield.overlayUpdateIsBusy = self.updates.isBusy
      self.playfield.needsDisplay = true
    }
    updates.start()
    NotificationCenter.default.addObserver(self, selector: #selector(interfaceLanguageChanged),
                                          name: L10n.languageDidChange, object: nil)
    startCloudProgress()
    #if compiler(>=6.2)
    if #available(macOS 26, *), AppDistribution.isStore {
      weeklyActivityListener = WeeklyRescueActivityListener { [weak self] in
        guard let self else { return false }
        waitingForWeeklyActivity = true
        openWaitingWeeklyActivity()
        return true
      }
    }
    #endif
    AnonymousTelemetry.shared.onCountsChanged = { [weak self] in self?.homeSavedCountsChanged() }
    AnonymousTelemetry.shared.onSharingChanged = { HostedRankings.shared.countSharingChanged() }
    HostedRankings.shared.countSharingChanged()
    traceLaunch("interface")
    NotificationCenter.default.addObserver(self, selector: #selector(resumeAudioOutput),
      name: .AVAudioEngineConfigurationChange, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(musicLibrariesChanged), name: MusicLibrary.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(resourcesDidChange), name: GameResources.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(artworkSkinChanged), name: GameArtworkSkin.changed, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(suspendAudioOutput),
      name: NSWorkspace.willSleepNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wakeAudioOutput),
      name: NSWorkspace.didWakeNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(motionPreferenceChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(motionPreferenceChanged),
      name: NSApplication.didBecomeActiveNotification, object: nil)

    if let saved = UserDefaults.standard.string(forKey: contentPathKey) {
      contentDirectory = URL(fileURLWithPath: saved, isDirectory: true)
    }
    if let saved = UserDefaults.standard.string(forKey: stylesPathKey) {
      stylesDirectory = URL(fileURLWithPath: saved, isDirectory: true)
    }
    if let saved = UserDefaults.standard.string(forKey: neoLevelsPathKey) {
      neoLevelsDirectory = URL(fileURLWithPath: saved, isDirectory: true)
    }
    AnonymousTelemetry.shared.recordActiveDay()
    if GameResources.file("MacArtwork/lemmings/manifest.json") != nil,
      !UserDefaults.standard.bool(forKey: "PreferMacArtworkV1") {
      settings.graphics = .macintosh
      UserDefaults.standard.set(true, forKey: "PreferMacArtworkV1")
      if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: settingsKey) }
    }
    if let data = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(progressKey)),
      let saved = try? ModernCampaignProgress(encoded: data) {
      progress = saved
    }
    if let data = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(achievementProgressKey)),
      let saved = try? JSONDecoder().decode(ClassicAchievementProgress.self, from: data) {
      achievements = saved
    }
    if let saved = UserDefaults.standard.string(forKey: musicPathKey) {
      music.loadLibrary(at: URL(fileURLWithPath: saved, isDirectory: true))
    } else if let bundled = BundledGameResources.music("lemmings_music_mod", in: GameResources.bundle) {
      music.loadLibrary(at: bundled)
    }
    loadSoundtracks()
    if AppDistribution.isStore, settings.music == .amigaModules,
      music.library.isEmpty, !soundtrackLibrary.isEmpty {
      settings.music = .adaptiveDJ
      if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: settingsKey) }
    }
    applyAudioSettings()
    do {
      try effects.start()
      loadSoundEffects(for: settings.sound)
    } catch {
      setStatus(L10n.text("Sound unavailable: \(error.localizedDescription)"))
    }
    updateMusicButtons()

    traceLaunch("audio-prepared")
    FanLevelLibrary.Progress.seedBundledCounts()
    await loadContentForLaunch()
    guard !Task.isCancelled else { return }
    installKeyboardShortcuts()
    traceLaunch("content")
    startFanUpdates()
    startTimer()
    if needsFirstProfile { presentFirstProfile() }
    if let launchLoadingID { GameScreen.shared.endLoading(launchLoadingID) }
    launchLoadingID = nil
    launchContentReady = true
    launchTask = nil
    if let index = CommandLine.arguments.firstIndex(of: "--native-l2") {
      let path = index + 1 < CommandLine.arguments.count ? CommandLine.arguments[index + 1] : nil
      openNativeL2(path.flatMap { $0.hasPrefix("--") ? nil : URL(fileURLWithPath: $0) })
    }
    if let index = CommandLine.arguments.firstIndex(of: "--native-l3") {
      let path = index + 1 < CommandLine.arguments.count ? CommandLine.arguments[index + 1] : nil
      openNativeL3(path.flatMap { $0.hasPrefix("--") ? nil : URL(fileURLWithPath: $0) })
    }
    DispatchQueue.main.async { [weak self] in self?.finishLaunchPresentation() }
  }

  private func finishLaunchPresentation() {
    guard preparingLaunch, launchContentReady, !launchingFullScreen, window.isVisible else { return }
    window.contentView?.displayIfNeeded()
    CATransaction.flush()
    traceLaunch("first-frame")
    preparingLaunch = false
    openWaitingWeeklyActivity()
    traceLaunch("music-start")
    playMusicForCurrentLevel()
    warmLevelBrowserCatalogue()
    if firstProfilePage == nil, showsMainMenu, !sequelIsActive, !sequenceIsActive {
      ForumOnlineDesktopMenu.offerIfUndecided(archive:forumDesktopArchive,window:window) {}
    }
  }

  private func setExperiencePreset(_ enabled: Bool) {
    var updated = settings
    updated.applyExperiencePreset(modern: enabled)
    apply(updated)
  }

  static func needsFirstProfile(in storage: AppStorage) -> Bool {
    let defaults = storage.defaults
    if let complete = defaults.object(forKey: firstProfileKey) as? Bool { return !complete }
    let records = ArcadeStore.recordsFile(storage: storage)
    let returning = defaults.bool(forKey: EffectsWelcome.choiceKey)
      || defaults.object(forKey: settingsKey) != nil
      || defaults.dictionaryRepresentation().keys.contains(where: LegacySaveMigration.isProgress)
      || [records, ArcadeRecordFile(url: records).backupURL].contains { FileManager.default.fileExists(atPath: $0.path) }
    defaults.set(returning, forKey: firstProfileKey)
    return !returning
  }

  private func presentFirstProfile() {
    firstProfilePage = Self.presentFirstProfile(in: window, storage: .current(), consent: .shared,
      worldwide: SavedLemmingsCounter.worldwideText(homeGlobalSaved),
      introduction: shouldOfferNeoStarter ? { [weak self] destination in
        self?.firstProfilePage = nil
        if destination == .library { self?.returnToLibrary() }
        else { self?.playFirstLevel(guided: destination == .guide) }
      } : nil) { [weak self] in
        self?.firstProfilePage = nil
        self?.playFirstLevel()
      }
  }

  @discardableResult static func presentFirstProfile(in window: NSWindow, storage: AppStorage,
    consent: TelemetryConsentWindow, worldwide: String,
    introduction: ((ArcadeView.FirstDestination) -> Void)? = nil, onPlay: @escaping () -> Void) -> ArcadeView {
    let page = ArcadeView()
    page.mode = .profiles
    page.selectProfile(ArcadeStore.shared.records.activeProfile)
    page.offersIntroduction = introduction != nil
    page.onFirstPlay = { [weak window, weak page] in
      guard let window, let page else { return }
      storage.defaults.set(true, forKey: firstProfileKey)
      let destination = page.firstDestination
      GameScreen.shared.dismiss(page)
      ForumOnlineDesktopMenu.offerIfUndecided(archive:.standard(profileID:ArcadeStore.shared.playingProfileID),window:window) {
        if destination == .library, let introduction { introduction(destination); return }
        consent.showIfNeeded(in: window, worldwide: worldwide) {
          if let introduction { introduction(destination) } else { onPlay() }
        }
      }
    }
    GameScreen.shared.present(page, owner: window, focus: page)
    return page
  }

  private func playFirstLevel(guided: Bool = false, browse: Bool = false) {
    if shouldOfferNeoStarter {
      if let intro = introductionPack {
        openIntroduction(intro, guided: guided, browse: browse)
        return
      }
      let loading = GameScreen.shared.beginLoading(owner: window, gameLaunch: !browse)
      levelBrowserLoadTask = Task { [weak self] in
        let intro = await Task.detached(priority: .userInitiated) { NeoLemmixStarter.openingPack() }.value
        GameScreen.shared.endLoading(loading)
        guard let self, !Task.isCancelled else { return }
        self.levelBrowserLoadTask = nil
        guard let intro else {
          self.returnToLibrary()
          GameScreen.shared.message(L10n.text("Introduction unavailable"),
            detail: L10n.text("Check the introduction pack and its styles."))
          return
        }
        self.introductionPack = intro
        self.openIntroduction(intro, guided: guided, browse: browse)
      }
      return
    }
    let preferred = nonFanQuestDataSetIndex(for: .lemmings)
    let candidates = [preferred].compactMap { $0 } + dataSets.indices.filter { $0 != preferred }
    for index in candidates where !dataSets[index].set.campaign.levels.isEmpty {
      gamePicker.selectItem(at: index)
      do { try applyDataSetSelection(at: index) } catch { continue }
      launchMode = .singleTitle
      activeTitle = dataSets[index].set.title
      picker.selectItem(at: 0)
      session = nil
      levelChanged()
      if session != nil, case .briefing = flow?.screen {
        advancePhase()
        return
      }
    }
    returnToLibrary()
    GameScreen.shared.message(L10n.text("Level unavailable"), detail: L10n.text("Add a game folder to play."))
  }

  private func migrateStandaloneSaves() {
    LegacySaveMigration.migrate(bundleIdentifier: Bundle.main.bundleIdentifier)
  }

  // MARK: - Interface

  private func buildLaunchMenu() {
    let mainMenu = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: L10n.text("Quit \(AppDistribution.name)"),
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    mainMenu.addItem(appItem)
    NSApplication.shared.mainMenu = mainMenu
  }

  private func buildMenu() {
    let mainMenu = NSMenu()
    let appItem = NSMenuItem()
    mainMenu.addItem(appItem)

    // One menu per destination: the app menu keeps only app-level commands,
    // Play and Profile mirror Home, and every existing shortcut keeps its key.
    let appMenu = NSMenu()
    let aboutItem = NSMenuItem(title: L10n.text("About \(AppDistribution.name)"),
      action: #selector(showAbout), keyEquivalent: "")
    aboutItem.target = self
    appMenu.addItem(aboutItem)
    let updatesItem = NSMenuItem(
      title: L10n.text("Check for Updates…"),
      action: #selector(checkForUpdates),
      keyEquivalent: "")
    updatesItem.target = self
    appMenu.addItem(updatesItem)
    appMenu.addItem(.separator())
    let settingsItem = NSMenuItem(
      title: L10n.text("Settings…"), action: #selector(showSettings), keyEquivalent: ",")
    settingsItem.target = self
    appMenu.addItem(settingsItem)
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: L10n.text("Quit \(AppDistribution.name)"),
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu

    func addMenu(_ title: String) -> NSMenu {
      let item = NSMenuItem()
      let menu = NSMenu(title: title)
      item.submenu = menu
      mainMenu.addItem(item)
      return menu
    }
    func add(
      _ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
      modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
      let item = NSMenuItem(title: GamePresentationText.display(title), action: action, keyEquivalent: key)
      item.keyEquivalentModifierMask = modifiers
      item.target = self
      menu.addItem(item)
      return item
    }

    let fileMenu = addMenu(L10n.text("File"))
    _ = add(fileMenu, L10n.text("Add Game…"), #selector(chooseContent), "o")
    _ = add(fileMenu, L10n.text("Add Fan Level Folder…"), #selector(chooseFanFolder), "")
    _ = add(fileMenu, L10n.text("Import fan pack"), #selector(chooseSequelFanPack), "")
    _ = add(fileMenu, L10n.text("Add NeoLemmix Packs…"), #selector(chooseNeoLemmixPacks), "")
    fileMenu.addItem(.separator())
    _ = add(fileMenu, L10n.text("Open Level File…"), #selector(chooseNxlvLevel), "O",
            modifiers: [.command, .shift])
    // Shift-Command-O belongs to Open Level File. The replay movie shared it, and
    // AppKit sent the chord to whichever item came first.
    _ = add(fileMenu, L10n.text("Open Replay Movie…"), #selector(openReplayMovie), "")

    let playMenu = addMenu(L10n.text("Play"))
    _ = add(playMenu, L10n.text("Main menu"), #selector(goToMainMenu), "l", modifiers: [.command, .shift])
    resumeSavedRunItem = add(
      playMenu,
      L10n.text("Resume Saved Run…"),
      #selector(resumeSavedRun),
      "r",
      modifiers: [.command, .shift])
    playMenu.addItem(.separator())
    _ = add(playMenu, L10n.text("Level Select…"), #selector(showLevelBrowser), "")
    // Not Shift-Command-L: that already returns to the main menu, and the
    // two chords are the same once AppKit has folded the shift in.
    _ = add(playMenu, L10n.text("Fan Levels…"), #selector(showFanLevels), "f",
      modifiers: [.command, .shift])
    let games = NSMenu(title: L10n.text("Games"))
    let gamesItem = NSMenuItem(title: L10n.text("Game"), action: nil, keyEquivalent: "")
    gamesItem.submenu = games
    playMenu.addItem(gamesItem)
    gamesMenu = games
    let levels = NSMenu(title: L10n.text("Levels"))
    let levelsItem = NSMenuItem(title: L10n.text("Level"), action: nil, keyEquivalent: "")
    levelsItem.submenu = levels
    playMenu.addItem(levelsItem)
    levelsMenu = levels
    // The sequel titles keep their exact names, as they did in the app menu.
    for (title, action, key) in [(L10n.text("Play Lemmings 2…"), #selector(chooseNativeL2), "2"),
      (L10n.text("Play \(Lemmings3Brand.current.displayName)…"), #selector(chooseNativeL3), "3")] {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
      item.keyEquivalentModifierMask = [.command, .shift]; item.target = self
      playMenu.addItem(item)
    }
    playMenu.addItem(.separator())
    _ = add(playMenu, L10n.text("Replay Last Game"), #selector(reviewLastGame), "v", modifiers: [.command, .shift])
    // A developer tool: it appears in place of Replay Last Game only while Option is held.
    let recordedRoutes = add(playMenu, L10n.text("Show Recorded Routes"), #selector(showRecordedRoutes), "v",
                             modifiers: [.command, .shift, .option])
    recordedRoutes.isAlternate = true
    playMenu.addItem(.separator())
    _ = add(playMenu, L10n.text("Hot Seat…"), #selector(showHotSeatDestination))
    _ = add(playMenu, L10n.text("Community"), #selector(showCommunity))
    playMenu.autoenablesItems = false

    let profileMenu = addMenu(L10n.text("Profile"))
    _ = add(profileMenu, L10n.text("Profile…"), #selector(showProfileHub), "p", modifiers: [.command, .shift])
    profileMenu.addItem(.separator())
    _ = add(profileMenu, L10n.text("Records…"), #selector(showLevelRecords), "b", modifiers: [.command, .shift])
    _ = add(profileMenu, L10n.text("Achievements…"), #selector(showAchievements), "a", modifiers: [.command, .shift])
    _ = add(profileMenu, L10n.text("Statistics"), #selector(showProfileStatistics))
    profileMenu.addItem(.separator())
    _ = add(profileMenu, L10n.text("Players"), #selector(showProfiles))
    _ = add(profileMenu, L10n.text("Cloud Saves…"), #selector(showCloudSaves))
    _ = add(profileMenu, L10n.text("Play Insights…"), #selector(showPlayInsights))

    let editMenu = addMenu(L10n.text("Edit"))
    TextEditingMenu.populate(editMenu)

    let viewMenu = addMenu(L10n.text("View"))
    _ = add(viewMenu, L10n.text("Zoom In"), #selector(zoomIn), "+")
    _ = add(viewMenu, L10n.text("Zoom Out"), #selector(zoomOut), "-")
    viewMenu.addItem(.separator())
    let clockCalendar = add(viewMenu, L10n.text("Show next event in Desk Clock widget…"),
                            #selector(requestDeskClockCalendar))
    clockCalendar.state = EventKitDeskClockSource().authorization() == .granted ? .on : .off

    let audioMenu = addMenu(L10n.text("Audio"))
    _ = add(audioMenu, L10n.text("Choose Music Folder…"), #selector(chooseMusic))
    _ = add(audioMenu, L10n.text("Choose Sound Effects…"), #selector(chooseSounds))
    audioMenu.addItem(.separator())
    muteItem = add(audioMenu, L10n.text("Mute"), #selector(toggleMute), "m")
    presetItem = add(audioMenu, L10n.text("Modern Sound"), #selector(toggleMusicPreset))

    let helpMenu = addMenu(L10n.text("Help"))
    _ = add(helpMenu, L10n.text("What's New…"), #selector(showWhatsNew))
    _ = add(helpMenu, L10n.text("Keyboard commands…"), #selector(showKeyboardCommands), "?", modifiers: [.command])
    _ = add(helpMenu, L10n.text("Level hints…"), #selector(showLevelHints), "/")
    #if !ULTIMATE_LEMMIX_STORE
    helpMenu.addItem(.separator())
    _ = add(helpMenu, L10n.text("Donate…"), #selector(openDonation))
    #endif
    NSApplication.shared.helpMenu = helpMenu

    NSApplication.shared.mainMenu = mainMenu
  }

  @objc private func interfaceLanguageChanged() {
    guard launchContentReady else {
      buildLaunchMenu()
      window.contentView?.needsDisplay = true
      return
    }
    buildMenu()
    rebuildNavigationMenus()
    updateStatus()
    for window in NSApplication.shared.windows { window.contentView?.needsDisplay = true }
  }

  @objc private func checkForUpdates(_ sender: Any?) {
    updates.showUpdate()
  }

  @objc private func showWhatsNew() { releaseWelcome.show(in: window) }

  // MARK: - Display path

  /// Puts the playfield and panel back into a container under Auto Layout.
  ///
  /// The tube takes these views out of the window and gives them fixed frames.
  /// Removing a view from its superview throws away every constraint that
  /// mentioned it, so coming back to the flat screen has to build them again.
  /// Without this the flat setting showed an empty window.
  private func layOutPlainViews(in root: NSView) {
    for view in [playfield, panel] as [NSView] {
      view.removeFromSuperview()
      view.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(view)
    }
    let panelHeight = panel.heightAnchor.constraint(equalToConstant: panel.intrinsicHeight)
    panelHeightConstraint = panelHeight
    NSLayoutConstraint.activate([
      playfield.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      playfield.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      playfield.topAnchor.constraint(equalTo: root.topAnchor),
      playfield.bottomAnchor.constraint(equalTo: panel.topAnchor),

      panel.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      panel.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      panelHeight,
    ])
  }

  /// Chooses between drawing straight to the window and drawing through the
  /// tube.
  ///
  /// The tube needs the game drawn at its own size first. Feeding it an
  /// already enlarged picture produces one scan line per screen row instead of
  /// one per game row, which is both wrong and invisible.
  private func applyDisplayMode() {
    defer {
      if !sequelIsActive { LevelHintWindow.shared.reattachSolutionSelector(to: window) }
      GameScreen.shared.reattach()
    }
    guard !sequelIsActive else { return }
    // The tube stands in for the screen the game was played on, so it applies
    // to the game. Menus stay flat.
    //
    // A menu is drawn with text laid out for a large view, and the tube is fed
    // a fixed 640 by 400 picture, so routing menus through it renders that text a
    // few pixels tall and then magnifies it. The result is unreadable however
    // gentle the tube settings are: it is a resolution problem, not a
    // brightness one.
    let wantsTube = settings.display != .flat && crtView.isAvailable
      && phase == .playing && playfield.phase == .playing && !panel.isMenuMode
    crtView.gameplayCursorRect = wantsTube
      ? CGRect(x: 0, y: 0, width: 640, height: 320)
      : nil
    guard wantsTube != tubeIsActive else {
      if wantsTube { crtView.settings = tubeSettings() }
      return
    }
    tubeIsActive = wantsTube
    playfield.showsDeathCountdownOverlay = wantsTube
    playfield.presentsHDR = !wantsTube
    panel.handlePointerUp()
    playfield.clearPointer()

    if wantsTube {
      crtView.settings = tubeSettings()
      // The game views leave the window and draw at their own size.
      playfield.removeFromSuperview()
      panel.removeFromSuperview()
      playfield.translatesAutoresizingMaskIntoConstraints = true
      panel.translatesAutoresizingMaskIntoConstraints = true
      // A menu hides the panel, and the picture should use those rows rather
      // than leaving a black band where the panel would be.
      panel.isCRTSource = true
      panel.frame = CGRect(x: 0, y: 0, width: 640, height: 80)
      playfield.frame = CGRect(
        x: 0, y: 0, width: 640, height: 320)
      playfield.viewport.zoom = 2
      crtView.accessibleContent = { [weak self] in
        guard let self else { return [] }
        @MainActor func convert(_ rect: CGRect, panel: Bool = false) -> CGRect {
          let shift: CGFloat = panel ? 320 : 0
          let points = [CGPoint(x: rect.minX, y: rect.minY + shift), CGPoint(x: rect.maxX, y: rect.maxY + shift)]
            .compactMap { self.crtView.viewPoint(fromSource: $0) }
          guard points.count == 2 else { return .zero }
          return CGRect(x: min(points[0].x, points[1].x), y: min(points[0].y, points[1].y),
            width: abs(points[1].x - points[0].x), height: abs(points[1].y - points[0].y))
        }
        return self.playfield.accessibleControls(owner: self.crtView, transform: { convert($0) })
          + self.panel.accessibleControls(owner: self.crtView, transform: { convert($0, panel: true) })
      }
      crtView.onMouseDown = { [weak self] point, time, count in
        self?.tubeClick(point, time: time, clickCount: count)
      }
      crtView.onMouseUp = { [weak self] in self?.panel.handlePointerUp() }
      crtView.onMouseDragged = { [weak self] point in
        guard let self, point.y >= 320 else { return }
        self.panel.handlePointerDrag(at: CGPoint(x: point.x, y: point.y - 320))
      }
      crtView.onMouseExited = { [weak self] in self?.playfield.clearPointer() }
      crtView.onMouseMoved = { [weak self] point in self?.tubeMove(point) }
      crtView.onScroll = { [weak self] event, point in
        guard let self else { return }
        self.playfield.handleScroll(event, at: point.flatMap { $0.y < 320 ? $0 : nil },
          pansVertically: false)
      }
      window.contentView = crtView
      window.makeFirstResponder(crtView)
    } else {
      guard let root = plainRoot else { return }
      panel.isCRTSource = false
      layOutPlainViews(in: root)
      window.contentView = root
      window.makeFirstResponder(playfield)
      fitClassicDisplay()
    }
  }

  /// Turns the chosen settings into tube settings.
  private func tubeSettings() -> CRTSettings {
    var tube = settings.display == .television
      ? CRTSettings.television : CRTSettings.amiga1084
    let strength = Float(min(1, max(0, settings.displayIntensity)))
    tube.scanlineDepth *= strength
    tube.maskStrength *= strength
    tube.bloomAmount *= strength
    tube.curvature = tube.curvature / max(0.15, strength)
    tube.curvatureY = tube.curvatureY / max(0.15, strength)
    tube.cornerRadius *= strength
    tube.cornerSoftness *= strength
    tube.convergence *= strength
    tube.convergenceY *= strength
    tube.vignette *= strength
    tube.saturation = 1 + (tube.saturation - 1) * strength
    tube.brightBoostDark = 1 + (tube.brightBoostDark - 1) * strength
    tube.brightBoostBright = 1 + (tube.brightBoostBright - 1) * strength
    tube.pixelAspect = Float(settings.pixelAspect)
    tube.colorLevels = Float(settings.colorDepth.levels)
    return tube
  }

  private var nativeFrame: CGImage?
  private var nativeFrameKey: [UInt64] = []
  /// Draws the game at its own size for the tube to enlarge.
  private func composeNativeFrame() -> CGImage? {
    let hazeRevision: UInt64 = playfield.showsRescueHaze ? 1 : 0
    let key = [playfield.presentationRevision, panel.presentationRevision, hazeRevision]
    if phase == .playing, key == nativeFrameKey, let nativeFrame { return nativeFrame }
    guard let playfieldRep = playfield.bitmapImageRepForCachingDisplay(in: playfield.bounds),
      let panelRep = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)
    else { return nil }
    playfield.cacheDisplay(in: playfield.bounds, to: playfieldRep)
    panel.cacheDisplay(in: panel.bounds, to: panelRep)

    guard let context = CGContext(data: nil, width: 640, height: 400,
      bitsPerComponent: 8, bytesPerRow: 640 * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let fieldImage = playfieldRep.cgImage, let barImage = panelRep.cgImage else { return nil }
    context.interpolationQuality = .none
    if panel.isMenuMode {
      // No panel on a menu, so the picture fills the screen.
      context.draw(fieldImage, in: CGRect(x: 0, y: 0, width: 640, height: 400))
    } else {
      context.draw(barImage, in: CGRect(x: 0, y: 0, width: 640, height: 80))
      context.draw(fieldImage, in: CGRect(x: 0, y: 80, width: 640, height: 320))
    }
    nativeFrame = context.makeImage()
    nativeFrameKey = [playfield.presentationRevision, panel.presentationRevision, hazeRevision]
    return nativeFrame
  }

  /// Sends a click through the tube to whichever part it landed on.
  private func tubeClick(_ point: CGPoint, time: TimeInterval = ProcessInfo.processInfo.systemUptime, clickCount: Int = 1) {
    if point.y >= 320 {
      panel.handlePointerDown(at: CGPoint(x: point.x, y: point.y - 320), time: time, clickCount: clickCount)
    } else {
      panel.resetNukeGesture()
      playfield.handleClick(at: point)
    }
  }

  private func tubeMove(_ point: CGPoint) {
    guard point.y < 320 else { playfield.clearPointer(); return }
    playfield.handleMove(to: point)
  }

  // MARK: - Settings

  /// What the installed data actually supports.
  private func settingsOptions() -> ClassicSettingsOptions {
    let macImage = UserDefaults.standard.string(forKey: macImageKey)
    let hasMac = (macImage.map { FileManager.default.fileExists(atPath: $0) } ?? false)
      || GameResources.resourceURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("MacArtwork/lemmings/manifest.json").path) } == true
    return ClassicSettingsOptions.available(
      hasDOSData: !dataSets.isEmpty,
      hasAmigaDisk: GameResources.resourceURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("AmigaArtwork/lemmings/manifest.json").path) } == true,
      hasMacintoshDisk: hasMac,
      moduleCount: music.library.count,
      remixFolders: soundtrackLibrary.keys.sorted(),
      hasSoundtracks: dj.hasTracks,
      hasMacintoshMusic: macintoshMusic != nil,
      hasMacintoshMonochromeArtwork: GameResources.resourceURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("MacArtwork/monochrome/lemmings/manifest.json").path) } == true)
  }

  @objc private func showSettings() {
    refreshPlayerControls()
    let options = settingsOptions()
    if settingsWindow == nil {
      let created = SettingsWindow(settings: settings, options: options)
      created.videoIsConnected = crtView.isAvailable
      created.onChange = { [weak self] updated in self?.apply(updated) }
      settingsWindow = created
    } else {
      settingsWindow?.update(options: options, settings: settings)
    }
    settingsWindow?.show()
  }

  @objc private func showPlayInsights() {
    TelemetryDashboard.shared.show(owner: window)
  }

  /// Puts a settings change into effect and remembers it.
  ///
  /// Only the parts the engine can honour today are acted on. A control that
  /// changed nothing would be worse than one that is absent.
  private func apply(_ updated: ClassicSettings, forceArtworkRefresh: Bool = false) {
    let neoArtworkChanged = settings.neoLemmixArtwork != updated.neoLemmixArtwork
    let artworkChanged = forceArtworkRefresh || settings.graphics != updated.graphics
    let colourDepthChanged = settings.colorDepth != updated.colorDepth
    let musicChanged = settings.music != updated.music || settings.shuffleMusic != updated.shuffleMusic
      || settings.menuMusic != updated.menuMusic
    let djPoolChanged = settings.djIncludesOtherSoundtracks != updated.djIncludesOtherSoundtracks
    let classicUnlockChanged = settings.unlockAllClassicLevels != updated.unlockAllClassicLevels
    let reduceMotionChanged = settings.reduceMotion != updated.reduceMotion
    let previousSound = settings.sound
    let disableMusicMotion = settings.gameplayMusicMotionEnabled && !updated.gameplayMusicMotionEnabled
    if settings.replayMovesAfterRewind && !updated.replayMovesAfterRewind {
      session?.resumeFromRewind()
      rewindOriginTick = nil
    }
    settings = updated
    GameAccessibility.interfaceSize = settings.interfaceSize
    GameScreen.shared.reattach(relayout: true)
    let baseline = UserDefaults.standard.data(forKey: settingsKey).flatMap { try? JSONDecoder().decode(ClassicSettings.self, from: $0) } ?? ClassicSettings()
    let deviceSettings = PlayerControlSettings(baseline).applying(to: updated)
    if let data = try? JSONEncoder().encode(deviceSettings) {
      UserDefaults.standard.set(data, forKey: settingsKey)
    }
    PlayerControlSettings(updated).save(to: .standard, profileID: settingsProfileID ?? ArcadeStore.shared.playingProfileID)

    if djPoolChanged { reloadDJLibrary() }
    if classicUnlockChanged {
      refreshClassicCatalogueAvailability()
      refreshClassicLevelPickerAvailability()
      rebuildNavigationMenus()
      let availabilityPages = [levelBrowserCurrentLevelPage, playlistLibraryPage].compactMap { $0 }
      levelBrowserCurrentLevelPage = nil
      playlistLibraryPage = nil
      for page in availabilityPages where GameScreen.shared.contains(page) {
        GameScreen.shared.dismiss(page)
      }
    }
    if reduceMotionChanged { updateLevelSelectionReducedMotion() }
    speedControl.musicMotionEnabled = settings.gameplayMusicMotionEnabled
    speedControl.variableEnabled = settings.modernControlsEnabled && settings.variableSpeedEnabled
    speedControl.ridiculousEnabled = settings.ridiculousSpeedEnabled
    panel.modernControlsEnabled = settings.modernControlsEnabled
    playfield.scrollWheelZoomEnabled = settings.scrollWheelZoomEnabled
    panel.counterStyle = settings.counterStyle
    playfield.reduceMotion = presentationSettings.reduceMotion
    playfield.staticHomeScreen = settings.staticHomeScreen
    playfield.reduceFlashes = settings.reduceFlashes
    playfield.hdEffectsEnabled = settings.hdEffectsEnabled
    playfield.gameplayCursorStyle = settings.gameplayCursorStyle
    playfield.showClassicSkillBackpacks = settings.showClassicSkillBackpacks
    playfield.showReticleCount = settings.showReticleCount
    playfield.skillCursorIconSize = settings.skillCursorIconSize
    playfield.lemmingSelectionStyle = settings.lemmingSelectionStyle
    playfield.favorApproachingLemmings = settings.favorApproachingLemmings
    playfield.favorBombBlockers = settings.favorBombBlockers
    playfield.favorBuilders = settings.favorBuilders
    if !settings.hdEffectsEnabled || playfield.reduceMotion { screenFlash.clear() }
    else if !settings.cinematicExplosionsEnabled { screenFlash.clearExplosions() }
    applyAudioSettings()
    if updated.sound != previousSound { loadSoundEffects(for: updated.sound) }
    updateMusicButtons()

    if musicChanged, !sequelIsActive {
      levelMusic = nil
      playMusicForCurrentLevel()
      if isPaused {
        let rhythmOnly = userPausedMusic && settings.pauseMusicBeatOnly
        music.suspendOutput(rhythmOnly: rhythmOnly, immediately: !settings.gameplayMusicMotionEnabled)
        soundtrack.suspendOutput(rhythmOnly: rhythmOnly, immediately: !settings.gameplayMusicMotionEnabled)
        dj.suspendOutput(rhythmOnly: rhythmOnly, immediately: !settings.gameplayMusicMotionEnabled)
      }
    }

    applyDisplayMode()
    if artworkChanged || neoArtworkChanged, session is NeoLemmixSession {
      neoArtworkGeneration &+= 1
      if requestedNeoArtwork == .standard || requestedNeoArtwork == loadedNeoArtwork {
        displayNeoArtwork(requestedNeoArtwork)
      } else {
        loadNeoPresentation(requestedNeoArtwork)
      }
    }
    if artworkChanged, !sequelIsActive, let level = artworkLevel,
      let rendered = playfield.classicScene {
      configureArtwork(level, rendered: rendered, groundOverride: artworkGroundOverride,
        specialOverride: artworkSpecialOverride)
      panel.needsDisplay = true
      playfield.needsDisplay = true
    }

    if colourDepthChanged, !sequelIsActive, session is ClassicSession, let level = artworkLevel,
      let ground = artworkGroundOverride ?? grounds[level.groundStyle] {
      applyClassicPalette(from: ground)
    }
  }

  private func refreshPlayerControls() {
    guard settingsProfileID != nil else { return }
    let owner = ArcadeStore.shared.playingProfileID
    guard settingsProfileID != owner else { return }
    let baseline = UserDefaults.standard.data(forKey: settingsKey).flatMap { try? JSONDecoder().decode(ClassicSettings.self, from: $0) } ?? ClassicSettings()
    let updated = PlayerControlSettings.load(from: .standard, profileID: owner, legacy: baseline).applying(to: settings)
    settingsProfileID = owner
    apply(updated)
    settingsWindow?.update(options: settingsOptions(), settings: settings)
  }

  private func restoreSettings() {
    audioMuted = UserDefaults.standard.bool(forKey: "AudioMuted")
    if let data = UserDefaults.standard.data(forKey: settingsKey),
      let stored = try? JSONDecoder().decode(ClassicSettings.self, from: data) {
      settings = stored
    } else if UserDefaults.standard.bool(forKey: musicPresetKey) {
      settings.musicStyle = .modern
    }
    if AppDistribution.isStore, !UserDefaults.standard.bool(forKey: "LemmixAddedEffectsRestoredV1") {
      settings.hdEffectsEnabled = true
      settings.fullScreenHDRFlashes = true
      settings.refreshExperiencePreset()
      if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: settingsKey) }
      UserDefaults.standard.set(true, forKey: "LemmixAddedEffectsRestoredV1")
    }
    let owner = ArcadeStore.shared.playingProfileID
    settingsProfileID = owner
    settings = PlayerControlSettings.load(from: .standard, profileID: owner, legacy: settings).applying(to: settings)
    GameAccessibility.interfaceSize = settings.interfaceSize
    speedControl.musicMotionEnabled = settings.gameplayMusicMotionEnabled
    speedControl.variableEnabled = settings.modernControlsEnabled && settings.variableSpeedEnabled
    speedControl.ridiculousEnabled = settings.ridiculousSpeedEnabled
    panel.modernControlsEnabled = settings.modernControlsEnabled
    playfield.scrollWheelZoomEnabled = settings.scrollWheelZoomEnabled
    playfield.reduceMotion = presentationSettings.reduceMotion
    playfield.staticHomeScreen = settings.staticHomeScreen
    playfield.reduceFlashes = settings.reduceFlashes
    playfield.hdEffectsEnabled = settings.hdEffectsEnabled
    playfield.gameplayCursorStyle = settings.gameplayCursorStyle
    playfield.showClassicSkillBackpacks = settings.showClassicSkillBackpacks
    playfield.showReticleCount = settings.showReticleCount
    playfield.skillCursorIconSize = settings.skillCursorIconSize
    playfield.lemmingSelectionStyle = settings.lemmingSelectionStyle
    playfield.favorApproachingLemmings = settings.favorApproachingLemmings
    playfield.favorBombBlockers = settings.favorBombBlockers
    playfield.favorBuilders = settings.favorBuilders
  }

  private var backgroundMusicVolume: Double {
    (GameScreen.shared.isLoadingIntroMusicPlaying || GameScreen.shared.isAboutShowcaseAudioActive) ? 0 : settings.musicVolume
  }

  private func applyAudioSettings() {
    if music.usesModernPreset != (settings.musicStyle == .modern) {
      music.setEnhancements(settings.musicStyle == .modern ? .modern : .faithful)
    }
    dj.setEnhancements(settings.musicStyle == .modern ? .modern : .faithful)
    if legacyMusicHandoffPosition != nil { applyLegacyMusicHandoffLevels() }
    else {
      music.setVolume(backgroundMusicVolume)
      soundtrack.setVolume(backgroundMusicVolume)
      dj.setVolume(backgroundMusicVolume)
    }
    effects.setVolume(settings.soundVolume)
    effects.setBottomFallSounds(settings.bottomFallSounds)
    music.setMuted(audioMuted || settings.music == .silent)
    soundtrack.setMuted(audioMuted || settings.music == .silent)
    dj.setMuted(audioMuted || settings.music == .silent)
    effects.setMuted(audioMuted || settings.sound == .silent)
    if let replayEffects = LevelHintWindow.shared.solutionWindow?.effects {
      replayEffects.setVolume(settings.soundVolume)
      replayEffects.setBottomFallSounds(settings.bottomFallSounds)
      replayEffects.setMuted(audioMuted || settings.sound == .silent)
    }
    nativeL2Window?.setAudioSettings(settings, muted: audioMuted)
    nativeL3Window?.setAudioSettings(settings, muted: audioMuted)
    ArcadeWindow.shared.arcadeView.onReadySound = { [weak self] in
      guard let self else { return }
      if let sequel = self.nativeL2Window { sequel.playReadySound() }
      else if let sequel = self.nativeL3Window { sequel.playReadySound() }
      else { self.effects.play(.ready) }
    }
    if userPausedMusic && isPaused { applyUserMusicPause() }
    GameScreen.shared.refreshLoadingIntroMusic()
  }

  @objc private func requestDeskClockCalendar(_ sender: NSMenuItem) {
    Task { @MainActor in
      let source = EventKitDeskClockSource()
      let granted = await source.requestAccess()
      sender.state = granted ? .on : .off
      WidgetCenter.shared.reloadTimelines(ofKind: "DeskClock")
      if !granted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
        NSWorkspace.shared.open(url)
      }
    }
  }

  @objc private func showAbout() {
    AboutWindow.shared.show(owner: window)
  }

  @objc private func showAchievements() {
    achievementsWindow.show(progress: achievements)
  }

  /// Opens the preserved Classic and Lemmings 2 input routes.
  @objc private func showRecordedRoutes() {
    let folders = [ClassicRouteRecorder.folder, Lemmings2RouteRecorder.folder]
    for folder in folders { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    NSWorkspace.shared.activateFileViewerSelecting(folders)
  }

  @objc private func chooseNativeL2() {
    guard allowNavigationAwayFromSequence() else { return }
    launchMode = .singleTitle
    openNativeL2()
  }

  private func stopAttemptMusic() {
    resultMusic.retire()
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffTask = nil
    legacyMusicHandoffPosition = nil
    legacyMusicHandoffReversing = false
    music.stop()
    soundtrack.stop()
    dj.stop()
    startedMusicIdentity = nil
  }

  private func suspendCurrentEngine(savesProgress: Bool = true, keepingJourneyMusic: Bool = false) {
    stopMenuWorkForGameplay()
    LevelHintWindow.shared.clearSolution()
    panel.handlePointerUp()
    playfield.clearPointer()
    if savesProgress { saveProgress() }
    runMovie.discard()
    nativeL2Window?.stop()
    nativeL3Window?.stop()
    nativeL2Window = nil
    nativeL3Window = nil
    if !keepingJourneyMusic { stopAttemptMusic() }
    effects.stop()
    haptics.reset()
    accumulator = 0
  }

  @discardableResult
  private func openNativeL2(_ root: URL? = nil, recovered: Lemmings2PlayWindow? = nil,
                            recovery: RunRecovery? = nil,
                            selection: Lemmings2PlayWindow.LevelSelection? = nil,
                            expectedLevelID: String? = nil,
                            expectedSourceRevision: String? = nil,
                            sequenceRunID: UUID? = nil,
                            sequenceIdentity: LevelCatalogueIdentity? = nil,
                            sequelFan: SequelFanSelection? = nil,
                            forum: Lemmings2PlayWindow.ForumContext? = nil) -> Bool {
    do {
      let selectedRoot = try root ?? AppDistribution.lemmings2()
      let next = try recovered ?? Lemmings2PlayWindow(
        root: selectedRoot,
        recovery: recovery,
        selection: selection,
        sequenceProgress: sequenceRunID == nil ? nil : sequencePlaylistStore?.activeRunL2Progress[
          Lemmings2PlayWindow.playlistProgressID(root: selectedRoot)],
        expectedLevelID: expectedLevelID,
        expectedSourceRevision: expectedSourceRevision,
        recordsCampaignProgress: sequenceRunID == nil && forum == nil,
        sequelFan: sequelFan, forum: forum)
      if selection != nil || sequelFan != nil { retainBrowserForReturn() }
      GameScreen.shared.dismissAll()
      if !sequelIsActive { classicContent = window.contentView }
      suspendCurrentEngine()
      nativeL2Window = next
      sequenceRecoveryFailed = false
      activeTitle = .lemmings2TheTribes
      next.onReturnToLibrary = { [weak self] in self?.returnToBrowsing() }
      next.onProgressChanged = { [weak self] in self?.refreshSequelProgress() }
      next.onCampaignCompleted = { [weak self] in self?.finishNativeTitle() }
      next.onShowSettings = { [weak self] in self?.showSettings() }
      if let sequenceRunID, let sequenceIdentity {
        next.recordsCampaignProgress = false
        next.sequenceRecovery = sequencePlaylistStore?.activeRun.flatMap {
          $0.id == sequenceRunID && $0.currentEntry.identity == sequenceIdentity
            ? SequenceRunRecovery(runID: $0.id, entry: $0.currentEntry) : nil
        }
        next.onSequenceResult = { [weak self] won in
          self?.recordSequenceWin(completed: sequenceIdentity, runID: sequenceRunID, won: won)
        }
        if let run = sequencePlaylistStore?.activeRun, run.id == sequenceRunID {
          next.sequenceContinueTitle = run.currentIndex + 1 < run.entries.count
            ? L10n.text("Next level") : L10n.text("Finish run")
        }
        next.onSequenceContinue = { [weak self] didWin in
          guard didWin else { return false }
          return self?.continueActiveSequence(
            completed: sequenceIdentity,
            runID: sequenceRunID) ?? true
        }
        setSequencePlayingIdentity(sequenceIdentity)
        next.learningResultActions = learningResultActions(runID: sequenceRunID, level: sequenceIdentity)
      }
      if let sequelFan {
        let index = sequelFan.progress.nextLevel(after: sequelFan.index)
        next.sequenceContinueTitle = index == nil ? L10n.text("Back to library") : L10n.text("Next level")
        next.onFanContinue = { [weak self] in self?.continueSequelFanPack(sequelFan.pack, at: index) }
      }
      next.attach(to: window)
      next.setAudioSettings(settings, muted: audioMuted)
      window.title = sequelFan?.pack.title ?? L10n.text("Lemmings 2 — The Tribes")
      window.resizeIncrements = NSSize(width: 1, height: 1)
      window.minSize = NSSize(width: 640, height: 502)
      next.present()
      rebuildNavigationMenus()
      return true
    } catch {
      showLaunchError(L10n.text("Cannot open Lemmings 2"), error)
      return false
    }
  }

  @objc private func chooseNativeL3() {
    guard allowNavigationAwayFromSequence() else { return }
    launchMode = .singleTitle
    openNativeL3()
  }

  @discardableResult
  private func openNativeL3(_ root: URL? = nil, recovered: Lemmings3PlayWindow? = nil,
                            recovery: RunRecovery? = nil,
                            selection: Lemmings3PlayWindow.LevelSelection? = nil,
                            expectedLevelID: String? = nil,
                            expectedSourceRevision: String? = nil,
                            sequenceRunID: UUID? = nil,
                            sequenceIdentity: LevelCatalogueIdentity? = nil,
                            sequelFan: SequelFanSelection? = nil,
                            forum: Lemmings3PlayWindow.ForumContext? = nil) -> Bool {
    do {
      let next = try recovered ?? Lemmings3PlayWindow(
        root: root ?? AppDistribution.lemmings3(),
        recovery: recovery,
        selection: selection,
        expectedLevelID: expectedLevelID,
        expectedSourceRevision: expectedSourceRevision,
        recordsCampaignProgress: sequenceRunID == nil && forum == nil,
        sequelFan: sequelFan, forum: forum)
      if selection != nil || sequelFan != nil { retainBrowserForReturn() }
      GameScreen.shared.dismissAll()
      if !sequelIsActive { classicContent = window.contentView }
      suspendCurrentEngine()
      nativeL3Window = next
      sequenceRecoveryFailed = false
      activeTitle = .lemmings3TheChronicles
      next.onReturnToLibrary = { [weak self] in self?.returnToBrowsing() }
      next.onProgressChanged = { [weak self] in self?.refreshSequelProgress() }
      next.onCampaignCompleted = { [weak self] in self?.finishNativeTitle() }
      next.onShowSettings = { [weak self] in self?.showSettings() }
      if let sequenceRunID, let sequenceIdentity {
        next.recordsCampaignProgress = false
        next.sequenceRecovery = sequencePlaylistStore?.activeRun.flatMap {
          $0.id == sequenceRunID && $0.currentEntry.identity == sequenceIdentity
            ? SequenceRunRecovery(runID: $0.id, entry: $0.currentEntry) : nil
        }
        next.onSequenceResult = { [weak self] won in
          self?.recordSequenceWin(completed: sequenceIdentity, runID: sequenceRunID, won: won)
        }
        if let run = sequencePlaylistStore?.activeRun, run.id == sequenceRunID {
          next.sequenceContinueTitle = run.currentIndex + 1 < run.entries.count
            ? L10n.text("Next level") : L10n.text("Finish run")
        }
        next.onSequenceContinue = { [weak self] didWin in
          guard didWin else { return false }
          return self?.continueActiveSequence(
            completed: sequenceIdentity,
            runID: sequenceRunID) ?? true
        }
        setSequencePlayingIdentity(sequenceIdentity)
        next.learningResultActions = learningResultActions(runID: sequenceRunID, level: sequenceIdentity)
      }
      if let sequelFan {
        let index = sequelFan.progress.nextLevel(after: sequelFan.index)
        next.sequenceContinueTitle = index == nil ? L10n.text("Back to library") : L10n.text("Next level")
        next.onFanContinue = { [weak self] in self?.continueSequelFanPack(sequelFan.pack, at: index) }
      }
      next.attach(to: window)
      next.setAudioSettings(settings, muted: audioMuted)
      window.title = sequelFan?.pack.title ?? GamePresentationText.display(Lemmings3Brand.current.displayName)
      window.resizeIncrements = NSSize(width: 1, height: 1)
      window.minSize = NSSize(width: 1050, height: 680)
      next.present()
      rebuildNavigationMenus()
      return true
    } catch {
      showLaunchError(L10n.text("Cannot open Lemmings 3"), error)
      return false
    }
  }

  private func showLaunchError(_ title: String, _ error: Error) {
    GameScreen.shared.message(title, detail: (error as? LocalizedError)?.errorDescription ?? String(describing: error))
  }

  private func setSequencePlayingIdentity(_ identity: LevelCatalogueIdentity?) {
    sequencePlayingIdentity = identity
    refreshSequenceNavigationAvailability()
  }

  private func refreshSequenceNavigationAvailability() {
    let allowsLevelNavigation = !sequenceIsActive
    gamePicker.isEnabled = allowsLevelNavigation
    picker.isEnabled = allowsLevelNavigation
    resumeSavedRunItem?.isEnabled = allowsLevelNavigation
    refreshClassicLevelPickerAvailability()
    rebuildNavigationMenus()
  }

  private func clearSequenceLaunch(_ runID: UUID?) {
    guard let runID, sequenceLaunchRunID == runID else { return }
    sequenceLaunchRunID = nil
    refreshSequenceNavigationAvailability()
  }

  private var sequenceIsActive: Bool {
    sequenceLaunchRunID != nil || sequencePlayingIdentity != nil
  }

  private func allowNavigationAwayFromSequence() -> Bool {
    if forumDaily != nil {
      GameScreen.shared.message(L10n.text("Daily Challenge"),
        detail: L10n.text("Return to the Daily Challenge menu before choosing another game or session."))
      return false
    }
    guard sequenceIsActive else {
      cancelLevelSelectionLoading()
      return true
    }
    if sequenceLaunchRunID != nil {
      cancelLevelSelectionLoading()
      return sequencePlayingIdentity == nil
    }
    GameScreen.shared.message(
      L10n.text("Run in progress"),
      detail: L10n.text("Return to the game library before choosing another game, level, saved run or Hot Seat session."))
    return false
  }

  private var browserReturn: GameScreen.NavigationReturn?
  private var browserPlayingIdentity: LevelCatalogueIdentity?
  private var browserPlayingFingerprint: String?
  private var browserResume: (identity: LevelCatalogueIdentity, checkpoint: RunRecovery)?
  private var refreshBrowserPrimary: (() -> Void)?
  private var refreshBrowserProgress: (() -> Void)?

  private func canLeaveCurrentAttempt() -> Bool {
    let active = nativeL2Window.map { !$0.hasCompletedAttempt }
      ?? nativeL3Window.map { !$0.hasCompletedAttempt }
      ?? (phase == .playing && session?.isComplete == false)
    guard active else { return true }
    do { try saveBeforeSessionChange(); return true }
    catch {
      GameScreen.shared.message(L10n.text("Save failed"), detail: error.localizedDescription)
      return false
    }
  }

  private func retainBrowserForReturn() {
    guard browserReturn == nil,
          GameScreen.shared.controllerPage(in: window) is GameMenuPage else { return }
    browserReturn = GameScreen.shared.retainNavigation()
  }

  private func returnToBrowsing() {
    if forumDaily != nil { returnToLibrary(); return }
    guard canLeaveCurrentAttempt() else { return }
    let attempt = nativeL2Window?.currentAttemptID ?? nativeL3Window?.currentAttemptID ?? arcadeRunID
    let completed = nativeL2Window?.hasCompletedAttempt ?? nativeL3Window?.hasCompletedAttempt ?? (session?.isComplete == true)
    browserResume = nil
    if !completed, let identity = browserPlayingIdentity,
       let checkpoint = try? recoveryStore.latest(profileID: ArcadeStore.shared.playingProfileID, hotSeatID: ArcadeStore.shared.hotSeatID),
       checkpoint.runID == attempt, checkpoint.levelFingerprint == browserPlayingFingerprint, checkpoint.sequence == nil {
      browserResume = (identity, checkpoint)
    }
    menuRecovery = browserResume?.checkpoint
    let previous = browserReturn
    browserReturn = nil
    LevelHintWindow.shared.clearSolution()
    prepareLibrary(preservingMusic: false)
    if let previous {
      GameScreen.shared.restoreNavigation(previous)
      refreshBrowserProgress?()
      refreshBrowserPrimary?()
    }
  }

  @objc private func openDonation() { NSWorkspace.shared.open(GameSupport.coffeeURL) }

  @objc private func goToMainMenu() {
    guard canLeaveCurrentAttempt() else { return }
    if showsMainMenu, flow?.screen == .title, fanScreen == .off, !sequenceIsActive {
      cancelPendingLevelPreparation()
      GameScreen.shared.dismissAll()
      showHomePlay(false)
      return
    }
    homeShowsPlay = false
    returnToLibrary()
  }

  /// Opens or leaves Play on the title screen. Back from Play returns Home.
  private func showHomePlay(_ shows: Bool) {
    guard homeShowsPlay != shows else { return }
    homeShowsPlay = shows
    if shows && neoInventory == nil { warmLevelBrowserCatalogue() }
    launchChoice = shows ? 0 : (homeMenuItems().firstIndex { $0.action == .play } ?? 0)
    renderScreen()
  }

  @objc private func returnToLibrary() {
    if let daily = forumDaily {
      guard canLeaveCurrentAttempt() else { return }
      prepareLibrary(preservingMusic: false)
      let day=daily.mixed.utcDay
      ForumOnlineDesktopMenu.finishIdentityIfNeeded(archive:daily.archive,window:window) { [weak self] in self?.showForumDaily(day:day) }
      return
    }
    browserReturn?.cancel(); browserReturn = nil
    browserPlayingIdentity = nil; browserPlayingFingerprint = nil; browserResume = nil; refreshBrowserPrimary = nil; refreshBrowserProgress = nil
    LevelHintWindow.shared.clearSolution()
    prepareLibrary(preservingMusic: false)
  }

  private func prepareLibrary(preservingMusic: Bool) {
    prepareLibrary(preservingMusic: preservingMusic, resumeMusic: !preservingMusic)
  }

  private func prepareLibrary(preservingMusic: Bool, resumeMusic: Bool, keepingJourneyMusic: Bool = false) {
    launchChoice = 0
    handoverRetry = nil
    let wasSequenceActive = sequenceIsActive
    saveRunCheckpoint(immediately: true)
    let wasDaily = forumDaily != nil
    if let daily = forumDaily {
      flow = daily.previousFlow
      if daily.previousGameIndex >= 0 && daily.previousGameIndex < gamePicker.numberOfItems { gamePicker.selectItem(at: daily.previousGameIndex) }
      if daily.previousLevelIndex >= 0 && daily.previousLevelIndex < picker.numberOfItems { picker.selectItem(at: daily.previousLevelIndex) }
      forumDaily = nil
      session = nil; panel.session = nil; playfield.session = nil
      arcadeLevel = nil; arcadeReport = nil
    }
    weeklyPlaying = nil
    sequenceLaunchRunID = nil
    setSequencePlayingIdentity(nil)
    GameScreen.shared.dismissAll()
    fanScreen = .off
    fanPlaying = false
    fanQueue = []
    suspendCurrentEngine(savesProgress: !wasSequenceActive && !wasDaily, keepingJourneyMusic: keepingJourneyMusic)
    activeTitle = nil
    currentNxlvURL = nil
    currentNeoStylesRoot = nil
    neoArtworkContext = nil
    neoArtworkGeneration &+= 1
    loadedNeoArtwork = .standard
    panel.usesMacStyleControls = false
    currentNeoCatalogueIdentity = nil
    currentNeoPackName = nil
    window.contentView = classicContent ?? plainRoot
    window.resizeIncrements = NSSize(width: 1, height: 1)
    window.minSize = NSSize(width: 900, height: 620)
    if waitingForWeeklyActivity || pendingCommunityPlaylist != nil {
      Task { [weak self] in self?.openWaitingWeeklyActivity() }
    }
    window.title = AppDistribution.name
    window.makeFirstResponder(playfield)
    applyAudioSettings()
    try? effects.start()
    if flow == nil { reloadSessionCampaign() }
    flow?.acknowledgeGameComplete()
    refreshSequelProgress()
    homeSavedLastRefreshAt = -Double.infinity
    // Put the saved screen setting into force. Without this the tube only
    // engages when the setting is next touched, so a player who chose a
    // monitor last time comes back to a flat picture.
    applyDisplayMode()
    // An intermediate library render must not start a theme between attempts.
    suppressLibraryTheme = preservingMusic || !resumeMusic
    renderScreen()
    suppressLibraryTheme = false
    if resumeMusic { playMusicForCurrentLevel() }
    window.makeKeyAndOrderFront(nil)
  }

  private func refreshSequelProgress() {
    let profile = ArcadeStore.shared.records.activeProfileID
    let seat = ArcadeStore.shared.hotSeatID
    let wins = GameProgressPreferences.learning(profileID: profile, sessionID: seat).completed
      .union(homeLearningEntries().map(\.identity))
    let tribes = (try? AppDistribution.lemmings2()).map { ($0, Lemmings2PlayWindow.browserProgressData(root: $0)) }
    let chronicles = (try? AppDistribution.lemmings3()).map { ($0, Lemmings3PlayWindow.browserProgressData(root: $0)) }
    if sequelProgressScope?.profile != profile || sequelProgressScope?.seat != seat {
      sequelCompletion.removeAll()
      sequelProgressScope = (profile, seat)
    }
    sequelProgressTask?.cancel()
    sequelProgressTask = Task.detached(priority: .utility) { [weak self] in
      var counts: [ClassicTitle: Int] = [:]
      if let (root, progress) = tribes, !Task.isCancelled {
        counts[.lemmings2TheTribes] = Lemmings2PlayWindow.savedCompletion(root: root, progressData: progress, journeyWins: wins)
      }
      if let (root, progress) = chronicles, !Task.isCancelled {
        counts[.lemmings3TheChronicles] = Lemmings3PlayWindow.savedCompletion(root: root, progressData: progress, journeyWins: wins)
      }
      await self?.applySequelCompletion(counts, profile: profile, seat: seat)
    }
    rebuildLibrary()
    measureFanPacks()
  }

  private func applySequelCompletion(_ counts: [ClassicTitle: Int], profile: String, seat: String?) {
    guard !Task.isCancelled else { return }
    sequelProgressTask = nil
    guard ArcadeStore.shared.records.activeProfileID == profile, ArcadeStore.shared.hotSeatID == seat,
      sequelCompletion != counts else { return }
    sequelCompletion = counts
    rebuildLibrary()
    if homeShowsPlay, showsMainMenu, flow?.screen == .title, fanScreen == .off { renderScreen() }
  }

  private func rebuildLibrary() {
    library = UnifiedGameLibrary(entries: ClassicTitle.allCases.map { title in
      if let index = nonFanQuestDataSetIndex(for: title) {
        let entry = dataSets[index]
        var savedFlow = ClassicGameFlow(campaign: entry.set.campaign)
        if let data = savedClassicProgressData(for: entry),
           let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) { savedFlow.restore(entry.set.migrateProgress(saved)) }
        let count = savedFlow.ranks.reduce(0) { $0 + savedFlow.passedCount(inRank: $1.name) }
        return .init(title: title, total: entry.set.campaign.levels.count, passed: count)
      }
      let available = title == .lemmings2TheTribes ? (try? AppDistribution.lemmings2()) != nil
        : title == .lemmings3TheChronicles ? (try? AppDistribution.lemmings3()) != nil : false
      let detail = available ? "" : L10n.text("NO DATA")
      return .init(title: title, total: title.expectedLevelCount ?? 0,
        passed: sequelCompletion[title] ?? 0, available: available, detail: detail)
    })
    rebuildNavigationMenus()
  }

  private func launchTitle(_ title: ClassicTitle) {
    guard forumDaily == nil else { return }
    guard library.entries.contains(where: { $0.title == title && $0.available }) else { return }
    switch title {
    case .lemmings2TheTribes: openNativeL2()
    case .lemmings3TheChronicles: openNativeL3()
    default:
      if sequelIsActive { returnToLibrary() }
      do { try openChapter(title) }
      catch {
        setStatus(L10n.text("Cannot open \(title.displayName): \(error.localizedDescription)"))
        return
      }
      activeTitle = title
      rebuildNavigationMenus()
      flow?.startGame()
      if launchMode == .quest { flow?.resumeCampaign() }
      renderScreen()
    }
  }

  private func finishNativeTitle() {
    guard let title = activeTitle else { return }
    let l2 = nativeL2Window
    let l3 = nativeL3Window
    refreshSequelProgress()
    Task { [weak self, weak l2, weak l3] in
      guard let self else { return }
      while let task = self.sequelProgressTask { await task.value }
      guard self.activeTitle == title,
        (l2 != nil && l2 === self.nativeL2Window) || (l3 != nil && l3 === self.nativeL3Window) else { return }
      let destination = self.library.next(after: title, mode: self.launchMode)
      self.returnToLibrary()
      if case let .title(next) = destination { self.launchTitle(next) }
    }
  }

  private func refreshClassicLevelPickerAvailability() {
    guard let campaign, let flow else { return }
    // A data-set switch saves progress before it fills the picker, so the
    // picker can hold fewer rows than the campaign. NSMenu asserts on an
    // index past its end.
    for index in 0..<min(campaign.levels.count, picker.numberOfItems) {
      picker.item(at: index)?.isEnabled = settings.unlockAllClassicLevels
        || sequenceIsActive
        || flow.isLevelUnlocked(index)
    }
  }

  private func rebuildNavigationMenus() {
    gamesMenu?.removeAllItems()
    for entry in library.entries {
      let item = NSMenuItem(title: entry.title.displayName + (entry.available ? "" : L10n.text(" — Import needed")),
        action: #selector(selectGameFromMenu(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = entry.title.rawValue
      item.isEnabled = entry.available && !sequenceIsActive
      item.state = activeTitle == entry.title ? .on : .off
      gamesMenu?.addItem(item)
    }
    gamesMenu?.autoenablesItems = false
    levelsMenu?.removeAllItems()
    guard !sequelIsActive, let campaign else { return }
    for rank in campaign.ranks {
      let submenu = NSMenu(title: rank)
      for (index, entry) in campaign.levels.enumerated() where entry.rank == rank {
        let item = NSMenuItem(title: GamePresentationText.display("\(entry.number). \(entry.level.title)"),
          action: #selector(selectLevelFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.tag = index
        item.isEnabled = !sequenceIsActive
          && (settings.unlockAllClassicLevels || flow?.isLevelUnlocked(index) == true)
        submenu.addItem(item)
      }
      let item = NSMenuItem(title: rank, action: nil, keyEquivalent: "")
      item.submenu = submenu
      levelsMenu?.addItem(item)
    }
  }

  @objc private func selectGameFromMenu(_ sender: NSMenuItem) {
    guard forumDaily == nil else { return }
    guard allowNavigationAwayFromSequence() else { return }
    guard let value = sender.representedObject as? String, let title = ClassicTitle(rawValue: value) else { return }
    launchMode = .singleTitle
    saveProgress()
    launchTitle(title)
  }

  @objc private func selectLevelFromMenu(_ sender: NSMenuItem) {
    guard forumDaily == nil else { return }
    guard allowNavigationAwayFromSequence() else { return }
    guard !sequelIsActive else { return }
    guard settings.unlockAllClassicLevels || flow?.isLevelUnlocked(sender.tag) == true else {
      GameScreen.shared.message(
        L10n.text("Level locked"),
        detail: L10n.text("Complete the preceding level, or enable Unlock all Classic levels in Settings."))
      return
    }
    launchMode = .singleTitle
    activeTitle = dataSets.indices.contains(gamePicker.indexOfSelectedItem) ? dataSets[gamePicker.indexOfSelectedItem].set.title : nil
    picker.selectItem(at: sender.tag)
    levelChanged()
  }

  private func buildInterface() {
    // The window holds the playfield and the status bar, nothing else.
    // Everything a player configures lives in the menu bar, so the game fills
    // the window the way it always did.
    let root = NSView()
    layOutPlainViews(in: root)

    picker.target = self
    picker.action = #selector(levelChanged)
    gamePicker.target = self
    gamePicker.action = #selector(selectDataSet)
    playfield.selectedSkill = { [weak self] in self?.panel.selectedSkillIndex ?? 0 }
    playfield.onAssign = { [weak self] id in self?.assign(id) }
    playfield.onViewportChanged = { [weak self] in self?.syncPanelViewport() }
    playfield.onPrecisionScroll = { [weak self] action, point in self?.scrollPrecisionZoom(action, at: point) }
    playfield.onAdvancePhase = { [weak self] in self?.advancePhase() }
    playfield.onHandoverRetry = { [weak self] in self?.retryPreviousHandoverLevel() }
    playfield.onReplay = { [weak self] save in self?.runMovie.review(save: save) }
    playfield.onRetry = { [weak self] in self?.retry() }
    playfield.onProfiles = { [weak self] in self?.showProfiles() }
    playfield.onRecords = { [weak self] in self?.showLevelRecords() }
    playfield.onLeaderboards = { [weak self] in
      guard let self else { return }
      self.refreshHomeSavedCountsIfNeeded()
      ArcadeWindow.shared.arcadeView.worldwideSaved = self.homeGlobalSaved
      ArcadeWindow.shared.showLeaderboards(owner: self.window, background: self.playfield.levelImage)
    }
    playfield.onPlaylists = { [weak self] in self?.presentLevelCollections() }
    playfield.onHomeBack = { [weak self] in self?.showHomePlay(false) }
    playfield.onUpdate = { [weak self] in self?.updates.showUpdate() }
    playfield.onSettings = { [weak self] in self?.showSettings() }
    playfield.onSelectOverlayLine = { [weak self] index in
      guard let self else { return }
      if self.fanScreen != .off {
        // The visible rows are a window onto a longer list.
        self.fanChoice = self.fanWindowStart + index
        self.advancePhase()
        return
      }
      if self.flow?.screen == .title { self.launchChoice = index }
      else if self.flow?.screen == .rankSelect { self.rankChoice = index }
      self.advancePhase()
    }
    panel.onButton = { [weak self] button in self?.handle(button) }
    panel.onRateLimit = { [weak self] maximum in self?.setGameplayRateLimit(maximum: maximum) }
    panel.timeline.speedState = { [weak self] in self?.speedControl.state }
    panel.timeline.canChooseSpeed = { [weak self] in
        guard let self else { return false }
        return self.phase == .playing && self.session?.isComplete == false && !self.speedControl.bulletTimeActive
    }
    panel.timeline.chooseSpeed = { [weak self] tier in self?.speedControl.select(tier, at: ProcessInfo.processInfo.systemUptime) }
    panel.timeline.enabled = { [weak self] action in
      guard let self, self.phase == .playing, let session = self.session else { return false }
      switch action {
      case .rewind, .backward: return session.supportsRewind && session.currentTick > 0
      case .forward: return !session.isComplete
      case .hints: return self.forumDaily == nil
      }
    }
    panel.timeline.perform = { [weak self] action in
      guard let self else { return }
      switch action {
      case .rewind: self.rewind(seconds: 2)
      case .backward: _ = self.stepBackward()
      case .forward: _ = self.stepForward()
      case .hints: self.showLevelHints()
      }
    }
    panel.onMinimapPosition = { [weak self] point in
      guard let self else { return }
      self.gameplayKeyboard?.showControlTip(.map)
      self.playfield.viewport.scroll(dx: point.x - self.playfield.viewport.scrollX - self.playfield.viewport.visibleSize.width / 2,
        dy: point.y - self.playfield.viewport.scrollY - self.playfield.viewport.visibleSize.height / 2)
      self.playfield.needsDisplay = true
      self.syncPanelViewport()
    }

    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1000, height: 620),
      styleMask: [.titled, .closable, .resizable, .miniaturizable],
      backing: .buffered, defer: false)
    nukeMood.onChange = { [weak self] amount in
      guard let self else { return }
      self.music.setNukeAmount(Float(amount))
      self.dj.setNukeAmount(Float(amount))
      self.soundtrack.setNukeAmount(Float(amount))
    }
    failureMood.onChange = { [weak self] amount in
      guard let self else { return }
      self.playfield.failureMoodAmount = amount
      self.playfield.needsDisplay = true
    }
    completionGlow.onChange = { [weak self] amount in
      self?.playfield.completionGlowAmount = amount
      self?.playfield.needsDisplay = true
    }
    failureMusic.onChange = { [weak self] tempo in
      self?.music.setTempoScale(tempo)
      self?.soundtrack.setPlaybackRate(tempo)
      self?.dj.setPlaybackRate(tempo)
    }
    window.isReleasedWhenClosed = false
    window.delegate = self
    TelemetryDashboard.shared.onStartLevel = { [weak self] in self?.startInsightsLevel($0) }
    GameScreen.shared.gameWindow = window
    GameScreen.shared.onNavigate = { [weak self] in self?.cancelPendingLevelPreparation() }
    GameScreen.shared.onMainMenu = { [weak self] in self?.goToMainMenu() }
    GameScreen.shared.loadingIntroReducesMotion = { [weak self] in
      guard let self else { return true }
      return self.presentationSettings.reduceMotion || self.settings.reduceFlashes
    }
    GameScreen.shared.loadingIntroFallbackHost = { [weak self] owner in
      guard let self, owner === self.window, !self.sequelIsActive else { return nil }
      return self.playfield
    }
    GameScreen.shared.loadingIntroMusicVolume = { [weak self] in
      guard let self, !self.audioIsSleeping,
            !self.audioMuted, !self.userPausedMusic, self.settings.music != .silent,
            self.settings.menuMusic else { return 0 }
      return self.settings.musicVolume
    }
    GameScreen.shared.loadingIntroMusicChanged = { [weak self] _ in
      guard let self else { return }
      if self.legacyMusicHandoffPosition != nil { self.applyLegacyMusicHandoffLevels() }
      else {
        self.music.setVolume(self.backgroundMusicVolume)
        self.soundtrack.setVolume(self.backgroundMusicVolume)
        self.dj.setVolume(self.backgroundMusicVolume)
      }
      self.nativeL2Window?.refreshMusicMute()
      self.nativeL3Window?.refreshMusicMute()
    }
    GameScreen.shared.onPresent = { [weak self] in
      self?.pointerCapture.reset()
      self?.panel.handlePointerUp(); self?.playfield.clearPointer()
      self?.nativeL2Window?.releasePointerForMenu()
    }
    window.title = AppDistribution.name
    plainRoot = root
    window.contentView = root
    // Size the window to its screen and mark it full-screen capable before it is
    // ever shown. Ordering a small window front here and animating afterwards is
    // what made the launch flash a window and reshuffle the displays.
    window.collectionBehavior.insert(.fullScreenPrimary)
    if let frame = (window.screen ?? NSScreen.main)?.frame {
      window.setFrame(frame, display: false)
    } else {
      window.center()
    }
    window.makeFirstResponder(playfield)
  }

  /// Skips the launch transition. AppKit animates into full screen over about a
  /// second, and on a multi-display Mac every screen redraws while it does. The
  /// player asked for the game, not for the animation.
  func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? {
    launchingFullScreen ? [window] : nil
  }

  func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenWithDuration duration: TimeInterval) {
    traceLaunch("fullscreen-animation")
    window.setFrame(window.screen?.frame ?? window.frame, display: true)
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    if launchingFullScreen { traceLaunch("fullscreen-entered") }
    launchingFullScreen = false
    finishLaunchPresentation()
  }

  func windowDidFailToEnterFullScreen(_ window: NSWindow) {
    if launchingFullScreen { traceLaunch("fullscreen-failed") }
    // Leave the window usable rather than hidden if the transition is refused.
    launchingFullScreen = false
    window.makeKeyAndOrderFront(nil)
    finishLaunchPresentation()
  }

  func windowDidResize(_ notification: Notification) {
    fitClassicDisplay()
  }

  func windowDidResignKey(_ notification: Notification) {
    GameScreen.shared.stopLoadingIntroMusic()
    panel.handlePointerUp()
    playfield.clearPointer()
  }

  @objc private func suspendAudioOutput() {
    GameScreen.shared.stopLoadingIntroMusic()
    saveRunCheckpoint(immediately: true)
    audioIsSleeping = true
    haptics.pause()
    music.suspendOutput()
    soundtrack.suspendOutput()
    dj.suspendOutput()
    effects.suspendOutput()
    nativeL2Window?.suspendAudioOutput()
    nativeL3Window?.suspendAudioOutput()
    lastStepTime = nil
  }

  @objc nonisolated private func resumeAudioOutput() {
    Task { @MainActor [weak self] in
      guard let self, !self.audioIsSleeping else { return }
      if self.phase == .playing && self.isPaused && !self.playfield.startCountdown.isActive && self.session?.isComplete == false {
        self.music.suspendOutput(rhythmOnly: self.userPausedMusic && self.settings.pauseMusicBeatOnly, immediately: !self.settings.gameplayMusicMotionEnabled)
        self.soundtrack.suspendOutput(rhythmOnly: self.userPausedMusic && self.settings.pauseMusicBeatOnly, immediately: !self.settings.gameplayMusicMotionEnabled)
        self.dj.suspendOutput(rhythmOnly: self.userPausedMusic && self.settings.pauseMusicBeatOnly, immediately: !self.settings.gameplayMusicMotionEnabled)
      } else {
        do { try self.music.resumeOutput(vinylSpinUp: self.settings.gameplayMusicMotionEnabled) }
        catch { self.setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)")) }
        self.soundtrack.resumeOutput(vinylSpinUp: self.settings.gameplayMusicMotionEnabled)
        self.dj.resumeOutput(vinylSpinUp: self.settings.gameplayMusicMotionEnabled)
      }
      do { try self.effects.resumeOutput() }
      catch { self.setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)")) }
      do { try self.nativeL2Window?.resumeAudioOutput() }
      catch { self.setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)")) }
      do { try self.nativeL3Window?.resumeAudioOutput() }
      catch { self.setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)")) }
      GameScreen.shared.refreshLoadingIntroMusic()
    }
  }

  @objc private func wakeAudioOutput() {
    audioIsSleeping = false
    lastStepTime = nil
    resumeAudioOutput()
  }

  private func fitClassicDisplay() {
    guard !tubeIsActive, !sequelIsActive, let root = plainRoot,
      window.contentView === root else { return }
    let center = playfield.viewport.visibleLevelRect.midX
    let scale = max(1, floor(min(root.bounds.width / 320, (root.bounds.height - 20) / 200)))
    playfield.viewport.zoom = scale
    panelHeightConstraint?.constant = panel.isMenuMode ? 0 : panel.height(for: root.bounds.width, maximumScale: scale)
    root.layoutSubtreeIfNeeded()
    playfield.viewport.viewSize = playfield.bounds.size
    playfield.viewport.center(on: center)
    syncPanelViewport()
    playfield.needsDisplay = true
  }

  // MARK: - Content

  private func showOwnedGameImport(promptForDownload: Bool = false) {
    ownedGameImport.onInstalled = { [weak self] game, directory in
      guard let self else { return }
      self.preparedLevelBrowserDiscovery = nil
      self.levelBrowserNativeProgress = nil
      self.levelBrowserWarmTask?.cancel()
      self.levelBrowserWarmTask = nil
      self.returnToLibrary()
      self.loadContent()
      self.refreshSequelProgress()
      if game == .classic, let index = self.dataSets.firstIndex(where: { $0.directory == directory }) {
        self.gamePicker.selectItem(at: index)
        self.selectDataSet()
      }
      self.renderScreen()
    }
    ownedGameImport.onResourcesInstalled = { [weak self] installed in
      guard let self else { return }
      self.returnToLibrary()
      do {
        try GameResources.activate(bundleURL: installed.bundleURL, forceReload: true)
      } catch {
        GameScreen.shared.message(L10n.text("Cannot restore assets"),
          detail: L10n.text("Import the resource folder again."))
      }
    }
    ownedGameImport.show(owner: window, promptForDownload: promptForDownload)
  }

  @objc private func artworkSkinChanged() {
    apply(settings, forceArtworkRefresh: true)
    configureFrontEndArtwork()
    GameScreen.shared.reattach(relayout: true)
    renderScreen()
    AppDistribution.publishDeskClockArtwork()
  }

  @objc private func resourcesDidChange() {
    buildMenu()
    cancelLevelSelectionLoading()
    stopMenuWorkForGameplay()
    preparedLevelBrowserDiscovery = nil
    levelBrowserNativeProgress = nil
    Task { await LevelPreviewStore.shared.removeAll() }
    macArtworkCache.removeAll()
    loadedArtworkDirectory = nil
    neoMacArtwork = GameResources.resourceURL.map { NeoLemmixMacArtwork(resources: $0) }
    neoClassicSprites = GameResources.resourceURL.flatMap {
      try? ClassicMainDATAssets.load(from: $0.appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
    }
    macintoshMusic = GameResources.resourceURL.flatMap {
      ClassicMacMusicLibrary(root: $0.appendingPathComponent("MacMusic"))
    }
    menuTheme = nil
    music.stop(); soundtrack.stop(); dj.stop()
    loadSoundtracks()
    if let modules = BundledGameResources.music("lemmings_music_mod", in: GameResources.bundle) {
      music.loadLibrary(at: modules)
    }
    if GameResources.file("MacArtwork/lemmings/manifest.json") != nil {
      settings.graphics = .macintosh
      if BundledGameResources.macintoshSoundImage(in: GameResources.bundle) != nil { settings.sound = .macintoshResources }
      if settings.music == .remix(name: "Lix") { settings.music = .adaptiveDJ }
    }
    settings = settingsOptions().correcting(settings)
    apply(settings, forceArtworkRefresh: true)
    loadSoundEffects(for: settings.sound)
    loadContent()
    settingsWindow?.update(options: settingsOptions(), settings: settings)
    FanLevelLibrary.Progress.seedBundledCounts()
    fanUpdateTask?.cancel()
    fanUpdateTask = nil
    startFanUpdates()
    AppDistribution.publishDeskClockArtwork()
    GameScreen.shared.reattach(relayout: true)
    renderScreen()
  }

  @objc private func chooseContent() {
    guard allowNavigationAwayFromSequence() else { return }
    if AppDistribution.isStore { showOwnedGameImport(); return }
    Task { @MainActor in
      guard let url = await pickDirectory(L10n.text("Choose the directory holding LEVEL000.DAT and MAIN.DAT."))
      else { return }
      if sequelIsActive { returnToLibrary() }
      var directories = gameDirectories
      if !directories.contains(where: { $0.path == url.path }) {
        directories.append(url)
        gameDirectories = directories
      }
      loadContent()
      // Show the game that was just added.
      if let index = dataSets.firstIndex(where: { $0.directory.path == url.path }) {
        gamePicker.selectItem(at: index)
        selectDataSet()
      }
    }
  }

  private func pickDirectory(_ message: String) async -> URL? {
    let openPanel = NSOpenPanel()
    openPanel.canChooseDirectories = true
    openPanel.canChooseFiles = false
    openPanel.allowsMultipleSelection = false
    openPanel.message = message
    return await chooseResourceFile(openPanel)
  }

  private func chooseResourceFile(_ panel: NSOpenPanel) async -> URL? {
    guard let url = await GameScreen.shared.chooseFile(panel) else { return nil }
    if AppDistribution.isStore, !UserResourceAccess.shared.remember(url) {
      setStatus(L10n.text("Access was not saved. Select this file or folder again after restarting."))
    }
    return url
  }

  /// Directories the player has imported, newest last.
  private var gameDirectories: [URL] {
    get {
      (UserDefaults.standard.array(forKey: gamePathsKey) as? [String] ?? [])
        .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    set {
      UserDefaults.standard.set(newValue.map(\.path), forKey: gamePathsKey)
    }
  }

  private func dataSetDirectoryKey(_ directory: URL) -> String {
    directory.resolvingSymlinksInPath().standardizedFileURL.path
  }

  /// Bundled releases retain their historic save keys. Imported sources add
  /// source and content identities so separate or replaced packs cannot share
  /// progress or recovery state.
  private func dataSetID(_ entry: (set: ClassicDataSet, directory: URL)) -> String {
    let directory = entry.directory.resolvingSymlinksInPath().standardizedFileURL
    if let resources = Bundle.main.resourceURL?
        .resolvingSymlinksInPath().standardizedFileURL,
       directory == resources || directory.path.hasPrefix(resources.path + "/") {
      return entry.set.identifierKey
    }
    if let cached = dataSetIdentityCache[directory.path] { return cached }
    if let alias = ClassicSourceIdentity.canonicalAlias(for: entry.set, directory: directory) {
      dataSetIdentityCache[directory.path] = alias.packID
      return alias.packID
    }
    let source = ArcadeStore.fingerprint(Data(directory.path.utf8))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let revision = (try? encoder.encode(entry.set.campaign))
      .map(ArcadeStore.fingerprint) ?? "unavailable"
    let identity = entry.set.identifierKey
      + ":source-" + source
      + ":revision-" + revision
    dataSetIdentityCache[directory.path] = identity
    return identity
  }

  private func dataSetIndex(matching identity: String) -> Int? {
    if let exact = dataSets.firstIndex(where: { dataSetID($0) == identity }) {
      return exact
    }
    let legacyMatches = dataSets.indices.filter {
      dataSets[$0].set.identifierKey == identity
        || dataSets[$0].set.legacyIdentifierKey == identity
    }
    return legacyMatches.count == 1 ? legacyMatches[0] : nil
  }

  private func dataSetClaimCount(for legacyIdentity: String) -> Int {
    dataSets.count {
      $0.set.identifierKey == legacyIdentity
        || $0.set.legacyIdentifierKey == legacyIdentity
    }
  }

  private func savedClassicProgressData(
    for entry: (set: ClassicDataSet, directory: URL)
  ) -> Data? {
    let store = UserDefaults.standard
    func withCloud(_ data: Data?) -> Data? {
      let profileID = ArcadeStore.shared.records.activeProfileID
      let sessionID = ArcadeStore.shared.hotSeatID
      let imported = dataSetID(entry).contains(":source-")
      let revision = imported ? FanLevelLibrary.classicSourceRevision(for: entry.set.title, root: entry.directory) : nil
      let packID: String? = imported
        ? revision.map { "imported:" + $0 + ":" + ArcadeStore.fingerprint(Data(entry.directory.standardizedFileURL.path.utf8)) }
        : entry.set.identifierKey
      let learning = GameProgressPreferences.learning(profileID: profileID, sessionID: sessionID)
      var completed = packID.map { JourneySourceCompletion.classicIndices(packID: $0, learning: learning) } ?? []
      if let title = entry.set.title, !imported {
        completed.formUnion(GameProgressPreferences.completed(pack: "release/" + title.rawValue,
          profileID: sessionID.map { "hotseat." + $0 } ?? profileID))
      }
      guard !completed.isEmpty else { return data }
      let saved = data.flatMap { try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: $0) }
        .map(entry.set.migrateProgress)
      let merged = GameProgressPreferences.classicProgress(saved, completed: completed,
        ranks: ClassicGameFlow(campaign: entry.set.campaign).ranks)
      return (try? JSONEncoder().encode(merged)) ?? data
    }
    let scoped = ArcadeStore.shared.progressKey(
      "\(flowProgressKey).\(dataSetID(entry))")
    if let data = store.data(forKey: scoped) { return withCloud(data) }
    let identifierKey = ArcadeStore.shared.progressKey(
      "\(flowProgressKey).\(entry.set.identifierKey)")
    if dataSetClaimCount(for: entry.set.identifierKey) == 1,
       let data = store.data(forKey: identifierKey) {
      store.set(data, forKey: scoped)
      store.removeObject(forKey: identifierKey)
      return withCloud(data)
    }
    guard dataSetClaimCount(for: entry.set.legacyIdentifierKey) == 1 else { return withCloud(nil) }
    let legacyKey = ArcadeStore.shared.progressKey(
      "\(flowProgressKey).\(entry.set.legacyIdentifierKey)")
    guard let data = store.data(forKey: legacyKey) else { return withCloud(nil) }
    store.set(data, forKey: scoped)
    store.removeObject(forKey: legacyKey)
    return withCloud(data)
  }

  private func showLibraryWithoutClassicData(_ status: String) {
    dataSets = []
    dataSetIdentityCache = [:]
    campaign = nil
    session = nil
    gamePicker.removeAllItems()
    picker.removeAllItems()
    loadedFlowProgressKey = nil
    flow = ClassicGameFlow(ranks: [])
    rebuildLibrary()
    renderScreen()
    setStatus(status)
  }

  /**
   * Returns true for a repeated official release, but never for a scanned pack.
   */
  nonisolated private static func shouldSkipDetectedDataSet(
    kind: ClassicDataSet.Kind,
    title: ClassicTitle?,
    identifierKey: String,
    loadedOfficialKeys: Set<String>
  ) -> Bool {
    kind != .scanned && title != nil
      && loadedOfficialKeys.contains(identifierKey)
  }

  /**
   * Finds the non-fan data set for one release in candidate order.
   */
  private static func nonFanQuestDataSetIndex(
    for requestedTitle: ClassicTitle,
    in candidates: [(title: ClassicTitle?, kind: ClassicDataSet.Kind)]
  ) -> Int? {
    candidates.firstIndex { candidate in
      candidate.title == requestedTitle
        && (candidate.kind != .scanned
          || requestedTitle == .ohYesMoreLemmings)
    }
  }

  /**
   * Finds the installed data set used by the all-level run.
   */
  private func nonFanQuestDataSetIndex(for title: ClassicTitle) -> Int? {
    Self.nonFanQuestDataSetIndex(
      for: title,
      in: dataSets.map { (title: $0.set.title, kind: $0.set.kind) })
  }

  private struct LaunchContent: Sendable {
    let dataSets: [(set: ClassicDataSet, directory: URL)]
    let problems: [String]
  }

  private func contentDirectories() -> [URL] {
    // Accept the older single-directory preference so nothing is lost.
    var directories = gameDirectories
    if directories.isEmpty, let legacy = contentDirectory {
      directories = [legacy]
      gameDirectories = directories
    }
    let bundled = BundledGameResources.classicDirectories(in: GameResources.bundle)
    directories = bundled + directories.filter { !bundled.contains($0) }
    if AppDistribution.isStore {
      for directory in AppDistribution.ownedDirectories(for: .classic) where !directories.contains(directory) {
        directories.append(directory)
      }
    }
    return directories
  }

  nonisolated private static func discoverContent(directories: [URL], starter: URL?, portsRoot: URL?) -> LaunchContent {
    // A folder is identified rather than assumed, so any title in this
    // format loads without a hand-written order table.
    var problems: [String] = []
    var loaded: [(offset: Int, set: ClassicDataSet, directory: URL)] = []
    var loadedOfficialKeys: Set<String> = []
    for (offset, directory) in directories.enumerated() {
      do {
        let set = try ClassicDataSet.detect(directory: directory)
        // Prefer the embedded copy when the same official release appears
        // twice. A scanned fan campaign can resemble an official release by
        // level count, so it must keep its own Fan Lemmings entry.
        if Self.shouldSkipDetectedDataSet(
          kind: set.kind,
          title: set.title,
          identifierKey: set.identifierKey,
          loadedOfficialKeys: loadedOfficialKeys
        ) { continue }
        loaded.append((offset, set, directory))
        if set.kind != .scanned, set.title != nil {
          loadedOfficialKeys.insert(set.identifierKey)
        }
      } catch {
        problems.append("\(directory.lastPathComponent): \(error)")
      }
    }

    // Imported folders may be added in any order. The game list is always the
    // authored canon; unknown/custom data follows it in import order.
    loaded.sort { lhs, rhs in
      let left = lhs.set.title?.canonOrder ?? Int.max
      let right = rhs.set.title?.canonOrder ?? Int.max
      return left == right ? lhs.offset < rhs.offset : left < right
    }
    var dataSets = loaded.map { ($0.set, $0.directory) }
    if let starter, let dataSet = try? GameStarterContent.dataSet(in: starter) {
      dataSets.insert((dataSet, starter), at: 0)
    }

    // The port-exclusive pack is built from levels held in memory rather than
    // scanned from a folder, so it is appended after the scan instead of being
    // discovered by it. Each rank resolves artwork from its source release.
    if let root = portsRoot {
      let amigaRoot = root.appendingPathComponent("amiga_extracted", isDirectory: true)
      if let pack = try? PortExclusivePack.dataSet(amigaRoot: amigaRoot, portsRoot: root),
        pack.campaign.levels.count > 0 {
        dataSets.append((pack, root))
      }
    }

    return LaunchContent(dataSets: dataSets, problems: problems)
  }

  private func loadContentForLaunch() async {
    let directories = contentDirectories()
    guard !directories.isEmpty || AppDistribution.isStore else {
      buildMenu()
      showLibraryWithoutClassicData(L10n.text("Add a game folder, or open a .nxlv level."))
      return
    }
    let starter = AppDistribution.isStore && NeoLemmixStarter.root() == nil ? GameStarterContent.directory() : nil
    let portsRoot = GameResources.resourceURL?.appendingPathComponent("Ports", isDirectory: true)
    let discovered = await Task.detached(priority: .userInitiated) {
      Self.discoverContent(directories: directories, starter: starter, portsRoot: portsRoot)
    }.value
    guard !Task.isCancelled else { return }
    buildMenu()
    applyDiscoveredContent(discovered)
  }

  private func loadContent() {
    let directories = contentDirectories()
    guard !directories.isEmpty || AppDistribution.isStore else {
      showLibraryWithoutClassicData(L10n.text("Add a game folder, or open a .nxlv level."))
      return
    }
    let starter = AppDistribution.isStore && NeoLemmixStarter.root() == nil ? GameStarterContent.directory() : nil
    let portsRoot = GameResources.resourceURL?.appendingPathComponent("Ports", isDirectory: true)
    applyDiscoveredContent(Self.discoverContent(directories: directories, starter: starter, portsRoot: portsRoot))
  }

  private func applyDiscoveredContent(_ content: LaunchContent) {
    dataSets = content.dataSets
    dataSetIdentityCache = [:]
    let problems = content.problems
    gamePicker.removeAllItems()
    for entry in dataSets {
      gamePicker.addItem(
        withTitle: "\(GameStarterContent.isStarter(directory: entry.directory) ? GameStarterContent.displayName : entry.set.name) (\(entry.set.campaign.levels.count))")
    }
    guard !dataSets.isEmpty else {
      let status = AppDistribution.isStore && NeoLemmixStarter.root() != nil
        ? "" : L10n.text("No Lemmings data found. \(problems.first ?? "")")
      showLibraryWithoutClassicData(status)
      return
    }
    gamePicker.selectItem(at: 0)
    selectDataSet()
    returnToLibrary()
  }

  /// Points the app at the release a launch choice refers to.
  private func openChapter(_ title: ClassicTitle) throws {
    guard let index = nonFanQuestDataSetIndex(for: title) else {
      throw NSError(
        domain: "UnifiedGameLibrary",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: L10n.text("The selected release is not available.")])
    }
    let previousIndex = gamePicker.indexOfSelectedItem
    gamePicker.selectItem(at: index)
    do { try applyDataSetSelection(at: index) }
    catch {
      if dataSets.indices.contains(previousIndex) {
        gamePicker.selectItem(at: previousIndex)
        configureFrontEndArtwork()
      }
      throw error
    }
  }

  /// The Macintosh artwork folder a release uses.
  private func macArtworkFamily(for title: ClassicTitle) -> String? {
    switch title {
    case .lemmings: return "lemmings"
    case .ohNoMoreLemmings: return "ohno"
    case .xmasLemmings1991, .xmasLemmings1992: return "xmas"
    case .holidayLemmings1993, .holidayLemmings1994: return "holiday"
    default: return nil
    }
  }

  /// Gives the menus the release's own lettering, logo and icons.
  ///
  /// This does not depend on the artwork chosen for levels. The Macintosh
  /// release is the only one whose character set is decoded, so its lettering
  /// is what every menu uses. Without it the menus fall back to a system font.
  private func configureFrontEndArtwork() {
    guard let resources = GameResources.resourceURL else { return }
    // The menus keep their lettering whatever is selected, which is the whole
    // point of holding this separately from the level artwork. Selecting a pack
    // with no Macintosh artwork of its own, or a release whose data is missing,
    // used to drop the menus back to a system font and lose the logo with them.
    let selected = dataSets.indices.contains(gamePicker.indexOfSelectedItem)
      ? dataSets[gamePicker.indexOfSelectedItem].set.title : nil
    let family = selected.flatMap(macArtworkFamily(for:)) ?? "lemmings"
    let key = "MacArtwork/" + family
    let art: ClassicMacArtwork
    if let cached = macArtworkCache[key] {
      art = cached
    } else {
      guard let loaded = try? ClassicMacArtwork(
        directory: resources.appendingPathComponent("MacArtwork").appendingPathComponent(family))
      else { return }
      macArtworkCache[key] = loaded
      art = loaded
    }
    playfield.interfaceArtwork = art
    panel.interfaceArtwork = art
  }

  @objc private func selectDataSet() {
    if let daily = forumDaily {
      if daily.previousGameIndex >= 0 && daily.previousGameIndex < gamePicker.numberOfItems { gamePicker.selectItem(at: daily.previousGameIndex) }
      return
    }
    let index = max(0, min(gamePicker.indexOfSelectedItem, dataSets.count - 1))
    guard index < dataSets.count else { return }
    do { try applyDataSetSelection(at: index) }
    catch { setStatus("\(dataSets[index].set.name): \(error)") }
  }

  private func applyDataSetSelection(
    at index: Int,
    using replacement: (set: ClassicDataSet, directory: URL)? = nil,
    preparedArtwork: PreparedClassicArtwork? = nil
  ) throws {
    guard dataSets.indices.contains(index) else {
      throw NSError(domain: "LevelBrowser", code: 1,
        userInfo: [NSLocalizedDescriptionKey: L10n.text("The selected game data is no longer available.")])
    }
    defer { configureFrontEndArtwork() }
    let entry = replacement ?? dataSets[index]
    if replacement != nil {
      dataSetIdentityCache.removeValue(
        forKey: dataSetDirectoryKey(entry.directory))
    }
    let prepared: PreparedClassicArtwork
    if let preparedArtwork {
      prepared = preparedArtwork
    } else if entry.set.title == .ohYesMoreLemmings,
              let first = entry.set.campaign.levels.first {
      prepared = try Self.readPortArtwork(
        first, dataSet: entry.set, portsRoot: entry.directory)
    } else {
      prepared = try Self.readClassicArtwork(
        directory: entry.directory,
        styles: entry.set.groundStyles,
        specialIndices: entry.set.specialIndices)
    }
    installClassicArtwork(prepared)
    currentNxlvURL = nil
    currentNeoStylesRoot = nil
    neoArtworkContext = nil
    neoArtworkGeneration &+= 1
    loadedNeoArtwork = .standard
    if replacement != nil {
      dataSets[index] = entry
      gamePicker.item(at: index)?.title =
        "\(entry.set.name) (\(entry.set.campaign.levels.count))"
    }
    if UserDefaults.standard.string(forKey: musicPathKey) == nil {
      let folder: String
      switch entry.set.title {
      case .ohNoMoreLemmings: folder = "oh_no_more_lemmings_music_mod"
      case .xmasLemmings1991, .xmasLemmings1992, .holidayLemmings1993, .holidayLemmings1994:
        folder = "holiday_lemmings_music_mod"
      default: folder = "lemmings_music_mod"
      }
      if let bundled = BundledGameResources.music(folder, in: GameResources.bundle) { music.loadLibrary(at: bundled) }
    }

    campaign = entry.set.campaign
    classicSelectionRecordsCampaignProgress = true
    var built = ClassicGameFlow(campaign: entry.set.campaign)
    let savedData = savedClassicProgressData(for: entry)
    if let data = savedData,
      let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) {
      built.restore(entry.set.migrateProgress(saved))
    }
    flow = built
    loadedFlowProgressKey = ArcadeStore.shared.progressKey("\(flowProgressKey).\(dataSetID(entry))")
    saveProgress()
    rankChoice = 0
    picker.removeAllItems()
    for (offset, level) in entry.set.campaign.levels.enumerated() {
      picker.addItem(withTitle: "\(offset + 1). \(level.rank) — \(level.level.title)")
    }
    refreshClassicLevelPickerAvailability()
    picker.selectItem(at: 0)
    showTitle()
    rebuildLibrary()
  }

  // MARK: - Official levels

  /// Loads the level at a campaign index without changing the flow.
  private func loadLevel(at index: Int) {
    guard let campaign, index < campaign.levels.count else { return }
    picker.selectItem(at: index)
    chooseShuffledSources()
    buildLevel(campaign.levels[index])
  }

  /// Draws the artwork and soundtrack for a level when shuffle is on.
  ///
  /// The choice is made once per level rather than once per frame, so a level
  /// keeps one look and one tune from beginning to end. Sources the data does
  /// not provide never come up, because the list comes from what is installed.
  private func chooseShuffledSources() {
    let options = settingsOptions()
    levelGraphics = settings.shuffleGraphics ? options.graphics.randomElement() : nil
    if settings.shuffleMusic {
      // Silence is a valid setting but a poor thing to shuffle into.
      let playable = options.music.filter {
        if case let .remix(name) = $0 { return SoundtrackPlayer.isSeasonal(name) == seasonalMusic }
        return $0 != .silent
      }
      levelMusic = playable.randomElement()
    } else {
      levelMusic = nil
    }
  }

  /// The artwork in force, which is the shuffled choice when there is one.
  private var activeGraphics: ClassicGraphicsSource { levelGraphics ?? settings.graphics }
  private var gameplayGraphics: [ClassicGraphicsSource] {
    let available = settingsOptions().graphics
    if session is NeoLemmixSession {
      return available.filter { $0 == .dosVGA || $0 == .macintosh }
    }
    return available
  }

  private func cycleGameplayGraphics() {
    let choices = gameplayGraphics
    var updated = settings
    if session is NeoLemmixSession {
      let pair = settings.neoLemmixArtwork
      updated.neoLemmixArtwork = pair.nextPreset
    } else {
      guard choices.count > 1 else { return }
      updated.graphics = choices[((choices.firstIndex(of: activeGraphics) ?? -1) + 1) % choices.count]
    }
    // Override this level's shuffled artwork. Future levels still honour Shuffle.
    levelGraphics = nil
    apply(updated, forceArtworkRefresh: true)
    settingsWindow?.update(options: settingsOptions(), settings: settings)
  }
  private var musicTitle: ClassicTitle? {
    guard !fanPlaying, currentNxlvURL == nil,
      dataSets.indices.contains(gamePicker.indexOfSelectedItem) else { return nil }
    return dataSets[gamePicker.indexOfSelectedItem].set.title
  }
  private var seasonalMusic: Bool { SoundtrackPlayer.isSeasonal(musicTitle) }
  private lazy var macintoshMusic: ClassicMacMusicLibrary? = GameResources.resourceURL
    .flatMap { ClassicMacMusicLibrary(root: $0.appendingPathComponent("MacMusic")) }
  /// The starting menu theme stays fixed unless the user skips it.
  private var menuTheme: MenuThemeSelection.Choice?
  /// Suppress the theme when passing through the library to another attempt.
  private var suppressLibraryTheme = false
  private var showsMainMenu: Bool {
    guard !fanPlaying, currentNxlvURL == nil, phase != .playing, let screen = flow?.screen else { return false }
    switch screen {
    case .title, .rankSelect: return true
    default: return false
    }
  }
  private var activeMusic: ClassicMusicSource {
    let source = levelMusic ?? settings.music
    if seasonalMusic, source != .silent, source != .adaptiveDJ, source != .macintoshMIDI { return .amigaModules }
    return source
  }

  @objc private func levelChanged() {
    if let daily = forumDaily {
      if daily.previousLevelIndex >= 0 && daily.previousLevelIndex < picker.numberOfItems { picker.selectItem(at: daily.previousLevelIndex) }
      return
    }
    guard var current = flow, let campaign,
      picker.indexOfSelectedItem < campaign.levels.count else { return }
    // Choosing from the list jumps there, keeping the run intact.
    let target = picker.indexOfSelectedItem
    let isUnlocked = current.isLevelUnlocked(target)
    let continuesAuthorisedAttempt: Bool
    switch current.screen {
    case .briefing, .playing, .results:
      continuesAuthorisedAttempt = !classicSelectionRecordsCampaignProgress
        && current.currentLevelIndex == target
    default:
      continuesAuthorisedAttempt = false
    }
    guard settings.unlockAllClassicLevels || sequenceIsActive
            || restoringCheckpoint || continuesAuthorisedAttempt || isUnlocked else {
      picker.selectItem(at: current.currentLevelIndex ?? 0)
      setStatus(L10n.text("Level locked. Complete the preceding level or change the Classic unlock setting."))
      effects.play(.actionRejected)
      return
    }
    let recordsCampaignProgress = weeklyPlaying == nil && sequencePlayingIdentity == nil && isUnlocked
    classicSelectionRecordsCampaignProgress = recordsCampaignProgress
    for (rankIndex, rank) in current.ranks.enumerated() {
      if let position = rank.levelIndices.firstIndex(of: target) {
        current.selectLevel(
          rank: rankIndex,
          position: position,
          recordsCampaignProgress: recordsCampaignProgress)
        flow = current
        renderScreen()
        return
      }
    }
  }

  private var artworkLevel: ClassicLevel?
  private var artworkGroundOverride: ClassicGroundSet?
  private var artworkSpecialOverride: ClassicSpecialGraphic?

  nonisolated private static let decodedClassicArtwork = GameAssetCache<PreparedClassicArtwork>(capacity: 8)

  nonisolated private static func readClassicArtwork(
    directory: URL,
    styles: [Int],
    specialIndices: [Int],
    fallbackDirectory: URL? = nil,
    portArtworkFamily: String? = nil
  ) throws -> PreparedClassicArtwork {
    let cacheKey = GameAssetCache<PreparedClassicArtwork>.bundledKey(directory).flatMap { root -> String? in
      if let fallbackDirectory, GameAssetCache<PreparedClassicArtwork>.bundledKey(fallbackDirectory) == nil { return nil }
      return root + ":" + String(describing: styles) + ":" + String(describing: specialIndices)
        + ":" + (fallbackDirectory?.path ?? "") + ":" + (portArtworkFamily ?? "")
    }
    if let cacheKey, let cached = decodedClassicArtwork.value(for: cacheKey) { return cached }
    var newGrounds: [Int: ClassicGroundSet] = [:]
    var newSpecials: [Int: ClassicSpecialGraphic] = [:]
    for style in styles { newGrounds[style] = try ClassicGroundSet.load(style: style, from: directory, fallbackDirectory: fallbackDirectory) }
    for index in specialIndices { newSpecials[index + 1] = try ClassicSpecialGraphic.load(index: index, from: directory, fallbackDirectory: fallbackDirectory) }
    let newAssets = GameStarterContent.isStarter(directory: directory)
      ? nil : try ClassicMainDATAssets.load(from: fallbackDirectory ?? directory)
    let result = PreparedClassicArtwork(
      grounds: newGrounds,
      specials: newSpecials,
      assets: newAssets,
      directory: directory,
      portArtworkFamily: portArtworkFamily)
    if let cacheKey { decodedClassicArtwork.insert(result, for: cacheKey) }
    return result
  }

  private func installClassicArtwork(_ prepared: PreparedClassicArtwork) {
    grounds = prepared.grounds
    specials = prepared.specials
    assets = prepared.assets
    loadedArtworkDirectory = prepared.directory
    portArtworkFamily = prepared.portArtworkFamily
    playfield.assets = prepared.assets
    playfield.invalidateSprites()
  }

  private func loadClassicArtwork(directory: URL, styles: [Int], specialIndices: [Int], fallbackDirectory: URL? = nil) throws {
    installClassicArtwork(try Self.readClassicArtwork(
      directory: directory,
      styles: styles,
      specialIndices: specialIndices,
      fallbackDirectory: fallbackDirectory))
  }

  nonisolated private static func readPortArtwork(
    _ entry: ClassicCampaignLevel,
    dataSet: ClassicDataSet,
    portsRoot: URL
  ) throws -> PreparedClassicArtwork {
    let directory = PortExclusivePack.artworkDirectory(for: entry, portsRoot: portsRoot)
    let levels = dataSet.campaign.levels.filter {
      PortExclusivePack.artworkDirectory(for: $0, portsRoot: portsRoot) == directory
    }
    return try readClassicArtwork(
      directory: directory,
      styles: Set(levels.map { $0.level.groundStyle }).sorted(),
      specialIndices: Set(levels.map { $0.level.specialStyle - 1 }).filter { $0 >= 0 }.sorted(),
      fallbackDirectory: PortExclusivePack.fallbackArtworkDirectory(for: entry, portsRoot: portsRoot),
      portArtworkFamily: entry.rank == "Oh No! More Lemmings Versus" ? "ohno" : "lemmings")
  }

  private func preparePortArtwork(_ entry: ClassicCampaignLevel, dataSet: ClassicDataSet, portsRoot: URL) throws {
    let directory = PortExclusivePack.artworkDirectory(for: entry, portsRoot: portsRoot)
    guard directory != loadedArtworkDirectory else { return }
    installClassicArtwork(try Self.readPortArtwork(
      entry, dataSet: dataSet, portsRoot: portsRoot))
  }

  /// Builds and starts a level.
  ///
  /// `groundOverride` is for levels that do not belong to the loaded game. A
  /// fan level names its own ground set, which is usually from a different
  /// release than the one currently open, so it arrives with the set already
  /// resolved rather than being looked up in this game's styles.
  @discardableResult
  private func buildLevel(
    _ entry: ClassicCampaignLevel, groundOverride: ClassicGroundSet? = nil,
    specialOverride: ClassicSpecialGraphic? = nil, assetsOverride: ClassicMainDATAssets? = nil,
    mechanicsOverride: ClassicDOSMechanics? = nil,
    forum: (calendar: ClassicForumChallengeCalendar, day: Int, saved: ClassicForumChallengeCheckpoint?)? = nil
  ) -> Bool {
    currentNxlvURL = nil
    currentNeoStylesRoot = nil
    neoArtworkContext = nil
    neoArtworkGeneration &+= 1
    loadedNeoArtwork = .standard
    let level = entry.level
    do {
      if groundOverride == nil, dataSets.indices.contains(gamePicker.indexOfSelectedItem) {
        let dataSet = dataSets[gamePicker.indexOfSelectedItem]
        if dataSet.set.title == .ohYesMoreLemmings {
          try preparePortArtwork(entry, dataSet: dataSet.set, portsRoot: dataSet.directory)
        }
      }
      guard let ground = groundOverride ?? grounds[level.groundStyle] else {
        setStatus(L10n.text("Level unavailable"))
        return false
      }
      let rendered = try ClassicLevelRenderer.render(
        level, groundSet: ground, specialGraphic: groundOverride == nil ? specials[level.specialStyle] : specialOverride,
        objectSemantics: groundOverride == nil || forum != nil ? .dos : .forFanLevel(level, groundSet: ground))

      // The DOS engine derives entrances, exits and hazards from the level's
      // own trigger zones, so nothing is positioned by hand here. Fan levels
      // with only late exits use Golems object slots.
      var title: ClassicTitle?
      if groundOverride == nil, dataSets.indices.contains(gamePicker.indexOfSelectedItem) {
        title = dataSets[gamePicker.indexOfSelectedItem].set.title
      }
      let mechanics = mechanicsOverride ?? ClassicDOSMechanics(title: title, rank: entry.rank)
      let clock: ClassicDOSClock = groundOverride == nil || forum != nil ? .dos : .golems
      let simulation: ClassicDOSSimulation
      if let assets = assetsOverride ?? assets {
        simulation = try ClassicDOSSimulation(
          level: level, renderedLevel: rendered, mainDATAssets: assets, mechanics: mechanics, clock: clock)
      } else {
        simulation = try ClassicDOSSimulation(level: level, renderedLevel: rendered,
          mechanics: mechanics, clock: clock)
      }
      guard let image = makeImage(
        width: rendered.width, height: rendered.height, rgba: [UInt8](rendered.rgba))
      else {
        setStatus(L10n.text("Level error: could not create the level image"))
        return false
      }
      playfield.assets = assetsOverride ?? assets
      playfield.invalidateSprites()
      playfield.classicScene = rendered
      playfield.levelImage = image
      configureArtwork(level, rendered: rendered, groundOverride: groundOverride,
        specialOverride: specialOverride)
      applyClassicPalette(from: ground)
      panel.panelImage = makePanelImage(assetsOverride: assetsOverride)

      if let forum {
        adopt(try ClassicSession(forumBase: simulation, calendar: forum.calendar, day: forum.day,
          saved: forum.saved, width: rendered.width, height: rendered.height))
      } else {
        adopt(ClassicSession(simulation: simulation, width: rendered.width, height: rendered.height))
      }
      // startX is the authored left edge of the original 320-pixel view.
      playfield.viewport.center(on: Double(level.startX) + 160)
      syncPanelViewport()
      return true
    } catch {
      setStatus(L10n.text("Level error: \(error)"))
      return false
    }
  }

  private func applyClassicPalette(from ground: ClassicGroundSet) {
    guard let palette = try? ClassicLemmingPalette.inLevelVGA(terrainPalette: ground.terrainPalette) else { return }
    playfield.palette = settings.colorDepth == .amigaOCS ? palette.quantizedToAmigaOCS : palette
    playfield.invalidateSprites()
  }

  private func configureArtwork(_ level: ClassicLevel, rendered: ClassicRenderedLevel,
    groundOverride: ClassicGroundSet? = nil, specialOverride: ClassicSpecialGraphic? = nil) {
    playfield.macScene = nil
    playfield.macArtwork = nil
    playfield.imageScale = 1
    panel.macArtwork = nil
    panel.usesMacStyleControls = false
    artworkLevel = level
    artworkGroundOverride = groundOverride
    artworkSpecialOverride = specialOverride
    if playfield.usesLixArtwork {
      switch level.title {
      case "Float to Safety": playfield.lixSceneTheme = .earth
      case "Over the Rise": playfield.lixSceneTheme = .wood
      default: playfield.lixSceneTheme = .brick
      }
      return
    }
    guard [.macintosh, .macintoshMonochrome, .amiga].contains(activeGraphics),
      groundOverride != nil || dataSets.indices.contains(gamePicker.indexOfSelectedItem),
      let resources = GameResources.resourceURL else { return }
    let source = activeGraphics == .amiga ? "AmigaArtwork"
      : activeGraphics == .macintoshMonochrome ? "MacArtwork/monochrome" : "MacArtwork"
    let root = resources.appendingPathComponent(source)
    let family: String
    let fanMatch = groundOverride.flatMap {
      FanLevelLibrary.artworkMatch(for: level, ground: $0, special: specialOverride,
        portsRoot: resources.appendingPathComponent("Ports"))
    }
    if groundOverride != nil {
      family = fanMatch?.family ?? "lemmings"
    } else {
      switch dataSets[gamePicker.indexOfSelectedItem].set.title {
      case .lemmings: family = "lemmings"
      case .ohNoMoreLemmings: family = "ohno"
      case .xmasLemmings1991, .xmasLemmings1992: family = "xmas"
      case .holidayLemmings1993, .holidayLemmings1994: family = "holiday"
      case .ohYesMoreLemmings: guard let portArtworkFamily else { return }; family = portArtworkFamily
      default: return
      }
    }
    do {
      let key = source + "/" + family
      let art: ClassicMacArtwork
      if let cached = macArtworkCache[key] { art = cached }
      else {
        art = try ClassicMacArtwork(directory: root.appendingPathComponent(family))
        macArtworkCache[key] = art
      }
      if activeGraphics == .amiga, groundOverride != nil {
        guard let fanMatch, (fanMatch.pieces.share(of: level) ?? 1) >= 0.5,
          level.specialStyle == 0 || fanMatch.pieces.special else { return }
      }
      // Macintosh mode reconstructs changed pieces from the pack's source pixels.
      guard groundOverride == nil || fanMatch != nil else { return }
      let scene = try ClassicMacScene(level: level, rendered: rendered, artwork: art,
        groundSet: groundOverride ?? grounds[level.groundStyle], match: fanMatch?.pieces,
        reconstructUnmatched: activeGraphics != .amiga)
      playfield.macScene = scene
      playfield.macArtwork = art
      panel.macArtwork = art
      panel.usesMacStyleControls = activeGraphics != .amiga
    } catch {
      setStatus(L10n.text("\(settings.graphics.displayName) artwork unavailable for this level: \(error)"))
    }
  }

  // MARK: - Level browser

  private func cancelPendingLevelPreparation() {
    guard levelBrowserLoadTask != nil || levelBrowserFanLoadTask != nil
      || levelBrowserLaunchTask != nil || playlistFanLoadTask != nil else { return }
    cancelLevelSelectionLoading()
  }

  private func cancelLevelSelectionLoading() {
    GameScreen.shared.clearLoading()
    let pendingSequenceRunID = sequenceLaunchRunID
    levelBrowserLoadTask?.cancel()
    levelBrowserDiscoveryTask?.cancel()
    levelBrowserFanLoadTask?.cancel()
    levelBrowserFanDiscoveryTask?.cancel()
    levelBrowserLaunchTask?.cancel()
    levelBrowserLoadTask = nil
    levelBrowserDiscoveryTask = nil
    levelBrowserFanLoadTask = nil
    levelBrowserFanDiscoveryTask = nil
    levelBrowserLaunchTask = nil
    levelBrowserLaunchID = nil
    cancelPlaylistFanLoading()
    clearSequenceLaunch(pendingSequenceRunID)
  }

  @objc private func showLevelBrowser() {
    openLevelBrowser(family: nil)
  }

  private var currentPreparedDiscovery: LevelBrowserDiscovery? {
    guard let prepared = preparedLevelBrowserDiscovery,
      prepared.classic.map({ $0.directory }) == dataSets.map({ $0.directory }),
      prepared.neoLemmixRoot?.standardizedFileURL == neoLevelsDirectory?.standardizedFileURL,
      prepared.lemmings2Root == (try? AppDistribution.lemmings2())?.standardizedFileURL,
      prepared.lemmings3Root == (try? AppDistribution.lemmings3())?.standardizedFileURL,
      prepared.nativeProgress == nativeBrowserProgressSnapshot(lemmings2Root: prepared.lemmings2Root,
        lemmings3Root: prepared.lemmings3Root) else { return nil }
    return prepared
  }

  private func openLevelBrowser(family: HomeContentFamily?, showsPlaylists: Bool = false, showsJourney: Bool = false) {
    guard allowNavigationAwayFromSequence() else { return }
    if let page = fanGroupPages.first, GameScreen.shared.contains(page) { GameScreen.shared.dismiss(page) }
    // Keep one pack browser root so live catalogue refreshes always update the
    // page the player can return to.
    if let page = levelBrowserPackPage, GameScreen.shared.contains(page) {
      GameScreen.shared.dismiss(page)
    }
    if let prepared = currentPreparedDiscovery {
      presentPreparedLevelBrowser(prepared, family: family, showsPlaylists: showsPlaylists, showsJourney: showsJourney)
      return
    }
    let browserTitle = showsJourney ? LearningJourney.title : showsPlaylists ? L10n.text("Playlists") : family?.displayName ?? L10n.text("Level Select")
    let discoveryTask: Task<LevelBrowserDiscovery?, Never>
    if let warm = levelBrowserWarmTask, !warm.isCancelled { discoveryTask = warm }
    else { discoveryTask = makeLevelBrowserDiscoveryTask() }
    levelBrowserDiscoveryTask = discoveryTask
    let loading = GameScreen.shared.beginLoading(owner: window, gameLaunch: showsJourney)
    levelBrowserLoadTask = Task { [weak self] in
      defer { GameScreen.shared.endLoading(loading) }
      guard let discovery = await discoveryTask.value,
            !Task.isCancelled, let self,
            self.window.attachedSheet == nil else { return }
      levelBrowserLoadTask = nil
      levelBrowserDiscoveryTask = nil
      guard discovery.nativeProgress == nativeBrowserProgressSnapshot(lemmings2Root: discovery.lemmings2Root,
        lemmings3Root: discovery.lemmings3Root) else {
        preparedLevelBrowserDiscovery = nil
        levelBrowserWarmTask = nil
        GameScreen.shared.endLoading(loading)
        openLevelBrowser(family: family, showsPlaylists: showsPlaylists, showsJourney: showsJourney)
        return
      }
      rebuildLevelCatalogue(discovery)
      if showsJourney {
        GameScreen.shared.endLoading(loading)
        presentLearningJourney(start: true)
        return
      }
      if showsPlaylists {
        presentPlaylistLibrary()
        return
      }
      if family == .fan { presentFanLevelGroups(); return }
      let packs = levelBrowserPacks(for: family)
      guard !packs.isEmpty else {
        GameScreen.shared.message(browserTitle,
          detail: L10n.text("No \(browserTitle) level packs are available in this build."))
        return
      }
      if packs.count == 1, let pack = packs.first {
        presentLevelBrowser(for: pack)
      } else {
        presentLevelPackBrowser(packs: packs, title: browserTitle)
      }
    }
  }

  private func nativeBrowserProgressSnapshot(lemmings2Root: URL?, lemmings3Root: URL?) -> NativeBrowserProgressSnapshot {
    let store = ArcadeStore.shared
    return NativeBrowserProgressSnapshot(profileID: store.records.activeProfileID, hotSeatID: store.hotSeatID,
      lemmings2Root: lemmings2Root,
      lemmings2Progress: lemmings2Root.flatMap { Lemmings2PlayWindow.browserProgressData(root: $0) },
      lemmings3Root: lemmings3Root,
      lemmings3Progress: lemmings3Root.map { Lemmings3PlayWindow.browserProgressData(root: $0) } ?? [:])
  }

  private func makeLevelBrowserDiscoveryTask() -> Task<LevelBrowserDiscovery?, Never> {
    let classic = dataSets.map {
      let verified = LevelVerificationPolicy.isShippedClassic(directory: $0.directory, title: $0.set.title)
      return LevelBrowserClassicSource(dataSet: $0.set, directory: $0.directory,
        sourceFingerprint: nil, sourceRevision: nil, isVerified: verified)
    }
    let lemmings2Root = (try? AppDistribution.lemmings2())?.standardizedFileURL
    let lemmings3Root = (try? AppDistribution.lemmings3())?.standardizedFileURL
    let nativeProgress = nativeBrowserProgressSnapshot(lemmings2Root: lemmings2Root, lemmings3Root: lemmings3Root)
    let lemmings2Progress = nativeProgress.lemmings2Progress
    let lemmings3Progress = nativeProgress.lemmings3Progress
    let neoLemmixRoot = neoLevelsDirectory
    let neoLemmixSources = neoLemmixSources

    return Task.detached(priority: .utility) {
      () -> LevelBrowserDiscovery? in
        guard !Task.isCancelled else { return nil }
        let refreshedClassic = classic.compactMap { source -> LevelBrowserClassicSource? in
          guard !Task.isCancelled else { return nil }
          guard let before = FanLevelLibrary.classicSourceRevision(
            for: source.dataSet.title, root: source.directory) else {
            return nil
          }
          if source.isVerified {
            let alias = ClassicSourceIdentity.canonicalAlias(for: source.dataSet, directory: source.directory)
            let canonicalPackID = GameStarterContent.isStarter(directory: source.directory)
              ? StarterPlaylistCatalogue.authoredPackID : alias?.packID
            return LevelBrowserClassicSource(
              dataSet: source.dataSet,
              directory: source.directory,
              sourceFingerprint: GameAssetCache<String>.bundledKey(source.directory) == nil && canonicalPackID == nil ? before : nil,
              sourceRevision: before,
              isVerified: true,
              canonicalPackID: canonicalPackID)
          }
          guard
                let dataSet = try? ClassicDataSet.detect(directory: source.directory),
                let fingerprint = FanLevelLibrary.classicSourceRevision(
                  for: dataSet.title, root: source.directory),
                fingerprint == before
          else { return nil }
          let alias = ClassicSourceIdentity.canonicalAlias(for: dataSet, directory: source.directory)
          guard FanLevelLibrary.classicSourceRevision(for: dataSet.title, root: source.directory) == fingerprint
          else { return nil }
          return LevelBrowserClassicSource(
            dataSet: dataSet,
            directory: source.directory,
            sourceFingerprint: fingerprint,
            sourceRevision: fingerprint,
            isVerified: alias != nil,
            canonicalPackID: alias?.packID)
        }
        guard !Task.isCancelled else { return nil }
        let neoLemmix = NeoLemmixLibrary.discover(neoLemmixSources)
        guard !Task.isCancelled else { return nil }
        let tribesCatalogue: Lemmings2PlayWindow.BrowserCatalogue? = lemmings2Root.flatMap {
          try? Lemmings2PlayWindow.warmAssets(root: $0)
          guard !Task.isCancelled else { return nil }
          return try? Lemmings2PlayWindow.browserCatalogue(root: $0)
        }
        let lemmings2 = tribesCatalogue.map {
          Lemmings2PlayWindow.applyingBrowserProgress(lemmings2Progress, to: $0.levels, campaign: $0.campaign)
        } ?? []
        guard !Task.isCancelled else { return nil }
        let chroniclesCatalogue: Lemmings3PlayWindow.BrowserCatalogue? = lemmings3Root.flatMap {
          try? Lemmings3PlayWindow.warmAssets(root: $0)
          guard !Task.isCancelled else { return nil }
          return try? Lemmings3PlayWindow.browserCatalogue(root: $0)
        }
        let lemmings3 = chroniclesCatalogue.map {
          Lemmings3PlayWindow.applyingBrowserProgress(lemmings3Progress, to: $0.levels, campaigns: $0.campaigns)
        } ?? []
        guard !Task.isCancelled else { return nil }
        return LevelBrowserDiscovery(
          classic: refreshedClassic,
          neoLemmixRoot: neoLemmixRoot,
          neoLemmix: neoLemmix,
          lemmings2Root: lemmings2Root,
          lemmings2: lemmings2,
          lemmings3Root: lemmings3Root,
          lemmings3: lemmings3,
          nativeProgress: nativeProgress,
          tribesCatalogue: tribesCatalogue,
          chroniclesCatalogue: chroniclesCatalogue)
    }
  }

  private func warmLevelBrowserCatalogue() {
    guard levelBrowserWarmTask == nil, !sequelIsActive, phase != .playing else { return }
    let generation = UUID(); levelBrowserWarmGeneration = generation
    let task = makeLevelBrowserDiscoveryTask()
    levelBrowserWarmTask = task
    Task { [weak self] in
      let discovery = await task.value
      guard let self, self.levelBrowserWarmGeneration == generation, !task.isCancelled else { return }
      self.levelBrowserWarmTask = nil
      if let discovery {
        if discovery.classic.allSatisfy({ $0.isVerified && $0.sourceFingerprint == nil }) {
          self.preparedLevelBrowserDiscovery = discovery
        }
        self.neoInventory = .init(discovery.neoLemmix.map(\.pack))
        if self.shouldOfferNeoStarter, self.introductionPack == nil {
          self.introductionPack = NeoLemmixStarter.bundledPack(in: discovery.neoLemmix)
        }
        if self.flow?.screen == .title { self.renderScreen() }
      }
    }
  }

  private func refreshHomeBackdrop() {
    guard flow?.screen == .title, fanScreen == .off, !fanPlaying, !sequelIsActive,
          !GameScreen.shared.isPresented else { return }
    let profile = ArcadeStore.shared.playingProfileID
    let recent = try? LevelCollections.store(profileID: profile).recentlyPlayed.first
    let key = profile + ":" + (recent?.id.uuidString ?? "random")
    guard homeBackdropKey != key else { return }
    homeBackdropTask?.cancel()
    homeBackdropKey = key
    let prepared = preparedLevelBrowserDiscovery
    let discoveryTask = prepared == nil ? (levelBrowserWarmTask ?? makeLevelBrowserDiscoveryTask()) : nil
    homeBackdropTask = Task { [weak self] in
      let discovery = await discoveryTask?.value ?? prepared
      guard !Task.isCancelled, let self, self.homeBackdropKey == key, let discovery,
            self.flow?.screen == .title, !self.sequelIsActive else { return }
      guard !GameScreen.shared.isPresented else {
        self.homeBackdropKey = nil; self.homeBackdropTask = nil; return
      }
      self.rebuildLevelCatalogue(discovery)
      var preferred = recent.flatMap { self.levelPreviewRequests[$0.identity] }
      if preferred == nil, let recent, let pack = self.levelBrowserFanPacks[recent.identity.packID],
         let ports = GameResources.resourceURL?.appendingPathComponent("Ports") {
        let catalogueRevision = Self.levelCatalogueRevision
        preferred = await Task.detached(priority: .utility) {
          guard let revision = FanLevelLibrary.archiveFingerprint(pack),
                let entry = try? FanLevelLibrary.validatedPlayableEntries(in: pack).first(where: {
                  $0.file + "#\($0.section ?? -1)" == recent.identity.levelID
                }) else { return nil as LevelPreviewRequest? }
          return LevelPreviewRequest(identity: recent.identity, catalogueRevision: catalogueRevision,
            source: .fanClassic(pack: pack, entry: entry, archiveFingerprint: revision, portsRoot: ports,
              ownedClassicRoots: AppDistribution.ownedDirectories(for: .classic)))
        }.value
      }
      // Missing or changed imports fall back to scenery that can still be rendered.
      let requests = (preferred.map { [$0] } ?? []) + self.levelPreviewRequests.values.shuffled()
      for request in requests {
        guard !Task.isCancelled, self.homeBackdropKey == key else { return }
        guard let bitmap = try? await LevelPreviewStore.backdrop(for: request) else { continue }
        guard !Task.isCancelled, self.homeBackdropKey == key else { return }
        self.playfield.setHomeBackdrop(bitmap)
        break
      }
      if self.homeBackdropKey == key { self.homeBackdropTask = nil }
    }
  }

  private func stopMenuWorkForGameplay() {
    if homeBackdropTask != nil { homeBackdropTask?.cancel(); homeBackdropTask = nil; homeBackdropKey = nil }
    FanLevelLibrary.Progress.cancelMeasurement()
    levelBrowserWarmGeneration = UUID()
    levelBrowserWarmTask?.cancel(); levelBrowserWarmTask = nil
    difficultyTask?.cancel(); difficultyTask = nil
  }

  private func presentPreparedLevelBrowser(_ discovery: LevelBrowserDiscovery, family: HomeContentFamily?,
    showsPlaylists: Bool = false, showsJourney: Bool = false) {
    rebuildLevelCatalogue(discovery)
    if showsJourney { presentLearningJourney(start: true); return }
    if showsPlaylists {
      presentPlaylistLibrary()
      return
    }
    if family == .fan { presentFanLevelGroups(); return }
    let title = family?.displayName ?? L10n.text("Level Select")
    let packs = levelBrowserPacks(for: family)
    if packs.count == 1, let pack = packs.first { presentLevelBrowser(for: pack) }
    else if !packs.isEmpty { presentLevelPackBrowser(packs: packs, title: title) }
    else { GameScreen.shared.message(title, detail: L10n.text("No level packs are available.")) }
  }

  private func registerNeoPack(_ neoEntry: NeoLemmixLibrary.Pack) -> LevelCataloguePack {
    let neoPack = neoEntry.pack
    let levels = neoPack.levels.enumerated().map { index, level in
      let neoStyles = neoEntry.stylesRoot(for: level)
      let identity = LevelCatalogueIdentity(
        engine: .neolemmix,
        packID: neoPack.id,
        levelID: level.levelID)
      levelBrowserRoutes[identity] = .neolemmix(
        level: level,
        packRoot: neoPack.rootURL,
        packID: neoPack.id,
        packName: neoPack.title,
        packRevision: neoPack.sourceRevision,
        stylesRoot: neoStyles)
      if let neoStyles {
        registerLevelPreview(
          identity: identity,
          source: .neolemmix(
            level: level.url,
            styles: neoStyles,
            expectedSourceRevision: level.sourceRevision))
      }
      return LevelCatalogueEntry(
        identity: identity,
        packName: neoPack.title,
        levelName: level.title.isEmpty ? L10n.text("Level \(index + 1)") : level.title,
        number: index + 1,
        status: LevelVerificationPolicy.campaign(engine: .neolemmix) ?? .unverified,
        availability: neoStyles == nil ? .unavailable : .available)
    }
    let pack = LevelCataloguePack(engine: .neolemmix, id: neoPack.id, name: neoPack.title,
      status: LevelVerificationPolicy.campaign(engine: .neolemmix) ?? .unverified, levels: levels)
    levelBrowserPackFamilies[browserPackKey(pack)] = .neolemmix
    return pack
  }

  private func introductionDestination(_ intro: NeoLemmixLibrary.Pack) -> NeoLemmixStarter.Destination {
    let store = ArcadeStore.shared
    let saved = menuRecoveryHeader.flatMap { checkpoint -> LevelCatalogueIdentity? in
      guard checkpoint.profileID == store.playingProfileID, checkpoint.hotSeatID == store.hotSeatID,
            checkpoint.sequence == nil, checkpoint.neoPackID == intro.pack.id,
            let id = checkpoint.neoLevelID else { return nil }
      return .init(engine: .neolemmix, packID: intro.pack.id, levelID: id)
    }
    return NeoLemmixStarter.destination(in: intro.pack,
      wins: store.records.clearedNeoLemmixLevels(profileID: store.playingProfileID), saved: saved,
      available: { intro.stylesRoot(for: $0) != nil })
  }

  private func openIntroduction(_ intro: NeoLemmixLibrary.Pack, guided: Bool, browse: Bool) {
    let pack = registerNeoPack(intro)
    let others = levelCatalogue.packs.filter { $0.engine != .neolemmix || $0.id != pack.id }
    levelCatalogue = LevelCatalogue(revision: Self.levelCatalogueRevision, packs: others + [pack])
    switch browse ? .browse : introductionDestination(intro) {
    case .resume:
      resumeMenuCheckpoint()
    case .browse:
      presentLevelBrowser(for: pack)
    case .play(let index):
      let lesson = intro.pack.levels[index]
      guard let styles = intro.stylesRoot(for: lesson),
            loadNxlv(lesson.url, stylesDirectory: styles, catalogueIdentity: pack.levels[index].identity,
              packName: pack.name, expectedSourceRevision: lesson.sourceRevision) else {
        presentLevelBrowser(for: pack)
        return
      }
      if guided, !ArcadeStore.shared.hotSeatIsActive { presentLevelHints(guided: true) }
    }
  }

  private func rebuildLevelCatalogue(_ discovery: LevelBrowserDiscovery) {
    preparedLevelBrowserDiscovery = discovery.classic.allSatisfy { $0.isVerified && $0.sourceFingerprint == nil }
      ? discovery : nil
    levelBrowserRoutes = [:]
    levelPreviewRequests = [:]
    levelBrowserPackFamilies = [:]
    levelBrowserFanPacks = [:]
    levelBrowserFanEntries = [:]
    neoInventory = .init(discovery.neoLemmix.map(\.pack))
    var packs: [LevelCataloguePack] = []
    var nativeCompleted = Set<LevelCatalogueIdentity>()

    for source in discovery.classic {
      let dataSet = source.dataSet
      let packName = GameStarterContent.isStarter(directory: source.directory) ? GameStarterContent.displayName : dataSet.name
      let sourceFingerprint = source.sourceFingerprint
      guard let sourceRevision = source.sourceRevision else { continue }
      let sourceID = ArcadeStore.fingerprint(
        Data(source.directory.standardizedFileURL.path.utf8))
      let packID = source.canonicalPackID ?? sourceFingerprint.map { "imported:" + $0 + ":" + sourceID }
        ?? dataSet.identifierKey
      let status = LevelVerificationPolicy.classic(isShipped: source.isVerified, canonicalAlias: nil)
      var browserFlow = ClassicGameFlow(campaign: dataSet.campaign)
      if let data = savedClassicProgressData(for: (set: dataSet, directory: source.directory)),
         let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) {
        browserFlow.restore(dataSet.migrateProgress(saved))
      }
      let levels = dataSet.campaign.levels.enumerated().map { index, level in
        let identity = LevelCatalogueIdentity(
          engine: .classic,
          packID: packID,
          levelID: "\(index):\(level.rank):\(level.number):\(level.archiveFile):\(level.archiveSection)")
        levelBrowserRoutes[identity] = .classic(
          dataSetDirectory: source.directory,
          dataSet: dataSet,
          levelIndex: index,
          sourceFingerprint: sourceFingerprint,
          sourceRevision: sourceRevision)
        registerLevelPreview(
          identity: identity,
          source: .classic(
            dataSet: dataSet,
            root: source.directory,
            levelIndex: index,
            sourceFingerprint: sourceRevision))
        return LevelCatalogueEntry(
          identity: identity,
          packName: packName,
          levelName: level.level.title.isEmpty ? L10n.text("Level \(index + 1)") : level.level.title,
          number: index + 1,
          status: status,
          availability: settings.unlockAllClassicLevels || browserFlow.isLevelUnlocked(index)
            ? .available : .locked)
      }
      let pack = LevelCataloguePack(
        engine: .classic, id: packID, name: packName,
        status: status, levels: levels)
      packs.append(pack)
      levelBrowserPackFamilies[browserPackKey(pack)] = GameStarterContent.isStarter(directory: source.directory)
        ? .classic : HomeContentFamily.family(for: dataSet.title, kind: dataSet.kind)
    }

    neoFanPacks = discovery.neoLemmix.map {
      .init(id: $0.pack.id, title: $0.pack.title, engine: .neolemmix,
            levelCount: $0.pack.levels.count, creator: $0.pack.author)
    }
    for neoEntry in discovery.neoLemmix {
      let pack = registerNeoPack(neoEntry)
      packs.append(pack)
    }

    if let root = discovery.lemmings2Root, !discovery.lemmings2.isEmpty {
      let currentLevels = (try? Lemmings2PlayWindow.browserLevels(root: root)) ?? discovery.lemmings2
      for tribe in Lemmings2Campaign.tribeNames.indices {
        let packID = "tribes-\(tribe)"
        let tribeLevels = currentLevels.filter { $0.selection.tribe == tribe }.map { level in
          let identity = LevelCatalogueIdentity(
            engine: .lemmings2, packID: packID,
            levelID: "\(level.selection.level):\(level.levelID)")
          if level.isCompleted { nativeCompleted.insert(identity) }
          levelBrowserRoutes[identity] = .lemmings2(
            root: root,
            selection: level.selection,
            expectedLevelID: level.levelID,
            sourceRevision: level.sourceRevision)
          registerLevelPreview(
            identity: identity,
            source: .lemmings2(
              root: root,
              selection: level.selection,
              expectedLevelID: level.levelID))
          return LevelCatalogueEntry(
            identity: identity,
            packName: L10n.text("The Tribes - \(Lemmings2Campaign.tribeNames[tribe])"),
            levelName: level.title.isEmpty ? L10n.text("Level \(level.selection.level + 1)") : level.title,
            number: level.selection.level + 1,
            status: LevelVerificationPolicy.campaign(engine: .lemmings2) ?? .unverified,
            availability: level.isAvailable ? .available : .locked)
        }
        let pack = LevelCataloguePack(
          engine: .lemmings2,
          id: packID,
          name: "The Tribes - \(Lemmings2Campaign.tribeNames[tribe])",
          status: LevelVerificationPolicy.campaign(engine: .lemmings2) ?? .unverified,
          levels: tribeLevels)
        packs.append(pack)
        levelBrowserPackFamilies[browserPackKey(pack)] = .lemmings2
      }
    }

    if let root = discovery.lemmings3Root, !discovery.lemmings3.isEmpty {
      for tribe in Lemmings3ClassicCampaign.Tribe.allCases {
        let packID = "chronicles-\(tribe.rawValue)"
        let tribeLevels = discovery.lemmings3.filter { $0.selection.tribe == tribe }.map { level in
          let identity = LevelCatalogueIdentity(
            engine: .lemmings3, packID: packID,
            levelID: "\(level.selection.level):\(level.levelID)")
          if level.isCompleted { nativeCompleted.insert(identity) }
          levelBrowserRoutes[identity] = .lemmings3(
            root: root,
            selection: level.selection,
            expectedLevelID: level.levelID,
            sourceRevision: level.sourceRevision)
          registerLevelPreview(
            identity: identity,
            source: .lemmings3(
              root: root,
              selection: level.selection,
              expectedLevelID: level.levelID))
          return LevelCatalogueEntry(
            identity: identity,
            packName: "\(Lemmings3Brand.current.displayName) - \(tribe.title)",
            levelName: "\(tribe.title) \(level.selection.level + 1)",
            number: level.selection.level + 1,
            status: LevelVerificationPolicy.campaign(engine: .lemmings3) ?? .unverified,
            isAvailable: level.isAvailable)
        }
        let pack = LevelCataloguePack(
          engine: .lemmings3,
          id: packID,
          name: "\(Lemmings3Brand.current.displayName) - \(tribe.title)",
          status: LevelVerificationPolicy.campaign(engine: .lemmings3) ?? .unverified,
          levels: tribeLevels)
        packs.append(pack)
        levelBrowserPackFamilies[browserPackKey(pack)] = .lemmings3
      }
    }

    for url in FanLevelLibrary.packs() {
      let packID = "fan:" + FanLevelLibrary.catalogueID(url)
      if let failedRevision = levelBrowserInvalidFanPackRevisions[packID],
         failedRevision != Self.fanPackFileRevision(url) {
        levelBrowserInvalidFanPacks.remove(packID)
        levelBrowserInvalidFanPackRevisions[packID] = nil
      }
      let status = LevelVerificationPolicy.classicFan(archive: url)
      levelBrowserFanPacks[packID] = url
      let pack = LevelCataloguePack(
        engine: .classic,
        id: packID,
        name: FanLevelLibrary.displayName(of: url),
        status: status,
        levels: [])
      packs.append(pack)
      levelBrowserPackFamilies[browserPackKey(pack)] = .fan
    }
    let installedFanPackIDs = Set(levelBrowserFanPacks.keys)
    levelBrowserInvalidFanPacks.formIntersection(installedFanPackIDs)
    levelBrowserInvalidFanPackRevisions = levelBrowserInvalidFanPackRevisions.filter {
      installedFanPackIDs.contains($0.key)
    }
    levelCatalogue = LevelCatalogue(revision: Self.levelCatalogueRevision, packs: packs)
    levelBrowserNativeProgress = (discovery.nativeProgress, nativeCompleted,
      discovery.tribesCatalogue, discovery.chroniclesCatalogue)
  }

  private static func fanPackFileRevision(_ url: URL) -> String {
    guard let values = try? url.resourceValues(
      forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
      return "missing"
    }
    return "\(values.fileSize ?? -1):\(values.contentModificationDate?.timeIntervalSince1970 ?? -1)"
  }

  private func registerLevelPreview(
    identity: LevelCatalogueIdentity,
    source: LevelPreviewSource
  ) {
    levelPreviewRequests[identity] = LevelPreviewRequest(
      identity: identity,
      catalogueRevision: Self.levelCatalogueRevision,
      source: source)
  }

  private func configureLevelPreviewLoader(_ carousel: LevelCoverFlowView) {
    let requests = Dictionary(
      levelPreviewRequests.values.map { ($0.artworkKey, $0) },
      uniquingKeysWith: { first, _ in first })
    carousel.artworkLoader = { key in
      guard let request = requests[key] else { return nil }
      return try? await LevelPreviewStore.shared.bitmap(for: request)
    }
  }

  private func browserPackKey(_ pack: LevelCataloguePack) -> String {
    pack.engine.rawValue + ":" + pack.id
  }

  private func levelBrowserPacks(
    for family: HomeContentFamily?
  ) -> [LevelCataloguePack] {
    guard let family else { return levelCatalogue.packs }
    return levelCatalogue.packs.filter {
      levelBrowserPackFamilies[browserPackKey($0)] == family
    }
  }

  private func levelPackItems(
    for packs: [LevelCataloguePack]
  ) -> [LevelCoverFlowItem] {
    let classicFans = packs.filter { levelBrowserPackFamilies[browserPackKey($0)] == .fan }.count
    let fanCount = classicFans == 0 ? 0 : classicFans + SequelFanPackStore.standard().listings().count + neoFanPacks.count
    let visible = fanCount > 1 ? packs.filter { levelBrowserPackFamilies[browserPackKey($0)] != .fan } : packs
    let total = visible.count + (fanCount > 1 ? 1 : 0)
    var items = visible.enumerated().map { index, pack in
      let fanURL = levelBrowserFanPacks[pack.id]
      let invalidFanPack = levelBrowserInvalidFanPacks.contains(pack.id)
      let knownFanCount = invalidFanPack
        ? nil : fanURL.flatMap { FanLevelLibrary.knownLevelCount(in: $0) }
      let count = invalidFanPack ? 0 : knownFanCount ?? pack.levels.count
      let levels = invalidFanPack ? L10n.text("Unavailable")
        : knownFanCount == nil && fanURL != nil
          ? L10n.text("Levels") : L10n.plural("count.levels", count: count, one: "%ld level", other: "%ld levels")
      let artworkKey = pack.levels.lazy.compactMap {
        self.levelPreviewRequests[$0.identity]?.artworkKey
      }.first
      return LevelCoverFlowItem(
        id: browserPackKey(pack),
        title: pack.name,
        subtitle: pack.selectionSubtitle,
        detail: "\(levels)  \(index + 1)/\(total)",
        isAvailable: !invalidFanPack && (fanURL != nil || count > 0),
        artworkKey: artworkKey)
    }
    if fanCount > 1 {
      items.append(LevelCoverFlowItem(id: "fan-library", title: L10n.text("Fan Lemmings"),
        subtitle: L10n.text("Collections"),
        detail: L10n.plural("count.packs", count: fanCount, one: "%ld pack", other: "%ld packs"), isAvailable: true))
    }
    return items
  }

  private func refreshFanGroupPacks() {
    var packs = levelCatalogue.packs
    for url in FanLevelLibrary.packs() {
      let id = "fan:" + FanLevelLibrary.catalogueID(url)
      guard !packs.contains(where: { $0.id == id }) else { continue }
      let pack = LevelCataloguePack(engine: .classic, id: id, name: FanLevelLibrary.displayName(of: url),
        status: LevelVerificationPolicy.classicFan(archive: url), levels: [])
      packs.append(pack)
      levelBrowserFanPacks[id] = url
      levelBrowserPackFamilies[browserPackKey(pack)] = .fan
    }
    levelCatalogue = LevelCatalogue(revision: Self.levelCatalogueRevision, packs: packs)
    refreshOpenLevelPackBrowser()
  }

  private func fanLevelGroups(query: String = "") -> FanLevelOrganisation.Group {
    let counts = FanLevelLibrary.Progress.counts
    let classic = levelBrowserPacks(for: .fan).map { pack in
      let count = levelBrowserFanPacks[pack.id].flatMap { counts[FanLevelLibrary.Progress.countKey($0)] }
      return FanLevelOrganisation.Pack(id: pack.id, title: pack.name, levelCount: count)
    }
    let sequels = SequelFanPackStore.standard().listings().map {
      FanLevelOrganisation.Pack(id: $0.id, title: $0.title, engine: $0.engine, levelCount: $0.levelCount, creator: $0.creator)
    }
    return FanLevelOrganisation.guide(classic + sequels + neoFanPacks, query: query, credits: CreatorSpotlight.packCredits)
  }

  private func presentFanLevelGroups(path: [String] = [], query: String = "") {
    let page = FanLevelGroupPage(root: fanLevelGroups(query: query), path: path, query: query)
    page.onSearch = { [weak self, weak page] query in
      guard let self else { return }
      self.cancelPendingLevelPreparation()
      page?.reload(self.fanLevelGroups(query: query))
    }
    page.onSelect = { [weak self, weak page] group in
      guard let self else { return }
      if let command = group.command {
        switch command {
        case .collections: self.presentLevelCollections()
        case .importPack: self.chooseSequelFanPack()
        case .sources: self.presentSequelFanSources()
        case .update: self.startFanUpdates()
        }
      } else if let id = group.packID, id.hasPrefix("fan:sequel-") {
        do { self.presentSequelFanPack(try SequelFanPackStore.standard().pack(id: id)) }
        catch { self.showLaunchError(group.title, error) }
      } else if let id = group.packID, let pack = self.levelCatalogue.packs.first(where: { $0.id == id }) {
        self.presentLevelBrowser(for: pack)
      } else if group.packID == nil {
        self.presentFanLevelGroups(path: path + [group.id], query: page?.query ?? "")
      }
    }
    if path == ["browse"] {
      page.addSecondaryAction(L10n.text("Shuffle all")) { [weak self] in self?.prepareShuffleAllFanLevels() }
    }
    if path == ["manage"] { page.setSubtitle(fanUpdateStatus) }
    fanGroupPages.append(page)
    GameScreen.shared.present(page, owner: window, onDismiss: { [weak self, weak page] in
      self?.fanGroupPages.removeAll { $0 === page }
    })
  }

  private func refreshOpenLevelPackBrowser() {
    if !fanGroupPages.isEmpty {
      fanGroupPages.forEach { $0.reload(fanLevelGroups(query: $0.query)) }
    }
    guard let page = levelBrowserPackPage,
          let carousel = levelBrowserPackCarousel,
          GameScreen.shared.contains(page) else { return }
    if let filter = levelBrowserPackFilter {
      filter.onChange?(filter.search.stringValue, .all)
      return
    }
    let packs = levelCatalogue.packs.filter {
      levelBrowserVisiblePackKeys.contains(browserPackKey($0))
    }
    configureLevelPreviewLoader(carousel)
    carousel.configure(
      items: levelPackItems(for: packs),
      selectedID: levelBrowserPackSelection,
      reduceMotion: settings.reduceMotion
        || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
  }

  private func presentLevelPackBrowser(
    packs: [LevelCataloguePack],
    title: String
  ) {
    let page = GameMenuPage(title: title, subtitle: L10n.text("Packs"))
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)

    let permittedPackKeys = Set(packs.map(browserPackKey))
    let primary = page.addPrimaryAction(L10n.text("Browse levels")) { [weak self, weak carousel] in
      guard let self, let id = carousel?.selectedItem?.id else { return }
      if id == "fan-library" { self.presentFanLevelGroups(); return }
      guard permittedPackKeys.contains(id),
            let pack = self.levelCatalogue.packs.first(where: {
              self.browserPackKey($0) == id
            }) else { return }
      self.presentLevelBrowser(for: pack)
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    if let engine = packs.first?.engine, engine == .lemmings2 || engine == .lemmings3,
       packs.allSatisfy({ $0.engine == engine }) {
      page.addSecondaryAction(L10n.text("Fan Lemmings")) { [weak self] in
        self?.presentFanLevelGroups(path: ["browse", engine.rawValue])
      }
    }
    page.addSecondaryAction(L10n.text("Playlists")) { [weak self] in
      self?.presentPlaylistLibrary()
    }
    page.addSecondaryAction(L10n.text("Collections"), at: 1) { [weak self] in self?.presentLevelCollections() }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak primary] item in
      self?.cancelPendingLevelPreparation()
      self?.levelBrowserPackSelection = item.id
      primary?.isEnabled = item.isAvailable
      self?.refreshBrowserPrimary?()
      primary?.needsDisplay = true
    }
    carousel.onStart = { [weak primary] _ in primary?.performClick(nil) }

    configureLevelPreviewLoader(carousel)
    if packs.allSatisfy({ $0.engine == .neolemmix }) {
      let controls = CatalogueFilterBar(searchTitle: L10n.text("Search"), progressEnabled: false)
      let empty = controls.install(in: page.body, above: carousel, emptyTitle: L10n.text("No matching packs"))
      controls.onChange = { [weak self, weak carousel, weak primary, weak empty] query, _ in
        guard let self, let carousel else { return }
        self.cancelPendingLevelPreparation()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = self.levelCatalogue.packs.filter {
          permittedPackKeys.contains(self.browserPackKey($0)) && (query.isEmpty || $0.name.localizedStandardContains(query))
        }
        let items = self.levelPackItems(for: matching)
        self.configureLevelPreviewLoader(carousel)
        let selected = items.first(where: { $0.id == self.levelBrowserPackSelection }) ?? items.first
        carousel.configure(items: items, selectedID: selected?.id,
          reduceMotion: self.settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        primary?.isEnabled = carousel.selectedItem?.isAvailable == true
        empty?.isHidden = !items.isEmpty
      }
      controls.onChange?("", .all)
      levelBrowserPackFilter = controls
    } else {
      levelBrowserPackFilter = nil
      carousel.configure(items: levelPackItems(for: packs), selectedID: levelBrowserPackSelection,
        reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    levelBrowserPackPage = page
    levelBrowserPackCarousel = carousel
    levelBrowserVisiblePackKeys = permittedPackKeys
    GameScreen.shared.present(
      page,
      owner: window,
      focus: carousel,
      onDismiss: { [weak self, weak page] in
        guard let self, let page, self.levelBrowserPackPage === page else { return }
        self.levelBrowserPackFilter = nil
        self.levelBrowserPackPage = nil
        self.levelBrowserPackCarousel = nil
        self.levelBrowserVisiblePackKeys = []
      })
  }

  private func presentLevelBrowser(for unresolvedPack: LevelCataloguePack) {
    guard unresolvedPack.levels.isEmpty,
          let url = levelBrowserFanPacks[unresolvedPack.id] else {
      presentResolvedLevelBrowserOrRatings(unresolvedPack)
      return
    }
    levelBrowserFanLoadTask?.cancel()
    levelBrowserFanDiscoveryTask?.cancel()
    levelBrowserFanLoadTask = nil
    levelBrowserFanDiscoveryTask = nil
    let discoveryTask = Task.detached(priority: .userInitiated) {
      () -> LevelBrowserFanDiscovery? in
      guard !Task.isCancelled,
            let before = FanLevelLibrary.archiveFingerprint(url) else { return nil }
      guard let entries = try? FanLevelLibrary.validatedPlayableEntries(in: url) else {
        return nil
      }
      guard !Task.isCancelled,
            let after = FanLevelLibrary.archiveFingerprint(url),
            before == after else { return nil }
      return LevelBrowserFanDiscovery(fingerprint: before, entries: entries)
    }
    levelBrowserFanDiscoveryTask = discoveryTask
    levelBrowserFanLoadTask = Task { [weak self] in
      let discovery = await discoveryTask.value
      guard !Task.isCancelled, let self,
            self.window.attachedSheet == nil else { return }
      levelBrowserFanLoadTask = nil
      levelBrowserFanDiscoveryTask = nil
      guard let discovery else {
        self.invalidateResolvedFanPack(id: unresolvedPack.id)
        GameScreen.shared.message(unresolvedPack.name,
          detail: L10n.text("The archive changed or could not be read. Repair or replace it, then open Level Select and try again."))
        return
      }
      FanLevelLibrary.Progress.setCount(discovery.entries.count, for: url)
      presentResolvedLevelBrowserOrRatings(
        resolveBrowserPack(unresolvedPack, discovery: discovery))
    }
  }

  private struct ClassicBrowserRating {
    let name: String
    let levels: [LevelCatalogueEntry]
  }

  private func classicBrowserRatings(
    in pack: LevelCataloguePack
  ) -> [ClassicBrowserRating] {
    Self.classicBrowserRatings(in: pack) { entry in
      guard case let .classic(_, dataSet, levelIndex, _, _)? =
              self.levelBrowserRoutes[entry.identity],
            dataSet.campaign.levels.indices.contains(levelIndex) else {
        return nil
      }
      return dataSet.campaign.levels[levelIndex].rank
    }
  }

  private static func classicBrowserRatings(
    in pack: LevelCataloguePack,
    rankForEntry: (LevelCatalogueEntry) -> String?
  ) -> [ClassicBrowserRating] {
    guard pack.engine == .classic else { return [] }
    var names: [String] = []
    var levelsByName: [String: [LevelCatalogueEntry]] = [:]
    for entry in pack.levels {
      guard let name = rankForEntry(entry) else { return [] }
      if levelsByName[name] == nil { names.append(name) }
      levelsByName[name, default: []].append(entry)
    }
    return names.compactMap { name in
      levelsByName[name].map { ClassicBrowserRating(name: name, levels: $0) }
    }
  }

  private func neoLemmixBrowserRatings(
    in pack: LevelCataloguePack
  ) -> [ClassicBrowserRating] {
    guard pack.engine == .neolemmix else { return [] }
    var names: [String] = []
    var levelsByName: [String: [LevelCatalogueEntry]] = [:]
    for entry in pack.levels {
      guard case let .neolemmix(level, _, _, _, _, _)? = levelBrowserRoutes[entry.identity],
            let name = level.groups.first, !name.isEmpty else { return [] }
      if levelsByName[name] == nil { names.append(name) }
      levelsByName[name, default: []].append(entry)
    }
    return names.compactMap { name in
      levelsByName[name].map { ClassicBrowserRating(name: name, levels: $0) }
    }
  }

  private func presentResolvedLevelBrowserOrRatings(
    _ pack: LevelCataloguePack
  ) {
    let ratings = pack.engine == .neolemmix
      ? neoLemmixBrowserRatings(in: pack)
      : classicBrowserRatings(in: pack)
    guard ratings.count > 1 else {
      presentResolvedLevelBrowser(pack)
      return
    }
    presentClassicRatingBrowser(pack: pack, ratings: ratings)
  }

  private func presentClassicRatingBrowser(
    pack: LevelCataloguePack,
    ratings: [ClassicBrowserRating]
  ) {
    let page = GameMenuPage(title: pack.name, subtitle: L10n.text("Ratings"))
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    var first: NSButton?
    let filterable = pack.engine == .neolemmix || levelBrowserPackFamilies[browserPackKey(pack)] == .fan
    if filterable {
      first = page.addListAction(L10n.text("All levels"), at: 0) { [weak self] in self?.presentResolvedLevelBrowser(pack) }
    }
    for (index, rating) in ratings.enumerated() {
      let button = page.addListAction(
        L10n.text("\(rating.name)  \(L10n.plural("count.levels", count: rating.levels.count, one: "%ld level", other: "%ld levels"))"),
        at: index + (filterable ? 1 : 0)
      ) { [weak self] in
        self?.presentResolvedLevelBrowser(
          pack,
          levels: rating.levels,
          rating: rating.name)
      }
      if first == nil { first = button }
    }
    if let first { page.preferControllerControl(first) }
    GameScreen.shared.present(page, owner: window, focus: first)
  }

  private func presentResolvedLevelBrowser(
    _ pack: LevelCataloguePack,
    levels: [LevelCatalogueEntry]? = nil,
    rating: String? = nil
  ) {
    let displayedLevels = levels ?? pack.levels
    guard !displayedLevels.isEmpty else {
      GameScreen.shared.message(pack.name, detail: L10n.text("This pack has no playable levels."))
      return
    }
    let page = GameMenuPage(
      title: rating.map { "\(pack.name) - \($0)" } ?? pack.name,
      subtitle: pack.selectionSubtitle)
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)

    let identities = Dictionary(displayedLevels.map { ($0.identity.levelID, $0.identity) },
      uniquingKeysWith: { first, _ in first })
    let primary = page.addPrimaryAction(L10n.text("Play")) { [weak self, weak carousel] in
      guard let item = carousel?.selectedItem,
            let identity = identities[item.id] else { return }
      self?.startBrowserLevel(identity)
    }
    refreshBrowserPrimary = { [weak self, weak primary, weak carousel] in
      guard let self else { return }
      let identity = carousel?.selectedItem.flatMap { identities[$0.id] }
      let title = identity.flatMap { self.previewRecovery(for: $0) } == nil ? L10n.text("Play") : L10n.text("Resume")
      primary?.title = title
      carousel?.selectedActionTitle = title
      primary?.needsDisplay = true
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    let add = page.addSecondaryAction(L10n.text("Add")) { [weak self, weak carousel] in
      guard let item = carousel?.selectedItem,
            let identity = identities[item.id] else { return }
      self?.addToSelectedPlaylist(identity)
    }
    let details = page.addSecondaryAction(L10n.text("Details")) { [weak self, weak carousel] in
      guard let self, let id = carousel?.selectedItem?.id, let identity = identities[id] else { return }
      presentPreviewDetails(identity)
    }
    let favourite = page.addFavouriteAction(at: 1)
    let collectionOwner = ArcadeStore.shared.playingProfileID
    favourite.onPress = { [weak self, weak carousel, weak favourite] in
      guard let self, let item = carousel?.selectedItem, let identity = identities[item.id],
            let entry = try? self.collectionEntry(for: identity),
            ArcadeStore.shared.playingProfileID == collectionOwner else { return }
      LevelCollections.toggle(entry, profileID: collectionOwner, owner: self.window)
      favourite?.showSaved(LevelCollections.isFavourite(entry, profileID: collectionOwner))
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak primary, weak add, weak favourite] item in
      self?.cancelPendingLevelPreparation()
      self?.levelBrowserLevelSelections[
        rating.map { pack.id + "#" + $0 } ?? pack.id
      ] = item.id
      self?.refreshBrowserPrimary?()
      primary?.isEnabled = item.isAvailable
      primary?.needsDisplay = true
      add?.isEnabled = item.isAvailable
      add?.needsDisplay = true
      favourite?.isEnabled = item.isAvailable
      if let self, let identity = identities[item.id], let entry = try? self.collectionEntry(for: identity) {
        favourite?.showSaved(LevelCollections.isFavourite(entry, profileID: collectionOwner))
      }
    }
    carousel.onStart = { [weak primary] _ in primary?.performClick(nil) }

    let family = levelBrowserPackFamilies[browserPackKey(pack)]
    let filterable = family == .fan || pack.engine == .neolemmix
    let makeItems: () -> (items: [LevelCoverFlowItem], clearedIDs: Set<String>) = { [weak self] in
      guard let self else { return ([], []) }
      let legacyClears = self.legacyPersonalCatalogueClears(in: pack)
      var clearedIDs = Set<String>()
      let items = displayedLevels.enumerated().map { index, entry in
        let progress = self.personalProgress(for: entry.identity, legacyCleared: legacyClears.contains(entry.identity))
        if progress == .finished { clearedIDs.insert(entry.identity.levelID) }
        let summary = MobileLevelSummary(index: index, rank: rating ?? pack.name,
          number: rating == nil ? entry.number : index + 1, title: entry.levelName, packName: pack.name)
        return LevelCoverFlowItem(
          id: entry.identity.levelID,
          title: entry.levelName,
          subtitle: entry.identity.originLabel + " / " + entry.packName + " / " + entry.identity.engine.displayName,
          detail: summary.selectionDetail(rankCount: displayedLevels.count, personalProgress: progress),
          isAvailable: entry.isAvailable,
          artworkKey: self.levelPreviewRequests[entry.identity]?.artworkKey,
          availability: entry.availability)
      }
      return (items, clearedIDs)
    }
    configureLevelPreviewLoader(carousel)
    let selectionKey = rating.map { pack.id + "#" + $0 } ?? pack.id
    if filterable {
      let controls = CatalogueFilterBar(searchTitle: L10n.text("Search levels"), progressEnabled: true)
      let empty = controls.install(in: page.body, above: carousel, emptyTitle: L10n.text("No matching levels"))
      controls.onChange = { [weak self, weak carousel, weak primary, weak details, weak add, weak favourite, weak empty] query, filter in
        guard let self, let carousel else { return }
        self.cancelPendingLevelPreparation()
        let presentation = makeItems()
        let matches = filter.levelsInPack(presentation.items, query: query, title: { $0.title },
          completed: { presentation.clearedIDs.contains($0.id) })
        let prior = self.levelBrowserLevelSelections[selectionKey]
        let selected = matches.first(where: { $0.id == prior }) ?? matches.first
        carousel.configure(items: matches, selectedID: selected?.id, reduceMotion: self.presentationSettings.reduceMotion)
        let available = carousel.selectedItem?.isAvailable == true
        details?.isEnabled = selected != nil
        primary?.isEnabled = available
        add?.isEnabled = available
        favourite?.isEnabled = available
        empty?.isHidden = !matches.isEmpty
      }
      controls.onChange?("", .all)
      refreshBrowserProgress = { [weak self, weak page, weak controls] in
        guard let self, let page, let controls,
              GameScreen.shared.controllerPage(in: self.window) === page else { return }
        controls.onChange?(controls.search.stringValue, controls.progress)
      }
    } else {
      carousel.configure(items: makeItems().items, selectedID: levelBrowserLevelSelections[selectionKey], reduceMotion: presentationSettings.reduceMotion)
      add.isEnabled = carousel.selectedItem?.isAvailable == true
      refreshBrowserProgress = { [weak self, weak page, weak carousel] in
        guard let self, let page, let carousel,
              GameScreen.shared.controllerPage(in: self.window) === page else { return }
        carousel.configure(items: makeItems().items, selectedID: carousel.selectedItem?.id,
          reduceMotion: self.settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
      }
    }
    levelBrowserCurrentLevelPage = page
    GameScreen.shared.present(
      page,
      owner: window,
      focus: carousel,
      onDismiss: { [weak self, weak page] in
        guard let self, let page, self.levelBrowserCurrentLevelPage === page else { return }
        self.levelBrowserCurrentLevelPage = nil
      })
  }

  private func personalProgress(for identity: LevelCatalogueIdentity,
                                legacyCleared: Bool = false) -> LevelPersonalProgress? {
    if legacyCleared { return .finished }
    guard let address = browserRecordAddress(for: identity) else { return nil }
    let store = ArcadeStore.shared
    let progress = store.records.personalProgress(profileID: store.playingProfileID) {
      if case let .fan(archive, item, revision)? = levelBrowserRoutes[identity] {
        return FanProgressAddress.classic($0, catalogueID: ClassicFanPack.catalogueID(archive),
          archiveName: archive.lastPathComponent, entryKey: item.file + "#" + String(item.section ?? -1),
          archiveRevisionPrefix: String(revision.prefix(12)))
      }
      return $0.gameID == address.gameID && $0.packID == address.packID && $0.levelID == address.levelID
    }
    if progress == .notPlayed, previewRecovery(for: identity) != nil { return .attempted }
    return progress
  }

  private func legacyPersonalCatalogueClears(in pack: LevelCataloguePack) -> Set<LevelCatalogueIdentity> {
    let store = ArcadeStore.shared
    guard !store.hotSeatIsActive, store.hotSeatID == nil,
          store.playingProfileID == store.records.activeProfileID else { return [] }
    var completed = completedCatalogueLevels(in: pack)
    if var native = levelBrowserNativeProgress {
      let current = nativeBrowserProgressSnapshot(lemmings2Root: native.snapshot.lemmings2Root,
        lemmings3Root: native.snapshot.lemmings3Root)
      if native.snapshot.matchesPersonalScope(for: store.playingProfileID, current: current) {
        if native.snapshot != current {
          let tribes = native.tribes.map {
            Lemmings2PlayWindow.applyingBrowserProgress(current.lemmings2Progress, to: $0.levels, campaign: $0.campaign)
          } ?? []
          let chronicles = native.chronicles.map {
            Lemmings3PlayWindow.applyingBrowserProgress(current.lemmings3Progress, to: $0.levels, campaigns: $0.campaigns)
          } ?? []
          native.completed = Set(tribes.filter(\.isCompleted).map {
            LevelCatalogueIdentity(engine: .lemmings2, packID: "tribes-\($0.selection.tribe)",
              levelID: "\($0.selection.level):\($0.levelID)")
          }).union(chronicles.filter(\.isCompleted).map {
            LevelCatalogueIdentity(engine: .lemmings3, packID: "chronicles-\($0.selection.tribe.rawValue)",
              levelID: "\($0.selection.level):\($0.levelID)")
          })
          native.snapshot = current
          levelBrowserNativeProgress = native
        }
        completed.formUnion(native.completed.intersection(Set(pack.levels.map(\.identity))))
      }
    }
    return completed
  }

  private func completedCatalogueLevels(in pack: LevelCataloguePack) -> Set<LevelCatalogueIdentity> {
    let store = ArcadeStore.shared
    if pack.engine == .neolemmix {
      return store.records.clearedNeoLemmixLevels(profileID: store.playingProfileID).filter { $0.packID == pack.id }
    }
    if let archive = levelBrowserFanPacks[pack.id] {
      let passed = FanLevelLibrary.Progress.passed
      let uniqueLabels = Set(Dictionary(grouping: pack.levels, by: \.levelName).filter { $0.value.count == 1 }.keys)
      return Set(pack.levels.compactMap { level in
        let label = level.levelName
        guard uniqueLabels.contains(label) else { return nil }
        let won = passed.contains(FanLevelLibrary.Progress.identifier(pack: archive, label: label))
          || passed.contains(FanLevelLibrary.Progress.legacyIdentifier(pack: archive, label: label))
        return won ? level.identity : nil
      })
    }
    let journeyWins = GameProgressPreferences.learning(profileID: store.records.activeProfileID, sessionID: store.hotSeatID).completed
    var wins = Set(pack.levels.map(\.identity)).intersection(journeyWins)
    guard let first = pack.levels.first,
          case let .classic(directory, set, _, _, _)? = levelBrowserRoutes[first.identity],
          let data = savedClassicProgressData(for: (set: set, directory: directory)),
          let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) else { return wins }
    var flow = ClassicGameFlow(campaign: set.campaign)
    flow.restore(set.migrateProgress(saved))
    for rank in flow.ranks {
      for (position, index) in rank.levelIndices.enumerated()
        where flow.hasPassed(rank: rank.name, position: position) && pack.levels.indices.contains(index) {
        wins.insert(pack.levels[index].identity)
      }
    }
    return wins
  }

  private func resolveBrowserPack(
    _ pack: LevelCataloguePack,
    discovery: LevelBrowserFanDiscovery
  ) -> LevelCataloguePack {
    guard let url = levelBrowserFanPacks[pack.id] else { return pack }
    levelBrowserInvalidFanPacks.remove(pack.id)
    levelBrowserInvalidFanPackRevisions[pack.id] = nil
    for identity in pack.levels.map(\.identity) {
      levelBrowserRoutes[identity] = nil
      levelPreviewRequests[identity] = nil
    }
    levelBrowserFanEntries[pack.id] = discovery.entries
    let portsRoot = GameResources.resourceURL?.appendingPathComponent("Ports")
    let levels = discovery.entries.enumerated().map { index, entry in
      let identity = LevelCatalogueIdentity(
        engine: .classic,
        packID: pack.id,
        levelID: entry.file + "#\(entry.section ?? -1)")
      levelBrowserRoutes[identity] = .fan(
        pack: url, entry: entry, archiveFingerprint: discovery.fingerprint)
      if let portsRoot {
        registerLevelPreview(
          identity: identity,
          source: .fanClassic(
            pack: url,
            entry: entry,
            archiveFingerprint: discovery.fingerprint,
            portsRoot: portsRoot,
            ownedClassicRoots: AppDistribution.ownedDirectories(for: .classic)))
      }
      return LevelCatalogueEntry(
        identity: identity,
        packName: pack.name,
        levelName: entry.label,
        number: index + 1,
        status: pack.status)
    }
    let resolved = LevelCataloguePack(
      engine: pack.engine, id: pack.id, name: pack.name,
      status: pack.status, levels: levels)
    var packs = levelCatalogue.packs
    if let index = packs.firstIndex(where: { $0.engine == pack.engine && $0.id == pack.id }) {
      packs[index] = resolved
      levelCatalogue = LevelCatalogue(revision: levelCatalogue.revision, packs: packs)
      refreshOpenLevelPackBrowser()
    }
    return resolved
  }

  // MARK: - Player playlists and shuffled runs

  private func collectionEntry(for identity: LevelCatalogueIdentity) throws -> LevelPlaylistEntry {
    guard let entry = levelCatalogue.resolve(identity), let revision = playlistSourceRevision(for: identity) else {
      throw LevelPlaylistError.invalidEntry
    }
    return try LevelPlaylistEntry(identity: identity, catalogueRevision: Self.levelCatalogueRevision,
      sourceRevision: revision, packNameSnapshot: entry.packName, levelNameSnapshot: entry.levelName,
      levelNumberSnapshot: entry.number)
  }

  private func presentLevelCollections() {
    let page = GameMenuPage(title: L10n.text("Collections"), subtitle: ArcadeStore.shared.playingProfile?.initials ?? "")
    let playlists = page.addListAction(L10n.text("Playlists"), at: 0) { [weak self] in
      guard let self else { return }
      if fanGroupPages.isEmpty { openLevelBrowser(family: nil, showsPlaylists: true) }
      else { presentPlaylistLibrary() }
    }
    page.addListAction(L10n.text("Favourites"), at: 1) { [weak self] in self?.openLevelCollection(recent: false) }
    page.addListAction(L10n.text("Recently Played"), at: 2) { [weak self] in self?.openLevelCollection(recent: true) }
    if !CreatorSpotlight.published().isEmpty {
      page.addListAction(L10n.text("Creator Spotlight"), at: 3) { [weak self] in self?.presentCreatorSpotlights() }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: playlists)
  }

  private func presentCreatorSpotlights() {
    let page = GameMenuPage(title: L10n.text("Creator Spotlight"), subtitle: "")
    var first: NSButton?
    for (index, issue) in CreatorSpotlight.published().enumerated() {
      let button = page.addListAction(issue.title, at: index) { [weak self, weak page] in
        guard let page else { return }
        self?.openCreatorSpotlight(issue, from: page)
      }
      if first == nil { first = button }
    }
    page.onBack = { [weak self, weak page] in
      self?.cancelPendingLevelPreparation()
      if let page { GameScreen.shared.dismiss(page) }
    }
    GameScreen.shared.present(page, owner: window, focus: first)
  }

  private func openCreatorSpotlight(_ issue: CreatorSpotlight, from page: GameMenuPage) {
    cancelPendingLevelPreparation()
    let profile = ArcadeStore.shared.playingProfileID
    guard issue.levels.contains(where: { $0.identity.engine == .neolemmix }) else {
      resolveCreatorSpotlight(issue, from: page, profile: profile)
      return
    }

    let discoveryTask = makeLevelBrowserDiscoveryTask()
    levelBrowserDiscoveryTask = discoveryTask
    let loading = GameScreen.shared.beginLoading(owner: window)
    levelBrowserLoadTask = Task { [weak self, weak page] in
      let discovery = await discoveryTask.value
      GameScreen.shared.endLoading(loading)
      guard !Task.isCancelled, let self else { return }
      self.levelBrowserLoadTask = nil
      self.levelBrowserDiscoveryTask = nil
      guard let discovery, let page, GameScreen.shared.contains(page),
            ArcadeStore.shared.playingProfileID == profile else { return }
      self.rebuildLevelCatalogue(discovery)
      self.resolveCreatorSpotlight(issue, from: page, profile: profile)
    }
  }

  private func resolveCreatorSpotlight(_ issue: CreatorSpotlight, from page: GameMenuPage, profile: String) {
    refreshFanGroupPacks()
    ensureFanPacksResolved(forPackIDs: Set(issue.levels.map(\.identity.packID)),
                           title: issue.title, reloadResolved: true) { [weak self, weak page] _ in
      guard let self, let page, GameScreen.shared.contains(page),
            ArcadeStore.shared.playingProfileID == profile else { return }
      let entries = issue.levels.compactMap { level -> LevelPlaylistEntry? in
        guard self.playlistSourceRevision(for: level.identity) == level.sourceRevision else { return nil }
        return try? self.playlistEntry(for: level.identity)
      }
      guard !entries.isEmpty else {
        GameScreen.shared.message(issue.title, detail: L10n.text("Matching game data unavailable"))
        return
      }
      self.presentLevelCollection(entries, recent: false, profile: profile, spotlight: issue)
    }
  }

  private func openLevelCollection(recent: Bool) {
    let profile = ArcadeStore.shared.playingProfileID
    guard let store = try? LevelCollections.store(profileID: profile) else {
      GameScreen.shared.message(L10n.text("Collections unavailable"), detail: L10n.text("The saved collections could not be read.")); return
    }
    let entries = recent ? store.recentlyPlayed : store.favourites
    let task = makeLevelBrowserDiscoveryTask()
    levelBrowserDiscoveryTask = task
    let loading = GameScreen.shared.beginLoading(owner: window)
    levelBrowserLoadTask = Task { [weak self] in
      defer { GameScreen.shared.endLoading(loading) }
      guard let discovery = await task.value, !Task.isCancelled, let self,
            ArcadeStore.shared.playingProfileID == profile else { return }
      self.levelBrowserLoadTask = nil; self.levelBrowserDiscoveryTask = nil
      self.rebuildLevelCatalogue(discovery)
      self.ensureFanPacksResolved(for: entries, title: recent ? L10n.text("Recently Played") : L10n.text("Favourites")) { [weak self] _ in
        guard let self, ArcadeStore.shared.playingProfileID == profile else { return }
        self.presentLevelCollection(entries, recent: recent, profile: profile)
      }
    }
  }

  private func presentLevelCollection(_ entries: [LevelPlaylistEntry], recent: Bool, profile: String,
                                      spotlight: CreatorSpotlight? = nil) {
    let page = GameMenuPage(title: spotlight?.creator ?? (recent ? L10n.text("Recently Played") : L10n.text("Favourites")),
      subtitle: spotlight?.monthLabel ?? ArcadeStore.shared.records.profile(profile)?.initials ?? "")
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]; page.body.addSubview(carousel)
    let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id.uuidString, $0) })
    let start = page.addPrimaryAction(L10n.text("Play")) { [weak self, weak carousel] in
      guard let self, let id = carousel?.selectedItem?.id, let entry = byID[id],
            ArcadeStore.shared.playingProfileID == profile,
            self.playlistResolution(for: entry).canStart else { return }
      self.startBrowserLevel(entry.identity)
    }
    refreshBrowserPrimary = { [weak self, weak start, weak carousel] in
      guard let self else { return }
      let identity = carousel?.selectedItem.flatMap { byID[$0.id]?.identity }
      let title = identity.flatMap { self.previewRecovery(for: $0) } == nil ? L10n.text("Play") : L10n.text("Resume")
      start?.title = title
      carousel?.selectedActionTitle = title
      start?.needsDisplay = true
    }
    start.keyEquivalent = "\r"; start.keyEquivalentModifierMask = []
    let details = page.addSecondaryAction(L10n.text("Details")) { [weak self, weak carousel] in
      guard let self, let id = carousel?.selectedItem?.id, let entry = byID[id] else { return }
      presentPreviewDetails(entry.identity)
    }
    let favourite = page.addFavouriteAction()
    favourite.onPress = { [weak self, weak carousel, weak favourite, weak page] in
      guard let self, let page, let id = carousel?.selectedItem?.id, let entry = byID[id],
            ArcadeStore.shared.playingProfileID == profile else { return }
      LevelCollections.toggle(entry, profileID: profile, owner: self.window)
      favourite?.showSaved(LevelCollections.isFavourite(entry, profileID: profile))
      if !recent && spotlight == nil { GameScreen.shared.dismiss(page); self.presentLevelCollection((try? LevelCollections.store(profileID: profile).favourites) ?? [], recent: false, profile: profile) }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak start, weak details, weak favourite] item in
      self?.cancelPendingLevelPreparation(); start?.isEnabled = item.isAvailable
      details?.isEnabled = byID[item.id].flatMap { self?.levelCatalogue.resolve($0.identity) } != nil
      self?.refreshBrowserPrimary?()
      if let entry = byID[item.id] { favourite?.showSaved(LevelCollections.isFavourite(entry, profileID: profile)) }
    }
    carousel.onStart = { [weak start] _ in start?.performClick(nil) }
    configureLevelPreviewLoader(carousel)
    carousel.configure(items: entries.map { entry in
      let resolution = playlistResolution(for: entry)
      return LevelCoverFlowItem(id: entry.id.uuidString, title: entry.levelNameSnapshot,
        subtitle: entry.identity.originLabel + " / " + entry.packNameSnapshot + " / " + entry.identity.engine.displayName,
        detail: L10n.text("Level \(entry.levelNumberSnapshot)"),
        isAvailable: resolution.canStart, artworkKey: levelPreviewRequests[entry.identity]?.artworkKey,
        availability: resolution.canStart ? .available : resolution.stateLabel == L10n.text("Locked") ? .locked : .unavailable,
        availabilityLabel: resolution.stateLabel)
    }, selectedID: nil, reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    start.isEnabled = carousel.selectedItem?.isAvailable == true
    details.isEnabled = carousel.selectedItem.flatMap { byID[$0.id] }.flatMap { levelCatalogue.resolve($0.identity) } != nil
    favourite.isEnabled = carousel.selectedItem != nil
    if let id = carousel.selectedItem?.id, let entry = byID[id] { favourite.showSaved(LevelCollections.isFavourite(entry, profileID: profile)) }
    if entries.isEmpty {
      let label = GameLabel(labelWithString: recent ? L10n.text("No levels played yet") : L10n.text("No favourites yet"))
      label.alignment = .center; label.frame = page.body.bounds; label.autoresizingMask = [.width, .height]
      page.body.addSubview(label)
    }
    GameScreen.shared.present(page, owner: window, focus: entries.isEmpty ? page.controllerBackButton : carousel)
  }

  private func currentCollectionEntry() -> LevelPlaylistEntry? {
    if let identity = currentNeoCatalogueIdentity {
      if let entry = try? collectionEntry(for: identity) { return entry }
      if let store = try? LevelCollections.store(profileID: arcadeProfileID),
         let entry = (store.recentlyPlayed + store.favourites).first(where: { $0.identity == identity }) { return entry }
    }
    if fanPlaying, let pack = fanPack, fanQueue.indices.contains(fanQueueIndex),
       let revision = FanLevelLibrary.archiveFingerprint(pack) {
      let entry = fanQueue[fanQueueIndex]
      return try? LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fan:" + FanLevelLibrary.catalogueID(pack), levelID: entry.file + "#\(entry.section ?? -1)"),
        catalogueRevision: Self.levelCatalogueRevision, sourceRevision: revision, packNameSnapshot: FanLevelLibrary.displayName(of: pack),
        levelNameSnapshot: artworkLevel?.title ?? entry.label,
        levelNumberSnapshot: (fanEntries.firstIndex(where: { $0.file == entry.file && $0.section == entry.section }) ?? fanQueueIndex) + 1)
    }
    let index = gamePicker.indexOfSelectedItem, levelIndex = picker.indexOfSelectedItem
    guard currentNxlvURL == nil, dataSets.indices.contains(index), dataSets[index].set.campaign.levels.indices.contains(levelIndex) else { return nil }
    let source = dataSets[index], level = source.set.campaign.levels[levelIndex]
    guard let revision = FanLevelLibrary.classicSourceRevision(for: source.set.title, root: source.directory) else { return nil }
    let bundled = !dataSetID(source).contains(":source-")
    let packID = bundled ? source.set.identifierKey : "imported:" + revision + ":" + ArcadeStore.fingerprint(Data(source.directory.standardizedFileURL.path.utf8))
    return try? LevelPlaylistEntry(identity: .init(engine: .classic, packID: packID,
      levelID: "\(levelIndex):\(level.rank):\(level.number):\(level.archiveFile):\(level.archiveSection)"),
      catalogueRevision: Self.levelCatalogueRevision, sourceRevision: revision, packNameSnapshot: source.set.name,
      levelNameSnapshot: level.level.title.isEmpty ? L10n.text("Level \(levelIndex + 1)") : level.level.title, levelNumberSnapshot: levelIndex + 1)
  }

  /// Journey and Classic campaign wins. A revised journey does not queue these lessons again.
  private func learningWins(profileID: String) -> (LevelCatalogueIdentity) -> Bool {
    let journey = GameProgressPreferences.learning(profileID: profileID).completed
    var cleared: [String: Set<Int>] = [:]
    for entry in dataSets {
      guard let title = entry.set.title, !dataSetID(entry).contains(":source-"),
        let data = savedClassicProgressData(for: entry),
        let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) else { continue }
      let passed = Set(saved.passed)
      cleared[title.rawValue, default: []].formUnion(entry.set.campaign.levels.enumerated().compactMap { index, level in
        passed.contains("\(level.rank)#\(level.number - 1)") ? index : nil
      })
    }
    let campaign = LevelPlaylistStore.classicCampaignWins { cleared[$0] ?? [] }
    return { journey.contains($0) || campaign($0) }
  }

  private func playlistStore() throws -> LevelPlaylistStore {
    let profileID = ArcadeStore.shared.records.activeProfileID
    let store: LevelPlaylistStore
    if let cached = playlistStoreCache, cached.profileID == profileID { store = cached.store }
    else {
      let recoverySeats = ArcadeStore.shared.libraryHotSeats.filter { seat in
        seat.host == profileID && seat.players.count >= 2
          && Set(seat.players).count == seat.players.count
          && seat.players.contains(seat.host)
          && seat.players.allSatisfy { ArcadeStore.shared.records.profile($0) != nil }
          && (seat.turn.map { seat.players.contains($0) } ?? true)
      }
      store = try LevelPlaylistStore(profileID: profileID, recoveryHotSeatIDs: recoverySeats.map(\.id),
        won: learningWins(profileID: profileID))
      playlistStoreCache = (profileID, store)
    }
    store.onChange = nil
    if store.file == LevelPlaylistStore.fileURL(profileID: profileID) {
      var importedJourney = false
      let sessions: [String?] = [nil] + ArcadeStore.shared.libraryHotSeats.map { Optional($0.id) }
      for sessionID in sessions {
        try store.mergeLearningProgress(GameProgressPreferences.learning(profileID: profileID, sessionID: sessionID), hotSeatID: sessionID)
        if let snapshot = GameProgressPreferences.journeySession(profileID: profileID, sessionID: sessionID) {
          let imported = try store.importJourneySession(snapshot, hotSeatID: sessionID)
          importedJourney = importedJourney || imported
        }
      }
      if importedJourney, let journey = LearningJourneyLibrary.journey {
        try store.migrateLearningJourney(journey, won: learningWins(profileID: profileID))
      }
    }
    try store.ensureJourneySnapshots()
    store.onChange = { [weak self, weak store] in
      guard let self, let store else { return }
      do { try self.saveCloudLearning(store) } catch { self.setStatus(error.localizedDescription) }
    }
    try saveCloudLearning(store)
    return store
  }

  private func saveCloudLearning(_ store: LevelPlaylistStore) throws {
    guard let profileID = ArcadeStore.shared.records.profiles.first(where: {
      LevelPlaylistStore.fileURL(profileID: $0.id) == store.file
    })?.id else { return }
    var changed = false
    for sessionID in [nil] + store.learningHotSeatIDs.map(Optional.some) {
      let before = GameProgressPreferences.learning(profileID: profileID, sessionID: sessionID)
      let progress = store.learningProgress(hotSeatID: sessionID)
      try GameProgressPreferences.saveLearning(progress, profileID: profileID, sessionID: sessionID,
        entries: store.completedLearningEntries(hotSeatID: sessionID))
      changed = changed || GameProgressValue.mergeLearning(before, progress) != before
    }
    for (scope, snapshot) in store.journeySessions {
      let sessionID = scope == "solo" ? nil : scope
      let before = GameProgressPreferences.journeySession(profileID: profileID, sessionID: sessionID)
      try GameProgressPreferences.saveJourneySession(snapshot, profileID: profileID, sessionID: sessionID)
      changed = changed || before != GameProgressPreferences.journeySession(profileID: profileID, sessionID: sessionID)
    }
    if changed { ArcadeStore.shared.notifyProgressChanged() }
  }

  private func playlistSourceRevision(
    for identity: LevelCatalogueIdentity
  ) -> String? {
    guard let route = levelBrowserRoutes[identity] else { return nil }
    switch route {
    case let .classic(_, _, _, _, sourceRevision):
      return sourceRevision
    case let .fan(_, _, archiveFingerprint):
      return archiveFingerprint
    case let .neolemmix(level, _, _, _, _, _):
      return level.sourceRevision
    case let .lemmings2(_, _, _, sourceRevision):
      return sourceRevision
    case let .lemmings3(_, _, _, sourceRevision):
      return sourceRevision
    }
  }

  private func playlistEntry(
    for identity: LevelCatalogueIdentity
  ) throws -> LevelPlaylistEntry {
    guard let entry = levelCatalogue.resolve(identity),
          liveLevelAvailability(entry) == .available,
          let sourceRevision = playlistSourceRevision(for: identity) else {
      throw LevelPlaylistError.invalidEntry
    }
    return try LevelPlaylistEntry(
      identity: identity,
      catalogueRevision: levelCatalogue.revision,
      sourceRevision: sourceRevision,
      packNameSnapshot: entry.packName,
      levelNameSnapshot: entry.levelName,
      levelNumberSnapshot: entry.number)
  }

  private func playlistResolution(
    for saved: LevelPlaylistEntry
  ) -> PlaylistEntryResolution {
    guard let current = levelCatalogue.resolve(saved.identity),
          levelBrowserRoutes[saved.identity] != nil else { return .missing }
    let exactRevision = saved.sourceRevision == playlistSourceRevision(for: saved.identity)
    if CommunityPlaylist.Level(savedEntry: saved) != nil {
      guard exactRevision else { return .changed }
    } else {
      guard saved.catalogueRevision == levelCatalogue.revision,
            exactRevision || isBundledClassic(current) else { return .changed }
    }
    switch liveLevelAvailability(current) {
    case .available: return .available(current)
    case .locked: return .locked(current)
    case .unavailable: return .unavailable(current)
    }
  }

  /// Bundled campaigns ship with the app, so their bytes may change between builds
  /// (and differ from the dev tree the golden path is generated from) without the
  /// level changing. Saved runs and playlists must survive that.
  private func isBundledClassic(_ entry: LevelCatalogueEntry) -> Bool {
    guard case .classic? = levelBrowserRoutes[entry.identity] else { return false }
    return entry.status == .complete
  }

  private func liveLevelAvailability(_ entry: LevelCatalogueEntry) -> LevelAvailability {
    guard case let .classic(dataSetDirectory, dataSet, levelIndex, _, _)? =
            levelBrowserRoutes[entry.identity] else {
      return entry.availability
    }
    return settings.unlockAllClassicLevels
      || classicBrowserLevelIsUnlocked(
        dataSet: dataSet,
        directory: dataSetDirectory,
        levelIndex: levelIndex)
      ? .available : .locked
  }

  private func refreshClassicCatalogueAvailability() {
    guard !levelCatalogue.packs.isEmpty else { return }
    let packs = levelCatalogue.packs.map { pack in
      let levels = pack.levels.map { entry in
        guard case .classic? = levelBrowserRoutes[entry.identity] else { return entry }
        return LevelCatalogueEntry(
          identity: entry.identity,
          packName: entry.packName,
          levelName: entry.levelName,
          number: entry.number,
          status: entry.status,
          availability: liveLevelAvailability(entry))
      }
      return LevelCataloguePack(
        engine: pack.engine,
        id: pack.id,
        name: pack.name,
        status: pack.status,
        levels: levels)
    }
    levelCatalogue = LevelCatalogue(revision: levelCatalogue.revision, packs: packs)
  }

  private var presentationSettings: ClassicSettings {
    settings.presentation(systemReduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
  }

  @objc private func motionPreferenceChanged() {
    let reduced = presentationSettings.reduceMotion
    if playfield.reduceMotion != reduced {
      playfield.reduceMotion = reduced
      if reduced { screenFlash.clear() }
    }
    nativeL2Window?.refreshMotion()
    nativeL3Window?.refreshMotion()
    updateLevelSelectionReducedMotion()
  }

  private func updateLevelSelectionReducedMotion() {
    let enabled = presentationSettings.reduceMotion
    func update(_ view: NSView) {
      (view as? LevelCoverFlowView)?.setReducedMotion(enabled)
      view.subviews.forEach(update)
    }
    if let contentView = window?.contentView { update(contentView) }
  }

  private func playlistMutationDate(_ playlist: LevelPlaylist) -> Date {
    Date(timeIntervalSinceReferenceDate: max(
      Date().timeIntervalSinceReferenceDate,
      playlist.updatedAt.timeIntervalSinceReferenceDate + 0.001))
  }

  private func nextPlaylistName(prefix: String, store: LevelPlaylistStore) -> String {
    let existing = Set(store.playlists.map { $0.name.lowercased() })
    var index = 1
    while existing.contains("\(prefix) \(index)".lowercased()) { index += 1 }
    return "\(prefix) \(index)"
  }

  private func addToSelectedPlaylist(
    _ identity: LevelCatalogueIdentity,
    validatesFanSource: Bool = true
  ) {
    if validatesFanSource, levelBrowserFanPacks[identity.packID] != nil {
      ensureFanPacksResolved(
        forPackIDs: [identity.packID],
        title: L10n.text("Add to playlist"),
        reloadResolved: true
      ) { [weak self] failures in
        guard let self else { return }
        guard !failures.contains(identity.packID) else {
          GameScreen.shared.message(
            L10n.text("Level not added"),
            detail: L10n.text("The fan level pack changed or could not be read."))
          return
        }
        self.addToSelectedPlaylist(identity, validatesFanSource: false)
      }
      return
    }
    do {
      let store = try playlistStore()
      var playlist: LevelPlaylist
      let starterIDs = Set(StarterPlaylistCatalogue.routes.map(\.id))
      let selected = store.selectedPlaylist().flatMap { current in
        starterIDs.contains(current.id) ? store.playlists.last { !starterIDs.contains($0.id) } : current
      }
      if let selected {
        playlist = selected
      } else {
        playlist = try LevelPlaylist(name: nextPlaylistName(prefix: L10n.text("Playlist"), store: store))
        try store.add(playlist)
      }
      let entry = try playlistEntry(for: identity)
      try playlist.add(entry, updatedAt: playlistMutationDate(playlist))
      try store.update(playlist)
      GameScreen.shared.message(L10n.text("Added to \(playlist.name)"), detail: entry.levelNameSnapshot)
    } catch LevelPlaylistError.duplicateEntry {
      GameScreen.shared.message(L10n.text("Already in playlist"), detail: L10n.text("Choose another level or open Playlists to change the order."))
    } catch {
      GameScreen.shared.message(L10n.text("Playlist not saved"), detail: error.localizedDescription)
    }
  }

  private func starterPlaylist(_ route: StarterPlaylistRoute) -> LevelPlaylist? {
    starterResolution(route).playlist
  }

  private func starterResolution(_ route: StarterPlaylistRoute) -> StarterPlaylistResolution {
    route.resolution { identity in
      // Bundled fan packs are playable rather than complete; the route pins their archives.
      guard let level = levelCatalogue.resolve(identity),
            level.status == .complete || (identity.packID.hasPrefix("fan:") && level.status == .playable),
            liveLevelAvailability(level) != .unavailable else { return nil }
      return try? collectionEntry(for: identity)
    }
  }

  private func presentPlaylistLibrary(resolvingStarterFanPacks: Bool = true) {
    if resolvingStarterFanPacks {
      refreshFanGroupPacks()
      let fanPacks = Set(StarterPlaylistCatalogue.routes.flatMap(\.identities).map(\.packID)
        .filter { levelBrowserFanPacks[$0] != nil })
      ensureFanPacksResolved(forPackIDs: fanPacks, title: L10n.text("Playlists")) { [weak self] _ in
        self?.presentPlaylistLibrary(resolvingStarterFanPacks: false)
      }
      return
    }
    if !difficultyCacheLoaded {
      difficultyCacheLoaded = true
      Task { [weak self] in
        let profiles = await Task.detached(priority: .utility) { DifficultyLibrary.cachedProfiles() }.value
        guard let self else { return }
        for profile in profiles where self.playlistSourceRevision(for: profile.key.identity) == profile.key.levelRevision {
          self.difficultyProfiles[profile.key.identity] = profile
        }
      }
    }
    if let previous = playlistLibraryPage, GameScreen.shared.contains(previous) {
      GameScreen.shared.dismiss(previous)
    }
    let store: LevelPlaylistStore
    do {
      store = try playlistStore()
    } catch {
      GameScreen.shared.message(L10n.text("Playlists unavailable"), detail: error.localizedDescription)
      return
    }
    let page = GameMenuPage(title: L10n.text("Playlists"))
    page.addSecondaryAction(L10n.text("Collections")) { [weak self] in self?.presentLevelCollections() }
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)

    let primary = page.addPrimaryAction(L10n.text("Open")) { [weak self, weak carousel] in
      guard let id = carousel?.selectedItem?.id else { return }
      self?.activatePlaylistLibraryItem(id)
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak primary] item in
      self?.cancelPendingLevelPreparation()
      self?.playlistLibrarySelection = item.id
      primary?.title = item.id == "playlist:new" ? L10n.text("Create")
        : item.id == "playlist:random" ? L10n.text("Choose pool")
        : item.id == "playlist:shuffle-all" ? L10n.text("Shuffle")
        : item.id.hasPrefix("playlist:resume") ? L10n.text("Resume") : L10n.text("Open")
      primary?.isEnabled = item.isAvailable
      primary?.needsDisplay = true
    }
    carousel.onStart = { [weak primary] _ in primary?.performClick(nil) }

    var items: [LevelCoverFlowItem] = []
    if let run = store.activeRun {
      items.append(LevelCoverFlowItem(
        id: "playlist:resume",
        title: store.activeRunHotSeatID == nil ? "Resume solo" : "Resume Hot Seat",
        subtitle: run.pool.summary,
        detail: L10n.text("Level \(run.currentIndex + 1) of \(run.entries.count)"),
        artworkKey: levelPreviewRequests[run.currentEntry.identity]?.artworkKey))
    }
    items += store.savedRuns.map { saved in
      LevelCoverFlowItem(id: "playlist:resume:" + saved.run.id.uuidString,
        title: saved.hotSeatID == nil ? "Resume solo" : "Resume Hot Seat",
        subtitle: saved.run.pool.summary,
        detail: L10n.text("Level \(saved.run.currentIndex + 1) of \(saved.run.entries.count)"),
        artworkKey: levelPreviewRequests[saved.run.currentEntry.identity]?.artworkKey)
    }
    let starters = StarterPlaylistCatalogue.routes
    for route in starters {
      let resolution = starterResolution(route)
      items.append(LevelCoverFlowItem(
        id: "playlist:starter:" + route.id.uuidString,
        title: route.title,
        subtitle: route.kind == .collection ? L10n.text("Starter collection") : L10n.text("Tiny journey"),
        detail: resolution.isComplete
          ? L10n.plural("count.levels", count: resolution.slots.count, one: "%ld level", other: "%ld levels")
          : resolution.countLabel,
        artworkKey: resolution.slots.lazy.compactMap(\.entry).first.flatMap { levelPreviewRequests[$0.identity]?.artworkKey }))
    }
    items.append(LevelCoverFlowItem(
      id: "playlist:short-games",
      title: L10n.text("Short games"),
      subtitle: "",
      detail: ""))
    items.append(LevelCoverFlowItem(
      id: "playlist:progression",
      title: L10n.text("Progression"),
      subtitle: L10n.text("Generate a learning sequence"),
      detail: L10n.text("Estimated difficulty")))
    items.append(LevelCoverFlowItem(
      id: "playlist:new",
      title: L10n.text("New playlist"),
      subtitle: L10n.text("Choose and order levels"),
      detail: L10n.text("Manual")))
    items.append(LevelCoverFlowItem(
      id: "playlist:random",
      title: L10n.text("Random 10"),
      subtitle: L10n.text("Choose one level pack"),
      detail: L10n.text("Saved and editable"),
      isAvailable: !levelCatalogue.packs.isEmpty))
    items.append(LevelCoverFlowItem(
      id: "playlist:shuffle-all",
      title: L10n.text("Shuffle all"),
      subtitle: L10n.text("Eligible fan levels"),
      detail: L10n.text("No repeats"),
      isAvailable: !levelBrowserFanPacks.isEmpty))
    let starterIDs = Set(starters.map(\.id))
    items += store.playlists.filter { !starterIDs.contains($0.id) }.map { playlist in
      LevelCoverFlowItem(
        id: "playlist:saved:\(playlist.id.uuidString)",
        title: playlist.name,
        subtitle: L10n.plural("count.levels", count: playlist.entries.count, one: "%ld level", other: "%ld levels"),
        detail: L10n.text("Manual order"),
        artworkKey: playlist.entries.first.flatMap {
          levelPreviewRequests[$0.identity]?.artworkKey
        })
    }
    configureLevelPreviewLoader(carousel)
    carousel.configure(
      items: items,
      selectedID: playlistLibrarySelection,
      reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    primary.isEnabled = carousel.selectedItem?.isAvailable == true
    playlistLibraryPage = page
    GameScreen.shared.present(
      page,
      owner: window,
      focus: carousel,
      onDismiss: { [weak self, weak page] in
        guard let self, let page, self.playlistLibraryPage === page else { return }
        self.playlistLibraryPage = nil
      })
  }

  private func activatePlaylistLibraryItem(_ id: String) {
    switch id {
    case "playlist:short-games":
      presentShortGames()
    case "playlist:progression":
      presentProgressionPolicies()
    case "playlist:new":
      do {
        let store = try playlistStore()
        let playlist = try LevelPlaylist(
          name: nextPlaylistName(prefix: L10n.text("Playlist"), store: store))
        try store.add(playlist)
        playlistLibrarySelection = "playlist:saved:\(playlist.id.uuidString)"
        presentPlaylistEditor(id: playlist.id)
      } catch {
        GameScreen.shared.message(L10n.text("Playlist not created"), detail: error.localizedDescription)
      }
    case "playlist:random":
      presentRandomPlaylistPool()
    case "playlist:shuffle-all":
      prepareShuffleAllFanLevels()
    case "playlist:resume":
      guard let run = try? playlistStore().activeRun else { return }
      ensureFanPacksResolved(for: run.entries, title: L10n.text("Resume run"), gameLaunch: true) { [weak self] _ in
        self?.startActiveSequence()
      }
    default:
      let starterPrefix = "playlist:starter:"
      if id.hasPrefix(starterPrefix), let playlistID = UUID(uuidString: String(id.dropFirst(starterPrefix.count))),
         let route = StarterPlaylistCatalogue.routes.first(where: { $0.id == playlistID }) {
        presentStarterPlaylist(starterResolution(route))
        return
      }
      let resumePrefix = "playlist:resume:"
      if id.hasPrefix(resumePrefix), let runID = UUID(uuidString: String(id.dropFirst(resumePrefix.count))),
         let store = try? playlistStore(), let saved = store.savedRuns.first(where: { $0.run.id == runID }) {
        resumeSequenceSession(runID: runID, hotSeatID: saved.hotSeatID, store: store)
        return
      }
      let prefix = "playlist:saved:"
      guard id.hasPrefix(prefix),
            let playlistID = UUID(uuidString: String(id.dropFirst(prefix.count))) else { return }
      do {
        let store = try playlistStore()
        guard let playlist = store.playlist(id: playlistID) else { return }
        try store.selectPlaylist(id: playlistID)
        ensureFanPacksResolved(for: playlist.entries, title: playlist.name) { [weak self] _ in
          self?.presentPlaylistEditor(id: playlistID)
        }
      } catch {
        GameScreen.shared.message(L10n.text("Playlist not opened"), detail: error.localizedDescription)
      }
    }
  }

  private func presentStarterPlaylist(_ resolution: StarterPlaylistResolution) {
    let route = resolution.route
    let total = resolution.slots.count
    let page = GameMenuPage(title: route.title,
      subtitle: resolution.isComplete
        ? L10n.plural("count.levels", count: total, one: "%ld level", other: "%ld levels")
        : resolution.countLabel)
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)
    // One primary action: play a complete route, or download the official data that completes it.
    let offersDownload = !resolution.isComplete && resolution.needsOfficialData && AppDistribution.isStore
    let primary: NSButton
    if offersDownload {
      primary = page.addPrimaryAction(GameAssetPack.actionTitle) { [weak self] in
        self?.showOwnedGameImport(promptForDownload: true)
      }
      primary.setAccessibilityIdentifier("starter.download.gameAssets")
    } else {
      primary = page.addPrimaryAction(L10n.text("Play")) { [weak self] in
        self?.startStarterPlaylist(route)
      }
      primary.isEnabled = resolution.isComplete
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onStart = { [weak primary] _ in if primary?.isEnabled == true { primary?.performClick(nil) } }
    configureLevelPreviewLoader(carousel)
    carousel.configure(items: resolution.slots.enumerated().map { index, slot in
      switch slot {
      case let .available(entry):
        return playlistCoverItem(entry, position: index, total: total, allowsLocked: true)
      case let .missing(identity):
        let label = StarterPlaylistRoute.placeholder(for: identity)
        return LevelCoverFlowItem(id: "starter-missing-\(index)", title: label.title, subtitle: label.source,
          detail: "\(index + 1)/\(total)", availability: .unavailable, availabilityLabel: L10n.text("Missing"))
      }
    }, reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    GameScreen.shared.present(page, owner: window, focus: carousel)
  }

  private func startStarterPlaylist(_ route: StarterPlaylistRoute) {
    do {
      guard let playlist = starterPlaylist(route) else { throw LevelPlaylistError.emptyPool }
      let run = try route.run(playlist: playlist)
      let store = try playlistStore()
      installActiveSequence(run, in: store, registering: playlist)
    } catch {
      GameScreen.shared.message(L10n.text("Playlist not started"), detail: error.localizedDescription)
    }
  }

  private func presentProgressionPolicies() {
    let page = ProgressionMenu.policies { [weak self] policy in
      guard let self else { return }
      if policy == .techniqueCurriculum { self.presentProgressionTechniques() }
      else { self.prepareProgression(policy: policy) }
    }
    GameScreen.shared.present(page, owner: window)
  }

  private func presentProgressionTechniques() {
    let page = GameMenuPage(title: L10n.text("Technique Curriculum"), subtitle: L10n.text("Choose a technique"))
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    let skills = ["builder", "basher", "miner", "digger", "blocker", "climber", "floater", "skill-cancellation"]
    var first: NSButton?
    for (index, skill) in skills.enumerated() {
      let button = page.addListAction(skill.replacingOccurrences(of: "-", with: " ").capitalized, at: index) { [weak self] in
        self?.prepareProgression(policy: .techniqueCurriculum, technique: skill)
      }
      if first == nil { first = button }
    }
    GameScreen.shared.present(page, owner: window, focus: first)
  }

  private func prepareProgression(policy: ProgressionPolicy, technique: String? = nil) {
    ensureFanPacksResolved(forPackIDs: Set(levelBrowserFanPacks.keys), title: policy.name) { [weak self] failures in
      self?.generateProgression(policy: policy, technique: technique, sourceFailures: failures.sorted())
    }
  }

  private func generateProgression(policy: ProgressionPolicy, technique: String?, sourceFailures initialSourceFailures: [String]) {
    difficultyTask?.cancel()
    let ownerProfileID = ArcadeStore.shared.playingProfileID
    var inputs: [DifficultyLibrary.Input] = []
    var sourceFailures = initialSourceFailures
    for pack in levelCatalogue.packs {
      for level in pack.levels {
        guard let entry = try? playlistEntry(for: level.identity), let route = levelBrowserRoutes[level.identity] else { continue }
        let source: DifficultyLibrary.Source
        let official: Bool
        switch route {
        case let .classic(root, dataSet, index, _, _):
          let level = dataSet.campaign.levels[index]
          source = .classic(level.level, root: root, rank: level.rank, number: level.number)
          official = dataSet.kind != .scanned && dataSet.title != nil
        case let .fan(pack, entry, _): source = .fan { try FanLevelLibrary.level(entry, in: pack).0 }; official = false
        case .neolemmix:
          sourceFailures.append(L10n.text("NeoLemmix difficulty analysis is not yet available."))
          continue
        case let .lemmings2(root, selection, _, _):
          source = .lemmings2(root, tribe: selection.tribe, level: selection.level); official = true
        case let .lemmings3(root, selection, _, _):
          source = .lemmings3(root, tribe: selection.tribe, level: selection.level); official = true
        }
        inputs.append(.init(entry: entry, source: source, isOfficial: official, campaignOrder: inputs.count))
      }
    }
    let page = GameMenuPage(title: policy.name, subtitle: L10n.text("Analysing available levels"))
    page.setDetail("0/\(inputs.count)")
    let frozenInputs = inputs
    let worker = Task.detached(priority: .utility) {
      try await DifficultyLibrary.analyse(frozenInputs, sourceFailures: sourceFailures) { current, total in
        if current == total || current % 25 == 0 {
          await MainActor.run { page.setDetail("\(current)/\(total)") }
        }
      }
    }
    page.onBack = { [weak self, weak page] in
      worker.cancel(); self?.difficultyTask?.cancel()
      if let page { GameScreen.shared.dismiss(page) }
    }
    GameScreen.shared.present(page, owner: window)
    difficultyTask = Task { [weak self, weak page] in
      do {
        let output = try await withTaskCancellationHandler {
          try await worker.value
        } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        guard let self, let page, GameScreen.shared.contains(page),
              ArcadeStore.shared.playingProfileID == ownerProfileID else { return }
        if policy == .techniqueCurriculum, let technique,
           !output.candidates.contains(where: { $0.profile.detectedTechniques.contains(technique) }) {
          GameScreen.shared.dismiss(page)
          GameScreen.shared.message(L10n.text("Technique unavailable"), detail: L10n.text("No validated local solution demonstrates this technique."))
          return
        }
        var config = ProgressionConfiguration(); config.technique = technique
        if policy == .originalPlus { config.maximumLevels = LevelPlaylist.maximumEntries }
        let result = try await Task.detached(priority: .userInitiated) {
          let result = try ProgressionGenerator.generate(candidates: output.candidates, policy: policy,
            configuration: config, statistics: output.statistics)
          try DifficultyLibrary.saveDiagnostics(result)
          return result
        }.value
        try Task.checkCancellation()
        guard GameScreen.shared.contains(page), ArcadeStore.shared.playingProfileID == ownerProfileID else { return }
        for candidate in output.candidates { self.difficultyProfiles[candidate.entry.identity] = candidate.profile }
        let playlist = try result.playlist()
        try self.playlistStore().add(playlist)
        self.playlistLibrarySelection = "playlist:saved:\(playlist.id.uuidString)"
        GameScreen.shared.dismiss(page)
        self.presentPlaylistEditor(id: playlist.id)
      } catch is CancellationError {
      } catch {
        if let page { GameScreen.shared.dismiss(page) }
        GameScreen.shared.message(L10n.text("Progression not created"), detail: error.localizedDescription)
      }
    }
  }

  private func playlistCoverItem(
    _ saved: LevelPlaylistEntry,
    position: Int,
    total: Int,
    allowsLocked: Bool = false
  ) -> LevelCoverFlowItem {
    let suffix = "\(position + 1)/\(total)"
    let resolution = playlistResolution(for: saved)
    let display: PlaylistEntryResolution
    if allowsLocked, case let .locked(current) = resolution { display = .available(current) }
    else { display = resolution }
    switch display {
    case let .available(current):
      return LevelCoverFlowItem(
        id: saved.id.uuidString,
        title: current.levelName,
        subtitle: current.identity.originLabel + " / " + current.packName + " / " + current.identity.engine.displayName,
        detail: difficultyProfiles[current.identity].map { "\($0.confidence == .low ? L10n.text("Estimate") : L10n.text("Difficulty")): \($0.grade.name)  \(suffix)" } ?? L10n.text("Level \(current.number)  \(suffix)"),
        artworkKey: levelPreviewRequests[current.identity]?.artworkKey)
    case let .locked(current):
      return LevelCoverFlowItem(
        id: saved.id.uuidString,
        title: current.levelName,
        subtitle: current.identity.originLabel + " / " + current.packName + " / " + current.identity.engine.displayName,
        detail: L10n.text("Locked  \(suffix)"),
        artworkKey: levelPreviewRequests[current.identity]?.artworkKey,
        availability: .locked)
    case let .unavailable(current):
      return LevelCoverFlowItem(
        id: saved.id.uuidString,
        title: current.levelName,
        subtitle: current.identity.originLabel + " / " + current.packName + " / " + current.identity.engine.displayName,
        detail: L10n.text("Unavailable  \(suffix)"),
        artworkKey: levelPreviewRequests[current.identity]?.artworkKey,
        availability: .unavailable)
    case .changed:
      return LevelCoverFlowItem(
        id: saved.id.uuidString,
        title: saved.levelNameSnapshot,
        subtitle: saved.identity.originLabel + " / " + saved.packNameSnapshot + " / " + saved.identity.engine.displayName,
        detail: L10n.text("Changed - replace or remove  \(suffix)"),
        availability: .unavailable)
    case .missing:
      return LevelCoverFlowItem(
        id: saved.id.uuidString,
        title: saved.levelNameSnapshot,
        subtitle: saved.identity.originLabel + " / " + saved.packNameSnapshot + " / " + saved.identity.engine.displayName,
        detail: L10n.text("Missing - replace or remove  \(suffix)"),
        availability: .unavailable)
    }
  }

  private func presentPlaylistEditor(id: UUID) {
    guard let store = try? playlistStore(), let playlist = store.playlist(id: id) else {
      GameScreen.shared.message(L10n.text("Playlist unavailable"), detail: L10n.text("The selected playlist is no longer available."))
      return
    }
    let page = GameMenuPage(
      title: playlist.name,
      subtitle: L10n.plural("count.levels", count: playlist.entries.count, one: "%ld level", other: "%ld levels"))
    let carousel = LevelCoverFlowView(frame: CGRect(x: 0, y: 0, width: page.body.bounds.width, height: 360))
    carousel.autoresizingMask = [.width]
    page.body.addSubview(carousel)

    func editorButton(_ title: String, x: CGFloat, action: @escaping () -> Void) -> GameActionButton {
      let button = GameActionButton(title: title, primary: false, onPress: action)
      button.frame = CGRect(x: x, y: 380, width: 182, height: 44)
      page.body.addSubview(button)
      return button
    }

    var selectedEntryID: UUID? = playlistEntrySelections[id]
    let earlier = editorButton(L10n.text("Earlier"), x: 10) { [weak self, weak page, weak carousel] in
      guard let self, let page, let selected = carousel?.selectedItem,
            let entryID = UUID(uuidString: selected.id),
            var current = try? self.playlistStore().playlist(id: id),
            let source = current.entries.firstIndex(where: { $0.id == entryID }), source > 0 else { return }
      do {
        _ = try current.move(
          id: entryID, to: source - 1, updatedAt: self.playlistMutationDate(current))
        try self.playlistStore().update(current)
        self.playlistEntrySelections[id] = entryID
        GameScreen.shared.dismiss(page)
        self.presentPlaylistEditor(id: id)
      } catch {
        GameScreen.shared.message(L10n.text("Playlist not changed"), detail: error.localizedDescription)
      }
    }
    let later = editorButton(L10n.text("Later"), x: 208) { [weak self, weak page, weak carousel] in
      guard let self, let page, let selected = carousel?.selectedItem,
            let entryID = UUID(uuidString: selected.id),
            var current = try? self.playlistStore().playlist(id: id),
            let source = current.entries.firstIndex(where: { $0.id == entryID }),
            source + 1 < current.entries.count else { return }
      do {
        _ = try current.move(
          id: entryID, to: source + 1, updatedAt: self.playlistMutationDate(current))
        try self.playlistStore().update(current)
        self.playlistEntrySelections[id] = entryID
        GameScreen.shared.dismiss(page)
        self.presentPlaylistEditor(id: id)
      } catch {
        GameScreen.shared.message(L10n.text("Playlist not changed"), detail: error.localizedDescription)
      }
    }
    let remove = editorButton(L10n.text("Remove"), x: 406) { [weak self, weak page, weak carousel] in
      guard let self, let page, let selected = carousel?.selectedItem,
            let entryID = UUID(uuidString: selected.id) else { return }
      GameScreen.shared.confirm(
        L10n.text("Remove level"),
        detail: L10n.text("Remove \(selected.title) from this playlist?"),
        actionTitle: L10n.text("Remove")) { [weak self, weak page] in
          guard let self, let page,
                var current = try? self.playlistStore().playlist(id: id) else { return }
          do {
            _ = try current.remove(
              id: entryID, updatedAt: self.playlistMutationDate(current))
            try self.playlistStore().update(current)
            self.playlistEntrySelections[id] = nil
            GameScreen.shared.dismiss(page)
            self.presentPlaylistEditor(id: id)
          } catch {
            GameScreen.shared.message(L10n.text("Level not removed"), detail: error.localizedDescription)
          }
        }
    }
    let replace = editorButton(L10n.text("Replace"), x: 604) { [weak self, weak page, weak carousel] in
      guard let self, let page, let selected = carousel?.selectedItem,
            let entryID = UUID(uuidString: selected.id) else { return }
      self.presentPlaylistLevelPicker(
        playlistID: id,
        replacing: entryID,
        editorPage: page)
    }
    let rename = editorButton(L10n.text("Rename"), x: 802) { [weak self, weak page] in
      guard let self, let page else { return }
      self.presentPlaylistRename(id: id, editorPage: page)
    }

    let play = page.addPrimaryAction(L10n.text("Play")) { [weak self] in
      self?.startPlaylist(id: id, shuffled: false)
    }
    play.keyEquivalent = "\r"
    play.keyEquivalentModifierMask = []
    let add = page.addSecondaryAction(L10n.text("Add level")) { [weak self, weak page] in
      guard let self, let page else { return }
      self.presentPlaylistLevelPicker(
        playlistID: id,
        replacing: nil,
        editorPage: page)
    }
    let shuffle = page.addSecondaryAction(L10n.text("Shuffle"), at: 1) { [weak self] in
      self?.startPlaylist(id: id, shuffled: true)
    }
    if communityPlaylists.available, !playlist.entries.isEmpty || communityPlaylists.isPublished(id, profile: ArcadeStore.shared.records.activeProfileID) {
      page.addSecondaryAction(L10n.text("Share playlist"), at: 2) { [weak self] in self?.showPlaylistPublication(id) }
    }
    page.preferControllerControl(playlist.entries.isEmpty ? add : play)
    page.onBack = { [weak self, weak page] in
      guard let self, let page else { return }
      GameScreen.shared.dismiss(page)
      if let library = self.playlistLibraryPage,
         GameScreen.shared.controllerPage(in: self.window) === library {
        self.presentPlaylistLibrary()
      }
    }

    let items = playlist.entries.enumerated().map {
      playlistCoverItem($0.element, position: $0.offset, total: playlist.entries.count)
    }
    let allPlayable = !playlist.entries.isEmpty
      && playlist.entries.allSatisfy { playlistResolution(for: $0).canStart }
    func updateButtons(_ item: LevelCoverFlowItem?) {
      selectedEntryID = item.flatMap { UUID(uuidString: $0.id) }
      if let selectedEntryID { playlistEntrySelections[id] = selectedEntryID }
      let index = selectedEntryID.flatMap { selectedID in
        playlist.entries.firstIndex(where: { $0.id == selectedID })
      }
      earlier.isEnabled = (index ?? 0) > 0
      later.isEnabled = index.map { $0 + 1 < playlist.entries.count } ?? false
      remove.isEnabled = selectedEntryID != nil
      replace.isEnabled = selectedEntryID != nil
      rename.isEnabled = true
      [earlier, later, remove, replace, rename].forEach { $0.needsDisplay = true }
    }
    carousel.onSelectionChanged = { [weak self] item in
      self?.cancelPendingLevelPreparation()
      updateButtons(item)
    }
    carousel.onStart = { [weak play] _ in play?.performClick(nil) }
    configureLevelPreviewLoader(carousel)
    carousel.configure(
      items: items,
      selectedID: selectedEntryID?.uuidString,
      reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    updateButtons(carousel.selectedItem)
    play.isEnabled = allPlayable
    shuffle.isEnabled = allPlayable
    play.needsDisplay = true
    shuffle.needsDisplay = true
    if playlist.entries.isEmpty {
      let empty = GameLabel(labelWithString: L10n.text("No levels yet"))
      empty.alignment = .center
      empty.role = .heading
      empty.frame = carousel.frame
      empty.autoresizingMask = [.width]
      page.body.addSubview(empty, positioned: .above, relativeTo: carousel)
    }
    let initialFocus: NSResponder = playlist.entries.isEmpty ? add : carousel
    playlistEditorPage = page
    playlistEditorID = id
    GameScreen.shared.present(
      page,
      owner: window,
      focus: initialFocus,
      onDismiss: { [weak self, weak page] in
        guard let self, let page, self.playlistEditorPage === page else { return }
        self.playlistEditorPage = nil
        self.playlistEditorID = nil
      })
  }

  private func refreshOpenPlaylistEditor(id: UUID) {
    guard playlistEditorID == id,
          let page = playlistEditorPage,
          GameScreen.shared.contains(page) else { return }
    GameScreen.shared.dismiss(page)
    presentPlaylistEditor(id: id)
  }

  private func presentPlaylistRename(id: UUID, editorPage: GameMenuPage) {
    guard let playlist = try? playlistStore().playlist(id: id) else { return }
    let page = GameMenuPage(title: L10n.text("Rename playlist"))
    let label = GameLabel(labelWithString: L10n.text("Playlist name"))
    label.role = .heading
    label.frame = CGRect(x: 156, y: 120, width: 680, height: 32)
    page.body.addSubview(label)
    let field = GameSearchField(frame: CGRect(x: 156, y: 166, width: 680, height: 48))
    field.placeholderString = L10n.text("Playlist name")
    field.stringValue = playlist.name
    page.body.addSubview(field)
    let save = page.addPrimaryAction(L10n.text("Save")) { [weak self, weak page, weak editorPage, weak field] in
      guard let self, let page, let editorPage, let field,
            var current = try? self.playlistStore().playlist(id: id) else { return }
      do {
        _ = try current.rename(
          field.stringValue, updatedAt: self.playlistMutationDate(current))
        try self.playlistStore().update(current)
        GameScreen.shared.dismiss(editorPage)
        self.presentPlaylistEditor(id: id)
      } catch {
        GameScreen.shared.message(L10n.text("Playlist not renamed"), detail: error.localizedDescription)
      }
      if GameScreen.shared.contains(page) { GameScreen.shared.dismiss(page) }
    }
    save.keyEquivalent = "\r"
    save.keyEquivalentModifierMask = []
    page.addSecondaryAction(L10n.text("Delete playlist")) { [weak self, weak page, weak editorPage] in
      guard let self, let page, let editorPage,
            let store = try? self.playlistStore(),
            let current = store.playlist(id: id) else { return }
      if self.communityPlaylists.isPublished(id, profile: ArcadeStore.shared.records.activeProfileID) {
        GameScreen.shared.message(L10n.text("Playlist published"), detail: L10n.text("Unpublish this playlist before deleting it."))
        return
      }
      let deletesActiveRun: Bool
      if case let .playlist(activeID)? = store.activeRun?.source {
        deletesActiveRun = activeID == id
      } else {
        deletesActiveRun = false
      }
      let deletesSavedRuns = store.savedRuns.contains {
        if case let .playlist(playlistID) = $0.run.source { return playlistID == id }
        return false
      }
      let detail = deletesActiveRun || deletesSavedRuns
        ? L10n.text("Delete \(current.name) and discard its saved runs?")
        : L10n.text("Delete \(current.name)?")
      GameScreen.shared.confirm(
        L10n.text("Delete playlist"),
        detail: detail,
        actionTitle: L10n.text("Delete"),
        owner: self.window) { [weak self, weak page, weak editorPage] in
          guard let self, let page, let editorPage else { return }
          do {
            try store.removePlaylist(id: id)
            self.playlistEntrySelections[id] = nil
            self.playlistLibrarySelection = "playlist:new"
            if deletesActiveRun && self.sequencePlayingIdentity != nil {
              self.returnToLibrary()
            } else {
              GameScreen.shared.dismiss(page)
              GameScreen.shared.dismiss(editorPage)
            }
            self.presentPlaylistLibrary()
          } catch {
            GameScreen.shared.message(L10n.text("Playlist not deleted"), detail: error.localizedDescription)
          }
        }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: field)
  }

  private func shortGameEntries(_ sequence: ShortPlaySequence) -> [LevelPlaylistEntry]? {
    sequence.entries { identity in
      guard let current = levelCatalogue.resolve(identity),
            liveLevelAvailability(current) != .unavailable,
            let revision = playlistSourceRevision(for: identity) else { return nil }
      return try? LevelPlaylistEntry(identity: identity, catalogueRevision: levelCatalogue.revision,
        sourceRevision: revision, packNameSnapshot: current.packName,
        levelNameSnapshot: current.levelName, levelNumberSnapshot: current.number)
    }
  }

  private func presentShortGames() {
    let page = GameMenuPage(title: L10n.text("Short games"))
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)
    let play = page.addPrimaryAction(L10n.text("Play")) { [weak self, weak carousel] in
      guard let id = carousel?.selectedItem?.id else { return }
      if id == "easy-puzzles" { self?.startEasyPuzzles() }
      else { self?.startShortGame(id) }
    }
    play.keyEquivalent = "\r"; play.keyEquivalentModifierMask = []
    page.preferControllerControl(play)
    carousel.onSelectionChanged = { [weak play] item in play?.isEnabled = item.isAvailable }
    carousel.onStart = { [weak play] _ in play?.performClick(nil) }
    var items = [LevelCoverFlowItem(id: "easy-puzzles", title: EasyPuzzleCatalogue.title, subtitle: "",
      detail: "", isAvailable: !EasyPuzzleCatalogue.puzzles.isEmpty)]
    items += ShortPlayCatalogue.sequences.map { sequence in
      let entries = shortGameEntries(sequence)
      return LevelCoverFlowItem(id: sequence.id, title: sequence.title, subtitle: sequence.caption,
        detail: !sequence.supportsCarriedSequence ? L10n.text("Reserve carry-over unavailable")
          : entries == nil ? L10n.text("Matching game data unavailable") : L10n.text("5 levels"),
        isAvailable: sequence.supportsCarriedSequence && entries != nil,
        artworkKey: entries?.first.flatMap { levelPreviewRequests[$0.identity]?.artworkKey })
    }
    configureLevelPreviewLoader(carousel)
    carousel.configure(items: items, selectedID: nil,
      reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    play.isEnabled = carousel.selectedItem?.isAvailable == true
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: carousel)
  }

  private func startEasyPuzzles() {
    let arcade = ArcadeStore.shared
    let owner = arcade.records.activeProfileID, seat = arcade.hotSeatID
    do {
      let store = try playlistStore()
      let previous = store.activeRun
      if let previous, previous.source == .easyPuzzles, !EasyPuzzleCatalogue.isJourneyBreak(previous),
         store.activeRunHotSeatID == seat {
        startActiveSequence()
        return
      }
      if let saved = store.savedRuns.first(where: {
        $0.hotSeatID == seat && $0.run.source == .easyPuzzles && !EasyPuzzleCatalogue.isJourneyBreak($0.run)
      }) {
        try saveBeforeSessionChange()
        try store.resumeRun(id: saved.run.id)
        prepareLibrary(preservingMusic: false, resumeMusic: false)
        sequencePlaylistStore = store
        startActiveSequence()
        return
      }
      let current = sequencePlayingIdentity ?? store.resumableLearningJourney(hotSeatID: seat)?.run.currentEntry.identity
      let familiar = Set(LearningJourneyLibrary.journey?.lessons.first { $0.entry.identity == current }?.concepts ?? [])
      let knownWins = learningWins(profileID: owner)
      let excluded = EasyPuzzleCatalogue.exclusions(profileID: owner, sessionID: seat, current: current)
        .union(store.learningProgress(hotSeatID: seat).completed)
      let pool = EasyPuzzleCatalogue.puzzles.filter { puzzle in
        let identity = puzzle.entry.identity
        return (seat != nil || !knownWins(identity))
          && (levelBrowserRoutes[identity] != nil || levelBrowserFanPacks[identity.packID] != nil)
      }
      let shortlist = EasyPuzzleCatalogue.queue(from: pool, familiarSkills: familiar,
        excluding: excluded, seed: .random(in: UInt64.min...UInt64.max), limit: 10)
      guard !shortlist.isEmpty else {
        GameScreen.shared.message(L10n.text("No new easy puzzles"), detail: L10n.text("Choose another game or resume your journey."))
        return
      }
      ensureFanPacksResolved(for: shortlist, title: EasyPuzzleCatalogue.title, gameLaunch: true) { [weak self] failures in
        guard let self, self.playlistStoreCache?.store === store, store.activeRun?.id == previous?.id,
          arcade.records.activeProfileID == owner, arcade.hotSeatID == seat else { return }
        do {
          let available = shortlist.filter { entry in
            guard !failures.contains(entry.identity.packID) else { return false }
            switch self.playlistResolution(for: entry) {
            case .available, .locked: return true
            default: return false
            }
          }
          let run = try EasyPuzzleCatalogue.run(entries: available)
          try self.saveBeforeSessionChange()
          try store.startRun(run, hotSeatID: seat)
          self.prepareLibrary(preservingMusic: false, resumeMusic: false)
          self.sequencePlaylistStore = store
          self.startActiveSequence()
        } catch {
          GameScreen.shared.message(L10n.text("Easy puzzles unavailable"), detail: error.localizedDescription)
        }
      }
    } catch {
      GameScreen.shared.message(L10n.text("Easy puzzles unavailable"), detail: error.localizedDescription)
    }
  }

  private func startJourneyBreak(runID: UUID, level: LevelCatalogueIdentity) {
    guard isLearningJourneyActive, let store = sequencePlaylistStore, let journey = store.activeRun,
          journey.id == runID, journey.currentEntry.identity == level else { return }
    guard let sourceWindow = nativeL2Window?.window ?? nativeL3Window?.window ?? window,
          let sourcePage = GameScreen.shared.controllerPage(in: sourceWindow) else { return }
    let sourceAttempt = nativeL2Window?.currentAttemptID ?? nativeL3Window?.currentAttemptID ?? arcadeRunID
    let seat = ArcadeStore.shared.hotSeatID
    let fanArchives = levelBrowserFanPacks
    let fan = EasyPuzzleCatalogue.journeyBreakPuzzles.filter { fanArchives[$0.entry.identity.packID] != nil }
    let neo = levelBrowserRoutes.compactMap { identity, route -> (LevelPlaylistEntry, URL, URL)? in
      guard case let .neolemmix(source, _, _, _, _, styles?) = route,
            let entry = try? playlistEntry(for: identity) else { return nil }
      return (entry, source.url, styles)
    }
    let excluded = journeyBreakExclusions(for: fan.map(\.entry) + neo.map { $0.0 }, current: level, store: store)
    let current = journey.currentEntry
    let lessonBook = LearningJourneyLibrary.journey
    let fallback = (nativeL2Window?.journeyBreakMetadata ?? nativeL3Window?.journeyBreakMetadata)
      ?? artworkLevel.map { DifficultyLibrary.metadata($0, rank: nil) }
    let seed = UInt64.random(in: UInt64.min...UInt64.max)
    cancelPlaylistFanLoading()
    let loading = GameScreen.shared.beginLoading(owner: sourceWindow)
    playlistFanLoadTask = Task { [weak self] in
      let worker = Task.detached(priority: .userInitiated) {
        () -> (entry: LevelPlaylistEntry, discovery: LevelBrowserFanDiscovery?)? in
        let key = DifficultyCacheKey(identity: current.identity, levelRevision: current.sourceRevision)
        let score = EasyPuzzleCatalogue.journeyBreakScore(for: current, in: lessonBook)
          ?? fallback.map { DifficultyScorer.analyse(key: key, metadata: $0).overallScore }
        guard let score else { return nil }
        let puzzles = fan + neo.compactMap { EasyPuzzleCatalogue.neoLemmixPuzzle(entry: $0.0, file: $0.1) }
        let sources = Dictionary(uniqueKeysWithValues: neo.map { ($0.0.identity, ($0.1, $0.2)) })
        let ranked = EasyPuzzleCatalogue.journeyBreakQueue(from: puzzles, currentScore: score,
          excluding: excluded, seed: seed, limit: puzzles.count)
        var checkedPacks: Set<String> = []
        var discoveries: [String: LevelBrowserFanDiscovery] = [:]
        for entry in ranked {
          guard !Task.isCancelled else { return nil }
          if let (file, styles) = sources[entry.identity] {
            if EasyPuzzleCatalogue.canOpenNeoLemmixPuzzle(file: file, styles: styles) { return (entry, nil) }
            continue
          }
          let pack = entry.identity.packID
          if checkedPacks.insert(pack).inserted,
             let url = fanArchives[pack], let fingerprint = FanLevelLibrary.archiveFingerprint(url),
             fingerprint == entry.sourceRevision, let entries = try? FanLevelLibrary.validatedPlayableEntries(in: url),
             FanLevelLibrary.archiveFingerprint(url) == fingerprint {
            discoveries[pack] = .init(fingerprint: fingerprint, entries: entries)
          }
          if let discovery = discoveries[pack], discovery.fingerprint == entry.sourceRevision,
             discovery.entries.contains(where: { "\($0.file)#\($0.section ?? -1)" == entry.identity.levelID }) {
            return (entry, discovery)
          }
        }
        return nil
      }
      let candidate = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      GameScreen.shared.endLoading(loading)
      guard let self, !Task.isCancelled else { return }
      self.playlistFanLoadTask = nil
      guard self.sequenceRunMatches(runID, identity: level),
            (self.nativeL2Window?.currentAttemptID ?? self.nativeL3Window?.currentAttemptID ?? self.arcadeRunID) == sourceAttempt,
            GameScreen.shared.controllerPage(in: sourceWindow) === sourcePage else { return }
      guard let candidate,
            !self.journeyBreakExclusions(for: [candidate.entry], current: level, store: store)
              .contains(candidate.entry.identity) else {
        GameScreen.shared.message(L10n.text("No new easy puzzles"), detail: "")
        return
      }
      if let discovery = candidate.discovery,
         let pack = self.levelCatalogue.packs.first(where: { $0.id == candidate.entry.identity.packID }),
         let url = fanArchives[pack.id], self.levelBrowserFanPacks[pack.id] == url {
        FanLevelLibrary.Progress.setCount(discovery.entries.count, for: url)
        _ = self.resolveBrowserPack(pack, discovery: discovery)
      }
      guard self.playlistResolution(for: candidate.entry).canStart else {
        GameScreen.shared.message(L10n.text("No new easy puzzles"), detail: "")
        return
      }
      do {
        let run = try EasyPuzzleCatalogue.run(entries: [candidate.entry], journeyBreak: true, returningTo: runID)
        try self.saveBeforeSessionChange()
        try store.startRun(run, hotSeatID: seat)
        self.prepareLibrary(preservingMusic: false, resumeMusic: false)
        self.sequencePlaylistStore = store
        self.startResolvedActiveSequence()
      } catch {
        GameScreen.shared.message(L10n.text("Easy puzzles unavailable"), detail: error.localizedDescription)
      }
    }
  }

  private func journeyBreakExclusions(for entries: [LevelPlaylistEntry], current: LevelCatalogueIdentity,
                                      store: LevelPlaylistStore) -> Set<LevelCatalogueIdentity> {
    let arcade = ArcadeStore.shared
    let owner = arcade.records.activeProfileID, seat = arcade.hotSeatID
    let players = Set(arcade.sessionProfiles.map(\.id)).union([owner])
    let recent = players.flatMap { (try? LevelCollections.store(profileID: $0).recentlyPlayed) ?? [] }
    return EasyPuzzleCatalogue.journeyBreakExclusions(from: entries, current: current, profileID: owner,
      sessionID: seat, players: players, records: arcade.records, recentlyPlayed: recent)
      .union(store.learningProgress(hotSeatID: seat).completed)
  }

  private func presentEasyPuzzlePause() {
    guard let run = sequencePlaylistStore?.activeRun else { return }
    let swap: () -> Void = { [weak self] in self?.swapEasyPuzzle() }
    let page = GamePauseMenu.page(title: run.currentEntry.levelNameSnapshot,
      resume: { [weak self] in self?.togglePause() },
      retry: { [weak self] in self?.retry() },
      hints: { [weak self] in self?.showLevelHints() },
      sideAction: EasyPuzzleCatalogue.isJourneyBreak(run) ? nil
        : (L10n.text("Another puzzle"), swap),
      leave: { [weak self] in self?.returnToBrowsing() })
    GameScreen.shared.present(page, owner: window)
  }

  private func swapEasyPuzzle() {
    guard let store = sequencePlaylistStore, let run = store.activeRun, run.source == .easyPuzzles,
      !EasyPuzzleCatalogue.isJourneyBreak(run), run.currentEntry.identity == sequencePlayingIdentity,
      session?.didWin != true else { return }
    do {
      try EasyPuzzleCatalogue.rememberSwap(run.currentEntry, profileID: ArcadeStore.shared.records.activeProfileID,
        sessionID: store.activeRunHotSeatID)
      if try store.advanceActiveRun() { startActiveSequence() }
      else { try finishEasyPuzzles(store) }
    } catch {
      GameScreen.shared.message(L10n.text("Run not saved"), detail: error.localizedDescription)
    }
  }

  private func finishEasyPuzzles(_ store: LevelPlaylistStore, passingTurnAfter player: String? = nil) throws {
    try store.setActiveRun(nil)
    if let player, ArcadeStore.shared.turnPolicy == .everyLevel { _ = ArcadeStore.shared.passSessionTurn(after: player) }
    homeShowsPlay = false
    returnToLibrary()
  }

  private func finishJourneyBreak(_ run: LevelSequenceRun, in store: LevelPlaylistStore, won: Bool, resume: Bool) throws {
    guard sequenceRunMatches(run.id, identity: run.currentEntry.identity) else {
      throw LevelPlaylistStore.Failure.invalidDocument
    }
    if won {
      try store.recordLearningWin(runID: run.id, level: run.currentEntry.identity)
      try saveCloudLearning(store)
    }
    let origin = try store.finishJourneyBreak(runID: run.id)
    if GameScreen.shared.contains(ArcadeWindow.shared.arcadeView) { ArcadeWindow.shared.close() }
    if resume, origin != nil {
      prepareLibrary(preservingMusic: false, resumeMusic: false)
      sequencePlaylistStore = store
      startActiveSequence()
    } else {
      homeShowsPlay = false
      returnToLibrary()
      if resume { presentLearningJourney() }
    }
  }

  private func startShortGame(_ id: String) {
    guard let sequence = ShortPlayCatalogue.sequence(id: id), sequence.supportsCarriedSequence,
          let entries = shortGameEntries(sequence) else { return }
    do {
      let store = try playlistStore()
      let playlist = try LevelPlaylist(name: sequence.title, entries: entries)
      let run = try sequence.run(playlist: playlist)
      try store.add(playlist)
      installActiveSequence(run, in: store)
    } catch { GameScreen.shared.message(L10n.text("Sequence not started"), detail: error.localizedDescription) }
  }

  private func startPlaylist(id: UUID, shuffled: Bool) {
    do {
      guard let playlist = try playlistStore().playlist(id: id),
            !playlist.entries.isEmpty else {
        throw LevelPlaylistError.emptyPool
      }
      ensureFanPacksResolved(
        for: playlist.entries,
        title: L10n.text("Start \(playlist.name)"),
        gameLaunch: true
      ) { [weak self] failures in
        guard let self else { return }
        guard failures.isEmpty else {
          self.refreshOpenPlaylistEditor(id: id)
          GameScreen.shared.message(
            L10n.text("Playlist not started"),
            detail: L10n.text("A fan level pack changed or could not be read."))
          return
        }
        self.startResolvedPlaylist(id: id, shuffled: shuffled)
      }
    } catch {
      GameScreen.shared.message(L10n.text("Playlist not started"), detail: error.localizedDescription)
    }
  }

  private func startResolvedPlaylist(id: UUID, shuffled: Bool) {
    do {
      let store = try playlistStore()
      guard let playlist = store.playlist(id: id), !playlist.entries.isEmpty else {
        throw LevelPlaylistError.emptyPool
      }
      guard playlist.entries.allSatisfy({ playlistResolution(for: $0).canStart }) else {
        refreshOpenPlaylistEditor(id: id)
        GameScreen.shared.message(
          playlist.name,
          detail: L10n.text("Replace or remove each locked, missing or changed level before starting."))
        return
      }
      let pool = try LevelPool(
        id: "playlist:\(playlist.id.uuidString):\(playlist.updatedAt.timeIntervalSinceReferenceDate)",
        summary: L10n.text("\(playlist.name) - \(L10n.plural("count.levels", count: playlist.entries.count, one: "%ld level", other: "%ld levels"))"))
      let run = try LevelSequenceRun.playlist(
        playlist,
        pool: pool,
        seed: shuffled ? UInt64.random(in: UInt64.min...UInt64.max) : nil)
      installActiveSequence(run, in: store)
    } catch {
      GameScreen.shared.message(L10n.text("Playlist not started"), detail: error.localizedDescription)
    }
  }

  private var soloJourneyMusic: Bool {
    !ArcadeStore.shared.hotSeatIsActive && !restoringCheckpoint
      && !audioMuted && !userPausedMusic && !audioIsSleeping && settings.music != .silent && settings.musicVolume > 0
  }

  private func prepareLessonChange(runID: UUID?) {
    let keep = runID != nil && runID == sequencePlaylistStore?.activeRun?.id && soloJourneyMusic
      && sequencePlaylistStore?.activeRun?.source == .playlist(LearningJourney.playlistID)
    prepareLibrary(preservingMusic: true, resumeMusic: false, keepingJourneyMusic: keep)
  }

  private var isLearningJourneyActive: Bool {
    sequencePlayingIdentity != nil
      && sequencePlaylistStore?.activeRunHotSeatID == ArcadeStore.shared.hotSeatID
      && playlistStoreCache?.profileID == ArcadeStore.shared.records.activeProfileID
      && sequencePlaylistStore === playlistStoreCache?.store
      && sequencePlaylistStore?.activeRun?.source == .playlist(LearningJourney.playlistID)
  }

  private func sequenceEntryCanStart(_ entry: LevelPlaylistEntry, run: LevelSequenceRun) -> Bool {
    switch playlistResolution(for: entry) {
    case .available: return true
    case .locked:
      return ((run.source == .playlist(LearningJourney.playlistID) || run.source == .easyPuzzles) && entry.identity.engine == .classic)
        || ShortPlayCatalogue.permitsLocked(entry, in: run)
        || StarterPlaylistCatalogue.permitsLocked(entry, in: run)
    default: return false
    }
  }

  private func presentLearningJourney(start: Bool = false) {
    guard let journey = LearningJourneyLibrary.journey else {
      GameScreen.shared.message(Self.allLemmingsMenuTitle, detail: L10n.text("The learning path is missing from this build."))
      return
    }
    do {
      let store = try self.playlistStore()
      let playlist = try journey.playlist()
      if let existing = store.playlist(id: playlist.id) {
        if existing.entries != playlist.entries { try store.update(playlist, select: false) }
      } else { try store.add(playlist, select: false) }
      let savedJourney = store.resumableLearningJourney(hotSeatID: ArcadeStore.shared.hotSeatID)
      let sessionID = ArcadeStore.shared.hotSeatID
      let owner = ArcadeStore.shared.records.activeProfileID
      let progress = store.learningProgress(hotSeatID: sessionID)
      let pending = progress.startingEntries(in: journey, unlocksAll: settings.unlockAllClassicLevels)
      if start {
        if let savedJourney {
          if store.activeRun?.id != savedJourney.run.id { try store.resumeRun(id: savedJourney.run.id) }
          sequencePlaylistStore = store
          startActiveSequence()
        } else { startLearningEntries(pending, in: store) }
        return
      }
      let next = savedJourney?.run.currentEntry ?? pending.first
      let lesson = journey.lessons.first { $0.entry.identity == next?.identity }
      let solved = progress.solvedCount(in: journey)
      let allCompleted = JourneyCompletionSummary.count(profileID: owner, hotSeatID: sessionID,
        learning: progress, entries: store.completedLearningEntries(hotSeatID: sessionID),
        profileIDs: ArcadeStore.shared.records.profiles.map(\.id))
      let markerFeed = ArcadeWindow.shared.goldenPathMarkerFeed
      let cached = markerFeed?.cached.map(GoldenPathMarkerFeed.Snapshot.cached) ?? .unavailable
      let comparison = GoldenPathComparisonText.line(journey: journey, progress: progress, snapshot: cached)
      let page = LearningJourneyMenu.hub(next: lesson, solved: solved,
        total: journey.lessons.count, later: progress.revisit(in: journey).count, resume: savedJourney != nil,
        restoresCheckpoint: savedJourney.flatMap {
          try? sequenceCheckpoint(for: $0.run, hotSeatID: $0.hotSeatID)
        } != nil,
        allCompleted: allCompleted, comparison: comparison,
        play: { [weak self] in
          guard let self, self.playlistStoreCache?.store === store,
                ArcadeStore.shared.hotSeatID == sessionID,
                ArcadeStore.shared.records.activeProfileID == owner else { return }
          if let savedJourney {
            if store.activeRun?.id == savedJourney.run.id,
               store.activeRunHotSeatID == ArcadeStore.shared.hotSeatID {
              self.startActiveSequence()
            } else {
              do {
                try store.resumeRun(id: savedJourney.run.id)
                self.sequencePlaylistStore = store
                self.startActiveSequence()
              } catch { self.setStatus(error.localizedDescription) }
            }
          } else { self.startLearningEntries(pending, in: store) }
        }, revisit: { [weak self] in
          guard ArcadeStore.shared.hotSeatID == sessionID, ArcadeStore.shared.records.activeProfileID == owner else { return }
          self?.presentLearningRevisit()
        })
      GameScreen.shared.present(page, owner: self.window)
      if let markerFeed {
        Task { [weak page] in
          let snapshot = await markerFeed.refresh()
          guard let page, GameScreen.shared.contains(page), ArcadeStore.shared.hotSeatID == sessionID,
                ArcadeStore.shared.records.activeProfileID == owner else { return }
          let updated = GoldenPathComparisonText.line(journey: journey, progress: progress, snapshot: snapshot)
          guard updated != comparison else { return }
          page.setDetail(LearningJourneyMenu.hubDetail(next: lesson, solved: solved, total: journey.lessons.count,
            allCompleted: allCompleted, comparison: updated), preservesLines: true)
          page.needsLayout = true
        }
      }
    } catch { GameScreen.shared.message(L10n.text("Journey unavailable"), detail: error.localizedDescription) }
  }

  private func startLearningEntries(_ entries: [LevelPlaylistEntry], in store: LevelPlaylistStore,
    allowsFullRestart: Bool = true) {
    do {
      let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
        pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: entries)
      let freshRun = try allowsFullRestart ? LearningJourneyLibrary.journey.map {
        try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
          pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: $0.lessons.map(\.entry))
      } : nil
      installActiveSequence(run, in: store, newSession: freshRun)
    } catch { GameScreen.shared.message(L10n.text("Journey unavailable"), detail: error.localizedDescription) }
  }

  private func presentLearningRevisit(offset: Int = 0) {
    guard let journey = LearningJourneyLibrary.journey, let store = try? playlistStore() else { return }
    let entries = store.learningProgress(hotSeatID: ArcadeStore.shared.hotSeatID).revisit(in: journey)
    let page = GameMenuPage(title: L10n.text("Come back to these"))
    for (index, entry) in entries.dropFirst(offset).prefix(5).enumerated() {
      page.addListAction(entry.levelNameSnapshot, at: index) { [weak self] in
        self?.startLearningEntries([entry], in: store, allowsFullRestart: false)
      }
    }
    if entries.count > offset + 5 { page.addPrimaryAction(L10n.text("More")) { [weak self] in self?.presentLearningRevisit(offset: offset + 5) } }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window)
  }

  private func dismissLearningPause() {
    if let page = GameScreen.shared.controllerPage(in: window) { GameScreen.shared.dismiss(page) }
  }

  private func presentLearningPause() {
    guard isLearningJourneyActive, let run = sequencePlaylistStore?.activeRun else { return }
    isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
    let learning = learningResultActions(runID: run.id, level: run.currentEntry.identity)
    let skip = arcadeLevel.flatMap { level in learning.map { actions in
      PauseLevelSkip(level: level, profileID: arcadeProfileID, prepare: actions.prepareSkip,
        handlesHandover: true, advance: actions.skip)
    } }
    let page = GamePauseMenu.page(title: run.currentEntry.levelNameSnapshot,
      resume: { [weak self] in if self?.isPaused == true { self?.togglePause() } },
      retry: { [weak self] in self?.retry() },
      hints: { [weak self] in self?.showLearningHints() },
      later: learning?.later, skip: skip,
      sideAction: learning?.takeBreak.map { (L10n.text("Take a break"), $0) },
      leave: { [weak self] in self?.returnToLibrary(); self?.presentLearningJourney() })
    GameScreen.shared.present(page, owner: window)
  }

  private func showLearningHints() {
    guard isLearningJourneyActive else { return }
    if let nativeL2Window { nativeL2Window.showLearningHints(); return }
    if let nativeL3Window { nativeL3Window.showLearningHints(); return }
    isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
    showLevelHints()
  }

  private func learningResultActions(runID: UUID, level: LevelCatalogueIdentity) -> LearningJourneyResultActions? {
    guard isLearningJourneyActive, let store = sequencePlaylistStore,
          store.activeRun?.id == runID, store.activeRun?.currentEntry.identity == level else { return nil }
    var advanced = false
    return LearningJourneyResultActions(prepareSkip: { [weak self] in
      guard let self, self.sequencePlaylistStore === store,
            self.isLearningJourneyActive, store.activeRun?.id == runID,
            store.activeRun?.currentEntry.identity == level else { throw LevelPlaylistStore.Failure.invalidDocument }
      advanced = try store.advanceLearningJourney(runID: runID, won: false)
    }, skip: { [weak self] in
      guard let self else { return }
      // The result has already charged the attempt owner and passed the turn.
      do { try self.saveCloudLearning(store) }
      catch { self.setStatus(L10n.text("Could not sync journey: \(error.localizedDescription)")) }
      if advanced { self.sequencePlaylistStore = store; self.startActiveSequence() }
      else {
        self.returnToLibrary()
        do { try store.setActiveRun(nil) }
        catch { self.setStatus(error.localizedDescription) }
        self.presentLearningJourney()
      }
    }, later: { [weak self] in self?.deferLearningLevel(runID: runID, level: level) },
       hints: { [weak self] in self?.showLearningHints() },
       takeBreak: { [weak self] in self?.startJourneyBreak(runID: runID, level: level) })
  }

  private func deferLearningLevel(runID: UUID, level: LevelCatalogueIdentity) {
    guard isLearningJourneyActive, let store = sequencePlaylistStore, let run = store.activeRun,
          run.id == runID, run.currentEntry.identity == level else { return }
    do {
      let arcade = ArcadeStore.shared
      let playerID = arcade.playingProfileID
      guard arcade.profilesAreWritable, arcade.storageError == nil else { return }
      let advanced = try store.advanceLearningJourney(runID: run.id, won: false)
      try saveCloudLearning(store)
      if arcade.hotSeatIsActive { _ = arcade.passSessionTurn(after: playerID) }
      if advanced { sequencePlaylistStore = store; startActiveSequence() }
      else { returnToLibrary(); try store.setActiveRun(nil); presentLearningJourney() }
    } catch { GameScreen.shared.message(L10n.text("Journey not advanced"), detail: error.localizedDescription) }
  }

  private func installActiveSequence(
    _ run: LevelSequenceRun,
    in store: LevelPlaylistStore,
    newSession: LevelSequenceRun? = nil,
    registering playlist: LevelPlaylist? = nil
  ) {
    let arcade = ArcadeStore.shared
    let ownerProfileID = arcade.records.activeProfileID
    let originalHotSeatID = arcade.hotSeatID
    let originalRunID = store.activeRun?.id
    let reusesJourneySession = run.source == .playlist(LearningJourney.playlistID)
      && store.resumableLearningJourney(hotSeatID: originalHotSeatID) != nil
    // The Golden Path joins the current Hot Seat. A new session ID would split one
    // roster into a Classic session and a Journey session.
    let continuesSelectedSession = run.source == .playlist(LearningJourney.playlistID) && !reusesJourneySession
    let begin: (Bool, LevelSequenceRun) -> Void = { [weak self] hotSeat, run in
      guard let self else { return }
      let required = run.source == .playlist(LearningJourney.playlistID) ? [run.currentEntry] : run.entries
      self.ensureFanPacksResolved(for: required, title: L10n.text("Start session"), gameLaunch: true) { [weak self] failures in
        guard let self else { return }
        guard ArcadeStore.shared === arcade,
              arcade.records.activeProfileID == ownerProfileID,
              arcade.hotSeatID == originalHotSeatID,
              store.activeRun?.id == originalRunID,
              self.playlistStoreCache?.store === store else {
          GameScreen.shared.message(L10n.text("Session not started"), detail: L10n.text("The player or saved session changed. Choose the playlist again."))
          return
        }
        if let blocked = required.first(where: {
          failures.contains($0.identity.packID) || !self.sequenceEntryCanStart($0, run: run)
        }) {
          GameScreen.shared.message(L10n.text("Session not started"),
            detail: L10n.text("\(blocked.levelNameSnapshot) (\(blocked.packNameSnapshot)) was locked, removed or changed. Check the playlist and try again."))
          return
        }
        guard arcade.profilesAreWritable, arcade.storageError == nil else {
          GameScreen.shared.message(L10n.text("Session not started"), detail: arcade.storageError ?? L10n.text("Player records could not be saved."))
          return
        }
        do {
          var l2Progress: [String: Data] = [:]
          for entry in run.entries {
            if case let .lemmings2(root, _, _, _)? = self.levelBrowserRoutes[entry.identity] {
              let key = Lemmings2PlayWindow.playlistProgressID(root: root)
              if l2Progress[key] == nil {
                let selections = run.entries.compactMap { entry -> Lemmings2PlayWindow.LevelSelection? in
                  guard case let .lemmings2(otherRoot, selection, _, _)? = self.levelBrowserRoutes[entry.identity],
                    Lemmings2PlayWindow.playlistProgressID(root: otherRoot) == key else { return nil }
                  return selection
                }
                l2Progress[key] = try Lemmings2PlayWindow.playlistProgress(root: root, startingAt: selections)
              }
            }
          }
          if reusesJourneySession {
            l2Progress.merge(store.activeRunL2Progress, uniquingKeysWith: { _, current in current })
          }
          try self.saveBeforeSessionChange()
          let journey = run.source == .playlist(LearningJourney.playlistID)
          self.prepareLibrary(preservingMusic: journey, resumeMusic: false,
            keepingJourneyMusic: journey && !hotSeat && self.soloJourneyMusic && self.sequencePlayingIdentity == nil)
          if reusesJourneySession || continuesSelectedSession {
            // Map and revisit actions retain this roster, turn and session identity.
          } else if hotSeat {
            arcade.prepareHotSeat()
            guard arcade.startNewHotSeat() else {
              self.playMusicForCurrentLevel()
              GameScreen.shared.message(L10n.text("Session not started"), detail: arcade.newSessionError ?? L10n.text("Choose at least two players for Hot Seat."))
              return
            }
          } else { arcade.endHotSeat() }
          do { try store.startRun(run, hotSeatID: arcade.hotSeatID, l2Progress: l2Progress, registering: playlist) }
          catch {
            if let originalHotSeatID { _ = arcade.resumeHotSeat(id: originalHotSeatID) }
            else { arcade.endHotSeat() }
            throw error
          }
          self.sequencePlaylistStore = store
          self.startActiveSequence()
        } catch {
          self.playMusicForCurrentLevel()
          GameScreen.shared.message(L10n.text("Session not started"), detail: error.localizedDescription)
        }
      }
    }
    if reusesJourneySession { begin(arcade.hotSeatIsActive, run); return }
    if continuesSelectedSession { begin(arcade.hotSeatIsActive, run); return }
    guard arcade.hotSeatIsActive || store.activeRun != nil else { begin(false, run); return }
    let page = GameMenuPage(title: L10n.text("Start a new session?"))
    page.setDetail(L10n.text("Your current session will stay saved."))
    let solo = page.addPrimaryAction(L10n.text("New solo")) { begin(false, newSession ?? run) }
    solo.frame = CGRect(x: 688, y: 466, width: 288, height: 48)
    let hotSeat = page.addSecondaryAction(L10n.text("New Hot Seat")) { begin(true, newSession ?? run) }
    page.controllerBackButton.frame = CGRect(x: 144, y: 466, width: 224, height: 48)
    hotSeat.frame = CGRect(x: 384, y: 466, width: 288, height: 48)
    hotSeat.isEnabled = arcade.records.profiles.count >= 2
    page.preferControllerControl(page.controllerBackButton)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: page.controllerBackButton)
  }

  private func saveBeforeSessionChange() throws {
    if forumDaily != nil { try saveForumDailyCheckpoint(); return }
    if let nativeL2Window { try nativeL2Window.saveBeforeSessionChange() }
    else if let nativeL3Window { try nativeL3Window.saveBeforeSessionChange() }
    else {
      saveRunCheckpoint(immediately: true)
      try recoveryStore.checkSaveSucceeded()
    }
  }

  private func sequenceRunMatches(
    _ runID: UUID,
    identity: LevelCatalogueIdentity
  ) -> Bool {
    guard sequencePlaylistStore?.activeRunHotSeatID == ArcadeStore.shared.hotSeatID,
          playlistStoreCache?.profileID == ArcadeStore.shared.records.activeProfileID,
          let store = sequencePlaylistStore,
          playlistStoreCache?.store === store,
          let run = store.activeRun else { return false }
    return run.id == runID && run.currentEntry.identity == identity
  }

  private func beginSequenceLaunch(
    runID: UUID?,
    identity: LevelCatalogueIdentity
  ) -> Bool {
    guard let runID else { return true }
    guard sequenceRunMatches(runID, identity: identity) else {
      playMusicForCurrentLevel()
      GameScreen.shared.message(
        L10n.text("Run not started"),
        detail: L10n.text("The player, Hot Seat session or saved run changed before the level loaded."))
      return false
    }
    sequenceLaunchRunID = runID
    refreshSequenceNavigationAvailability()
    return true
  }

  private func sequenceLaunchCanCommit(
    runID: UUID?,
    identity: LevelCatalogueIdentity
  ) -> Bool {
    guard let runID else { return true }
    guard sequenceLaunchRunID == runID,
          sequenceRunMatches(runID, identity: identity) else {
      clearSequenceLaunch(runID)
      playMusicForCurrentLevel()
      GameScreen.shared.message(
        L10n.text("Run not started"),
        detail: L10n.text("The player, Hot Seat session or saved run changed while the level was loading."))
      return false
    }
    return true
  }

  private func presentPlaylistLevelPicker(
    playlistID: UUID,
    replacing entryID: UUID?,
    editorPage: GameMenuPage
  ) {
    let page = GameMenuPage(
      title: entryID == nil ? "Add level" : "Replace level",
      subtitle: L10n.text("Choose a pack"))
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)
    let primary = page.addPrimaryAction(L10n.text("Browse levels")) { [weak self, weak carousel, weak editorPage] in
      guard let self, let editorPage, let selected = carousel?.selectedItem,
            let pack = self.levelCatalogue.packs.first(where: {
              self.browserPackKey($0) == selected.id
            }) else { return }
      self.ensureFanPacksResolved(
        forPackIDs: [pack.id],
        title: pack.name,
        reloadResolved: self.levelBrowserFanPacks[pack.id] != nil
      ) { [weak self, weak editorPage] _ in
        guard let self, let editorPage,
              let resolved = self.levelCatalogue.packs.first(where: {
                $0.engine == pack.engine && $0.id == pack.id
              }) else { return }
        self.presentPlaylistLevelChoice(
          pack: resolved,
          playlistID: playlistID,
          replacing: entryID,
          editorPage: editorPage)
      }
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak primary] item in
      self?.cancelPendingLevelPreparation()
      primary?.isEnabled = item.isAvailable
      primary?.needsDisplay = true
    }
    carousel.onStart = { [weak primary] _ in primary?.performClick(nil) }
    let items = levelCatalogue.packs.enumerated().map { index, pack in
      let fanURL = levelBrowserFanPacks[pack.id]
      let count = fanURL.flatMap { FanLevelLibrary.knownLevelCount(in: $0) }
        ?? pack.levels.count
      return LevelCoverFlowItem(
        id: browserPackKey(pack),
        title: pack.name,
        subtitle: pack.selectionSubtitle,
        detail: fanURL != nil && count == 0 ? L10n.text("Levels  \(index + 1)/\(levelCatalogue.packs.count)")
          : L10n.text("\(count) levels  \(index + 1)/\(levelCatalogue.packs.count)"),
        isAvailable: fanURL != nil || pack.levels.contains(where: \.isAvailable),
        artworkKey: pack.levels.lazy.compactMap {
          self.levelPreviewRequests[$0.identity]?.artworkKey
        }.first)
    }
    configureLevelPreviewLoader(carousel)
    carousel.configure(
      items: items,
      reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    GameScreen.shared.present(page, owner: window, focus: carousel)
  }

  private func presentPlaylistLevelChoice(
    pack: LevelCataloguePack,
    playlistID: UUID,
    replacing entryID: UUID?,
    editorPage: GameMenuPage
  ) {
    guard !pack.levels.isEmpty else {
      GameScreen.shared.message(pack.name, detail: L10n.text("This pack has no playable levels."))
      return
    }
    let page = GameMenuPage(
      title: pack.name,
      subtitle: entryID == nil ? "Add to playlist" : "Choose replacement")
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)
    let primary = page.addPrimaryAction(entryID == nil ? "Add" : "Replace") {
      [weak self, weak carousel, weak editorPage] in
      guard let self, let editorPage, let selected = carousel?.selectedItem,
            let identity = pack.levels.first(where: {
              $0.identity.levelID == selected.id
            })?.identity else { return }
      self.updatePlaylist(
        playlistID,
        replacing: entryID,
        with: identity,
        editorPage: editorPage)
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak primary] item in
      self?.cancelPendingLevelPreparation()
      primary?.isEnabled = item.isAvailable
      primary?.needsDisplay = true
    }
    carousel.onStart = { [weak primary] _ in primary?.performClick(nil) }
    let items = pack.levels.enumerated().map { index, entry in
      LevelCoverFlowItem(
        id: entry.identity.levelID,
        title: entry.levelName,
        subtitle: entry.identity.originLabel + " / " + entry.packName + " / " + entry.identity.engine.displayName,
        detail: L10n.text("Level \(entry.number)  \(index + 1)/\(pack.levels.count)"),
        artworkKey: levelPreviewRequests[entry.identity]?.artworkKey,
        availability: entry.availability)
    }
    configureLevelPreviewLoader(carousel)
    carousel.configure(
      items: items,
      reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    primary.isEnabled = carousel.selectedItem?.isAvailable == true
    GameScreen.shared.present(page, owner: window, focus: carousel)
  }

  private func updatePlaylist(
    _ playlistID: UUID,
    replacing entryID: UUID?,
    with identity: LevelCatalogueIdentity,
    editorPage: GameMenuPage,
    validatesFanSource: Bool = true
  ) {
    if validatesFanSource, levelBrowserFanPacks[identity.packID] != nil {
      ensureFanPacksResolved(
        forPackIDs: [identity.packID],
        title: L10n.text("Save playlist"),
        reloadResolved: true
      ) { [weak self, weak editorPage] failures in
        guard let self, let editorPage else { return }
        guard !failures.contains(identity.packID) else {
          GameScreen.shared.message(
            L10n.text("Playlist not changed"),
            detail: L10n.text("The fan level pack changed or could not be read."))
          return
        }
        self.updatePlaylist(
          playlistID,
          replacing: entryID,
          with: identity,
          editorPage: editorPage,
          validatesFanSource: false)
      }
      return
    }
    do {
      let store = try playlistStore()
      guard var playlist = store.playlist(id: playlistID) else {
        throw LevelPlaylistStore.Failure.missingPlaylist
      }
      let replacement = try playlistEntry(for: identity)
      if let entryID {
        guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
          throw LevelPlaylistStore.Failure.missingPlaylist
        }
        _ = try playlist.remove(
          id: entryID, updatedAt: playlistMutationDate(playlist))
        try playlist.add(
          replacement, at: index, updatedAt: playlistMutationDate(playlist))
        playlistEntrySelections[playlistID] = replacement.id
      } else {
        try playlist.add(replacement, updatedAt: playlistMutationDate(playlist))
        playlistEntrySelections[playlistID] = replacement.id
      }
      try store.update(playlist)
      GameScreen.shared.dismiss(editorPage)
      presentPlaylistEditor(id: playlistID)
    } catch LevelPlaylistError.duplicateEntry {
      GameScreen.shared.message(L10n.text("Already in playlist"), detail: L10n.text("Choose a different level."))
    } catch {
      GameScreen.shared.message(L10n.text("Playlist not changed"), detail: error.localizedDescription)
    }
  }

  private func presentRandomPlaylistPool() {
    let page = GameMenuPage(title: L10n.text("Random 10"), subtitle: L10n.text("Choose one level pack"))
    let carousel = LevelCoverFlowView(frame: page.body.bounds)
    carousel.autoresizingMask = [.width, .height]
    page.body.addSubview(carousel)
    let primary = page.addPrimaryAction(L10n.text("Create")) { [weak self, weak carousel, weak page] in
      guard let self, let page, let selected = carousel?.selectedItem,
            let pack = self.levelCatalogue.packs.first(where: {
              self.browserPackKey($0) == selected.id
            }) else { return }
      self.ensureFanPacksResolved(
        forPackIDs: [pack.id],
        title: pack.name,
        reloadResolved: self.levelBrowserFanPacks[pack.id] != nil
      ) { [weak self, weak page] _ in
        guard let self, let page,
              let resolved = self.levelCatalogue.packs.first(where: {
                $0.engine == pack.engine && $0.id == pack.id
              }) else { return }
        self.createRandomPlaylist(from: resolved, poolPage: page)
      }
    }
    primary.keyEquivalent = "\r"
    primary.keyEquivalentModifierMask = []
    page.preferControllerControl(primary)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    carousel.onSelectionChanged = { [weak self, weak primary] item in
      self?.cancelPendingLevelPreparation()
      primary?.isEnabled = item.isAvailable
      primary?.needsDisplay = true
    }
    carousel.onStart = { [weak primary] _ in primary?.performClick(nil) }
    let items = levelCatalogue.packs.enumerated().map { index, pack in
      let fanURL = levelBrowserFanPacks[pack.id]
      let count = fanURL.flatMap { FanLevelLibrary.knownLevelCount(in: $0) }
        ?? pack.availableLevelCount
      return LevelCoverFlowItem(
        id: browserPackKey(pack),
        title: pack.name,
        subtitle: pack.selectionSubtitle,
        detail: "\(count == 0 && fanURL != nil ? L10n.text("Levels") : L10n.text("\(count) eligible"))  \(index + 1)/\(levelCatalogue.packs.count)",
        isAvailable: fanURL != nil || count > 0,
        artworkKey: pack.levels.lazy.compactMap {
          self.levelPreviewRequests[$0.identity]?.artworkKey
        }.first)
    }
    configureLevelPreviewLoader(carousel)
    carousel.configure(
      items: items,
      reduceMotion: settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    GameScreen.shared.present(page, owner: window, focus: carousel)
  }

  private func createRandomPlaylist(
    from pack: LevelCataloguePack,
    poolPage: GameMenuPage
  ) {
    do {
      let store = try playlistStore()
      let candidates = try pack.levels.filter(\.isAvailable).map {
        try playlistEntry(for: $0.identity)
      }
      guard !candidates.isEmpty else { throw LevelPlaylistError.emptyPool }
      let playlist = try LevelPlaylist.randomTen(
        name: nextPlaylistName(prefix: L10n.text("Random 10"), store: store),
        candidates: candidates,
        seed: UInt64.random(in: UInt64.min...UInt64.max))
      try store.add(playlist)
      playlistLibrarySelection = "playlist:saved:\(playlist.id.uuidString)"
      GameScreen.shared.dismiss(poolPage)
      presentPlaylistEditor(id: playlist.id)
    } catch {
      GameScreen.shared.message(L10n.text("Random playlist not created"), detail: error.localizedDescription)
    }
  }

  private func ensureFanPacksResolved(
    for entries: [LevelPlaylistEntry],
    title: String,
    gameLaunch: Bool = false,
    completion: @escaping @MainActor (Set<String>) -> Void
  ) {
    let packIDs = Set(entries.map(\.identity.packID).filter {
      levelBrowserFanPacks[$0] != nil
    })
    ensureFanPacksResolved(
      forPackIDs: packIDs,
      title: title,
      reloadResolved: true,
      gameLaunch: gameLaunch,
      completion: completion)
  }

  private func invalidateResolvedFanPack(id: String) {
    guard let packIndex = levelCatalogue.packs.firstIndex(where: { $0.id == id }) else {
      return
    }
    let pack = levelCatalogue.packs[packIndex]
    for identity in pack.levels.map(\.identity) {
      levelBrowserRoutes[identity] = nil
      levelPreviewRequests[identity] = nil
    }
    levelBrowserFanEntries[id] = nil
    levelBrowserInvalidFanPacks.insert(id)
    if let url = levelBrowserFanPacks[id] {
      levelBrowserInvalidFanPackRevisions[id] = Self.fanPackFileRevision(url)
      FanLevelLibrary.Progress.removeCount(for: url)
    }
    var packs = levelCatalogue.packs
    packs[packIndex] = LevelCataloguePack(
      engine: pack.engine,
      id: pack.id,
      name: pack.name,
      status: pack.status,
      levels: [])
    levelCatalogue = LevelCatalogue(revision: levelCatalogue.revision, packs: packs)
    refreshOpenLevelPackBrowser()
  }

  private func cancelPlaylistFanLoading() {
    playlistFanLoadTask?.cancel()
    playlistFanDiscoveryTask?.cancel()
    playlistFanLoadTask = nil
    playlistFanDiscoveryTask = nil
  }

  private func ensureFanPacksResolved(
    forPackIDs packIDs: Set<String>,
    title: String,
    reloadResolved: Bool = false,
    gameLaunch: Bool = false,
    completion: @escaping @MainActor (Set<String>) -> Void
  ) {
    let requests = packIDs.sorted().compactMap { packID -> (String, URL)? in
      guard (reloadResolved
              || levelCatalogue.packs.first(where: { $0.id == packID })?.levels.isEmpty == true),
            let url = levelBrowserFanPacks[packID] else { return nil }
      return (packID, url)
    }
    guard !requests.isEmpty else {
      completion([])
      return
    }

    playlistFanLoadTask?.cancel()
    playlistFanDiscoveryTask?.cancel()
    let loading = GameScreen.shared.beginLoading(owner: window, gameLaunch: gameLaunch)
    let discoveryTask = Task.detached(priority: .userInitiated) {
      () -> ([LevelBrowserFanPackDiscovery], Set<String>) in
      var discoveries: [LevelBrowserFanPackDiscovery] = []
      var failures: Set<String> = []
      discoveries.reserveCapacity(requests.count)
      for (packID, url) in requests {
        guard !Task.isCancelled else { return (discoveries, failures) }
        guard let before = FanLevelLibrary.archiveFingerprint(url) else {
          failures.insert(packID)
          continue
        }
        let entries: [FanLevelLibrary.Entry]
        do {
          entries = try FanLevelLibrary.validatedPlayableEntries(in: url)
        } catch {
          failures.insert(packID)
          continue
        }
        guard !Task.isCancelled,
              let after = FanLevelLibrary.archiveFingerprint(url),
              before == after else {
          failures.insert(packID)
          continue
        }
        discoveries.append(LevelBrowserFanPackDiscovery(
          packID: packID,
          fingerprint: before,
          entries: entries))
      }
      return (discoveries, failures)
    }
    playlistFanDiscoveryTask = discoveryTask
    playlistFanLoadTask = Task { [weak self] in
      defer { GameScreen.shared.endLoading(loading) }
      let (discoveries, failures) = await discoveryTask.value
      guard !Task.isCancelled, let self,
            self.window.attachedSheet == nil else { return }
      self.playlistFanLoadTask = nil
      self.playlistFanDiscoveryTask = nil
      for packID in failures {
        self.invalidateResolvedFanPack(id: packID)
      }
      for discovery in discoveries {
        guard let pack = self.levelCatalogue.packs.first(where: {
          $0.id == discovery.packID
        }), let url = self.levelBrowserFanPacks[discovery.packID] else { continue }
        FanLevelLibrary.Progress.setCount(discovery.entries.count, for: url)
        _ = self.resolveBrowserPack(
          pack,
          discovery: LevelBrowserFanDiscovery(
            fingerprint: discovery.fingerprint,
            entries: discovery.entries))
      }
      if gameLaunch { GameScreen.shared.endLoading(loading) }
      completion(failures)
    }
  }

  private func prepareShuffleAllFanLevels() {
    let packIDs = Set(levelBrowserFanPacks.keys)
    guard !packIDs.isEmpty else {
      GameScreen.shared.message(L10n.text("Shuffle all"), detail: L10n.text("No fan level packs are available."))
      return
    }
    ensureFanPacksResolved(
      forPackIDs: packIDs,
      title: L10n.text("Shuffle all"),
      reloadResolved: true
    ) { [weak self] failures in
      guard let self else { return }
      guard failures.isEmpty else {
        let names = failures.compactMap { id in
          self.levelCatalogue.packs.first(where: { $0.id == id })?.name
        }.sorted().joined(separator: ", ")
        GameScreen.shared.message(
          L10n.text("Shuffle not started"),
          detail: L10n.text("Could not read every installed fan pack. Check \(names.isEmpty ? L10n.text("the unavailable packs") : names) and try again."))
        return
      }
      self.confirmShuffleAllFanLevels()
    }
  }

  private func confirmShuffleAllFanLevels() {
    do {
      let input = try shuffleAllRunInput()
      GameScreen.shared.confirm(
        L10n.text("Shuffle all"),
        detail: input.summary + ". Each level appears once before the run ends.",
        actionTitle: L10n.text("Start shuffle")) { [weak self] in
          self?.startConfirmedShuffleAllFanLevels(
            expectedPoolID: input.pool.id)
        }
    } catch {
      GameScreen.shared.message(L10n.text("Shuffle not started"), detail: error.localizedDescription)
    }
  }

  private func shuffleAllRunInput() throws -> (
    candidates: [LevelPlaylistEntry],
    pool: LevelPool,
    summary: String
  ) {
    var candidates: [LevelPlaylistEntry] = []
    for pack in levelCatalogue.packs where levelBrowserFanPacks[pack.id] != nil {
      for entry in pack.levels where entry.isAvailable {
        candidates.append(try playlistEntry(for: entry.identity))
      }
    }
    guard !candidates.isEmpty else { throw LevelPlaylistError.emptyPool }
    let signature = candidates.sorted {
      $0.identity.packID + "\u{0}" + $0.identity.levelID
        < $1.identity.packID + "\u{0}" + $1.identity.levelID
    }.map {
      $0.identity.packID + "\u{0}" + $0.identity.levelID + "\u{0}" + $0.sourceRevision
    }.joined(separator: "\u{1f}")
    let poolID = "fan-all:" + ArcadeStore.fingerprint(Data(signature.utf8))
    let packCount = Set(candidates.map(\.identity.packID)).count
    let summary = L10n.text("All eligible fan levels - \(L10n.plural("count.levels", count: candidates.count, one: "%ld level", other: "%ld levels")) from \(L10n.plural("count.packs", count: packCount, one: "%ld pack", other: "%ld packs"))")
    return (candidates, try LevelPool(id: poolID, summary: summary), summary)
  }

  private func startConfirmedShuffleAllFanLevels(expectedPoolID: String) {
    let packIDs = Set(levelBrowserFanPacks.keys)
    guard !packIDs.isEmpty else {
      GameScreen.shared.message(L10n.text("Shuffle not started"), detail: L10n.text("No fan level packs are available."))
      return
    }
    ensureFanPacksResolved(
      forPackIDs: packIDs,
      title: L10n.text("Shuffle all"),
      reloadResolved: true
    ) { [weak self] failures in
      guard let self else { return }
      guard failures.isEmpty else {
        GameScreen.shared.message(
          L10n.text("Shuffle not started"),
          detail: L10n.text("A fan level pack changed or could not be read."))
        return
      }
      do {
        let input = try self.shuffleAllRunInput()
        guard input.pool.id == expectedPoolID else {
          self.confirmShuffleAllFanLevels()
          return
        }
        let run = try LevelSequenceRun.fullShuffle(
          from: input.candidates,
          pool: input.pool,
          seed: UInt64.random(in: UInt64.min...UInt64.max))
        self.installActiveSequence(run, in: try self.playlistStore())
      } catch {
        GameScreen.shared.message(L10n.text("Shuffle not started"), detail: error.localizedDescription)
      }
    }
  }

  private func resumeHomeSequence(journeyOnly: Bool = false) {
    guard allowNavigationAwayFromSequence() else { return }
    let store: LevelPlaylistStore
    let run: LevelSequenceRun
    do {
      store = try playlistStore()
      guard let saved = journeyOnly ? store.resumableLearningJourney(hotSeatID: ArcadeStore.shared.hotSeatID)
        : store.resumableRun(hotSeatID: ArcadeStore.shared.hotSeatID) else { return }
      if store.activeRun?.id != saved.run.id { try store.resumeRun(id: saved.run.id) }
      run = saved.run
    } catch {
      GameScreen.shared.message(L10n.text("Run unavailable"), detail: error.localizedDescription)
      return
    }
    let owner = ArcadeStore.shared.records.activeProfileID
    let hotSeat = ArcadeStore.shared.hotSeatID
    if let prepared = currentPreparedDiscovery {
      rebuildLevelCatalogue(prepared)
      startActiveSequence()
      return
    }
    let discoveryTask = levelBrowserWarmTask.flatMap { $0.isCancelled ? nil : $0 } ?? makeLevelBrowserDiscoveryTask()
    levelBrowserDiscoveryTask = discoveryTask
    let loading = GameScreen.shared.beginLoading(owner: window, gameLaunch: true)
    levelBrowserLoadTask = Task { [weak self] in
      defer { GameScreen.shared.endLoading(loading) }
      let result = await discoveryTask.value
      guard !Task.isCancelled, let self, self.levelBrowserDiscoveryTask == discoveryTask else { return }
      self.levelBrowserLoadTask = nil
      self.levelBrowserDiscoveryTask = nil
      guard let discovery = result, self.playlistStoreCache?.store === store,
        ArcadeStore.shared.records.activeProfileID == owner, ArcadeStore.shared.hotSeatID == hotSeat,
        store.activeRun?.id == run.id, store.activeRun?.currentEntry.identity == run.currentEntry.identity else { return }
      self.rebuildLevelCatalogue(discovery)
      GameScreen.shared.endLoading(loading)
      self.startActiveSequence()
    }
  }

  private func startActiveSequence() {
    do {
      let store = try playlistStore()
      guard let run = store.activeRun else {
        playMusicForCurrentLevel()
        return
      }
      let owner = ArcadeStore.shared.records.activeProfileID
      let hotSeat = ArcadeStore.shared.hotSeatID
      ensureFanPacksResolved(for: [run.currentEntry], title: L10n.text("Resume session"), gameLaunch: true) { [weak self] _ in
        guard let self, self.playlistStoreCache?.store === store,
              ArcadeStore.shared.records.activeProfileID == owner,
              ArcadeStore.shared.hotSeatID == hotSeat,
              store.activeRun?.id == run.id,
              store.activeRun?.currentEntry.identity == run.currentEntry.identity else { return }
        self.startResolvedActiveSequence()
      }
    } catch {
      playMusicForCurrentLevel()
      GameScreen.shared.message(L10n.text("Run unavailable"), detail: error.localizedDescription)
    }
  }

  private func startResolvedActiveSequence() {
    do {
      let store = try playlistStore()
      guard let run = store.activeRun else {
        playMusicForCurrentLevel()
        return
      }
      if store.activeRunHotSeatID != ArcadeStore.shared.hotSeatID {
        resumeSequenceSession(runID: run.id, hotSeatID: store.activeRunHotSeatID, store: store)
        return
      }
      switch playlistResolution(for: run.currentEntry) {
      case .available, .locked:
        sequencePlaylistStore = store
        let checkpoint = try sequenceCheckpoint(for: run, hotSeatID: store.activeRunHotSeatID)
        if let checkpoint, let seat = store.activeRunHotSeatID,
           seat == ArcadeStore.shared.hotSeatID, checkpoint.profileID != ArcadeStore.shared.playingProfileID,
           !ArcadeStore.shared.restoreSessionTurn(checkpoint.profileID) {
          throw LevelPlaylistStore.Failure.invalidDocument
        }
        startBrowserLevel(run.currentEntry.identity, sequenceRunID: run.id, recovery: checkpoint)
      case .unavailable:
        playMusicForCurrentLevel()
        presentInvalidSequenceEntry(run, reason: L10n.text("is not available"))
      case .changed:
        playMusicForCurrentLevel()
        presentInvalidSequenceEntry(run, reason: L10n.text("changed after this run was created"))
      case .missing:
        playMusicForCurrentLevel()
        presentInvalidSequenceEntry(run, reason: L10n.text("is missing"))
      }
    } catch {
      playMusicForCurrentLevel()
      GameScreen.shared.message(L10n.text("Run unavailable"), detail: error.localizedDescription)
    }
  }

  private func sequenceCheckpoint(for run: LevelSequenceRun, hotSeatID: String?) throws -> RunRecovery? {
    let arcade = ArcadeStore.shared
    let owner = arcade.playingProfileID
    let owners = hotSeatID != nil && hotSeatID == arcade.hotSeatID
      && (run.source == .playlist(LearningJourney.playlistID) || run.source == .easyPuzzles)
      ? Set(arcade.sessionProfiles.map(\.id)) : [owner]
    return try recoveryStore.latest(profileIDs: owners, hotSeatID: hotSeatID,
      sequence: SequenceRunRecovery(runID: run.id, entry: run.currentEntry))
  }

  private func restoreSequenceCheckpoint(_ checkpoint: RunRecovery?) {
    guard let checkpoint else { return }
    do {
      _ = try checkpoint.validated()
      guard checkpoint.sequence == arcadeSequenceRecovery,
        checkpoint.profileID == arcadeProfileID, checkpoint.hotSeatID == arcadeHotSeatID,
        checkpoint.levelFingerprint == arcadeLevel?.conditions?.levelFingerprint else {
        throw RunRecoveryError.differentGame
      }
      restoringCheckpoint = true
      defer { restoringCheckpoint = false }
      if phase == .briefing {
        if fanPlaying { _ = advanceFanPlay() } else { advancePhase() }
      }
      if let classic = session as? ClassicSession { try classic.restore(checkpoint) }
      else if let neo = session as? NeoLemmixSession { try neo.restore(checkpoint) }
      else { throw RunRecoveryError.invalid }
      arcadeRunID = checkpoint.runID
      try ExtraSkillMac.restore(checkpoint, level: arcadeBaseLevel)
      runMovie.discard()
      PrecisionZoomController.shared.start(attemptID: arcadeRunID, profileID: arcadeProfileID)
      syncPrecisionZoom()
      panel.selectedSkillIndex = checkpoint.selectedSkill
      if let session {
        playfield.viewport.scrollX = max(0, min(checkpoint.scrollX, Double(session.levelWidth)))
        playfield.viewport.scrollY = max(0, min(checkpoint.scrollY, Double(session.levelHeight)))
      }
      playfield.startCountdown.cancel()
      isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
      lastCheckpointTime = 0
      applyUserMusicPause(); effects.silence()
      syncPanelViewport(); updateStatus()
      playfield.needsDisplay = true; panel.needsDisplay = true
    } catch {
      sequenceRecoveryFailed = true
      isPaused = true; panel.isPaused = true; playfield.startCountdown.cancel()
      GameScreen.shared.message(L10n.text("Cannot restore run"), detail: error.localizedDescription)
    }
  }

  private func resumeSequenceSession(runID: UUID, hotSeatID: String?, store: LevelPlaylistStore) {
    guard let target = store.resumableRun(id: runID), target.hotSeatID == hotSeatID else {
      GameScreen.shared.message(L10n.text("Session not resumed"), detail: L10n.text("The saved session changed. Choose it again."))
      return
    }
    let arcade = ArcadeStore.shared
    let owner = arcade.records.activeProfileID
    let previousSession = arcade.hotSeatID
    GameScreen.shared.confirm(L10n.text("Resume session?"), detail: L10n.text("Your current session will stay saved."),
      actionTitle: hotSeatID == nil ? "Resume solo" : "Resume Hot Seat", owner: window) { [weak self] in
        guard let self, ArcadeStore.shared === arcade, arcade.records.activeProfileID == owner,
              arcade.hotSeatID == previousSession, self.playlistStoreCache?.store === store,
              let current = store.resumableRun(id: runID), current.hotSeatID == hotSeatID else { return }
        do {
          try self.saveBeforeSessionChange()
          self.prepareLibrary(preservingMusic: true)
          if let hotSeatID {
            guard arcade.resumeHotSeat(id: hotSeatID) else {
              self.playMusicForCurrentLevel()
              GameScreen.shared.message(L10n.text("Session not resumed"), detail: L10n.text("The saved Hot Seat or one of its players is no longer available."))
              return
            }
          } else { arcade.endHotSeat() }
          do {
            if store.activeRun?.id != runID { try store.resumeRun(id: runID) }
          } catch {
            if let previousSession { _ = arcade.resumeHotSeat(id: previousSession) }
            else { arcade.endHotSeat() }
            throw error
          }
          self.sequencePlaylistStore = store
          self.startActiveSequence()
        } catch {
          self.playMusicForCurrentLevel()
          GameScreen.shared.message(L10n.text("Session not resumed"), detail: error.localizedDescription)
        }
      }
  }

  private func presentInvalidSequenceEntry(_ run: LevelSequenceRun, reason: String) {
    GameScreen.shared.confirm(
      L10n.text("Run paused"),
      detail: L10n.text("\(run.currentEntry.levelNameSnapshot) \(reason). No replacement was chosen."),
      actionTitle: L10n.text("Discard run")) { [weak self] in
        guard let self else { return }
        do {
          try self.playlistStore().setActiveRun(nil)
          self.setSequencePlayingIdentity(nil)
          self.presentPlaylistLibrary()
        } catch {
          GameScreen.shared.message(L10n.text("Run not discarded"), detail: error.localizedDescription)
        }
      }
  }

  private func recordSequenceWin(completed identity: LevelCatalogueIdentity, runID: UUID, won: Bool) {
    guard won, let store = sequencePlaylistStore, let source = store.activeRun?.source,
      source == .playlist(LearningJourney.playlistID) || source == .easyPuzzles else { return }
    do { try store.recordLearningWin(runID: runID, level: identity); try saveCloudLearning(store) }
    catch { setStatus(L10n.text("Could not save completed lesson: \(error.localizedDescription)")) }
  }

  @discardableResult
  private func continueActiveSequence(
    completed identity: LevelCatalogueIdentity,
    runID: UUID
  ) -> Bool {
    do {
      let store = try sequencePlaylistStore ?? playlistStore()
      guard let run = store.activeRun,
            run.id == runID,
            run.currentEntry.identity == identity else { return false }
      let learning = run.source == .playlist(LearningJourney.playlistID)
      if run.source == .easyPuzzles {
        if EasyPuzzleCatalogue.isJourneyBreak(run) {
          try finishJourneyBreak(run, in: store, won: true, resume: true)
          return true
        }
        try store.recordLearningWin(runID: runID, level: identity)
        try saveCloudLearning(store)
        if !EasyPuzzleCatalogue.canContinue(run, wins: store.learningProgress(hotSeatID: store.activeRunHotSeatID).completed) {
          try finishEasyPuzzles(store)
          return true
        }
      }
      let advanced = try (learning ? store.advanceLearningJourney(runID: runID, won: true) : store.advanceActiveRun())
      if learning { try saveCloudLearning(store) }
      if advanced, store.activeRun != nil {
        // Keep the completed level visible while the next level prepares.
        // The commit path retires the previous engine once its replacement is ready.
        sequencePlaylistStore = store
        // The next fan pack may still be unopened. Resolve it through the same
        // guarded path as Resume before looking up its catalogue route.
        startActiveSequence()
      } else {
        try store.setActiveRun(nil)
        returnToLibrary()
        if learning { presentLearningJourney(); return true }
        presentPlaylistLibrary()
        GameScreen.shared.message(
          L10n.text("Run complete"),
          detail: L10n.text("Finished \(L10n.plural("count.levels", count: run.entries.count, one: "%ld level", other: "%ld levels")) from \(run.pool.summary)."))
      }
      return true
    } catch {
      GameScreen.shared.message(L10n.text("Run could not continue"), detail: error.localizedDescription)
      return true
    }
  }

  private func continuePlayingSequenceIfNeeded() -> Bool {
    guard let identity = sequencePlayingIdentity,
          let run = sequencePlaylistStore?.activeRun,
          session?.didWin == true else { return false }
    return continueActiveSequence(completed: identity, runID: run.id)
  }

  nonisolated private static func prepareClassicBrowserLevel(
    directory: URL,
    dataSet: ClassicDataSet,
    levelIndex: Int,
    expectedFingerprint: String?
  ) -> LevelBrowserClassicPreparation {
    do {
      try Task.checkCancellation()
      if let expectedFingerprint,
         FanLevelLibrary.classicSourceRevision(for: dataSet.title, root: directory) != expectedFingerprint {
        return .failed(L10n.text("The imported game data changed. Open Level Select and choose the level again."))
      }
      guard dataSet.campaign.levels.indices.contains(levelIndex) else {
        return .failed(L10n.text("The selected level is no longer available."))
      }
      let campaignLevel = dataSet.campaign.levels[levelIndex]
      let prepared: PreparedClassicArtwork
      if dataSet.title == .ohYesMoreLemmings {
        prepared = try readPortArtwork(
          campaignLevel, dataSet: dataSet, portsRoot: directory)
      } else {
        prepared = try readClassicArtwork(
          directory: directory,
          styles: dataSet.groundStyles,
          specialIndices: dataSet.specialIndices)
      }
      try Task.checkCancellation()
      guard let ground = prepared.grounds[campaignLevel.level.groundStyle] else {
        return .failed(L10n.text("Level unavailable"))
      }
      let rendered = try ClassicLevelRenderer.render(
        campaignLevel.level,
        groundSet: ground,
        specialGraphic: prepared.specials[campaignLevel.level.specialStyle])
      if let assets = prepared.assets {
        _ = try ClassicDOSSimulation(
          level: campaignLevel.level, renderedLevel: rendered, mainDATAssets: assets,
          mechanics: ClassicDOSMechanics(title: dataSet.title, rank: campaignLevel.rank))
      } else {
        _ = try ClassicDOSSimulation(
          level: campaignLevel.level, renderedLevel: rendered,
          mechanics: ClassicDOSMechanics(title: dataSet.title, rank: campaignLevel.rank))
      }
      try Task.checkCancellation()
      if let expectedFingerprint,
         FanLevelLibrary.classicSourceRevision(for: dataSet.title, root: directory) != expectedFingerprint {
        return .failed(L10n.text("The imported game data changed. Open Level Select and choose the level again."))
      }
      return .ready(prepared)
    } catch is CancellationError {
      return .failed(L10n.text("The level load was cancelled."))
    } catch {
      return .failed(L10n.text("The selected game data could not load: \(error)"))
    }
  }

  nonisolated private static func prepareFanBrowserLevel(
    pack: URL,
    entry: FanLevelLibrary.Entry,
    packName: String,
    expectedFingerprint: String,
    portsRoot: URL,
    ownedClassicRoots: [URL] = []
  ) -> LevelBrowserFanPreparation {
    do {
      try Task.checkCancellation()
      guard FanLevelLibrary.archiveMatches(pack, fingerprint: expectedFingerprint) else {
        return .failed(L10n.text("The selected archive changed. Open Level Select and choose the level again."))
      }
      let (level, styleName) = try FanLevelLibrary.level(entry, in: pack)
      let ground = try FanLevelLibrary.groundSet(
        for: level,
        styleName: styleName,
        portsRoot: portsRoot,
        pack: pack,
        entry: entry,
        ownedClassicRoots: ownedClassicRoots)
      let special = try FanLevelLibrary.specialGraphic(
        for: level, entry: entry, pack: pack, portsRoot: portsRoot,
        ownedClassicRoots: ownedClassicRoots)
      let assets = try FanLevelLibrary.mainDATAssets(portsRoot: portsRoot, ownedClassicRoots: ownedClassicRoots)
      let rendered = try ClassicLevelRenderer.render(
        level, groundSet: ground, specialGraphic: special,
        objectSemantics: .forFanLevel(level, groundSet: ground))
      _ = try ClassicDOSSimulation(
        level: level,
        renderedLevel: rendered,
        mainDATAssets: assets,
        mechanics: FanLevelLibrary.mechanics(for: pack, entry: entry))
      try Task.checkCancellation()
      guard FanLevelLibrary.archiveMatches(pack, fingerprint: expectedFingerprint) else {
        return .failed(L10n.text("The selected archive changed. Open Level Select and choose the level again."))
      }
      return .ready(PreparedFanLevel(
        level: level, ground: ground, special: special, assets: assets))
    } catch is CancellationError {
      return .failed(L10n.text("The level load was cancelled."))
    } catch FanLevelError.missingStyle {
      return .failed(L10n.text("Level unavailable"))
    } catch {
      return .failed(L10n.text("The selected fan level could not load: \(error)"))
    }
  }

  private func beginBackgroundLevelLaunch() -> UUID {
    levelBrowserLaunchTask?.cancel()
    levelBrowserLaunchTask = nil
    let launchID = GameScreen.shared.beginLoading(owner: window, gameLaunch: true)
    levelBrowserLaunchID = launchID
    return launchID
  }

  private func startInsightsLevel(_ target: TelemetryLevelTarget) {
    guard allowNavigationAwayFromSequence() else { return }
    cancelPendingLevelPreparation()
    let discoveryTask = makeLevelBrowserDiscoveryTask()
    levelBrowserDiscoveryTask = discoveryTask
    let loading = GameScreen.shared.beginLoading(owner: window, gameLaunch: true)
    levelBrowserLoadTask = Task { [weak self] in
      defer { GameScreen.shared.endLoading(loading) }
      guard let discovery = await discoveryTask.value, !Task.isCancelled, let self else { return }
      levelBrowserLoadTask = nil
      levelBrowserDiscoveryTask = nil
      rebuildLevelCatalogue(discovery)
      let matches = levelBrowserRoutes.filter { _, route in
        switch (target, route) {
        case let (.classic(title, index), .classic(_, dataSet, levelIndex, fingerprint, _)):
          return dataSet.title == title && levelIndex == index && fingerprint == nil
        case let (.lemmings2(tribe, index), .lemmings2(_, selection, _, _)):
          return selection.tribe == tribe && selection.level == index
        case let (.lemmings3(tribe, index), .lemmings3(_, selection, _, _)):
          return selection.tribe.rawValue - 1 == tribe && selection.level == index
        default: return false
        }
      }
      guard matches.count == 1, let identity = matches.first?.key else {
        GameScreen.shared.message(L10n.text("Level unavailable"),
          detail: L10n.text("Install the official game data for this level, then try again."))
        return
      }
      GameScreen.shared.endLoading(loading)
      startBrowserLevel(identity)
    }
  }

  private func previewRecovery(for identity: LevelCatalogueIdentity) -> RunRecovery? {
    let saved = browserResume?.identity == identity ? browserResume?.checkpoint : menuRecovery
    guard let saved, saved.sequence == nil, saved.fullQuest != true,
      saved.profileID == ArcadeStore.shared.playingProfileID, saved.hotSeatID == ArcadeStore.shared.hotSeatID,
      let route = levelBrowserRoutes[identity] else { return nil }
    let matches: Bool
    switch route {
    case let .classic(directory, set, index, _, _):
      matches = saved.dataSetID == dataSetID((set, directory)) && saved.levelIndex == index
    case let .fan(pack, entry, _):
      guard let fan = saved.fan, fan.queue.indices.contains(fan.index) else { return nil }
      let selected = fan.queue[fan.index]
      matches = saved.sourcePath == pack.path && selected.file == entry.file && selected.section == entry.section
    case let .neolemmix(level, _, packID, _, _, _):
      matches = saved.neo != nil && saved.neoPackID == packID && saved.neoLevelID == level.levelID
    case let .lemmings2(root, selection, _, _):
      matches = saved.sourcePath == root.path && saved.l2?.practice == nil && saved.l2?.progress.tribe == selection.tribe
        && saved.l2?.progress.level == selection.level
    case let .lemmings3(root, selection, _, _):
      matches = saved.sourcePath == root.path && saved.l3?.progress.tribe == selection.tribe
        && saved.l3?.progress.index == selection.level
    }
    return matches ? saved : nil
  }

  private func browserRecordAddress(for identity: LevelCatalogueIdentity)
    -> (gameID: String, packID: String, levelID: String, source: String)? {
    guard let route = levelBrowserRoutes[identity] else { return nil }
    let gameID: String, packID: String, levelID: String, source: String
    switch route {
    case let .classic(directory, set, index, _, _):
      gameID = set.title?.rawValue ?? "lemmings"
      packID = dataSetID((set, directory))
      levelID = "level-\(index)"
      source = set.campaign.levels[index].rank + " / " + String(set.campaign.levels[index].number)
    case let .fan(archive, item, _):
      gameID = "fan"; packID = archive.lastPathComponent
      levelID = item.file + ":" + (item.section.map(String.init) ?? "whole-file")
      source = archive.lastPathComponent + " / " + item.file
    case let .neolemmix(level, _, pack, _, _, _):
      gameID = "neolemmix"; packID = pack; levelID = level.levelID; source = level.url.lastPathComponent
    case let .lemmings2(_, selection, _, _):
      gameID = "lemmings2"; packID = "tribes"; levelID = "\(selection.tribe):\(selection.level)"
      source = Lemmings2Campaign.tribeNames[selection.tribe]
    case let .lemmings3(_, selection, _, _):
      gameID = "lemmings3"; packID = "chronicles"; levelID = String(selection.tribe.firstLevel + selection.level)
      source = selection.tribe.title
    }
    return (gameID, packID, levelID, source)
  }

  private func presentPreviewDetails(_ identity: LevelCatalogueIdentity) {
    guard let entry = levelCatalogue.resolve(identity), let address = browserRecordAddress(for: identity) else { return }
    let store = ArcadeStore.shared
    let runs = store.records.runs.filter { run in
      guard let c = run.level.conditions else { return false }
      return run.profileID == store.playingProfileID && c.gameID == address.gameID
        && c.packID == address.packID && c.levelID == address.levelID
    }
    let page = GameMenuPage(title: entry.levelName, subtitle: entry.packName)
    let origin = [identity.originLabel, identity.engine.displayName, address.source].filter { !$0.isEmpty }.joined(separator: " / ")
    page.setDetail(runs.isEmpty ? origin + "\n" + L10n.text("No records") : origin)
    if let run = runs.last {
      page.addSecondaryAction(L10n.text("Records")) { [weak self] in
        ArcadeWindow.shared.showRecords(level: run.level, owner: self?.window, levels: [run.level], assisted: run.assisted)
      }
    }
    if let movie = runs.reversed().lazy.compactMap({ store.replayURL(attemptID: $0.id) }).first {
      page.addSecondaryAction(L10n.text("Replay")) { ReplayMovieWindow.shared.open(movie, title: entry.levelName, save: false) }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window)
  }

  private func startBrowserLevel(
    _ identity: LevelCatalogueIdentity,
    sequenceRunID: UUID? = nil,
    recovery suppliedRecovery: RunRecovery? = nil
  ) {
    guard forumDaily == nil else { return }
    let saved = sequenceRunID == nil ? previewRecovery(for: identity) : nil
    let recovery = suppliedRecovery ?? saved
    if let sequenceRunID {
      let sequenceStore = sequencePlaylistStore ?? (try? playlistStore())
      guard let run = sequenceStore?.activeRun,
            run.id == sequenceRunID,
            run.currentEntry.identity == identity else {
        playMusicForCurrentLevel()
        GameScreen.shared.message(
          L10n.text("Run unavailable"),
          detail: L10n.text("The saved sequence changed before this level started."))
        return
      }
    }
    guard let entry = levelCatalogue.resolve(identity),
          let route = levelBrowserRoutes[identity] else {
      playMusicForCurrentLevel()
      GameScreen.shared.message(L10n.text("Level unavailable"), detail: L10n.text("The selected catalogue entry changed. Open Level Select and choose it again."))
      return
    }
    // A saved sequence was admitted before its new session received a fresh campaign namespace.
    let canStart = entry.isAvailable || (sequenceRunID != nil && entry.availability == .locked) || {
      guard settings.unlockAllClassicLevels,
            case .classic = route else { return false }
      return true
    }()
    guard canStart else {
      playMusicForCurrentLevel()
      GameScreen.shared.message(entry.levelName, detail: entry.availability == .locked
        ? L10n.text("Complete the preceding level or choose an available level.")
        : L10n.text("Level unavailable"))
      return
    }
    switch route {
    case let .classic(
      dataSetDirectory, browserDataSet, levelIndex, _, sourceRevision):
      guard sequenceRunID != nil || settings.unlockAllClassicLevels
              || classicBrowserLevelIsUnlocked(
                dataSet: browserDataSet,
                directory: dataSetDirectory,
                levelIndex: levelIndex) else {
        playMusicForCurrentLevel()
        GameScreen.shared.message(entry.levelName,
          detail: L10n.text("Complete the preceding level, or enable Unlock all Classic levels in Settings."))
        return
      }
      guard let dataSetIndex = dataSets.firstIndex(where: {
              $0.directory.standardizedFileURL == dataSetDirectory.standardizedFileURL
            }),
            browserDataSet.campaign.levels.indices.contains(levelIndex) else {
        playMusicForCurrentLevel()
        GameScreen.shared.message(entry.levelName, detail: L10n.text("The selected game data is no longer available."))
        return
      }
      guard beginSequenceLaunch(runID: sequenceRunID, identity: identity) else { return }
      if GameAssetCache<String>.bundledKey(dataSetDirectory) != nil,
         loadedArtworkDirectory?.standardizedFileURL == dataSetDirectory.standardizedFileURL,
         FanLevelLibrary.classicSourceRevision(
           for: browserDataSet.title, root: dataSetDirectory) == sourceRevision,
         let assets {
        let prepared = PreparedClassicArtwork(grounds: grounds, specials: specials, assets: assets,
          directory: dataSetDirectory, portArtworkFamily: portArtworkFamily)
        commitClassicBrowserLevel(identity: identity, entry: entry, dataSetDirectory: dataSetDirectory,
          browserDataSet: browserDataSet, dataSetIndex: dataSetIndex, levelIndex: levelIndex,
          preparedArtwork: prepared, sequenceRunID: sequenceRunID, recovery: recovery)
        return
      }
      let launchID = beginBackgroundLevelLaunch()
      levelBrowserLaunchTask = Task.detached(priority: .userInitiated) { [weak self] in
        let preparation = Self.prepareClassicBrowserLevel(
          directory: dataSetDirectory,
          dataSet: browserDataSet,
          levelIndex: levelIndex,
          expectedFingerprint: sourceRevision)
        guard !Task.isCancelled else { return }
        await MainActor.run { [weak self] in
          guard let self, self.levelBrowserLaunchID == launchID,
                self.window.attachedSheet == nil else { return }
          self.levelBrowserLaunchTask = nil
          self.levelBrowserLaunchID = nil
          GameScreen.shared.endLoading(launchID)
          switch preparation {
          case let .failed(message):
            self.clearSequenceLaunch(sequenceRunID)
            self.playMusicForCurrentLevel()
            GameScreen.shared.message(entry.levelName, detail: message)
          case let .ready(prepared):
            self.commitClassicBrowserLevel(
              identity: identity,
              entry: entry,
              dataSetDirectory: dataSetDirectory,
              browserDataSet: browserDataSet,
              dataSetIndex: dataSetIndex,
              levelIndex: levelIndex,
              preparedArtwork: prepared,
              sequenceRunID: sequenceRunID,
              recovery: recovery)
          }
        }
      }
    case let .fan(pack, fanEntry, archiveFingerprint):
      if sequenceRunID == nil, let recovery {
        restoreRun(recovery, fromBrowser: identity)
        return
      }
      guard let portsRoot = GameResources.resourceURL?.appendingPathComponent("Ports") else {
        playMusicForCurrentLevel()
        GameScreen.shared.message(entry.levelName,
          detail: L10n.text("The Classic graphics library is not available."))
        return
      }
      guard beginSequenceLaunch(runID: sequenceRunID, identity: identity) else { return }
      let launchID = beginBackgroundLevelLaunch()
      levelBrowserLaunchTask = Task.detached(priority: .userInitiated) { [weak self] in
        let preparation = Self.prepareFanBrowserLevel(
          pack: pack,
          entry: fanEntry,
          packName: entry.packName,
          expectedFingerprint: archiveFingerprint,
          portsRoot: portsRoot,
          ownedClassicRoots: AppDistribution.ownedDirectories(for: .classic))
        guard !Task.isCancelled else { return }
        await MainActor.run { [weak self] in
          guard let self, self.levelBrowserLaunchID == launchID,
                self.window.attachedSheet == nil else { return }
          self.levelBrowserLaunchTask = nil
          self.levelBrowserLaunchID = nil
          GameScreen.shared.endLoading(launchID)
          switch preparation {
          case let .failed(message):
            self.clearSequenceLaunch(sequenceRunID)
            self.playMusicForCurrentLevel()
            GameScreen.shared.message(entry.levelName, detail: message)
          case let .ready(prepared):
            self.commitFanBrowserLevel(
              identity: identity,
              entry: entry,
              pack: pack,
              fanEntry: fanEntry,
              archiveFingerprint: archiveFingerprint,
              prepared: prepared,
              sequenceRunID: sequenceRunID,
              recovery: recovery)
          }
        }
      }
    case let .neolemmix(level, packRoot, packID, packName, _, neoStyles):
      guard let neoStyles else {
        playMusicForCurrentLevel()
        GameScreen.shared.message(entry.levelName, detail: L10n.text("Level unavailable"))
        return
      }
      guard beginSequenceLaunch(runID: sequenceRunID, identity: identity) else { return }
      let currentPack = try? NeoLemmixPackLibrary.discover(in: packRoot).first
      guard currentPack?.id == packID,
            currentPack?.levels.contains(where: {
              $0.levelID == level.levelID && $0.sourceRevision == level.sourceRevision
            }) == true else {
        clearSequenceLaunch(sequenceRunID)
        playMusicForCurrentLevel()
        GameScreen.shared.message(
          entry.levelName,
          detail: L10n.text("The NeoLemmix pack changed. Open Level Select and choose the level again."))
        return
      }
      guard sequenceLaunchCanCommit(runID: sequenceRunID, identity: identity) else { return }
      saveRunCheckpoint(immediately: true, waitForDisk: false)
      if loadNxlv(
        level.url,
        stylesDirectory: neoStyles,
        catalogueIdentity: identity,
        packName: packName,
        sequenceIdentity: sequenceRunID == nil ? nil : identity,
        expectedSourceRevision: level.sourceRevision) {
        if let sequenceRunID {
          setSequencePlayingIdentity(identity)
          clearSequenceLaunch(sequenceRunID)
          restoreSequenceCheckpoint(recovery)
          presentSequenceHandover()
        } else {
          setSequencePlayingIdentity(nil)
          sequencePlaylistStore = nil
          restoreSequenceCheckpoint(recovery)
        }
        browserPlayingFingerprint = arcadeLevel?.conditions?.levelFingerprint
        launchMode = .singleTitle
      } else {
        clearSequenceLaunch(sequenceRunID)
        playMusicForCurrentLevel()
      }
    case let .lemmings2(root, selection, expectedLevelID, sourceRevision):
      guard beginSequenceLaunch(runID: sequenceRunID, identity: identity) else { return }
      saveRunCheckpoint(immediately: true)
      if openNativeL2(
        root,
        recovery: recovery,
        selection: selection,
        expectedLevelID: expectedLevelID,
        expectedSourceRevision: sourceRevision,
        sequenceRunID: sequenceRunID,
        sequenceIdentity: sequenceRunID == nil ? nil : identity) {
        browserPlayingIdentity = identity; browserResume = nil
        browserPlayingFingerprint = nativeL2Window?.currentLevelFingerprint ?? nativeL3Window?.currentLevelFingerprint
        if sequenceRunID == nil {
          setSequencePlayingIdentity(nil)
          sequencePlaylistStore = nil
        } else {
          clearSequenceLaunch(sequenceRunID)
          presentSequenceHandover()
        }
        launchMode = .singleTitle
      } else {
        clearSequenceLaunch(sequenceRunID)
        playMusicForCurrentLevel()
      }
    case let .lemmings3(root, selection, expectedLevelID, sourceRevision):
      guard beginSequenceLaunch(runID: sequenceRunID, identity: identity) else { return }
      saveRunCheckpoint(immediately: true)
      if openNativeL3(
        root,
        recovery: recovery,
        selection: selection,
        expectedLevelID: expectedLevelID,
        expectedSourceRevision: sourceRevision,
        sequenceRunID: sequenceRunID,
        sequenceIdentity: sequenceRunID == nil ? nil : identity) {
        browserPlayingIdentity = identity; browserResume = nil
        browserPlayingFingerprint = nativeL2Window?.currentLevelFingerprint ?? nativeL3Window?.currentLevelFingerprint
        if sequenceRunID == nil {
          setSequencePlayingIdentity(nil)
          sequencePlaylistStore = nil
        } else {
          clearSequenceLaunch(sequenceRunID)
          presentSequenceHandover()
        }
        launchMode = .singleTitle
      } else {
        clearSequenceLaunch(sequenceRunID)
        playMusicForCurrentLevel()
      }
    }
  }

  private func classicBrowserLevelIsUnlocked(
    dataSet: ClassicDataSet,
    directory: URL,
    levelIndex: Int
  ) -> Bool {
    var browserFlow = ClassicGameFlow(campaign: dataSet.campaign)
    if let data = savedClassicProgressData(for: (set: dataSet, directory: directory)),
       let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) {
      browserFlow.restore(dataSet.migrateProgress(saved))
    }
    return browserFlow.isLevelUnlocked(levelIndex)
  }

  private func commitClassicBrowserLevel(
    identity: LevelCatalogueIdentity,
    entry: LevelCatalogueEntry,
    dataSetDirectory: URL,
    browserDataSet: ClassicDataSet,
    dataSetIndex: Int,
    levelIndex: Int,
    preparedArtwork: PreparedClassicArtwork,
    sequenceRunID: UUID?,
    recovery: RunRecovery? = nil
  ) {
    guard levelCatalogue.resolve(identity) == entry,
          dataSets.indices.contains(dataSetIndex),
          dataSets[dataSetIndex].directory.standardizedFileURL
            == dataSetDirectory.standardizedFileURL,
          browserDataSet.campaign.levels.indices.contains(levelIndex) else {
      clearSequenceLaunch(sequenceRunID)
      playMusicForCurrentLevel()
      GameScreen.shared.message(entry.levelName,
        detail: L10n.text("The selected game data is no longer available."))
      return
    }
    guard sequenceLaunchCanCommit(runID: sequenceRunID, identity: identity) else { return }
    let reusesCampaign = !sequelIsActive && !fanPlaying && currentNxlvURL == nil
      && gamePicker.indexOfSelectedItem == dataSetIndex && flow != nil
      && GameAssetCache<String>.bundledKey(dataSetDirectory) != nil
      && loadedArtworkDirectory?.standardizedFileURL == dataSetDirectory.standardizedFileURL
    saveRunCheckpoint(immediately: true, waitForDisk: false)
    retainBrowserForReturn()
    browserPlayingIdentity = identity; browserResume = nil
    if sequelIsActive || fanPlaying || fanScreen != .off { prepareLessonChange(runID: sequenceRunID) }
    else { GameScreen.shared.dismissAll() }
    if sequenceRunID == nil {
      setSequencePlayingIdentity(nil)
      sequencePlaylistStore = nil
    }
    gamePicker.selectItem(at: dataSetIndex)
    if !reusesCampaign {
      let suppressed = suppressLibraryTheme
      if sequenceRunID != nil { suppressLibraryTheme = true }
      defer { suppressLibraryTheme = suppressed }
      do {
        try applyDataSetSelection(
          at: dataSetIndex,
          using: (set: browserDataSet, directory: dataSetDirectory),
          preparedArtwork: preparedArtwork)
      } catch {
        clearSequenceLaunch(sequenceRunID)
        playMusicForCurrentLevel()
        GameScreen.shared.message(entry.levelName,
          detail: L10n.text("The selected game data could not load: \(error)"))
        return
      }
    }
    activeTitle = browserDataSet.title
    launchMode = .singleTitle
    picker.selectItem(at: levelIndex)
    if let sequenceRunID {
      setSequencePlayingIdentity(identity)
      clearSequenceLaunch(sequenceRunID)
    }
    levelChanged()
    browserPlayingFingerprint = arcadeLevel?.conditions?.levelFingerprint
    restoreSequenceCheckpoint(recovery)
    if sequenceRunID != nil { presentSequenceHandover() }
  }

  private func presentSequenceHandover() {
    guard ArcadeStore.shared.hotSeatIsActive, let player = ArcadeStore.shared.playingProfile else { return }
    ArcadeWindow.shared.arcadeView.showHandover(player, owner: window)
  }

  private func commitFanBrowserLevel(
    identity: LevelCatalogueIdentity,
    entry: LevelCatalogueEntry,
    pack: URL,
    fanEntry: FanLevelLibrary.Entry,
    archiveFingerprint: String,
    prepared: PreparedFanLevel,
    sequenceRunID: UUID?,
    recovery: RunRecovery? = nil
  ) {
    guard levelCatalogue.resolve(identity) == entry,
          case let .fan(currentPack, currentEntry, currentFingerprint)? = levelBrowserRoutes[identity],
          currentPack.standardizedFileURL == pack.standardizedFileURL,
          currentEntry.file == fanEntry.file,
          currentEntry.section == fanEntry.section,
          currentFingerprint == archiveFingerprint else {
      clearSequenceLaunch(sequenceRunID)
      playMusicForCurrentLevel()
      GameScreen.shared.message(entry.levelName,
        detail: L10n.text("The selected catalogue entry changed. Open Level Select and choose it again."))
      return
    }
    guard sequenceLaunchCanCommit(runID: sequenceRunID, identity: identity) else { return }
    saveRunCheckpoint(immediately: true)
    let previousLaunchMode = launchMode
    retainBrowserForReturn()
    browserPlayingIdentity = identity; browserResume = nil
    prepareLessonChange(runID: sequenceRunID)
    if sequenceRunID == nil {
      setSequencePlayingIdentity(nil)
      sequencePlaylistStore = nil
    }
    fanPack = pack
    fanEntries = levelBrowserFanEntries[identity.packID] ?? [fanEntry]
    fanChoice = (fanEntries.firstIndex {
      $0.file == fanEntry.file && $0.section == fanEntry.section
    } ?? 0) + 2
    fanScreen = .levels
    launchMode = .singleTitle
    if let sequenceRunID {
      setSequencePlayingIdentity(identity)
      clearSequenceLaunch(sequenceRunID)
    }
    let selectedIndex = fanChoice - 2
    let queue = sequenceRunID == nil ? Array(fanEntries.dropFirst(selectedIndex)) : [fanEntry]
    startFanRun(queue, prepared: prepared)
    browserPlayingFingerprint = arcadeLevel?.conditions?.levelFingerprint
    if !fanPlaying {
      setSequencePlayingIdentity(nil)
      launchMode = previousLaunchMode
      playMusicForCurrentLevel()
    } else {
      restoreSequenceCheckpoint(recovery)
      if sequenceRunID != nil { presentSequenceHandover() }
    }
  }

  // MARK: - Unofficial levels

  private func homeLearningEntries() -> [LevelPlaylistEntry] {
    (try? playlistStore().completedLearningEntries(hotSeatID: ArcadeStore.shared.hotSeatID)) ?? []
  }

  /// Display the union without unlocking or writing the separate campaign run.
  private func homeClassicPassedCount(for entry: (set: ClassicDataSet, directory: URL),
    journeyWins: Set<LevelCatalogueIdentity>) -> Int {
    var savedFlow = ClassicGameFlow(campaign: entry.set.campaign)
    if let data = savedClassicProgressData(for: entry),
       let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) {
      savedFlow.restore(entry.set.migrateProgress(saved))
    }
    let imported = dataSetID(entry).contains(":source-")
    let revision = imported ? FanLevelLibrary.classicSourceRevision(for: entry.set.title, root: entry.directory) : nil
    let packID = revision.map { "imported:" + $0 + ":" + ArcadeStore.fingerprint(Data(entry.directory.standardizedFileURL.path.utf8)) }
      ?? entry.set.identifierKey
    return savedFlow.ranks.reduce(0) { count, rank in
      count + rank.levelIndices.enumerated().filter { position, index in
        let level = entry.set.campaign.levels[index]
        let identity = LevelCatalogueIdentity(engine: .classic, packID: packID,
          levelID: "\(index):\(level.rank):\(level.number):\(level.archiveFile):\(level.archiveSection)")
        return savedFlow.hasPassed(rank: rank.name, position: position) || journeyWins.contains(identity)
      }.count
    }
  }

  /// The fan level count for the Play menu.
  ///
  /// Mark the count as provisional until every pack has been measured.
  private func fanHomeStatus() -> String {
    let packs = fanPacks.isEmpty ? FanLevelLibrary.packs() : fanPacks
    let lessons = homeLearningEntries()
    let wins = Set(lessons.map(\.identity))
    let imported = dataSets.filter {
      $0.set.kind == .scanned && $0.set.title != .ohYesMoreLemmings
        && !GameStarterContent.isStarter(directory: $0.directory)
    }.reduce(
      into: (passed: 0, total: 0)
    ) { result, entry in
      result.total += entry.set.campaign.levels.count
      result.passed += homeClassicPassedCount(for: entry, journeyWins: wins)
    }
    let sequels = SequelFanPackStore.standard().listings()
    guard !packs.isEmpty || imported.total > 0 || !sequels.isEmpty else {
      return L10n.text("No packs")
    }
    let sequelIDs = Set(sequels.map(\.id))
    let sequelWins = Set(ArcadeStore.shared.records.trolley.attempts.compactMap { attempt -> String? in
      guard attempt.run.profileID == ArcadeStore.shared.records.activeProfileID, attempt.run.didWin,
            let conditions = attempt.run.level.conditions, sequelIDs.contains(conditions.packID) else { return nil }
      return conditions.packID + "\u{0}" + conditions.levelID
    })
    let passed = FanLevelLibrary.Progress.passedCount(for: packs, learningEntries: lessons) + imported.passed + sequelWins.count
    let total = FanLevelLibrary.Progress.total(for: packs) + imported.total + sequels.reduce(0) { $0 + $1.levelCount }
    let count = "\(passed)/\(total)"
    if FanLevelLibrary.Progress.isComplete(for: packs) { return count }
    return count + "  " + L10n.text("Counting levels")
  }

  private func homeContentStatus(_ family: HomeContentFamily) -> String? {
    if family == .fan { return fanHomeStatus() }
    if family == .neolemmix {
      guard !neoLemmixSources.isEmpty else { return L10n.text("No packs") }
      guard let neoInventory else { return L10n.text("Counting levels") }
      let store = ArcadeStore.shared
      return neoInventory.progress(cleared: store.records.clearedNeoLemmixLevels(profileID: store.playingProfileID))
    }
    let installed = library.entries.filter {
      family.titles.contains($0.title) && $0.available
    }
    let starters = family == .classic ? dataSets.filter { GameStarterContent.isStarter(directory: $0.directory) } : []
    guard !installed.isEmpty || !starters.isEmpty else {
      return nil
    }
    let wins = Set(homeLearningEntries().map(\.identity))
    let passed = installed.reduce(0) { count, item in
      guard let index = nonFanQuestDataSetIndex(for: item.title) else { return count + item.passed }
      return count + homeClassicPassedCount(for: dataSets[index], journeyWins: wins)
    } + starters.reduce(0) { $0 + homeClassicPassedCount(for: $1, journeyWins: wins) }
    let total = installed.reduce(0) { $0 + $1.total } + starters.reduce(0) { $0 + $1.set.campaign.levels.count }
    return "\(passed)/\(total)"
  }

  private func homeResumePlayers(hotSeatID: String?, profileID: String) -> String {
    let store = ArcadeStore.shared
    if store.hotSeatIsActive, hotSeatID == store.hotSeatID {
      return store.sessionProfiles.map(\.initials).joined(separator: " v ")
    }
    return store.records.profile(profileID)?.initials ?? L10n.text("LEM")
  }

  private func homeContinueAction(journey: LevelSequenceRun?, sequence: LevelSequenceRun?,
                                  recovery: RunRecoveryFile.Header?) -> HomeMenuAction? {
    let attempt = { (run: LevelSequenceRun?) in
      recovery.flatMap { run != nil && $0.sequence?.runID == run?.id ? $0.savedAt : nil }
    }
    var candidates: [ContinueResolver.Candidate] = []
    if let journey {
      candidates.append(.journey(position: journey.currentIndex + 1, total: journey.entries.count,
                                 attemptSavedAt: attempt(journey)))
    }
    if let sequence, sequence.source != .playlist(LearningJourney.playlistID) {
      candidates.append(.sequence(title: sequence.pool.summary, position: sequence.currentIndex + 1,
                                  total: sequence.entries.count, attemptSavedAt: attempt(sequence)))
    }
    if let recovery, attempt(journey) == nil, attempt(sequence) == nil {
      candidates.append(.savedLevel(savedAt: recovery.savedAt, owner: recovery.profileID))
    }
    switch ContinueResolver.resolve(candidates, journeyAvailable: true) {
    case let .resume(candidate):
      switch candidate {
      case .savedLevel: return .resume
      case .journey: return .fullQuest
      case .sequence: return .resumeSequence
      case .playlist: return nil
      }
    case .startJourney: return shouldOfferNeoStarter ? .neoStarter : .fullQuest
    case .none: return nil
    }
  }

  /// Home shows Continue, Hot Seat, Play, Profile and Community.
  private func homeMenuItems() -> [HomeMenuItem] {
    let routes = playMenuItems()
    if homeShowsPlay { return routes }
    let continueItem = routes.first { if case .browse = $0.action { return false }; return true }
    return [continueItem].compactMap { $0 } + [
      HomeMenuItem(title: ArcadeStore.shared.hotSeatIsActive
        ? L10n.text("HOT SEAT: \(ArcadeStore.shared.records.profile(ArcadeStore.shared.playingProfileID)?.initials ?? "")")
        : L10n.text("HOT SEAT"), action: .hotSeat),
      HomeMenuItem(title: L10n.text("PLAY"), action: .play),
      HomeMenuItem(title: L10n.text("PROFILE"), action: .profile),
      HomeMenuItem(title: L10n.text("COMMUNITY"), action: .community),
    ] + (AppDistribution.isStore ? [.init(title: L10n.text("Support"), action: .support)] : [])
  }

  private func homeSupportIcons(for items: [HomeMenuItem]) -> [Int: GameFrontEnd.Action.Icon] {
    guard let index = items.firstIndex(where: { $0.action == .support }),
          let icon = GameSupport.purchaseAction(earned: supportEntitlements.hasCoffee,
                                                subscriber: supportEntitlements.isSubscriber).icon
    else { return [:] }
    return [index: icon]
  }

  private func presentStoreSupport() {
    let postcard = SupportPostcard()
    let page = GameMenuPage(title: supportEntitlements.isSubscriber
      ? L10n.text("Postcard · \(postcard.title)") : L10n.text("Support"),
      subtitle: supportEntitlements.hasCoffee ? L10n.text("Thank you for the coffee.") : "")
    if supportEntitlements.isSubscriber, let image = postcard.image() {
      let card = NSImageView(frame: NSRect(x: 272, y: 70, width: 448, height: 256))
      card.image = NSImage(cgImage: image, size: CGSize(width: 448, height: 256))
      card.imageScaling = .scaleProportionallyDown
      card.wantsLayer = true
      card.layer?.magnificationFilter = .nearest
      card.setAccessibilityLabel(L10n.text("Monthly postcard"))
      page.body.addSubview(card)
    }
    let restore = page.addSecondaryAction(L10n.text("Restore purchases")) { [weak self, weak page] in
      guard let self else { return }
      Task {
        do {
          try await self.supportEntitlements.restore()
          guard let page, page.superview != nil else { return }
          GameScreen.shared.dismiss(page)
          self.presentStoreSupport()
        } catch {
          guard page?.superview != nil else { return }
          GameScreen.shared.message(L10n.text("Support"),
            detail: L10n.text("The App Store could not restore purchases."))
        }
      }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: restore)
  }

  private var shouldOfferNeoStarter: Bool {
    AppDistribution.isStore && !GameMenuLogo.usesRestoredArtwork && NeoLemmixStarter.root() != nil
  }

  private func playMenuItems() -> [HomeMenuItem] {
    let store = try? playlistStore()
    let journey = store?.resumableLearningJourney(hotSeatID: ArcadeStore.shared.hotSeatID)?.run
    var items = [HomeMenuItem(title: MobileHomeArt.journeyAction(run: journey).title.uppercased(), action: .fullQuest)]
    if shouldOfferNeoStarter {
      let destination = introductionPack.map { introductionDestination($0) }
      items.append(HomeMenuItem(title: NeoLemmixStarter.menuTitle(for: destination), action: .neoStarter))
      if destination != .browse {
        items.append(HomeMenuItem(title: L10n.text("Replay a lesson"), action: .neoReplay))
      }
    }
    let savedSequence = store?.resumableRun(hotSeatID: ArcadeStore.shared.hotSeatID)?.run
    let recovery = menuRecoveryHeader.flatMap {
      $0.hotSeatID == ArcadeStore.shared.hotSeatID && $0.profileID == ArcadeStore.shared.playingProfileID ? $0 : nil
    }
    if let savedSequence, savedSequence.source != .playlist(LearningJourney.playlistID) {
      items.append(HomeMenuItem(title: L10n.text("Resume \(savedSequence.pool.summary) (\(savedSequence.currentIndex + 1)/\(savedSequence.entries.count))").uppercased(),
        action: .resumeSequence))
    }
    if let recovery,
       journey == nil || recovery.sequence?.runID != journey?.id,
       savedSequence == nil || recovery.sequence?.runID != savedSequence?.id {
      let players = homeResumePlayers(hotSeatID: recovery.hotSeatID, profileID: recovery.profileID)
      items.append(HomeMenuItem(title: L10n.text("RESUME LEVEL - \(players)"), action: .resume))
    }
    // Continue leads Home and takes the initial selection. Other routes stay below it.
    if let index = items.firstIndex(where: { $0.action == homeContinueAction(journey: journey, sequence: savedSequence, recovery: recovery) }) {
      items.insert(items.remove(at: index), at: 0)
    }
    items.append(HomeMenuItem(title: L10n.text("Daily Challenge"), action: .forumDaily))
    items += HomeContentFamily.allCases.map { family in
      if [.lemmings2, .lemmings3].contains(family) {
        return HomeMenuItem(title: family.displayName, action: .browse(family))
      }
      let status = homeContentStatus(family) ?? L10n.text("NO DATA")
      return HomeMenuItem(title: "\(family.menuName)  \(status)", action: .browse(family), gameStatus: status)
    }
    return items
  }

  private func homeSavedCountsChanged() {
    homeSavedLastRefreshAt = -Double.infinity
    showHomeSavedCounts()
    refreshHomeSavedCountsIfNeeded()
  }

  private func showHomeSavedCounts() {
    guard flow?.screen == .title, !homeShowsPlay, fanScreen == .off, !fanPlaying, !sequelIsActive else { return }
    let counts = SavedLemmingsCounter(local: AnonymousTelemetry.shared.localSavedTotal, global: homeGlobalSaved)
    playfield.overlaySavedCounts = counts.homeCaption
    playfield.needsDisplay = true
  }

  private func refreshHomeSavedCountsIfNeeded(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    guard flow?.screen == .title, fanScreen == .off, !fanPlaying, !sequelIsActive,
      homeSavedRefreshTask == nil,
      now - homeSavedLastRefreshAt >= 60 else { return }
    homeSavedLastRefreshAt = now
    homeSavedRefreshTask = Task { [weak self] in
      let total = try? await AnonymousTelemetry.shared.publicSavedTotal()
      guard let self else { return }
      self.homeSavedRefreshTask = nil
      if let total { self.homeGlobalSaved = total }
      self.showHomeSavedCounts()
      ArcadeWindow.shared.arcadeView.worldwideSaved = self.homeGlobalSaved
    }
  }

  /// Measures any unmeasured packs, refreshing the front screen as it goes.
  private func measureFanPacks() {
    guard !sequelIsActive, phase != .playing else { return }
    let packs = fanPacks.isEmpty ? FanLevelLibrary.packs() : fanPacks
    guard !packs.isEmpty, !FanLevelLibrary.Progress.isComplete(for: packs) else { return }
    FanLevelLibrary.Progress.measure(packs) { [weak self] in
      guard let self, self.flow?.screen == .title, self.fanScreen == .off,
        !self.fanPlaying else { return }
      self.renderScreen()
    }
  }

  private func startFanUpdates() {
    guard fanUpdateTask == nil else { return }
    fanPacks = FanLevelLibrary.packs()
    measureFanPacks()
    let existing = fanPacks, destination = FanLevelLibrary.downloadFolder
    fanUpdateTask = Task { [weak self] in
      let outcome = await FanLevelUpdates().check(existing: existing, destination: destination,
        allowedPackIDs: AppDistribution.isStore && !GameResources.hasFanCatalogue ? [] : nil)
      guard !Task.isCancelled, let self else { return }
      FanLevelLibrary.Progress.mergeCounts(outcome.counts)
      self.fanUpdateTask = nil
      self.fanUpdateStatus = outcome.status
      for page in self.fanGroupPages where page.path == ["manage"] {
        page.setSubtitle(outcome.status)
      }
      let selected = self.fanPacks.indices.contains(self.fanChoice) ? self.fanPacks[self.fanChoice] : nil
      self.fanPacks = FanLevelLibrary.packs()
      self.refreshFanGroupPacks()
      if self.fanScreen == .packs {
        self.fanChoice = selected.flatMap { self.fanPacks.firstIndex(of: $0) } ?? 0
        self.renderFanScreen()
      } else if self.flow?.screen == .title && self.fanScreen == .off && !self.fanPlaying {
        self.renderScreen()
      }
      self.measureFanPacks()
    }
  }

  /// Shows the fan level packs as a menu screen.
  @objc private func showFanLevels() {
    guard allowNavigationAwayFromSequence() else { return }
    fanScreen = .off
    openLevelBrowser(family: .fan)
  }

  @objc private func chooseSequelFanPack() {
    guard allowNavigationAwayFromSequence() else { return }
    Task { @MainActor in
      let panel = NSOpenPanel()
      panel.canChooseFiles = true
      panel.canChooseDirectories = true
      panel.allowedContentTypes = [.zip, UTType(filenameExtension: "dat") ?? .data]
      guard let url = await chooseResourceFile(panel) else { return }
      let store = SequelFanPackStore.standard()
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      do {
        let pack = try await Task.detached(priority: .userInitiated) {
          let listing = try store.install(from: url)
          return try store.pack(id: listing.id)
        }.value
        refreshOpenLevelPackBrowser()
        if GameScreen.shared.controllerPage(in: window) == nil { presentFanLevelGroups() }
        presentSequelFanPack(pack)
      } catch { showLaunchError(L10n.text("Cannot import fan pack"), error) }
    }
  }

  private func presentSequelFanSources() {
    let page = GameMenuPage(title: L10n.text("Sequel fan packs"))
    for (index, source) in SequelFanSource.catalogue.enumerated() {
      let title = [source.title, source.creator].compactMap { $0 }.joined(separator: " · ")
      _ = page.addListAction(title, at: index) { NSWorkspace.shared.open(source.page) }
    }
    GameScreen.shared.present(page, owner: window)
  }

  private func presentSequelFanPack(_ pack: SequelFanPack) {
    let listing = SequelFanPackStore.standard().listings().first { $0.id == pack.id }
    let subtitle = [pack.engine.displayName, listing?.creator].compactMap { $0 }.joined(separator: " · ")
    let page = GameMenuPage(title: pack.title, subtitle: subtitle)
    if let source = listing?.sourcePage {
      page.addSecondaryAction(L10n.text("Pack source")) { NSWorkspace.shared.open(source) }
    }
    let owner = ArcadeStore.shared.playingProfileID
    let scope = ArcadeStore.shared.hotSeatID
    var addresses = FanProgressAddress.sequelAddresses(for: pack, gameData: nil)
    var buttons: [NSButton] = []
    var filter = CatalogueProgressFilter.all
    func updateRows(on page: GameMenuPage, recovery: RunRecovery?) {
      let store = ArcadeStore.shared
      guard store.playingProfileID == owner, store.hotSeatID == scope else { return }
      buttons.forEach { $0.removeFromSuperview() }
      buttons.removeAll()
      var finished = 0
      for address in addresses {
        var progress = store.records.personalProgress(profileID: owner, matchingLevel: address.matches)
        if progress == .notPlayed, let recovery,
           recovery.profileID == owner, recovery.hotSeatID == scope,
           recovery.sequelFan?.packID == pack.id, recovery.sequelFan?.levelIndex == address.index,
           recovery.levelFingerprint.hasPrefix(address.entryFingerprint + ":") {
          progress = .attempted
        }
        if progress == .finished { finished += 1 }
        guard filter == .all || (filter == .cleared) == (progress == .finished) else { continue }
        let level = pack.levels[address.index]
        let title = level.title + "\n" + progress.label
        let button = page.addListAction(title, at: address.index) { [weak self] in
          self?.continueSequelFanPack(pack, at: address.index)
        }
        button.isEnabled = level.isAvailable
        button.setAccessibilityLabel(title + (level.isAvailable ? "" : "\n" + L10n.text("Unavailable")))
        buttons.append(button)
      }
      let count = String(finished) + "/" + String(pack.levels.count) + "  " + LevelPersonalProgress.finished.label
      page.setSubtitle(subtitle + " · " + count)
      page.needsLayout = true
    }
    weak var progressButton: NSButton?
    progressButton = page.addSecondaryAction(filter.title, at: 1) { [weak self, weak page] in
      guard let self, let page else { return }
      filter = filter.next
      progressButton?.title = filter.title
      progressButton?.setAccessibilityLabel(filter.title)
      updateRows(on: page, recovery: self.menuRecovery)
    }
    updateRows(on: page, recovery: menuRecovery)
    GameScreen.shared.present(page, owner: window)
    let root = pack.engine == .lemmings2 ? (try? AppDistribution.lemmings2()) : (try? AppDistribution.lemmings3())
    if let root {
      Task { [weak self, weak page] in
        let result = await Task.detached(priority: .utility) {
          FanProgressAddress.sequelAddresses(for: pack, gameData: root)
        }.value
        guard let self, let page, GameScreen.shared.controllerPage(in: self.window) === page else { return }
        addresses = result
        updateRows(on: page, recovery: self.menuRecovery)
      }
    }
  }

  private func continueSequelFanPack(_ pack: SequelFanPack, at index: Int?) {
    guard let index else { returnToBrowsing(); return }
    guard allowNavigationAwayFromSequence() else { return }
    if AppDistribution.isStore,
       (pack.engine == .lemmings2 ? try? AppDistribution.lemmings2() : try? AppDistribution.lemmings3()) == nil {
      showOwnedGameImport(promptForDownload: true)
      return
    }
    do { startSequelFanLevel(try SequelFanSelection(pack: pack, index: index)) }
    catch { showLaunchError(pack.title, error) }
  }

  private func startSequelFanLevel(_ selection: SequelFanSelection, recovery: RunRecovery? = nil) {
    launchMode = .singleTitle
    switch selection.pack.engine {
    case .lemmings2: openNativeL2(recovery: recovery, sequelFan: selection)
    case .lemmings3: openNativeL3(recovery: recovery, sequelFan: selection)
    default: break
    }
  }

  /// Adds an optional local folder alongside the automatic collection.
  @objc private func chooseFanFolder() {
    guard allowNavigationAwayFromSequence() else { return }
    Task { @MainActor in
      let panel = NSOpenPanel()
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.message = L10n.text("Choose the folder holding the level packs.")
      guard let url = await chooseResourceFile(panel) else { return }
      UserDefaults.standard.set(url.path, forKey: FanLevelLibrary.folderKey)
      showFanLevels()
    }
  }

  /// Draws whichever fan screen is showing.
  private func renderFanScreen() {
    playfield.overlaySavedCounts = nil
    playfield.overlayShowsSettingsButton = false
    phase = .briefing
    playfield.phase = .briefing
    playfield.overlayShowsLemmings = true

    let heading: String
    let rows: [String]
    switch fanScreen {
    case .off: return
    case .packs:
      heading = L10n.text("FAN LEVELS")
      rows = fanPacks.map { FanLevelLibrary.displayName(of: $0).uppercased() }
    case .levels:
      heading = fanPack.map { FanLevelLibrary.displayName(of: $0).uppercased() } ?? "LEVELS"
      // Two ways to take the whole pack, then the levels themselves.
      // A passed level keeps a mark, so a long pack shows what is left.
      let pack = fanPack
      rows = [L10n.text("PLAY ALL"), L10n.text("SHUFFLE")] + fanEntries.map { entry in
        let done = pack.map {
          FanLevelLibrary.Progress.hasPassed(pack: $0, label: entry.label)
        } ?? false
        return (done ? "* " : "") + entry.label.uppercased()
      }
    }

    if rows.isEmpty {
      fanWindowStart = 0
      playfield.overlayTitle = heading
      playfield.overlayLines = [L10n.text("NOTHING HERE")]
      playfield.overlayHighlight = 0
    } else {
      // Keep the highlight near the middle of the window, so a long list
      // scrolls under the cursor rather than jumping a page at a time.
      let size = min(Self.fanRowsPerScreen, rows.count)
      fanWindowStart = max(0, min(fanChoice - size / 2, rows.count - size))
      playfield.overlayTitle = "\(heading)   \(fanChoice + 1)/\(rows.count)"
      playfield.overlayLines = Array(rows[fanWindowStart..<(fanWindowStart + size)])
      playfield.overlayHighlight = fanChoice - fanWindowStart
    }
    playfield.overlayFooter = fanScreen == .packs
      ? fanUpdateStatus + "  ·  ESC BACK" : L10n.text("UP DOWN ENTER  *  ESC BACK")
    playfield.needsDisplay = true
  }

  /// Moves within a fan screen. Returns false when no fan screen is showing.
  private func moveFanChoice(_ delta: Int) -> Bool {
    guard fanScreen != .off else { return false }
    let count = fanScreen == .packs ? fanPacks.count : fanEntries.count + 2
    guard count > 0 else { return true }
    fanChoice = (fanChoice + delta + count) % count
    renderFanScreen()
    return true
  }

  /// Acts on the highlighted row. Returns false when no fan screen is showing.
  private func advanceFanScreen() -> Bool {
    switch fanScreen {
    case .off:
      return false
    case .packs:
      guard fanPacks.indices.contains(fanChoice) else { return true }
      let pack = fanPacks[fanChoice]
      fanPack = pack
      fanEntries = FanLevelLibrary.playableEntries(in: pack)
      FanLevelLibrary.Progress.setCount(fanEntries.count, for: pack)
      fanChoice = 0
      fanScreen = .levels
      renderFanScreen()
      return true
    case .levels:
      guard fanPack != nil else { return true }
      switch fanChoice {
      case 0:
        startFanRun(fanEntries)
      case 1:
        startFanRun(fanEntries.shuffled())
      default:
        let index = fanChoice - 2
        guard fanEntries.indices.contains(index) else { return true }
        startFanRun(Array(fanEntries.dropFirst(index)))
      }
      return true
    }
  }

  /// Starts a run of one or more fan levels.
  ///
  /// Checkpoints retain the chosen order. Completed levels keep their pack progress.
  private func startFanRun(
    _ entries: [FanLevelLibrary.Entry],
    prepared: PreparedFanLevel? = nil
  ) {
    guard !entries.isEmpty else { return }
    fanQueue = entries
    fanQueueIndex = 0
    fanScreen = .off
    loadCurrentFanLevel(prepared: prepared)
  }

  /// Builds the level the run is up to and shows its briefing.
  private func loadCurrentFanLevel(prepared: PreparedFanLevel? = nil) {
    guard let pack = fanPack, fanQueue.indices.contains(fanQueueIndex) else {
      endFanRun()
      return
    }
    let entry = fanQueue[fanQueueIndex]
    do {
      if !restoringCheckpoint { fanPackGraphics = true; fanTextSteel = true; fanLocalStyles = true; fanHolidayStyles = true }
      let level: ClassicLevel
      let ground: ClassicGroundSet
      let special: ClassicSpecialGraphic?
      let fanAssets: ClassicMainDATAssets
      if let prepared {
        level = prepared.level
        ground = prepared.ground
        special = prepared.special
        fanAssets = prepared.assets
      } else {
        let loaded = try FanLevelLibrary.level(
          entry, in: pack, includeTextSteel: fanTextSteel)
        level = loaded.0
        guard let ports = GameResources.resourceURL?.appendingPathComponent("Ports") else { return }
        ground = try FanLevelLibrary.groundSet(
          for: level,
          styleName: loaded.1,
          portsRoot: ports,
          pack: fanPackGraphics ? pack : nil,
          entry: entry,
          useLocalStyles: fanLocalStyles,
          useHolidayStyles: fanHolidayStyles,
          ownedClassicRoots: AppDistribution.ownedDirectories(for: .classic))
        special = try FanLevelLibrary.specialGraphic(for: level,
          entry: fanPackGraphics ? entry : nil, pack: fanPackGraphics ? pack : nil, portsRoot: ports,
          ownedClassicRoots: AppDistribution.ownedDirectories(for: .classic))
        fanAssets = try FanLevelLibrary.mainDATAssets(portsRoot: ports,
          ownedClassicRoots: AppDistribution.ownedDirectories(for: .classic))
      }
      let packName = FanLevelLibrary.displayName(of: pack)
      fanPlaying = true
      guard buildLevel(
        ClassicCampaignLevel.standalone(level, rank: packName), groundOverride: ground,
        specialOverride: special, assetsOverride: fanAssets,
        mechanicsOverride: FanLevelLibrary.mechanics(for: pack, entry: entry)) else {
        fanPlaying = false
        fanScreen = .levels
        renderFanScreen()
        return
      }
      showFanBriefing(title: level.title, pack: packName)
    } catch {
      setStatus("\(entry.label): \(error)")
      fanPlaying = false
      fanScreen = .levels
      renderFanScreen()
    }
  }

  /// The briefing before a fan level, which cannot use the campaign one
  /// because that reads the level's position in a run that does not exist.
  private func showFanBriefing(title: String, pack: String) {
    guard let session else { return }
    playfield.overlaySavedCounts = nil
    homeSavedLastRefreshAt = -Double.infinity
    playfield.overlayShowsSettingsButton = false
    phase = .briefing
    playfield.phase = .briefing
    playfield.overlayShowsLemmings = false
    // The skill panel is collapsed to nothing while a menu is up, and only
    // `fitClassicDisplay` gives it its height back. A fan level skips the
    // usual redraw, so it has to ask for that itself or it plays with no
    // controls at all.
    panel.isMenuMode = false
    fitClassicDisplay()
    let percent = session.total > 0
      ? Int((Double(session.required) / Double(session.total) * 100).rounded()) : 0
    var lines = [
      "\(session.total) LEMMINGS",
      L10n.text("SAVE \(session.required)  (\(percent)%)"),
      L10n.text("RELEASE RATE \(session.rate)"),
    ]
    if fanQueue.count > 1 {
      lines.append(L10n.text("LEVEL \(fanQueueIndex + 1) OF \(fanQueue.count)"))
    }
    playfield.overlayTitle = title.isEmpty ? pack.uppercased() : title.uppercased()
    playfield.overlayLines = lines
    playfield.overlayHighlight = nil
    playfield.overlayFooter = L10n.text("ENTER TO START  *  ESC BACK")
    playfield.needsDisplay = true
    panel.needsDisplay = true
  }

  /// Shows how a fan level ended, and what happens next.
  private func showFanResults() {
    guard let session else { return }
    playfield.overlaySavedCounts = nil
    playfield.overlayShowsSettingsButton = false
    panel.isMenuMode = false
    let passed = session.saved >= session.required
    if passed, sequencePlayingIdentity == nil,
       let pack = fanPack, fanQueue.indices.contains(fanQueueIndex) {
      FanLevelLibrary.Progress.record(pack: pack, label: fanQueue[fanQueueIndex].label)
    }
    phase = .results
    playfield.phase = .results
    var lines = [L10n.text("SAVED \(session.saved) OF \(session.required)")]
    let more = currentNxlvURL != nil ? nextNeoPackIdentity != nil : fanQueueIndex + 1 < fanQueue.count
    if sequencePlayingIdentity != nil, !passed {
      lines.append(L10n.text("ENTER TO RETRY LEVEL"))
    } else {
      lines.append(more ? L10n.text("ENTER FOR THE NEXT LEVEL") : L10n.text("ENTER TO GO BACK"))
    }
    playfield.overlayTitle = passed ? L10n.text("LEVEL COMPLETE") : L10n.text("NOT THIS TIME")
    playfield.overlayLines = lines
    playfield.overlayHighlight = nil
    playfield.overlayReplayLine = playfield.overlayLines.count
    playfield.overlayLines.append(L10n.text("V WATCH REPLAY  *  S SAVE MOVIE"))
    playfield.overlayRetryLine = playfield.overlayLines.count
    playfield.overlayLines.append(L10n.text("R RETRY - SAVE MORE, USE LESS"))
    playfield.overlayFooter = L10n.text("ENTER  *  ESC BACK")
    playfield.needsDisplay = true
  }

  /// Enter, while a fan level is on screen. Returns false when none is.
  private func advanceFanPlay() -> Bool {
    guard fanPlaying else { return false }
    switch phase {
    case .briefing:
      stopMenuWorkForGameplay()
      phase = .playing
      playfield.phase = .playing
      playfield.overlayTitle = nil
      playfield.overlayLines = []
      playfield.overlayFooter = nil
      panel.isMenuMode = false
      fitClassicDisplay()
      effects.play(.levelStart)
      if !restoringCheckpoint, let arcadeLevel {
        AnonymousTelemetry.shared.start(arcadeLevel, hotSeat: arcadeHotSeatID != nil,
                                        attemptID: arcadeRunID)
      }
      playfield.needsDisplay = true
      panel.needsDisplay = true
    case .results:
      if sequencePlayingIdentity != nil, session?.didWin != true {
        retry()
        return true
      }
      if continuePlayingSequenceIfNeeded() { return true }
      if fanQueueIndex + 1 < fanQueue.count {
        fanQueueIndex += 1
        loadCurrentFanLevel()
      } else {
        endFanRun()
      }
    case .playing:
      break
    }
    return true
  }

  /// Leaves a fan run and returns to the pack's level list.
  private func endFanRun() {
    if sequencePlayingIdentity != nil {
      returnToLibrary()
      return
    }
    saveRunCheckpoint(immediately: true)
    fanPlaying = false
    panel.isMenuMode = true
    fitClassicDisplay()
    fanQueue = []
    fanQueueIndex = 0
    fanScreen = .levels
    renderFanScreen()
  }

  /// Steps back out of the fan screens. Returns false when none is showing.
  private func retreatFanScreen() -> Bool {
    if fanPlaying {
      endFanRun()
      return true
    }
    switch fanScreen {
    case .off: return false
    case .levels:
      fanScreen = .off
      renderScreen()
      openLevelBrowser(family: .fan)
      return true
    case .packs:
      fanScreen = .off
      renderScreen()
      return true
    }
  }

  @objc private func chooseNxlvLevel() {
    guard allowNavigationAwayFromSequence() else { return }
    Task { @MainActor in
      let openPanel = NSOpenPanel()
      openPanel.canChooseFiles = true
      openPanel.canChooseDirectories = false
      openPanel.allowedFileTypes = ["nxlv"]
      openPanel.message = L10n.text("Choose a NeoLemmix level file.")
      guard let url = await chooseResourceFile(openPanel) else { return }
      if sequelIsActive { returnToLibrary() }
      loadNxlv(url)
    }
  }

  @objc private func chooseNeoLemmixPacks() {
    guard allowNavigationAwayFromSequence() else { return }
    Task { @MainActor [weak self] in
      guard let self,
            let root = await self.pickDirectory(
              L10n.text("Choose a NeoLemmix pack, or the 'levels' directory that contains packs.")) else { return }
      do {
        let packs = try await Task.detached(priority: .userInitiated) {
          try NeoLemmixPackLibrary.discover(in: root)
        }.value
        guard !packs.isEmpty else {
          GameScreen.shared.message(L10n.text("NeoLemmix"), detail: L10n.text("No NeoLemmix packs were found in that folder."))
          return
        }
        if self.stylesDirectory == nil {
          let sibling = root.deletingLastPathComponent().appendingPathComponent(
            "styles", isDirectory: true)
          if (try? sibling.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            self.stylesDirectory = sibling
          } else {
            guard let styles = await self.pickDirectory(
              L10n.text("Choose the matching NeoLemmix 'styles' directory.")) else { return }
            self.stylesDirectory = styles
          }
          UserDefaults.standard.set(self.stylesDirectory?.path, forKey: stylesPathKey)
        }
        self.neoInventory = nil
        self.neoLevelsDirectory = root
        UserDefaults.standard.set(root.path, forKey: neoLevelsPathKey)
        self.preparedLevelBrowserDiscovery = nil
        self.levelBrowserWarmTask?.cancel()
        self.levelBrowserWarmTask = nil
        self.openLevelBrowser(family: nil)
      } catch {
        GameScreen.shared.message(L10n.text("Cannot add NeoLemmix packs"), detail: String(describing: error))
      }
    }
  }

  /// Finds a saved NeoLemmix run by pack and level ID first, so a moved app or
  /// a removed CE copy does not strand it. Older runs fall back to their path.
  private func neoCheckpointLevel(_ checkpoint: RunRecovery) -> (url: URL, styles: URL?)? {
    if let packID = checkpoint.neoPackID, let levelID = checkpoint.neoLevelID,
       let found = NeoLemmixLibrary.locate(
         packID: packID, levelID: levelID, in: neoLemmixSources) {
      return found.stylesRoot.map { _ in (found.level.url, found.stylesRoot) }
    }
    guard let path = checkpoint.sourcePath, FileManager.default.fileExists(atPath: path) else { return nil }
    let url = URL(fileURLWithPath: path)
    let styles = NeoLemmixLibrary.stylesRoot(
      for: url, candidates: neoLemmixSources.compactMap(\.stylesRoot) + [stylesDirectory].compactMap { $0 })
    return styles.map { _ in (url, styles) }
  }

  private func displayNeoArtwork(_ mode: NeoLemmixArtwork.Terrain) {
    playfield.neoMacArtworkEnabled = mode.usesMac
    playfield.neoHRArtworkEnabled = mode == .hr
    let sprites = settings.neoLemmixArtwork.sprites
    playfield.neoSprites?.usesMacArtwork = sprites == .macintosh
    playfield.neoSprites?.usesNeoLemmixHR = sprites == .hr
    panel.usesMacStyleControls = sprites == .macintosh
    panel.needsDisplay = true
    playfield.needsDisplay = true
  }

  /// Switch the terrain and sprites together once the new display pixels are ready.
  private func loadNeoPresentation(_ mode: NeoLemmixArtwork.Terrain) {
    let artwork = mode.usesMac ? neoMacArtwork : nil
    guard let context = neoArtworkContext,
      let url = currentNxlvURL, let styles = currentNeoStylesRoot,
      let activeSession = session as? NeoLemmixSession else { return }
    let generation = neoArtworkGeneration
    let sessionID = ObjectIdentifier(activeSession)
    Task.detached(priority: .userInitiated) { [weak self] in
      let result = NxlvRenderer(retainsVisualLayers: true, macArtwork: artwork, highResolution: mode.usesHR).render(
        level: context.level, resolution: context.resolution)
      await MainActor.run { [weak self] in
        guard let self, self.neoArtworkGeneration == generation,
          self.currentNxlvURL == url, self.currentNeoStylesRoot == styles,
          self.requestedNeoArtwork == mode,
          let currentSession = self.session as? NeoLemmixSession,
          ObjectIdentifier(currentSession) == sessionID,
          let existing = self.playfield.neoScene,
          !result.hasErrors, let detailed = result.renderedLevel else { return }
        guard Self.sameNeoSourceArtwork(existing, detailed) else {
          self.setStatus(L10n.text("Could not switch artwork for this level."))
          return
        }
        self.playfield.neoScene = detailed
        self.loadedNeoArtwork = mode
        self.displayNeoArtwork(mode)
      }
    }
  }

  /**
   * Rejects a display render if its source geometry differs from the active run.
   */
  private static func sameNeoSourceArtwork(_ first: NxlvRenderedLevel,
    _ second: NxlvRenderedLevel) -> Bool {
    guard first.width == second.width, first.height == second.height,
      first.rgba == second.rgba, first.solidMask == second.solidMask,
      first.steelMask == second.steelMask, first.oneWayMask == second.oneWayMask,
      first.oneWayEligibleMask == second.oneWayEligibleMask,
      first.terrainOpaqueMask == second.terrainOpaqueMask,
      first.backgroundRGBA == second.backgroundRGBA,
      first.terrainRGBA == second.terrainRGBA,
      first.foregroundRGBA == second.foregroundRGBA,
      first.constructiveRGBA == second.constructiveRGBA,
      first.gadgets.count == second.gadgets.count else { return false }
    return zip(first.gadgets, second.gadgets).allSatisfy { old, new in
      old.x == new.x && old.y == new.y && old.effect == new.effect
        && old.animationRGBA == new.animationRGBA
        && old.secondaryAnimations.map(\.framesRGBA) == new.secondaryAnimations.map(\.framesRGBA)
    }
  }

  @discardableResult
  private func loadNxlv(
    _ url: URL,
    stylesDirectory suppliedStyles: URL? = nil,
    catalogueIdentity: LevelCatalogueIdentity? = nil,
    packName: String? = nil,
    sequenceIdentity: LevelCatalogueIdentity? = nil,
    expectedSourceRevision: String? = nil,
    weeklyRound: WeeklyRescue.Round? = nil,
    forum: (NeoLemmixForumSource, NeoLemmixForumEvent, NeoLemmixForumCheckpoint?)? = nil
  ) -> Bool {
    // A NeoLemmix level draws every piece from a style pack, so the styles
    // directory must be known before the level can render.
    if suppliedStyles == nil && stylesDirectory == nil {
      Task { @MainActor [weak self] in
        guard let self else { return }
        guard let styles = await self.pickDirectory(L10n.text("Choose the NeoLemmix 'styles' directory.")) else {
          self.setStatus(L10n.text("A styles directory is needed to draw NeoLemmix levels."))
          return
        }
        self.stylesDirectory = styles
        UserDefaults.standard.set(styles.path, forKey: stylesPathKey)
        self.loadNxlv(url)
      }
      return false
    }
    guard let stylesDirectory = suppliedStyles ?? stylesDirectory else { return false }

    do {
      let source = try Data(contentsOf: url)
      if let expectedSourceRevision,
         ArcadeStore.fingerprint(source) != expectedSourceRevision {
        setStatus(L10n.text("The selected NeoLemmix level changed. Open Level Select and choose it again."))
        return false
      }
      guard let text = String(data: source, encoding: .utf8)
              ?? String(data: source, encoding: .isoLatin1) else {
        setStatus(L10n.text("Could not read \(url.lastPathComponent)."))
        return false
      }
      guard let level = NxlvLevel(text: text) else {
        setStatus(L10n.text("Could not parse \(url.lastPathComponent)."))
        return false
      }
      let resolution = NxlvStyleResolver(stylesRootURL: stylesDirectory).resolve(level: level)
      guard resolution.isComplete else {
        setStatus(L10n.text("Level unavailable"))
        return false
      }
      let wantsMacArtwork = requestedNeoArtwork.usesMac
      let result = NxlvRenderer(retainsVisualLayers: true,
        macArtwork: wantsMacArtwork ? neoMacArtwork : nil, highResolution: requestedNeoArtwork.usesHR).render(
        level: level,
        resolution: resolution
      )
      guard let rendered = result.renderedLevel, !result.hasErrors else {
        setStatus(L10n.text("Could not render \(url.lastPathComponent)."))
        return false
      }
      guard let image = makeImage(
        width: rendered.width, height: rendered.height, rgba: rendered.rgba)
      else { return false }
      let simulation = try NeoLemmixSimulation(level: level, renderedLevel: rendered)
      let neoSprites = try NeoLemmixSpriteSet(
        stylesRootURL: stylesDirectory,
        themeStyle: level.themeStyle, macArtwork: neoMacArtwork?.lemmings, classicAssets: neoClassicSprites
      )

      if let catalogueIdentity {
        retainBrowserForReturn()
        browserPlayingIdentity = catalogueIdentity; browserResume = nil
      }
      if forum == nil { prepareLessonChange(runID: sequenceIdentity == nil ? nil : sequencePlaylistStore?.activeRun?.id) }
      weeklyPlaying = weeklyRound
      flow = nil
      loadedFlowProgressKey = nil
      activeTitle = nil
      playfield.classicScene = nil
      playfield.neoScene = rendered
      playfield.macScene = nil
      playfield.macArtwork = nil
      panel.macArtwork = nil
      playfield.imageScale = 1
      playfield.levelImage = image
      playfield.neoSprites = neoSprites
      displayNeoArtwork(requestedNeoArtwork)
      panel.neoSprites = neoSprites
      currentNxlvURL = url
      currentNeoStylesRoot = stylesDirectory
      neoArtworkContext = (level, resolution)
      neoArtworkGeneration &+= 1
      loadedNeoArtwork = requestedNeoArtwork
      currentNeoCatalogueIdentity = catalogueIdentity
      currentNeoPackName = packName
      setSequencePlayingIdentity(sequenceIdentity)
      let gadgetSounds = NeoLemmixSoundCue.gadgetSounds(for: rendered.gadgets, resolution: resolution)
      effects.loadNeoLemmixSounds(names: Set(gadgetSounds.values),
        soundDirectory: stylesDirectory.deletingLastPathComponent().appendingPathComponent("sound"),
        amigaDirectory: GameResources.resourceURL?.appendingPathComponent("Ports/amiga_extracted/lemmings"),
        fallbackSoundDirectory: GameResources.resourceURL?.appendingPathComponent("NeoLemmix/sound"))
      if let (source,event,saved) = forum {
        adopt(try NeoLemmixSession(forumSource: source, event: event, saved: saved,
            width: rendered.width, height: rendered.height, gadgetSounds: gadgetSounds))
        if saved != nil { isPaused = true; panel.isPaused = true; playfield.startCountdown.cancel() }
      } else {
        adopt(NeoLemmixSession(simulation: simulation, width: rendered.width, height: rendered.height,
            gadgetSounds: gadgetSounds))
      }
      stopMenuWorkForGameplay()
      phase = .playing; playfield.phase = .playing
      if !restoringCheckpoint, let arcadeLevel {
        AnonymousTelemetry.shared.start(arcadeLevel, hotSeat: arcadeHotSeatID != nil,
                                        attemptID: arcadeRunID)
      }
      playfield.overlayTitle = nil; playfield.overlayLines = []; playfield.overlayFooter = nil
      // Only fitClassicDisplay gives the collapsed menu panel its height back.
      panel.isMenuMode = false
      fitClassicDisplay()
      playfield.needsDisplay = true; panel.needsDisplay = true
      window.title = L10n.text("Ultimate Lemmings — \(level.title)")
      applyDisplayMode()
      gameplayKeyboard?.focusGameplay(tubeIsActive ? crtView : playfield)
      return true
    } catch {
      setStatus(L10n.text("Level unavailable"))
      return false
    }
  }

  // MARK: - Session handling

  private func adopt(_ new: any GameSession) {
    if forumDaily == nil { saveRunCheckpoint(immediately: true, waitForDisk: false) }
    if !(new is NeoLemmixSession) {
      playfield.neoSprites = nil
      playfield.neoMacArtworkEnabled = false
      playfield.neoHRArtworkEnabled = false
      panel.neoSprites = nil
      playfield.neoScene = nil
    }
    lastCheckpointTime = 0
    screenFlash.clear()
    assignmentFocus = AssignmentFocus()
    playfield.assignmentHighlight.clear()
    session = new
    if forumDaily != nil {
      checkpointFan = nil; checkpointSourceURL = nil; checkpointLocation = nil
      arcadeSequenceRecovery = nil; arcadeLevel = nil; arcadeReport = nil
      arcadeRunID = UUID()
      LevelHintWindow.shared.clearSolution()
      playfield.hotSeatGhosts = nil
      runMovie.discard()
      effects.onPlay = nil
      playfield.setPrecisionZoom(false)
      playfield.precisionStatus = .init()
      speedControl.bulletTimeActive = false
    } else {
      checkpointFan = fanPlaying && new is ClassicSession && fanQueue.indices.contains(fanQueueIndex)
        ? FanRunRecovery(queue: fanQueue.map { .init(file: $0.file, section: $0.section, label: $0.label) }, index: fanQueueIndex,
            baseDataSetID: dataSets.indices.contains(gamePicker.indexOfSelectedItem)
              ? dataSetID(dataSets[gamePicker.indexOfSelectedItem]) : nil) : nil
      checkpointSourceURL = checkpointFan != nil ? fanPack : new is NeoLemmixSession ? currentNxlvURL : nil
      checkpointLocation = checkpointFan != nil ? ("fan-classic", fanQueueIndex)
        : !fanPlaying && currentNxlvURL == nil && dataSets.indices.contains(gamePicker.indexOfSelectedItem)
          ? (dataSetID(dataSets[gamePicker.indexOfSelectedItem]), picker.indexOfSelectedItem) : nil
      hintMap = playfield.levelImage
      let previousAttemptID = arcadeRunID
      arcadeRunID = UUID(); arcadeProfileID = ArcadeStore.shared.playingProfileID; arcadeHotSeatID = ArcadeStore.shared.hotSeatID; arcadeReport = nil
      sequenceRecoveryFailed = false
      arcadeSequenceRecovery = sequencePlaylistStore?.activeRun.flatMap {
        $0.currentEntry.identity == sequencePlayingIdentity
          ? SequenceRunRecovery(runID: $0.id, entry: $0.currentEntry) : nil
      }
      refreshPlayerControls()
      LevelHintWindow.shared.rebindSolution(session: new as? ClassicSession, owner: window, runID: arcadeRunID,
        ownerKey: solutionRetentionKey, pause: { [weak self, weak new] in
          guard let self, let new else { return }
          self.pauseLiveForSolution(new)
        })
      if !restoringCheckpoint {
        PrecisionZoomController.shared.start(attemptID: arcadeRunID, profileID: arcadeProfileID)
        syncPrecisionZoom()
      }
      let source = currentNxlvURL.flatMap { try? Data(contentsOf: $0) }
      let fingerprint = TrolleyCapture.sessionFingerprint(new, source: source)
      let gameID = currentNxlvURL != nil ? "neolemmix"
        : fanPlaying ? "fan" : activeTitle?.rawValue ?? "lemmings"
      let packID = currentNeoCatalogueIdentity?.packID
        ?? currentNxlvURL?.deletingLastPathComponent().lastPathComponent
        ?? (fanPlaying ? (fanPack?.lastPathComponent ?? "fan")
          : (dataSets.indices.contains(gamePicker.indexOfSelectedItem)
            ? dataSetID(dataSets[gamePicker.indexOfSelectedItem]) : gameID))
      let stableID: String
      if fanPlaying, fanQueue.indices.contains(fanQueueIndex) {
        let entry = fanQueue[fanQueueIndex]
        stableID = entry.file + ":" + (entry.section.map(String.init) ?? "whole-file")
      } else {
        stableID = currentNeoCatalogueIdentity?.levelID
          ?? currentNxlvURL?.lastPathComponent
          ?? "level-\(picker.indexOfSelectedItem)"
      }
      let rules = new is ClassicSession ? "classic-dos-v1" : "neolemmix-v1"
      let conditions = weeklyPlaying?.puzzle.conditions ?? TrolleyConditions(gameID: gameID, packID: packID, levelID: stableID, levelFingerprint: fingerprint,
          rulesetVersion: rules, physicsMode: rules, population: new.total, rescueRequirement: new.required,
          startingSkills: TrolleyCapture.skills(new.skills), timeLimitSeconds: new.remainingSeconds.map(Double.init))
      if let classic = new as? ClassicSession {
        ArcadeStore.shared.prepareSolutionTarget(initial: classic.initialSimulation, conditions: conditions,
            resources: GameResources.resourceURL, buildVersion: TrolleyCapture.buildVersion)
      }
      arcadeLevel = ArcadeLevel(id: conditions.gameID + ":" + conditions.levelID,
          title: currentNxlvURL?.deletingPathExtension().lastPathComponent ?? artworkLevel?.title ?? L10n.text("Lemmings"),
          game: weeklyPlaying != nil ? L10n.text("Weekly Rescue")
            : currentNxlvURL != nil ? (currentNeoPackName ?? L10n.text("NeoLemmix"))
            : fanPlaying ? L10n.text("Fan levels") : activeTitle?.displayName ?? campaign?.name ?? L10n.text("Lemmings"),
          rules: conditions.rulesetVersion, total: new.total, required: new.required, conditions: conditions)
      if let classic = new as? ClassicSession {
        playfield.hotSeatGhosts = ArcadeStore.shared.hotSeatGhosts(initial: .classic(classic.initialSimulation),
          level: arcadeLevel, playerID: arcadeProfileID, sessionID: arcadeHotSeatID)
      } else if let neo = new as? NeoLemmixSession {
        playfield.hotSeatGhosts = ArcadeStore.shared.hotSeatGhosts(initial: .neolemmix(neo.recovery.initialState),
          level: arcadeLevel, playerID: arcadeProfileID, sessionID: arcadeHotSeatID)
      } else { playfield.hotSeatGhosts = nil }
      if !restoringCheckpoint {
        LevelCollections.record(currentCollectionEntry(), profileID: arcadeProfileID, attemptID: arcadeRunID)
        if sequencePlayingIdentity == nil {
          ArcadeStore.shared.beginAttempt(
            id: arcadeRunID,
            profileID: arcadeProfileID,
            level: arcadeLevel!,
            previousID: previousAttemptID)
        }
        runMovie.begin(ticksPerSecond: Double(new.ticksPerSecond), title: artworkLevel?.title ?? L10n.text("Lemmings"))
      }
      runMovie.onWillReview = { [weak self] in
        self?.music.suspendOutput(); self?.soundtrack.suspendOutput(); self?.dj.suspendOutput(); self?.effects.suspendOutput()
      }
      runMovie.onDidReview = { [weak self] in
        try? self?.music.resumeOutput(); self?.soundtrack.resumeOutput(); self?.dj.resumeOutput(); try? self?.effects.resumeOutput()
      }
      if let recorder = runMovie.recorder {
        effects.onPlay = { [weak recorder] samples, rate, gain in recorder?.sound(samples: samples, rate: rate, gain: gain) }
      }
    }
    let rootSize = window.contentView?.bounds.size ?? CGSize(width: 1280, height: 720)
    replaySize = CGSize(width: 1280, height: max(240, min(960, floor(1280 * rootSize.height / max(1, rootSize.width) / 2) * 2)))
    accumulator = 0
    playfield.startCountdown.cancel()
    if !restoringCheckpoint { playfield.startCountdown.arm() }
    let keepMusic = isLearningJourneyActive && soloJourneyMusic
    userPausedMusic = false
    isPaused = playfield.startCountdown.isActive
    panel.isPaused = isPaused
    isFastForward = false
    panel.isFastForward = false
    lastStepTime = nil
    panel.session = new
    panel.counterStyle = settings.counterStyle
    pendingRateFeedback = false
    panel.selectedSkillIndex = new.skills.firstIndex { $0.count > 0 || $0.isInfinite } ?? 0
    panel.levelSize = CGSize(width: new.levelWidth, height: new.levelHeight)
    playfield.session = new
    playfield.viewport.levelSize = panel.levelSize
    window.contentView?.layoutSubtreeIfNeeded()
    playfield.viewport.viewSize = playfield.bounds.size
    playfield.viewport.scrollY = 0
    if let entrance = new.entranceX { playfield.viewport.center(on: Double(entrance)) }
    if let entranceY = new.entranceY {
      playfield.viewport.scroll(dx: 0, dy: Double(entranceY) - playfield.viewport.visibleSize.height / 2)
    }
    panel.terrainImage = playfield.levelImage
    syncPanelViewport()
    updateStatus()
    if keepMusic && (music.isOutputRunning || soundtrack.isPlaying || dj.isPlaying) {
      resultMusic.continuePlayback()
      needsAttemptMusic = false
      playMusicForCurrentLevel(continuingJourney: true)
    } else {
      stopAttemptMusic()
      needsAttemptMusic = true
    }
  }

  // MARK: - The game shell

  private func showTitle() {
    flow?.screen == .title ? () : flow?.acknowledgeGameComplete()
    renderScreen()
  }

  /// Saves progress for the game currently loaded.
  private func saveProgress() {
    guard forumDaily == nil else { return }
    defer { ArcadeStore.shared.notifyProgressChanged() }
    guard !sequenceIsActive else { return }
    guard let flow, let key = loadedFlowProgressKey else { return }
    if let data = try? JSONEncoder().encode(flow.progress) {
      UserDefaults.standard.set(data, forKey: key)
    }
    refreshClassicLevelPickerAvailability()
    rebuildLibrary()
  }

  /// Reloads the selected campaign after changing the player or shared session.
  private func reloadSessionCampaign() {
    session = nil; panel.session = nil; playfield.session = nil
    arcadeLevel = nil; arcadeReport = nil
    checkpointLocation = nil; checkpointFan = nil; checkpointSourceURL = nil
    arcadeProfileID = ArcadeStore.shared.playingProfileID
    arcadeHotSeatID = ArcadeStore.shared.hotSeatID
    refreshTurnDisplay()
    guard dataSets.indices.contains(gamePicker.indexOfSelectedItem) else {
      campaign = nil
      flow = ClassicGameFlow(ranks: [])
      loadedFlowProgressKey = nil
      return
    }
    let entry = dataSets[gamePicker.indexOfSelectedItem]
    var restored = ClassicGameFlow(campaign: entry.set.campaign)
    if let data = savedClassicProgressData(for: entry),
       let saved = try? JSONDecoder().decode(ClassicGameFlow.Progress.self, from: data) {
      restored.restore(entry.set.migrateProgress(saved))
    }
    campaign = entry.set.campaign
    flow = restored
    loadedFlowProgressKey = ArcadeStore.shared.progressKey("\(flowProgressKey).\(dataSetID(entry))")
    refreshClassicLevelPickerAvailability()
  }

  /// Draws whichever screen the game is on.
  private func renderScreen() {
    if forumDaily != nil && phase == .results { return }
    let previousPhase = phase
    defer {
      applyDisplayMode()
      if previousPhase != .playing, phase == .playing {
        gameplayKeyboard?.focusGameplay(tubeIsActive ? crtView : playfield)
      }
    }
    guard let flow else { return }
    playfield.overlayShowsSettingsButton = false
    if !sequelIsActive {
      window.title = GamePresentationText.display(flow.screen == .title ? AppDistribution.name
        : activeTitle?.displayName ?? campaign?.name ?? L10n.text("Lemmings"))
    }
    if fanPlaying { return }
    playfield.overlaySavedCounts = nil
    if flow.screen != .title { homeSavedLastRefreshAt = -Double.infinity }
    playfield.overlayHighlight = nil
    playfield.overlayReplayLine = nil
    playfield.overlayRetryLine = nil
    panel.isMenuMode = !flow.screen.isPlaying
    fitClassicDisplay()

    switch flow.screen {
    case .title:
      // Fan browsing sits over the title screen rather than replacing it.
      if fanScreen != .off {
        renderFanScreen()
        return
      }
      playfield.overlayShowsSettingsButton = true
      setStatus("")
      phase = .briefing
      playfield.phase = .briefing
      playfield.overlayShowsLemmings = !homeShowsPlay
      playfield.overlayTitle = L10n.text("LEMMINGS")
      preparedRecovery = nil
      menuRecoveryHeader = try? recoveryStore.latestHeader(profileID: ArcadeStore.shared.playingProfileID,
                                                            hotSeatID: ArcadeStore.shared.hotSeatID)
      let homeItems = homeMenuItems()
      if homeShowsPlay, !AppDistribution.isStore, !CreatorSpotlight.published().isEmpty {
        playfield.onCreatorSpotlight = { [weak self] in self?.presentCreatorSpotlights() }
      } else {
        playfield.onCreatorSpotlight = nil
      }
      playfield.overlayHomePlay = homeShowsPlay
      playfield.overlayHomeLeadingCount = homeItems.firstIndex { if case .browse = $0.action { return true }; return false } ?? homeItems.count
      playfield.overlayLines = homeItems.map(\.title)
      playfield.overlayHomeTitles = homeItems.map(\.menuTitle)
      playfield.overlayHomeGameCaptions = Dictionary(uniqueKeysWithValues: homeItems.enumerated().compactMap { index, item in
        guard let status = item.gameStatus else { return nil }
        return (index, [.init(item.menuTitle, .green), .init("  " + status, .blue)])
      })
      playfield.overlayHomeIcons = homeSupportIcons(for: homeItems)
      playfield.overlayHomeLogos = Dictionary(uniqueKeysWithValues: homeItems.enumerated().compactMap { index, item in
        switch item.action {
        case .browse(.lemmings2): return (index, GameFrontEnd.GameLogo.lemmings2)
        case .browse(.lemmings3): return (index, GameFrontEnd.GameLogo.lemmings3)
        default: return nil
        }
      })
      playfield.overlayFooter = nil
      // A hot seat names everyone in turn order, so the menu shows who is playing
      // rather than only whose campaign it is.
      playfield.overlayProfileInitials = ArcadeStore.shared.hotSeatIsActive
        ? ArcadeStore.shared.sessionProfiles.map(\.initials).joined(separator: " v ")
        : ArcadeStore.shared.records.activeProfile.initials
      playfield.overlayNextPlayerIndex = ArcadeStore.shared.hotSeatIsActive
        ? ArcadeStore.shared.sessionProfiles.firstIndex { $0.id == ArcadeStore.shared.playingProfileID }
        : nil
      launchChoice = max(0, min(launchChoice, playfield.homeActionCount - 1))
      playfield.overlayHighlight = launchChoice
      if !homeShowsPlay {
        showHomeSavedCounts()
        refreshHomeSavedCountsIfNeeded()
      }
      refreshHomeBackdrop()
      if !suppressLibraryTheme { playMusicForCurrentLevel() }

    case .rankSelect:
      phase = .briefing
      if !suppressLibraryTheme { playMusicForCurrentLevel() }
      playfield.phase = .briefing
      playfield.overlayShowsLemmings = false
      playfield.overlayTitle = L10n.text("Choose a rating")
      playfield.overlayLines = flow.ranks.map { rank in
        let done = flow.passedCount(inRank: rank.name)
        return "\(rank.name)  \(done)/\(rank.levelIndices.count)"
      }
      playfield.overlayHighlight = rankChoice
      playfield.overlayFooter = L10n.text("UP AND DOWN TO CHOOSE  *  ENTER TO START")

    case let .briefing(level):
      loadLevel(at: level)
      showBriefingOverlay()

    case .playing:
      stopMenuWorkForGameplay()
      phase = .playing
      playfield.phase = .playing
      playfield.overlayTitle = nil
      playfield.overlayLines = []
      playfield.overlayFooter = nil
      updateStatus()

    case let .results(_, saved, required, total):
      phase = .results
      playfield.phase = .results
      let rescued = total > 0 ? Int((Double(saved) / Double(total) * 100).rounded()) : 0
      let needed = total > 0 ? Int((Double(required) / Double(total) * 100).rounded()) : 0
      let passed = saved >= required
      playfield.overlayTitle = passed ? L10n.text("Level complete") : L10n.text("Not this time")
      playfield.overlayLines = [
        L10n.text("Rescued \(saved) of \(total)  (\(rescued)%)"),
        L10n.text("Needed \(required)  (\(needed)%)"),
        L10n.text("V WATCH REPLAY  *  S SAVE MOVIE"),
        L10n.text("R RETRY - SAVE MORE, USE LESS"),
      ]
      playfield.overlayReplayLine = 2
      playfield.overlayRetryLine = 3
      playfield.overlayFooter = passed
        ? L10n.text("CLICK OR PRESS ENTER TO CONTINUE")
        : L10n.text("Click or press Enter to try again")

    case let .rankComplete(rank):
      phase = .results
      playfield.phase = .results
      let total = flow.ranks.first(where: { $0.name == rank })?.levelIndices.count ?? 0
      let passed = flow.passedCount(inRank: rank)
      playfield.overlayTitle = passed == total ? L10n.text("\(rank) complete") : L10n.text("\(rank) run finished")
      playfield.overlayLines = [L10n.text("\(passed)/\(total) levels passed in this rating.")]
      playfield.overlayFooter = L10n.text("CLICK OR PRESS ENTER TO CONTINUE")

    case .gameComplete:
      phase = .results
      playfield.phase = .results
      let current = gamePicker.indexOfSelectedItem
      let name = dataSets.indices.contains(current) ? dataSets[current].set.name : L10n.text("Game")
      playfield.overlayTitle = L10n.text("\(name) complete")
      if launchMode == .quest, let title = activeTitle,
         case let .title(next) = library.next(after: title, mode: launchMode) {
        playfield.overlayLines = [L10n.text("Every rating is finished."), L10n.text("Next: \(next.displayName)")]
        playfield.overlayFooter = L10n.text("CLICK OR PRESS ENTER TO CONTINUE")
      } else {
        playfield.overlayLines = [L10n.text("Every rating is finished.")]
        playfield.overlayFooter = L10n.text("CLICK OR PRESS ENTER FOR THE GAME LIBRARY")
      }

    case .quitConfirm:
      phase = .results
      playfield.phase = .results
      playfield.overlayTitle = L10n.text("Quit?")
      playfield.overlayLines = [L10n.text("Progress is saved.")]
      playfield.overlayFooter = L10n.text("Q AGAIN TO QUIT  *  ESCAPE TO STAY")
    }
    playfield.needsDisplay = true
    panel.needsDisplay = true
  }

  private struct HandoverRetry {
    let hotSeatID: String
    let profileID: String
    let dataSetID: String
    let levelIndex: Int
  }
  private var handoverRetry: HandoverRetry?

  private var availableHandoverRetry: HandoverRetry? {
    guard let retry = handoverRetry, ArcadeStore.shared.hotSeatIsActive,
      retry.hotSeatID == ArcadeStore.shared.hotSeatID,
      retry.profileID == ArcadeStore.shared.playingProfileID else { return nil }
    return retry
  }

  private func retryPreviousHandoverLevel() {
    guard phase == .briefing, let retry = availableHandoverRetry,
      let dataSet = dataSetIndex(matching: retry.dataSetID),
      dataSets[dataSet].set.campaign.levels.indices.contains(retry.levelIndex) else { return }
    handoverRetry = nil
    if gamePicker.indexOfSelectedItem != dataSet {
      gamePicker.selectItem(at: dataSet)
      selectDataSet()
    }
    picker.selectItem(at: retry.levelIndex)
    levelChanged()
    if phase == .briefing { advancePhase() }
    isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
  }

  private func showBriefingOverlay() {
    guard let session, let flow else { return }
    phase = .briefing
    playfield.phase = .briefing
    let percent = session.total > 0
      ? Int((Double(session.required) / Double(session.total) * 100).rounded())
      : 0
    var lines = [
      L10n.plural("count.lemmings", count: session.total, one: "%ld lemming", other: "%ld lemmings"),
      L10n.text("Save \(session.required)  (\(percent)%)"),
      L10n.text("Release rate \(session.rate)"),
    ]
    if let seconds = session.remainingSeconds {
      lines.append(L10n.text("Time \(seconds / 60):\(String(format: "%02d", seconds % 60))"))
    }
    let title = campaign.flatMap { campaign -> String? in
      guard let index = flow.currentLevelIndex, index < campaign.levels.count else { return nil }
      return campaign.levels[index].level.title.trimmingCharacters(in: .whitespaces)
    }
    if let index = flow.currentLevelIndex, let campaign, campaign.levels.indices.contains(index) {
      lines += AmigaVersusCampaign.controllerRequirementLines(rank: campaign.levels[index].rank)
    }
    playfield.overlayTitle = title ?? L10n.text("Level")
    // A hot seat changes hands between levels, so the briefing has to say who is
    // holding the mouse before the level starts, not after the result. Solo play
    // shows nothing: there is nobody to tell apart.
    if ArcadeStore.shared.hotSeatIsActive,
       let turn = ArcadeStore.shared.playingProfile {
      lines.insert(L10n.text("YOUR TURN, \(turn.initials)"), at: 0)
      playfield.overlayTurnInitials = turn.initials
      if availableHandoverRetry != nil {
        playfield.overlayHandoverRetryTitle = L10n.text("Retry last level as \(turn.initials)")
      }
    }
    playfield.overlayLines = lines
    playfield.overlayFooter =
      L10n.text("\(flow.currentRank?.name ?? "") \(flow.currentNumber)   •   Click or space to begin   •   i: goals and hints")
    setStatus("")
  }

  private var nextNeoPackIdentity: LevelCatalogueIdentity? {
    guard let identity = currentNeoCatalogueIdentity,
      let pack = levelCatalogue.packs.first(where: { $0.id == identity.packID && $0.engine == identity.engine }),
      let index = pack.levels.firstIndex(where: { $0.identity == identity }),
      pack.levels.indices.contains(index + 1) else { return nil }
    return pack.levels[index + 1].identity
  }

  /// Moves past whichever screen is showing.
  private func advancePhase() {
    if let daily = forumDaily {
      if phase == .results { returnToLibrary() }
      else if phase == .briefing { startForumDaily(day: daily.mixed.utcDay) }
      return
    }
    if currentNxlvURL != nil {
      guard phase == .results else { return }
      if let round = weeklyPlaying { startWeeklyRescue(round); return }
      if sequencePlayingIdentity != nil, session?.didWin != true { retry(); return }
      if continuePlayingSequenceIfNeeded() { return }
      if let next = nextNeoPackIdentity { startBrowserLevel(next) }
      else { returnToLibrary() }
      return
    }
    if advanceFanPlay() { return }
    if advanceFanScreen() { return }
    guard var current = flow else { return }
    switch current.screen {
    case .title:
      if sequenceIsActive {
        returnToLibrary()
        return
      }
      let homeItems = homeMenuItems()
      if playfield.activateHomeSelection(launchChoice) { return }
      guard homeItems.indices.contains(launchChoice) else { return }
      switch homeItems[launchChoice].action {
      case .resumeSequence:
        resumeHomeSequence()
      case .resume:
        resumeMenuCheckpoint()
      case .fullQuest:
        if (try? playlistStore().resumableLearningJourney(hotSeatID: ArcadeStore.shared.hotSeatID)) != nil {
          resumeHomeSequence(journeyOnly: true)
        } else { openLevelBrowser(family: nil, showsJourney: true) }
      case .neoStarter, .neoReplay:
        playFirstLevel(browse: homeItems[launchChoice].action == .neoReplay)
      case .collections:
        presentLevelCollections()
      case .forumDaily:
        showForumDaily()
      case .play:
        showHomePlay(true)
      case .hotSeat:
        showHotSeatDestination()
      case .profile:
        showProfileHub()
      case .community:
        showCommunity()
      case .support:
        presentStoreSupport()
      case let .browse(family):
        if AppDistribution.isStore, !family.titles.isEmpty, homeContentStatus(family) == nil {
          showOwnedGameImport(promptForDownload: true)
          return
        }
        if family == .neolemmix, neoLemmixSources.isEmpty {
          chooseNeoLemmixPacks()
          return
        }
        openLevelBrowser(family: family)
      }
      return
    case .rankSelect:
      classicSelectionRecordsCampaignProgress = true
      current.selectRank(rankChoice)
    case .briefing:
      handoverRetry = nil
      current.beginPlaying()
      flow = current
      renderScreen()
      effects.play(.levelStart)
      if !restoringCheckpoint, let arcadeLevel {
        AnonymousTelemetry.shared.start(arcadeLevel, hotSeat: arcadeHotSeatID != nil,
                                        attemptID: arcadeRunID)
      }
      return
    case let .results(_, saved, required, _):
      if sequencePlayingIdentity != nil, saved < required {
        retry()
        return
      }
      if continuePlayingSequenceIfNeeded() { return }
      handoverRetry = nil
      if saved >= required, let hotSeatID = ArcadeStore.shared.hotSeatID, ArcadeStore.shared.hotSeatIsActive,
        let levelIndex = current.currentLevelIndex,
        dataSets.indices.contains(gamePicker.indexOfSelectedItem) {
        handoverRetry = HandoverRetry(hotSeatID: hotSeatID, profileID: ArcadeStore.shared.playingProfileID,
          dataSetID: dataSetID(dataSets[gamePicker.indexOfSelectedItem]), levelIndex: levelIndex)
      }
      current.acknowledgeResults(
        recordsCampaignProgress: classicSelectionRecordsCampaignProgress)
    case .rankComplete:
      current.acknowledgeRankComplete(
        recordsCampaignProgress: classicSelectionRecordsCampaignProgress)
    case .gameComplete:
      if advanceToNextTitle() { return }
      returnToLibrary()
      return
    case .quitConfirm: NSApplication.shared.terminate(nil)
    case .playing: return
    }
    flow = current
    saveProgress()
    renderScreen()
  }

  private func requestQuit() {
    if forumDaily != nil { returnToLibrary(); return }
    guard var current = flow else { return }
    current.requestQuit()
    flow = current
    renderScreen()
  }

  private func cancelQuit() {
    guard var current = flow else { return }
    current.cancelQuit()
    flow = current
    renderScreen()
  }

  private func moveMenuChoice(_ direction: String) {
    if flow?.screen == .title, fanScreen == .off, !fanPlaying,
       let index = playfield.homeSelection(from: launchChoice, direction: direction) {
      playfield.clearPointer()
      launchChoice = index
      renderScreen()
      return
    }
    moveRankChoice(direction == "up" || direction == "left" ? -1 : 1)
  }

  private func moveRankChoice(_ delta: Int) {
    if fanPlaying { return }
    if moveFanChoice(delta) { return }
    if let flow, flow.screen == .title {
      let count = homeMenuItems().count
      guard count > 0 else { return }
      launchChoice = (launchChoice + delta + count) % count
      renderScreen()
      return
    }
    guard let flow, flow.screen == .rankSelect, !flow.ranks.isEmpty else { return }
    rankChoice = (rankChoice + delta + flow.ranks.count) % flow.ranks.count
    renderScreen()
  }

  /// Carries a completed release into the first rating of the next installed
  /// release. The game picker remains a direct chapter selector at all times.
  private func advanceToNextTitle() -> Bool {
    saveProgress()
    guard let title = activeTitle,
          case let .title(next) = library.next(after: title, mode: launchMode) else { return false }
    launchTitle(next)
    return true
  }

  /// Builds the status bar image from the imported panel graphics.
  private func makePanelImage(assetsOverride: ClassicMainDATAssets? = nil) -> CGImage? {
    guard let graphics = (assetsOverride ?? assets)?.panel else { return nil }
    let bytes = graphics.rgba(using: ClassicLemmingPalette.panelVGA)
    guard !bytes.isEmpty, let provider = CGDataProvider(data: bytes as CFData) else { return nil }
    return CGImage(
      width: graphics.width, height: graphics.height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: graphics.width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  private func makeImage(width: Int, height: Int, rgba: [UInt8]) -> CGImage? {
    guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  private func syncPanelViewport() {
    effects.setViewport(playfield.soundViewport)
    panel.terrainImage = playfield.levelImage
    panel.visibleLevelRect = playfield.precisionVisibleLevelRect
    panel.needsDisplay = true
  }

  private func setStatus(_ text: String) {
    panel.gameplayStatus = nil
    panel.statusText = text
    panel.needsDisplay = true
  }

  // MARK: - Run loop

  private func startTimer() {
    timer?.invalidate()
    lastStepTime = nil
    timer = Timer.scheduledTimer(withTimeInterval: displayInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.step() }
    }
  }

  /// Show the attempt owner, even when another player is queued for the next turn.
  private func refreshTurnDisplay() {
    let store = ArcadeStore.shared
    let turn = store.hotSeatIsActive ? store.records.profile(arcadeProfileID) : nil
    playfield.turnInitials = turn?.initials
    playfield.turnPortrait = turn?.portrait
  }

  /// Where the player is in the journey, on the right of the status strip.
  /// Rank position, rescue progress against the target, the best known result
  /// for this level, and the play style the run is shaping into.
  private func refreshProgressText() {
    guard phase == .playing, let session, !sequelIsActive else {
      panel.progressText = ""
      return
    }
    var parts: [String] = []
    if isLearningJourneyActive, let journey = LearningJourneyLibrary.journey,
      let index = journey.lessons.firstIndex(where: { $0.entry.identity == sequencePlayingIdentity }) {
      parts.append(L10n.text("JOURNEY \(index + 1)/\(journey.lessons.count)"))
    } else if let run = sequencePlaylistStore?.activeRun, run.currentEntry.identity == sequencePlayingIdentity {
      parts.append(L10n.text("LEVEL \(run.currentIndex + 1)/\(run.entries.count)"))
    } else if fanPlaying, let entry = fanQueue.indices.contains(fanQueueIndex) ? fanQueue[fanQueueIndex] : nil,
      let index = fanEntries.firstIndex(where: { $0.file == entry.file && $0.section == entry.section }) {
      parts.append(L10n.text("LEVEL \(index + 1)/\(fanEntries.count)"))
    } else if !fanPlaying, currentNxlvURL == nil, let flow, let rank = flow.currentRank {
      parts.append("\(rank.name.uppercased()) \(flow.currentNumber)/\(rank.levelIndices.count)")
    }
    if let conditions = arcadeLevel?.conditions {
      let best = ArcadeStore.shared.records.trolley.maximum(
        conditions: conditions, assisted: session.usedRewind)
      if best.isRescueTarget, let value = best.value {
        // Proven maximum and merely best observed are different claims, so the
        // panel does not present one as the other.
        let proven = best.status == TrolleyMaximumStatus.verified
        parts.append("\(proven ? L10n.text("BEST") : L10n.text("KNOWN")) \(value)")
      }
    }
    panel.progressText = parts.joined(separator: "   ")
  }

  @discardableResult private func advanceFreshLevelStart(seconds: Double, visible: Bool) -> Bool {
    guard phase == .playing, playfield.startCountdown.isActive else { return false }
    if playfield.startCountdown.advance(seconds: seconds, visible: visible) {
      isPaused = false; panel.isPaused = false; panel.needsDisplay = true
      effects.play(.ready)
    }
    playfield.needsDisplay = true
    accumulator = 0
    return true
  }

  private func step(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    let frameStarted = ProcessInfo.processInfo.systemUptime
    defer {
      if !sequelIsActive, phase == .playing, !isPaused {
        MacFXPerformance.shared.recordCPU(ProcessInfo.processInfo.systemUptime - frameStarted)
      }
    }
    gameplayKeyboard?.refreshNavigationControl()
    updateFailureMood(at: now)
    refreshTurnDisplay()
    refreshProgressText()
    refreshHomeBackdrop()
    // Limit catch-up after sleep or a long modal interaction.
    let wallElapsed = max(0, lastStepTime.map { now - $0 } ?? displayInterval)
    let elapsed = min(0.25, wallElapsed)
    lastStepTime = now
    speedControl.update(at: now, active: phase == .playing && !sequelIsActive && !GameScreen.shared.isPresented && session?.isComplete == false)
    panel.isFastForward = isFastForward
    panel.speedChoiceLabel = speedControl.choiceLabel
    panel.speedLabel = speedControl.panelLabel
    panel.variableSpeedEnabled = speedControl.variableEnabled
    playfield.speedMultiplier = speedControl.multiplier
    playfield.advanceSelectionFade(at: now)
    if cloudProgress?.state == .deferred, cloudCanImport { cloudProgress?.requestSync() }
    if cloudAuthentication != nil { presentCloudAuthentication() }
    // Wait until the launch window has drawn. Capture before then can trap the
    // pointer in a window the player cannot see.
    if !sequelIsActive {
      GameScreen.shared.capturePointer(in: window, enabled: !preparingLaunch
        && settings.confinePointer && !playfield.usesControllerPointer
        && (phase != .playing || isPaused || GameScreen.shared.isPresented || session?.isComplete == true))
    }
    // Settle the display before an open page can suspend the simulation.
    applyDisplayMode()
    guard !sequelIsActive, !GameScreen.shared.isPresented else {
      screenFlash.setSuperSpeed(false,in:screenFlash.bounds,immediate:true)
      pointerCapture.reset()
      accumulator = 0; return
    }
    if let root = window.contentView, screenFlash.superview !== root {
      screenFlash.removeFromSuperview()
      screenFlash.frame = root.bounds
      screenFlash.autoresizingMask = [.width, .height]
      root.addSubview(screenFlash)
    }
    let superSpeed = !playfield.reduceMotion && settings.hdEffectsEnabled && isFastForward && !isPaused && phase == .playing && session?.isComplete == false
    playfield.isFastForward = superSpeed
    playfield.updateSpeedTrails()
    let speedField = tubeIsActive
      ? CGRect(x:0,y:0,width:screenFlash.bounds.width,height:screenFlash.bounds.height*0.8)
      : screenFlash.convert(playfield.bounds,from:playfield)
    screenFlash.setSuperSpeed(superSpeed,in:speedField,immediate:!superSpeed, multiplier: speedControl.multiplier)
    updatePointerCapture()
    applyEdgeScroll()
    // Menus animate even though the level clock is stopped.
    if phase != .playing, playfield.overlayShowsLemmings || playfield.homeBackdropIsRevealing {
      playfield.advanceHomeBackdrop(seconds: elapsed)
      if !playfield.menuMotionReduced { playfield.overlayFrame &+= 1 }
      playfield.needsDisplay = true
    }
    if tubeIsActive {
      let wanted = CGRect(
        x: 0, y: 0, width: 640, height: 320)
      if playfield.frame != wanted {
        playfield.frame = wanted
        playfield.viewport.viewSize = wanted.size
      }
      if let frame = composeNativeFrame() {
        crtView.setSource(frame, flashes: playfield.hdrFlashes, selection: playfield.selectionEffect)
      }
    }
    effects.setViewport(playfield.soundViewport)
    if let session, phase == .playing { updateDJTelemetry(session) }
    if advanceFreshLevelStart(seconds: elapsed, visible: window.isKeyWindow) { return }
    if needsAttemptMusic, phase == .playing, !isPaused, session?.isComplete == false {
      needsAttemptMusic = false
      playMusicForCurrentLevel()
    }
    guard phase == .playing, let session else { return }
    // A nuke before any release completes the run without a tick.
    if session.isComplete { finishSessionIfNeeded(); return }
    guard !isPaused else { return }

    // Each ruleset states its own logic rate. Whole ticks only, so timing does
    // not drift with the display.
    let interval = 1.0 / Double(session.ticksPerSecond)
    let previousTick = session.currentTick
    accumulator += elapsed * speedControl.multiplier
    var advanced = false
    runMovie.beginCaptureBatch(reuseFrames: speedControl.multiplier > 1)
    defer { runMovie.endCaptureBatch() }
    let inputDeadline = ProcessInfo.processInfo.systemUptime + speedControl.simulationBudget
    while accumulator >= interval {
      accumulator -= interval
      let before = session.remainingSeconds
      let previousExplosions = !playfield.reduceMotion && settings.cinematicExplosionsEnabled
        ? Set(session.lemmings.filter { $0.pose == .explosion }.map(\.id)) : []
      let previousRate = (session as? NeoLemmixSession)?.simulation.spawnInterval ?? session.rate
      session.tick()
      completeRateFeedback(from: previousRate, session: session)
      playfield.updateSpeedTrails()
      countdownWarning.reset(seconds: before)
      if countdownWarning.update(seconds: session.remainingSeconds) { effects.play(.timerWarning) }
      flashExplosions(previous: previousExplosions)
      let fuse = session.isNuking ? session.lemmings.lazy.compactMap(\.countdown).min() : nil
      haptics.update(nuking: session.isNuking, tick: session.currentTick, cues: session.lastPositionedCues,
        viewport: playfield.soundViewport, secondsToBlast: fuse.map { Double($0) / Double(session.ticksPerSecond) })
      effects.play(session.lastPositionedCues)
      captureReplayFrame()
      advanced = true
      if session.isComplete { break }
      if ProcessInfo.processInfo.systemUptime >= inputDeadline + runMovie.batchCompositionSeconds { break }
    }
    if !session.isComplete {
      speedControl.observeThroughput(elapsed: wallElapsed, ticks: session.currentTick - previousTick,
        ticksPerSecond: Double(session.ticksPerSecond))
    }
    guard advanced else { return }
    updateFailureMood()
    saveRunCheckpoint()

    panel.terrainImage = playfield.levelImage
    playfield.needsDisplay = true
    panel.needsDisplay = true
    updateStatus()
    finishSessionIfNeeded()
  }

  private func flashExplosions(previous: Set<Int>) {
    guard !playfield.reduceMotion, settings.cinematicExplosionsEnabled, let session else { return }
    let fresh = session.lemmings.filter { $0.pose == .explosion && !previous.contains($0.id) }
    let cores = fresh.map { CGRect(x: $0.x - 3, y: $0.y - 9, width: 6, height: 6) }
    guard !cores.isEmpty else { return }
    screenFlash.pulse(cores: cores, fullScreen: true) { [weak self] world in
      guard let self else { return nil }
      let point = self.playfield.viewport.viewPoint(fromLevel: CGPoint(x: world.midX, y: world.midY))
      let centre: CGPoint
      if self.tubeIsActive {
        guard let curved = self.crtView.viewPoint(fromSource: point) else { return nil }
        centre = self.screenFlash.convert(curved, from: self.crtView)
      } else { centre = self.screenFlash.convert(point, from: self.playfield) }
      return CGRect(x: centre.x - 3, y: centre.y - 3, width: 6, height: 6)
    }
  }

  private func captureReplayFrame() {
    guard phase == .playing, runMovie.recorder != nil else { return }
    #if PERFORMANCE_TESTS
    let captureStarted = ProcessInfo.processInfo.systemUptime
    defer { replayCaptureSeconds += ProcessInfo.processInfo.systemUptime - captureStarted }
    #endif
    let musicURL = dj.isPlaying ? dj.currentURL : soundtrack.isPlaying ? soundtrack.currentURL : music.isRunning ? music.currentURL : nil
    runMovie.setMusic(url: musicURL, gain: audioMuted || settings.music == .silent ? 0 : Float(settings.musicVolume))
    let fieldHeight = tubeIsActive ? replaySize.height * 0.8
      : replaySize.height * playfield.bounds.height / max(1, playfield.bounds.height + panel.bounds.height)
    runMovie.capture(ReplayFrameCapture.image(size: replaySize) {
      updateFailureMood()
      updateStatus()
      ReplayFrameCapture.draw(playfield, in: CGRect(x: 0, y: 0, width: replaySize.width, height: fieldHeight))
      ReplayFrameCapture.draw(panel, in: CGRect(x: 0, y: fieldHeight, width: replaySize.width, height: replaySize.height - fieldHeight))
    }, finalTick: session?.isComplete == true)
  }

  @objc private func reviewLastGame() {
    if let nativeL2Window { nativeL2Window.reviewReplay(); return }
    if let nativeL3Window { nativeL3Window.reviewReplay(); return }
    guard phase == .results, session?.isComplete == true else { return }
    runMovie.review()
  }
  @objc private func openReplayMovie() {
    let paused = isPaused
    let interruption = gameplayKeyboard?.interruptionCount
    let previousSession = session
    var resumeSequel: (() -> Void)?
    ReplayMovieWindow.shared.openMovie(onOpen: { [weak self] in
      guard let self else { return }
      self.isPaused = true; self.panel.isPaused = true
      self.music.suspendOutput(); self.soundtrack.suspendOutput(); self.dj.suspendOutput(); self.effects.suspendOutput()
      resumeSequel = self.nativeL2Window?.suspendForReplay() ?? self.nativeL3Window?.suspendForReplay()
    }, onClose: { [weak self] in
      guard let self else { return }
      resumeSequel?()
      if self.session === previousSession {
        self.isPaused = paused || self.gameplayKeyboard?.interruptionCount != interruption
        self.panel.isPaused = self.isPaused
      }
      try? self.music.resumeOutput(); self.soundtrack.resumeOutput(); self.dj.resumeOutput(); try? self.effects.resumeOutput()
      self.lastStepTime = nil
    })
  }

  private func leaderboardReplayContext() -> LeaderboardReplayContext? {
    guard let conditions = arcadeLevel?.conditions else { return nil }
    let initial: ActionReplayState
    if let classic = session as? ClassicSession { initial = .classic(classic.initialSimulation) }
    else if let neo = session as? NeoLemmixSession { initial = .neolemmix(neo.recovery.initialState) }
    else { return nil }
    let scene = playfield.classicScene, macScene = playfield.macScene, macArtwork = playfield.macArtwork
    let assets = playfield.assets, palette = playfield.palette, image = playfield.levelImage
    let imageScale = playfield.imageScale, viewport = playfield.viewport
    let width = session!.levelWidth, height = session!.levelHeight
    return LeaderboardReplayContext(conditions: conditions.fingerprint, initial: initial, makeField: {
      let field = PlayfieldView(frame: .zero)
      field.classicScene = scene; field.macScene = macScene; field.macArtwork = macArtwork
      field.assets = assets; field.palette = palette; field.levelImage = image; field.imageScale = imageScale
      field.viewport = viewport; field.presentsHDR = false
      let render: (ActionReplayState) -> Void = { state in
        switch state {
        case .classic(let game): field.session = ClassicSession(simulation: game, width: width, height: height)
        case .neolemmix(let game): field.session = NeoLemmixSession(simulation: game, width: width, height: height)
        default: return
        }
        field.viewport.viewSize = field.bounds.size
        field.viewport.zoom = max(1, field.bounds.height / Double(height))
      }
      return (field, render)
    }, suspend: { [weak self] in
      guard let self else { return {} }
      let paused = self.isPaused
      self.isPaused = true; self.panel.isPaused = true
      self.music.suspendOutput(); self.soundtrack.suspendOutput(); self.dj.suspendOutput(); self.effects.suspendOutput()
      return { [weak self] in
        guard let self else { return }
        self.isPaused = paused; self.panel.isPaused = paused; self.lastStepTime = nil
        try? self.music.resumeOutput(); self.soundtrack.resumeOutput(); self.dj.resumeOutput(); try? self.effects.resumeOutput()
      }
    })
  }

  private func finishSessionIfNeeded() {
    guard phase == .playing, let session, session.isComplete else { return }
    if forumDaily != nil { finishForumDaily(); return }
    if let identity = sequencePlayingIdentity, let runID = sequencePlaylistStore?.activeRun?.id {
      recordSequenceWin(completed: identity, runID: runID, won: session.didWin)
    }
    if let conditions = arcadeLevel?.conditions,
       ArcadeStore.shared.solutionTargetIsPending(for: conditions) { return }
    if let arcadeLevel {
      AnonymousTelemetry.shared.finish(arcadeLevel, hotSeat: arcadeHotSeatID != nil,
                                       attemptID: arcadeRunID, won: session.didWin, saved: session.saved)
    }
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffTask = nil
    legacyMusicHandoffPosition = nil
    updateDJTelemetry(session)
    resultMusic.begin(attempt: arcadeRunID)
    let recordsPlayerArtifacts = sequencePlayingIdentity == nil
    runMovie.finish()
    do { try recoveryStore.clear(arcadeRunID) } catch { setStatus(L10n.text("Could not clear completed checkpoint: \(error.localizedDescription)")) }
    if let arcadeLevel {
      if recordsPlayerArtifacts,
         let classic = session as? ClassicSession, classic.didWin {
        let index = picker.indexOfSelectedItem
        let entry = !fanPlaying && currentNxlvURL == nil && campaign?.levels.indices.contains(index) == true
          ? campaign?.levels[index] : nil
        ClassicRouteRecorder.record(session: classic, level: arcadeLevel,
          title: entry?.level.title.trimmingCharacters(in: .whitespaces) ?? arcadeLevel.title, rank: entry?.rank ?? L10n.text("Fan"), number: entry?.number ?? max(1, index + 1)) { [weak self] error in
            self?.setStatus(L10n.text("Could not save the input route: \(error)"))
          }
      }
      let run = ArcadeRun(id: arcadeRunID, profileID: arcadeProfileID,
        level: arcadeLevel, saved: session.saved, didWin: session.didWin, skills: session.skillAssignments,
        seconds: Double(session.currentTick) / Double(session.ticksPerSecond), assisted: session.usedRewind,
        telemetry: TrolleyCapture.telemetry(session))
      if let classic = session as? ClassicSession,
         let commands = try? classic.recoveryEvents.map(LeaderboardActionReplay.Command.classic) {
        ArcadeStore.shared.preserveHotSeatGhost(run: run, sessionID: arcadeHotSeatID,
          initial: .classic(classic.initialSimulation), final: .classic(classic.simulation), commands: commands)
      } else if let neo = session as? NeoLemmixSession {
        ArcadeStore.shared.preserveHotSeatGhost(run: run, sessionID: arcadeHotSeatID,
          initial: .neolemmix(neo.recovery.initialState), final: .neolemmix(neo.simulation),
          commands: neo.recovery.inputs.map(LeaderboardActionReplay.Command.neo))
      }
      PrecisionZoomController.shared.finish(attemptID: arcadeRunID, didWin: session.didWin)
      arcadeReport = ArcadeStore.shared.record(run)
      syncPrecisionZoom()
      if recordsPlayerArtifacts, let report = arcadeReport {
        runMovie.preserveRecord(report)
        if let classic = session as? ClassicSession,
           let commands = try? classic.recoveryEvents.map(LeaderboardActionReplay.Command.classic) {
          ArcadeStore.shared.preserveActions(run: run, initial: .classic(classic.initialSimulation),
            final: .classic(classic.simulation), commands: commands)
        } else if let neo = session as? NeoLemmixSession {
          ArcadeStore.shared.preserveActions(run: run, initial: .neolemmix(neo.recovery.initialState),
            final: .neolemmix(neo.simulation), commands: neo.recovery.inputs.map(LeaderboardActionReplay.Command.neo))
        }
      }
    }
    defer { presentArcadeResult() }
    if fanPlaying {
      showFanResults()
      return
    }
    if currentNxlvURL != nil {
      showFanResults()
      return
    }
    let recordsCampaignProgress = recordsPlayerArtifacts
      && classicSelectionRecordsCampaignProgress
    if recordsCampaignProgress { recordCompletion(session) }
    if var current = flow {
      current.finishLevel(
        saved: session.saved,
        required: session.required,
        total: session.total,
        recordsCampaignProgress: recordsCampaignProgress)
      flow = current
      if recordsCampaignProgress { saveProgress() }
      renderScreen()
    }
  }

  private func updatePointerCapture() {
    guard let root = window.contentView else { pointerCapture.reset(); return }
    let active = settings.confinePointer && !playfield.usesControllerPointer && phase == .playing && !isPaused
      && session?.isComplete == false && !GameScreen.shared.isPresented
    guard let point = pointerCapture.update(in: root, active: active) else { return }
    if GameCursor.isOverSystemControl(at: point, in: root)
      || gameplayKeyboard?.navigationFrame(in: root)?.contains(point) == true {
      GameCursor.controlCursor().set(); playfield.clearPointer(); return
    }
    if tubeIsActive {
      let viewPoint = crtView.convert(point, from: root)
      crtView.updateSystemCursor(at: viewPoint)
      if let source = crtView.sourcePoint(from: viewPoint, clampingToImage: true) {
        tubeMove(source)
      }
    } else {
      let gameplayRect = playfield.phase == .playing
        ? root.convert(playfield.bounds, from: playfield)
        : nil
      GameCursor.update(at: point, hidingInside: gameplayRect,
        controlScale: playfield.phase == .playing ? panel.controlCursorScale : nil)
      let local = playfield.convert(point, from: root)
      if playfield.bounds.contains(local) { playfield.handleMove(to: local) }
      else { playfield.clearPointer() }
    }
  }

  private func applyEdgeScroll() {
    guard phase == .playing, window.isKeyWindow, NSApp.isActive, let delta = playfield.edgeScrollVector, delta != .zero else { return }
    playfield.viewport.scroll(dx: delta.x, dy: delta.y)
    playfield.needsDisplay = true
    syncPanelViewport()
  }

  private func recordCompletion(_ session: any GameSession) {
    defer { ArcadeStore.shared.notifyProgressChanged() }
    guard currentNxlvURL == nil else { return }
    progress.record(
      levelIndex: picker.indexOfSelectedItem, saved: session.saved, required: session.required)
    if let data = try? progress.encoded() {
      UserDefaults.standard.set(data, forKey: ArcadeStore.shared.progressKey(progressKey))
    }
    guard session.didWin, arcadeLevel?.conditions?.bonusSkillID == nil,
      dataSets.indices.contains(gamePicker.indexOfSelectedItem),
      let title = dataSets[gamePicker.indexOfSelectedItem].set.title,
      let campaign
    else { return }
    let earned = achievements.recordWin(
      title: title,
      levelIndex: picker.indexOfSelectedItem,
      levelCount: campaign.levels.count)
    if let data = try? JSONEncoder().encode(achievements) {
      UserDefaults.standard.set(data, forKey: ArcadeStore.shared.progressKey(achievementProgressKey))
    }
    achievementsWindow.update(progress: achievements)
    if !earned.isEmpty {
      setStatus(L10n.text("Achievement unlocked: \(earned.map(\.title).joined(separator: ", "))"))
    }
  }

  private func updateStatus() {
    guard let session else { return }
    var parts = [
      L10n.text("Out \(session.released)/\(session.total)"),
      L10n.text("Home \(session.saved)/\(session.required)") + " (\(session.saved * 100 / max(1, session.total))%)",
      "\(session.rateLabel) \(session.rate)",
    ]
    let active = session.activeCount
    let deathCounter = FailureMoodDecision.deathCounter(
      saved: session.saved, active: active,
      unreleased: session.total - session.released, required: session.required, total: session.total,
      isComplete: session.isComplete, didWin: session.didWin)
    playfield.deathCountdownText = deathCounter.visible
    playfield.deathCountdownAccessibilityText = deathCounter.accessibility
    parts.append(deathCounter.visible)
    if let seconds = session.remainingSeconds {
      parts.append(L10n.text("Time \(seconds / 60):\(String(format: "%02d", seconds % 60))"))
    }
    if isFastForward { parts.append(L10n.text("SPEED \(speedControl.label.replacingOccurrences(of: "×", with: "X"))")) }
    if session.isNuking { parts.append(L10n.text("NUKING")) }
    if forumDaily != nil { parts.append(L10n.text("Daily Challenge")) }
    if session.isComplete {
      parts.append(forumDaily != nil ? L10n.text("Daily Challenge") : session.didWin ? L10n.text("COMPLETE — press N") : L10n.text("FAILED — press R"))
    }
    setStatus(parts.joined(separator: "   "))
    panel.gameplayStatus = (.init(tick: 0, released: session.released, total: session.total,
      saved: session.saved, required: session.required, remainingSeconds: session.remainingSeconds,
      releaseRate: session.rate, isComplete: session.isComplete, didWin: session.didWin,
      isEndingRun: session.isNuking, skills: [], attemptScore: session.attemptScore),
      .init(lostCount: max(0, session.released - session.saved - active),
      deathCounter: deathCounter, engineIdentifier: session is NeoLemmixSession ? "neo-interval" : "classic",
      clockLimitSeconds: panel.clockLimitSeconds))
  }

  // MARK: - Commands

  private func handle(_ button: PanelButton) {
    guard let session else { return }
    switch button {
    case .rateDown, .rateUp:
      let oldRate = session.rate
      session.adjustRate(by: button == .rateDown ? -1 : 1)
      rateFeedback(from: oldRate, session: session)
    case let .skill(index):
      panel.selectedSkillIndex = index
      gameplayKeyboard?.showControlTip(.assignment)
      // The gameplay reticle owns the selected-skill artwork. Redraw it as
      // soon as the panel selection changes, including while the run is paused.
      playfield.needsDisplay = true
      panel.needsDisplay = true
    case .pause: togglePause()
    case .fastForward: toggleFastForward()
    case .nuke:
      guard forumDaily == nil || (session as? NeoLemmixSession)?.forumAllowsNuke == true else { return }
      if session.canUndoNuke {
        session.undoNuke()
        haptics.seek(nuking: session.isNuking, tick: session.currentTick)
        screenFlash.clear()
        accumulator = 0; lastStepTime = nil
      } else {
        session.nuke()
        haptics.update(nuking: session.isNuking, tick: session.currentTick, cues: session.lastPositionedCues,
          viewport: playfield.soundViewport)
        effects.play(session.lastPositionedCues)
        playfield.startCountdown.cancel()
        finishSessionIfNeeded()
      }
      updateFailureMood()
      playfield.needsDisplay = true
      panel.needsDisplay = true
    }
    updateStatus()
  }

  private func setGameplayRateLimit(maximum: Bool) {
    guard phase == .playing, let session, !session.isComplete else { return }
    let oldRate = session.rate
    session.setRateLimit(maximum: maximum)
    rateFeedback(from: oldRate, session: session)
    playfield.needsDisplay = true
    updateStatus()
  }

  private var pendingRateFeedback = false
  private func rateFeedback(from oldRate: Int, session: any GameSession) {
    if session is NeoLemmixSession { pendingRateFeedback = true }
    else if session.rate != oldRate { effects.playReleaseRate(session.rate) }
    panel.needsDisplay = true
  }

  private func completeRateFeedback(from oldRate: Int, session: any GameSession) {
    guard pendingRateFeedback else { return }
    pendingRateFeedback = false
    if session.rate != oldRate {
      effects.playReleaseRate(99 - (session.rate - NeoLemmixRules.minimumSpawnInterval))
    }
  }

  private func toggleFastForward() {
    guard phase == .playing, let session, !session.isComplete else { return }
    speedControl.tap()
    panel.isFastForward = isFastForward
    lastStepTime = nil
    panel.needsDisplay = true
    updateStatus()
  }

  private func interruptGameplay() {
    saveRunCheckpoint(immediately: true)
    guard phase == .playing, !sequelIsActive, session?.isComplete == false else { return }
    isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
    userPausedMusic = false; music.suspendOutput(); soundtrack.suspendOutput(); dj.suspendOutput()
    pointerCapture.reset(); panel.handlePointerUp(); playfield.clearPointer()
    haptics.pause()
    screenFlash.clear(); effects.silence(); panel.needsDisplay = true; updateStatus()
  }

  private func applyUserMusicPause() {
    userPausedMusic = isPaused
    if isPaused {
      music.suspendOutput(rhythmOnly: settings.pauseMusicBeatOnly, immediately: !settings.gameplayMusicMotionEnabled)
      soundtrack.suspendOutput(rhythmOnly: settings.pauseMusicBeatOnly, immediately: !settings.gameplayMusicMotionEnabled)
      dj.suspendOutput(rhythmOnly: settings.pauseMusicBeatOnly, immediately: !settings.gameplayMusicMotionEnabled)
    }
  }

  private func togglePause() {
    if playfield.startCountdown.isActive {
      playfield.startCountdown.cancel()
      isPaused = false; playfield.needsDisplay = true
    }
    saveRunCheckpoint(immediately: true)
    isPaused.toggle()
    accumulator = 0
    userPausedMusic = isPaused
    panel.isPaused = isPaused
    panel.needsDisplay = true
    if isPaused {
      applyUserMusicPause()
      effects.silence()
    } else {
      if phase == .playing { session?.resumeFromRewind() }
      rewindOriginTick = nil
      playfield.endRewindCue()
      do { try music.resumeOutput(vinylSpinUp: settings.gameplayMusicMotionEnabled) }
      catch { setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)")) }
      soundtrack.resumeOutput(vinylSpinUp: settings.gameplayMusicMotionEnabled)
      dj.resumeOutput(vinylSpinUp: settings.gameplayMusicMotionEnabled)
      do { try effects.resumeOutput() }
      catch { setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)")) }
      lastStepTime = nil
    }
  }

  private func assign(_ id: Int) {
    panel.resetNukeGesture()
    guard let session else { return }
    let rejection = session.assign(skillIndex: panel.selectedSkillIndex, to: id)
    playfield.needsDisplay = true
    panel.needsDisplay = true
    if let rejection {
      let lemming = session.lemmings.first(where: { $0.id == id })
      playfield.assignmentHighlight.showNotice(rejection, in: playfield)
      if let lemming {
        effects.play(.actionRejected, at: GameplaySoundPoint(x: Double(lemming.x), y: Double(lemming.y)))
      }
    } else {
      playfield.assignmentHighlight.clearNotice()
      playfield.didAssign(to: id)
      assignmentFocus.record(id: id, skill: panel.selectedSkillIndex, tick: session.currentTick)
      // The click is acknowledged straight away rather than on the next tick,
      // so the sound lands with the press.
      effects.play(session.lastPositionedCues)
      updateStatus()
    }
  }

  // MARK: - Music

  @objc private func chooseMusic() {
    cancelLevelSelectionLoading()
    Task { @MainActor in
      guard let url = await pickDirectory(L10n.text("Choose a folder of ProTracker .mod files.")) else { return }
      UserDefaults.standard.set(url.path, forKey: musicPathKey)
      music.loadLibrary(at: url)
      if music.library.isEmpty {
        setStatus(L10n.text("No .mod files were found in that folder."))
      } else {
        startedMusicIdentity = nil
        playMusicForCurrentLevel()
      }
    }
  }

  @objc private func chooseSounds() {
    cancelLevelSelectionLoading()
    Task { @MainActor in
      let openPanel = NSOpenPanel()
      openPanel.canChooseFiles = true
      openPanel.canChooseDirectories = false
      openPanel.allowedFileTypes = ["dsk", "img", "dmg", "hfs"]
      openPanel.message = L10n.text("Choose a Macintosh Lemmings disk image.")
      guard let url = await chooseResourceFile(openPanel) else { return }
      UserDefaults.standard.set(url.path, forKey: macImageKey)
      loadSoundEffects(from: url)
    }
  }

  /// The Macintosh release names its sounds, so they bind without guessing.
  private func loadSoundEffects(from url: URL) {
    do {
      let amiga = GameResources.resourceURL?.appendingPathComponent("Ports/amiga_extracted/lemmings")
      let loaded = try effects.loadMacintoshSounds(imageURL: url, amigaFallbackDirectory: amiga,
        supplementDirectory: GameResources.resourceURL?.appendingPathComponent("Sounds"))
      setStatus(L10n.text("Loaded \(loaded.count) sound effects."))
    } catch {
      setStatus(L10n.text("Sound effects: \(error)"))
    }
  }

  /// Loads the bank the chosen sound source names.
  ///
  /// Each source owns the whole set, so switching replaces every effect rather
  /// than mixing two machines together.
  private func loadSoundEffects(for source: ClassicSoundSource) {
    switch source {
    case .macintoshResources:
      let custom = UserDefaults.standard.string(forKey: macImageKey).map { URL(fileURLWithPath: $0) }
      guard let image = custom ?? BundledGameResources.macintoshSoundImage(in: GameResources.bundle) else { return }
      loadSoundEffects(from: image)
    case .amigaVoices:
      guard let root = GameResources.resourceURL else { return }
      let directory = root.appendingPathComponent("Ports/amiga_extracted/lemmings")
      do {
        let loaded = try effects.loadAmigaSounds(directory: directory, macintoshFallbackImage: BundledGameResources.macintoshSoundImage(in: GameResources.bundle),
          supplementDirectory: root.appendingPathComponent("Sounds"))
        setStatus(L10n.text("Loaded \(loaded.count) Amiga sound effects."))
      } catch {
        setStatus(L10n.text("Amiga sound effects: \(error)"))
      }
    default:
      break
    }
  }

  @objc private func toggleMute() {
    audioMuted.toggle()
    UserDefaults.standard.set(audioMuted, forKey: "AudioMuted")
    applyAudioSettings()
    updateMusicButtons()
  }

  @objc private func toggleMusicPreset() {
    var updated = settings
    updated.musicStyle = settings.musicStyle == .modern ? .faithful : .modern
    apply(updated)
  }

  private func updateMusicButtons() {
    muteItem?.state = audioMuted ? .on : .off
    presetItem?.state = music.usesModernPreset ? .on : .off
  }

  /// Every folder of recordings beside the modules is one soundtrack.
  ///
  /// The player adds these. A folder of Amiga rips, a console version or a
  /// remix all work the same way, and each appears in the settings by name.
  private func loadSoundtracks() {
    guard let root = GameResources.resourceURL?.appendingPathComponent("Music") else { return }
    soundtrackLibrary = SoundtrackPlayer.soundtracks(at: root)
    if let resources = Bundle.main.resourceURL {
      var tracks: [URL] = []
      for path in ["Music", "AlternativeAssets/Music"] {
        let directory = resources.appendingPathComponent(path)
        for (name, files) in SoundtrackPlayer.soundtracks(at: directory)
          where name == "Lix" || name.hasPrefix("Lix/") {
          tracks += files.filter { $0.standardizedFileURL.path.hasPrefix(directory.standardizedFileURL.path + "/") }
        }
      }
      if !tracks.isEmpty { soundtrackLibrary["Lix"] = Array(Set(tracks)).sorted { $0.path < $1.path } }
    }
    reloadDJLibrary()

  }

  @objc private func musicLibrariesChanged() {
    loadSoundtracks()
    settingsWindow?.update(options: settingsOptions(), settings: settings)
    nativeL2Window?.setAudioSettings(settings, muted: audioMuted)
    nativeL3Window?.setAudioSettings(settings, muted: audioMuted)
  }

  private func reloadDJLibrary() {
    guard let root = GameResources.resourceURL?.appendingPathComponent("Music") else { return }
    dj.load(soundtracks: SoundtrackPlayer.djSoundtracks(at: root,
      includeOtherSoundtracks: settings.djIncludesOtherSoundtracks, seasonal: seasonalMusic), catalogueRoot: root)
  }

  private func shuffleMusic() {
    guard phase == .playing, session?.isComplete == false, !isPaused, !audioMuted,
          !userPausedMusic, settings.music != .silent, settings.musicVolume > 0,
          NSApp.isActive, !GameScreen.shared.isPresented else { return }
    shuffleSoundtrack(scope: settings.djShuffleScope)
  }

  private func playNextTune() {
    guard NSApp.isActive, !audioIsSleeping, !audioMuted, !userPausedMusic,
          settings.music != .silent, settings.musicVolume > 0 else { return }
    // Menu navigation is independent of the soundtrack. Do not start a track
    // in a silent menu or resume an attempt paused with music off.
    if startedMusicIdentity == "menu" {
      guard settings.menuMusic else { return }
    } else {
      guard !isPaused, session?.isComplete == false else { return }
    }
    shuffleSoundtrack(scope: .allTracks)
  }

  private func shuffleSoundtrack(scope: SoundtrackCatalogue.ShuffleScope) {
    // Keep the existing catalogue when the Lix/remix deck is already playing.
    if dj.isPlaying { _ = dj.shuffle(scope: scope); return }
    guard let root = GameResources.resourceURL?.appendingPathComponent("Music") else { return }
    var pools = SoundtrackPlayer.djSoundtracks(at: root, seasonal: false)
    for (name, urls) in SoundtrackPlayer.djSoundtracks(at: root, seasonal: true) { pools[name, default: []].append(contentsOf: urls) }
    dj.load(soundtracks: pools, catalogueRoot: root)
    guard let source = soundtrack.isPlaying ? soundtrack.currentURL : music.isOutputRunning ? music.currentURL : nil else { return }
    let game = seasonalMusic ? "holiday" : musicTitle == .ohNoMoreLemmings ? "ohno" : "classic"
    dj.setVolume(0)
    if dj.shuffle(from: source, scope: scope, identity: startedMusicIdentity ?? arcadeRunID.uuidString,
        fallbackTrackID: game + "." + source.deletingPathExtension().lastPathComponent.lowercased()) {
      fadeLegacyMusicIntoDJ()
    } else { dj.setVolume(backgroundMusicVolume) }
  }

  /// Describes the level to the mix, so it can decide when to move.
  private func djTelemetry(_ session: any GameSession) -> AdaptiveDJEngine.Telemetry {
    AdaptiveDJEngine.Telemetry(
      releasedCount: session.released,
      totalCount: session.total,
      savedCount: session.saved,
      requiredCount: session.required,
      releaseRate: session.rate,
      // A lemming counting down is the clearest danger the session exposes.
      dangerCount: session.lemmings.filter { $0.countdown != nil }.count,
      remainingSeconds: session.remainingSeconds,
      isNuking: session.isNuking,
      didWin: session.didWin, isComplete: session.isComplete)
  }

  private func updateDJTelemetry(_ session: any GameSession) {
    updateDJTelemetry(djTelemetry(session))
  }

  private func updateDJTelemetry(_ telemetry: AdaptiveDJEngine.Telemetry) {
    guard resultMusic.owner == nil, !needsAttemptMusic,
      !telemetry.isComplete || (telemetry.didWin && isLearningJourneyActive),
      activeMusic != .silent, activeMusic == .adaptiveDJ || isLearningJourneyActive else { return }
    if isLearningJourneyActive, !dj.isPlaying,
       RescueCelebration.isSecured(saved: telemetry.savedCount, required: telemetry.requiredCount,
                                  isComplete: telemetry.isComplete, didWin: telemetry.didWin) {
      let legacy = music.isOutputRunning ? music.currentURL : soundtrack.currentURL
      if let legacy,
         dj.startCelebration(after: legacy, identity: arcadeRunID.uuidString) {
        dj.setVolume(0)
        fadeLegacyMusicIntoDJ()
      }
    }
    dj.updateTelemetry(telemetry)
  }

  /// The original cycles through its tunes as the campaign advances.
  private func playMusicForCurrentLevel(continuingJourney: Bool = false) {
    guard !preparingLaunch, !sequelIsActive else { return }
    if settings.music == .silent {
      if !showsMainMenu, phase == .playing, !needsAttemptMusic, session?.isComplete == false {
        dj.startDownloadedTrack(attempt: arcadeRunID, matching: nil, enabled: false)
      }
      legacyMusicHandoffTask?.cancel()
      legacyMusicHandoffTask = nil
      legacyMusicHandoffPosition = nil
      legacyMusicHandoffReversing = false
      music.stop()
      soundtrack.stop()
      dj.stop()
      startedMusicIdentity = nil
      return
    }
    if !continuingJourney && showsMainMenu { resultMusic.retire(); playMenuTheme(); return }
    guard continuingJourney || phase == .playing, !needsAttemptMusic, session?.isComplete == false else { return }
    let identity = arcadeRunID.uuidString + String(describing: activeMusic)
    guard startedMusicIdentity != identity else { return }
    startedMusicIdentity = identity
    // The saved run may contain only the remaining or revisited lessons.
    // Use the full journey's position so a new session keeps the score order.
    let journeyPosition = isLearningJourneyActive && sequencePlayingIdentity != nil
      ? LearningJourneyLibrary.journey?.lessons.firstIndex(where: {
          $0.entry.identity == sequencePlayingIdentity
        }) : nil
    let position = journeyPosition ?? (fanPlaying && activeMusic == .adaptiveDJ ? fanQueueIndex : max(0, picker.indexOfSelectedItem))
    let assignedName = LevelMusicSelection.track(index: currentNxlvURL == nil ? position : 0,
      title: currentNxlvURL == nil ? artworkLevel?.title ?? "" : "", holiday: seasonalMusic, ohNo: musicTitle == .ohNoMoreLemmings)
    let game = seasonalMusic ? "holiday" : musicTitle == .ohNoMoreLemmings ? "ohno" : "classic"
    if dj.startDownloadedTrack(attempt: arcadeRunID, matching: game + "." + assignedName.lowercased(),
        enabled: activeMusic != .silent && !audioMuted && !userPausedMusic && settings.musicVolume > 0) {
      dj.setCelebrationAlternates(settings.djIncludesOtherSoundtracks)
      finishLegacyMusicHandoff()
      return
    }
    if activeMusic == .remix(name: "Lix") || activeMusic == .remix(name: "Traditional Remixes"),
      LixSoundtrack.start(player: dj, resources: Bundle.main.resourceURL,
        position: position, identity: identity,
        preferRemixes: activeMusic == .remix(name: "Traditional Remixes"), continuingJourney: continuingJourney) {
      music.stop(); soundtrack.stop()
      return
    }
    if isLearningJourneyActive {
      if playLearningJourneyMusic(assignedName: assignedName, game: game, position: position) { return }
      if AppDistribution.isStore,
        LixSoundtrack.start(player: dj, resources: Bundle.main.resourceURL,
          position: position, identity: identity, preferRemixes: true, continuingJourney: continuingJourney) {
        music.stop(); soundtrack.stop()
        return
      }
      startedMusicIdentity = nil
      setStatus(L10n.text("Assigned music unavailable: \(assignedName)"))
      return
    }
    if activeMusic == .adaptiveDJ {
      reloadDJLibrary()
      let folder = seasonalMusic ? "holiday_lemmings_music_mod" : musicTitle == .ohNoMoreLemmings ? "oh_no_more_lemmings_music_mod" : "lemmings_music_mod"
      let module = BundledGameResources.music(folder, in: GameResources.bundle)?.appendingPathComponent(assignedName + ".mod")
      let fallback = module.flatMap { FileManager.default.isReadableFile(atPath: $0.path) ? $0 : nil }
      let showcaseIndex = currentNxlvURL == nil ? LevelMusicSelection.showcaseIndex(index: position,
        titles: fanPlaying ? fanQueue.map(\.label) : picker.itemTitles,
        holiday: seasonalMusic, ohNo: musicTitle == .ohNoMoreLemmings) : nil
      let cycle = seasonalMusic ? LevelMusicSelection.cycle(index: position, titles: picker.itemTitles,
        holiday: true, ohNo: false) : 0
      if dj.startJourney(trackID: game + "." + assignedName.lowercased(), cycle: cycle,
        identity: arcadeRunID.uuidString, fallback: fallback,
        includeAlternates: settings.djIncludesOtherSoundtracks, showcaseIndex: showcaseIndex) {
        music.stop(); soundtrack.stop()
        return
      }
      if AppDistribution.isStore,
        LixSoundtrack.start(player: dj, resources: Bundle.main.resourceURL,
          position: position, identity: identity, preferRemixes: true) {
        music.stop(); soundtrack.stop()
        return
      }
    }
    dj.stop()

    if activeMusic == .macintoshMIDI, let track = macintoshMusic?.track(
        index: currentNxlvURL == nil ? max(0, picker.indexOfSelectedItem) : 0,
        levelTitle: currentNxlvURL == nil ? artworkLevel?.title ?? "" : "", title: musicTitle) {
      music.stop()
      soundtrack.load([track], originalMix: true)
      if soundtrack.play(index: 0) != nil { return }
    }

    // A recording must match the assigned tune. An incomplete album falls
    // back to the module instead of substituting an unrelated song.
    let trackGame = seasonalMusic ? "holiday" : musicTitle == .ohNoMoreLemmings ? "ohno" : "classic"
    if case let .remix(name) = activeMusic, let tracks = soundtrackLibrary[name],
       let musicRoot = GameResources.resourceURL?.appendingPathComponent("Music"),
       let index = tracks.firstIndex(where: { SoundtrackPlayer.matches($0,
          trackID: trackGame + "." + assignedName.lowercased(), root: musicRoot) }) {
      music.stop()
      soundtrack.load(tracks)
      _ = soundtrack.play(index: index)
      return
    }
    soundtrack.stop()
    // Refresh on every level so leaving a seasonal campaign cannot retain its library.
    let folder = seasonalMusic ? "holiday_lemmings_music_mod"
      : musicTitle == .ohNoMoreLemmings ? "oh_no_more_lemmings_music_mod" : "lemmings_music_mod"
    let directory = !seasonalMusic ? UserDefaults.standard.string(forKey: musicPathKey)
      .map { URL(fileURLWithPath: $0, isDirectory: true) } : nil
    guard let root = directory ?? BundledGameResources.music(folder, in: GameResources.bundle) else { music.stop(); return }
    music.loadLibrary(at: root)
    guard !music.library.isEmpty else { music.stop(); return }
    let bundled = BundledGameResources.music(folder, in: GameResources.bundle)?.appendingPathComponent(assignedName + ".mod")
    let url = music.library.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == assignedName.lowercased() }) ?? bundled
    if let url, music.play(url: url) != nil {
      do {
        try music.start()
      } catch {
        music.stop()
        startedMusicIdentity = nil
        setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)"))
        return
      }
    } else {
      music.stop()
      if let root = GameResources.resourceURL?.appendingPathComponent("Music"),
         let recording = SoundtrackPlayer.recording(trackID: trackGame + "." + assignedName.lowercased(), root: root) {
        soundtrack.load([recording])
        if soundtrack.play(index: 0) != nil { return }
      }
      startedMusicIdentity = nil
      setStatus(L10n.text("Assigned music unavailable: \(assignedName)"))
    }
  }

  private func playMenuTheme() {
    let identity = settings.menuMusic ? "menu" : "menu-silent"
    guard startedMusicIdentity != identity else { return }
    startedMusicIdentity = identity
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffTask = nil
    legacyMusicHandoffPosition = nil
    legacyMusicHandoffReversing = false
    dj.stop()
    guard settings.menuMusic else { music.stop(); soundtrack.stop(); return }
    if settings.music == .remix(name: "Lix")
      || (AppDistribution.isStore && BundledGameResources.music("lemmings_music_mod", in: GameResources.bundle) == nil
        && macintoshMusic == nil),
      LixSoundtrack.start(player: dj, resources: Bundle.main.resourceURL,
        position: 0, identity: identity, menu: true, preferRemixes: settings.music != .remix(name: "Lix")) {
      music.stop(); soundtrack.stop()
      return
    }
    let musicRoot = GameResources.resourceURL?.appendingPathComponent("Music")
    let theme = menuTheme ?? MenuThemeSelection.choose(macintoshAvailable: macintoshMusic != nil,
      otherVersions: musicRoot.map(MenuThemeSelection.otherVersions(at:)) ?? [])
    menuTheme = theme
    let recording: URL? = switch theme {
    case .macintoshLemming1: macintoshMusic?.root.appendingPathComponent("classic/lemming1.m4a")
    case let .recording(path): musicRoot?.appendingPathComponent(path)
    case .amigaIntro: nil
    }
    if let recording {
      music.stop()
      soundtrack.load([recording], originalMix: theme == .macintoshLemming1)
      if soundtrack.play(index: 0) != nil { return }
    }
    // Any recording that fails to open falls back to the Amiga intro.
    soundtrack.stop()
    guard let intro = BundledGameResources.music("lemmings_music_mod", in: GameResources.bundle)?.appendingPathComponent("intro.mod"),
          music.play(url: intro) != nil else { music.stop(); return }
    do {
      try music.start()
    } catch {
      music.stop()
      startedMusicIdentity = nil
      setStatus(L10n.text("Audio unavailable: \(error.localizedDescription)"))
    }
  }

  private func playLearningJourneyMusic(assignedName: String, game: String, position: Int) -> Bool {
    dj.setCelebrationAlternates(settings.djIncludesOtherSoundtracks)
    let musicRoot = GameResources.resourceURL?.appendingPathComponent("Music")
    dj.setEnhancements(settings.musicStyle == .modern ? .modern : .faithful)
    reloadDJLibrary()
    let handoffInProgress = legacyMusicHandoffTask != nil
    let identity = arcadeRunID.uuidString
    if activeMusic == .adaptiveDJ {
      let folder = seasonalMusic ? "holiday_lemmings_music_mod"
        : musicTitle == .ohNoMoreLemmings ? "oh_no_more_lemmings_music_mod" : "lemmings_music_mod"
      let module = BundledGameResources.music(folder, in: GameResources.bundle)?.appendingPathComponent(assignedName + ".mod")
      let fallback = module.flatMap { FileManager.default.isReadableFile(atPath: $0.path) ? $0 : nil }
      let cycle = fanPlaying ? position / LevelMusicSelection.classic.count
        : LevelMusicSelection.cycle(index: position, titles: picker.itemTitles,
          holiday: seasonalMusic, ohNo: musicTitle == .ohNoMoreLemmings)
      let legacyIsPlaying = music.isOutputRunning || soundtrack.isPlaying
      if legacyIsPlaying && !dj.isPlaying { dj.setVolume(0) }
      if dj.startJourney(trackID: game + "." + assignedName.lowercased(), cycle: cycle,
          identity: identity, fallback: fallback, includeAlternates: settings.djIncludesOtherSoundtracks) {
        if legacyIsPlaying {
          if !handoffInProgress || legacyMusicHandoffReversing { fadeLegacyMusicIntoDJ() }
        }
        else { music.stop(); soundtrack.stop(); dj.setVolume(backgroundMusicVolume) }
        return true
      }
      if legacyIsPlaying && !handoffInProgress { dj.setVolume(backgroundMusicVolume) }
    }

    var selected: URL?
    if case let .remix(name) = activeMusic, let tracks = soundtrackLibrary[name], let musicRoot {
      selected = tracks.first(where: { SoundtrackPlayer.matches($0,
        trackID: game + "." + assignedName.lowercased(), root: musicRoot) })
    }
    if selected == nil {
      let folder = seasonalMusic ? "holiday_lemmings_music_mod"
        : musicTitle == .ohNoMoreLemmings ? "oh_no_more_lemmings_music_mod" : "lemmings_music_mod"
      let directory = !seasonalMusic ? UserDefaults.standard.string(forKey: musicPathKey)
        .map { URL(fileURLWithPath: $0, isDirectory: true) } : nil
      if let root = directory ?? BundledGameResources.music(folder, in: GameResources.bundle) {
        music.loadLibrary(at: root)
        selected = music.library.first(where: {
          $0.deletingPathExtension().lastPathComponent.lowercased() == assignedName.lowercased()
        }) ?? BundledGameResources.music(folder, in: GameResources.bundle)?.appendingPathComponent(assignedName + ".mod")
      }
    }
    if selected == nil, let musicRoot {
      selected = SoundtrackPlayer.recording(trackID: game + "." + assignedName.lowercased(), root: musicRoot)
    }
    guard let selected, FileManager.default.isReadableFile(atPath: selected.path) else { return false }
    let selectedFile = selected.resolvingSymlinksInPath().standardizedFileURL
    let legacyMatches = (music.isOutputRunning
      && music.currentURL?.resolvingSymlinksInPath().standardizedFileURL == selectedFile)
      || (soundtrack.isPlaying
        && soundtrack.currentURL?.resolvingSymlinksInPath().standardizedFileURL == selectedFile)
    if legacyMatches {
      if handoffInProgress && dj.isPlaying { fadeDJBackToLegacyMusic() }
      else if handoffInProgress { finishDJToLegacyMusicHandoff() }
      return true
    }
    let legacyIsPlaying = music.isOutputRunning || soundtrack.isPlaying
    if legacyIsPlaying && !dj.isPlaying { dj.setVolume(0) }
    guard dj.startLevel(url: selected, identity: identity) else {
      if legacyIsPlaying && !handoffInProgress { dj.setVolume(backgroundMusicVolume) }
      return false
    }
    if legacyIsPlaying {
      if !handoffInProgress || legacyMusicHandoffReversing { fadeLegacyMusicIntoDJ() }
    }
    else { music.stop(); soundtrack.stop(); dj.setVolume(backgroundMusicVolume) }
    return true
  }

  private func finishLegacyMusicHandoff() {
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffTask = nil
    legacyMusicHandoffPosition = nil
    legacyMusicHandoffReversing = false
    music.stop()
    soundtrack.stop()
    dj.setVolume(backgroundMusicVolume)
  }

  private func finishDJToLegacyMusicHandoff() {
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffTask = nil
    legacyMusicHandoffPosition = nil
    legacyMusicHandoffReversing = false
    dj.stop()
    music.setVolume(backgroundMusicVolume)
    soundtrack.setVolume(backgroundMusicVolume)
  }

  private func applyLegacyMusicHandoffLevels() {
    guard let position = legacyMusicHandoffPosition else { return }
    let outgoing = backgroundMusicVolume * cos(position * .pi / 2)
    music.setVolume(outgoing)
    soundtrack.setVolume(outgoing)
    dj.setVolume(backgroundMusicVolume * sin(position * .pi / 2))
  }

  private func fadeLegacyMusicIntoDJ() {
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffReversing = false
    legacyMusicHandoffPosition = max(0.08, legacyMusicHandoffPosition ?? 0.08)
    applyLegacyMusicHandoffLevels()
    let duration = 2.6
    legacyMusicHandoffTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var elapsed = duration * (self.legacyMusicHandoffPosition ?? 0.08)
      var last = ProcessInfo.processInfo.systemUptime
      while elapsed < duration && !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 33_333_333)
        guard !Task.isCancelled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !self.dj.isPlaying && (self.music.isOutputRunning || self.soundtrack.isPlaying) {
          self.finishDJToLegacyMusicHandoff()
          self.startedMusicIdentity = nil
          let runID = self.arcadeRunID
          guard self.legacyMusicRetryRunID != runID else {
            self.setStatus(L10n.text("Music output interrupted. Previous track continues."))
            return
          }
          self.legacyMusicRetryRunID = runID
          Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, self.arcadeRunID == runID, self.isLearningJourneyActive,
              self.startedMusicIdentity == nil, !self.dj.isPlaying,
              self.music.isOutputRunning || self.soundtrack.isPlaying else { return }
            self.playMusicForCurrentLevel(continuingJourney: true)
          }
          return
        }
        if self.isPaused && self.startedMusicIdentity != "menu" { last = now; continue }
        if self.dj.isPlaying { elapsed += now - last }
        last = now
        self.legacyMusicHandoffPosition = min(1, elapsed / duration)
        self.applyLegacyMusicHandoffLevels()
      }
      guard !Task.isCancelled else { return }
      self.finishLegacyMusicHandoff()
    }
  }

  private func fadeDJBackToLegacyMusic() {
    legacyMusicHandoffTask?.cancel()
    legacyMusicHandoffReversing = true
    let duration = 2.6
    legacyMusicHandoffTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var elapsed = duration * (self.legacyMusicHandoffPosition ?? 0)
      var last = ProcessInfo.processInfo.systemUptime
      while elapsed > 0 && !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 33_333_333)
        guard !Task.isCancelled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if self.music.isOutputRunning || self.soundtrack.isPlaying { elapsed -= now - last }
        last = now
        self.legacyMusicHandoffPosition = max(0, elapsed / duration)
        self.applyLegacyMusicHandoffLevels()
      }
      guard !Task.isCancelled else { return }
      self.finishDJToLegacyMusicHandoff()
    }
  }

  @objc private func zoomIn() { setZoom(playfield.viewport.zoom + 1) }
  @objc private func zoomOut() { setZoom(playfield.viewport.zoom - 1) }

  private func togglePrecisionZoom(_ kind: PrecisionZoomKind) {
    guard forumDaily == nil, phase == .playing, session?.isComplete == false else { return }
    gameplayKeyboard?.revealRewards()
    let wallet = PrecisionZoomController.shared
    guard wallet.toggle(kind) else {
      if kind == .superzoom {
        setStatus(wallet.storageError ?? L10n.text("No Superzoom uses. Earn one for every 3 no-Rewind three-star levels."))
      }
      return
    }
    syncPrecisionZoom()
  }

  private func scrollPrecisionZoom(_ action: PrecisionZoomScrollAction, at point: CGPoint) {
    guard forumDaily == nil, phase == .playing, session?.isComplete == false else { return }
    let wallet = PrecisionZoomController.shared
    switch wallet.applyScroll(action) {
    case .changed: gameplayKeyboard?.revealRewards(); syncPrecisionZoom(at: point)
    case .unavailable: break
    case .unchanged: break
    }
  }

  private func syncPrecisionZoom(at point: CGPoint? = nil) {
    guard forumDaily == nil else { return }
    let wallet = PrecisionZoomController.shared
    playfield.setPrecisionZoom(wallet.active != nil, magnification: CGFloat(wallet.magnification), at: point)
    speedControl.bulletTimeActive = wallet.active == .superzoom
    playfield.precisionStatus = PrecisionZoomStatus(superzoom: wallet.remainingSuperzoom(),
            skips: ArcadeStore.shared.records.levelSkips(profileID: arcadeProfileID).available,
            extraSkills: ArcadeStore.shared.records.extraSkills(profileID: arcadeProfileID).available,
            bonusSkillUsed: ArcadeStore.shared.records.extraSkillSpent(attemptID: arcadeRunID, profileID: arcadeProfileID) != nil,
            active: wallet.active, isEmpty: false)
  }

  private var extraSkillAvailable: Bool {
    forumDaily == nil && weeklyPlaying == nil && phase == .playing && session?.isComplete == false && playfield.precisionStatus.extraSkills > 0
      && ArcadeStore.shared.records.extraSkillSpent(attemptID: arcadeRunID, profileID: arcadeProfileID) == nil
      && session.map { session in session.skills.indices.contains { session.canGrantExtraSkill(at: $0) } } == true
  }

  private var extraSkillTitle: String {
    if playfield.precisionStatus.bonusSkillUsed { return L10n.text("Bonus skill used") }
    return L10n.text("Bonus skill (\(playfield.precisionStatus.extraSkills))")
  }

  private var extraSkillHelp: String {
    L10n.text("Choose one extra use of a level skill. Earn one per ten distinct three-star levels without rewind or bonus skills. (⌘E)")
  }

  private func useExtraSkill() {
    guard extraSkillAvailable, let session else { return }
    let attemptID = arcadeRunID
    let choices = session.skills.indices.filter { session.canGrantExtraSkill(at: $0) }.map {
      ExtraSkillMac.Choice(id: $0, title: SkillVocabulary.title(session.skills[$0].name))
    }
    let resume = gameplayKeyboard?.pauseForHelp() ?? {}
    ExtraSkillMac.choose(choices, selected: panel.selectedSkillIndex, owner: window, onDismiss: resume) { [weak self] index in
      guard let self, self.arcadeRunID == attemptID else { return }
      self.grantExtraSkill(at: index)
    }
  }

  private func grantExtraSkill(at index: Int) {
    guard extraSkillAvailable, let session, session.canGrantExtraSkill(at: index),
          let conditions = arcadeLevel?.conditions else { return }
    let skill = TrolleyCapture.skillKey(session.skills[index].name)
    guard ArcadeStore.shared.spendExtraSkill(attemptID: arcadeRunID, profileID: arcadeProfileID,
        skill: skill, conditions: conditions) else {
      setStatus(ArcadeStore.shared.storageError ?? L10n.text("Bonus skill unavailable")); return
    }
    guard session.grantExtraSkill(at: index) else { return }
    syncPrecisionZoom(); gameplayKeyboard?.revealRewards()
    setStatus(L10n.text("+1 \(SkillVocabulary.title(session.skills[index].name))"))
    updateStatus(); saveRunCheckpoint(immediately: true, waitForDisk: false)
    playfield.needsDisplay = true; panel.needsDisplay = true
  }

  private func setZoom(_ value: Double) {
    // Zoom applies to a level being played. On a menu there is nothing to zoom,
    // and changing it there would only surprise the player when the next level
    // opened at a size they did not choose.
    guard playfield.phase == .playing else { return }
    playfield.viewport.zoom = min(8, max(1, value))
    playfield.viewport.clamp()
    playfield.needsDisplay = true
    syncPanelViewport()
  }

  /// A retry brakes the music like a record stopped by hand. The new
  /// attempt releases it from the finger hold.
  private func brakeMusicForRetry() {
    music.vinylStop()
    soundtrack.vinylStop()
    dj.vinylStop()
  }

  /// The attempt's own tune, when it starts one, replaces the release.
  private func releaseMusicAfterRetry() {
    music.vinylRelease()
    soundtrack.vinylRelease()
    dj.vinylRelease()
  }

  private func retry() {
    if let daily = forumDaily { startForumDaily(day: daily.mixed.utcDay, fresh: true); return }
    if let round = weeklyPlaying { startWeeklyRescue(round); return }
    let keepsLearningMusic = isLearningJourneyActive
    if !keepsLearningMusic { brakeMusicForRetry() }
    defer { if !keepsLearningMusic { releaseMusicAfterRetry() } }
    if phase == .briefing, availableHandoverRetry != nil { retryPreviousHandoverLevel(); return }
    let skills = session?.skills ?? []
    let selectedSkill = skills.indices.contains(panel.selectedSkillIndex)
      ? skills[panel.selectedSkillIndex].name : nil
    ArcadeWindow.shared.close()
    if fanPlaying, fanQueue.indices.contains(fanQueueIndex) {
      loadCurrentFanLevel()
    } else if let url = currentNxlvURL {
      let identity = currentNeoCatalogueIdentity
      let packName = currentNeoPackName
      let sequenceIdentity = sequencePlayingIdentity
      let sourceRevision: String? = identity.flatMap {
        guard case let .neolemmix(level, _, _, _, _, _)? = levelBrowserRoutes[$0] else {
          return nil
        }
        return level.sourceRevision
      }
      loadNxlv(
        url,
        stylesDirectory: currentNeoStylesRoot,
        catalogueIdentity: identity,
        packName: packName,
        sequenceIdentity: sequenceIdentity,
        expectedSourceRevision: sourceRevision)
    } else {
      levelChanged()
    }
    if phase == .briefing { advancePhase() }
    if ArcadeStore.shared.hotSeatIsActive {
      isPaused = true; panel.isPaused = true; accumulator = 0; lastStepTime = nil
    }
    if let selectedSkill, let index = session?.skills.firstIndex(where: { $0.name == selectedSkill }) {
      panel.selectedSkillIndex = index
      panel.needsDisplay = true
    }
  }

  private func presentArcadeResult() {
    ArcadeWindow.shared.actionReplayContext = { [weak self] in self?.leaderboardReplayContext() }
    guard arcadeAutoPresent, let arcadeReport else { return }
    if sequencePlayingIdentity != nil, let store = sequencePlaylistStore, let run = store.activeRun {
      let easy = run.source == .easyPuzzles
      let journeyBreak = EasyPuzzleCatalogue.isJourneyBreak(run)
      let canContinueEasy = easy && EasyPuzzleCatalogue.canContinue(run,
        wins: store.learningProgress(hotSeatID: ArcadeStore.shared.hotSeatID).completed)
      let title = easy && session?.didWin == true
        ? (journeyBreak ? L10n.text("Resume journey")
          : canContinueEasy ? L10n.text("Next puzzle") : L10n.text("Done for tonight"))
        : session?.didWin == true
        ? (run.currentIndex + 1 < run.entries.count ? L10n.text("Next level") : L10n.text("Finish run"))
        : L10n.text("Retry level")
      let learning = learningResultActions(runID: run.id, level: run.currentEntry.identity)
      let sideAction: (String, () -> Void)?
      if journeyBreak {
        sideAction = (L10n.text("Back to journey"), { [weak self] in
          guard let self else { return }
          do { try self.finishJourneyBreak(run, in: store, won: false, resume: true) }
          catch { GameScreen.shared.message(L10n.text("Run unavailable"), detail: error.localizedDescription) }
        })
      } else if easy {
        sideAction = (L10n.text("Another puzzle"), { [weak self] in self?.swapEasyPuzzle() })
      } else {
        sideAction = learning?.takeBreak.map { (L10n.text("Take a break"), $0) }
      }
      ArcadeWindow.shared.showResult(
        arcadeReport, attemptScore: session?.attemptScore,
        hotSeatID: arcadeHotSeatID, owner: window,
        retry: { [weak self] in self?.retry() },
        next: { [weak self] in self?.advancePhase() },
        replay: runMovie.hasFrames ? { [weak self] save in self?.runMovie.review(save: save) } : nil,
            storedReplay: { [weak self] url, title in self?.runMovie.reviewStored(url, title: title) },
        continueTitle: title,
        background: playfield.levelImage,
        rewardVolume: effects.muted ? 0 : effects.volume,
        rewardVolumeProvider: { [weak self] in self?.effects.effectiveVolume ?? 0 },
        continueHandlesHandover: true, keepsTurn: journeyBreak,
        skip: learning?.skip,
        prepareSkip: learning?.prepareSkip,
        later: learning?.later, hints: learning?.hints,
        sideAction: sideAction,
        menuTitle: easy && !journeyBreak && session?.didWin == true ? L10n.text("Done for tonight") : nil,
        menu: { [weak self] in
          guard let self else { return }
          if easy, self.session?.didWin == true {
            do {
              if journeyBreak {
                try self.finishJourneyBreak(run, in: store, won: true, resume: false)
              } else {
                try store.recordLearningWin(runID: run.id, level: run.currentEntry.identity)
                try self.saveCloudLearning(store)
                try self.finishEasyPuzzles(store, passingTurnAfter: self.arcadeProfileID)
              }
            } catch { GameScreen.shared.message(L10n.text("Run not saved"), detail: error.localizedDescription) }
          } else { self.returnToBrowsing() }
        })
      return
    }
    if let round = weeklyPlaying {
      let canInvite = AppleWeeklyRescue.canInvite && GameCenterScores.shared.weeklyFriends(for: round) != nil
      let invite: (String, () -> Void)? = canInvite ? (L10n.text("Challenge a Friend"), {
        ArcadeWindow.shared.close()
        _ = Task { await AppleWeeklyRescue.invite() }
      }) : nil
      ArcadeWindow.shared.showResult(arcadeReport, attemptScore: session?.attemptScore, hotSeatID: arcadeHotSeatID, owner: window,
        retry: { [weak self] in self?.retryWeeklyRescue(round) },
        next: { [weak self] in self?.retryWeeklyRescue(round) },
        replay: runMovie.hasFrames ? { [weak self] save in self?.runMovie.review(save: save) } : nil,
        continueTitle: L10n.text("Retry"), background: playfield.levelImage,
        rewardVolume: effects.muted ? 0 : effects.volume,
        sideAction: invite,
        menuTitle: L10n.text("Weekly Rescue"),
        menu: { [weak self] in self?.returnFromWeeklyRescue() })
      return
    }
    let hasNext = currentNxlvURL != nil ? nextNeoPackIdentity != nil : fanPlaying ? fanQueueIndex + 1 < fanQueue.count
      : flow.map { $0.currentNumber < ($0.currentRank?.levelIndices.count ?? 0) } ?? false
    ArcadeWindow.shared.showResult(arcadeReport, attemptScore: session?.attemptScore, hotSeatID: arcadeHotSeatID, owner: window, retry: { [weak self] in self?.retry() },
      next: { [weak self] in self?.advancePhase() }, replay: runMovie.hasFrames ? { [weak self] save in self?.runMovie.review(save: save) } : nil,
            storedReplay: { [weak self] url, title in self?.runMovie.reviewStored(url, title: title) },
      continueTitle: hasNext ? L10n.text("Next level") : currentNxlvURL != nil ? L10n.text("Library") : fanPlaying ? L10n.text("Level select") : L10n.text("Continue"), background: playfield.levelImage, rewardVolume: effects.muted ? 0 : effects.volume,
      rewardVolumeProvider: { [weak self] in self?.effects.effectiveVolume ?? 0 },
      skip: canSkipClassicLevel ? { [weak self] in self?.skipClassicLevel() } : nil,
      menu: { [weak self] in self?.returnToBrowsing() })
  }

  private func presentPauseMenu() {
    let skip = canSkipClassicLevel ? arcadeLevel.map { level in
      PauseLevelSkip(level: level, profileID: arcadeProfileID,
        advance: { [weak self] in self?.skipClassicLevel() })
    } : nil
    let page = GamePauseMenu.page(title: arcadeLevel?.title ?? "",
      resume: { [weak self] in if self?.isPaused == true { self?.togglePause() } },
      retry: { [weak self] in self?.retry() },
      hints: { [weak self] in self?.showLevelHints() }, skip: skip,
      leave: { [weak self] in self?.returnToBrowsing() })
    GameScreen.shared.present(page, owner: window)
  }

  /// Level skips apply to campaign ranks, not fan packs, playlists or practice.
  private var canSkipClassicLevel: Bool {
    forumDaily == nil && !fanPlaying && sequencePlayingIdentity == nil
      && classicSelectionRecordsCampaignProgress && flow?.canSkipLevel == true
  }

  /// The result screen has already spent the skip. This only moves the campaign.
  private func skipClassicLevel() {
    guard canSkipClassicLevel, var current = flow else { return }
    handoverRetry = nil
    current.skipLevel(recordsCampaignProgress: classicSelectionRecordsCampaignProgress)
    flow = current
    saveProgress()
    renderScreen()
  }

  private func recordLevelChoices() -> [ArcadeLevel] {
    guard let current = arcadeLevel else { return [] }
    let entries: [(id: String, title: String)]
    if let identity = currentNeoCatalogueIdentity,
       let pack = levelCatalogue.packs.first(where: { $0.engine == .neolemmix && $0.id == identity.packID }) {
      entries = pack.levels.map { ($0.identity.levelID, $0.levelName) }
    } else if fanPlaying {
      entries = fanQueue.map { ($0.file + ":" + ($0.section.map(String.init) ?? "whole-file"), $0.label) }
    } else if currentNxlvURL == nil, let campaign {
      entries = campaign.levels.enumerated().map { ("level-\($0.offset)", $0.element.level.title) }
    } else { return RecordLevelNavigation.savedLevels(current: current) }
    return RecordLevelNavigation.levels(current: current, entries: entries)
  }

  @objc private func showLevelRecords() {
    if let nativeL2Window { nativeL2Window.showLevelRecords(); return }
    if let nativeL3Window { nativeL3Window.showLevelRecords(); return }
    if let daily = forumDaily {
      let page = GameMenuPage(title: L10n.text("Personal best"), subtitle: MobileForumDaily.dateLabel(daily.mixed.utcDay))
      page.setStatistics([(try? daily.archive.best(daily.mixed)) ?? L10n.text("No verified finish yet")])
      let back = page.addPrimaryAction(L10n.text("Back")) { GameScreen.shared.dismissAll() }
      GameScreen.shared.present(page, owner: window, focus: back)
      return
    }
    ArcadeWindow.shared.actionReplayContext = { [weak self] in self?.leaderboardReplayContext() }
    ArcadeWindow.shared.showRecords(level: arcadeLevel, owner: window, background: playfield.levelImage, levels: recordLevelChoices())
  }

  @objc private func showHotSeat() {
    ArcadeWindow.shared.showSession(owner: window)
  }

  /// Home and the Play menu share one Hot Seat entry. Every saved Hot Seat stays
  /// choosable: with none active, choose a session before the roster.
  @objc private func showHotSeatDestination() {
    if !ArcadeStore.shared.hotSeatIsActive, !ArcadeStore.shared.savedHotSeats.isEmpty {
      ArcadeWindow.shared.showSavedSessions(owner: window)
    } else { showHotSeat() }
  }

  /// Community: the worldwide total above the leaderboards.
  @objc private func showCommunity() {
    let weeklyAvailable = GameCenterScores.shared.weeklyRound() != nil
    let countryAvailable = AnonymousTelemetry.shared.sharingAvailable
    guard weeklyAvailable || communityPlaylists.available || countryAvailable else { playfield.onLeaderboards?(); return }
    let page = GameMenuPage(title: L10n.text("Community"))
    let boards = page.addListAction(L10n.text("Leaderboards"), at: 0) { [weak self] in self?.playfield.onLeaderboards?() }
    if countryAvailable {
      page.addListAction(L10n.text("Rescues by country"), at: 3) { [weak self] in self?.showCountryRescues() }
    }
    if weeklyAvailable {
      page.addListAction(L10n.text("Weekly Rescue"), at: 1) { [weak self] in self?.showWeeklyRescue() }
    }
    if communityPlaylists.available {
      page.addListAction(L10n.text("Community Playlists"), at: weeklyAvailable ? 2 : 1) { [weak self] in
        self?.showCommunityPlaylists()
      }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: boards)
  }

  private func showCountryRescues() {
    let page = GameMenuPage(title: L10n.text("Rescues by country"), subtitle: L10n.text("Loading…"))
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    page.addSecondaryAction(L10n.text("Privacy info")) { [weak page] in
      RescueSharingMenu.showPrivacy(in: page?.window, text: RescueSharingPrivacy.countryText)
    }
    let web = page.addPrimaryAction(L10n.text("Full leaderboard")) {
      if let url = URL(string: "https://lemmings.glasscode.academy/leaderboard") { NSWorkspace.shared.open(url) }
    }
    GameScreen.shared.present(page, owner: window, focus: web)
    Task { [weak page] in
      guard let page else { return }
      do {
        let board = try await AnonymousTelemetry.shared.publicCountryLeaderboard()
        page.setSubtitle(L10n.text("Worldwide rescues") + ": " + board.saved.formatted())
        page.setStatistics([
          L10n.text("Country not specified") + ": " + board.unattributed.formatted(),
          L10n.text("Small country totals grouped") + ": " + board.groupedSmallCountryRescues.formatted(),
          L10n.text("Country teams rank after 100 rescues, not 100 people. Join or leave a team in Privacy settings.")
        ] + (board.countries.isEmpty ? [L10n.text("No country has reached 100 shared rescues yet.")] : []))
        for (index, entry) in board.ranked.enumerated() {
          let row = page.addListAction("\(entry.rank). \(RescueCountry.name(entry.row.country))  \(entry.row.saved.formatted())", at: index) {}
          row.isEnabled = false
        }
      } catch { page.setSubtitle(L10n.text("Country leaderboard unavailable. Try again.")) }
    }
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
    let schemes = Set(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.map { $0.lowercased() })
    pendingCommunityPlaylist = urls.compactMap { CommunityPlaylist.appLinkID($0, schemes: schemes) }.first
      ?? pendingCommunityPlaylist
    openWaitingCommunityPlaylist()
  }

  private func openWaitingCommunityPlaylist() {
    guard let id = pendingCommunityPlaylist, window != nil, !preparingLaunch, firstProfilePage == nil, !sequelIsActive,
          flow?.screen == .title || (flow == nil && session == nil), communityPlaylists.available else { return }
    pendingCommunityPlaylist = nil
    showCommunityPlaylists(link: id)
  }

  private func openWaitingWeeklyActivity() {
    if pendingCommunityPlaylist != nil { openWaitingCommunityPlaylist(); return }
    guard waitingForWeeklyActivity, !preparingLaunch, firstProfilePage == nil, !sequelIsActive,
          flow?.screen == .title, GameCenterScores.shared.weeklyRound() != nil else { return }
    waitingForWeeklyActivity = false
    showWeeklyRescue()
  }

  private var forumDesktopArchive: MobileForumDailyArchive {
    .standard(profileID: ArcadeStore.shared.playingProfileID)
  }

  private func showForumDaily(day: Int? = nil) {
    guard let schedule = try? MobileForumDaily.activeSchedule(),
      let today = ClassicForumChallengeCalendar.utcDay(Date()) else {
      GameScreen.shared.message(L10n.text("Daily Challenge"), detail: L10n.text("Challenge catalogue unavailable.")); return
    }
    let selected = day ?? today
    guard selected <= today, let event = schedule.event(onUTC: selected) else {
      showForumDailyArchive(); return
    }
    let archive = forumDesktopArchive
    let best = try? archive.best(event)
    let page = GameMenuPage(title: L10n.text("Daily Challenge"), subtitle: MobileForumDaily.dateLabel(selected) + " UTC")
    page.setStatistics([MobileForumDaily.mixedTitle(event), L10n.text("Personal best") + ": " + (best ?? L10n.text("No verified finish yet"))]
      + MobileForumDaily.mixedRules(event) + [ForumOnlinePresentation.status(try? archive.onlineOutbox())])
    let play = page.addPrimaryAction(L10n.text("Play or Resume")) { [weak self] in self?.startForumDaily(day: selected) }
    let available: Bool
    switch event.variant {
    case .classic(let entry): available = dataSets.contains { $0.set.title == entry.sourceTitle && !GameStarterContent.isStarter(directory: $0.directory) }
    case .lemmings2: available = (try? AppDistribution.lemmings2()) != nil
    case .neoLemmix: available = !neoLemmixSources.isEmpty
    case .chronicles: available = (try? AppDistribution.lemmings3()) != nil
    }
    play.isEnabled = !ArcadeStore.shared.hotSeatIsActive && available
    if !play.isEnabled { page.setDetail(L10n.text("Matching original DOS game data or solo mode is unavailable.")) }
    page.addSecondaryAction(L10n.text("Archive")) { [weak self] in self?.showForumDailyArchive() }
    if ForumOnlinePresentation.candidateEnabled(), !ArcadeStore.shared.hotSeatIsActive {
      page.addSecondaryAction(L10n.text("Rankings"),at:1) { [weak self,weak page] in
        guard let self,let page else{return}; GameScreen.shared.dismiss(page)
        ForumOnlineDesktopMenu.showBoard(event:event,archive:archive,window:window) { [weak self] in self?.showForumDaily(day:selected) }
      }
    }
    if let urlString = event.variant.forumSource {
      page.addSecondaryAction(L10n.text("Forum Challenge Source"), at: 1) {
        if let source = URL(string: urlString) { NSWorkspace.shared.open(source) }
      }
    }
    GameScreen.shared.present(page, owner: window, focus: play)
  }

  private func showForumDailyArchive() {
    guard let schedule = try? MobileForumDaily.activeSchedule(), let today = ClassicForumChallengeCalendar.utcDay(Date()) else { return }
    let page = GameMenuPage(title: L10n.text("Daily Challenge Archive"))
    let start = MobileForumDaily.firstUTCDay
    var focus: NSButton?
    if today >= start {
      for (index, day) in stride(from: min(today, schedule.seasons.last!.endExclusiveUTCDay - 1), through: start, by: -1).enumerated() {
        guard let event = schedule.event(onUTC: day) else { continue }
        let button = page.addListAction("\(MobileForumDaily.dateLabel(day)) · " + MobileForumDaily.mixedTitle(event), at: index) { [weak self] in
          self?.showForumDaily(day: day)
        }
        if focus == nil { focus = button }
      }
    }
    GameScreen.shared.present(page, owner: window, focus: focus)
  }

  private func startForumDaily(day: Int, fresh: Bool = false) {
    guard !ArcadeStore.shared.hotSeatIsActive, !sequenceIsActive,
          let today = ClassicForumChallengeCalendar.utcDay(Date()), day <= today,
          let mixed = try? MobileForumDaily.activeSchedule().event(onUTC: day)
    else {
      GameScreen.shared.message(L10n.text("Daily Challenge"), detail: L10n.text("Matching original game data or solo mode is unavailable.")); return
    }
    if forumDaily == nil {
      guard canLeaveCurrentAttempt() else { return }
      saveProgress()
    }
    let archive = forumDesktopArchive
    let previousFlow = forumDaily?.previousFlow ?? flow
    let previousGameIndex = forumDaily?.previousGameIndex ?? gamePicker.indexOfSelectedItem
    let previousLevelIndex = forumDaily?.previousLevelIndex ?? picker.indexOfSelectedItem
    let calendar = mixed.classicCalendar()
    let event = calendar?.scheduledEvent(onUTC: day)
    do {
      switch mixed.variant {
      case .lemmings2(let entry):
        let root = try AppDistribution.lemmings2()
        let source = try Lemmings2ForumSource(root: root, index: entry.index)
        let nativeEvent = try Lemmings2ForumEvent(edition: mixed.edition, utcDay: day, entry: entry, source: source)
        if fresh { try archive.saveDesktopCheckpoint(nil, for: nativeEvent) }
        forumDaily = .init(calendar: nil, mixed: mixed, event: nil, archive: archive, previousFlow: previousFlow,
                           previousGameIndex: previousGameIndex, previousLevelIndex: previousLevelIndex)
        guard openNativeL2(root, forum: .init(source: source, event: nativeEvent, archive: archive, mixed: mixed)) else { throw Lemmings2ForumError.wrongSource }
        return
      case .neoLemmix(let entry):
        var found: (NeoLemmixForumSource, URL, URL)?
        for candidate in neoLemmixSources {
          guard let styles = candidate.stylesRoot else { continue }
          let url = candidate.levelsRoot.appendingPathComponent("Original_Lemmings/Lemmings").appendingPathComponent(entry.relativePath)
          guard let resolved = try? NeoLemmixForumSource(pack: entry.pack, relativePath: entry.relativePath, levelURL: url, stylesRoot: styles),
                entry.accepts(resolved) else { continue }
          found = (resolved, url, styles); break
        }
        guard let (source,url,styles) = found else { throw NeoLemmixForumError.wrongSource }
        let nativeEvent = try NeoLemmixForumEvent(edition: mixed.edition, utcDay: day, entry: entry, source: source)
        let saved = fresh ? nil : try archive.desktopCheckpoint(for: nativeEvent)
        forumDaily = .init(calendar: nil, mixed: mixed, event: nil, archive: archive, previousFlow: previousFlow,
                           previousGameIndex: previousGameIndex, previousLevelIndex: previousLevelIndex)
        GameScreen.shared.dismissAll()
        suspendCurrentEngine(savesProgress: false)
        guard loadNxlv(url, stylesDirectory: styles, packName: entry.pack, expectedSourceRevision: entry.sourceRevision,
                       forum: (source, nativeEvent, saved)) else { throw NeoLemmixForumError.wrongSource }
        return
      case .chronicles(let entry):
        let root = try AppDistribution.lemmings3()
        let source = try Lemmings3ForumSource(root: root, number: entry.number, population: entry.population)
        let nativeEvent = try Lemmings3ForumEvent(edition: mixed.edition, utcDay: day, entry: entry, source: source)
        if fresh { try archive.saveDesktopCheckpoint(nil, for: nativeEvent) }
        forumDaily = .init(calendar: nil, mixed: mixed, event: nil, archive: archive, previousFlow: previousFlow,
                           previousGameIndex: previousGameIndex, previousLevelIndex: previousLevelIndex)
        guard openNativeL3(root, forum: .init(source: source, event: nativeEvent, archive: archive, mixed: mixed)) else { throw Lemmings3ForumError.wrongSource }
        return
      case .classic: break
      }
      guard !sequelIsActive, let calendar, let event,
          let title = event.entry.sourceTitle,
          let source = dataSets.first(where: { $0.set.title == title && !GameStarterContent.isStarter(directory: $0.directory) }),
          let index = source.set.campaign.levels.firstIndex(where: { $0.rank == event.entry.rank && $0.number == event.entry.number })
      else { throw ClassicForumChallengeSessionError.wrongSource }
      let saved = fresh ? nil : try archive.desktopCheckpoint(for: event)
      let entry = source.set.campaign.levels[index]
      let ground = try ClassicGroundSet.load(style: entry.level.groundStyle, from: source.directory)
      let special = entry.level.specialStyle == 0 ? nil : try ClassicSpecialGraphic.load(index: entry.level.specialStyle - 1, from: source.directory)
      let sprites = try ClassicMainDATAssets.load(from: source.directory)
      forumDaily = .init(calendar: calendar, mixed: mixed, event: event, archive: archive, previousFlow: previousFlow,
        previousGameIndex: previousGameIndex, previousLevelIndex: previousLevelIndex)
      GameScreen.shared.dismissAll()
      activeTitle = title
      classicSelectionRecordsCampaignProgress = false
      var isolated = ClassicGameFlow(ranks: [.init(name: entry.rank, levelIndices: [index])])
      isolated.selectLevel(rank: 0, position: 0, recordsCampaignProgress: false)
      isolated.beginPlaying()
      flow = isolated
      guard buildLevel(entry, groundOverride: ground, specialOverride: special, assetsOverride: sprites,
                       mechanicsOverride: ClassicDOSMechanics(title: title, rank: entry.rank), forum: (calendar, day, saved)) else {
        throw ClassicForumChallengeSessionError.wrongSource
      }
      panel.resetNukeGesture()
      if saved != nil { playfield.startCountdown.cancel(); isPaused = true; panel.isPaused = true }
      panel.isMenuMode = false
      phase = .playing
      renderScreen()
      effects.play(.levelStart)
      saveRunCheckpoint(immediately: true)
    } catch {
      if forumDaily != nil { prepareLibrary(preservingMusic: false) }
      GameScreen.shared.message(L10n.text("Daily Challenge"), detail: L10n.text("The exact original level or daily save could not be loaded."))
    }
  }

  private func saveForumDailyCheckpoint() throws {
    guard let daily = forumDaily else { return }
    if let nativeL2Window { try nativeL2Window.saveBeforeSessionChange(); return }
    if let nativeL3Window { try nativeL3Window.saveBeforeSessionChange(); return }
    if let neo = session as? NeoLemmixSession, let event = neo.forumEvent, !neo.isComplete, let saved = neo.forumCheckpoint {
      try daily.archive.saveDesktopCheckpoint(saved, for: event); return
    }
    guard let event = daily.event, let classic = session as? ClassicSession,
      classic.forumEvent == event, !classic.isComplete, let saved = classic.forumCheckpoint else { return }
    try daily.archive.saveDesktopCheckpoint(saved, for: event)
  }

  private func finishForumDaily() {
    guard let daily = forumDaily, let session else { return }
    phase = .results; playfield.phase = .results
    panel.isMenuMode = true
    isPaused = true; panel.isPaused = true
    stopAttemptMusic()
    var detail = L10n.text("No verified finish.")
    var canRetry = true
    do {
      if let classic = session as? ClassicSession, let calendar = daily.calendar, let event = daily.event {
        if classic.didWin {
          let result = try daily.archive.recordFinish(classic.verifiedForumFinish(), calendar: calendar, onlineEvent: daily.mixed)
          detail = L10n.text("Verified daily finish") + " · " + MobileForumDaily.scoreLabel(result.score)
        }
        try daily.archive.saveDesktopCheckpoint(nil, for: event)
      } else if let neo = session as? NeoLemmixSession, let event = neo.forumEvent {
        if neo.didWin {
          let result = try daily.archive.recordFinish(neo.verifiedForumFinish(), event: event, onlineEvent: daily.mixed)
          detail = L10n.text("Verified daily finish") + " · " + MobileForumDailyArchive.scoreLabel(result.score)
        }
        try daily.archive.saveDesktopCheckpoint(nil, for: event)
      } else { throw ForumMixedCalendarError.invalidManifest }
    } catch {
      detail = L10n.text("Daily result could not be verified or saved.")
      canRetry = false
    }
    playfield.overlayTitle = session.didWin && canRetry ? L10n.text("Daily Challenge Complete") : L10n.text("Daily Challenge")
    playfield.overlayLines = [detail, ForumOnlinePresentation.status(try? daily.archive.onlineOutbox())]
    playfield.overlayFooter = L10n.text("Return to Daily Challenge")
    let result = GameMenuPage(title: playfield.overlayTitle ?? L10n.text("Daily Challenge"), subtitle: MobileForumDaily.dateLabel(daily.mixed.utcDay))
    result.setStatistics([detail])
    let back = result.addPrimaryAction(L10n.text("Daily Challenge")) { [weak self] in self?.returnToLibrary() }
    if canRetry {
      result.addSecondaryAction(L10n.text("Retry")) { [weak self] in self?.startForumDaily(day: daily.mixed.utcDay, fresh: true) }
    } else {
      result.addSecondaryAction(L10n.text("Try saving again")) { [weak self] in self?.finishForumDaily() }
    }
    GameScreen.shared.present(result, owner: window, focus: back)
  }

  private func showWeeklyRescue() {
    let service = GameCenterScores.shared
    guard let round = service.weeklyRound() else { return }
    let store = ArcadeStore.shared
    let profile = store.playingProfileID
    let initial = WeeklyRescueArt.page(round: round, service: service,
      history: store.records.trolley, profileID: profile)
    let page = GameMenuPage(title: initial.title, subtitle: initial.subtitle)
    page.setStatistics(initial.details)
    let play = page.addPrimaryAction(L10n.text("Play")) { [weak self] in self?.startWeeklyRescue(round) }
    let connect = page.addSecondaryAction(L10n.text("Connect Game Center")) { [weak self] in
      guard let self, let config = service.configuration else { return }
      service.connect(profileID: profile, window: self.window, boardID: config.starsID,
                      history: store.records.trolley) { [weak service] in
        service?.refreshWeekly()
      }
    }
    let invite = page.addSecondaryAction(L10n.text("Challenge a Friend"), at: 1) {
      Task { await AppleWeeklyRescue.invite() }
    }
    connect.isHidden = service.account != nil
    invite.isHidden = !AppleWeeklyRescue.canInvite || service.weeklyFriends(for: round) == nil
    page.onBack = { [weak page] in
      service.onWeeklyChange = nil
      if let page { GameScreen.shared.dismiss(page) }
    }
    service.onWeeklyChange = { [weak page, weak connect, weak invite] in
      guard let page, GameScreen.shared.contains(page) else { return }
      let current = WeeklyRescueArt.page(round: round, service: service,
        history: store.records.trolley, profileID: profile)
      page.setStatistics(current.details)
      connect?.isHidden = service.account != nil
      invite?.isHidden = !AppleWeeklyRescue.canInvite || service.weeklyFriends(for: round) == nil
      page.needsLayout = true
    }
    GameScreen.shared.present(page, owner: window, focus: play)
    service.refreshWeekly()
  }

  private func startWeeklyRescue(_ round: WeeklyRescue.Round) {
    guard round.contains(Date()) else { returnFromWeeklyRescue(); return }
    guard !ArcadeStore.shared.hotSeatIsActive else {
      GameScreen.shared.message(L10n.text("Weekly Rescue"), detail: L10n.text("Return to solo to play."))
      return
    }
    guard canLeaveCurrentAttempt() else { return }
    let puzzle = round.puzzle
    guard let level = puzzle.source, let styles = puzzle.stylesRoot else { return }
    let identity = LevelCatalogueIdentity(engine: .neolemmix, packID: puzzle.conditions.packID, levelID: level.levelID)
    ArcadeWindow.shared.close()
    guard loadNxlv(level.url, stylesDirectory: styles, catalogueIdentity: identity,
                   packName: L10n.text("Weekly Rescue"), expectedSourceRevision: level.sourceRevision, weeklyRound: round) else {
      GameScreen.shared.message(L10n.text("Weekly Rescue"), detail: L10n.text("Matching game data unavailable"))
      return
    }
  }

  private func retryWeeklyRescue(_ round: WeeklyRescue.Round) {
    startWeeklyRescue(round)
  }

  private func returnFromWeeklyRescue() {
    ArcadeWindow.shared.close()
    returnToLibrary()
    showWeeklyRescue()
  }

  /// Profile groups career actions separately from actions for all players.
  @objc private func showProfileHub() {
    let page = GameMenuPage(title: L10n.text("Profile"), subtitle: ArcadeStore.shared.playingProfile?.initials ?? "")
    let records = page.addListAction(L10n.text("Records"), at: 0) { [weak self] in self?.showLevelRecords() }
    page.addListAction(L10n.text("Achievements"), at: 1) { [weak self] in self?.showAchievements() }
    page.addListAction(L10n.text("Statistics"), at: 2) { [weak self] in self?.showProfileStatistics() }
    page.addListAction(L10n.text("Players"), at: 3, section: L10n.text("All players")) { [weak self] in self?.showProfiles() }
    page.addListAction(L10n.text("Cloud saves"), at: 4) { [weak self] in self?.showCloudSaves() }
    page.addListAction(L10n.text("Play Insights"), at: 5) { [weak self] in self?.showPlayInsights() }
    GameScreen.shared.present(page, owner: window, focus: records)
  }

  @objc private func showProfileStatistics() {
    let store = ArcadeStore.shared
    let model = MobileCareerArt.profileStatisticsPage(records: store.records, profileID: store.playingProfileID,
      name: store.playingProfile?.initials ?? "", storageError: store.storageError)
    let statistics = GameMenuPage(title: model.title, subtitle: model.subtitle)
    if store.storageError != nil { statistics.setDetail(model.details.joined(separator: "\n")) }
    else { statistics.setStatistics(model.details) }
    GameScreen.shared.present(statistics, owner: window)
  }

  @objc private func showProfiles() {
    let canSwitch = !sequenceIsActive && (nativeL2Window?.canSwitchProfile ?? nativeL3Window?.canSwitchProfile
      ?? (phase != .playing || session == nil || session?.isComplete == true))
    ArcadeWindow.shared.showProfiles(canSwitch: canSwitch, owner: window, beforeSwitch: { [weak self] in
        try self?.saveBeforeSessionChange()
        ReplayMovieWindow.shared.close(); self?.returnToLibrary()
      },
      afterSwitch: { [weak self] in
        guard let self else { return }
        self.refreshPlayerControls()
        self.progress = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(progressKey))
          .flatMap { try? ModernCampaignProgress(encoded: $0) } ?? ModernCampaignProgress()
        self.achievements = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(achievementProgressKey))
          .flatMap { try? JSONDecoder().decode(ClassicAchievementProgress.self, from: $0) } ?? ClassicAchievementProgress()
        self.achievementsWindow.update(progress: self.achievements)
        self.reloadSessionCampaign()
        if self.dataSets.indices.contains(self.gamePicker.indexOfSelectedItem) { self.selectDataSet() }
        self.refreshSequelProgress(); self.renderScreen()
      }, background: nativeL2Window?.arcadeBackdrop ?? nativeL3Window?.arcadeBackdrop ?? playfield.levelImage)
  }

  private func nextLevel() {
    if forumDaily != nil { returnToLibrary(); return }
    guard allowNavigationAwayFromSequence() else { return }
    guard currentNxlvURL == nil, let campaign else { return }
    let next = picker.indexOfSelectedItem + 1
    guard next < campaign.levels.count else {
      _ = advanceToNextTitle()
      return
    }
    picker.selectItem(at: next)
    levelChanged()
  }

  private var assignmentFocus = AssignmentFocus()
  private var gameplayKeyboard: GameplayKeyboard?

  @objc private func showLevelHints() {
    presentLevelHints(guided: false)
  }

  private func presentLevelHints(guided: Bool) {
    guard forumDaily == nil else { return }
    if let nativeL2Window { nativeL2Window.showLevelHints(); return }
    if let nativeL3Window { nativeL3Window.showLevelHints(); return }
    guard let session, phase == .playing || phase == .briefing || phase == .results else {
      GameScreen.shared.message(L10n.text("Level hints"), detail: L10n.text("Start a level, then choose Help > Level hints or press i."))
      return
    }
    let checked = LevelHintCatalogue.load().flatMap { catalogue, engine in
      catalogue.level(for: arcadeLevel?.conditions?.levelFingerprint ?? "", engine: engine)
    }
    var deck = checked?.deck ?? .practice(title: arcadeLevel?.title ?? L10n.text("Current level"),
      skills: session.skills.filter { $0.count > 0 || $0.isInfinite }.map(\.name))
    if session is NeoLemmixSession, let level = neoArtworkContext?.level,
       let lesson = NeoLemmixLesson(level: level) {
      var input: NeoLemmixLesson.Input = .mouse
      if settings.controllerEnabled, GCController.controllers().contains(where: { $0.extendedGamepad != nil }) {
        let names = Dictionary(uniqueKeysWithValues: ControllerBindings.Button.allCases.map {
          ($0, ControllerDevicePresentation.name($0))
        })
        input = NeoLemmixLessonArt.controller(settings, device: .init(names: names), television: false)
      }
      if let stage = lesson.stage(for: input) { deck = deck.addingLesson(stage) }
    }
    isPaused = true; panel.isPaused = true; accumulator = 0
    screenFlash.clear(); pointerCapture.reset(); panel.needsDisplay = true
    if guided, deck.includesLesson {
      playfield.startCountdown.cancel()
      LevelHintWindow.shared.showIntroduction(deck, owner: window, play: { [weak self, weak session] in
        guard let self, let session, self.session === session, self.isPaused else { return }
        self.togglePause()
      }, library: { [weak self] in self?.returnToLibrary() })
      return
    }
    LevelHintWindow.shared.show(deck, image: hintMap, owner: window,
      solutionSession: session as? ClassicSession, solutionSource: playfield, solutionEffects: effects,
      allows25x: settings.ridiculousSpeedEnabled,
      runID: arcadeRunID, ownerKey: solutionRetentionKey, pauseForSolution: { [weak self, weak session] in
        guard let self, let session, self.session === session else { return }
        self.pauseLiveForSolution(session)
      }, onDismiss: { [weak self, weak session] in
      guard let self, let session, self.session === session else { return }
      self.isPaused = true
      self.panel.isPaused = self.isPaused
      self.accumulator = 0; self.lastStepTime = nil; self.panel.needsDisplay = true
    })
  }

  private func pauseLiveForSolution(_ expected: any GameSession) {
    guard session === expected else { return }
    isPaused = true; panel.isPaused = true; accumulator = 0
    playfield.startCountdown.cancel(); speedControl.cancelInput(); pointerCapture.reset()
    lastStepTime = nil; panel.needsDisplay = true
  }

  private var solutionRetentionKey: String {
    [arcadeProfileID, arcadeHotSeatID ?? "", checkpointLocation.map { "\($0.0)|\($0.1)" } ?? "",
      checkpointSourceURL?.standardizedFileURL.path ?? "", checkpointFan.map { String($0.index) } ?? ""]
      .joined(separator: "|")
  }

  @objc private func showKeyboardCommands() {
    if let nativeL2Window { nativeL2Window.showKeyboardCommands(); return }
    if let nativeL3Window { nativeL3Window.showKeyboardCommands(); return }
    gameplayKeyboard?.showCommandList()
  }

  private func installKeyboardShortcuts() {
    ArcadeWindow.shared.requestReturnToSolo = { [weak self] in
      guard let self else { return }
      let arcade = ArcadeStore.shared
      guard let hotSeatID = arcade.hotSeatID else { return }
      GameScreen.shared.confirm(L10n.text("Leave Hot Seat?"), detail: L10n.text("Your shared campaign stays saved for later."),
        actionTitle: L10n.text("Return to solo"), owner: self.window) { [weak self] in
          guard let self, ArcadeStore.shared === arcade, arcade.hotSeatID == hotSeatID else { return }
          do {
            try self.saveBeforeSessionChange()
            self.returnToLibrary()
            guard ArcadeStore.shared === arcade, arcade.hotSeatID == hotSeatID else { return }
            arcade.endHotSeat()
            ArcadeWindow.shared.finishSession?()
          } catch {
            GameScreen.shared.message(L10n.text("Session not changed"), detail: error.localizedDescription)
          }
        }
    }
    ArcadeWindow.shared.confirmSessionChange = { [weak self] proceed in
      guard let self else { return }
      let completed = self.nativeL2Window?.hasCompletedAttempt ?? self.nativeL3Window?.hasCompletedAttempt
        ?? (self.phase == .results)
      if self.sequenceIsActive && !completed {
        guard self.allowNavigationAwayFromSequence() else { return }
      }
      let playing = !(self.nativeL2Window?.canSwitchProfile ?? self.nativeL3Window?.canSwitchProfile
        ?? (self.phase != .playing || self.session == nil || self.session?.isComplete == true))
      let sharedRun = ArcadeStore.shared.hotSeatIsActive && (self.session != nil || self.sequelIsActive)
      guard playing || sharedRun || self.sequenceIsActive else { proceed(); return }
      GameScreen.shared.confirm(L10n.text("Change Hot Seat players?"),
        detail: self.sequenceIsActive
          ? L10n.text("Return to the library to change players. Your saved run keeps its progress and next turn.")
          : L10n.text("Return to the library to change players. The current attempt keeps its owner and is saved for later."),
        actionTitle: L10n.text("Save and return to library"), owner: self.window) { [weak self] in
          do { try self?.saveBeforeSessionChange(); proceed() }
          catch { GameScreen.shared.message(L10n.text("Session not changed"), detail: error.localizedDescription) }
        }
    }
    ArcadeWindow.shared.prepareSession = { [weak self] in
      guard let self else { return nil }
      self.returnToLibrary()
      return self.window
    }
    ArcadeWindow.shared.finishSession = { [weak self] in
      guard let self else { return }
      self.reloadSessionCampaign()
      self.progress = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(progressKey))
        .flatMap { try? ModernCampaignProgress(encoded: $0) } ?? ModernCampaignProgress()
      self.achievements = UserDefaults.standard.data(forKey: ArcadeStore.shared.progressKey(achievementProgressKey))
        .flatMap { try? JSONDecoder().decode(ClassicAchievementProgress.self, from: $0) } ?? ClassicAchievementProgress()
      self.achievementsWindow.update(progress: self.achievements)
      self.refreshSequelProgress()
      self.renderScreen()
    }
    gameplayKeyboard?.removeNavigationControl()
    let keyboard = GameplayKeyboard(window: window)
    gameplayKeyboard = keyboard
    keyboard.navigationControlHeight = { [weak self] in
      guard let self else { return 44 }
      let frame = self.panel.controlBounds
      guard frame.height > 0 else { return 44 }
      if self.panel.isCRTSource,
         let top = self.crtView.viewPoint(fromSource: CGPoint(x: frame.midX, y: frame.minY + 320)),
         let bottom = self.crtView.viewPoint(fromSource: CGPoint(x: frame.midX, y: frame.maxY + 320)) {
        return abs(bottom.y - top.y)
      }
      return frame.height
    }
    keyboard.hints = { [weak self] in self?.showLevelHints() }
    keyboard.openRetainedSolution = { [weak self] in
      guard let self, !GameScreen.shared.isPresented, LevelHintWindow.shared.hasSolution(for: self.arcadeRunID) else { return false }
      LevelHintWindow.shared.selectSolutionMode(.solution)
      return true
    }
    keyboard.settings = { [weak self] in self?.showSettings() }
    keyboard.nextGraphics = { [weak self] in self?.cycleGameplayGraphics() }
    keyboard.graphicsAvailable = { [weak self] in self?.session is NeoLemmixSession || (self?.gameplayGraphics.count ?? 0) > 1 }
    keyboard.graphicsName = { [weak self] in
      guard let self else { return "" }
      guard self.session is NeoLemmixSession else { return self.activeGraphics.displayName }
      let pair = self.settings.neoLemmixArtwork
      return pair.title
    }
    keyboard.djShuffle = { [weak self] in self?.shuffleMusic() }
    keyboard.playNextTune = { [weak self] in self?.playNextTune() }
    keyboard.pauseOnInterruption = { [weak self] in self?.settings.pauseOnInterruption ?? true }
    keyboard.onInterruption = { [weak self] in self?.interruptGameplay() }
    keyboard.controllerEnabled = { [weak self] in self?.settings.controllerEnabled ?? false }
    keyboard.controllerTapSpeed = { [weak self] in self?.settings.controllerTapSpeed ?? true }
    keyboard.controllerMappings = { [weak self] in self?.settings.controllerMappings ?? [:] }
    keyboard.controllerSwapSticks = { [weak self] in self?.settings.controllerSwapSticks ?? false }
    keyboard.ownsController = { [weak self] in self?.sequelIsActive == false }
    keyboard.retry = { [weak self] in self?.retry() }
    keyboard.rewind = { [weak self] in self?.rewind(seconds: 2) }
    keyboard.controllerRewindHeld = { [weak self] held in
      guard let self else { return }
      if held { self.beginContinuousRewind() }
      else if self.rewindHeld { self.endContinuousRewind() }
    }
    keyboard.step = { [weak self] direction in
      if direction < 0 { self?.stepBackward() } else { self?.stepForward() }
    }
    keyboard.endRun = { [weak self] in
      guard let self, self.session?.isComplete == false else { return }
      if self.session?.canUndoNuke == true { self.handle(.nuke); return }
      GameScreen.shared.confirm(L10n.text("End this run?"), detail: L10n.text("Start the nuke countdown for the remaining lemmings."),
        actionTitle: L10n.text("Start nuke"), owner: self.window) { [weak self] in self?.handle(.nuke) }
    }
    keyboard.menuActive = { [weak self] in self?.sequelIsActive == false && self?.phase != .playing }
    keyboard.menuKey = { [weak self] key in
      guard let self else { return }
      switch key {
      case "\r": self.advancePhase()
      case "up", "left", "down", "right": self.moveMenuChoice(key)
      case "\u{1b}":
        if self.browserReturn != nil { self.returnToBrowsing() }
        else if !self.retreatFanScreen() { self.returnToLibrary() }
      default: break
      }
    }
    keyboard.active = { [weak self] in
      guard let self else { return false }
      return self.phase == .playing && !GameScreen.shared.isPresented && !self.sequelIsActive && self.session?.isComplete == false
    }
    keyboard.musicDisplayArea = { [weak self] in
      guard let self, let root = self.window.contentView else { return nil }
      if self.tubeIsActive {
        let height = root.bounds.height * 0.8
        return CGRect(x: root.bounds.minX, y: root.isFlipped ? root.bounds.minY : root.bounds.maxY - height,
          width: root.bounds.width, height: height)
      }
      return root.convert(self.playfield.bounds, from: self.playfield)
    }
    keyboard.playingTrack = { [weak self] in
      guard let self, self.settings.music != .silent else { return nil }
      let url = self.dj.currentURL ?? (self.music.isRunning ? self.music.currentURL : nil)
        ?? (self.soundtrack.hasCurrentTrack ? self.soundtrack.currentURL : nil)
      return url.map { PlayingTrackMetadata.track(url: $0, fallbackTitle: self.music.currentURL == $0 ? self.music.currentTitle : nil) }
    }
    keyboard.assignSelected = { [weak self] in
      guard let self, let id = self.playfield.assignmentHighlight.target ?? self.playfield.pointerLemmingID else { return }
      self.assign(id)
    }
    keyboard.togglePause = { [weak self] in self?.togglePause() }
    keyboard.movePointer = { [weak self] dx, dy in self?.playfield.moveControllerPointer(dx, dy) }
    keyboard.panCamera = { [weak self] dx, dy in
      guard let self else { return }
      self.playfield.assignmentHighlight.clear()
      self.playfield.viewport.scroll(dx: dx, dy: dy); self.playfield.needsDisplay = true; self.syncPanelViewport()
    }
    keyboard.focusUnassigned = { [weak self] direction in
      guard let self, let session = self.session else { return }
      guard let id = self.assignmentFocus.next(activeIDs: session.lemmings.map(\.id), direction: direction) else {
        self.setStatus(L10n.text("No unassigned lemmings")); return
      }
      self.focusLemming(id)
    }
    keyboard.focusLast = { [weak self] in
      guard let self, let id = self.assignmentFocus.lastID else { return }
      self.focusLemming(id)
    }
    keyboard.repeatAssignment = { [weak self] in
      guard let self, let skill = self.assignmentFocus.lastSkill,
        let id = self.playfield.assignmentHighlight.target ?? self.playfield.pointerLemmingID else { return }
      let previous = self.panel.selectedSkillIndex
      self.panel.selectedSkillIndex = skill; self.assign(id); self.panel.selectedSkillIndex = previous
    }
    keyboard.speedControl = speedControl
    keyboard.precisionZoom = { [weak self] kind in self?.togglePrecisionZoom(kind) }
    keyboard.extraSkill = { [weak self] in self?.useExtraSkill() }
    keyboard.extraSkillTitle = { [weak self] in self?.extraSkillTitle ?? L10n.text("Bonus skill") }
    keyboard.extraSkillHelp = { [weak self] in self?.extraSkillHelp ?? "" }
    keyboard.extraSkillAvailable = { [weak self] in self?.extraSkillAvailable ?? false }
    speedControl.onMusicPitchChange = { [weak self] cents in
      self?.music.setSpeedPitch(cents)
      self?.soundtrack.setSpeedPitch(cents)
      self?.dj.setSpeedPitch(cents)
    }
    keyboard.modern = { [weak self] in self?.settings.modernControlsEnabled ?? true }
    speedControl.onChange = { [weak self] in
      guard let self else { return }
      self.accumulator = 0
      if self.speedControl.isFast { self.gameplayKeyboard?.showControlTip(.speed) }
      self.panel.isFastForward = self.isFastForward
      self.panel.speedChoiceLabel = self.speedControl.choiceLabel
      self.panel.speedLabel = self.speedControl.panelLabel
      self.panel.needsDisplay = true; self.updateStatus()
    }
    panel.onSpeedPress = { [weak self] time, count in
      guard let self, self.phase == .playing, self.session?.isComplete == false else { return }
      self.speedControl.pointerDown(at: time, clickCount: count)
    }
    panel.onSpeedRelease = { [weak self] time in self?.speedControl.release(.mouse, at: time) }
    panel.onSpeedStep = { [weak self] direction, time in self?.speedControl.step(direction, at: time) }
    panel.onSpeedClick = { [weak self] time, count in
      guard let self, self.phase == .playing, self.session?.isComplete == false else { return }
      self.speedControl.tap(at: time, clickCount: count)
    }
    keyboard.cycle = { [weak self] direction in
      guard let self, let session = self.session,
        let index = SkillShortcuts.cycle(from: self.panel.selectedSkillIndex, direction: direction,
          available: session.skills.map { $0.isInfinite || $0.count > 0 }) else { return }
      self.handle(.skill(index))
    }
    keyboard.rate = { [weak self] delta in
      guard let self else { return }
      self.handle(delta < 0 ? .rateDown : .rateUp)
    }
    keyboard.rateLimit = { [weak self] direction in
      guard let self else { return }
      self.setGameplayRateLimit(maximum: self.session is NeoLemmixSession ? direction < 0 : direction > 0)
    }
    keyboard.nukeToggle = { [weak self] in
      guard let self, self.phase == .playing, self.session?.isComplete == false else { return }
      self.handle(.nuke)
    }
    keyboard.centre = { [weak self] entrance in
      guard let self, let session = self.session, let x = entrance ? session.entranceX : session.exitX else { return }
      if let y = entrance ? session.entranceY : session.exitY {
        self.playfield.viewport.scroll(dx: 0, dy: Double(y) - self.playfield.viewport.scrollY - self.playfield.viewport.visibleSize.height / 2)
      }
      self.scrollBy(Double(x) - self.playfield.viewport.scrollX - self.playfield.viewport.visibleSize.width / 2)
    }
    keyboard.overlayControls = { [weak self] in
      guard let self else { return [] }
      return self.tubeIsActive ? (self.crtView.accessibleContent?() ?? []) : self.panel.accessibleControls(owner: self.panel)
    }
    keyboard.skillNames = { [weak self] in self?.session?.skills.map(\.name) ?? [] }
    keyboard.contextCommands = {
      [KeyboardCommand(keys: "← / →", action: L10n.text("Pan the level"), group: L10n.text("Camera")),
       KeyboardCommand(keys: "N", action: L10n.text("Next level"), group: L10n.text("Gameplay")),
       KeyboardCommand(keys: L10n.text("Q / Escape"), action: L10n.text("Save run and return to library"), group: L10n.text("Gameplay")),
       KeyboardCommand(keys: "↑ / ↓", action: L10n.text("Choose rank"), group: L10n.text("Menus & results")),
       KeyboardCommand(keys: L10n.text("Return / Space"), action: L10n.text("Continue or start level"), group: L10n.text("Menus & results")),
       KeyboardCommand(keys: L10n.text("V / S"), action: L10n.text("Review / save replay after a result"), group: L10n.text("Menus & results"))]
    }
    keyboard.engineCommands = { [weak self] in
      GameplayKeyboard.playCommands(pauseKey: "Space / P", retry: false, nuke: true,
        scrollWheelZoom: self?.settings.scrollWheelZoomEnabled ?? true)
    }
    keyboard.inspectionAvailable = { [weak self] in
      guard let self else { return false }
      return self.settings.inspectWhilePaused && self.phase == .playing && self.isPaused && self.session is ClassicSession
        && !self.playfield.startCountdown.isActive
    }
    playfield.inspectionSelectionAvailable = keyboard.inspectionAvailable
    keyboard.inspectionHoverID = { [weak self] in self?.playfield.inspectionPointerID }
    keyboard.inspectionHoverRevision = { [weak self] in
      guard let self, let classic = self.session as? ClassicSession else { return "" }
      return "\(FamiliarNamesStore.shared.revision):\(self.arcadeRunID):\(classic.currentTick):\(classic.skills.map(\.count)):\(classic.undoCount)"
    }
    keyboard.inspectionHoverSnapshot = { [weak self] in
      guard let classic = self?.session as? ClassicSession,
            let commands = try? classic.recoveryEvents.map(LeaderboardActionReplay.Command.classic) else { return nil }
      return try? LemmingInspection(initial: .classic(classic.initialSimulation), current: .classic(classic.simulation), commands: commands, familiarNames: .shared)
    }
    keyboard.inspectLemmings = { [weak self] in
      guard let self, self.phase == .playing, self.isPaused,
            !self.playfield.startCountdown.isActive, let classic = self.session as? ClassicSession,
            let commands = try? classic.recoveryEvents.map(LeaderboardActionReplay.Command.classic),
            let snapshot = try? LemmingInspection(initial: .classic(classic.initialSimulation),
                current: .classic(classic.simulation), commands: commands, familiarNames: .shared) else { return }
      GameScreen.shared.present(LemmingInspectionPage(snapshot: snapshot, selectedID: self.playfield.inspectionPointerID), owner: self.window)
    }
    keyboard.pauseForHelp = { [weak self] in
      guard let self else { return {} }
      if !self.isPaused { self.togglePause() }
      return {}
    }
    keyboard.mainMenu = { [weak self] in self?.returnToBrowsing() }
    keyboard.navigationReduceMotion = { [weak self] in
        self?.settings.reduceMotion == true || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    keyboard.showSongInfo = { [weak self] in self?.settings.showSongInfo ?? true }
    keyboard.navigationArtworkOpacityChanged = { [weak self] in self?.playfield.precisionStatusOpacity = $0 }
    keyboard.rewardStatus = { [weak self] in self?.playfield.precisionStatus }
    keyboard.rewardDisplayArea = { [weak self] in
      guard let self, let root = self.window.contentView else { return nil }
      if self.tubeIsActive {
        let badge = self.playfield.rewardBadgeRect
        guard let first = self.crtView.viewPoint(fromSource: badge.origin),
              let last = self.crtView.viewPoint(fromSource: CGPoint(x: badge.maxX, y: badge.maxY)) else { return nil }
        return root.convert(CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
          width: abs(last.x - first.x), height: abs(last.y - first.y)), from: self.crtView)
      }
      return root.convert(self.playfield.rewardBadgeRect, from: self.playfield)
    }
    keyboard.fadeMenuButton = { [weak self] in self?.settings.fadeMenuButton ?? true }
    keyboard.navigationAvailable = { [weak self] in
      guard let self else { return false }
      return self.phase == .playing || self.phase == .results
        || (self.flow.map { $0.screen != .title } ?? false) || self.fanPlaying || self.currentNxlvURL != nil
    }
    keyboard.escape = { [weak self, weak keyboard] in
      guard let self else { return }
      if self.cancelRewindToOrigin() { return }
      if self.isLearningJourneyActive { self.presentLearningPause(); return }
      if self.sequencePlayingIdentity != nil, self.sequencePlaylistStore?.activeRun?.source == .easyPuzzles {
        self.presentEasyPuzzlePause()
        return
      }
      _ = keyboard?.pauseForHelp()
      self.presentPauseMenu()
    }

    NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
      guard let self else { return event }
      return self.handleClassicKeyboardEvent(event)
    }
  }

  /// Routes real keyboard events independently of the AppKit event queue.
  private func handleClassicKeyboardEvent(_ event: NSEvent) -> NSEvent? {
    guard !GameScreen.shared.isPresented, !self.sequelIsActive, event.window === self.window, self.window?.attachedSheet == nil,
      event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
    if self.window?.firstResponder is NSTextView { return event }

    if event.type == .keyUp, event.charactersIgnoringModifiers == "," {
      self.backwardKeyHeld = false
      self.backwardKeyTimer?.invalidate()
      self.backwardKeyTimer = nil
      if self.rewindHeld { self.endContinuousRewind() }
      return nil
    }
    if event.type == .keyUp, event.charactersIgnoringModifiers == "." {
      self.forwardKeyHeld = false
      self.forwardKeyTimer?.invalidate()
      self.forwardKeyTimer = nil
      if self.forwardHeld { self.endContinuousStepForward() }
      return nil
    }

    guard event.type == .keyDown else { return event }
    if event.keyCode == 53 || event.charactersIgnoringModifiers?.lowercased() == "q",
       phase == .playing || phase == .results || fanPlaying || currentNxlvURL != nil {
      if !event.isARepeat { returnToBrowsing() }
      return nil
    }
    if event.isARepeat, [" ", "p"].contains(event.charactersIgnoringModifiers ?? "") { return nil }
    // Escape on Play returns to Home, like Play's Back button.
    if event.keyCode == 53, homeShowsPlay, flow?.screen == .title, phase != .playing, !GameScreen.shared.isPresented {
      if !event.isARepeat { showHomePlay(false) }
      return nil
    }

    // A directly launched or restored game can outlive the campaign menu state.
    // Pause the active game before considering Space as a menu continuation.
    if phase == .playing, event.keyCode == 49 || event.charactersIgnoringModifiers?.lowercased() == "p" {
      if !event.isARepeat { togglePause() }
      return nil
    }

    if event.keyCode == 122 || event.charactersIgnoringModifiers?.lowercased() == "i" {
      if !event.isARepeat { self.showLevelHints() }
      return nil
    }

    let scrollStep = 24.0
    switch event.keyCode {
    case 123:
      if self.flow?.screen == .title, self.fanScreen == .off { self.moveMenuChoice("left"); return nil }
      if event.modifierFlags.contains(.shift) { self.stepBackward() }
      else { self.scrollBy(-scrollStep) }
      return nil
    case 124:
      if self.flow?.screen == .title, self.fanScreen == .off { self.moveMenuChoice("right"); return nil }
      if event.modifierFlags.contains(.shift) { self.stepForward() }
      else { self.scrollBy(scrollStep) }
      return nil
    default: break
    }

    guard let characters = event.charactersIgnoringModifiers?.lowercased() else { return event }
    if self.phase == .results, self.session?.isComplete == true {
      if characters == "v" { self.runMovie.review(); return nil }
      if characters == "s" { self.runMovie.review(save: true); return nil }
    }
    if self.phase == .playing, let session = self.session,
      let index = SkillShortcuts(names: session.skills.map(\.name)).index(for: characters, current: self.panel.selectedSkillIndex, modern: self.settings.modernControlsEnabled) {
      self.handle(.skill(index))
      return nil
    }
    // Screen keys come first, so they are not eaten by gameplay bindings.
    if let screen = self.flow?.screen, !screen.isPlaying {
      switch event.keyCode {
      case 125: self.moveMenuChoice("down"); return nil
      case 126: self.moveMenuChoice("up"); return nil
      case 36, 76: self.advancePhase(); return nil     // return, enter
      case 53:                                          // escape
        if self.retreatFanScreen() { return nil }
        if screen == .quitConfirm { self.cancelQuit() }
        else { self.returnToLibrary() }
        return nil
      default: break
      }
      if characters == " " { self.advancePhase(); return nil }
      if characters == "q" {
        if !event.isARepeat { self.requestQuit() }
        return nil
      }
    }

    switch characters {
    case ",":
      if !event.isARepeat {
        self.backwardKeyHeld = true
        guard self.stepBackward() else {
          self.backwardKeyHeld = false
          return nil
        }
        self.backwardKeyTimer?.invalidate()
        self.backwardKeyTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
          MainActor.assumeIsolated {
            guard let self, self.backwardKeyHeld else { return }
            _ = self.beginContinuousRewind(preservingOrigin: true, advanceImmediately: false)
          }
        }
      }
    case ".":
      if !event.isARepeat {
        self.forwardKeyHeld = true
        guard self.stepForward() else {
          self.forwardKeyHeld = false
          return nil
        }
        self.forwardKeyTimer?.invalidate()
        self.forwardKeyTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
          MainActor.assumeIsolated {
            guard let self, self.forwardKeyHeld else { return }
            self.beginContinuousStepForward(advanceImmediately: false)
          }
        }
      }
    case "\r":
      if self.phase == .playing { return event }
      self.advancePhase()
    case "q":
      if var current = self.flow {
        current.abandonLevel()
        self.flow = current
        self.renderScreen()
      }
    // While playing, N is the nuke toggle. Elsewhere it still opens the next level.
    case "n": if self.phase == .playing { self.handle(.nuke) } else { self.nextLevel() }
    case "r": self.retry()
    case " ":
      if self.phase == .playing { self.togglePause() } else { self.advancePhase() }
    case "p": self.togglePause()
    case "f": return event
    case "x": self.handle(.nuke)
    default: return event
    }
    return nil
  }

  // MARK: - Rewind

  private func beginContinuousRewind(preservingOrigin: Bool = false, advanceImmediately: Bool = true) -> Bool {
    guard let session, session.supportsRewind else {
      setStatus(L10n.text("This ruleset cannot rewind yet."))
      return false
    }
    guard !rewindHeld else { return false }
    if settings.replayMovesAfterRewind && !preservingOrigin { rewindOriginTick = session.currentTick }
    rewindHeld = true
    rewindTimer?.invalidate()
    playfield.beginRewindCue(at: session.currentTick)
    rewindTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { _ = self?.performRewind(seconds: 0.20) }
    }
    guard advanceImmediately else { return true }
    return performRewind(seconds: 0.20)
  }

  private func endContinuousRewind() {
    rewindHeld = false
    rewindTimer?.invalidate()
    rewindTimer = nil
    effects.silence()
    playfield.endRewindCue()
  }

  /// Restores the point where the current transport gesture started.
  private func cancelRewindToOrigin() -> Bool {
    guard let origin = rewindOriginTick, let session, session.currentTick != origin else { return false }
    if rewindHeld { endContinuousRewind() }
    while session.currentTick < origin, session.stepForward() {}
    while session.currentTick > origin, session.stepBackward() {}
    guard session.currentTick == origin else { return false }
    rewindOriginTick = nil
    isPaused = true; panel.isPaused = true; accumulator = 0
    effects.silence(); refreshAfterSeek()
    return true
  }

  private func playRewindMusic() {
    music.playRewind(); soundtrack.playRewind(); dj.playRewind()
  }

  private func beginContinuousStepForward(advanceImmediately: Bool = true) {
    guard phase == .playing, session?.supportsRewind == true else { return }
    guard !forwardHeld else { return }
    forwardHeld = true
    forwardTimer?.invalidate()
    forwardTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.stepForward() else { self?.endContinuousStepForward(); return }
      }
    }
    guard !advanceImmediately || stepForward() else {
      endContinuousStepForward()
      return
    }
  }

  private func endContinuousStepForward() {
    forwardHeld = false
    forwardTimer?.invalidate()
    forwardTimer = nil
  }

  @discardableResult
  private func performRewind(seconds: Double) -> Bool {
    playfield.prepareRewindEffects()
    guard let session, session.supportsRewind, session.rewind(seconds: seconds) else {
      if rewindHeld { endContinuousRewind() }
      return false
    }
    if !settings.replayMovesAfterRewind { session.resumeFromRewind() }
    effects.playRewindScrub()
    isPaused = true
    panel.isPaused = true
    refreshAfterSeek()
    playRewindMusic()
    return true
  }

  private func rewind(seconds: Double) {
    guard let session, session.supportsRewind else {
      setStatus(L10n.text("This ruleset cannot rewind yet."))
      return
    }
    if settings.replayMovesAfterRewind { rewindOriginTick = rewindOriginTick ?? session.currentTick }
    playfield.beginRewindCue(at: session.currentTick)
    guard performRewind(seconds: seconds) else {
      playfield.endRewindCue()
      setStatus(L10n.text("Already at the start of the history."))
      return
    }
    playfield.endRewindCue()
    gameplayKeyboard?.showControlTip(.rewind)
  }

  @discardableResult
  private func stepBackward() -> Bool {
    guard let session, session.supportsRewind else { return false }
    if settings.replayMovesAfterRewind { rewindOriginTick = rewindOriginTick ?? session.currentTick }
    playfield.beginRewindCue(at: session.currentTick)
    playfield.prepareRewindEffects()
    guard session.stepBackward() else {
      playfield.endRewindCue()
      return false
    }
    if !settings.replayMovesAfterRewind { session.resumeFromRewind() }
    isPaused = true
    panel.isPaused = true
    refreshAfterSeek()
    effects.playRewindScrub()
    playRewindMusic()
    playfield.endRewindCue()
    return true
  }

  @discardableResult
  private func stepForward() -> Bool {
    guard phase == .playing, let session else { return false }
    let previousExplosions = Set(session.lemmings.filter { $0.pose == .explosion }.map(\.id))
    countdownWarning.reset(seconds: session.remainingSeconds)
    let previousRate = (session as? NeoLemmixSession)?.simulation.spawnInterval ?? session.rate
    if !settings.replayMovesAfterRewind { session.resumeFromRewind() }
    guard session.stepForward() else { return false }
    completeRateFeedback(from: previousRate, session: session)
    playfield.startCountdown.cancel()
    if countdownWarning.update(seconds: session.remainingSeconds) { effects.play(.timerWarning) }
    effects.play(session.lastPositionedCues)
    updateDJTelemetry(session)
    captureReplayFrame()
    isPaused = true
    panel.isPaused = true
    refreshAfterSeek()
    flashExplosions(previous: previousExplosions)
    finishSessionIfNeeded()
    return true
  }

  /// Redraws after moving through history, without playing sounds again.
  private func refreshAfterSeek() {
    if let session { haptics.seek(nuking: session.isNuking, tick: session.currentTick) }
    applyUserMusicPause()
    updateFailureMood()
    if let session { assignmentFocus.rewind(to: session.currentTick) }
    if let session { playfield.updateRewindCue(at: session.currentTick) }
    playfield.assignmentHighlight.clear()
    screenFlash.clear()
    accumulator = 0
    playfield.needsDisplay = true
    panel.needsDisplay = true
    updateStatus()
  }

  private func updateFailureMood(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    let nuking = (phase == .playing || phase == .results) && !sequelIsActive
      && session?.isNuking == true && settings.hdEffectsEnabled
    let allPopped = session.map { session in
      // Classic plays the pop as the explosion pose starts. Neo removes the
      // actor on its pop; its render list can also hide live teleporting actors.
      session.isComplete || (session is ClassicSession && session.lemmings.allSatisfy {
        $0.pose == .explosion || $0.pose == .exiting
      })
    } ?? false
    nukeMood.update(active: nuking, tick: session?.currentTick ?? 0,
      durationTicks: session is NeoLemmixSession ? NeoLemmixRules.bomberCountdownTicks : 79,
      remainingTicks: session?.lemmings.compactMap(\.countdown).min(), allPopped: allPopped, now: now)
    effects.setNukeActive(nuking && session?.isComplete == false)
    guard phase == .playing || phase == .results, let session else {
      completionGlow.set(active: false, now: now)
      failureMood.set(active: false, now: now)
      failureMusic.update(failed: false, isNuking: false, allPopped: false, now: now)
      return
    }
    let failed = session.isComplete ? !session.didWin : !session.canStillReachRequirement
    completionGlow.set(active: RescueCelebration.isSecured(saved: session.saved, required: session.required,
      isComplete: session.isComplete, didWin: session.didWin),
      brief: RescueCelebration.requiresAll(required: session.required, total: session.total), now: now)
    failureMood.set(active: failed, now: now)
    failureMusic.update(failed: failed, isNuking: session.isNuking, allPopped: allPopped,
      remainingTicks: session.lemmings.compactMap(\.countdown).min(),
      oneCountTicks: ClassicDOSRules.ticksPerSecond, tick: session.currentTick, now: now)
  }

  private func focusLemming(_ id: Int) {
    guard let lem = session?.lemmings.first(where: { $0.id == id }) else { return }
    playfield.viewport.scroll(dx: Double(lem.x) - playfield.viewport.scrollX - playfield.viewport.visibleSize.width / 2,
      dy: Double(lem.y) - playfield.viewport.scrollY - playfield.viewport.visibleSize.height / 2)
    playfield.assignmentHighlight.show(id); playfield.needsDisplay = true; syncPanelViewport()
  }

  private func scrollBy(_ dx: Double) {
    playfield.viewport.scroll(dx: dx, dy: 0)
    playfield.needsDisplay = true
    syncPanelViewport()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor private extension AppDelegate {
  func showCommunityPlaylists(query: String = "", index: Int = 0, following: Bool = false, link: UUID? = nil) {
    let profile = ArcadeStore.shared.records.activeProfileID
    let page = GameMenuPage(title: L10n.text("Community Playlists"), subtitle: following ? L10n.text("Following") : query)
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    let search = page.addPrimaryAction(L10n.text("Search")) { [weak self, weak page] in
      guard let self, let page else { return }
      self.communityPlaylistInput(L10n.text("Search playlists"), placeholder: L10n.text("Title or creator"), value: query) { [weak self, weak page] value in
        guard let self, let page else { return }
        GameScreen.shared.dismiss(page)
        self.showCommunityPlaylists(query: value)
      }
    }
    page.addSecondaryAction(L10n.text("Open link")) { [weak self, weak page] in
      guard let self, let page else { return }
      self.communityPlaylistInput(L10n.text("Open link"), placeholder: L10n.text("Playlist link or code")) { [weak self, weak page] value in
        guard let self, let page else { return }
        guard let id = self.communityPlaylists.linkID(value) else {
          GameScreen.shared.message(L10n.text("Playlists"), detail: CommunityPlaylistError.invalidLink.localizedDescription)
          return
        }
        self.openCommunityPlaylist(id, from: page)
      }
    }
    page.addSecondaryAction(following ? L10n.text("Browse") : L10n.text("Following"), at: 1) { [weak self, weak page] in
      guard let self, let page else { return }
      GameScreen.shared.dismiss(page)
      self.showCommunityPlaylists(following: !following)
    }
    GameScreen.shared.present(page, owner: window, focus: search)
    if let link { openCommunityPlaylist(link, from: page) }
    if !following { page.setStatistics([L10n.text("Loading…")]) }
    Task { [weak self, weak page] in
      guard let self, let page else { return }
      do {
        let result = following ? nil : try await self.communityPlaylists.browse(query: query, page: index)
        guard GameScreen.shared.contains(page), ArcadeStore.shared.records.activeProfileID == profile else { return }
        let items = (result?.playlists ?? self.communityPlaylists.following(profile)).filter {
          !self.communityPlaylists.isHidden($0.id, profile: profile)
        }
        page.setStatistics(items.isEmpty ? [L10n.text("No playlists")] : [])
        for (row, item) in items.enumerated() {
          weak var button: NSButton?
          button = page.addListAction(item.label, at: row) { [weak self, weak page] in
            guard let page else { return }
            self?.openCommunityPlaylist(item.id, from: page, showingFollows: following) { [weak page] in
              button?.removeFromSuperview()
              page?.needsLayout = true
            }
          }
        }
        if index > 0 {
          page.addListAction(L10n.text("Previous page"), at: items.count) { [weak self, weak page] in
            guard let self, let page else { return }
            GameScreen.shared.dismiss(page)
            self.showCommunityPlaylists(query: query, index: index - 1)
          }
        }
        if result?.hasMore == true {
          page.addListAction(L10n.text("Next page"), at: items.count + (index > 0 ? 1 : 0)) { [weak self, weak page] in
            guard let self, let page else { return }
            GameScreen.shared.dismiss(page)
            self.showCommunityPlaylists(query: query, index: index + 1)
          }
        }
      } catch {
        if GameScreen.shared.contains(page) { page.setStatistics([L10n.text("Community playlists unavailable")]) }
      }
    }
  }

  func communityPlaylistInput(_ title: String, placeholder: String, value: String = "", submit: @escaping (String) -> Void) {
    let page = GameMenuPage(title: title)
    let field = GameSearchField(frame: CGRect(x: 156, y: 166, width: 680, height: 48))
    field.placeholderString = placeholder
    field.setAccessibilityLabel(placeholder)
    field.stringValue = value
    page.body.addSubview(field)
    let action = page.addPrimaryAction(title == L10n.text("Open link") ? L10n.text("Open") : L10n.text("Search")) { [weak page, weak field] in
      guard let page, let field else { return }
      GameScreen.shared.dismiss(page)
      submit(field.stringValue)
    }
    action.keyEquivalent = "\r"
    action.keyEquivalentModifierMask = []
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: field)
  }

  func openCommunityPlaylist(_ id: UUID, from caller: GameMenuPage, showingFollows: Bool = false,
                             removeRow: (() -> Void)? = nil) {
    let profile = ArcadeStore.shared.records.activeProfileID
    guard !communityPlaylists.isHidden(id, profile: profile) else { return }
    Task { [weak self, weak caller] in
      guard let self else { return }
      do {
        let item = try await self.communityPlaylists.open(id)
        guard let caller, GameScreen.shared.controllerPage(in: self.window) === caller,
              ArcadeStore.shared.records.activeProfileID == profile else { return }
        self.communityPlaylists.refreshFollow(item.summary, profile: profile)
        self.showCommunityPlaylist(item, profile: profile, removeRow: removeRow)
      } catch {
        guard let caller, GameScreen.shared.controllerPage(in: self.window) === caller else { return }
        if showingFollows, let failure = error as? CommunityPlaylistError, case .unavailable = failure,
           let item = self.communityPlaylists.following(profile).first(where: { $0.id == id }) {
          GameScreen.shared.confirm(item.name, detail: failure.localizedDescription,
                                    actionTitle: L10n.text("Unfollow")) {
            self.communityPlaylists.toggleFollow(item, profile: profile)
            removeRow?()
          }
        } else { GameScreen.shared.message(L10n.text("Playlists"), detail: error.localizedDescription) }
      }
    }
  }

  func showCommunityPlaylist(_ item: CommunityPlaylist, profile: String, removeRow: (() -> Void)?) {
    let page = GameMenuPage(title: item.name, subtitle: L10n.text("By \(item.creator)"))
    let play = page.addPrimaryAction(L10n.text("Play")) { [weak self, weak page] in
      if let page { self?.playCommunityPlaylist(item, from: page) }
    }
    page.addSecondaryAction(L10n.text("Save a copy")) { [weak self] in
      guard let self, ArcadeStore.shared.records.activeProfileID == profile else { return }
      do {
        try self.playlistStore().add(item.makeRecoverableCopy(), select: false)
        GameScreen.shared.message(L10n.text("Playlist saved"), detail: item.name)
      } catch { GameScreen.shared.message(item.name, detail: error.localizedDescription) }
    }
    page.addSecondaryAction(L10n.text("Copy link"), at: 1) { [weak self] in self?.copyCommunityPlaylistLink(item.id) }
    let service = communityPlaylists
    func followTitle() -> String {
      service.following(profile).contains { $0.id == item.id } ? L10n.text("Unfollow") : L10n.text("Follow")
    }
    weak var follow: NSButton?
    follow = page.addListAction(followTitle(), at: 0) {
      service.toggleFollow(item.summary, profile: profile)
      follow?.title = followTitle()
      follow?.needsDisplay = true
    }
    page.addListAction(L10n.text("Report playlist"), at: 1) { [weak self, weak page] in
      guard let self, let page else { return }
      GameScreen.shared.confirm(L10n.text("Report playlist?"), detail: L10n.text("Send a report and hide this playlist."),
                                actionTitle: L10n.text("Report")) { [weak self, weak page] in
        Task {
          guard let self else { return }
          do {
            try await self.communityPlaylists.report(item.id, profile: profile)
            removeRow?()
            if let page, GameScreen.shared.contains(page) { GameScreen.shared.dismiss(page) }
          } catch { GameScreen.shared.message(L10n.text("Playlists"), detail: error.localizedDescription) }
        }
      }
    }
    for (index, level) in item.entries.enumerated() {
      let row = page.addListAction("\(level.levelName)  ·  \(level.packName)", at: index + 2) {}
      row.isEnabled = false
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: play)
  }

  func playCommunityPlaylist(_ item: CommunityPlaylist, from page: GameMenuPage) {
    let profile = ArcadeStore.shared.records.activeProfileID
    let scope = ArcadeStore.shared.hotSeatID
    let discovery = makeLevelBrowserDiscoveryTask()
    let loading = GameScreen.shared.beginLoading(owner: window)
    Task { [weak self, weak page] in
      let catalogue = await discovery.value
      GameScreen.shared.endLoading(loading)
      guard let catalogue, let self, let page, GameScreen.shared.controllerPage(in: self.window) === page,
            ArcadeStore.shared.records.activeProfileID == profile, ArcadeStore.shared.hotSeatID == scope else { return }
      self.rebuildLevelCatalogue(catalogue)
      let packs = Set(item.entries.map(\.identity.packID))
      self.ensureFanPacksResolved(forPackIDs: packs, title: item.name) { [weak self, weak page] _ in
        guard let self, let page, GameScreen.shared.contains(page),
              ArcadeStore.shared.records.activeProfileID == profile, ArcadeStore.shared.hotSeatID == scope else { return }
        do {
          let store = try self.playlistStore()
          let playlist = try item.makeCopy { level in
            guard let current = self.levelCatalogue.resolve(level.identity),
                  let revision = self.playlistSourceRevision(for: level.identity) else { throw CommunityPlaylistError.contentUnavailable }
            return try level.localEntry(catalogueRevision: self.levelCatalogue.revision, sourceRevision: revision, number: current.number)
          }
          if !playlist.entries.allSatisfy({ self.playlistResolution(for: $0).canStart }) {
            throw CommunityPlaylistError.contentUnavailable
          }
          let oldID = self.communityPlaylists.copyID(item, profile: profile)
          let existing = oldID.flatMap { store.playlist(id: $0) }
          let matching = existing.flatMap { old in
            old.name == playlist.name && old.entries.map(\.identity) == playlist.entries.map(\.identity)
              && old.entries.map(\.sourceRevision) == playlist.entries.map(\.sourceRevision)
              && old.entries.map(\.catalogueRevision) == playlist.entries.map(\.catalogueRevision) ? old : nil
          }
          let selection = matching ?? playlist
          if selection.id == playlist.id {
            try store.add(playlist, select: false)
            self.communityPlaylists.rememberCopy(playlist.id, of: item, profile: profile)
          }
          self.startResolvedPlaylist(id: selection.id, shuffled: false)
        } catch { GameScreen.shared.message(item.name, detail: error.localizedDescription) }
      }
    }
  }

  func copyCommunityPlaylistLink(_ id: UUID) {
    guard let link = communityPlaylists.link(id) else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(link.absoluteString, forType: .string)
    GameScreen.shared.message(L10n.text("Link copied"), detail: "")
  }

  func showPlaylistPublication(_ id: UUID) {
    let profile = ArcadeStore.shared.records.activeProfileID
    guard let list = try? playlistStore().playlist(id: id),
          let creator = ArcadeStore.shared.records.profile(profile)?.initials else { return }
    let page = GameMenuPage(title: L10n.text("Share playlist"), subtitle: list.name)
    let service = communityPlaylists
    let published = service.isPublished(id, profile: profile)
    page.setStatistics([L10n.text("Publish the level list and your initials (\(creator)).")])
    let publish = page.addPrimaryAction(published ? L10n.text("Publish update") : L10n.text("Publish")) { [weak self, weak page] in
      guard let self, let page else { return }
      Task {
        do {
          let entries = try list.entries.map { entry -> CommunityPlaylist.Level in
            guard !entry.identity.packID.hasPrefix("imported:") else { throw CommunityPlaylistError.unsupported }
            return .init(identity: entry.identity, sourceRevision: entry.sourceRevision,
                         packName: entry.packNameSnapshot, levelName: entry.levelNameSnapshot)
          }
          _ = try await service.publish(id: id, name: list.name, creator: creator, entries: entries, profile: profile)
          guard GameScreen.shared.contains(page) else { return }
          GameScreen.shared.dismiss(page)
          self.showPlaylistPublication(id)
        } catch { GameScreen.shared.message(list.name, detail: error.localizedDescription) }
      }
    }
    publish.isEnabled = !list.entries.isEmpty
    if published {
      page.addSecondaryAction(L10n.text("Copy link")) { [weak self] in self?.copyCommunityPlaylistLink(id) }
      page.addSecondaryAction(L10n.text("Unpublish"), at: 1) { [weak self, weak page] in
        guard let self, let page else { return }
        GameScreen.shared.confirm(L10n.text("Unpublish playlist?"), detail: L10n.text("Remove the playlist from Community."),
                                  actionTitle: L10n.text("Unpublish")) {
          Task {
            do {
              try await service.withdraw(id, profile: profile)
              guard GameScreen.shared.contains(page) else { return }
              GameScreen.shared.dismiss(page)
              self.showPlaylistPublication(id)
            } catch { GameScreen.shared.message(list.name, detail: error.localizedDescription) }
          }
        }
      }
    }
    page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
    GameScreen.shared.present(page, owner: window, focus: publish)
  }
}

#if !APP_INTEGRATION_TESTS
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
#endif
#endif
