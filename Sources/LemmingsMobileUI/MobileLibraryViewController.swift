#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsTVCore
import NxlvKit
import UIKit
import UniformTypeIdentifiers
import GameController

#if os(iOS) || os(visionOS)
extension MobileLibraryViewController: UIDocumentPickerDelegate {}
#endif

@MainActor final class MobileLibraryViewController: UIViewController {
    #if os(visionOS)
    var makeSpatialPlayfield: ((MobileSpatialGame) -> UIViewController)?
    #endif
    let configuration: LemmingsMobileConfiguration
    let developerTip: MobileDeveloperTipState?
    init(configuration: LemmingsMobileConfiguration = .current) {
        self.configuration = configuration
        developerTip = MobileSupportPolicy.usesTipPage(storeBuild: MobileResourceAccess.isStore, configuration: configuration)
            ? MobileDeveloperTipState(service: .shared) : nil
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    enum Route: Equatable {
        case home, play, support, family(MobileFamily), fanGroup([String]), sequelFanSources, levelCatalogue, levels, settings, settingsGroup(MobileSettingsGroup), language, controllerMappings, playInsights, soundtrack, data
        case firstPlayer, whatsNew, effectsWelcome, telemetryConsent, insightsToken, insightsClear, familiarNames
        case about, aboutForums, developerTip
        case levelDetails
        case journey, progression, techniques, rankings, weeklyRescue, forumDaily, forumDailyArchive, forumDailyDay(Int)
        case forumOnlineConsent, forumOnlineIdentity(Int), forumOnlineCountry(Int, Bool, String?), forumOnlineBoard(Int, String?)
        case communityPlaylists, communityPlaylist, communityPlaylistInput, communityPublication(UUID)
        case collections, creatorSpotlights, shortGames, l2Practice, playlists, playlist(UUID), addToPlaylist, players, cloudSaves, shuffleAll, hotSeat, hotSeats, progress, profileStatistics, progressPlayer(String), progressLevel(String, String?), records, achievements, recordLevel(String), recordHint(String)
    }
    #if os(tvOS)
    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let game { return [game] }
        return browserShown ? [browser] : [canvas]
    }
    #endif
    let supportPurchases = MobileSupportPurchases()
    #if os(iOS) || os(visionOS)
    var deskClockBlocksInput: Bool { deskClock != nil }
    let deskClockEntry = DeskClockAutomaticEntry()
    private weak var deskClockWindow: UIWindow?
    nonisolated(unsafe) private var deskClockTimer: Timer?
    #else
    var deskClockBlocksInput: Bool { false }
    #endif
    let scrollView = MobileMenuScrollView()
    #if os(iOS)
    private var menuBackGesture: UIScreenEdgePanGestureRecognizer?
    #endif
    private let homeBackdropView = MobileHomeBackdropView()
    private let menuBackdropView = UIView()
    private let homeBackdropLoader = MobileHomeBackdropLoader()
    private var homeBackdropTask: Task<Void, Never>?
    private var homeBackdropKey: String?
    private let loadingIntro = MobileLoadingIntro()
    private var playingAboutIntro = false
    #if os(tvOS)
    private var topShelfTask: Task<Void, Never>?
    #endif
    private var bookHomePanes = MobileDisplayRegions.BookHomePanes()
    private var usesMenuOverlay: Bool {
        #if os(iOS) || os(visionOS)
        usesHomeBox
        #else
        false
        #endif
    }
    private var usesHomeBox: Bool {
        #if os(tvOS)
        true
        #else
        // iPad and Duo share the tablet menu box. Its compact layout fits the folded Duo below
        // the camera without scrolling. Other phones keep the full-width menu.
        // Duo uses it folded and spanned, so the moving scenery shows behind both layouts.
        UIDevice.current.userInterfaceIdiom == .pad || min(view.bounds.width, view.bounds.height) >= 700
            || MobileSystemRegions.isFoldable(in: view)
        #endif
    }
    private var homeBackdropName: String { "home-scenery-" + (hotSeat?.scope ?? "solo") }
    let canvas = MobileMenuCanvas()
    let globalNavigation = MobileNavigationView()
    let settingsTabs = MobileSettingsTabsView()
    var selectedSettingsGroup = MobileSettingsGroup.gameplay
    private var settingsLandscape = false
    let listTools = MobileListToolsView()
    private let unfold = MobileUnfoldView()
    private var previousSize = CGSize.zero
    let browser = MobileLevelBrowserView()
    var browserShown = false
    var worldwideSavedTotal: Int?
    var nextSavedTotalRefresh: CFTimeInterval = 0
    var savedCountTask: Task<Void, Never>?
    var route = Route.home
    var forumOnlineBoardState:ForumOnlineBoardState = .unavailable
    var forumOnlineBoardTask:Task<Void,Never>?
    var forumOnlineInitialsDraft = ""
    var forumOnlineCountryDraft: String?
    var forumOnlineContinue: (() -> Void)?
    var forumOnlineConsentReturn = Route.home
    enum SharingPromptScreen { case choice, country, privacy }
    var sharingPromptScreen = SharingPromptScreen.choice
    var sharingPromptCountry: String?
    struct NavigationPosition {
        let route: Route
        let offset: CGPoint
        let focus: String?
    }
    private var navigationHistory: [NavigationPosition] = []
    var previousRoute: Route? { navigationHistory.last?.route }
    private var detailReturnPosition: NavigationPosition?

    func showLibraryDetail(_ page: GameFrontEnd.Page) {
        detailReturnPosition = NavigationPosition(route: route, offset: scrollView.contentOffset, focus: canvas.focusedID)
        canvas.page = page
        scrollView.setContentOffset(.zero, animated: false)
        view.setNeedsLayout()
    }
    var settingsReturn: (route: Route, offset: CGPoint, focus: String?)?
    var languageSelectionOriginal: InterfaceLanguage?
    var controllerEditor = MobileControllerEditor()
    var confirmingRecordsReset = false
    #if os(tvOS)
    let tvBuildInfo = MobileBuildInfo.current()
    #endif
    var mobileInsights = MobileInsightsState()
    var mobileAbout = MobileAboutState()
    var progressMetric = "stars"
    var progressProfileID: String?
    var progressLevelMetric = "full"
    var familiarNames = MobileFamiliarNamesState()
    var fanCountsTask: Task<Void, Never>?
    var fanCountGeneration = UUID()
    var shuffleTask: Task<Void, Never>?
    var learningTask: Task<Void, Never>?
    var learningPreparing = false
    lazy var mobileRankings = MobileRankingsController(presenter: self, store: arcadeStore)
    lazy var goldenPathMarkerFeed = mobileRankings.community.endpoint.map {
        GoldenPathMarkerFeed(endpoint: $0, defaults: mobileRankings.community.defaults)
    }
    var goldenPathMarker = GoldenPathMarkerFeed.Snapshot.unavailable
    var nextResultMarkerRefresh: CFTimeInterval = 0
    var resultStatsRefresh: Task<Void, Never>?
    private var goldenPathMarkerTask: Task<Void, Never>?
    lazy var libraryInput = makeLibraryInput()
    nonisolated(unsafe) private var inputLink: CADisplayLink?
    private var viewIsVisible = false
    private var sceneIsActive = false
    private let activityObservers = MobileNotificationObserverBag()
    override var canBecomeFirstResponder: Bool { game == nil && !deskClockShown && !searchField.isFirstResponder && mobileInsights.field?.isFirstResponder != true && familiarNames.field?.isFirstResponder != true }
    var store: MobileContentStore?
    var hasLemmings2Data: Bool {
        store?.resolvedDataDirectory(for: .lemmings2) != nil
    }
    var hasLemmings3Data: Bool {
        store?.resolvedDataDirectory(for: .lemmings3) != nil
    }
    var hasNeoLemmixData: Bool {
        neoLemmixDirectory != nil || bundledNeoLemmixSource != nil
    }
    var neoLemmixDirectory: URL? {
        store?.resolvedDataDirectory(for: .neoLemmix)
            ?? (configuration == .ultimateLemmix ? NeoLemmixStarter.root() : nil)
    }
    var bundledNeoLemmixSource: NeoLemmixLibrary.Source? {
        (try? BundledGameResources.neoLemmix(in: GameResources.bundle))
            ?? NeoLemmixStarter.librarySource(in: GameResources.resourceURL)
    }
    private var selectedImportKind: MobileGameDataKind = .classic
    #if os(tvOS)
    let assetAcquisition = MobileAssetAcquisition(store: MobileResourceAccess.isStore, television: true)
    #else
    let assetAcquisition = MobileAssetAcquisition(store: MobileResourceAccess.isStore, television: false)
    #endif
    private var importingResources = false
    private var restoringResources = false
    private var resourceImportStartedAt: DispatchTime?
    private var gameAssetHomeAction: String?
    private var confirmingGameAssetLicence = false {
        didSet {
            canvas.accessibilityViewIsModal = confirmingGameAssetLicence
            globalNavigation.isHidden = confirmingGameAssetLicence
        }
    }
    private var resourceTask: Task<Void, Never>?
    private var gameAssetProgress: GameAssetPack.Progress? {
        didSet {
            if !isImportingGameAssets { gameAssetImportStartedAt = nil }
            else if oldValue != .installing { gameAssetImportStartedAt = .now() }
        }
    }
    private var gameAssetImportStartedAt: DispatchTime?
    private var isImportingGameAssets: Bool { gameAssetProgress == .installing }
    var checkpointStore: MobileCheckpointStore?
    var library: (any MobileGameLibrary)?
    var catalogue: MobileCatalogue? {
        didSet { fanBrowser = .init() }
    }
    var currentPack: MobileContentPack?
    var levelsBackRoute = Route.home
    private var fanBrowser = FanLevelOrganisation.Browser()
    var neoInventory: NeoLemmixLibrary.Inventory?
    private var fanNeoPacks: [FanLevelOrganisation.Pack] = []
    private var fanNeoTask: Task<Void, Never>?
    var collectionsFromFan = false
    var catalogueNeoPackID: String?
    private var sequelFanReturn: (engine: LevelSourceEngine, level: Int)?
    var soundtrackReturn = Route.settingsGroup(.audio)
    var soundtrackSetup = false
    var dataBackRoute = Route.home
    /// The players on this device. Each has their own collections and progress.
    var profiles = MobileStorage.standard(profile: "_players").load(MobileProfiles.self, name: "players") ?? MobileProfiles()
    lazy var arcadeStore = ArcadeStore(storage: .current(), bundledProofs: nil)
    #if os(iOS) || os(visionOS)
    private let cloudTransport = AppleGameProgressTransport()
    private var cloudAuthentication: UIViewController?
    lazy var cloudProgress = GameCenterProgressSync(store: arcadeStore, transport: cloudTransport)
    #endif
    let libraryCloudTransport = AppleCloudLibraryTransport()
    lazy var libraryCloud = CloudLibrarySync(store: arcadeStore, transport: libraryCloudTransport)
    var syncBackRoute: Route = .players
    /// Play Insights opens from Progress and from Settings > Privacy; Back returns to its source.
    var insightsBackID = "settingsGroup.privacy"
    /// Progression and Shuffle all open from Playlists as well as from Journey and the fan library.
    var progressionBackID = "journey"
    var shuffleBackID = "fanBack"
    var practiceChoice = 0
    var practiceSkills: [Lemmings2Runtime.Skill] = [.jumper, .runner, .builder, .basher, .digger, .climber, .floater, .roper]
    var tribesShortGamesEntries: [MobileFavourites.Entry]?
    var shortGamesEntries: [String: [MobileFavourites.Entry]] = [:]
    var shortGamesSelection = "classic"
    var shortGamesPreparing = false
    var savedSeatsBackID = "hotSeat"
    /// The open record card's artwork, hints and catalogue location.
    var recordDetail: MobileRecordDetail?
    var achievementSection = MobileCareerArt.AchievementSection.level
    var syncCode = ""
    var syncDraft: String?
    var syncMessage = ""
    var syncBusy = false
    #if os(tvOS)
    var tvBackupDraft: TVSaveBackup?
    #endif
    var collectionsBridge: MobileCollectionsBridge?
    var creatingPlayer = false
    var editingPlayerID: String?
    var draftPortrait = 0
    var guideFirstRescue = false
    var introductionPack: NeoLemmixMobileLibrary.Introduction?
    var requestedIntroduction = false
    var storage: MobileStorage { .standard(profile: profiles.active.id) }
    lazy var favourites = MobileFavourites.load(from: storage, legacy: profiles.active.id == MobileProfiles.defaultID)
    lazy var recents = MobileRecents.load(from: storage, legacy: profiles.active.id == MobileProfiles.defaultID)
    var communityPlaylists: CommunityPlaylists { mobileRankings.community.playlists }
    var communityPlaylistMenu = MobileCommunityPlaylistMenu()
    var pendingCommunityPlaylist: UUID?
    lazy var playlists = MobilePlaylistStore.load(from: storage, legacy: profiles.active.id == MobileProfiles.defaultID)
    /// Set while the Players page keyboard edits a name, and while Shuffle all scans the packs.
    var renamingPlayer = false
    var hotSeats = MobileHotSeatStore.load(from: MobileStorage.standard(profile: "_players"))
    var hotSeatBackRoute: Route = .players
    /// True after the player opens Play, until they return Home.
    var cameFromPlay = false
    /// Offer optional sharing after a result when the player returns Home.
    let firstPlay = MobileFirstPlay()
    /// The page that opened What's New. Nil when the app showed it after an update.
    var whatsNewReturn: Route?
    var hotSeatRoster: MobileHotSeatRoster?
    var confirmingRestart = false
    var shufflePool: (entries: [MobileFavourites.Entry], packs: Int)?
    var shuffleScanning = false
    var starterResolution: MobileStarterPlaylists.Resolution?
    /// Where the game asset download returns after Cancel or install, when a playlist started it.
    var gameAssetReturnRoute: Route?
    var gameAssetInstalledRoute: Route?
    var checkedCommunityPlaylist: (id: UUID, entries: Set<MobileFavourites.Entry>)?
    var playlistSelection: Int?
    var confirmingDelete = false
    /// Non-nil while the keyboard edits a playlist name.
    var nameDraft: String?
    /// Set while a playlist run is the library being played.
    var activeRun: MobilePlaylistRun?
    var cataloguePreviewLevels: [MobileLevelSummary] = []
    var catalogueReturn = Route.home
    var catalogueQuery = ""
    var cataloguePageIndex = 0
    var catalogueFilter = CatalogueProgressFilter.all
    var searchQuery = ""
    let searchField = UITextField()
    private var fanUpdateStatus = ""
    #if os(iOS) || os(visionOS)
    private weak var sequelFanPicker: UIDocumentPickerViewController?
    #endif
    private var fanUpdating = false
    var pendingCheckpoint: MobileCheckpointEnvelope?
    var selectedIndex = 0
    var previewLoader: MobileMenuPreviewLoader?
    private var previewTask: Task<Void, Never>?
    private var previewGeneration = UUID()
    private var previewDrain: Task<Void, Never>?
    private let libraryLoader = MobileLibraryLoader()
    private var libraryTask: Task<Void, Never>?
    private var libraryGeneration = UUID()
    private var welcomeLibraryLoad = false
    var previewRecordLevel: ArcadeLevel?
    var selectedPreview: MobileMenuPreview? {
        didSet {
            if let record = selectedPreview?.record, let library {
                selectedPreviewConditions = mobileArcadeLevel(record: record,
                    pack: previewRecordPack(selectedIndex, in: library)).conditions
            } else {
                selectedPreviewConditions = nil
            }
        }
    }
    private var selectedPreviewConditions: TrolleyConditions?
    var notice = ""
    var loading = false
    private var preparingLevel = false
    var preparingCloudLevel: Bool { preparingLevel }
    var weeklyActivityListener: AnyObject?
    var waitingForWeeklyActivity = false
    var weeklyTemporaryFolder: URL?
    var game: MobileGameViewController?
    #if os(iOS) || os(visionOS)
    /// The Desk Clock over the menu. The library stays underneath, paused.
    var deskClock: MobileDeskClockController?
    #endif
    private var deskClockShown: Bool {
        #if os(iOS) || os(visionOS)
        deskClock != nil
        #else
        false
        #endif
    }
    var solved: Set<Int> {
        if let neo = library as? NeoLemmixMobileLibrary {
            return neo.clearedIndices(in: arcadeStore.records.clearedNeoLemmixLevels(profileID: hotSeat?.turn ?? profiles.activeID))
        }
        // Favourites mirror the progress of the packs their levels belong to.
        if let list = library as? MobileFavouritesLibrary {
            // Resolving a level opens its pack, so only packs with progress are resolved.
            var progress: [String: Set<Int>] = [:]
            return Set(list.levels.indices.filter { index in
                let pack = String(list.levelKey(at: index).split(separator: "|", maxSplits: 1).first ?? "")
                if progress[pack] == nil { progress[pack] = solvedLevels(for: pack) }
                guard progress[pack]?.isEmpty == false else { return false }
                return list.origin(of: index).map { progress[$0.pack]?.contains($0.index) ?? false } ?? false
            })
        }
        return solvedLevels(for: currentPack?.id)
    }
    private func progressKey(for pack: String?, fallback: String) -> String {
        "mobile.completed." + (pack ?? fallback) + progressSuffix
    }
    func solvedLevels(for pack: String?) -> Set<Int> {
        let defaults = UserDefaults.standard
        var all = Set(defaults.array(forKey: progressKey(for: pack, fallback: library?.displayName ?? "classic")) as? [Int] ?? [])
        // Builds before the catalogue stored Classic progress under the release name.
        if pack == "release/lemmings", profiles.active.id == MobileProfiles.defaultID, hotSeat == nil {
            all.formUnion(defaults.array(forKey: "mobile.completed.Lemmings") as? [Int] ?? [])
        }
        if let pack {
            all.formUnion(GameProgressPreferences.completed(pack: pack,
                profileID: hotSeat.map { "hotseat." + $0.id } ?? profiles.activeID))
        }
        if let fan = library as? ClassicFanMobileLibrary, pack == fan.catalogueID {
            let passed = GameProgressPreferences.fanLevels(profileID: profiles.activeID, sessionID: hotSeat?.id)
            let previous = all
            let uniqueLabels = Set(Dictionary(grouping: fan.entries, by: \.label).filter { $0.value.count == 1 }.keys)
            all.formUnion(fan.entries.indices.filter {
                let label = fan.entries[$0].label
                guard uniqueLabels.contains(label) else { return false }
                return passed.contains(GameProgressPreferences.fanIdentifier(pack: fan.pack.url, label: label))
                    || passed.contains(fan.pack.displayName + "|" + label)
            })
            if all != previous {
                defaults.set(all.sorted(), forKey: progressKey(for: pack, fallback: fan.displayName))
            }
        }
        return all
    }

    #if os(iOS) || os(visionOS)
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    #endif
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        MobileDevicePerformance.memoryWarning()
        guard let previewLoader else { return }
        Task { await previewLoader.releaseCaches() }
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 17.0, tvOS 17.0, *) {
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitAccessibilityContrast.self]) {
                (controller: MobileLibraryViewController, _) in
                if controller.route == .firstPlayer { controller.rebuild() }
            }
        }
        if usesStoreSupportPage {
            supportPurchases.onChange = { [weak self] in
                guard let self, self.route == .home || self.route == .support else { return }
                self.rebuild()
            }
            supportPurchases.entitlements.start()
            #if os(iOS) || os(visionOS)
            Task { await supportPurchases.load() }
            #endif
        }
        #if os(iOS) || os(visionOS)
        UIDevice.current.isBatteryMonitoringEnabled = true
        deskClockEntry.onPoseChange = { [weak self] in self?.checkDeskClock() }
        let activity = UITapGestureRecognizer()
        activity.delegate = deskClockEntry
        activity.cancelsTouchesInView = false
        view.addGestureRecognizer(activity)
        deskClockTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDeskClock() }
        }
        #endif
        view.backgroundColor = .black
        view.addSubview(homeBackdropView)
        scrollView.backgroundColor = .black
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.alwaysBounceVertical = false
        scrollView.onViewportChange = { [weak self] in self?.canvas.viewportDidScroll() }
        menuBackdropView.backgroundColor = UIColor.black.withAlphaComponent(GameMenuBackdropArt.opacity)
        menuBackdropView.layer.compositingFilter = "overlayBlendMode"
        menuBackdropView.isOpaque = false
        menuBackdropView.isUserInteractionEnabled = false
        menuBackdropView.isAccessibilityElement = false
        menuBackdropView.isHidden = true
        scrollView.addSubview(menuBackdropView)
        scrollView.addSubview(canvas)
        view.addSubview(scrollView)
        canvas.onAction = { [weak self] in self?.handle($0) }
        canvas.onHoldAction = { [weak self] id in
            guard let self else { return }
            if id == MobileMenuCanvas.ownerToolsHoldID {
                // A long press on Play Insights reveals the owner's shared counts and token entry.
                guard AnonymousTelemetry.shared.sharingAvailable else { self.handle(id); return }
                self.mobileInsights.ownerTools = true
                self.handle(id); return
            }
            guard self.route == .players, !self.renamingPlayer, id.hasPrefix("player.") else { return }
            self.beginRenamingPlayer(String(id.dropFirst(7)))
        }
        browser.isHidden = true
        browser.onBack = { [weak self] in self?.handle("back") }
        browser.onPlay = { [weak self] index in self?.playLevelPreview(index) }
        browser.onFanLevels = { [weak self] in self?.handle("sequelFan.browse") }
        browser.onDetails = { [weak self] in self?.openLevelDetails() }
        browser.personalProgress = { [weak self] index in self?.previewPersonalProgress(index) }
        browser.onSelect = { [weak self] index in
            guard let self else { return }
            if self.browserShown, self.selectedIndex != index { self.selectLevel(index) }
            guard self.route == .levels, self.selectedIndex == index else { return }
            self.browser.setPlayTitle(self.previewPlayTitle(index))
            self.browser.setFavourite(self.isFavourite(index))
            self.view.setNeedsLayout()
        }
        browser.onFavourite = { [weak self] index in self?.toggleFavourite(index) }
        browser.onPlaylist = { [weak self] index in
            guard let self else { return }
            self.selectedIndex = index
            _ = self.handleCollections("addPlaylist")
        }
        browser.artworkLoader = { [weak self] index in await self?.coverArtwork(index) }
        view.addSubview(browser)
        view.addSubview(unfold)
        globalNavigation.onHome = { [weak self] in self?.navigate(.home) }
        globalNavigation.onBack = { [weak self] in self?.goBack() }
        canvas.globalNavigation = globalNavigation
        canvas.listTools = listTools
        listTools.onAction = { [weak self] in self?.handle($0) }
        view.addSubview(listTools)
        globalNavigation.onSecondary = { [weak self] in self?.openGlobalSettings() }
        globalNavigation.secondaryTitle = L10n.text("Settings")
        view.addSubview(globalNavigation)
        settingsTabs.onAction = { [weak self] in self?.handle($0) }
        canvas.settingsTabs = settingsTabs
        view.addSubview(settingsTabs)
        #if os(iOS)
        let backGesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeBack(_:)))
        backGesture.edges = .left
        view.addGestureRecognizer(backGesture)
        menuBackGesture = backGesture
        #endif
        #if os(iOS) || os(visionOS)
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.cancelsTouchesInView = false
            #if os(iOS)
            if let menuBackGesture { swipe.require(toFail: menuBackGesture) }
            #endif
            canvas.addGestureRecognizer(swipe)
        }
        #endif
        beginFirstLaunch()
        if route != .firstPlayer, !libraryCloud.hasPendingImport { _ = saveProfiles() }
        reloadPlayerData()
        let target = MobileDisplayLinkTarget { [weak self] in self?.pollLibraryInput($0) }
        inputLink = CADisplayLink(target: target, selector: #selector(MobileDisplayLinkTarget.frame(_:)))
        inputLink?.isPaused = true
        inputLink?.preferredFramesPerSecond = 30
        inputLink?.add(to: .main, forMode: .common)
        observeFrameActivity()
        searchField.autocorrectionType = .no
        searchField.spellCheckingType = .no
        searchField.textContentType = nil
        #if os(iOS) || os(visionOS)
        if #available(iOS 17.0, *) { searchField.inlinePredictionType = .no }
        #endif
        searchField.autocapitalizationType = .none
        searchField.returnKeyType = .done
        searchField.alpha = 0.01
        searchField.frame = CGRect(x: -100, y: -100, width: 10, height: 10)
        searchField.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.route == .communityPlaylistInput {
                self.rebuild()
                return
            }
            if self.syncDraft != nil {
                self.syncDraft = String(AppleCloudLibraryTransport.cleanCode(self.searchField.text ?? "").prefix(12))
                self.searchField.text = self.syncDraft
            }
            else if self.route == .firstPlayer {
                guard self.searchField.markedTextRange == nil else { return }
                let text = (self.searchField.text ?? "").uppercased()
                self.nameDraft = String(text.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(3))
                self.searchField.text = self.nameDraft
            }
            else if self.nameDraft != nil { self.nameDraft = String((self.searchField.text ?? "").prefix(40)) }
            else if self.route == .levelCatalogue {
                self.catalogueQuery = self.searchField.text ?? ""
                self.cataloguePageIndex = 0
                self.scrollView.setContentOffset(.zero, animated: false)
            }
            else {
                self.searchQuery = self.searchField.text ?? ""
                if case .fanGroup = self.route {
                    self.route = self.sequelFanReturn.map { .fanGroup([$0.engine.rawValue]) } ?? .family(.fan)
                    self.canvas.focusedID = "search"
                }
                self.scrollView.setContentOffset(.zero, animated: false)
            }
            self.rebuild()
        }, for: .editingChanged)
        searchField.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.searchField.resignFirstResponder()
            if self.route == .communityPlaylistInput { self.submitCommunityPlaylistInput() }
            else { self.rebuild() }
        }, for: .editingDidEndOnExit)
        view.addSubview(searchField)
        do {
            let configured = try MobileContentStore()
            store = configured
            checkpointStore = MobileCheckpointStore(url: configured.checkpointURL)
            if route == .firstPlayer, firstPlayerStarterRoot != nil || firstPlayerPack != nil { rebuild() }
            else { reloadLibrary() }
        } catch { notice = error.localizedDescription; rebuild() }
        measureMobileFanPacks()
        AnonymousTelemetry.shared.recordActiveDay()
        AnonymousTelemetry.shared.onSharingChanged = { [weak self] in self?.mobileRankings.community.countSharingChanged() }
        mobileRankings.community.countSharingChanged()
        #if os(iOS) || os(visionOS)
        cloudProgress.canImport = { [weak self] in self?.game == nil && self?.preparingLevel == false && self?.route != .firstPlayer }
        cloudProgress.captureExtra = { profileID in
            let saved = MobileStorage.standard(profile: profileID).load(MobileLearningState.self, name: "learning")
            return saved.map { .init(values: ["LearningJourneyProgress": .learning($0.progress)]) } ?? .init()
        }
        cloudProgress.onImported = { [weak self] in self?.rebuild() }
        #endif
        registerWeeklyActivity()
        configureLibraryCloud()
        arcadeStore.onProgressChanged = { [weak self] in
            self?.libraryCloud.requestSync()
            #if os(iOS) || os(visionOS)
            if self?.libraryCloud.enabled == true { self?.cloudProgress.requestSync() }
            #endif
            if let self, game == nil, route == .levels || route == .levelCatalogue, !preparingLevel, !loading { rebuild() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(cloudForeground), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(cloudBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        #if os(iOS) || os(visionOS)
        cloudTransport.onChange = { [weak self] in self?.cloudProgress.requestSync() }
        MobileMusic.shared.startupAuthenticationPending = cloudTransport.available
        cloudTransport.onAuthenticationChange = { [weak self] pending in
            MobileMusic.shared.startupAuthenticationPending = pending
            guard let self else { return }
            self.syncMenuMusic()
            if !pending { self.game?.resumeAfterGameCenterAuthentication() }
        }
        cloudTransport.start { [weak self] controller in
            self?.cloudAuthentication = controller
            self?.presentCloudAuthentication()
        }
        #endif
    }
    var deskClockAvailable: Bool {
        #if os(iOS) || os(visionOS)
        true
        #else
        false
        #endif
    }

    #if os(iOS) || os(visionOS)
    func presentDeskClock(reason: DeskClockReason) {
        guard deskClock == nil else { return }
        if reason != .tent {
            guard game == nil, presentedViewController == nil,
                  !preparingLevel, !learningPreparing, !shortGamesPreparing else { return }
        }
        let clock = MobileDeskClockController(reason: reason, resumeMusic: { [weak self] in
            guard let self, self.game == nil else { return }
            self.syncMenuMusic()
        })
        clock.onClose = { [weak self, weak clock] in
            guard let self, self.deskClock === clock else { return }
            self.deskClock = nil
            self.deskClockEntry.noteDismissal(reason: reason)
            self.libraryInput.reset()
            self.game?.setDeskClockVisible(false)
            if let game = self.game { game.becomeFirstResponder() }
            else { self.becomeFirstResponder() }
            self.syncPages()
        }
        deskClock = clock
        // Hold the clock before pausing gameplay or ending editing: either operation can lay out
        // the library and recheck the hinge while presentation is in progress.
        view.endEditing(true)
        game?.setDeskClockVisible(true)
        libraryInput.reset()
        resignFirstResponder()
        clock.present(in: self, surface: deskClockWindow)
        syncPages()
    }

    func dismissDeskClock() { deskClock?.close() }

    /// Runs every 5 s. A shown automatic clock is also checked on each layout change.
    private func checkDeskClock() {
        let window = view.window ?? deskClockWindow
        #if DEBUG
        let sceneState = String(describing: window?.windowScene?.activationState)
        if UserDefaults.standard.string(forKey: "DeskClockSceneState") != sceneState {
            UserDefaults.standard.set(sceneState, forKey: "DeskClockSceneState")
            var history = UserDefaults.standard.stringArray(forKey: "DeskClockSceneHistory") ?? []
            history.append("\(Date().timeIntervalSince1970) \(sceneState)")
            UserDefaults.standard.set(Array(history.suffix(32)), forKey: "DeskClockSceneHistory")
        }
        #endif
        guard let window, window.windowScene?.activationState == .foregroundActive else { return }
        deskClockWindow = window
        if deskClockEntry.hinge != .unavailable { MobileSystemRegions.noteHinge(in: window) }
        deskClockEntry.observePose(in: window)
        deskClockEntry.check(self)
    }
    #endif

    private func presentCloudAuthentication() {
        #if os(iOS) || os(visionOS)
        guard route != .firstPlayer, game == nil, presentedViewController == nil, view.window != nil, let controller = cloudAuthentication else { return }
        cloudAuthentication = nil
        present(controller, animated: true)
        #endif
    }
    private var cloudBackgroundTask: Task<Void, Never>?
    private var cloudBackgroundID: UIBackgroundTaskIdentifier = .invalid

    @objc private func cloudBackground() {
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted",
              libraryCloud.enabled, cloudBackgroundTask == nil else { return }
        arcadeStore.flushPendingSaves()
        cloudBackgroundID = UIApplication.shared.beginBackgroundTask(withName: "Cloud library sync") { [weak self] in
            Task { @MainActor in
                self?.cloudBackgroundTask?.cancel()
                self?.endCloudBackgroundTime()
            }
        }
        cloudBackgroundTask = Task { [weak self] in
            guard let self else { return }
            await libraryCloud.syncForLifecycle()
            finishCloudBackground()
        }
    }
    private func endCloudBackgroundTime() {
        if cloudBackgroundID != .invalid {
            UIApplication.shared.endBackgroundTask(cloudBackgroundID)
            cloudBackgroundID = .invalid
        }
    }
    private func finishCloudBackground() {
        endCloudBackgroundTime()
        cloudBackgroundTask = nil
    }

    private static var changingAppIcon = false

    private func updateRestoredAppIcon() {
        let app = UIApplication.shared
        guard MobileResourceAccess.isStore, GameMenuLogo.usesRestoredArtwork,
              app.applicationState == .active, app.supportsAlternateIcons,
              app.alternateIconName != "RestoredIcon", !Self.changingAppIcon else { return }
        Self.changingAppIcon = true
        app.setAlternateIconName("RestoredIcon") { error in
            Task { @MainActor in
                Self.changingAppIcon = false
                if let error { NSLog("Could not set restored app icon: %@", error.localizedDescription) }
            }
        }
    }

    @objc private func cloudForeground() {
        // Calendar access may have changed in iOS Settings.
        if route == .settingsGroup(.deskClock) { rebuild() }
        libraryCloud.requestSync(immediately: true)
        updateRestoredAppIcon()
        #if os(iOS) || os(visionOS)
        if libraryCloud.enabled { cloudProgress.requestSync(); presentCloudAuthentication() }
        #endif
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        observeLibraryPose()
    }

    private func observeLibraryPose() {
        #if os(iOS) || os(visionOS)
        if let window = view.window {
            deskClockWindow = window
            deskClockEntry.observePose(in: view)
            deskClockEntry.observePose(in: window)
        }
        #endif
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let returnedFromShowcase = cleanUpReturnedAboutShowcase()
        viewIsVisible = true
        if route == .about, mobileAbout.task == nil { refreshAboutContributors() }
        if isDeveloperTipRoute { activateDeveloperTip() }
        updateRestoredAppIcon()
        observeLibraryPose()
        sceneIsActive = view.window?.windowScene?.activationState == .foregroundActive
        loadingIntro.resume()
        syncPages()
        if game == nil { becomeFirstResponder() }
        if returnedFromShowcase { canvas.focusAction("aboutShowcase") }
        openWaitingWeeklyActivity()
        #if os(iOS) || os(visionOS)
        cloudProgress.requestSync()
        #endif
        libraryCloud.requestSync()
        presentCloudAuthentication()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewIsVisible = false
        cancelAboutContributors()
        developerTip?.end()
        loadingIntro.suspend()
        syncPages()
    }

    deinit {
        savedCountTask?.cancel()
        inputLink?.invalidate()
        #if os(iOS) || os(visionOS)
        deskClockTimer?.invalidate()
        #endif
    }

    private func observeFrameActivity() {
        let centre = NotificationCenter.default
        for name in [UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification,
                     UIScene.didDisconnectNotification, UIScene.didActivateNotification] {
            activityObservers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let scene = notification.object as? UIWindowScene
                MainActor.assumeIsolated {
                    guard let self, let scene, scene === self.viewIfLoaded?.window?.windowScene else { return }
                    self.sceneIsActive = name == UIScene.didActivateNotification
                    if !self.sceneIsActive {
                        self.loadingIntro.suspend()
                        MobileMusic.shared.setMenu(
                            visible: self.game == nil && !self.deskClockShown && self.viewIsVisible,
                            active: false
                        )
                    } else {
                        self.loadingIntro.resume()
                    }
                    #if os(iOS) || os(visionOS)
                    self.deskClockEntry.noteInput()
                    #endif
                    self.libraryInput.reset()
                    self.syncPages()
                    if name == UIScene.didActivateNotification {
                        #if os(iOS) || os(visionOS)
                        self.checkDeskClock()
                        #endif
                        if self.usesStoreSupportPage {
                            if self.route == .support { self.rebuild() }
                            Task { await self.supportPurchases.entitlements.refresh() }
                        }
                    }
                }
            })
        }
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect, .GCControllerDidBecomeCurrent,
                     UIAccessibility.reduceMotionStatusDidChangeNotification] {
            activityObservers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.updateLibraryDisplayLink()
                    if self.game == nil, self.route == .controllerMappings { self.rebuild() }
                }
            })
        }
    }

    private var reducesHomeBackdropMotion: Bool {
        mobileSettings.classic.staticHomeScreen || mobileSettings.classic.reduceMotion || UIAccessibility.isReduceMotionEnabled
    }

    private func updateLibraryDisplayLink() {
        let active = viewIsVisible && sceneIsActive && game == nil && !deskClockShown
        syncSavedCountRefresh(visible: active && (route == .rankings || route == .telemetryConsent))
        if !active { unfold.stop() }
        let animatedBackdrop = usesHomeBox && !reducesHomeBackdropMotion
            && ((route == .home && homeBackdropView.canAnimate)
                || ((route == .home || usesMenuOverlay) && homeBackdropView.isRevealing))
        inputLink?.isPaused = deskClockBlocksInput || !active || (!animatedBackdrop && GCController.controllers().isEmpty)
        if inputLink?.isPaused == true {
            libraryInput.reset()
            homeBackdropView.advance(at: 0, active: false, reduceMotion: reducesHomeBackdropMotion)
        }
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        #if os(tvOS)
        if game == nil, presentedViewController == nil, presses.contains(where: { $0.type == .menu }), route != .home {
            if browserShown { levelsBackRoute == .home ? navigateToBrowseRoot() : navigate(levelsBackRoute) } else { canvas.goBack() }
            return
        }
        #endif
        let handled = libraryInput.began(presses)
        super.pressesBegan(presses.subtracting(handled), with: event)
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let handled = libraryInput.ended(presses)
        super.pressesEnded(presses.subtracting(handled), with: event)
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        libraryInput.reset()
        super.pressesCancelled(presses, with: event)
    }
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if #available(iOS 17.0, tvOS 17.0, *) { return }
        guard isViewLoaded, route == .firstPlayer,
              previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
              || previous?.accessibilityContrast != traitCollection.accessibilityContrast else { return }
        rebuild()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        #if os(iOS) || os(visionOS)
        checkDeskClock()
        #endif
        let expanded = previousSize.width > 0 && view.bounds.width > previousSize.width * 1.25
        let division = MobileSystemRegions.read(in: view).contains { $0.kind == .division && $0.frame.height > $0.frame.width }
        if previousSize != view.bounds.size {
            unfold.stop()
            if game == nil, expanded, division { unfold.play(in: MobileSystemRegions.menuFrame(in: view)) }
        }
        previousSize = view.bounds.size
        browser.frame = view.bounds
        homeBackdropView.frame = view.bounds
        canvas.boxesHome = usesHomeBox
        if settingsLandscape != usesSettingsTabs {
            settingsLandscape = usesSettingsTabs
            switch route {
            case .settings:
                let page = settingsGroupsPage()
                if canvas.page != page { canvas.page = page }
            case let .settingsGroup(group):
                let page = settingsPage(group)
                if canvas.page != page { canvas.page = page }
            default: break
            }
        }
        syncPages()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let regions = MobileSystemRegions.read(in: view)
        let isHome = route == .home && canvas.page.home
        let flatHinge = isHome && MobileSystemRegions.flatHingeReported(in: view, regions: regions)
        let book = isHome ? bookHomePanes.resolve(
            in: MobileRect(x: safe.minX, y: safe.minY, width: safe.width, height: safe.height),
            avoiding: regions, flatHingeReported: flatHinge) : []
        if !isHome { bookHomePanes = .init() }
        var menuRegion = book.isEmpty ? MobileSystemRegions.menuFrame(in: view) : safe
        if MobileSystemRegions.usesFullDisplay(in: view) { menuRegion = view.bounds }
        canvas.obstructionReferenceView = view
        let compactHome = canvas.page.home && book.isEmpty && min(view.bounds.width, view.bounds.height) < 600
        canvas.viewportObstructions = MobileSystemRegions.isFoldable(in: view) && (!canvas.page.home || compactHome) && !browserShown
            ? MobileSystemRegions.layoutObstructions(in: view).map { CGRect(x: $0.frame.x, y: $0.frame.y, width: $0.frame.width, height: $0.frame.height) } : []
        #if os(iOS) || os(visionOS)
        let openDuoHome = route == .home && canvas.page.home && book.isEmpty
            && MobileSystemRegions.isFoldable(in: view)
            && min(view.bounds.width, view.bounds.height) >= 600
            && !MobileSystemRegions.read(in: view).contains { $0.kind == .division }
        if openDuoHome { menuRegion = view.bounds }
        canvas.homeObstructions = openDuoHome ? MobileSystemRegions.layoutObstructions(in: view).map {
            CGRect(x: $0.frame.x - view.bounds.minX, y: $0.frame.y - view.bounds.minY,
                   width: $0.frame.width, height: $0.frame.height)
        } : []
        #endif
        canvas.usesMenuBackdrop = usesMenuOverlay || loadingIntro.isPresented
        globalNavigation.isHidden = game != nil || route == .home || route == .telemetryConsent || route == .forumOnlineConsent || inFirstPlayerSetup || deskClockShown || confirmingGameAssetLicence
        browser.showsBack = globalNavigation.isHidden
        switch route {
        case .about, .aboutForums, .developerTip: globalNavigation.secondaryTitle = nil
        case .support where developerTip != nil: globalNavigation.secondaryTitle = nil
        case .settings, .settingsGroup, .language, .controllerMappings, .soundtrack:
            globalNavigation.secondaryTitle = nil
        default: globalNavigation.secondaryTitle = L10n.text("Settings")
        }
        if menuRegion.width < 440 || !canvas.page.listTools.isEmpty { globalNavigation.secondaryTitle = nil }
        let bottomSettingsNavigation = !globalNavigation.isHidden && usesSettingsTabs && {
            switch route {
            case .settings, .settingsGroup, .language, .controllerMappings, .soundtrack: true
            default: false
            }
        }()
        #if os(iOS) || os(visionOS)
        let staticHeading = MobileSystemRegions.isFoldable(in: view)
            && view.bounds.height > view.bounds.width && !globalNavigation.isHidden
            && !bottomSettingsNavigation
        globalNavigation.headingTitle = staticHeading ? (browserShown ? browser.headingText : canvas.staticHeadingTitle) : nil
        canvas.showsStaticHeading = staticHeading && !browserShown
        browser.showsStaticHeading = staticHeading && browserShown
        #else
        globalNavigation.headingTitle = nil
        canvas.showsStaticHeading = false
        browser.showsStaticHeading = false
        #endif
        canvas.usesBottomSettingsNavigation = bottomSettingsNavigation
        #if os(iOS)
        menuBackGesture?.isEnabled = !globalNavigation.isHidden
        #endif
        if !globalNavigation.isHidden {
            #if os(tvOS)
            let returnsHome = (route == .play || route == .shortGames) && previousRoute == .home
            globalNavigation.showsHome = !returnsHome
            #endif
            globalNavigation.showsBack = browserShown || canvas.page.backAction != nil
            globalNavigation.backTitle = browserShown ? L10n.text("Back") : canvas.page.backAction?.title ?? L10n.text("Back")
            let previousBottom = menuRegion.maxY
            var navigationHeight = globalNavigation.height(for: menuRegion.width)
            var navigationFrame = CGRect(x: menuRegion.minX, y: bottomSettingsNavigation ? menuRegion.maxY - navigationHeight : menuRegion.minY,
                width: menuRegion.width, height: navigationHeight)
            navigationFrame = MobileSystemRegions.clearRow(navigationFrame, in: view)
            navigationHeight = globalNavigation.height(for: navigationFrame.width)
            navigationFrame.size.height = navigationHeight
            if let local = MobileSystemRegions.navigationFrame(in: view, height: navigationHeight, bottom: bottomSettingsNavigation) {
                navigationHeight = globalNavigation.height(for: local.width)
                navigationFrame = MobileSystemRegions.navigationFrame(in: view, height: navigationHeight, bottom: bottomSettingsNavigation) ?? navigationFrame
            }
            globalNavigation.frame = navigationFrame
            globalNavigation.screenEdge = MobileSystemRegions.usesFullDisplay(in: view)
                ? (bottomSettingsNavigation ? .bottom : .top) : []
            if bottomSettingsNavigation { menuRegion.size.height = max(0, min(previousBottom, navigationFrame.minY) - menuRegion.minY) }
            else {
                menuRegion.origin.y = max(menuRegion.minY, navigationFrame.maxY)
                menuRegion.size.height = max(0, previousBottom - menuRegion.minY)
            }
            browser.frame = CGRect(x: 0, y: menuRegion.minY, width: view.bounds.width, height: menuRegion.height)
            view.bringSubviewToFront(globalNavigation)
        }
        settingsTabs.isHidden = globalNavigation.isHidden || canvas.page.settingsTabs == nil
            || (!bottomSettingsNavigation && route != .about)
        settingsTabs.accessibilityLabel = route == .about ? L10n.text("About sections") : L10n.text("Settings")
        settingsTabs.tabs = canvas.page.settingsTabs ?? []
        if !settingsTabs.isHidden {
            var height = settingsTabs.height(for: menuRegion.width)
            var tabFrame = MobileSystemRegions.clearRow(CGRect(x: menuRegion.minX, y: menuRegion.minY, width: menuRegion.width, height: height), in: view)
            height = settingsTabs.height(for: tabFrame.width)
            tabFrame = MobileSystemRegions.clearRow(CGRect(x: menuRegion.minX, y: menuRegion.minY, width: menuRegion.width, height: height), in: view)
            settingsTabs.frame = tabFrame
            menuRegion.origin.y += height
            menuRegion.size.height = max(0, menuRegion.height - height)
            view.bringSubviewToFront(settingsTabs)
        }
        view.accessibilityElements = bottomSettingsNavigation
            ? (settingsTabs.isHidden ? [] : [settingsTabs]) + [scrollView, globalNavigation]
            : (route == .about ? [globalNavigation, settingsTabs, scrollView] : nil)
        listTools.actions = canvas.page.listTools
        listTools.searchQuery = route == .levelCatalogue ? catalogueQuery : searchQuery
        listTools.isHidden = globalNavigation.isHidden || listTools.actions.isEmpty
        if !listTools.isHidden {
            listTools.frame = CGRect(x: menuRegion.minX, y: menuRegion.minY, width: menuRegion.width, height: 0)
            listTools.frame.size.height = listTools.shelfHeight
            listTools.frame = MobileSystemRegions.clearRow(listTools.frame, in: view)
            listTools.frame.size.height = listTools.shelfHeight
            menuRegion.origin.y += listTools.frame.height
            menuRegion.size.height -= listTools.frame.height
            view.bringSubviewToFront(listTools)
        }
        var scrollFrame = menuRegion
        #if os(iOS) || os(visionOS)
        if openDuoHome {
            scrollFrame.origin.y = view.bounds.minY
            scrollFrame.size.height = view.bounds.height
        }
        let extendsPortraitViewport = view.bounds.height > view.bounds.width
            && view.bounds.width < 600 && book.isEmpty
            && !MobileSystemRegions.read(in: view).contains { $0.kind == .division }
        if extendsPortraitViewport {
            let top = staticHeading ? globalNavigation.frame.maxY : view.bounds.minY
            scrollFrame.origin.y = top
            scrollFrame.size.height = max(0, view.bounds.maxY - top)
        }
        #endif
        scrollView.setViewportFrame(scrollFrame)
        canvas.bookHomePanes = book.map {
            CGRect(x: $0.minX - safe.minX, y: $0.minY - safe.minY, width: $0.width, height: $0.height)
        }
        var size = canvas.size(width: scrollView.bounds.width, minimumHeight: menuRegion.height)
        #if os(iOS) || os(visionOS)
        if openDuoHome && (!canvas.homeLayoutClearsObstructions || size.height > menuRegion.height + 0.5) {
            menuRegion = MobileSystemRegions.menuFrame(in: view)
            canvas.homeObstructions = MobileSystemRegions.layoutObstructions(in: view).map {
                CGRect(x: $0.frame.x - view.bounds.minX, y: $0.frame.y - view.bounds.minY,
                       width: $0.frame.width, height: $0.frame.height)
            }
            scrollFrame.origin.x = menuRegion.minX
            scrollFrame.size.width = menuRegion.width
            scrollView.setViewportFrame(scrollFrame)
            size = canvas.size(width: scrollView.bounds.width, minimumHeight: menuRegion.height)
        }
        #endif
        let contentTop = max(0, menuRegion.minY - scrollFrame.minY)
        let contentBottom = max(0, scrollFrame.maxY - menuRegion.maxY)
        scrollView.unobscuredInsets = UIEdgeInsets(top: contentTop, left: 0, bottom: contentBottom, right: 0)
        canvas.frame = CGRect(x: 0, y: contentTop, width: size.width, height: size.height)
        #if os(tvOS)
        scrollView.isScrollEnabled = !canvas.page.home && !canvas.page.televisionGrid
        if !scrollView.isScrollEnabled { scrollView.contentOffset = .zero }
        #endif
        // Commit the background, artwork and targets in this layout transaction.
        // Overlay belongs only to the background; lettering and controls stay unblended.
        menuBackdropView.isHidden = !usesMenuOverlay || canvas.isHidden || browserShown
        let backdrop = canvas.menuBackdropGeometry
        var backdropFrame = backdrop.frame
        #if os(iOS) || os(visionOS)
        if #available(iOS 26.0, visionOS 26.0, *) {
            let followsDisplay = MobileSystemRegions.usesFullDisplay(in: view)
            if followsDisplay {
                backdropFrame = backdropFrame.intersection(GameMenuBackdropArt.frame(in: canvas.bounds))
            }
            let radius: UICornerRadius = followsDisplay
                ? .containerConcentric(minimum: min(20, backdrop.radius)) : .fixed(Double(backdrop.radius))
            let corners = UICornerConfiguration.corners(radius: radius)
            if menuBackdropView.cornerConfiguration != corners { menuBackdropView.cornerConfiguration = corners }
            menuBackdropView.layer.cornerCurve = followsDisplay ? .continuous : .circular
        } else {
            menuBackdropView.layer.cornerRadius = backdrop.radius
        }
        #else
        menuBackdropView.layer.cornerRadius = backdrop.radius
        #endif
        menuBackdropView.frame = backdropFrame.isNull ? .zero : backdropFrame.offsetBy(dx: canvas.frame.minX, dy: canvas.frame.minY)
        let contentHeight = max(contentTop + size.height + contentBottom,
            menuBackdropView.isHidden ? 0 : menuBackdropView.frame.maxY + contentBottom)
        let contentSize = CGSize(width: size.width, height: contentHeight)
        if scrollView.contentSize != contentSize { scrollView.contentSize = contentSize }
        #if os(iOS) || os(visionOS)
        scrollView.isScrollEnabled = !openDuoHome || contentHeight > scrollFrame.height + 0.5
        if openDuoHome && !scrollView.isScrollEnabled && scrollView.contentOffset != .zero {
            scrollView.setContentOffset(.zero, animated: false)
        }
        #endif
        canvas.layoutIfNeeded()
        globalNavigation.layoutIfNeeded()
        settingsTabs.layoutIfNeeded()
        listTools.layoutIfNeeded()
        game?.view.frame = view.bounds
        #if DEBUG && os(iOS)
        if isHome, game == nil, MobileSystemRegions.isFoldable(in: view) {
            MobileSystemRegions.recordMenuGeometry(in: view, regions: regions, frame: menuRegion, book: !book.isEmpty, flatHinge: flatHinge)
        }
        #endif
    }
    private func rememberHomeBackdrop(_ session: any MobileGameSession, at index: Int) {
        let kind: MobileGameDataKind = session.engineIdentifier == "lemmings2" ? .lemmings2
            : session.engineIdentifier == "lemmings3" ? .lemmings3
            : session.engineIdentifier == "neolemmix" ? .neoLemmix : .classic
        let identity = favouriteIdentity(index)
        let reference = MobileHomeBackdropReference(kind: kind, pack: identity?.pack,
            level: identity?.level ?? session.levelIdentifier)
        try? storage.save(reference, name: homeBackdropName)
    }

    private func refreshHomeBackdrop() {
        let shown = !loadingIntro.isPresented && usesHomeBox && (route == .home || usesMenuOverlay) && game == nil
        homeBackdropView.isHidden = !shown
        let transparent = shown || loadingIntro.isPresented
        scrollView.backgroundColor = transparent ? .clear : .black
        scrollView.isOpaque = !transparent
        canvas.backgroundColor = transparent ? .clear : .black
        canvas.isOpaque = !transparent
        guard shown, viewIsVisible, sceneIsActive else {
            homeBackdropView.advance(at: 0, active: false, reduceMotion: false)
            if homeBackdropTask != nil { homeBackdropTask?.cancel(); homeBackdropTask = nil; homeBackdropKey = nil }
            return
        }
        let preferred = storage.load(MobileHomeBackdropReference.self, name: homeBackdropName)
            ?? pendingCheckpoint.flatMap { saved -> MobileHomeBackdropReference? in
                guard checkpointMatchesSession(saved), recents.entries.isEmpty || ["lemmings2", "lemmings3", "neolemmix"].contains(saved.engine) else { return nil }
                return MobileHomeBackdropReference(kind: saved.engine == "lemmings2" ? .lemmings2
                    : saved.engine == "lemmings3" ? .lemmings3 : saved.engine == "neolemmix" ? .neoLemmix : .classic,
                    pack: catalogue?.pack(forLevelIdentifier: saved.levelIdentifier)?.id, level: saved.levelIdentifier)
            }
        let recent = recents.entries.first
        let native = Dictionary(uniqueKeysWithValues: MobileGameDataKind.allCases.filter { $0 != .classic }.compactMap { kind in
            store?.resolvedDataDirectory(for: kind).map { (kind, $0) }
        })
        let classic = (library as? ClassicMobileLibrary)?.directory ?? store?.resolvedDataDirectory(for: .classic)
        let key = profiles.activeID + ":" + homeBackdropName + ":" + (preferred.map { "\($0.kind.rawValue):\($0.pack ?? ""): \($0.level)" }
            ?? recent.map { $0.pack + ":" + $0.level } ?? "random")
            + String(describing: mobileSettings.classic.graphics) + String(describing: mobileSettings.classic.colorDepth)
            + ":" + MobileLixArtwork.revision
            + (catalogue?.portsRoot.path ?? "") + (classic?.path ?? "") + native.values.map(\.path).sorted().joined(separator: ":")
        guard homeBackdropKey != key else { return }
        homeBackdropTask?.cancel(); homeBackdropKey = key
        homeBackdropView.show(nil)
        let ports = catalogue?.portsRoot, fan = catalogue?.fanFolders ?? [], storage = storage, settings = mobileSettings.classic
        homeBackdropTask = Task { [weak self, homeBackdropLoader] in
            let scenery = try? await homeBackdropLoader.load(preferred: preferred, recent: recent, ports: ports,
                fanFolders: fan, native: native, classicDirectory: classic, storage: storage, settings: settings,
                neoLibrary: { try NeoLemmixMobileLibrary(directory: $0, storage: $1) })
            guard !Task.isCancelled, let self, self.homeBackdropKey == key else { return }
            self.homeBackdropTask = nil
            self.homeBackdropView.show(scenery, reduceMotion: self.reducesHomeBackdropMotion)
            self.updateLibraryDisplayLink()
            #if os(tvOS)
            // Top Shelf picks one of the two Macintosh looks for each newly exported level.
            var shelfSettings = settings
            shelfSettings.graphics = Bool.random() ? .macintosh : .macintoshMonochrome
            let shelfKey = MobileTopShelfScenery.seasonalKey(key)
            if scenery != nil, self.topShelfTask == nil, MobileTopShelfScenery.needsExport(key: shelfKey) {
                self.topShelfTask = Task.detached(priority: .utility) { [weak self, homeBackdropLoader] in
                    if let shelf = try? await homeBackdropLoader.load(preferred: preferred, recent: recent, ports: ports,
                        fanFolders: fan, native: native, classicDirectory: classic, storage: storage, settings: shelfSettings,
                        neoLibrary: { try NeoLemmixMobileLibrary(directory: $0, storage: $1) }) {
                        try? await MobileTopShelfScenery.export(shelf, key: shelfKey)
                    }
                    await MainActor.run { self?.topShelfTask = nil }
                }
            }
            #endif
        }
    }

    func advanceHomeBackdrop(at now: TimeInterval) {
        let wasRevealing = homeBackdropView.isRevealing
        homeBackdropView.advance(at: now,
            active: usesHomeBox && (route == .home || (usesMenuOverlay && wasRevealing))
                && game == nil && presentedViewController == nil
                && view.window?.windowScene?.activationState == .foregroundActive,
            reduceMotion: reducesHomeBackdropMotion)
        if wasRevealing && !homeBackdropView.isRevealing { updateLibraryDisplayLink() }
    }

    func rebuild() {
        let keptOffset = scrollView.contentOffset
        defer {
            // A download tick or a tap rebuilds the list in place, so the player keeps their place in it.
            if route == .soundtrack, keptOffset.y > 0 {
                scrollView.layoutIfNeeded()
                let maximum = max(0, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
                scrollView.setContentOffset(CGPoint(x: keptOffset.x, y: min(keptOffset.y, maximum)), animated: false)
            }
        }
        canvas.fitsSupportPage = (route == .support && developerTip == nil) || route == .aboutForums
        canvas.sessionName = isDeveloperTipRoute ? nil : hotSeat.map { $0.players.map(playerName).joined(separator: " v ") }
        canvas.playerRole = .next
        // Game Data downloads, restores and imports belong to the whole app, not to a player.
        // Solo play names nobody: the caption only tells Hot Seat players whose turn it is.
        let hidePlayerName = hotSeat == nil || route == .firstPlayer || route == .data || isDeveloperTipRoute || (route == .players && renamingPlayer)
        canvas.playerName = hidePlayerName ? nil : playerName(hotSeat?.turn ?? profiles.activeID)
        unfold.stop()
        let subtitle = loading ? L10n.text("Loading...") : notice
        #if os(tvOS)
        let television = true
        #else
        let television = false
        #endif
        switch route {
        case .home:
            // With one profile, naming it on Home says nothing new.
            let initials = hotSeat.map { $0.players.map(playerName).joined(separator: " v ") }
                ?? (profiles.players.count > 1 ? profiles.active.name : "")
            let nextPlayerIndex = hotSeat.flatMap { $0.players.firstIndex(of: $0.turn) }
            // Community totals live on Community. Home shows only what the player needs next.
            canvas.page = MobileHomeArt.page(continueAction: homeContinuations().continueAction,
                hotSeatTurn: hotSeat.map { playerName($0.turn) },
                initials: initials, nextPlayerIndex: nextPlayerIndex, subtitle: subtitle, showsAbout: true,
                television: television, quickPlayAvailable: catalogue != nil && !loading,
                importAvailable: !loading && !restoringResources,
                conversionComplete: MobileResourceAccess.completeOriginalConversion())
            if let support = supportPurchases.homeAction(storeBuild: MobileResourceAccess.isStore) {
                canvas.page.footer.append(support)
            }
            if ForumOnlinePresentation.candidateEnabled(), hotSeat == nil, game == nil,
               (try? MobileForumDailyArchive.standard(profileID:profiles.activeID).onlineOutbox().consent) == .undecided {
                canvas.page.footer.append(.init("forum.online.offer", L10n.text("Optional Daily Rankings")))
            }
            canvas.preview = nil
        case .play:
            let routes = homeContinuations()
            canvas.page = MobileHomeArt.playPage(journey: routes.journey, resume: routes.resume,
                families: [.init("forumDaily", L10n.text("Daily Challenge"))] + gameFamilyActions(), collectionsAvailable: catalogue != nil, subtitle: subtitle,
                television: television, showsCreatorSpotlight: !CreatorSpotlight.published().isEmpty)
            canvas.preview = nil
        case .support:
            if usesStoreSupportPage {
                canvas.page = supportPurchases.page
                canvas.preview = supportPurchases.isSubscriber ? SupportPostcard().image() : nil
                canvas.previewSource = nil
                break
            }
            let support = MobileSupportPage(tipPage: developerTip?.page, returningToAbout: previousRoute == .about)
            canvas.page = support.page
            #if os(iOS) || os(visionOS)
            if developerTip == nil && previousRoute != .about {
                canvas.page.footer = [.init("support.back", L10n.text("Back"), backNavigation: true)]
            }
            #endif
            canvas.preview = support.preview
            canvas.previewSource = nil
        case .developerTip:
            canvas.page = developerTip?.page ?? DeveloperTipArt.page(state: .unavailable, product: nil, canPurchase: false)
            canvas.preview = nil
            canvas.previewSource = nil
        case .family(.fan):
            canvas.page = fanLibraryPage(path: [], subtitle: subtitle); canvas.preview = nil
        case let .fanGroup(path):
            canvas.page = fanLibraryPage(path: path, subtitle: subtitle); canvas.preview = nil
        case let .family(family):
            let packs = catalogue?.packs(in: family) ?? []
            let rows = packs.map { pack in
                GameFrontEnd.Action("pack." + pack.id, pack.title + packCaption(pack))
            }
            canvas.page = .init(title: family.title, subtitle: subtitle,
                                rows: rows, footer: [.init("home", L10n.text("Back"))])
            canvas.preview = nil
        case .sequelFanSources:
            let rows = SequelFanSource.catalogue.enumerated().map { index, source in
                GameFrontEnd.Action("sequelFan.source.\(index)", [source.title, source.creator]
                    .compactMap { $0 }.joined(separator: " · "))
            }
            canvas.page = .init(title: L10n.text("Sequel fan packs"), rows: rows,
                footer: [.init("sequelFan.back", L10n.text("Back"))])
            canvas.preview = nil
        case .levelCatalogue:
            canvas.page = levelCataloguePage(subtitle: subtitle); canvas.preview = nil
        case .levels:
            guard let library, library.levels.indices.contains(selectedIndex) else { route = .home; rebuild(); return }
            let level = library.levels[selectedIndex]
            if preparingLevel {
                canvas.page = GameFrontEnd.levelLoading(level.title)
                canvas.preview = nil
                canvas.previewSource = nil
                break
            }
            let browsable = previewBrowseLevels
            let rank = library is MobileJourneyLibrary ? browsable : browsable.filter { $0.rank == level.rank }
            let rankIndex = rank.firstIndex(where: { $0.index == selectedIndex }) ?? 0
            let ranksCount = library is MobileJourneyLibrary ? 1 : Set(browsable.map(\.rank)).count
            var stats: [String] = selectedPreview.map {
                let s = $0.snapshot
                return [L10n.text("\(s.total) Lemmings   Save \(s.required)"),
                        s.remainingSeconds.map { L10n.text("Time \($0 / 60):\(String(format: "%02d", $0 % 60))") } ?? L10n.text("No time limit")]
            } ?? []
            if let requirement = AmigaVersusCampaign.controllerRequirement(rank: level.rank) {
                stats.append(requirement)
            }
            let fanActions: [GameFrontEnd.Action] = sequelMenuEngine == nil ? []
                : [.init("sequelFan.browse", L10n.text("Fan Lemmings"))]
            canvas.page = .init(title: level.title,
                                subtitle: level.selectionSubtitle(rankCount: rank.count, status: subtitle,
                                    personalProgress: previewPersonalProgress(selectedIndex)),
                                details: stats,
                                footer: (ranksCount > 1 ? [.init("rankPrevious", L10n.text("< Rank")), .init("rankNext", L10n.text("Rank >"))] : [])
                                    + [.init("previous", L10n.text("< Level"), enabled: rankIndex > 0),
                                         .init("next", L10n.text("Level >"), enabled: rankIndex + 1 < rank.count && canSelectJourneyLevel(rank[rankIndex + 1].index)),
                                         .init("levelDetails", L10n.text("Details")),
                                         .init("favourite", isFavourite(selectedIndex) ? L10n.text("Remove favourite") : L10n.text("Add favourite"), selected: isFavourite(selectedIndex), icon: .favourite),
                                         .init("addPlaylist", L10n.text("Playlist"), enabled: catalogue != nil && playlistEntryForSelection(selectedIndex) != nil)]
                                    + fanActions
                                    + (library is Lemmings2MobileLibrary ? [.init("l2Practice", L10n.text("Practice"))] : [])
                                    + (currentPack != nil && activeRun == nil && library.levels.count > 1 ? [.init("random", L10n.text("Random 10"))] : [])
                                    + [.init("back", L10n.text("Back")),
                                         .init("play", previewPlayTitle(selectedIndex), enabled: !loading && selectedPreview != nil, primary: true)],
                                preview: true, footerColumns: 2)
            if let preview = selectedPreview {
                canvas.preview = MobileBitmapRenderer.image(preview.frame)
                let source = preview.sourceRect
                canvas.previewSource = CGRect(x: source.x, y: source.y, width: source.width, height: source.height)
            } else {
                canvas.preview = nil
                canvas.previewSource = nil
            }
        case .journey:
            canvas.page = learningPage(subtitle: subtitle); canvas.preview = nil
        case .levelDetails:
            var page = levelDetailsPage()
            if library is Lemmings2MobileLibrary || library is Lemmings3MobileLibrary {
                page.footer.append(.init("originalMovies", L10n.text("Original movies")))
            }
            canvas.page = page
            canvas.preview = nil
        case .l2Practice:
            canvas.page = l2PracticePage(subtitle: subtitle); canvas.preview = nil
        case .shortGames:
            canvas.page = shortGamesPage(subtitle: subtitle); canvas.preview = nil
        case .progression:
            canvas.page = progressionPage(subtitle: subtitle); canvas.preview = nil
        case .techniques:
            canvas.page = techniquePage(subtitle: subtitle); canvas.preview = nil
        case .forumDaily, .forumDailyArchive, .forumDailyDay:
            canvas.page = forumDailyPage()
            canvas.preview = nil
        case .forumOnlineConsent, .forumOnlineIdentity, .forumOnlineCountry, .forumOnlineBoard:
            canvas.page = forumOnlinePage()
            canvas.preview = nil
        case .weeklyRescue:
            canvas.page = weeklyRescuePage()
            canvas.preview = nil
        case .communityPlaylists, .communityPlaylist, .communityPlaylistInput, .communityPublication:
            canvas.page = communityPlaylistPage(); canvas.preview = nil
        case .rankings:
            canvas.page = rankingsPage(subtitle: subtitle); canvas.preview = nil
        case .whatsNew:
            canvas.page = whatsNewPage(); canvas.preview = nil
        case .firstPlayer:
            canvas.page = MobileCareerArt.firstPlayer(initials: nameDraft ?? "", portrait: draftPortrait,
                status: subtitle, busy: loading,
                textScale: UIFontMetrics(forTextStyle: .body).scaledValue(for: 1, compatibleWith: traitCollection),
                increasedContrast: traitCollection.accessibilityContrast == .high,
                offersIntroduction: firstPlayerStarterRoot != nil)
            canvas.preview = nil
        case .effectsWelcome:
            canvas.page = effectsWelcomePage(); canvas.preview = nil
        case .telemetryConsent:
            canvas.page = telemetryConsentPage(); canvas.preview = nil
        case .familiarNames:
            canvas.page = familiarNamesPage(); canvas.preview = nil
        case .insightsToken:
            canvas.page = insightsTokenPage(); canvas.preview = nil
        case .insightsClear:
            canvas.page = insightsClearPage(); canvas.preview = nil
        case .about:
            canvas.page = playingAboutIntro ? MobileAboutArt.cracktroPage : aboutPage()
            canvas.preview = nil
        case .aboutForums:
            canvas.page = MobileAboutArt.forumsPage
            canvas.preview = MobileAboutArt.forumsQRCode
        case .settings:
            canvas.page = settingsGroupsPage(); canvas.preview = nil
        case let .settingsGroup(group):
            canvas.page = settingsPage(group); canvas.preview = nil
        case .language:
            canvas.page = languagePage(); canvas.preview = nil
        case .controllerMappings:
            canvas.page = controllerMappingsPage(); canvas.preview = nil
        case .playInsights:
            canvas.page = insightsDashboardPage(); canvas.preview = nil
        case .hotSeat:
            canvas.page = hotSeatPage(subtitle: subtitle); canvas.preview = nil
        case .hotSeats:
            canvas.page = savedHotSeatsPage(subtitle: subtitle); canvas.preview = nil
        case .cloudSaves:
            canvas.page = CloudSyncArt.page(testerEnabled: libraryCloud.testerSyncEnabled, busy: syncBusy, message: syncMessage, status: libraryCloud.status, code: syncCode, draft: syncDraft); canvas.preview = nil
        case .progress:
            canvas.page = progressPage(subtitle: subtitle); canvas.preview = nil
        case .profileStatistics:
            let id = progressDisplayProfileID
            canvas.page = MobileCareerArt.profileStatisticsPage(records: arcadeStore.records, profileID: id,
                name: playerName(id), storageError: arcadeStore.storageError)
            canvas.preview = nil
        case let .progressPlayer(profileID):
            canvas.page = MobileCareerArt.progressPlayerPage(records: arcadeStore.records, profileID: profileID, metric: progressMetric); canvas.preview = nil
        case let .progressLevel(key, parentProfileID):
            canvas.page = MobileCareerArt.progressLevelPage(records: arcadeStore.records, key: key,
                metric: progressLevelMetric, parentProfileID: parentProfileID); canvas.preview = nil
        case .records:
            canvas.page = recordsPage(subtitle: subtitle); canvas.preview = nil
        case .achievements:
            canvas.page = achievementsPage(subtitle: subtitle); canvas.preview = nil
        case let .recordLevel(board):
            canvas.page = recordLevelPage(board, subtitle: subtitle); showRecordPreview(board)
        case let .recordHint(board):
            canvas.page = recordHintPage(board); showRecordPreview(board)
        case .players:
            canvas.page = playersPage(subtitle: subtitle); canvas.preview = nil
        case .shuffleAll:
            canvas.page = shuffleAllPage(subtitle: subtitle); canvas.preview = nil
        case .collections:
            canvas.page = collectionsPage(subtitle: subtitle); canvas.preview = nil
        case .creatorSpotlights:
            canvas.page = creatorSpotlightsPage(subtitle: subtitle); canvas.preview = nil
        case .playlists:
            canvas.page = playlistsPage(subtitle: subtitle); canvas.preview = nil
        case let .playlist(id):
            canvas.page = playlistPage(id, subtitle: subtitle); canvas.preview = nil
        case .addToPlaylist:
            canvas.page = addToPlaylistPage(subtitle: subtitle); canvas.preview = nil
        case .soundtrack:
            canvas.page = soundtrackPage()
            canvas.preview = nil
        case .data where confirmingGameAssetLicence:
            var agreement = GameFrontEnd.Page(title: GameAssetPack.Licence.title, details: [GameAssetPack.Licence.detail],
                footer: [.init("gameAssets.cancel", L10n.text("Cancel"), backNavigation: true),
                         .init("gameAssets.agree", GameAssetPack.Licence.accept, primary: true)])
            agreement.reading = true
            canvas.page = agreement
            canvas.preview = nil
        case .data:
            let back: GameFrontEnd.Action
            if gameAssetProgress?.canCancel == true {
                back = .init("dataBack", L10n.text("Cancel"), backNavigation: true)
            } else {
                back = .init("dataBack", L10n.text("Back"), enabled: !restoringResources)
            }
            canvas.page = .init(title: L10n.text("Game Data"), subtitle: gameAssetProgress == nil ? subtitle : "",
                                rows: assetAcquisition.actions(loading: loading, progress: gameAssetProgress)
                                + MobileGameDataKind.allCases.map { kind in
                                    let installed = store.map { FileManager.default.fileExists(atPath: $0.dataDirectory(for: kind).path) } ?? false
                                    let action = installed ? L10n.text("Replace") : L10n.text("Import")
                                    return .init("import." + kind.rawValue,
                                                 "\(action) \(kind.displayTitle)", enabled: !loading)
                                },
                                footer: [back])
            canvas.preview = nil
        }
        if (route == .about && !playingAboutIntro) || route == .support || route == .developerTip {
            canvas.page.footer.append(.init("portfolio.moreApps", L10n.text("More Apps")))
        }
        if route == .support && usesStoreSupportPage && developerTip != nil {
            canvas.page.footer.append(.init("portfolio.tip", L10n.text("Leave a tip")))
        }
        if !{ switch route { case .levels, .recordLevel, .recordHint: true; default: false } }() { canvas.previewSource = nil }
        view.setNeedsLayout()
        syncPages()
    }

    /// iPad keeps the Mac carousel in both orientations. Narrow panes use the stacked page.
    private func syncPages() {
        refreshHomeBackdrop()
        updateLibraryDisplayLink()
        browser.playerName = hotSeat.map { playerName($0.turn) }
        browser.statusText = loading ? L10n.text("Loading...") : notice
        browser.isLoading = loading
        browser.canPlay = selectedPreview != nil
        browser.showsFanLevels = sequelMenuEngine != nil
        if route == .levels { browser.setPlayTitle(previewPlayTitle(selectedIndex)) }
        let available = MobileSystemRegions.usesFullDisplay(in: view) ? view.bounds : MobileSystemRegions.menuFrame(in: view)
        let coverBrowser = available.width >= 600 && available.height >= 300
        let show = game == nil && route == .levels && coverBrowser && library != nil && !preparingLevel
        scrollView.isHidden = game != nil || show
        browser.isHidden = !show
        browser.artworkLoadingEnabled = show && viewIsVisible && sceneIsActive && !preparingLevel && libraryTask == nil
        if show, !browserShown, let library {
            browser.frame = view.bounds
            var levels = previewBrowseLevels
            if library is MobileJourneyLibrary, let run = learning.run,
               !mobileSettings.classic.unlockAllClassicLevels {
                levels = levels.filter { $0.index <= run.currentIndex }
            }
            browser.configure(levels: levels, selected: selectedIndex)
        }
        if route == .levels { browser.refreshSelectionDetails() }
        browserShown = show
        syncMenuMusic()
    }

    var usesStoreSupportPage: Bool {
        MobileSupportPolicy.usesStoreSupportPage(storeBuild: MobileResourceAccess.isStore)
    }

    func openMobileSupport() {
        navigate(.support)
        guard route == .support else { return }
        #if os(iOS) || os(visionOS)
        if usesStoreSupportPage {
            Task { await supportPurchases.load() }
        } else {
            activateDeveloperTip()
        }
        #else
        if usesStoreSupportPage {
            view.layoutIfNeeded()
            canvas.focusAction("support.restore")
        }
        #endif
    }

    func syncMenuMusic() {
        loadingIntro.refresh()
        #if os(iOS) || os(visionOS)
        if deskClock != nil { MobileMusic.shared.suspend(); return }
        #endif
        MobileMusic.shared.selectProfile(settingsProfileID)
        MobileMusic.shared.setMenu(visible: game == nil && !deskClockShown && viewIsVisible && !loadingIntro.ownsMusic
                                        && mobileAbout.showcasePlayback == nil,
                                   active: sceneIsActive && !MobileMusic.shared.startupAuthenticationPending)
    }

    private func coverArtwork(_ index: Int) async -> CGImage? {
        guard game == nil, !preparingLevel, route == .levels, !Task.isCancelled,
              let loader = previewLoader, let preview = try? await loader.load(index, settings: mobileSettings.classic),
              !Task.isCancelled, game == nil, !preparingLevel,
              let image = MobileBitmapRenderer.image(preview.frame) else { return nil }
        let source = preview.sourceRect
        return image.cropping(to: CGRect(x: source.x, y: source.y, width: source.width, height: source.height))
    }
    func openGlobalSettings() {
        settingsReturn = (route, scrollView.contentOffset, canvas.focusedID)
        navigate(.settings)
    }

    func navigate(_ requested: Route) {
        guard !restoringResources, !confirmingGameAssetLicence else { return }
        let offerSharing = requested == .home && game == nil && hotSeat == nil
            && firstPlay.offerSharingOnHome(available: AnonymousTelemetry.shared.sharingAvailable,
                                            decided: AnonymousTelemetry.shared.consentDecided)
        let next = offerSharing ? .telemetryConsent : requested
        if next != .telemetryConsent || route != .telemetryConsent {
            sharingPromptScreen = .choice
            sharingPromptCountry = nil
        }
        if next == .home || next == .play || next == .family(.fan) {
            sequelFanReturn = nil
            collectionsFromFan = false
        }
        if next == .play || next == .family(.fan) {
            loadFanNeoPacks()
        }
        goldenPathMarkerTask?.cancel()
        goldenPathMarkerTask = nil
        if next == .journey, let feed = goldenPathMarkerFeed {
            goldenPathMarker = feed.cached.map(GoldenPathMarkerFeed.Snapshot.cached) ?? .unavailable
            goldenPathMarkerTask = Task { [weak self] in
                let marker = await feed.refresh()
                guard let self, !Task.isCancelled, route == .journey, marker != goldenPathMarker else { return }
                goldenPathMarker = marker
                let focus = canvas.focusedID
                rebuild()
                if let focus { canvas.focusAction(focus) }
            }
        }
        let position = NavigationPosition(route: route, offset: scrollView.contentOffset, focus: canvas.focusedID)
        let returning = navigationHistory.lastIndex { $0.route == next }
        let restore: NavigationPosition?
        if next == .home {
            restore = returning.map { navigationHistory[$0] }
            navigationHistory.removeAll()
        } else if next == route {
            restore = detailReturnPosition ?? position
        } else if let returning {
            restore = navigationHistory[returning]
            navigationHistory.removeSubrange(returning...)
        } else {
            restore = nil
            navigationHistory.append(position)
        }
        detailReturnPosition = nil
        if case .home = next { progressProfileID = nil; cameFromPlay = false }
        if case .play = next { cameFromPlay = true }
        if next == .home { settingsReturn = nil }
        if next == .data, route != .data { dataBackRoute = route }
        if next != .familiarNames { familiarNames.clear() }
        if route == .language && next != .language { finishLanguageSelection(apply: false) }
        if next != .about { cancelAboutContributors() }
        if next != .developerTip { developerTip?.end() }
        confirmingRecordsReset = false
        // The launch notice must not cancel the library and saved-run load beneath it.
        let welcomeRoutes: [Route] = [.firstPlayer, .home, .about, .support, .whatsNew, .effectsWelcome, .telemetryConsent, .forumOnlineConsent, .soundtrack]
        let preserveWelcomeLoad = welcomeLibraryLoad && library == nil && libraryTask != nil
            && welcomeRoutes.contains(route) && welcomeRoutes.contains(next)
        if next == .hotSeat, hotSeatRoster == nil {
            hotSeatRoster = MobileHotSeatRoster(host: profiles.activeID, players: defaultHotSeatPlayers)
        }
        if next != .insightsToken {
            mobileInsights.field?.resignFirstResponder(); mobileInsights.field?.text = nil
            mobileInsights.field?.removeFromSuperview(); mobileInsights.field = nil; mobileInsights.token = ""
        }
        if next != .playInsights {
            mobileInsights.task?.cancel(); mobileInsights.loading = false
        }
        if ![.playInsights, .insightsToken, .insightsClear].contains(next) {
            // Owner tools stay revealed only while the owner remains on Play Insights.
            mobileInsights.ownerTools = false; mobileInsights.summary = nil
        }
        learningTask?.cancel(); learningPreparing = false
        if !preserveWelcomeLoad {
            libraryTask?.cancel(); libraryTask = nil; libraryGeneration = UUID()
        }
        if next != .shuffleAll { shuffleTask?.cancel(); shuffleTask = nil; shuffleScanning = false }
        searchField.resignFirstResponder()
        if route == .cloudSaves && next != .cloudSaves {
            syncDraft = nil; syncCode = ""; searchField.resignFirstResponder(); searchField.text = searchQuery
        }
        let preserveFirstPlayerDraft = inFirstPlayerSetup && (next == .firstPlayer || next == .cloudSaves)
        if nameDraft != nil, !preserveFirstPlayerDraft, !{ if case .playlist = next { return true }; return next == .players }() { nameDraft = nil; renamingPlayer = false; creatingPlayer = false; editingPlayerID = nil; searchField.text = searchQuery }
        confirmingDelete = false
        stopMenuPreviews(); previewGeneration = UUID()
        if !preserveWelcomeLoad { loading = false }
        preparingLevel = false
        if route != next { canvas.focusedID = nil }
        globalNavigation.focusedID = nil
        route = next; notice = ""
        refreshForumOnlineBoard()
        if next == .home, let id = pendingCommunityPlaylist {
            Task { [weak self] in
                guard let self, self.route == .home, self.pendingCommunityPlaylist == id else { return }
                self.openCommunityPlaylistLink(id)
            }
        }
        if next == .firstPlayer { searchField.text = nameDraft }
        if next == .levelCatalogue { searchField.text = catalogueQuery }
        if case .family(.fan) = next { searchField.text = searchQuery }
        if case .fanGroup = next { searchField.text = searchQuery }
        libraryInput.reset()
        if game == nil { becomeFirstResponder() }
        scrollView.setContentOffset(.zero, animated: false)
        rebuild()
        #if os(iOS)
        // An existing transfer already has licence approval from the player's original tap.
        if next == .data, assetAcquisition.canDownload, GameAssetPack.hasPendingDownload {
            beginGameAssetDownload()
        }
        #endif
        if let restore {
            view.layoutIfNeeded()
            let maximum = max(0, scrollView.contentSize.height - scrollView.bounds.height)
            scrollView.setContentOffset(CGPoint(x: restore.offset.x, y: min(maximum, max(0, restore.offset.y))), animated: false)
            if let focus = restore.focus { canvas.focusAction(focus) }
        }
    }
    func handle(_ id: String) {
        if handleForumOnline(id) || handleForumDaily(id) { return }
        if handleWeeklyRescue(id) { return }
        if confirmingGameAssetLicence {
            guard id == "gameAssets.cancel" || id == "gameAssets.agree" else { return }
            confirmingGameAssetLicence = false
            let homeAction = gameAssetHomeAction
            gameAssetHomeAction = nil
            if id == "gameAssets.cancel", let returnRoute = gameAssetReturnRoute {
                gameAssetReturnRoute = nil; gameAssetInstalledRoute = nil
                navigate(returnRoute)
                return
            }
            if id == "gameAssets.cancel", let homeAction {
                navigateToBrowseRoot()
                canvas.focusAction(homeAction)
                return
            }
            rebuild()
            if id == "gameAssets.agree", assetAcquisition.canDownload { beginGameAssetDownload() }
            return
        }
        #if os(iOS)
        if id == "gameAssets.alternate", gameAssetProgress == .stalledPrimary {
            GameAssetPack.tryAlternateServer()
            return
        }
        #endif
        if id == "dataBack", gameAssetProgress?.canCancel == true {
            resourceTask?.cancel()
            #if os(iOS)
            GameAssetPack.cancelPendingDownload()
            #endif
            return
        }
        guard !restoringResources else { return }
        if route == .firstPlayer {
            guard !loading else { return }
            switch id {
            case "playerPortrait": cyclePlayerPortrait()
            case "nameField":
                searchField.becomeFirstResponder()
                searchField.selectAll(nil)
            case "cloudSaves": _ = handleCloudSync(id)
            case "firstPlay": startFirstLevel()
            case "firstGuide": startFirstLevel(guided: true)
            case "firstLibrary": startFirstLevel(browse: true)
            default: break
            }
            return
        }
        if handleLevelCatalogue(id) || handleL2Practice(id) { return }
        if handleCloudSync(id) { return }
        if handleWelcome(id) || handleInsights(id) { return }
        if handleHome(id) || handleLearning(id) || handleRankings(id) { return }
        if handleAbout(id) { return }
        if handleSettings(id) { return }
        switch id {
        case "portfolio.moreApps":
            guard game == nil, route == .about || route == .support || route == .developerTip,
                  presentedViewController == nil else { return }
            present(MobilePortfolioViewController(), animated: true)
        case "portfolio.tip":
            guard route == .support, usesStoreSupportPage else { return }
            showDeveloperTip()
        case "classic":
            guard library?.levels.isEmpty == false else { showMissingGameData(for: id); return }
            levelsBackRoute = .home; navigate(.levels); selectLevel(selectedIndex)
        case "originalMovies": showOriginalMovies(); return
        case "l2":
            if hasLemmings2Data { openLemmings2() } else { showMissingGameData(for: id) }
        case "l3":
            if hasLemmings3Data { openLemmings3() } else { showMissingGameData(for: id) }
        case "neolemmix":
            if hasNeoLemmixData { openNeoLemmix() } else { showMissingGameData(for: id) }
        case "home": navigateToBrowseRoot()
        case "back": levelsBackRoute == .home ? navigateToBrowseRoot() : navigate(levelsBackRoute)
        case "dataBack":
            navigate(dataBackRoute)
            if route == .levels { selectLevel(selectedIndex) }
        case "addPlaylistBack": navigate(.levels); selectLevel(selectedIndex)
        case "favourite": toggleFavourite(selectedIndex)
        case "favourites": openFavourites()
        case "fanCollections":
            collectionsFromFan = true
            navigate(.collections)
        case "sequelFan.browse":
            guard let engine = sequelMenuEngine else { return }
            sequelFanReturn = (engine, selectedIndex)
            searchQuery = ""
            navigate(.fanGroup([engine.rawValue]))
        case "fanGroupBack":
            if case let .fanGroup(path) = route {
                if let origin = sequelFanReturn, path == [origin.engine.rawValue] {
                    sequelFanReturn = nil
                    searchQuery = ""
                    if origin.engine == .lemmings2 { openLemmings2(at: origin.level) }
                    else { openLemmings3(at: origin.level) }
                } else {
                    navigate(path.count > 1 ? .fanGroup(Array(path.dropLast())) : .family(.fan))
                }
            }
        case "fanUpdate": checkForFanPacks()
        case "sequelFan.import": chooseSequelFanPack()
        case "sequelFan.sources": navigate(.sequelFanSources)
        case "sequelFan.back": navigate(.fanGroup(["manage"]))
        case "sequelFan.packSource":
            if let currentPack, case let .sequelFan(listing) = currentPack.source, let url = listing.sourcePage {
                openSequelFanSource(url)
            }
        case "search":
            if searchField.isFirstResponder { searchField.resignFirstResponder() } else { searchField.becomeFirstResponder() }
            rebuild()
        case "searchClear":
            if case .fanGroup = route {
                route = sequelFanReturn.map { .fanGroup([$0.engine.rawValue]) } ?? .family(.fan)
            }
            searchQuery = ""
            searchField.text = ""
            canvas.focusedID = "search"
            scrollView.setContentOffset(.zero, animated: false)
            rebuild()
        case "profileStatistics": navigate(.profileStatistics)
        case "settings": navigate(.settings)
        case "settingsBack":
            let source = settingsReturn
            settingsReturn = nil
            navigate(source?.route ?? .home)
            view.layoutIfNeeded()
            if let source {
                let maximum = max(0, scrollView.contentSize.height - scrollView.bounds.height)
                scrollView.setContentOffset(CGPoint(x: source.offset.x, y: min(source.offset.y, maximum)), animated: false)
                if let focus = source.focus { canvas.focusAction(focus) }
            }
            if route == .levels { selectLevel(selectedIndex) }
        #if os(iOS) || os(visionOS)
        case "deskClock": presentDeskClock(reason: .menu)
        case "support.coffee", "support.monthly":
            guard route == .support, usesStoreSupportPage else { return }
            Task { await supportPurchases.buy(action: id) }
        case "support.reload":
            guard route == .support, usesStoreSupportPage else { return }
            Task { await supportPurchases.load() }
        case "support.manage":
            guard route == .support, let scene = view.window?.windowScene else { return }
            Task { await supportPurchases.manage(in: scene) }
        case "support.terms":
            UIApplication.shared.open(GameSupport.termsURL)
        case "support.privacy":
            UIApplication.shared.open(GameSupport.privacyURL)
        #endif
        case "support.open":
            guard route == .home, MobileResourceAccess.isStore else { return }
            openMobileSupport()
        case "about": navigate(.about)
        case "support.back":
            guard route == .support else { return }
            navigate(previousRoute ?? .home)
            if route == .about && mobileAbout.status == nil { refreshAboutContributors() }
        case "support.restore" where route == .support && usesStoreSupportPage:
            Task { await supportPurchases.restore() }
        case "donate":
            guard game == nil else { return }
            #if os(iOS) || os(visionOS)
            switch route {
            case .home, .about, .settings, .settingsGroup: openMobileSupport()
            default: return
            }
            #else
            guard route == .home || route == .about else { return }
            if developerTip != nil {
                showDeveloperTip()
                return
            }
            navigate(.support)
            view.layoutIfNeeded()
            canvas.focusAction("navigation.back")
            #endif
        case "data": navigate(.data)
        case "download.gameAssets":
            guard route == .data, assetAcquisition.canDownload, !loading else { return }
            confirmGameAssetDownload()
        case "import.resources": chooseResourceData()
        case "import": chooseGameData(for: .classic)
        case "import.classic": chooseGameData(for: .classic)
        case "import.lemmings2": chooseGameData(for: .lemmings2)
        case "import.lemmings3": chooseGameData(for: .lemmings3)
        case "import.neoLemmix": chooseGameData(for: .neoLemmix)
        case "resume": resumeSavedRun()
        case "previous": moveLevel(-1)
        case "next": moveLevel(1)
        case "rankPrevious": moveRank(-1)
        case "rankNext": moveRank(1)
        case "play": playLevelPreview(selectedIndex)
        case "levelDetails": openLevelDetails()
        case "levelDetailsBack":
            navigate(.levels)
            selectLevel(selectedIndex)
        case "previewReplay":
            if route == .levelDetails, let level = previewRecordLevel,
               let replay = previewRecordReplay(for: level) {
                playRecordReplay(replay)
            }
        case "soundtrack": openSoundtracks(returningTo: .settingsGroup(.audio))
        case "soundtrack.back": navigate(soundtrackReturn)
        case "soundtrack.downloadAll":
            guard route == .soundtrack else { return }
            MobileMusicLibraries.shared.downloadAll()
        default:
            if handleCommunityPlaylist(id) || handleRecords(id) || handleHotSeat(id) || handleCollections(id) { return }
            if id.hasPrefix("lib."), let pack = MobileMusicLibraries.shared.catalogue?.packs.first(where: { $0.id == String(id.dropFirst(4)) }) {
                let libraries = MobileMusicLibraries.shared
                if libraries.progress[pack.id] != nil { libraries.cancel(pack) }
                else if libraries.isInstalled(pack) { libraries.remove(pack) }
                else { libraries.download(pack) }
                rebuild()
            } else if id.hasPrefix("family."), let family = MobileFamily(rawValue: String(id.dropFirst(7))) {
                if family != .fan, catalogue?.packs(in: family).isEmpty == true {
                    showMissingGameData(for: id)
                } else {
                    openFamily(family)
                }
            } else if id.hasPrefix("sequelFan.source."), let index = Int(id.dropFirst(17)),
                      SequelFanSource.catalogue.indices.contains(index) {
                openSequelFanSource(SequelFanSource.catalogue[index].page)
            } else if id.hasPrefix("fanGroup.") {
                let path: [String]
                if case let .fanGroup(current) = route { path = current } else { path = [] }
                let childID = String(id.dropFirst(9))
                if fanLibraryRoot().group(at: path)?.children.contains(where: { $0.id == childID && $0.packID == nil }) == true {
                    navigate(.fanGroup(path + [childID]))
                }
            } else if id.hasPrefix("pack."), let neo = fanNeoPacks.first(where: { $0.id == String(id.dropFirst(5)) }) {
                openNeoLemmix(fanPackID: neo.id, back: route)
            } else if id.hasPrefix("pack."), let pack = catalogue?.pack(id: String(id.dropFirst(5))) {
                openPack(pack, back: route)
            }
        }
    }

    /// The pack and level key that identify the selected level in the favourites store.
    func favouriteIdentity(_ index: Int) -> (pack: String, level: String)? {
        guard let library else { return nil }
        if let list = library as? MobileFavouritesLibrary, let origin = list.origin(of: index),
           let source = catalogue?.pack(id: origin.pack), let real = try? catalogue?.library(for: source) {
            return (origin.pack, real.levelKey(at: origin.index))
        }
        if let journey = library as? MobileJourneyLibrary, let origin = try? journey.origin(of: index) {
            return (origin.pack, origin.library.levelKey(at: origin.index))
        }
        guard let pack = currentPack else { return nil }
        return (pack.id, library.levelKey(at: index))
    }

    func isFavourite(_ index: Int) -> Bool {
        favouriteIdentity(index).map { favourites.contains(pack: $0.pack, level: $0.level) } ?? false
    }

    private func toggleFavourite(_ index: Int) {
        guard let identity = favouriteIdentity(index) else { return }
        favourites.toggle(pack: identity.pack, level: identity.level)
        saveSharedCollections()
        browser.setFavourite(isFavourite(index))
        rebuild()
    }

    private func openFavourites() {
        openList(favourites.entries, name: "Favourites", back: route)
    }

    private func checkForFanPacks() {
        guard !fanUpdating, let catalogue else { return }
        if MobileResourceAccess.isStore && !GameResources.hasFanCatalogue {
            fanUpdateStatus = L10n.text("No reviewed downloads")
            rebuild()
            return
        }
        fanUpdating = true
        fanUpdateStatus = "CHECKING..."
        rebuild()
        let existing = catalogue.packs(in: .fan).compactMap { pack -> URL? in
            if case let .fan(file) = pack.source { return file } else { return nil }
        }
        guard let support = try? FileManager.default.url(for: MobileStorage.localDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true) else { return }
        let destination = support.appendingPathComponent("Fan Levels", isDirectory: true)
        Task {
            let outcome = await FanPackUpdater().check(existing: existing, destination: destination)
            fanUpdating = false
            fanUpdateStatus = outcome.status
            measureMobileFanPacks()
            rebuild()
        }
    }

    private func packCaption(_ pack: MobileContentPack) -> String {
        let personal = solvedMark(pack)
        return personal.isEmpty ? (pack.levelCount.map { "  \($0)" } ?? "") : personal
    }

    private func solvedMark(_ pack: MobileContentPack) -> String {
        if currentPack?.id == pack.id, library != nil {
            let done = cataloguePersonalCleared.count
            return pack.levelCount.map { "  \(done)/\($0)" } ?? (done == 0 ? "" : "  \(done)")
        }
        // Closed packs can show scoped legacy counts, never the Hot Seat campaign's shared unlocks.
        guard hotSeat == nil else { return "" }
        let done = solvedLevels(for: pack.id).count
        guard done > 0 else { return "" }
        return pack.levelCount.map { "  \(done)/\($0)" } ?? "  \(done)"
    }

    private var sequelMenuEngine: LevelSourceEngine? {
        guard activeRun == nil, catalogue != nil else { return nil }
        if library is Lemmings2MobileLibrary { return .lemmings2 }
        if library is Lemmings3MobileLibrary { return .lemmings3 }
        return nil
    }

    private func loadFanNeoPacks() {
        let bundled = bundledNeoLemmixSource
        let sources = neoLemmixDirectory.map { NeoLemmixMobileLibrary.sources(directory: $0, bundled: bundled) }
            ?? [bundled].compactMap { $0 }
        fanNeoTask?.cancel()
        fanNeoTask = Task { [weak self] in
            let (packs, inventory) = await Task.detached(priority: .userInitiated) {
                let packs = NeoLemmixLibrary.cataloguePacks(in: sources)
                let rows = packs.map { pack in
                    FanLevelOrganisation.Pack(id: pack.id, title: pack.title, engine: .neolemmix,
                                              levelCount: pack.levels.count, creator: pack.author)
                }
                return (rows, NeoLemmixLibrary.Inventory(packs))
            }.value
            guard !Task.isCancelled, let self else { return }
            self.fanNeoPacks = packs
            self.neoInventory = inventory
            switch self.route {
            case .play, .family(.fan), .fanGroup: self.rebuild()
            default: break
            }
        }
    }

    private func fanLibraryRoot(_ installed: [MobileContentPack]? = nil) -> FanLevelOrganisation.Group {
        let packs = (installed ?? catalogue?.packs(in: .fan) ?? []).map(\.fanBrowserPack)
        if let origin = sequelFanReturn {
            return fanBrowser.root(packs.filter { $0.engine == origin.engine }, query: searchQuery)
        }
        return fanBrowser.root(packs + fanNeoPacks, query: searchQuery, credits: CreatorSpotlight.packCredits)
    }

    private func fanLibraryPage(path: [String], subtitle: String) -> GameFrontEnd.Page {
        let packs = catalogue?.packs(in: .fan) ?? []
        let root = fanLibraryRoot(packs)
        let visible = Set(root.group(at: path)?.children.compactMap(\.packID) ?? [])
        let details = Dictionary(packs.filter { visible.contains($0.id) }.map { ($0.id, packCaption($0)) },
                                 uniquingKeysWith: { first, _ in first })
        return FanLevelLibraryArt.page(root: root, path: path, query: searchQuery,
            editing: searchField.isFirstResponder, status: path == ["manage"] && subtitle.isEmpty ? fanUpdateStatus : subtitle,
            updating: fanUpdating, packDetails: details, supportsSequelImport: true)
    }

    /// Opens the game asset licence from a playlist and returns there afterwards.
    func downloadGameAssets(cancelReturn: Route, installedReturn: Route) {
        guard assetAcquisition.canDownload, MobileResourceAccess.library != nil, !loading else { return }
        gameAssetReturnRoute = cancelReturn
        gameAssetInstalledRoute = installedReturn
        navigate(.data)
        confirmGameAssetDownload()
    }

    func showMissingGameData(for action: String) {
        navigate(.data)
        if assetAcquisition.canDownload {
            gameAssetHomeAction = action
            confirmGameAssetDownload()
        }
    }

    private func confirmGameAssetDownload() {
        guard assetAcquisition.canDownload, !restoringResources else { return }
        confirmingGameAssetLicence = true
        scrollView.setContentOffset(.zero, animated: false)
        rebuild()
        canvas.focusAction("gameAssets.cancel")
    }

    private func openFamily(_ family: MobileFamily) {
        if family == .fan {
            searchQuery = ""; searchField.text = ""
            navigate(.family(.fan))
            return
        }
        guard let catalogue else { return }
        let packs = catalogue.packs(in: family)
        if packs.count == 1, let pack = packs.first { openPack(pack, back: .home) }
        else { navigate(.family(family)) }
    }

    /// Makes a pack the current library and shows its levels.
    func openPack(_ pack: MobileContentPack, back: Route, checkpoint: MobileCheckpointEnvelope? = nil,
                  play index: Int? = nil, browse browseIndex: Int? = nil) {
        guard let catalogue else { return }
        if case let .sequelFan(listing) = pack.source,
           !(listing.engine == .lemmings2 ? hasLemmings2Data : hasLemmings3Data) {
            if assetAcquisition.canDownload, MobileResourceAccess.library != nil {
                downloadGameAssets(cancelReturn: back, installedReturn: .family(.fan))
            } else {
                navigate(.data)
            }
            return
        }
        let ports = catalogue.portsRoot, fan = catalogue.fanFolders, sequel = catalogue.sequelStore
        let progressStorage = learningStorage
        let load: @Sendable () throws -> any MobileGameLibrary = {
            try MobileCatalogue(portsRoot: ports, fanFolders: fan, sequelStore: sequel)
                .library(for: pack, sequelStorage: progressStorage)
        }
        openLibrary({ try load() }) { [self] loaded in
            guard let loaded else { navigate(.data); return }
            library = loaded
            activeRun = nil
            currentPack = pack
            previewLoader = MobileMenuPreviewLoader { try load() }
            selectedIndex = 0; selectedPreview = nil; browserShown = false
            if pack.family == .fan, checkpoint == nil, index == nil, browseIndex == nil {
                openLevelCatalogue(back: back)
                return
            }
            levelsBackRoute = back
            if route != .firstPlayer { navigate(.levels) }
            if let checkpoint {
                do { startLevel(try loaded.checkpointLevelIndex(for: checkpoint), checkpoint: checkpoint) }
                catch { notice = error.localizedDescription; rebuild() }
            }
            else if let index, loaded.levels.indices.contains(index) { selectedIndex = index; startLevel(index, checkpoint: nil) }
            else { selectLevel(browseIndex.flatMap { loaded.levels.indices.contains($0) ? $0 : nil } ?? 0) }
        }
    }

    /// Opens content on a worker. Only the current request can change the menu.
    func openLibrary(duringWelcome: Bool = false, _ makeLibrary: @escaping @Sendable () throws -> (any MobileGameLibrary)?,
                             completion: @escaping @MainActor ((any MobileGameLibrary)?) -> Void) {
        learningTask?.cancel(); learningTask = nil; learningPreparing = false
        libraryTask?.cancel()
        stopMenuPreviews(); previewGeneration = UUID()
        preparingLevel = false
        let cancelledPreviews = previewDrain
        let generation = UUID(); libraryGeneration = generation
        welcomeLibraryLoad = duringWelcome
        if !duringWelcome { notice = "" }
        loading = true
        startMenuLoadingIntro { [weak self] in
            self?.loading == true && self?.libraryGeneration == generation && self?.game == nil
        }
        libraryTask = Task {
            do {
                await cancelledPreviews?.value
                try Task.checkCancellation()
                let opened = try await libraryLoader.open(makeLibrary)
                guard !Task.isCancelled, libraryGeneration == generation, game == nil else { return }
                libraryTask = nil; loading = false
                if !playingAboutIntro { loadingIntro.stop(restoreMenuMusic: false) }
                completion(opened.library)
            } catch {
                guard !Task.isCancelled, libraryGeneration == generation else { return }
                libraryTask = nil; loading = false; notice = error.localizedDescription
                if !playingAboutIntro { loadingIntro.stop() }
                rebuild()
            }
        }
        rebuild()
    }

    private func stopMenuPreviews() {
        playingAboutIntro = false
        loadingIntro.stop()
        let previous = previewTask
        previous?.cancel(); previewTask = nil
        let covers = browser.stopArtworkLoading()
        let draining = previewDrain
        previewDrain = Task {
            await draining?.value
            await previous?.value
            await covers?.value
        }
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        guard route == .levels, game == nil else { return }
        moveLevel(gesture.direction == .left ? 1 : -1)
    }
    func goBack() {
        guard game == nil, !deskClockBlocksInput else { return }
        if searchField.isFirstResponder { searchField.resignFirstResponder(); rebuild(); return }
        if browserShown { handle("back") } else { canvas.goBack() }
    }
    #if os(iOS)
    @objc private func edgeBack(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard gesture.state == .ended, game == nil, !globalNavigation.isHidden,
              gesture.translation(in: view).x > 60 || gesture.velocity(in: view).x > 500 else { return }
        goBack()
    }
    #endif
    private func moveLevel(_ offset: Int) {
        guard let library else { return }
        let levels = previewBrowseLevels
        guard library.levels.indices.contains(selectedIndex) else { return }
        let rank = library.levels[selectedIndex].rank
        let peers = library is MobileJourneyLibrary ? levels : levels.filter { $0.rank == rank }
        guard let current = peers.firstIndex(where: { $0.index == selectedIndex }),
              peers.indices.contains(current + offset) else { return }
        selectLevel(peers[current + offset].index)
    }
    private func moveRank(_ offset: Int) {
        guard let library, library.levels.indices.contains(selectedIndex) else { return }
        let levels = previewBrowseLevels
        var ranks: [String] = []
        for level in levels where !ranks.contains(level.rank) { ranks.append(level.rank) }
        guard let current = ranks.firstIndex(of: library.levels[selectedIndex].rank) else { return }
        let next = (current + offset + ranks.count) % ranks.count
        if let level = levels.first(where: { $0.rank == ranks[next] }) { selectLevel(level.index) }
    }
    func canSelectJourneyLevel(_ index: Int) -> Bool {
        if let run = activeRun, isStarterPlaylistRun(run) { return index == run.position }
        guard library is MobileJourneyLibrary, let run = learning.run else { return true }
        if run.source == .easyPuzzles { return index == run.currentIndex }
        return index <= run.currentIndex || mobileSettings.classic.unlockAllClassicLevels
    }
    func selectLevel(_ index: Int) {
        guard game == nil, !preparingLevel, libraryTask == nil, let library,
              library.levels.indices.contains(index), canSelectJourneyLevel(index) else { return }
        let previous = previewTask, draining = previewDrain
        previous?.cancel(); previewTask = nil
        previewDrain = Task {
            await draining?.value
            await previous?.value
        }
        let generation = UUID(); previewGeneration = generation
        selectedPreview = nil; loading = false
        if let journey = library as? MobileJourneyLibrary {
            guard journey.entries.indices.contains(index), requireJourneySource(journey.entries[index]) else { return }
        }
        selectedIndex = index
        guard let previewLoader else { rebuild(); return }
        notice = ""; loading = true; rebuild()
        previewTask = Task {
            do {
                let preview = try await previewLoader.load(index, settings: mobileSettings.classic)
                guard !Task.isCancelled, previewGeneration == generation, route == .levels else { return }
                selectedIndex = index; selectedPreview = preview; loading = false
                rebuild()
            } catch {
                guard !Task.isCancelled, previewGeneration == generation else { return }
                selectedPreview = nil; loading = false; notice = error.localizedDescription
                rebuild()
            }
        }
    }
    private func reloadLibrary() {
        homeBackdropTask?.cancel(); homeBackdropTask = nil; homeBackdropKey = nil
        let store = store
        let directory = GameResources.resourceURL?.appendingPathComponent("BetaGameData", isDirectory: true)
        openLibrary(duringWelcome: true, { try store?.loadLibrary(bundledDirectory: directory) }) { [self] loaded in
            library = loaded
            if let classic = loaded as? ClassicMobileLibrary {
                let directory = classic.directory
                previewLoader = MobileMenuPreviewLoader { try ClassicMobileLibrary(directory: directory) }
            }
            selectedIndex = 0; selectedPreview = nil
            rebuild(); loadCheckpoint()
        }
    }
    private func openLemmings2(at requestedIndex: Int? = nil,
                               checkpoint: MobileCheckpointEnvelope? = nil) {
        guard let store else { navigate(.data); return }
        let progressStorage = learningStorage
        do { try MobileCampaignProgress.reconcile(sharedCampaignProgress, storage: progressStorage) }
        catch { notice = error.localizedDescription; rebuild(); return }
        openLibrary({ try store.loadLemmings2Library(storage: progressStorage) }) { [self] opened in
            guard let loaded = opened as? Lemmings2MobileLibrary else { navigate(.data); return }
            if let checkpoint, let practice = try? Lemmings2PracticeMobileLibrary.restoring(checkpoint.levelIdentifier, source: loaded) {
                library = practice
                currentPack = nil; activeRun = nil; levelsBackRoute = .l2Practice
                selectedIndex = 0; selectedPreview = nil
                let directory = loaded.directory, choice = practice.choice, skills = practice.skills
                previewLoader = MobileMenuPreviewLoader {
                    try Lemmings2PracticeMobileLibrary(source: Lemmings2MobileLibrary(directory: directory, storage: progressStorage), choice: choice, skills: skills)
                }
                navigate(.levels); startLevel(0, checkpoint: checkpoint)
                return
            }
            library = loaded
            currentPack = nil
            activeRun = nil
            levelsBackRoute = .home
            selectedIndex = requestedIndex ?? loaded.currentLevelIndex
            selectedPreview = nil
            browserShown = false
            let directory = loaded.directory
            previewLoader = MobileMenuPreviewLoader {
                try Lemmings2MobileLibrary(directory: directory, storage: progressStorage)
            }
            navigate(.levels)
            if let checkpoint {
                do { startLevel(try loaded.checkpointLevelIndex(for: checkpoint), checkpoint: checkpoint) }
                catch { notice = error.localizedDescription; rebuild() }
            } else {
                selectLevel(selectedIndex)
            }
        }
    }
    private func openLemmings3(at requestedIndex: Int? = nil,
                               checkpoint: MobileCheckpointEnvelope? = nil) {
        guard let store else { navigate(.data); return }
        let progressStorage = learningStorage
        do { try MobileCampaignProgress.reconcile(sharedCampaignProgress, storage: progressStorage) }
        catch { notice = error.localizedDescription; rebuild(); return }
        openLibrary({ try store.loadLemmings3Library(storage: progressStorage) }) { [self] opened in
            guard let loaded = opened as? Lemmings3MobileLibrary else { navigate(.data); return }
            library = loaded
            currentPack = nil
            activeRun = nil
            levelsBackRoute = .home
            selectedIndex = requestedIndex ?? loaded.currentLevelIndex
            selectedPreview = nil
            browserShown = false
            let directory = loaded.directory
            previewLoader = MobileMenuPreviewLoader {
                try Lemmings3MobileLibrary(directory: directory, storage: progressStorage)
            }
            navigate(.levels)
            if let checkpoint {
                do { startLevel(try loaded.checkpointLevelIndex(for: checkpoint), checkpoint: checkpoint) }
                catch { notice = error.localizedDescription; rebuild() }
            } else {
                selectLevel(selectedIndex)
            }
        }
    }
    func openNeoLemmix(at requestedIndex: Int? = nil, checkpoint: MobileCheckpointEnvelope? = nil,
                       starterRoot: URL? = nil, fanPackID: String? = nil, back: Route = .home, browseLessons: Bool = false) {
        guard let directory = starterRoot ?? neoLemmixDirectory ?? bundledNeoLemmixSource?.levelsRoot.deletingLastPathComponent() else {
            navigate(.data)
            return
        }
        let progressStorage = storage
        let introductionResources = starterRoot?.deletingLastPathComponent()
        let bundled = introductionResources == nil ? bundledNeoLemmixSource : nil
        openLibrary({
            if let introductionResources {
                return try NeoLemmixMobileLibrary(bundledIntroductionIn: introductionResources, storage: progressStorage)
            }
            return try NeoLemmixMobileLibrary(directory: directory, storage: progressStorage, bundled: bundled)
        }) { [self] opened in
            guard let loaded = opened as? NeoLemmixMobileLibrary else { navigate(.data); return }
            let restoredIndex = checkpoint.flatMap { saved in
                loaded.levels.indices.first { index in
                    guard let identifier = try? loaded.checkpointLevelIdentifier(at: index) else { return false }
                    return identifier == saved.levelIdentifier
                }
            }
            if checkpoint != nil, restoredIndex == nil {
                navigate(.home)
                notice = L10n.text("The saved NeoLemmix level is no longer available.")
                rebuild()
                return
            }
            library = loaded
            currentPack = nil
            activeRun = nil
            levelsBackRoute = .home
            introductionPack = loaded.introduction
            selectedIndex = restoredIndex ?? requestedIndex ?? loaded.currentLevelIndex
            selectedPreview = nil
            browserShown = false
            previewLoader = loaded.makePreviewLoader()
            if requestedIndex == nil, checkpoint == nil, starterRoot == nil {
                openLevelCatalogue(back: back, neoPackID: fanPackID)
                return
            }
            if starterRoot != nil, checkpoint == nil {
                let saved = pendingCheckpoint.flatMap { checkpointMatchesSession($0) ? $0 : nil }
                let wins = arcadeStore.records.clearedNeoLemmixLevels(profileID: hotSeat?.turn ?? profiles.activeID)
                let destination = browseLessons ? .browse : loaded.introductionDestination(wins: wins, checkpoint: saved)
                switch destination {
                case .resume(let index):
                    navigate(.levels)
                    startLevel(index, checkpoint: saved)
                case .play(let index):
                    if route != .firstPlayer { navigate(.levels) }
                    startLevel(index, checkpoint: nil)
                case .browse:
                    openLevelCatalogue(back: back, neoPackID: loaded.introduction?.pack.id)
                }
                return
            }
            navigate(.levels)
            if let checkpoint {
                startLevel(restoredIndex ?? checkpoint.levelIndex, checkpoint: checkpoint)
            } else {
                selectLevel(selectedIndex)
            }
        }
    }
    private func chooseGameData(for kind: MobileGameDataKind) {
        importingResources = false
        selectedImportKind = kind
        #if os(tvOS)
        MobileTVFileTransfer.importFiles(from: self, directory: true) { [weak self] url in self?.receiveGameData(url) }
        #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = self; picker.allowsMultipleSelection = false
        present(picker, animated: true)
        #endif
    }

    private func openSequelFanSource(_ source: URL) {
        #if os(tvOS)
        chooseSequelFanPack(source: source)
        #else
        UIApplication.shared.open(source)
        #endif
    }

    private func chooseSequelFanPack(source: URL? = nil) {
        guard !loading, game == nil else { return }
        #if os(tvOS)
        MobileTVFileTransfer.importFiles(from: self, directory: false, name: L10n.text("fan pack"),
                                        maximumBytes: Int64(SequelFanPack.maximumSourceBytes), maximumEntries: 1,
                                        sourcePage: source) { [weak self] source in
            self?.installSequelFanPack(source)
        }
        #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip, .folder, UTType(filenameExtension: "dat") ?? .data],
                                                     asCopy: false)
        sequelFanPicker = picker
        picker.delegate = self; picker.allowsMultipleSelection = false
        present(picker, animated: true)
        #endif
    }

    private func installSequelFanPack(_ source: URL) {
        loading = true
        rebuild()
        let scoped = source.startAccessingSecurityScopedResource()
        let packs = catalogue?.sequelStore ?? SequelFanPackStore.standard()
        Task {
            defer {
                if scoped { source.stopAccessingSecurityScopedResource() }
                #if os(tvOS)
                MobileTVFileTransfer.removeImportedFiles(source)
                #endif
            }
            let result = await Task.detached(priority: .userInitiated) {
                Result { try packs.install(from: source) }
            }.value
            loading = false
            switch result {
            case let .success(listing):
                let support = FileManager.default.urls(for: MobileStorage.localDirectory, in: .userDomainMask).first
                if catalogue?.sequelStore == nil {
                    catalogue = await MobileCatalogueLoader().load(resources: GameResources.resourceURL, support: support, sequelStore: packs)
                }
                notice = ""
                if let pack = catalogue?.pack(id: listing.id) { openPack(pack, back: .family(.fan)) }
                else { rebuild() }
            case let .failure(error):
                notice = error.localizedDescription
                rebuild()
            }
        }
    }

    private func chooseResourceData() {
        guard !loading, game == nil else { return }
        importingResources = true
        #if os(tvOS)
        MobileTVFileTransfer.importFiles(from: self, directory: true, name: L10n.text("owned resource folder"),
                                        maximumBytes: 8 * 1_024 * 1_024 * 1_024, maximumEntries: 50_000) { [weak self] source in
            self?.receiveGameData(source)
        }
        #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
        #endif
    }
    #if os(iOS) || os(visionOS)
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let source = urls.first else { return }
        if controller === sequelFanPicker { installSequelFanPack(source) }
        else { receiveGameData(source) }
    }
    #endif
    func receiveGameData(_ source: URL) {
        if importingResources { receiveResources(source); return }
        guard let store else { return }
        let kind = selectedImportKind
        loading = true; rebuild()
        let accessed = source.startAccessingSecurityScopedResource()
        Task {
            defer {
                if accessed { source.stopAccessingSecurityScopedResource() }
                #if os(tvOS)
                MobileTVFileTransfer.removeImportedFiles(source)
                #endif
            }
            let result = await Task.detached(priority: .userInitiated) {
                Result { try store.install(directory: source, for: kind) }
            }.value
            loading = false
            switch result {
            case .success:
                notice = ""
                offerSoundtracks(afterInstallationReturningTo: dataBackRoute)
                reloadLibrary()
            case let .failure(error): notice = error.localizedDescription; rebuild()
            }
        }
    }

    private func receiveResources(_ source: URL) {
        restoreResources { library in
            let accessed = source.startAccessingSecurityScopedResource()
            defer {
                if accessed { source.stopAccessingSecurityScopedResource() }
                #if os(tvOS)
                MobileTVFileTransfer.removeImportedFiles(source)
                #endif
            }
            return try await Task.detached(priority: .userInitiated) {
                try library.install(directory: source)
            }.value
        }
    }

    private func beginGameAssetDownload() {
        guard assetAcquisition.canDownload, !restoringResources, game == nil, MobileResourceAccess.library != nil else { return }
        gameAssetProgress = .connecting
        restoreResources { [weak self] library in
            try await GameAssetPack.shared.downloadAndInstall(isForeground: {
                UIApplication.shared.applicationState == .active
            }, progress: { [weak self] phase in
                guard let self, self.restoringResources, self.gameAssetProgress != phase else { return }
                self.gameAssetProgress = phase
                if phase == .installing { self.startResourceImportIntro() }
                self.rebuild()
            }) { try library.install(directory: $0) }
        }
    }

    private func startResourceImportIntro() {
        guard isImportingGameAssets || (restoringResources && gameAssetProgress == nil),
              let startedAt = gameAssetImportStartedAt ?? resourceImportStartedAt else { return }
        startMenuLoadingIntro(startedAt: startedAt) { [weak self] in
            guard let self else { return false }
            return self.restoringResources && (self.isImportingGameAssets || self.gameAssetProgress == nil)
        }
    }

    func playAboutIntro(_ play: Bool) {
        guard route == .about, playingAboutIntro != play else { return }
        playingAboutIntro = play
        if play {
            startMenuLoadingIntro(preview: true) { [weak self] in self?.playingAboutIntro == true }
        } else {
            loadingIntro.stop()
        }
        scrollView.setContentOffset(.zero, animated: false)
        rebuild()
        view.layoutIfNeeded()
        canvas.focusAction(play ? "navigation.back" : "aboutCracktro")
    }

    private func startMenuLoadingIntro(startedAt: DispatchTime = .now(), preview: Bool = false,
                                       isLoading: @escaping @MainActor () -> Bool) {
        loadingIntro.start(in: view, configuration: configuration, message: "", behind: preview ? nil : scrollView,
                           startedAt: startedAt, immediate: preview,
                           settings: { [weak self] in self?.mobileSettings ?? MobileSettings.current(from: .standard) },
                           musicChanged: { [weak self] in self?.syncMenuMusic() },
                           presentationChanged: { [weak self] _ in
                               self?.refreshHomeBackdrop()
                               self?.view.setNeedsLayout()
                           },
                           isVisible: { [weak self] in self?.viewIsVisible == true && self?.deskClockShown == false },
                           isLoading: isLoading)
    }

    private func startLevelLoadingIntro(generation: UUID, profileID: String, startedAt: DispatchTime) {
        let previous = game
        let host = previous?.view ?? view!
        let foreground: UIView = previous?.overlay ?? scrollView
        let overlayColour = previous?.overlay.backgroundColor
        let overlayOpaque = previous?.overlay.isOpaque ?? true
        let canvasColour = previous?.overlayCanvas.backgroundColor
        let canvasOpaque = previous?.overlayCanvas.isOpaque ?? true
        let usesBackdrop = previous?.overlayCanvas.usesMenuBackdrop ?? false
        loadingIntro.start(in: host, configuration: configuration, message: "", behind: foreground, startedAt: startedAt,
                           settings: { MobileSettings.load(from: .standard, profileID: profileID) },
                           musicChanged: { [weak self] in self?.syncMenuMusic() },
                           presentationChanged: { [weak self, weak previous] shown in
            guard let self else { return }
            if let previous, self.game === previous {
                if shown {
                    previous.resetTransition()
                    previous.pauseForPlanning()
                    previous.showCustomOverlay(title: L10n.text("Loading..."), details: [],
                        actions: [(L10n.text("BACK"), { [weak self] in self?.cancelLevelPreparation(generation: generation) })])
                    previous.overlay.backgroundColor = .clear
                    previous.overlay.isOpaque = false
                    previous.overlayCanvas.backgroundColor = .clear
                    previous.overlayCanvas.isOpaque = false
                    previous.overlayCanvas.usesMenuBackdrop = true
                } else {
                    previous.overlay.backgroundColor = overlayColour
                    previous.overlay.isOpaque = overlayOpaque
                    previous.overlayCanvas.backgroundColor = canvasColour
                    previous.overlayCanvas.isOpaque = canvasOpaque
                    previous.overlayCanvas.usesMenuBackdrop = usesBackdrop
                }
                previous.view.setNeedsLayout()
            }
            self.refreshHomeBackdrop()
            self.view.setNeedsLayout()
        }, isVisible: { [weak self] in self?.viewIsVisible == true && self?.deskClockShown == false }) { [weak self] in
            self?.preparingLevel == true && self?.previewGeneration == generation
        }
    }

    private func restoreResources(
        _ install: @escaping @MainActor (OwnedResourceLibrary) async throws -> OwnedResourceLibrary.Installation
    ) {
        guard !restoringResources, game == nil, let resources = MobileResourceAccess.library else { return }
        restoringResources = true
        resourceImportStartedAt = .now()
        libraryTask?.cancel(); libraryTask = nil; libraryGeneration = UUID()
        stopMenuPreviews(); previewGeneration = UUID()
        homeBackdropTask?.cancel(); homeBackdropTask = nil; homeBackdropKey = nil
        #if os(tvOS)
        topShelfTask?.cancel(); topShelfTask = nil
        #endif
        fanCountsTask?.cancel(); fanCountsTask = nil; fanCountGeneration = UUID()
        shuffleTask?.cancel(); shuffleTask = nil
        learningTask?.cancel(); learningTask = nil
        loading = true
        rebuild()
        startResourceImportIntro()
        resourceTask = Task {
            defer { resourceTask = nil; resourceImportStartedAt = nil }
            do {
                let installed = try await install(resources)
                try GameResources.activate(bundleURL: installed.bundleURL, forceReload: true)
                if GameArtworkResources.originalInterfaceAvailable {
                    if mobileSettings.soundtrack == "Lix" {
                        MobileMusic.shared.soundtrack = "Original"
                    }
                }
                MobileLixArtwork.activate()
                MobileWidgetResources.publish()
                let support = try? FileManager.default.url(for: MobileStorage.localDirectory, in: .userDomainMask,
                                                           appropriateFor: nil, create: false)
                catalogue = await MobileCatalogueLoader().load(resources: GameResources.resourceURL, support: support,
                sequelStore: .standard())
                loadingIntro.stop(restoreMenuMusic: false)
                library = nil; currentPack = nil; activeRun = nil
                previewLoader = nil; selectedPreview = nil; selectedIndex = 0
                preparingLevel = false; loading = false; restoringResources = false
                gameAssetProgress = nil
                notice = ""
                let returnRoute = gameAssetInstalledRoute ?? .home
                gameAssetReturnRoute = nil; gameAssetInstalledRoute = nil
                offerSoundtracks(afterInstallationReturningTo: returnRoute)
                reloadLibrary()
                updateRestoredAppIcon()
            } catch {
                loadingIntro.stop(restoreMenuMusic: false)
                restoringResources = false; loading = false
                gameAssetProgress = nil
                notice = Task.isCancelled ? "" : error.localizedDescription
                rebuild()
            }
        }
    }
    func loadCheckpoint() {
        pendingCheckpoint = nil
        guard let checkpointStore else { return }
        let owner = profiles.activeID, scope = hotSeat?.scope
        Task {
            do {
                let checkpoint = try await checkpointStore.load(owner: owner, scope: scope)
                guard profiles.activeID == owner, hotSeat?.scope == scope else { return }
                pendingCheckpoint = checkpoint; rebuild()
            }
            catch {
                guard profiles.activeID == owner, hotSeat?.scope == scope else { return }
                pendingCheckpoint = nil; notice = error.localizedDescription; rebuild()
            }
        }
    }
    func resumeSavedRun() {
        guard let checkpoint = pendingCheckpoint, checkpointMatchesSession(checkpoint) else { return }
        if checkpointResumesLearningRun(checkpoint) {
            openLearningRun(checkpoint: checkpoint); return
        }
        if let run = playlists.run, Lemmings2ShortPlayMobileLibrary.matches(run.entries),
           checkpoint.matchesJourney(runID: run.id, position: run.position, levelIdentifier: checkpoint.levelIdentifier) {
            openTribesShortRun(run, back: .collections, position: run.position, checkpoint: checkpoint, startImmediately: true)
            return
        }
        if let run = playlists.run, let catalogue {
            let queue = MobileListLibrary(entries: run.entries, name: run.name, catalogue: catalogue, lazy: true)
            if checkpoint.matchesJourney(runID: run.id, position: run.position,
                levelIdentifier: try? queue.checkpointLevelIdentifier(at: run.position)) {
                openList(run.entries, name: run.name, back: .collections, run: run, position: run.position,
                         checkpoint: checkpoint, startImmediately: true)
                return
            }
        }
        if checkpoint.levelIdentifier.hasPrefix("sequel-fan/") {
            if let pack = catalogue?.pack(forLevelIdentifier: checkpoint.levelIdentifier) {
                openPack(pack, back: .family(.fan), checkpoint: checkpoint)
            } else { notice = L10n.text("Import this fan pack to resume."); rebuild() }
            return
        }
        if checkpoint.engine == "lemmings2" {
            openLemmings2(at: checkpoint.levelIndex, checkpoint: checkpoint)
            return
        }
        if checkpoint.engine == "lemmings3" {
            openLemmings3(at: checkpoint.levelIndex, checkpoint: checkpoint)
            return
        }
        if checkpoint.engine == "neolemmix" {
            openNeoLemmix(at: checkpoint.levelIndex, checkpoint: checkpoint)
            return
        }
        activeRun = nil
        if let catalogue, let pack = catalogue.pack(forLevelIdentifier: checkpoint.levelIdentifier) {
            openPack(pack, back: .home, checkpoint: checkpoint)
            return
        }
        startLevel(checkpoint.levelIndex, checkpoint: checkpoint)
    }

    /// Browsing a saved attempt leaves its checkpoint, player and turn unchanged.
    func browseSavedRun() {
        guard let checkpoint = pendingCheckpoint, checkpointMatchesSession(checkpoint) else {
            if let run = playlists.run {
                openList(run.entries, name: run.name, back: .home, run: run, position: run.position)
            }
            return
        }
        if checkpointResumesLearningRun(checkpoint) { openLearningRun(); return }
        if checkpoint.levelIdentifier.hasPrefix("sequel-fan/") {
            if let pack = catalogue?.pack(forLevelIdentifier: checkpoint.levelIdentifier) {
                openPack(pack, back: .family(.fan), browse: checkpoint.levelIndex)
            } else { notice = L10n.text("Import this fan pack to resume."); rebuild() }
            return
        }
        switch checkpoint.engine {
        case "lemmings2": openLemmings2(at: checkpoint.levelIndex)
        case "lemmings3": openLemmings3(at: checkpoint.levelIndex)
        case "neolemmix": openNeoLemmix(at: checkpoint.levelIndex)
        default:
            if let run = playlists.run, let catalogue {
                let queue = MobileListLibrary(entries: run.entries, name: run.name, catalogue: catalogue, lazy: true)
                if checkpoint.matchesJourney(runID: run.id, position: run.position,
                    levelIdentifier: try? queue.checkpointLevelIdentifier(at: run.position)) {
                    openList(run.entries, name: run.name, back: .home, run: run, position: run.position)
                    return
                }
            }
            if let pack = catalogue?.pack(forLevelIdentifier: checkpoint.levelIdentifier) {
                openPack(pack, back: .home, browse: checkpoint.levelIndex)
            }
        }
    }
    private func previewCheckpoint(_ index: Int) -> MobileCheckpointEnvelope? {
        guard let saved = pendingCheckpoint, checkpointMatchesSession(saved), let library,
              library.levels.indices.contains(index) else { return nil }
        let runID = library is MobileJourneyLibrary ? learning.run?.id : activeRun?.id
        let context = MobileCheckpointEnvelope.JourneyContext(runID: runID, position: runID == nil ? nil : index)
        guard saved.matchesPreview(levelIdentifier: try? library.checkpointLevelIdentifier(at: index), journey: context) else { return nil }
        return saved
    }

    private func previewPlayTitle(_ index: Int) -> String {
        previewCheckpoint(index) == nil ? L10n.text("Play") : L10n.text("Resume")
    }

    private func previewRecordPack(_ index: Int, in library: any MobileGameLibrary) -> String {
        if let list = library as? MobileListLibrary {
            return list.levelKey(at: index).split(separator: "|", maxSplits: 1).first.map(String.init) ?? library.displayName
        }
        if let journey = library as? MobileJourneyLibrary, journey.entries.indices.contains(index) {
            let identity = journey.entries[index].identity
            if identity.engine == .classic {
                if identity.packID.hasPrefix("fan:") { return String(identity.packID.dropFirst(4)) }
                return "release/" + String(identity.packID.split(separator: "-").first ?? "")
            }
            return identity.packID
        }
        return currentPack?.id ?? library.displayName
    }

    private func previewPersonalProgress(_ index: Int) -> LevelPersonalProgress? {
        guard index == selectedIndex, let library, library.levels.indices.contains(index) else { return nil }
        let owner = hotSeat?.turn ?? profiles.activeID
        var progress: LevelPersonalProgress?
        if let record = selectedPreview?.record, record.levelIdentifier.hasPrefix("fan/") {
            let parts = record.levelIdentifier.split(separator: "/", maxSplits: 3).map(String.init)
            if parts.count == 4 {
                let archiveName: String?
                if let pack = catalogue?.pack(id: parts[1]), case let .fan(file) = pack.source {
                    archiveName = file.lastPathComponent
                } else { archiveName = nil }
                progress = arcadeStore.records.personalProgress(profileID: owner) {
                    FanProgressAddress.classic($0, catalogueID: parts[1], archiveName: archiveName,
                        entryKey: parts[3], archiveRevisionPrefix: parts[2])
                }
                if progress == .notPlayed, let selected = selectedPreviewConditions, selected.gameID != "fan",
                   arcadeStore.records.personalProgress(profileID: owner, matchingLevel: {
                       $0.gameID == selected.gameID && $0.packID == selected.packID && $0.levelID == selected.levelID
                   }) != .notPlayed {
                    // An older canonical record cannot identify which copy was played.
                    progress = nil
                }
            }
        } else if let fan = library as? SequelFanMobileLibrary, fan.levels.indices.contains(index) {
            let address = fan.progressAddresses[index]
            progress = arcadeStore.records.personalProgress(profileID: owner, matchingLevel: address.matches)
        } else if let selected = selectedPreviewConditions {
            progress = arcadeStore.records.personalProgress(profileID: owner) {
                $0.gameID == selected.gameID && $0.packID == selected.packID && $0.levelID == selected.levelID
            }
        }
        if progress == .finished { return .finished }
        if cataloguePersonalCleared.contains(index) { return .finished }
        if previewCheckpoint(index)?.belongsToPersonalProgress(profileID: owner, scope: hotSeat?.scope) == true {
            return .attempted
        }
        return progress
    }

    private func playLevelPreview(_ index: Int) {
        guard route == .levels, !loading, index == selectedIndex, selectedPreview != nil else { return }
        startLevel(index, checkpoint: previewCheckpoint(index))
    }

    private func openLevelDetails() {
        guard route == .levels, !preparingLevel, let library, let previewLoader,
              library.levels.indices.contains(selectedIndex) else { return }
        let index = selectedIndex
        let owner = hotSeat?.turn ?? profiles.activeID
        previewRecordLevel = nil
        navigate(.levelDetails)
        let generation = UUID(); previewGeneration = generation
        loading = true
        rebuild()
        startMenuLoadingIntro { [weak self] in
            self?.loading == true && self?.route == .levelDetails && self?.previewGeneration == generation
        }
        previewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let prepared = try await previewLoader.prepare(index, settings: mobileSettings.classic, forPreview: true)
                guard !Task.isCancelled, previewGeneration == generation,
                      route == .levelDetails, owner == (hotSeat?.turn ?? profiles.activeID) else { return }
                previewRecordLevel = mobileArcadeLevel(session: prepared.content.session, summary: prepared.content.summary,
                    pack: favouriteIdentity(index)?.pack ?? library.displayName)
            } catch {
                guard !Task.isCancelled, previewGeneration == generation, route == .levelDetails else { return }
                notice = error.localizedDescription
            }
            loading = false
            loadingIntro.stop()
            rebuild()
        }
    }

    func startLevel(_ index: Int, checkpoint: MobileCheckpointEnvelope?, restoringMatchingCheckpoint: Bool = false,
                    advancingStarterRun: Bool = false) {
        guard !preparingLevel, libraryTask == nil, let library, let checkpointStore else { return }
        guard canSelectJourneyLevel(index) || (advancingStarterRun && activeRun.map { index == $0.position + 1 } == true) else { return }
        guard let previewLoader else { return }
        let playerSettings = MobileSettings.load(from: .standard, profileID: checkpoint?.owner ?? settingsProfileID)
        let settings = playerSettings.classic
        stopMenuPreviews()
        let cancelledPreviews = previewDrain
        let generation = UUID(); previewGeneration = generation
        #if os(iOS) || os(visionOS)
        dismissDeskClock()
        #endif
        if selectedIndex != index { selectedPreview = nil }
        selectedIndex = index
        let startedAt = DispatchTime.now()
        notice = ""; preparingLevel = true; loading = true; rebuild()
        startLevelLoadingIntro(generation: generation, profileID: checkpoint?.owner ?? settingsProfileID, startedAt: startedAt)
        let menuTasks = [fanCountsTask, shuffleTask, learningTask].compactMap { $0 }
        menuTasks.forEach { $0.cancel() }
        fanCountGeneration = UUID(); fanCountsTask = nil
        shuffleTask = nil; shuffleScanning = false
        learningTask = nil; learningPreparing = false
        previewTask = Task {
            do {
                await cancelledPreviews?.value
                for task in menuTasks { await task.value }
                try Task.checkCancellation()
                let prepared = try await previewLoader.prepare(index, settings: settings,
                    checkpoint: checkpoint, allowUnrelatedCheckpoint: restoringMatchingCheckpoint)
                guard !Task.isCancelled, previewGeneration == generation else { return }
                loadingIntro.stop(restoreMenuMusic: false)
                loading = false; preparingLevel = false
                let matching = restoringMatchingCheckpoint && checkpoint?.levelIdentifier != prepared.content.session.levelIdentifier
                    ? nil : checkpoint
                if library is MobileJourneyLibrary {
                    var saved = learning
                    try saved.select(index)
                    try saveLearningState(saved)
                }
                presentPreparedLevel(index, checkpoint: matching, library: library,
                                     checkpointStore: checkpointStore, content: prepared.content)
            } catch {
                guard !Task.isCancelled, previewGeneration == generation else { return }
                loadingIntro.stop(restoreMenuMusic: false)
                loading = false; preparingLevel = false
                if advancingStarterRun, let position = activeRun?.position { selectedIndex = position }
                if let game { game.showPreparationError(error.localizedDescription) }
                else { notice = error.localizedDescription; rebuild() }
            }
        }
    }
    private func cancelLevelPreparation(generation: UUID) {
        guard preparingLevel, previewGeneration == generation else { return }
        stopMenuPreviews()
        previewGeneration = UUID()
        loading = false; preparingLevel = false
        // A result's Next action may already have advanced the saved run. Return to the
        // library instead of making that result actionable a second time.
        if let game, let exit = game.onExit { exit(.library) }
        else { rebuild() }
    }

    private func presentPreparedLevel(_ index: Int, checkpoint: MobileCheckpointEnvelope?, library: any MobileGameLibrary,
                                      checkpointStore: MobileCheckpointStore, content: MobileLevelContent) {
        do {
            if let checkpoint {
                guard checkpoint.engine == content.session.engineIdentifier,
                      checkpoint.engineFingerprint == content.session.engineFingerprint,
                      checkpoint.levelIdentifier == content.session.levelIdentifier,
                      checkpoint.levelFingerprint == content.session.levelFingerprint else { throw MobileSessionError.changedLevel }
                // A shared run resumes only in its own session, with the player who started it.
                guard checkpointMatchesSession(checkpoint) else { throw MobileSessionError.changedLevel }
                if let owner = checkpoint.owner, hotSeat?.players.contains(owner) == true {
                    guard handOver(to: owner) else {
                        if let game { game.showPreparationError(notice) }
                        else { rebuild() }
                        return
                    }
                }
            }
            guard levelStarted(index) else {
                if let game { game.showPreparationError(notice) }
                else { rebuild() }
                return
            }
            // Playlist and shuffle results do not advance campaign or pack progress.
            let inLearning = library is MobileJourneyLibrary
            let inRun = activeRun != nil || inLearning
            let learningRun = inLearning ? learning.run : nil
            let next = MobileGameViewController(summary: content.summary, session: content.session,
                                               checkpointStore: checkpointStore, restoredCheckpoint: checkpoint,
                                               turn: currentTurn(), settingsProfileID: checkpoint?.owner ?? settingsProfileID)
            #if os(visionOS)
            next.makeSpatialPlayfield = makeSpatialPlayfield
            #endif
            if !inLearning {
                let catalogue = library is NeoLemmixMobileLibrary || library is SequelFanMobileLibrary
                    || library is ClassicFanMobileLibrary
                next.winDestination = MobileLevelDestinations(library).following(index,
                    terminal: catalogue ? .chooseLevel : (cameFromPlay ? .browseGames : .home))
            }
            if inLearning, let run = learning.run {
                next.journeyContext = .init(runID: run.id, position: index)
            } else if let run = activeRun {
                next.journeyContext = .init(runID: run.id, position: index)
            }
            let journeyMusic = inLearning && self.learning.run?.pool.id.hasPrefix("learning-") == true
            var sourceTitles = library.levels.map(\.title)
            if let queue = library as? MobileJourneyLibrary, let origin = try? queue.origin(of: index) { sourceTitles = origin.library.levels.map(\.title) }
            else if let queue = library as? MobileFavouritesLibrary, let origin = queue.origin(of: index),
                    let pack = catalogue?.pack(id: origin.pack), let source = try? catalogue?.library(for: pack) { sourceTitles = source.levels.map(\.title) }
            let fullJourney = self.bundledJourney
            let fullPosition = journeyMusic ? (library as? MobileJourneyLibrary).flatMap { queue in
                fullJourney?.lessons.firstIndex { $0.entry.identity == queue.entries[index].identity }
            } : nil
            next.musicContext = MobileMusicContext(scorePosition: fullPosition, titles: journeyMusic ? (fullJourney?.lessons.map { $0.entry.levelNameSnapshot } ?? sourceTitles) : sourceTitles,
                isFan: content.session.levelIdentifier.hasPrefix("fan/"), isLearningJourney: journeyMusic)
            let isEasy = learningRun?.source == .easyPuzzles
            let isJourneyBreak = learningRun.map(EasyPuzzleCatalogue.isJourneyBreak) ?? false
            next.canDefer = inLearning && !isEasy
            var preparedBreak: LevelPlaylistEntry?
            if let run = learningRun, run.source == .playlist(LearningJourney.playlistID) {
                next.onJourneyBreak = { [weak self, weak next] in
                    guard let self, let next else { return }
                    self.prepareJourneyBreak(from: next, runID: run.id) { [weak next] entry in
                        preparedBreak = entry
                        next?.leaveForJourneyBreak()
                    }
                }
            }
            next.isEasyPuzzle = isEasy
            next.isJourneyBreak = isJourneyBreak
            if isEasy && !isJourneyBreak {
                next.canContinueEasyPuzzles = { [weak self] in
                    guard let self, let run = learning.run else { return false }
                    return EasyPuzzleCatalogue.canContinue(run, wins: learning.progress.completed)
                }
            }
            next.soloOwnerID = profiles.activeID
            let attemptID = checkpoint?.runID ?? next.recordRunID
            let ownerID = checkpoint?.owner ?? hotSeat?.turn ?? profiles.activeID
            next.previouslyPlayed = arcadeStore.records.runs.contains { $0.profileID == ownerID }
            let recordLevel = mobileArcadeLevel(session: content.session, summary: content.summary,
                pack: favouriteIdentity(index)?.pack ?? library.displayName)
            if checkpoint != nil, let use = checkpoint?.extraSkillUse
                ?? arcadeStore.records.extraSkillUse(attemptID: attemptID, profileID: ownerID) {
                guard use.attemptID == attemptID, use.originalConditions == recordLevel.conditions,
                      content.session.retainExtraSkillUse(use.skill),
                      arcadeStore.recoverExtraSkillUse(use, profileID: ownerID) else {
                    throw MobileSessionError.invalidCheckpoint
                }
            }
            var skipRollback: (() throws -> Void)?
            var skippedJourneyAdvance: Bool?
            if !isEasy && (inLearning || (!inRun && library.canSkipLevel(at: index))) {
                next.onSkipBalance = { [weak self] in
                    guard let self, !self.arcadeStore.records.hasSkipped(recordLevel, profileID: ownerID),
                          self.arcadeStore.profilesAreWritable, self.arcadeStore.storageError == nil else { return 0 }
                    return self.arcadeStore.records.levelSkips(profileID: ownerID).available
                }
                next.onSkipLevel = { [weak self] in
                    guard let self, self.arcadeStore.spendLevelSkip(on: recordLevel, profileID: ownerID) else { return false }
                    do {
                        if inLearning {
                            let previous = self.learning
                            skipRollback = { [weak self] in try self?.saveLearningState(previous) }
                            var saved = previous
                            saved.record(won: false)
                            let advanced = saved.advance()
                            try self.saveLearningState(saved)
                            skippedJourneyAdvance = advanced
                        } else { skipRollback = try library.prepareLevelSkip(at: index) }
                        return true
                    } catch {
                        try? skipRollback?()
                        skipRollback = nil; skippedJourneyAdvance = nil
                        _ = self.arcadeStore.returnLevelSkip(on: recordLevel, profileID: ownerID)
                        self.notice = error.localizedDescription
                        return false
                    }
                }
                next.onRefundSkip = { [weak self] in
                    guard let self else { return false }
                    do {
                        try skipRollback?()
                        guard self.arcadeStore.returnLevelSkip(on: recordLevel, profileID: ownerID) else { return false }
                        skipRollback = nil; skippedJourneyAdvance = nil
                        return true
                    } catch { self.notice = error.localizedDescription; return false }
                }
            }
            if checkpoint == nil {
                guard arcadeStore.beginAttempt(id: attemptID, profileID: ownerID, level: recordLevel,
                                               previousID: game?.recordRunID) else {
                    throw NSError(domain: "MobileRecords", code: 1, userInfo: [NSLocalizedDescriptionKey:
                        arcadeStore.storageError ?? L10n.text("The attempt was not saved.")])
                }
            }
            next.onExtraSkillBalance = { [weak self] in
                guard let self, self.arcadeStore.records.extraSkillSpent(attemptID: attemptID, profileID: ownerID) == nil else { return 0 }
                return self.arcadeStore.records.extraSkills(profileID: ownerID).available
            }
            next.onExtraSkillUse = { [weak self] in
                self?.arcadeStore.records.extraSkillUse(attemptID: attemptID, profileID: ownerID)
            }
            next.onSpendExtraSkill = { [weak self, weak session = content.session] choice in
                guard let self, let session, let conditions = recordLevel.conditions else { return false }
                return self.arcadeStore.spendExtraSkill(attemptID: attemptID, profileID: ownerID,
                    skill: choice.skillID, conditions: conditions, existingLevelSkills: session.existingLevelSkills)
            }
            AnonymousTelemetry.shared.start(recordLevel, hotSeat: hotSeat != nil, attemptID: attemptID)
            let ghostSeat = hotSeat
            if let ghostSeat, let initial = content.session.actionReplayInitial {
                content.session.hotSeatGhosts = arcadeStore.hotSeatGhosts(initial: initial, level: recordLevel,
                    playerID: ownerID, sessionID: ghostSeat.id, players: ghostSeat.players)
                content.session.hotSeatGhosts?.hidden = !arcadeStore.hotSeatGhostsVisible
            }
            next.onHotSeatGhostsVisible = { [weak self] in self?.arcadeStore.hotSeatGhostsVisible = $0 }
            next.onRecordCompletion = { [weak self, weak session = content.session] snapshot in
                guard let self, let session else { return ([], L10n.text("Records are not available.")) }
                if snapshot.didWin {
                    if let fan = library as? SequelFanMobileLibrary, !inRun {
                        do { try fan.record(session, at: index) }
                        catch { return ([], error.localizedDescription) }
                    }
                    let origin: (ClassicFanMobileLibrary, Int)?
                    if let fan = library as? ClassicFanMobileLibrary { origin = (fan, index) }
                    else if let list = library as? MobileFavouritesLibrary, let source = list.resolvedOrigin(of: index),
                            let fan = source.library as? ClassicFanMobileLibrary { origin = (fan, source.index) }
                    else if let journey = library as? MobileJourneyLibrary, let source = try? journey.origin(of: index),
                            let fan = source.library as? ClassicFanMobileLibrary { origin = (fan, source.index) }
                    else { origin = nil }
                    if let (fan, level) = origin, fan.entries.indices.contains(level) {
                        GameProgressPreferences.saveFanLevel(pack: fan.pack.url, label: fan.entries[level].label,
                            profileID: ownerID, sessionID: ghostSeat?.id)
                    }
                }
                if let sequence = library as? Lemmings2ShortPlayMobileLibrary, let run = self.activeRun {
                    do {
                        guard let bridge = self.collectionsBridge else { throw MobileSessionError.invalidCheckpoint }
                        _ = try sequence.record(session) { progress in
                            try bridge.store.setL2Progress(progress, key: Lemmings2ShortPlayMobileLibrary.progressKey, runID: run.id)
                        }
                    } catch { return ([], error.localizedDescription) }
                }
                if inLearning {
                    do { try self.recordLearningResult(snapshot) }
                    catch { return ([], error.localizedDescription) }
                }
                let conditions = self.arcadeStore.records.extraSkillUse(attemptID: attemptID, profileID: ownerID)?.conditions
                    ?? self.arcadeStore.records.trolley.starts.first {
                    $0.id == attemptID && $0.profileID == ownerID
                }?.conditions ?? recordLevel.conditions
                let completedLevel = ArcadeLevel(id: recordLevel.id, title: recordLevel.title,
                    game: recordLevel.game, rules: recordLevel.rules, total: recordLevel.total,
                    required: recordLevel.required, conditions: conditions)
                let run = MobileGameResult.capture(id: attemptID, profileID: ownerID,
                    level: completedLevel, session: session)
                return self.recordMobileCompletion(run, session: session, hotSeat: ghostSeat)
            }
            if ["lemmings2", "lemmings3"].contains(content.session.engineIdentifier),
               let directory = store?.resolvedDataDirectory(for: content.session.engineIdentifier == "lemmings2" ? .lemmings2 : .lemmings3) {
                let engine = content.session.engineIdentifier
                next.onOriginalMovies = { [weak next] in
                    guard let next else { return }
                    next.pausePlay(showControls: true)
                    next.present(MobileOriginalMediaController(engine: engine, directory: directory), animated: false)
                }
            }
            bindResultProgress(to: next, ownerID: ownerID, ghostSeat: ghostSeat)
            next.onResultAchievements = { [weak self] in self?.mobileResultAchievements(runID: attemptID) ?? [] }
            next.onResultRecord = { [weak self] in
                guard let self, let run = arcadeStore.records.runs.last(where: { $0.id == attemptID }) else { return nil }
                return contextualRecordPage(level: run.level, owner: ownerID, assisted: run.assisted,
                    source: content.summary.sourceLabel)
            }
            next.onResultAwards = { [weak self] in self?.mobileResultAwards(runID: attemptID) ?? (0, false) }
            next.onResultRewards = { [weak self] in self?.mobileResultRewards(runID: attemptID) ?? [] }
            next.onOpenResultDetails = { [weak self] in
                guard let self else { return }
                let conditions = arcadeStore.records.runs.last { $0.id == attemptID }?.level.conditions ?? recordLevel.conditions
                let community = mobileRankings.community
                if community.levelConditions != conditions { community.refreshLevel(conditions: conditions) }
            }
            next.onLevelLeaderboard = { [weak self] in self?.mobileLevelLeaderboard() }
            next.onLevelLeaderboardMetric = { [weak self] in
                guard let community = self?.mobileRankings.community else { return }
                community.refreshLevel(conditions: community.levelConditions, category: community.levelCategory.next())
            }
            mobileRankings.community.onLevelChange = { [weak next] in next?.refreshLevelLeaderboard() }
            next.onHandover = { [weak self] player in self?.handOver(to: player) ?? false }
            next.onCompleted = { [weak self, weak next] snapshot in
                guard let self else { return }
                self.firstPlay.recordResult()
                if inLearning {
                    if snapshot.didWin, !isEasy, let learningRun {
                        var preview = self.learning
                        if !preview.advance(excluding: self.easyPuzzleExclusions(for: learningRun)) {
                            next?.winDestination = .journey
                        }
                    }
                    return
                }
                guard snapshot.didWin else { return }
                if inRun { return }
                var pack = self.currentPack?.id, real = index
                if let list = library as? MobileFavouritesLibrary, let origin = list.origin(of: index) {
                    pack = origin.pack; real = origin.index
                }
                var completed = self.solvedLevels(for: pack); completed.insert(real)
                UserDefaults.standard.set(completed.sorted(),
                                          forKey: self.progressKey(for: pack, fallback: self.library?.displayName ?? "classic"))
                self.arcadeStore.notifyProgressChanged()
            }
            if let runID = next.journeyContext.runID {
                let profile = profiles.activeID
                let scope = hotSeat?.scope
                next.onSaveProgressBeforeExit = { [weak self] action in
                    let closesPlaylist = !inLearning && index == library.levels.count - 1
                        && (action == .library || action == .next)
                    guard action == .menu || closesPlaylist else { return }
                    guard let self, profiles.activeID == profile, hotSeat?.scope == scope else {
                        throw MobileSessionError.changedLevel
                    }
                    if inLearning {
                        var saved = learning
                        let excluded = saved.run.map { easyPuzzleExclusions(for: $0) } ?? []
                        guard saved.advanceAfterWonResult(runID: runID, position: index, excluding: excluded) else { return }
                        try saveLearningState(saved)
                    } else {
                        var saved = playlists
                        guard saved.advanceAfterWonResult(runID: runID, position: index) else { return }
                        guard let collectionsBridge else { throw CocoaError(.fileWriteUnknown) }
                        try collectionsBridge.save(favourites: favourites, recents: recents,
                            playlists: saved, hotSeatID: hotSeat?.id)
                        playlists = saved
                        activeRun = saved.run
                    }
                }
            }
            next.onExit = { [weak self, weak next] action in
                guard let self, let next, self.game === next else { return }
                if !next.keepsJourneyMusic(for: action) { MobileMusic.shared.retireAttempt(next.runID) }
                switch action {
                case .library, .menu, .easyPuzzles, .doneEasyPuzzles, .returnFromJourneyBreak:
                    if isJourneyBreak, let learningRun,
                       action == .returnFromJourneyBreak || action == .doneEasyPuzzles {
                        do { try self.finishJourneyBreak(runID: learningRun.id) }
                        catch {
                            next.resetTransition()
                            next.showRecoveryOverlay(title: error.localizedDescription) { [weak next] in next?.onExit?(action) }
                            return
                        }
                    }
                    self.loadingIntro.stop(restoreMenuMusic: false)
                    self.previewTask?.cancel(); self.previewGeneration = UUID()
                    self.loading = false; self.preparingLevel = false
                    self.game?.willMove(toParent: nil); self.game?.view.removeFromSuperview(); self.game?.removeFromParent()
                    self.game = nil
                    if action == .menu { self.navigate(.home) }
                    if action == .returnFromJourneyBreak {
                        if self.learning.run != nil { self.resumeLearningJourney(journeyOnly: false) }
                        else { self.navigate(.journey) }
                    }
                    if action == .doneEasyPuzzles {
                        if isJourneyBreak { self.navigate(.home) }
                        else {
                            do { try self.finishEasyPuzzles() }
                            catch { self.notice = error.localizedDescription }
                        }
                    }
                    if action == .easyPuzzles, let entry = preparedBreak, let learningRun {
                        do { try self.startJourneyBreak(entry, from: learningRun) }
                        catch { self.notice = error.localizedDescription }
                        preparedBreak = nil
                    }
                    if action == .library, self.route == .levels { self.selectLevel(self.selectedIndex) }
                    self.loadCheckpoint(); self.rebuild(); self.presentCloudAuthentication()
                    self.openWaitingWeeklyActivity()
                    self.syncMenuMusic()
                    self.measureMobileFanPacks()
                    #if os(iOS) || os(visionOS)
                    self.cloudProgress.requestSync()
                    self.setNeedsUpdateOfHomeIndicatorAutoHidden()
                    #endif
                case .retry: self.startLevel(index, checkpoint: nil)
                case .anotherPuzzle:
                    do {
                        let state = self.learning
                        guard let run = state.run, run.source == .easyPuzzles, run.currentIndex == index else { return }
                        try EasyPuzzleCatalogue.rememberSwap(run.currentEntry, profileID: self.profiles.activeID, sessionID: self.hotSeat?.id)
                        if run.isAtEnd { next.onExit?(.doneEasyPuzzles) }
                        else if try self.advanceLearningRun(), let following = self.learning.run?.currentIndex {
                            self.startLevel(following, checkpoint: nil)
                        } else { next.onExit?(.doneEasyPuzzles) }
                    } catch { next.showPreparationError(error.localizedDescription) }
                case .next:
                    if isJourneyBreak {
                        next.onExit?(.returnFromJourneyBreak)
                        return
                    }
                    if !inLearning, let destination = next.winDestination {
                        switch destination {
                        case let .level(following):
                            self.startLevel(following, checkpoint: nil, advancingStarterRun: self.isStarterPlaylistRun(self.activeRun))
                        case .chooseLevel:
                            if self.levelsBackRoute == .levelCatalogue { self.navigate(.levelCatalogue) }
                            else { self.openLevelCatalogue(back: self.levelsBackRoute) }
                            next.onExit?(.library)
                            let completed = "catalogue.level.\(index)"
                            let rows = self.canvas.page.rows.filter(\.enabled)
                            if let focus = rows.first(where: { $0.id == completed }) ?? rows.first {
                                self.canvas.focusAction(focus.id)
                            }
                        case .browseGames, .home:
                            self.finishRunIfNeeded(afterLast: index)
                            self.navigate(destination == .home ? .home : .play)
                            next.onExit?(.library)
                        case .journey: break
                        }
                        return
                    }
                    if isEasy, let run = self.learning.run,
                       !EasyPuzzleCatalogue.canContinue(run, wins: self.learning.progress.completed,
                           excluding: self.easyPuzzleExclusions(for: run)) {
                        next.onExit?(.doneEasyPuzzles)
                        return
                    }
                    if inLearning {
                        do {
                            let advanced: Bool
                            if let skipped = skippedJourneyAdvance {
                                advanced = skipped; skippedJourneyAdvance = nil; skipRollback = nil
                            } else { advanced = try self.advanceLearningRun() }
                            if !advanced {
                                self.navigate(.journey); self.game?.onExit?(.library); return
                            }
                        } catch { self.game?.showPreparationError(error.localizedDescription); return }
                    }
                    if let following = self.learning.run?.currentIndex {
                        self.startLevel(following, checkpoint: nil)
                    }
                }
            }
            let previous = game
            if let previous {
                next.inheritSolution(from: previous)
                if let journey = previous.soloJourney, journey == next.soloJourney, checkpoint == nil {
                    MobileMusic.shared.transferJourney(from: previous.runID, to: next.runID)
                } else {
                    MobileMusic.shared.retireAttempt(previous.runID)
                }
            }
            #if os(iOS) || os(visionOS)
            if let deskClock, deskClock.reason == .tent {
                next.setDeskClockVisible(true)
                MobileDeskClockController.attach(next, to: self, closing: nil)
                deskClock.view.superview?.bringSubviewToFront(deskClock.view)
            } else {
                MobileDeskClockController.attach(next, to: self, closing: deskClock)
            }
            #else
            addChild(next); next.view.frame = view.bounds
            next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(next.view); next.didMove(toParent: self)
            #endif
            game = next
            if route == .firstPlayer {
                nameDraft = nil
                searchField.text = searchQuery
                route = .levels
                if hotSeat == nil, checkpoint == nil {
                    if guideFirstRescue { next.showGuidedIntroduction() } else { next.resumePlay() }
                }
                guideFirstRescue = false
            }
            rememberHomeBackdrop(content.session, at: index)
            syncPages()
            previous?.willMove(toParent: nil); previous?.view.removeFromSuperview(); previous?.removeFromParent()
            #if os(iOS) || os(visionOS)
            setNeedsUpdateOfHomeIndicatorAutoHidden()
            #endif
        } catch {
            if let game { game.showPreparationError(error.localizedDescription) }
            else { notice = error.localizedDescription; rebuild() }
        }
    }
    #if os(iOS)
    override func loadView() {
        if #available(iOS 27.1, *) { view = MobileRegionTrackingView() }
        else { super.loadView() }
    }
    #endif
}
#endif

#if os(iOS) || os(visionOS)
extension MobileLibraryViewController: DeskClockHost {
    /// Only Home counts as the menu. A level, a sheet, a loading level, a moving scroll view or an active
    /// text field blocks the clock.
    var deskClockScreen: DeskClockScreen {
        DeskClockAutomaticEntry.screen(game: game?.deskClockScreen, home: route == .home,
            textEditing: searchField.isFirstResponder || mobileInsights.field?.isFirstResponder == true
                || familiarNames.field?.isFirstResponder == true,
            blocked: presentedViewController != nil || preparingLevel || learningPreparing || shortGamesPreparing
                || scrollView.isTracking || scrollView.isDecelerating)
    }
    var deskClockSettings: DeskClockSettings { mobileSettings.deskClock }
    var deskClockRegionView: UIView { deskClockWindow ?? view }
}
#endif
