#if os(macOS)
import AppKit
import AVFoundation
import CryptoKit
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsAudio
import NxlvKit

@MainActor final class Lemmings3PlayWindow: NSWindowController, NSWindowDelegate {
    struct LevelSelection: Equatable, Sendable {
        let tribe: Lemmings3ClassicCampaign.Tribe
        let level: Int
    }

    struct BrowserLevel: Sendable {
        let selection: LevelSelection
        let levelID: String
        let sourceRevision: String
        let isAvailable: Bool
        let isCompleted: Bool
    }

    var currentAttemptID: UUID { arcadeRunID }
    var currentLevelFingerprint: String? { arcadeLevel.conditions?.levelFingerprint }
    var journeyBreakMetadata: DifficultyMetadataEvidence? {
        let configuration = initial.configuration
        let tools = Dictionary(configuration.pickups.map { (String($0.tool.rawValue), $0.quantity) },
            uniquingKeysWith: +)
        let interactions = [!configuration.pickups.isEmpty, !configuration.traps.isEmpty,
            !configuration.creatures.isEmpty, !configuration.extras.isEmpty].filter { $0 }.count
        return .init(availableSkills: tools, population: configuration.total + configuration.extras.count,
            rescueRequirement: 1, timeLimitFrames: Int(Double(configuration.timeLimit) * Lemmings3Runtime.ticksPerSecond),
            interactingSystems: interactions)
    }
    var onReturnToLibrary: (() -> Void)?
    var onProgressChanged: (() -> Void)?
    var onCampaignCompleted: (() -> Void)?
    var onShowSettings: (() -> Void)?
    /**
     * Handles Continue for a level sequence. The argument reports whether the level was won.
     */
    var onSequenceContinue: ((Bool) -> Bool)?
    var learningResultActions: LearningJourneyResultActions?
    var sequenceContinueTitle = L10n.text("Next level")
    /**
     * Controls whether this run can update campaign, replay and verified records.
     */
    var recordsCampaignProgress = true
    var sequenceRecovery: SequenceRunRecovery?
    private var usesSharedWindow = false

    /// Attach the engine after loading succeeds, so a failed load leaves the current game intact.
    func attach(to host: NSWindow) {
        let content = window?.contentView
        window?.delegate = nil
        window?.contentView = nil
        window = host
        gameplayKeyboard?.bind(to: host)
        timelineTransport = makeTimelineTransport(for: host)
        usesSharedWindow = true
        campaignFinished = Self.hasEarnedEnding(root: dataRoot)
        host.contentView = content
        host.makeFirstResponder(content)
    }

    override func close() {
        if usesSharedWindow { onReturnToLibrary?() }
        else { super.close() }
    }

    struct ForumContext {
        let source: Lemmings3ForumSource
        let event: Lemmings3ForumEvent
        let archive: MobileForumDailyArchive
        let mixed: ForumMixedEvent
    }
    private let forumContext: ForumContext?
    private var forumRun: Lemmings3ForumSession?
    private var game: Lemmings3Runtime
    private var initial: Lemmings3Runtime { didSet { arcadeLevelSnapshot = nil } }
    private var freshInitial: Lemmings3Runtime
    private let dataRoot: URL
    private let sequelFan: SequelFanSelection?
    var onFanContinue: (() -> Void)?
    private var savesAttempt: Bool { recordsCampaignProgress || sequenceRecovery != nil || sequelFan != nil }
    private var style: Lemmings3Style
    private var sprites: Lemmings3Sprites
    private var campaign: Lemmings3ClassicCampaign
    private var availability: [String?]
    private var progressKey: String
    private let recoveryStore = RunRecoveryStore()
    private var recoveryInputs: [L3RunRecovery.Input] = []
    private var recoveryProgress: Lemmings3ClassicCampaign.Progress?
    private var recoveryInitialHash = ""
    private var lastCheckpointTime = 0.0
    private var recorded = false
    private var usedRewind = false
    private var arcadeRunID = UUID()
    private var arcadeProfileID = ArcadeProfile.legacyID
    private var arcadeHotSeatID: String?
    private var skillAssignments: [String: Int] = [:]
    private var toolUses: [String: Int] = [:]
    private var arcadeReport: ArcadeReport?
    var canSwitchProfile: Bool { game.isComplete || (game.tick == 0 && skillAssignments.isEmpty) }
    var hasCompletedAttempt: Bool { game.isComplete }
    private var arcadeLevelSnapshot: ArcadeLevel?
    private var arcadeLevel: ArcadeLevel {
        if let arcadeLevelSnapshot { return ExtraSkillMac.level(arcadeLevelSnapshot, attemptID: arcadeRunID, profileID: arcadeProfileID) }
        let number = campaign.tribe.firstLevel + campaign.index
        let path = dataRoot.appendingPathComponent(String(format: "LEVELS/LEVEL%03d.DAT", number))
        let hash = sequelFan?.entry.fingerprint ?? (try? Data(contentsOf: path)).map(ArcadeStore.fingerprint) ?? "\(number)"
        let c = game.configuration
        let conditions = TrolleyConditions(gameID: "lemmings3", packID: sequelFan?.pack.id ?? "chronicles", levelID: sequelFan?.entry.path ?? String(number),
            levelFingerprint: hash + ":" + TrolleyCapture.contentFingerprint(root: dataRoot),
            rulesetVersion: "l3-native-preview-v2", physicsMode: "l3-native-preview-v2",
            population: c.total + c.extras.count, rescueRequirement: 1, startingSkills: [:], timeLimitSeconds: Double(c.timeLimit),
            modifiers: ["releaseInterval": String(c.releaseInterval), "releaseDelay": String(c.releaseDelay),
                        "reserves": String(c.total), "extras": String(c.extras.count)])
        return ArcadeLevel(id: sequelFan?.recordID ?? "l3:" + hash, title: sequelFan?.entry.title ?? "\(campaign.tribe.title) \(campaign.index + 1)",
            game: Lemmings3Brand.current.displayName, rules: Lemmings3Brand.current.displayName,
            total: c.total + c.extras.count, required: 1, conditions: conditions)
    }
    private let warningSound = SoundEffectPlayer()
    private let music = ModuleMusicPlayer()
    private let dj = AdaptiveDJPlayer()
    private lazy var resultMusic = ResultMusicFade(module: music, dj: dj)
    private var needsAttemptMusic = true
    private let manualDJHandoff = LegacyDJCrossfade()
    private var settingsProfileID: String?
    private let failureMood = FailureMoodTransition()
    private let completionGlow = RescueCelebrationTransition()
    private var musicGain: Float = 0.8
    private var movieMusicMuted = false
    private var audioSettings = ClassicSettings()
    private var audioConfigured = false
    private let runMovie = RunMovie()
    private var originalMovie: OriginalMoviePlayer?
    private var playsOpeningStory = false
    private var countdownWarning = LastSecondsWarning()
    private let haptics = GameplayHaptics()
    private var campaignFinished = false
    private var playsEndingAfterThisResult = false
    private let canvas = Lemmings3Canvas()
    private var canAdvance = false
    private var menuTribe = 0
    private var menuLevel = 0
    private var pendingTool: Int?
    private var selected = 0
    private var manualCarrierID: Int?
    private var paused = true {
      didSet { if paused && !oldValue { haptics.pause() } }
    }
    private var userPausedMusic = false
    private var assignmentFocus = AssignmentFocus()
    private var gameplayKeyboard: GameplayKeyboard?
    func showKeyboardCommands() { gameplayKeyboard?.showCommandList() }
    private let speedControl = GameSpeedControl(legacyMultiplier: 8)
    private var fast: Bool {
        get { speedControl.isFast }
        set { speedControl.setFast(newValue) }
    }
    private var timer: Timer?
    private var lastTime = ProcessInfo.processInfo.systemUptime
    private var accumulator = 0.0
    private var message = L10n.text("Choose an action, then click a lemming. Walker turns or releases a blocker.")
    private var rewindTimer: Timer?
    private var rewindHeld = false
    private var forwardTimer: Timer?
    private var forwardHeld = false
    private var timelineTransport: TimelineKeyTransport?
    private var rewindOriginState: Lemmings3Runtime?
    private var rewindOriginInputs: [L3RunRecovery.Input] = []
    private var rewindOriginAssignments: [String: Int] = [:]
    private var rewindOriginToolUses: [String: Int] = [:]

    private struct Session {
        var campaign: Lemmings3ClassicCampaign
        let style: Lemmings3Style, sprites: Lemmings3Sprites
        let availability: [String?], progressKey: String
    }
    private struct DecodedAssets: Sendable {
        let campaign: Lemmings3ClassicCampaign
        let style: Lemmings3Style
        let sprites: Lemmings3Sprites
        let availability: [String?]
    }
    nonisolated private static let decodedCache = GameAssetCache<DecodedAssets>(capacity: 3)

    nonisolated private static func decodedAssets(root: URL, tribe: Lemmings3ClassicCampaign.Tribe) throws -> DecodedAssets {
        try Task.checkCancellation()
        let key = GameAssetCache<DecodedAssets>.bundledKey(root).map { $0 + ":\(tribe.rawValue)" }
        if let key, let cached = decodedCache.value(for: key) { return cached }
        let campaign = try Lemmings3ClassicCampaign(root: root, tribe: tribe)
        let style = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: tribe.rawValue)
        let availability: [String?] = try campaign.levels.map { entry in
            try Task.checkCancellation()
            do {
                let permanent = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", entry.permanentObjectsReference))))
                let temporary = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", entry.temporaryObjectsReference))))
                _ = try Lemmings3Runtime(level: entry, style: style, permanent: permanent, temporary: temporary)
                return nil
            } catch { return String(describing: error) }
        }
        try Task.checkCancellation()
        let prefix = String(format: "GRAPHICS/TRIBE%03d", tribe.spriteStyle)
        let sprites = try Lemmings3Sprites(index: Data(contentsOf: root.appendingPathComponent(prefix + ".IND")),
            commands: Data(contentsOf: root.appendingPathComponent(prefix + ".CMP")))
        try Task.checkCancellation()
        let assets = DecodedAssets(campaign: campaign, style: style, sprites: sprites, availability: availability)
        if let key { decodedCache.insert(assets, for: key) }
        return assets
    }

    nonisolated static func warmAssets(root: URL) throws {
        guard GameAssetCache<DecodedAssets>.bundledKey(root) != nil else { return }
        for tribe in Lemmings3ClassicCampaign.Tribe.allCases { _ = try decodedAssets(root: root, tribe: tribe) }
    }
    private static func storageIdentity(_ root: URL) -> String {
        let bundled = (try? BundledGameResources.lemmings3(in: .main))?.standardizedFileURL == root.standardizedFileURL
        return bundled ? "bundled" : root.standardizedFileURL.path
    }
    private static func session(root: URL, tribe: Lemmings3ClassicCampaign.Tribe,
      restoresCampaignProgress: Bool = true) throws -> Session {
        let decoded = try decodedAssets(root: root, tribe: tribe)
        var sequence = decoded.campaign
        let key = ArcadeStore.shared.progressKey("nativeL3\(tribe.title)Preview.v1." + storageIdentity(root))
        if restoresCampaignProgress, let data = UserDefaults.standard.data(forKey: key),
          let progress = try? JSONDecoder().decode(Lemmings3ClassicCampaign.Progress.self, from: data) { try? sequence.restore(progress) }
        let availability = decoded.availability
        if availability[sequence.index] != nil {
            guard let available = availability.firstIndex(where: { $0 == nil }) else { throw SequelDataError.invalid(L10n.text("Level unavailable")) }
            try sequence.select(available)
        }
        return Session(campaign: sequence, style: decoded.style, sprites: decoded.sprites, availability: availability, progressKey: key)
    }
    init(root: URL, recovery: RunRecovery? = nil, selection: LevelSelection? = nil,
         expectedLevelID: String? = nil,
         expectedSourceRevision: String? = nil,
         recordsCampaignProgress: Bool = true,
         sequelFan: SequelFanSelection? = nil,
         expectedRecoveryEngine: String = RunRecovery.bundledEngine,
         forum: ForumContext? = nil) throws {
        guard forum == nil || recovery == nil && selection == nil && sequelFan == nil else { throw Lemmings3ForumError.wrongEvent }
        forumContext = forum
        if let recovery {
            _ = try recovery.validated()
            // A newer engine must not strand a saved run; the replay below checks the state.
            guard recovery.l3 != nil else { throw RunRecoveryError.differentGame }
            guard recovery.profileID == ArcadeStore.shared.playingProfileID,
              recovery.hotSeatID == ArcadeStore.shared.hotSeatID else { throw RunRecoveryError.differentSession }
        }
        if let expectedSourceRevision {
            guard let selection else {
                throw SequelDataError.invalid(L10n.text("The selected Lemmings 3 level is no longer available."))
            }
            let source = LevelPreviewSource.lemmings3(
                root: root, selection: selection, expectedLevelID: expectedLevelID ?? "")
            guard try source.sourceRevision() == expectedSourceRevision else {
                throw SequelDataError.invalid(
                    L10n.text("The selected Lemmings 3 level data changed. Open Level Select and choose it again."))
            }
        }
        dataRoot = root
        self.sequelFan = sequelFan
        self.recordsCampaignProgress = forum == nil && recordsCampaignProgress && sequelFan == nil
        playsOpeningStory = Lemmings3StoryFlow(
            restoring: recovery != nil, selectedLevel: selection != nil,
            recordsCampaignProgress: self.recordsCampaignProgress,
            hotSeat: ArcadeStore.shared.hotSeatIsActive).playsOpeningIntroduction
        let selectedTribe = forum?.source.tribe ?? recovery?.l3?.progress.tribe ?? selection?.tribe
            ?? Lemmings3ClassicCampaign.Tribe(rawValue: UserDefaults.standard.integer(
                forKey: ArcadeStore.shared.progressKey("nativeL3SelectedTribe.v1." + Self.storageIdentity(root))))
            ?? .classic
        let session: Session
        if let sequelFan {
            let level = try Lemmings3Level(data: sequelFan.entry.data)
            guard let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: level.style) else { throw RunRecoveryError.differentGame }
            let style = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: level.style)
            let prefix = String(format: "GRAPHICS/TRIBE%03d", level.lemmingStyle)
            let sprites = try Lemmings3Sprites(index: Data(contentsOf: root.appendingPathComponent(prefix + ".IND")),
                commands: Data(contentsOf: root.appendingPathComponent(prefix + ".CMP")))
            session = Session(campaign: .init(fanLevel: level, tribe: tribe), style: style, sprites: sprites,
                              availability: [nil], progressKey: "")
        } else {
            session = try Self.session(root: root, tribe: selectedTribe, restoresCampaignProgress: self.recordsCampaignProgress)
        }
        var sequence = session.campaign
        if let forum { try sequence.select(forum.source.number - forum.source.tribe.firstLevel) }
        if let saved = recovery?.l3 { try sequence.restore(saved.progress) }
        if recovery == nil, let selection {
            guard session.availability.indices.contains(selection.level),
                  session.availability[selection.level] == nil else {
                throw SequelDataError.invalid(L10n.text("This Lemmings 3 level is not available."))
            }
            let currentLevelID = SHA256.hash(data: sequence.levels[selection.level].rawData)
                .map { String(format: "%02x", $0) }.joined()
            guard expectedLevelID == nil || currentLevelID == expectedLevelID else {
                throw SequelDataError.invalid(
                    L10n.text("The selected Lemmings 3 level changed. Open Level Select and choose it again."))
            }
            try sequence.select(selection.level)
        }
        style = session.style; sprites = session.sprites; availability = session.availability; progressKey = session.progressKey
        campaign = sequence
        let level = sequence.levels[sequence.index]
        let (permanent, temporary) = try Self.objects(for: level, root: root, fan: sequelFan?.entry)
        game = try Lemmings3Runtime(level: level, style: style, permanent: permanent, temporary: temporary,
                                   total: sequelFan?.population ?? sequence.population).withAttemptScoring()
        if let forum {
            let fresh = try Lemmings3ForumSession(source: forum.source, rules: forum.event.entry.rules, eventID: forum.event.leaderboardID)
            let saved = try forum.archive.desktopCheckpoint(for: forum.event)
            let run = try saved.map { try Lemmings3ForumSession.restoring($0, source: forum.source, rules: forum.event.entry.rules, eventID: forum.event.leaderboardID) } ?? fresh
            guard forum.event.entry.accepts(forum.source), !run.game.isComplete, run.game.tick < Lemmings3ForumSession.tickLimit else { throw Lemmings3ForumError.wrongSource }
            forumRun = run
            initial = fresh.game; freshInitial = fresh.game; game = run.game
        } else { initial = game; freshInitial = game }
        if let recovery, let saved = recovery.l3 {
            let levelPath = root.appendingPathComponent(String(format: "LEVELS/LEVEL%03d.DAT", sequence.tribe.firstLevel + sequence.index))
            let fingerprint: String
            if let sequelFan { fingerprint = sequelFan.fingerprint(root: root) }
            else { fingerprint = ArcadeStore.fingerprint(try Data(contentsOf: levelPath)) + ":" + TrolleyCapture.contentFingerprint(root: root) }
            // Compare the level only. Other data files may change between builds;
            // the replay still requires the exact saved state.
            guard (sequelFan != nil ? fingerprint == recovery.levelFingerprint
                : fingerprint.split(separator: ":").first == recovery.levelFingerprint.split(separator: ":").first)
            else { throw RunRecoveryError.differentGame }
            let restored = try saved.restore(initial: initial, checkpoint: recovery)
            initial = restored.initial
            game = restored.game
        }
        let scene = try Lemmings3Scene(level: level, style: style, permanent: permanent, temporary: temporary)
        super.init(window: NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1050, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false))
        guard let window else { return }
        completionGlow.onChange = { [weak self] amount in
            self?.canvas.completionGlowAmount = amount
            self?.canvas.needsDisplay = true
        }
        failureMood.onChange = { [weak self] amount in
            guard let self else { return }
            self.canvas.failureMoodAmount = amount
            self.music.setTempoScale(1 - 0.28 * Double(amount))
            self.dj.setPlaybackRate(1 - 0.28 * Double(amount))
            self.canvas.needsDisplay = true
        }
        try warningSound.loadLemmings3Sounds(root: root)
        canvas.timeline.onMap = { [weak self] point in
            self?.canvas.centreFromMap(point)
            self?.gameplayKeyboard?.showControlTip(.map)
        }
        canvas.onCameraChanged = { [weak self] in
            guard let self else { return }
            self.warningSound.setViewport(self.canvas.soundViewport)
        }

        window.title = L10n.text("\(Lemmings3Brand.current.displayName) — \(campaign.tribe.title) \(campaign.index + 1)")
        window.delegate = self; window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 850, height: 540)
        NotificationCenter.default.addObserver(self, selector: #selector(artworkChanged),
            name: SequelArtworkPreference.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(characterArtworkChanged),
            name: GameArtworkSkin.changed, object: nil)
        canvas.frame = window.contentView?.bounds ?? .zero
        canvas.autoresizingMask = [.width, .height]
        window.contentView = canvas
        canvas.onPanel = { [weak self] slot, clicks in
            guard let self else { return }
            self.pendingTool = nil; self.canvas.directionPoint = nil
            switch slot {
            case 0...4: self.selectAction(slot)
            case 6: self.speedControl.tap(clickCount: clicks)
            case 7: self.togglePause()
            case 8: if clicks >= 2 { self.confirmEndRun() }
            default: break
            }
        }
        canvas.onMenu = { [weak self] in
            guard let self else { return }
            if self.canvas.menuRows == nil, !self.game.isComplete { self.presentPauseMenu() }
            else { self.showGameMenu() }
        }
        canvas.onMenuRow = { [weak self] row in self?.menuAction(row) }
        canvas.onCancelDirection = { [weak self] in self?.pendingTool = nil }
        canvas.onDirection = { [weak self] direction in
            guard let self, let id = self.pendingTool else { return }
            self.pendingTool = nil; self.canvas.directionPoint = nil
            self.applyAction(to: id, direction: direction)
        }
        try canvas.load(scene: scene, style: style, permanent: permanent, temporary: temporary, sprites: sprites, root: dataRoot,
                        terrainStyle: level.style, spriteStyle: level.lemmingStyle)
        canvas.resetCamera(level)
        canvas.onClick = { [weak self] x, y in self?.assign(x: x, y: y) }
        canvas.onCarrierClick = { [weak self] x, y in self?.selectCarrier(x: x, y: y) }
        canvas.onKey = { [weak self] key in
            guard let self else { return }
            if self.game.isComplete, key.lowercased() == "v" { self.runMovie.review(); return }
            if self.game.isComplete, key.lowercased() == "s" { self.runMovie.review(save: true); return }
            if let index = SkillShortcuts(names: Array(Lemmings3Panel.canonicalNames.prefix(5))).index(for: key, current: self.selected, modern: self.audioSettings.modernControlsEnabled) { self.selectAction(index) }
            else if key == " " { self.togglePause() }
            else if key == "." { self.singleStep() }
            else if key.lowercased() == "r" { self.retryLevel() }

            else if key == "\u{1b}" { self.showGameMenu() }
        }
        let keyboard = GameplayKeyboard(window: window)
        gameplayKeyboard = keyboard
        keyboard.navigationControlHeight = { [weak self] in self?.canvas.skillGroupFrame.height ?? 44 }
        canvas.timeline.speedState = { [weak self] in self?.speedControl.state }
        canvas.timeline.canChooseSpeed = { [weak self] in
            guard let self else { return false }
            return self.canvas.menuRows == nil && self.canvas.directionPoint == nil && !self.game.isComplete && !self.canvas.readOnlyReplay && !self.speedControl.bulletTimeActive
        }
        canvas.timeline.chooseSpeed = { [weak self] tier in self?.speedControl.select(tier, at: ProcessInfo.processInfo.systemUptime) }
        canvas.timeline.enabled = { [weak self] action in
            guard let self, self.canvas.menuRows == nil else { return false }
            let game = self.game
            switch action {
            case .rewind, .backward: return game.tick > 0
            case .forward: return !game.isComplete || self.canStepForward
            case .hints: return true
            }
        }
        canvas.timeline.perform = { [weak keyboard] action in
            switch action {
            case .rewind: keyboard?.rewind?()
            case .backward: keyboard?.step?(-1)
            case .forward: keyboard?.step?(1)
            case .hints: keyboard?.hints?()
            }
        }
        keyboard.active = { [weak self] in
            guard let self else { return false }
            return self.canvas.menuRows == nil && !self.game.isComplete
        }
        keyboard.musicDisplayArea = { [weak self] in self?.canvas.playfieldRect }
        keyboard.playingTrack = { [weak self] in
            guard let self, self.audioSettings.music != .silent else { return nil }
            let url = self.dj.currentURL ?? (self.music.isRunning ? self.music.currentURL : nil)
            return url.map { PlayingTrackMetadata.track(url: $0, fallbackTitle: self.music.currentURL == $0 ? self.music.currentTitle : nil) }
        }
        keyboard.assignSelected = { [weak self] in
            guard let self else { return }
            if self.pendingTool != nil { self.canvas.confirmControllerDirection(); return }
            guard let id = self.canvas.assignmentHighlight.target ?? self.canvas.pointerTarget,
                  let lem = self.game.lemmings.first(where: { $0.id == id && $0.active }) else { return }
            if self.selected == 3 && (lem.tool == .bricks || lem.tool == .spade) {
                self.pendingTool = id; self.canvas.directionPoint = CGPoint(x: lem.x, y: lem.y); self.refresh()
            } else { self.applyAction(to: id, direction: .right) }
        }
        keyboard.togglePause = { [weak self] in self?.togglePause() }
        keyboard.movePointer = { [weak self] dx, dy in self?.canvas.moveControllerPointer(dx, dy) }
        keyboard.panCamera = { [weak self] dx, dy in self?.canvas.controllerPan(dx, dy) }
        keyboard.menuActive = { [weak self] in self?.canvas.menuRows != nil }
        keyboard.menuKey = { [weak self] key in self?.canvas.controllerMenuKey(key) }
        keyboard.focusUnassigned = { [weak self] direction in
            guard let self, self.pendingTool == nil else { return }
            guard let id = self.assignmentFocus.next(activeIDs: self.game.lemmings.filter(\.active).map(\.id), direction: direction) else {
                self.message = L10n.text("No unassigned lemmings"); self.canvas.assignmentHighlight.showNotice(self.message); self.refresh(); return
            }
            self.canvas.focusLemming(id)
        }
        keyboard.focusLast = { [weak self] in
            guard let self, self.pendingTool == nil, let id = self.assignmentFocus.lastID else { return }
            self.canvas.focusLemming(id)
        }
        keyboard.repeatAssignment = { [weak self] in
            guard let self, self.pendingTool == nil, let skill = self.assignmentFocus.lastSkill,
                  let id = self.canvas.assignmentHighlight.target ?? self.canvas.pointerTarget,
                  let lem = self.game.lemmings.first(where: { $0.id == id && $0.active }) else { return }
            let previous = self.selected
            self.selected = skill
            if skill == 3 && (lem.tool == .bricks || lem.tool == .spade) {
                self.pendingTool = id; self.canvas.directionPoint = CGPoint(x: lem.x, y: lem.y)
                self.refresh()
            } else { self.applyAction(to: id, direction: .right); self.selected = previous; self.refresh() }
        }
        canvas.onSpeedPress = { [weak self] time, count in self?.speedControl.pointerDown(at: time, clickCount: count) }
        canvas.onSpeedRelease = { [weak self] time in self?.speedControl.release(.mouse, at: time) }
        canvas.onSpeedStep = { [weak self] direction, time in self?.speedControl.step(direction, at: time) }
        canvas.onPrecisionScroll = { [weak self] action, point in self?.scrollPrecisionZoom(action, at: point) }
        keyboard.allowsControlTips = { [weak self] in self?.canvas.readOnlyReplay == false }
        keyboard.speedControl = speedControl
        keyboard.precisionZoom = { [weak self] kind in self?.togglePrecisionZoom(kind) }
        keyboard.extraSkill = { [weak self] in self?.useExtraSkill() }
        keyboard.extraSkillTitle = { [weak self] in
            guard let self else { return L10n.text("Bonus skill") }
            return self.canvas.precisionStatus.bonusSkillUsed ? L10n.text("Bonus skill used")
                : L10n.text("Bonus skill (\(self.canvas.precisionStatus.extraSkills))")
        }
        keyboard.extraSkillHelp = { L10n.text("Choose one extra tool charge for a level's tool carrier. One per attempt. (⌘E)") }
        keyboard.extraSkillAvailable = { [weak self] in self?.extraSkillAvailable ?? false }
        speedControl.onMusicPitchChange = { [weak self] cents in
            self?.music.setSpeedPitch(cents)
            self?.dj.setSpeedPitch(cents)
        }
        keyboard.modern = { [weak self] in self?.audioSettings.modernControlsEnabled ?? true }
        speedControl.onChange = { [weak self] in
            guard let self else { return }
            accumulator = 0
            if speedControl.isFast { gameplayKeyboard?.showControlTip(.speed) }
            refresh()
        }
        keyboard.cycle = { [weak self] direction in
            guard let self else { return }
            let next = SkillShortcuts.cycle(from: self.selected, direction: direction, available: Array(repeating: true, count: 5))
            if let next { self.selectAction(next) }
        }
        keyboard.centre = { [weak self] entrance in self?.canvas.centre(onEntrance: entrance) }
        keyboard.navigationReduceMotion = { [weak self] in
            self?.audioSettings.reduceMotion == true || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        keyboard.showSongInfo = { [weak self] in self?.audioSettings.showSongInfo ?? true }
        keyboard.navigationArtworkOpacityChanged = { [weak self] in self?.canvas.precisionStatusOpacity = $0 }
        keyboard.rewardStatus = { [weak self] in self?.canvas.precisionStatus }
        keyboard.rewardDisplayArea = { [weak self] in
            guard let self, let root = self.window?.contentView else { return nil }
            return root.convert(self.canvas.rewardBadgeRect, from: self.canvas)
        }
        keyboard.fadeMenuButton = { [weak self] in self?.audioSettings.fadeMenuButton ?? true }
        keyboard.mainMenu = { [weak self] in
            guard let self else { return }
            self.paused = true; self.pendingTool = nil; self.canvas.directionPoint = nil
            self.saveCheckpoint(immediately: true)
            if let exit = self.onReturnToLibrary { exit() } else { self.showGameMenu() }
        }
        keyboard.escape = { [weak self] in
            guard let self else { return }
            if self.cancelRewindToOrigin() { return }
            if self.pendingTool != nil || self.canvas.directionPoint != nil {
                self.pendingTool = nil; self.canvas.directionPoint = nil; self.refresh()
            } else if self.canvas.menuRows == nil && !self.game.isComplete { self.presentPauseMenu() }
            else if self.usesSharedWindow { self.paused = true; self.onReturnToLibrary?() }
            else { self.showGameMenu() }
        }
        keyboard.overlayControls = { [weak self] in self?.canvas.accessibilityChildren() ?? [] }
        keyboard.skillNames = { Array(Lemmings3Panel.canonicalNames.prefix(5)) }
        keyboard.engineCommands = { [weak self] in
            GameplayKeyboard.playCommands(pauseKey: "Space", retry: true, nuke: false,
                scrollWheelZoom: self?.audioSettings.scrollWheelZoomEnabled ?? true)
        }
        keyboard.inspectionAvailable = { [weak self] in
            guard let self else { return false }
            return self.audioSettings.inspectWhilePaused && self.paused && !self.canvas.startCountdown.isActive && self.canvas.menuRows == nil
        }
        canvas.inspectionSelectionAvailable = keyboard.inspectionAvailable
        keyboard.inspectionHoverID = { [weak self] in self?.canvas.inspectionPointerID }
        keyboard.inspectionHoverRevision = { [weak self] in
            guard let self else { return "" }
            return "\(FamiliarNamesStore.shared.revision):\(self.arcadeRunID):\(self.game.tick):\(self.recoveryInputs.count)"
        }
        keyboard.inspectionHoverSnapshot = { [weak self] in
            guard let self else { return nil }
            return try? LemmingInspection(initial: .lemmings3(self.initial), current: .lemmings3(self.game),
                commands: self.recoveryInputs.map(LeaderboardActionReplay.Command.l3), familiarNames: .shared)
        }
        keyboard.inspectLemmings = { [weak self] in
            guard let self, self.paused, !self.canvas.startCountdown.isActive, self.canvas.menuRows == nil,
                  let snapshot = try? LemmingInspection(initial: .lemmings3(self.initial), current: .lemmings3(self.game),
                    commands: self.recoveryInputs.map(LeaderboardActionReplay.Command.l3), familiarNames: .shared) else { return }
            GameScreen.shared.present(LemmingInspectionPage(snapshot: snapshot,
                selectedID: self.canvas.inspectionPointerID ?? self.assignmentFocus.lastID), owner: self.window)
        }
        keyboard.contextCommands = {
            [KeyboardCommand(keys: L10n.text("Arrow keys"), action: L10n.text("Pan the level"), group: L10n.text("Camera")),
             KeyboardCommand(keys: L10n.text("V / S"), action: L10n.text("Review / save replay after a result"), group: L10n.text("Menus & results")),
             KeyboardCommand(keys: L10n.text("Return / Space"), action: L10n.text("Activate selected menu choice"), group: L10n.text("Menus & results")),
             KeyboardCommand(keys: ", / LT + B", action: L10n.text("Rewind the current run"), group: L10n.text("Gameplay")),
             KeyboardCommand(keys: ", / .", action: L10n.text("Step one tick; hold to scrub; release to pause"), group: L10n.text("Gameplay"))]
        }
        keyboard.hints = { [weak self] in self?.showLevelHints() }
        keyboard.settings = { [weak self] in self?.onShowSettings?() }
        keyboard.nextGraphics = { SequelArtworkPreference.setEnabled(!SequelArtworkPreference.enabled) }
        keyboard.graphicsName = {
            SequelArtworkPreference.enabled ? L10n.text("Macintosh-style 2x") : L10n.text("Original PC")
        }
        keyboard.djShuffle = { [weak self] in self?.shuffleMusic() }
        keyboard.playNextTune = { [weak self] in self?.playNextTune() }
        keyboard.pauseOnInterruption = { [weak self] in self?.audioSettings.pauseOnInterruption ?? true }
        keyboard.onInterruption = { [weak self] in self?.interruptGameplay() }
        keyboard.controllerEnabled = { [weak self] in self?.audioSettings.controllerEnabled ?? false }
        keyboard.controllerTapSpeed = { [weak self] in self?.audioSettings.controllerTapSpeed ?? true }
        keyboard.controllerMappings = { [weak self] in self?.audioSettings.controllerMappings ?? [:] }
        keyboard.controllerSwapSticks = { [weak self] in self?.audioSettings.controllerSwapSticks ?? false }
        keyboard.retry = { [weak self] in self?.retryLevel() }
        keyboard.rewind = { [weak self] in _ = self?.rewind(seconds: 2) }
        keyboard.controllerRewindHeld = { [weak self] held in
            guard let self else { return }
            if held { _ = self.beginContinuousRewind(advanceImmediately: false) }
            else if self.rewindHeld { self.endContinuousRewind() }
        }
        keyboard.step = { [weak self] direction in
            guard let self else { return }
            if direction < 0 { _ = self.rewind(seconds: 1.0 / Lemmings3Runtime.ticksPerSecond) }
            else if !self.stepForward(seconds: 1.0 / Lemmings3Runtime.ticksPerSecond) { self.singleStep() }
        }
        keyboard.endRun = { [weak self] in self?.confirmEndRun() }
        keyboard.pauseForHelp = { [weak self] in
            guard let self else { return {} }
            self.paused = true; self.saveCheckpoint(immediately: true); self.refresh()
            return { [weak self] in
                guard let self else { return }
                self.paused = true
                self.accumulator = 0; self.refresh()
            }
        }
        timelineTransport = makeTimelineTransport(for: window)
        music.loadLibrary(at: BundledGameResources.music("lemmings_3_music_mod_tsyu", in: GameResources.bundle)
            ?? dataRoot.deletingLastPathComponent().deletingLastPathComponent()
              .appendingPathComponent("Music/lemmings_3_music_mod_tsyu"))
        window.center()
        if let recovery, let saved = recovery.l3 {
            arcadeRunID = recovery.runID; arcadeProfileID = recovery.profileID; arcadeHotSeatID = recovery.hotSeatID
            try ExtraSkillMac.restore(recovery, level: arcadeLevel)
            usedRewind = recovery.usedRewind
            PrecisionZoomController.shared.start(attemptID: arcadeRunID, profileID: arcadeProfileID)
            syncPrecisionZoom()
            recoveryInputs = saved.inputs; recoveryProgress = saved.progress
            recoveryInitialHash = recovery.initialStateHash
            skillAssignments = saved.skillAssignments; toolUses = saved.toolUses
            selected = recovery.selectedSkill; paused = true
            canvas.restoreCamera(x: CGFloat(recovery.scrollX), y: CGFloat(recovery.scrollY))
            arcadeLevelSnapshot = arcadeLevel
            recordCollectionVisit()
            message = L10n.text("Saved run restored. Press Space when you are ready.")
        } else {
            beginReplay()
            if forumContext != nil && game.tick > 0 { paused = true; canvas.startCountdown.cancel() }
            else if !ArcadeStore.shared.hotSeatIsActive { canvas.startCountdown.arm() }
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        if recordsCampaignProgress, recovery == nil, let selection {
            UserDefaults.standard.set(selection.tribe.rawValue,
                forKey: ArcadeStore.shared.progressKey(
                    "nativeL3SelectedTribe.v1." + Self.storageIdentity(root)))
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    #if APP_INTEGRATION_TESTS
    func testGameplayQuickControls() throws {
        timer?.invalidate(); timer = nil; paused = true
        canvas.startCountdown.cancel(); canvas.menuRows = nil; refresh()
        let before = L3RunRecovery.stateHash(game)
        let selectedBefore = selected
        try validateGameplayQuickControls(gameplayKeyboard!, owner: window!, name: "lemmings3", statusFrames: {
            [self.canvas.statusReadoutFrame, self.canvas.gameMenuFrame].map {
                self.canvas.convert($0, to: self.window!.contentView!)
            }
        })
        try checkGameplayQuickControl(L3RunRecovery.stateHash(game) == before && selected == selectedBefore && paused,
            "Lemmings 3 quick controls changed the run")
        try testStatusReadability()
    }
    func testStatusReadability() throws {
        let readout = canvas.statusReadoutFrame
        if let bitmap = canvas.bitmapImageRepForCachingDisplay(in: readout) {
            canvas.cacheDisplay(in: readout, to: bitmap)
            let inked = (0..<bitmap.pixelsHigh).filter { y in
                (0..<min(bitmap.pixelsWide, bitmap.pixelsHigh * 4)).contains { x in
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                    return color.greenComponent > 0.55 && color.greenComponent > color.blueComponent
                }
            }.count
            let backingScale = CGFloat(bitmap.pixelsHigh) / readout.height
            try checkGameplayQuickControl(CGFloat(inked) / backingScale >= 12,
                "Lemmings 3 status text was less than 12 points high")
        } else {
            throw SequelDataError.invalid("Lemmings 3 status text could not be captured")
        }
    }
    func testWideGameplayPanel() throws {
        timer?.invalidate(); timer = nil; paused = true
        canvas.startCountdown.cancel(); canvas.menuRows = nil; refresh()
        var pressedSlots: [Int] = []
        let previous = canvas.onPanel
        canvas.onPanel = { slot, _ in pressedSlots.append(slot) }
        defer { canvas.onPanel = previous }
        try validateWideSequelPanel(canvas, owner: window!, name: "lemmings3", endSlot: 8, pressedSlots: { pressedSlots })
    }
    func testExtraSkillGrant() throws {
        func require(_ value: Bool, _ message: String) throws {
            if !value { throw SequelDataError.invalid(message) }
        }
        func buttons(_ view: NSView) -> [NSButton] {
            (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
        }
        GameScreen.shared.dismissAll()
        timer?.invalidate(); timer = nil
        let width = 128, height = 64
        var attributes = [UInt16](repeating: 0x1000, count: width * height)
        for y in 48..<height { for x in 0..<width { attributes[y * width + x] = 0x20 } }
        let base = try Lemmings3Runtime(configuration: .init(width: width, height: height,
            attributes: attributes, entrance: .init(x: 100, y: 40), exits: [.init(x: 110, y: 46)],
            total: 1, releaseInterval: 1000, releaseDelay: 1000,
            pickups: [.init(id: 0, tool: .bricks, x: 20, y: 48)], extras: [.init(x: 20, y: 47, direction: 1)]))
        initial = base; freshInitial = base; game = base; beginReplay()
        paused = true; canvas.menuRows = nil; canvas.startCountdown.cancel()
        game.step(); game.step(); manualCarrierID = 0
        syncPrecisionZoom(); refresh()
        guard let window, game.lemmings.first?.tool == .bricks else {
            throw SequelDataError.invalid("L3 extra-skill fixture did not collect its bricks")
        }
        let store = ArcadeStore.shared, attemptID = arcadeRunID, owner = arcadeProfileID
        let balance = store.records.extraSkills(profileID: owner).available
        try require(balance > 0 && extraSkillAvailable, "L3 earned bonus skill was unavailable")
        let originalQuantity = game.lemmings[0].quantity
        useExtraSkill()
        guard let page = GameScreen.shared.controllerPage(in: window),
              let use = buttons(page).first(where: { $0.title == L10n.text("Use bonus skill") }) else {
            throw SequelDataError.invalid("L3 did not open the extra-skill chooser")
        }
        try require(use.accessibilityPerformPress(), "L3 extra-skill action did not activate")
        try require(game.lemmings[0].quantity == originalQuantity + 1 && game.bonusTool == .bricks
            && game.bonusToolLemmingID == 0 && arcadeLevel.conditions?.bonusSkillID == "bricks" && paused,
            "L3 chooser did not grant exactly one held charge while paused")
        try require(store.records.extraSkills(profileID: owner).available == balance - 1
            && store.records.extraSkillSpent(attemptID: attemptID, profileID: owner) == "bricks"
            && !extraSkillAvailable && canvas.precisionStatus.bonusSkillUsed,
            "L3 grant did not spend once or retain its bonus marker")
        try require(recoveryInputs.filter { $0.action == "bonusTool" }.count == 1,
            "L3 grant was missing from its replay inputs")
        let replayed = try L3RunRecovery.replay(initial: base, inputs: recoveryInputs, through: game.tick)
        try require(L3RunRecovery.stateHash(replayed) == L3RunRecovery.stateHash(game),
            "L3 extra-skill replay changed the runtime")
        func checkpoint() -> RunRecovery {
            var result = RunRecovery(engine: "extra-skill-test", profileID: owner, runID: attemptID,
                dataSetID: "lemmings3", levelIndex: campaign.index,
                levelFingerprint: arcadeLevel.conditions!.levelFingerprint, initialStateHash: recoveryInitialHash,
                tick: game.tick, events: [], stateHash: L3RunRecovery.stateHash(game), usedRewind: usedRewind,
                nukeCount: 0, rewindCount: usedRewind ? 1 : 0, undoCount: 0, selectedSkill: selected,
                scrollX: 0, scrollY: 0)
            result.sourcePath = dataRoot.path
            result.l3 = .init(progress: campaign.progress, inputs: recoveryInputs,
                skillAssignments: skillAssignments, toolUses: toolUses)
            result.extraSkillUse = store.records.extraSkillUse(attemptID: attemptID, profileID: owner)
            return result
        }
        let decoded = try JSONDecoder().decode(RunRecovery.self, from: JSONEncoder().encode(checkpoint()))
        let restored = try decoded.l3!.restore(initial: base, checkpoint: decoded).game
        try require(restored.bonusTool == .bricks && restored.lemmings[0].quantity == originalQuantity + 1
            && decoded.extraSkillUse?.skill == "bricks", "L3 checkpoint lost its charge or spending evidence")
        useExtraSkill()
        try require(GameScreen.shared.controllerPage(in: window) == nil
            && store.records.extraSkills(profileID: owner).available == balance - 1,
            "L3 offered or spent a second bonus skill")
        let previousRewindPreference = audioSettings.replayMovesAfterRewind
        audioSettings.replayMovesAfterRewind = true
        defer { audioSettings.replayMovesAfterRewind = previousRewindPreference }
        try require(rewind(seconds: 1), "L3 bonus attempt could not rewind before its grant")
        syncPrecisionZoom()
        try require(!game.bonusSkillUsed && arcadeLevel.conditions?.bonusSkillID == "bricks"
            && !extraSkillAvailable && canvas.precisionStatus.bonusSkillUsed,
            "L3 rewind lost bonus provenance or allowed another grant")
        try require(try checkpoint().validated().extraSkillUse?.skill == "bricks",
            "L3 rewound checkpoint lost irreversible spending evidence")
        try require(stepForward(seconds: 1) && game.bonusTool == .bricks
            && skillAssignments["bonusTool"] == nil,
            "L3 forward replay counted the grant as an assigned skill")
        discardRewindOrigin()
        audioSettings.replayMovesAfterRewind = false
        try require(rewind(seconds: 1) && !canStepForward && !stepForward(seconds: 1),
            "L3 default rewind must not replay the abandoned bonus grant")
        restart()
        try require(arcadeRunID != attemptID && L3RunRecovery.stateHash(game) == L3RunRecovery.stateHash(base)
            && !game.bonusSkillUsed && arcadeLevel.conditions?.bonusSkillID == nil && paused
            && !canStepForward && !stepForward(seconds: 1)
            && store.records.extraSkills(profileID: owner).available == balance - 1,
            "L3 retry retained its bonus stock, changed its pause, or refunded the reward")
        print("PASS native L3 chooser charge, one spend, replay/checkpoint, rewind provenance and paused clean retry")
    }
    func testExitAndSequenceResult(won: Bool) throws {
        timer?.invalidate(); paused = true; canvas.startCountdown.cancel()
        try validateExitControl(gameplayKeyboard!, owner: window!, name: "lemmings3")
        try validateRecordNavigation(recordLevelChoices(), current: arcadeLevel, owner: window!, name: "lemmings3-pack")
        var attributes = [UInt16](repeating: 0, count: 128 * 96)
        for y in 48..<96 { for x in 0..<128 { attributes[y * 128 + x] = 0x20 } }
        let configuration = Lemmings3Runtime.Configuration(width: 128, height: 96, attributes: attributes,
            entrance: .init(x: 32, y: 32), exits: [.init(x: won ? 32 : 100, y: 47)],
            total: 1, releaseInterval: 1, releaseDelay: 0, timeLimit: won ? 20 : 1)
        var fixture = try Lemmings3Runtime(configuration: configuration)
        for _ in 0..<1000 where !fixture.isComplete { fixture.step() }
        try validateMusicRouting(fixture.isComplete && (fixture.saved > 0) == won, L10n.text("L3 completion fixture failed"))
        game = fixture; arcadeLevelSnapshot = rewardFixtureLevel("lemmings3"); arcadeReport = nil; arcadeRunID = UUID()
        recorded = false; refresh()
        try validateMusicRouting(ArcadeStore.shared.records.trolley.attempts.contains { $0.id == arcadeRunID }, L10n.text("L3 sequence result did not persist career stars"))
        completionGlow.advance(at: ProcessInfo.processInfo.systemUptime + 0.7)
        try validateMusicRouting(canvas.completionGlowAmount == (won ? 1 : 0), L10n.text("L3 result celebration state is wrong"))
        try validateCompletionGlow(canvas, name: "lemmings3-\(won)") { self.canvas.completionGlowAmount = $0 }
        canvas.completionGlowAmount = won ? 1 : 0
    }
    func testCollectionVisitAndRetry() throws {
        timer?.invalidate()
        guard let entry = LevelCollections.entry(attemptID: arcadeRunID), entry.identity.engine == .lemmings3,
              paused else { throw SequelDataError.invalid(L10n.text("L3 did not record its paused start")) }
        restart()
        guard LevelCollections.entry(attemptID: arcadeRunID)?.identity == entry.identity,
              paused, speedControl.multiplier == 1 else {
            throw SequelDataError.invalid(L10n.text("L3 retry lost its collection identity or pause"))
        }
        print(L10n.text("PASS native L3 visit and paused retry"))
    }
    func testInitialMusicRouting() throws {
        timer?.invalidate()
        try validateMusicRouting(!music.isRunning && !dj.isPlaying, L10n.text("L3 played music before audio configuration"))
        var settings = ClassicSettings()
        settings.music = .adaptiveDJ; settings.musicVolume = 0; settings.soundVolume = 0
        paused = true
        setAudioSettings(settings, muted: true)
        try validateMusicRouting(!dj.isPlaying && !music.isRunning, "Ready played the level track")
        paused = false
        playLevelMusic()
        try validateMusicRouting(dj.isPlaying && dj.currentURL != nil, L10n.text("L3 did not select its level music"))
        let track = dj.currentURL
        playLevelMusic()
        try validateMusicRouting(dj.currentURL == track && !dj.isCrossfading,
            L10n.text("L3 repeated a handover track selection"))
    }

    static func testHasEarnedEnding(root: URL) -> Bool { hasEarnedEnding(root: root) }

    func testRecoveryAdvance(ticks: Int) {
        timer?.invalidate(); timer = nil; canvas.startCountdown.cancel()
        for _ in 0..<ticks where !game.isComplete { advanceTick() }
    }

    func testRecoveryAssignBlocker(to id: Int) -> Bool {
        selected = 1
        let count = recoveryInputs.count
        applyAction(to: id, direction: .right)
        return recoveryInputs.count == count + 1
    }

    var testRecoverySnapshot: (game: Lemmings3Runtime, runID: UUID, paused: Bool, inputs: Int, selected: Int) {
        (game, arcadeRunID, paused, recoveryInputs.count, selected)
    }

    func testOpenIntroduction(automatic: Bool) {
        playOriginalMovie(.introduction, returnsToGameWhenFinished: automatic)
    }

    func testOpenEnding(afterDismiss: @escaping () -> Void) -> OriginalMoviePlayer? {
        playOriginalMovie(.ending, returnsToGameWhenFinished: true,
            automaticExitDestination: L10n.text("the library"), afterDismiss: afterDismiss)
        return originalMovie
    }

    func testRidiculousSpeed() throws {
        timer?.invalidate()
        canvas.menuRows = nil
        canvas.startCountdown.cancel()
        runMovie.discard()
        var settings = ClassicSettings()
        settings.music = .silent; settings.musicVolume = 0; settings.soundVolume = 0
        settings.ridiculousSpeedEnabled = true
        setAudioSettings(settings, muted: true)
        let now = ProcessInfo.processInfo.systemUptime
        for _ in 0..<5 { speedControl.step(1, at: now - 1) }
        speedControl.update(at: now, active: true)
        refresh()
        guard speedControl.multiplier == 25, canvas.speedLabel == "25×" else {
            throw SequelDataError.invalid("L3 did not apply the 25× preference")
        }
        let output = URL(fileURLWithPath: ".build/ridiculous-speed-renders")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let bitmap = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
        canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("l3-25x.png"))
        settings.ridiculousSpeedEnabled = false
        setAudioSettings(settings, muted: true)
        guard speedControl.multiplier <= 10 else {
            throw SequelDataError.invalid("L3 retained 25× after disabling the preference")
        }
        print("PASS L3 optional 25× preference, canvas label and disable clamp")
    }

    func testPauseLevelSkip() throws {
        timer?.invalidate(); canvas.menuRows = nil; canvas.startCountdown.cancel()
        audioSettings.modernControlsEnabled = false
        let before = campaign.index, owner = arcadeProfileID, level = arcadeLevel
        presentPauseMenu()
        let page = GameScreen.shared.controllerPage(in: window!)!
        try validatePauseSkipPage(page, owner: window!, name: "lemmings3", enabled: true)
        let skip = DialogKeyboardNavigation().controls(in: page).compactMap { $0 as? NSButton }.first { $0.title.hasPrefix("Skip level") }!
        skip.performClick(nil)
        guard campaign.index == before + 1, ArcadeStore.shared.records.hasSkipped(level, profileID: owner),
              ArcadeStore.shared.records.levelSkips(profileID: owner).available == 0 else {
            throw NSError(domain: "PauseSkip", code: 1)
        }
        GameScreen.shared.dismissAll()
    }
    func testPauseKeyboard() throws {
        timer?.invalidate()
        canvas.startCountdown.cancel(); canvas.menuRows = nil; paused = false
        defer { if let window { gameplayKeyboard?.bind(to: window) } }
        try validatePauseKeyboard(gameplayKeyboard!, name: "Lemmings 3", paused: { self.paused })
        try validateCursorPresets(name: "Lemmings 3",
            apply: { self.setAudioSettings($0, muted: true) }, current: { self.canvas.gameplayCursorStyle })
    }
    var testCampaignProgress: Lemmings3ClassicCampaign.Progress { campaign.progress }
    func testSelectionRendering() async throws {
        let inspectionSelection = canvas.inspectionSelectionAvailable
        defer { canvas.inspectionSelectionAvailable = inspectionSelection }
        canvas.inspectionSelectionAvailable = { false }
        timer?.invalidate(); canvas.confinePointer = false; audioSettings.confinePointer = false
        paused = true; canvas.startCountdown.cancel(); canvas.menuRows = nil
        for _ in 0..<120 { game.step() }
        refresh()
        if let id = game.lemmings.first(where: { $0.active })?.id { canvas.focusLemming(id) }
        present()
        try await validateSelectionCanvas(canvas, name: "lemmings3", effect: { self.canvas.selectionEffect },
            reduce: { self.canvas.reduceMotion = $0; self.canvas.reduceFlashes = $0 },
            hdEffects: { self.canvas.hdEffectsEnabled = $0 },
            style: { choice in
                var settings = self.audioSettings; settings.lemmingSelectionStyle = choice
                self.setAudioSettings(settings, muted: true)
            }, refocus: { if let id = self.game.lemmings.first(where: { $0.active })?.id { self.canvas.focusLemming(id) } },
            advance: { self.game.step(); self.game.step(); self.refresh() })
    }
    func testTimelinePanel() throws {
        canvas.menuRows = nil
        if let keyboard = gameplayKeyboard {
            try validateCameraKeyboard(keyboard, name: "lemmings3")
            if let window { keyboard.bind(to: window) }
        }
        try validateTimelineCanvas(canvas, timeline: canvas.timeline, name: "lemmings3",
            tick: { self.game.tick }, paused: { self.paused })
    }
    #endif

    func present() {
        showWindow(nil); window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(canvas)
        if playsOpeningStory {
            playsOpeningStory = false
            playOriginalMovie(.introduction, returnsToGameWhenFinished: true)
        }
    }
    static func browserLevels(root: URL) throws -> [BrowserLevel] {
        try browserLevels(root: root, progressData: browserProgressData(root: root))
    }

    static func browserProgressData(root: URL) -> [Int: Data] {
        Dictionary(uniqueKeysWithValues: Lemmings3ClassicCampaign.Tribe.allCases.compactMap { tribe in
            let key = ArcadeStore.shared.progressKey(
                "nativeL3\(tribe.title)Preview.v1." + storageIdentity(root))
            return UserDefaults.standard.data(forKey: key).map { (tribe.rawValue, $0) }
        })
    }

    struct BrowserCatalogue: Sendable {
        let levels: [BrowserLevel]
        let campaigns: [Int: Lemmings3ClassicCampaign]
    }
    nonisolated private static let browserCache = GameAssetCache<BrowserCatalogue>(capacity: 4)

    nonisolated static func browserLevels(root: URL, progressData: [Int: Data]) throws -> [BrowserLevel] {
        let catalogue = try browserCatalogue(root: root)
        return applyingBrowserProgress(progressData, to: catalogue.levels, campaigns: catalogue.campaigns)
    }

    nonisolated static func browserCatalogue(root: URL) throws -> BrowserCatalogue {
        var result: [BrowserLevel] = []
        var campaigns: [Int: Lemmings3ClassicCampaign] = [:]
        guard let rootRevision = FanLevelLibrary.directoryFingerprint(root) else {
            throw SequelDataError.invalid(L10n.text("The Lemmings 3 game data could not be verified."))
        }
        let cacheKey = root.standardizedFileURL.path + ":" + rootRevision
        if let cached = browserCache.value(for: cacheKey) {
            return cached
        }
        for tribe in Lemmings3ClassicCampaign.Tribe.allCases {
            try Task.checkCancellation()
            let bankKey = GameAssetCache<DecodedAssets>.bundledKey(root).map { $0 + ":\(tribe.rawValue)" }
            let bank = bankKey.flatMap { decodedCache.value(for: $0) }
            let campaign = try bank?.campaign ?? Lemmings3ClassicCampaign(root: root, tribe: tribe)
            campaigns[tribe.rawValue] = campaign
            let style = try bank?.style ?? Lemmings3Style(
                directory: root.appendingPathComponent("STYLES"), number: tribe.rawValue)
            var availability: [Bool] = bank?.availability.map { $0 == nil } ?? []
            for entry in bank == nil ? campaign.levels : [] {
                try Task.checkCancellation()
                guard let permanent = try? Lemmings3Objects(data: Data(contentsOf:
                        root.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS",
                            entry.permanentObjectsReference)))),
                      let temporary = try? Lemmings3Objects(data: Data(contentsOf:
                        root.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS",
                            entry.temporaryObjectsReference)))),
                      (try? Lemmings3Runtime(
                        level: entry, style: style, permanent: permanent, temporary: temporary)) != nil
                else { availability.append(false); continue }
                availability.append(true)
            }
            for level in campaign.levels.indices {
                try Task.checkCancellation()
                let selection = LevelSelection(tribe: tribe, level: level)
                let levelID = SHA256.hash(data: campaign.levels[level].rawData)
                    .map { String(format: "%02x", $0) }.joined()
                let sourceRevision = try LevelPreviewSource.lemmings3(
                    root: root, selection: selection, expectedLevelID: levelID)
                    .sourceRevision(rootRevision: rootRevision)
                result.append(BrowserLevel(
                    selection: selection,
                    levelID: levelID,
                    sourceRevision: sourceRevision,
                    isAvailable: availability[level],
                    isCompleted: false))
            }
        }
        let catalogue = BrowserCatalogue(levels: result, campaigns: campaigns)
        browserCache.insert(catalogue, for: cacheKey)
        return catalogue
    }

    nonisolated static func applyingBrowserProgress(_ progressData: [Int: Data], to levels: [BrowserLevel],
                                                   campaigns: [Int: Lemmings3ClassicCampaign]) -> [BrowserLevel] {
        var restored = campaigns
        for (tribe, data) in progressData {
            guard var campaign = restored[tribe],
                  let progress = try? JSONDecoder().decode(Lemmings3ClassicCampaign.Progress.self, from: data)
            else { continue }
            try? campaign.restore(progress)
            restored[tribe] = campaign
        }
        return levels.map { level in
            BrowserLevel(selection: level.selection, levelID: level.levelID, sourceRevision: level.sourceRevision,
                isAvailable: level.isAvailable,
                isCompleted: (restored[level.selection.tribe.rawValue]?.completed[level.selection.level] ?? 0) > 0)
        }
    }
    func showLearningHints() {
        paused = true; accumulator = 0
        showLevelHints()
    }
    func showLevelHints() {
        guard forumContext == nil else { return }
        guard let window else { return }
        let deck = LevelHintDeck.practice(title: "\(campaign.tribe.title) \(campaign.index + 1)", skills: [], chronicles: true)
        paused = true; accumulator = 0; saveCheckpoint(immediately: true); refresh()
        LevelHintWindow.shared.show(deck, owner: window, onDismiss: { [weak self] in
            guard let self else { return }
            self.paused = true
            self.accumulator = 0; self.lastTime = ProcessInfo.processInfo.systemUptime; self.refresh()
        })
    }
    private func interruptGameplay() {
        saveCheckpoint(immediately: true)
        guard !game.isComplete else { return }
        paused = true; accumulator = 0; lastTime = ProcessInfo.processInfo.systemUptime
        userPausedMusic = false; music.suspendOutput(); dj.suspendOutput()
        canvas.capturePointer(active: false)
        refresh()
    }
    func windowWillClose(_ notification: Notification) { stop() }
    func stop() {
        haptics.reset()
        resultMusic.retire()
        manualDJHandoff.cancel()
        gameplayKeyboard?.removeNavigationControl()
        saveCheckpoint(immediately: true)
        canvas.capturePointer(active: false)
        NotificationCenter.default.removeObserver(self, name: SequelArtworkPreference.changed, object: nil)
        NotificationCenter.default.removeObserver(self, name: GameArtworkSkin.changed, object: nil)
        timer?.invalidate(); timer = nil; forwardTimer?.invalidate(); forwardTimer = nil
        runMovie.discard(); warningSound.stop(); music.stop(); dj.stop(); save()
        originalMovie?.close(); originalMovie = nil
    }
    func suspendAudioOutput() {
        haptics.pause()
        saveCheckpoint(immediately: true)
        music.suspendOutput()
        dj.suspendOutput()
        warningSound.suspendOutput()
        warningSound.silence()
    }
    func resumeAudioOutput() throws {
        try warningSound.resumeOutput()
        if paused && !canvas.startCountdown.isActive && !game.isComplete {
            music.suspendOutput(rhythmOnly: userPausedMusic && audioSettings.pauseMusicBeatOnly, immediately: !audioSettings.gameplayMusicMotionEnabled)
            dj.suspendOutput(rhythmOnly: userPausedMusic && audioSettings.pauseMusicBeatOnly, immediately: !audioSettings.gameplayMusicMotionEnabled)
        } else { try music.resumeOutput(vinylSpinUp: audioSettings.gameplayMusicMotionEnabled); dj.resumeOutput(vinylSpinUp: audioSettings.gameplayMusicMotionEnabled) }
    }
    private func updateUserMusicPause() {
        userPausedMusic = paused
        if paused {
            music.suspendOutput(rhythmOnly: audioSettings.pauseMusicBeatOnly, immediately: !audioSettings.gameplayMusicMotionEnabled)
            dj.suspendOutput(rhythmOnly: audioSettings.pauseMusicBeatOnly, immediately: !audioSettings.gameplayMusicMotionEnabled)
        } else {
            try? music.resumeOutput(vinylSpinUp: audioSettings.gameplayMusicMotionEnabled); dj.resumeOutput(vinylSpinUp: audioSettings.gameplayMusicMotionEnabled)
        }
    }
    func refreshMusicMute() {
        let muted = movieMusicMuted || audioSettings.music == .silent
            || GameScreen.shared.isLoadingIntroMusicPlaying
        music.setMuted(muted)
        dj.setMuted(muted)
    }
    func refreshMotion() {
        let effects = audioSettings.presentation(systemReduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if canvas.reduceMotion != effects.reduceMotion { canvas.reduceMotion = effects.reduceMotion }
        canvas.fullScreenHDRFlashes = effects.cinematicExplosionsEnabled
    }

    func setAudioSettings(_ settings: ClassicSettings, muted: Bool) {
        ArcadeWindow.shared.arcadeView.onReadySound = { [weak self] in self?.playReadySound() }
        let sourceChanged = !audioConfigured || audioSettings.music != settings.music
        audioConfigured = true
        if audioSettings.replayMovesAfterRewind && !settings.replayMovesAfterRewind { discardRewindOrigin() }
        audioSettings = settings
        movieMusicMuted = muted
        if let root = GameResources.resourceURL?.appendingPathComponent("Music") {
            dj.load(soundtracks: SoundtrackPlayer.djSoundtracks(at: root), catalogueRoot: root)
        }
        speedControl.musicMotionEnabled = settings.gameplayMusicMotionEnabled
        speedControl.variableEnabled = settings.modernControlsEnabled && settings.variableSpeedEnabled
        speedControl.ridiculousEnabled = settings.ridiculousSpeedEnabled
        warningSound.setMuted(muted || settings.sound == .silent)
        warningSound.setVolume(settings.soundVolume)
        warningSound.setBottomFallSounds(settings.bottomFallSounds)
        try? warningSound.start()
        musicGain = Float(settings.musicVolume)
        music.setVolume(settings.musicVolume)
        dj.setEnhancements(settings.musicStyle == .modern ? .modern : .faithful)
        dj.setVolume(settings.musicVolume)
        refreshMusicMute()
        if music.usesModernPreset != (settings.musicStyle == .modern) {
            music.setEnhancements(settings.musicStyle == .modern ? .modern : .faithful)
        }
        if sourceChanged {
            needsAttemptMusic = true
            playLevelMusic()
        }
        if userPausedMusic && paused { updateUserMusicPause() }
        canvas.confinePointer = settings.confinePointer
        refreshMotion()
        canvas.scrollWheelZoomEnabled = settings.scrollWheelZoomEnabled
        canvas.reduceFlashes = settings.reduceFlashes
        canvas.hdEffectsEnabled = settings.hdEffectsEnabled
        canvas.gameplayCursorStyle = settings.gameplayCursorStyle
        canvas.showReticleCount = settings.showReticleCount
        canvas.skillCursorIconSize = settings.skillCursorIconSize
        canvas.lemmingSelectionStyle = settings.lemmingSelectionStyle
        canvas.favorApproachingLemmings = settings.favorApproachingLemmings
        canvas.favorBombBlockers = settings.favorBombBlockers
        canvas.favorBuilders = settings.favorBuilders
    }

    private func refreshPlayerControls() {
        let owner = ArcadeStore.shared.playingProfileID
        guard settingsProfileID != owner else { return }
        settingsProfileID = owner
        let baseline = UserDefaults.standard.data(forKey: "ClassicSettings").flatMap { try? JSONDecoder().decode(ClassicSettings.self, from: $0) } ?? ClassicSettings()
        let updated = PlayerControlSettings.load(from: .standard, profileID: owner, legacy: baseline).applying(to: audioSettings)
        GameAccessibility.interfaceSize = updated.interfaceSize
        if audioConfigured { setAudioSettings(updated, muted: movieMusicMuted) }
        else { audioSettings = updated }
    }

    private func shuffleMusic() {
        guard canvas.menuRows == nil, !paused, !game.isComplete, !userPausedMusic, !movieMusicMuted,
              !music.muted, audioSettings.music != .silent, audioSettings.musicVolume > 0,
              NSApp.isActive, !GameScreen.shared.isPresented else { return }
        shuffleSoundtrack(scope: audioSettings.djShuffleScope)
    }

    private func playNextTune() {
        guard NSApp.isActive, !userPausedMusic, !movieMusicMuted, !music.muted,
              audioSettings.music != .silent, audioSettings.musicVolume > 0 else { return }
        guard !(canvas.menuRows == nil && paused) else { return }
        shuffleSoundtrack(scope: .allTracks)
    }

    private func shuffleSoundtrack(scope: SoundtrackCatalogue.ShuffleScope) {
        if dj.isPlaying { _ = dj.shuffle(scope: scope); return }
        guard let root = GameResources.resourceURL?.appendingPathComponent("Music") else { return }
        var pools = SoundtrackPlayer.djSoundtracks(at: root, seasonal: false)
        for (name, urls) in SoundtrackPlayer.djSoundtracks(at: root, seasonal: true) { pools[name, default: []].append(contentsOf: urls) }
        dj.load(soundtracks: pools, catalogueRoot: root)
        guard music.isOutputRunning, let source = music.currentURL else { return }
        dj.setVolume(0)
        guard dj.shuffle(from: source, scope: scope, identity: arcadeRunID.uuidString,
            fallbackTrackID: "lemmings3." + source.deletingPathExtension().lastPathComponent.lowercased()) else {
            dj.setVolume(audioSettings.musicVolume); return
        }
        manualDJHandoff.start(volume: { [weak self] in self?.audioSettings.musicVolume ?? 0 },
            suspended: { [weak self] in !NSApp.isActive || (self?.canvas.menuRows == nil && self?.paused != false) },
            legacyGain: { [weak self] in self?.music.setVolume($0) },
            incomingGain: { [weak self] in self?.dj.setVolume($0) },
            stopLegacy: { [weak self] in self?.music.stop() })
    }

    private func playLevelMusic() {
        guard audioConfigured, !paused, !game.isComplete, canvas.menuRows == nil else { return }
        needsAttemptMusic = false
        manualDJHandoff.cancel()
        music.setVolume(audioSettings.musicVolume)
        dj.setVolume(audioSettings.musicVolume)
        let prefix = MobileMusicAssignment.lemmings3Modules(for: campaign.tribe).prefix.uppercased()
        let tracks = music.library.filter { $0.lastPathComponent.uppercased().hasPrefix(prefix) }
        let assigned = tracks.isEmpty ? nil : tracks[campaign.index % tracks.count]
        if dj.startDownloadedTrack(attempt: arcadeRunID, matching: assigned.map {
            "lemmings3." + $0.deletingPathExtension().lastPathComponent.lowercased()
        }, enabled: audioSettings.music != .silent && !userPausedMusic && audioSettings.musicVolume > 0) {
            dj.setCelebrationAlternates(audioSettings.djIncludesOtherSoundtracks)
            music.stop()
            return
        }
        if LixSoundtrack.isSelected(audioSettings.music, storeEdition: AppDistribution.isStore,
            gameMusicAvailable: !music.library.isEmpty) {
            music.stop()
            LixSoundtrack.start(player: dj, resources: Bundle.main.resourceURL,
                position: campaign.index, identity: arcadeRunID.uuidString,
                preferRemixes: audioSettings.music != .remix(name: "Lix"))
            return
        }
        guard let url = assigned else { return }
        if audioSettings.music == .adaptiveDJ {
            let musicRoot = GameResources.directory("Music") ?? url.deletingLastPathComponent().deletingLastPathComponent()
            dj.load(soundtracks: SoundtrackPlayer.djSoundtracks(at: musicRoot), catalogueRoot: musicRoot)
            let showcaseIndex = learningResultActions == nil ? LevelMusicSelection.lemmings3ShowcaseIndex(
                tribe: campaign.tribe, level: campaign.index, openingCount: tracks.count) : nil
            if dj.startJourney(trackID: "lemmings3." + url.deletingPathExtension().lastPathComponent.lowercased(),
                cycle: campaign.index / tracks.count, identity: arcadeRunID.uuidString, fallback: url,
                includeAlternates: audioSettings.djIncludesOtherSoundtracks, showcaseIndex: showcaseIndex) {
                music.stop()
                return
            }
        }
        dj.stop()
        try? music.start()
        _ = music.play(url: url)
    }
    @objc private func toggleArtwork() { SequelArtworkPreference.setEnabled(!SequelArtworkPreference.enabled) }
    @objc private func artworkChanged() {
        do { try canvas.refreshArtwork() }
        catch { message = L10n.text("Artwork could not be loaded: \(error)") }
        refresh()
    }
    @objc private func characterArtworkChanged() { canvas.refreshCharacterArtwork() }
    nonisolated static func savedCompletion(root: URL, progressData: [Int: Data],
        journeyWins: Set<LevelCatalogueIdentity> = []) -> Int {
        Lemmings3ClassicCampaign.Tribe.allCases.reduce(0) { count, tribe in
            guard !Task.isCancelled,
                var campaign = try? Lemmings3ClassicCampaign(root: root, tribe: tribe) else { return count }
            if let data = progressData[tribe.rawValue],
               let saved = try? JSONDecoder().decode(Lemmings3ClassicCampaign.Progress.self, from: data) {
                try? campaign.restore(saved)
            }
            return count + campaign.levels.indices.filter { index in
                if campaign.completed[index] != nil { return true }
                guard !journeyWins.isEmpty else { return false }
                let fingerprint = SHA256.hash(data: campaign.levels[index].rawData)
                    .map { String(format: "%02x", $0) }.joined()
                return journeyWins.contains(.init(engine: .lemmings3,
                    packID: "chronicles-\(tribe.rawValue)", levelID: "\(index):\(fingerprint)"))
            }.count
        }
    }

    private static func hasEarnedEnding(root: URL) -> Bool {
        Lemmings3ClassicCampaign.Tribe.allCases.allSatisfy { tribe in
            guard var campaign = try? Lemmings3ClassicCampaign(root: root, tribe: tribe) else { return false }
            let key = ArcadeStore.shared.progressKey("nativeL3\(tribe.title)Preview.v1." + storageIdentity(root))
            guard let data = UserDefaults.standard.data(forKey: key),
                  let saved = try? JSONDecoder().decode(Lemmings3ClassicCampaign.Progress.self, from: data),
                  (try? campaign.restore(saved)) != nil else { return false }
            return campaign.hasCompletedTribe
        }
    }

    @objc private func togglePause() {
        if canvas.startCountdown.isActive {
            canvas.startCountdown.cancel(); paused = true; accumulator = 0; updateUserMusicPause(); refresh(); return
        }
        saveCheckpoint(immediately: true)
        let wasPaused = paused; paused.toggle(); accumulator = 0
        updateUserMusicPause()
        if wasPaused { discardRewindOrigin() }
        refresh()
    }
    @objc private func singleStep() { canvas.startCountdown.cancel(); paused = true; updateUserMusicPause(); advanceTick(); refresh() }
    private func beginContinuousRewind(advanceImmediately: Bool = true) -> Bool {
        guard forumContext == nil, game.tick > 0, !rewindHeld else { return false }
        if audioSettings.replayMovesAfterRewind { captureRewindOrigin() }
        rewindHeld = true
        rewindTimer?.invalidate()
        rewindTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.rewind(seconds: 0.20) else { self?.endContinuousRewind(); return }
            }
        }
        guard !advanceImmediately || rewind(seconds: 0.20) else { endContinuousRewind(); return false }
        return true
    }
    private func endContinuousRewind() {
        rewindHeld = false
        rewindTimer?.invalidate()
        rewindTimer = nil
    }
    private var canStepForward: Bool {
        game.tick < (rewindOriginState?.tick ?? game.tick) && !rewindHeld
    }
    private func beginContinuousStepForward(advanceImmediately: Bool = true) -> Bool {
        guard canStepForward, !forwardHeld else { return false }
        forwardHeld = true
        forwardTimer?.invalidate()
        forwardTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.stepForward(seconds: 0.20) else { self?.endContinuousStepForward(); return }
            }
        }
        guard !advanceImmediately || stepForward(seconds: 0.20) else {
            endContinuousStepForward()
            return false
        }
        return true
    }
    private func endContinuousStepForward() {
        forwardHeld = false
        forwardTimer?.invalidate()
        forwardTimer = nil
    }

    private func makeTimelineTransport(for window: NSWindow) -> TimelineKeyTransport {
        TimelineKeyTransport(window: window,
            canStartBackward: { [weak self] in
                guard let self else { return false }
                return self.canvas.menuRows == nil && self.game.tick > 0
            },
            stepBackward: { [weak self] in self?.rewind(seconds: 1.0 / Lemmings3Runtime.ticksPerSecond) ?? false },
            beginBackward: { [weak self] in self?.beginContinuousRewind(advanceImmediately: false) ?? false },
            endBackward: { [weak self] in self?.endContinuousRewind() },
            canStartForward: { [weak self] in self?.canStepForward ?? false },
            stepForward: { [weak self] in self?.stepForward(seconds: 1.0 / Lemmings3Runtime.ticksPerSecond) ?? false },
            beginForward: { [weak self] in self?.beginContinuousStepForward(advanceImmediately: false) ?? false },
            endForward: { [weak self] in self?.endContinuousStepForward() })
    }
    private func discardRewindOrigin() {
        endContinuousStepForward()
        rewindOriginState = nil
        rewindOriginInputs = []
    }
    private func playRewindMusic() {
      music.playRewind(); dj.playRewind()
    }

    private func captureRewindOrigin() {
        guard rewindOriginState == nil else { return }
        rewindOriginState = game; rewindOriginInputs = recoveryInputs
        rewindOriginAssignments = skillAssignments; rewindOriginToolUses = toolUses
    }
    private func cancelRewindToOrigin() -> Bool {
        guard let origin = rewindOriginState, game.tick != origin.tick else { return false }
        endContinuousRewind()
        game = origin; recoveryInputs = rewindOriginInputs
        skillAssignments = rewindOriginAssignments; toolUses = rewindOriginToolUses
        rewindOriginState = nil; rewindOriginInputs = []
        pendingTool = nil; canvas.directionPoint = nil; assignmentFocus.rewind(to: origin.tick)
        canvas.assignmentHighlight.clear(); warningSound.silence()
        paused = true; accumulator = 0; updateUserMusicPause(); refresh(); saveCheckpoint(immediately: true)
        return true
    }
    @discardableResult
    private func rewind(seconds: Double) -> Bool {
        guard forumContext == nil else { return false }
        guard game.tick > 0 else { return false }
        if audioSettings.replayMovesAfterRewind { captureRewindOrigin() }
        let target = max(0, game.tick - Int((seconds * Lemmings3Runtime.ticksPerSecond).rounded()))
        guard target < game.tick else { return false }
        let prefix = recoveryInputs.prefix { $0.tick <= target }
        canvas.prepareRewindEffects()
        do {
            game = try L3RunRecovery.replay(initial: initial, inputs: Array(prefix), through: target)
            try rebuildReplayStatistics(Array(prefix))
        } catch {
            message = L10n.text("Could not rewind this run: \(error)")

            return false
        }
        canvas.finishRewindEffects(game)
        recoveryInputs = Array(prefix)
        usedRewind = true
        paused = true; accumulator = 0; pendingTool = nil; canvas.directionPoint = nil
        updateUserMusicPause()
        assignmentFocus.rewind(to: target); canvas.assignmentHighlight.clear(); warningSound.silence(); warningSound.playRewindScrub(); playRewindMusic()
        refresh(); saveCheckpoint(immediately: true)
        gameplayKeyboard?.showControlTip(.rewind)

        return true
    }
    @discardableResult
    private func stepForward(seconds: Double) -> Bool {
        guard forumContext == nil else { return false }
        guard let origin = rewindOriginState, game.tick < origin.tick else { return false }
        let target = min(origin.tick, game.tick + Int((seconds * Lemmings3Runtime.ticksPerSecond).rounded()))
        guard target > game.tick else { return false }
        let prefix = rewindOriginInputs.prefix { $0.tick <= target }
        do {
            game = try L3RunRecovery.replay(initial: initial, inputs: Array(prefix), through: target)
            try rebuildReplayStatistics(Array(prefix))
        } catch {
            message = L10n.text("Could not move forward through this run: \(error)")

            return false
        }
        recoveryInputs = Array(prefix)
        paused = true; accumulator = 0; pendingTool = nil; canvas.directionPoint = nil
        updateUserMusicPause()
        assignmentFocus.rewind(to: target); canvas.assignmentHighlight.clear(); warningSound.silence()
        refresh(); saveCheckpoint(immediately: true)

        return true
    }
    private func rebuildReplayStatistics(_ inputs: [L3RunRecovery.Input]) throws {
        var probe = initial
        var assignments: [String: Int] = [:]
        var tools: [String: Int] = [:]
        for input in inputs {
            while probe.tick < input.tick && !probe.isComplete { probe.step() }
            guard probe.tick == input.tick, !probe.isComplete else { throw RunRecoveryError.invalid }
            if Lemmings3Runtime.Action(rawValue: input.action) != nil {
                assignments[input.action, default: 0] += 1
            }
            if input.action == "use", let id = input.lemming,
               let tool = probe.lemmings.first(where: { $0.id == id })?.tool {
                tools[String(describing: tool), default: 0] += 1
            }
            L3RunRecovery.apply(input, to: &probe)
        }
        skillAssignments = assignments
        toolUses = tools
    }
    @objc private func toggleFast() { speedControl.tap(); refresh() }
    @objc private func confirmEndRun() {
        guard forumContext == nil || forumRun?.rules.allowsAbort == true else { return }
        guard !game.isComplete, !GameScreen.shared.isPresented else { return }
        GameScreen.shared.confirm(L10n.text("End this run?"),
            detail: L10n.text("Active lemmings will be lost. Rescued lemmings and reserves will be retained."),
            actionTitle: L10n.text("End run"), owner: window) { [weak self] in
                guard let self else { return }
                if self.forumContext != nil {
                    guard self.forumRun?.apply(.init(tick: self.game.tick, action: "abort", lemming: nil)) == true,
                          let native = self.forumRun?.game else { return }
                    self.game = native
                } else { self.game.abort() }
                self.paused = true; self.accumulator = 0; self.refresh()
            }
    }
    /// A retry brakes the music like a record stopped by hand, then restarts.
    private func retryLevel() {
        music.vinylStop()
        dj.vinylStop()
        restart()
        music.vinylRelease()
        dj.vinylRelease()
    }
    @objc private func restart() {
        saveCheckpoint(immediately: true, waitForDisk: false)
        speedControl.newLevel()
        if let forumContext {
            guard let run = try? Lemmings3ForumSession(source: forumContext.source, rules: forumContext.event.entry.rules, eventID: forumContext.event.leaderboardID) else { return }
            forumRun = run; freshInitial = run.game
        }
        canvas.menuRows = nil; pendingTool = nil; manualCarrierID = nil; canvas.directionPoint = nil; initial = freshInitial; game = initial; beginReplay(); recorded = false; playsEndingAfterThisResult = false; canvas.startCountdown.arm(); paused = true; accumulator = 0; canvas.resetCamera(campaign.levels[campaign.index]); message = L10n.text("Choose an action. Bricks and spades ask for a direction. Arrow keys move the camera."); refresh() }
    private func save() {
        guard recordsCampaignProgress else { return }
        if let data = try? JSONEncoder().encode(campaign.progress) {
            UserDefaults.standard.set(data, forKey: progressKey)
            ArcadeStore.shared.notifyProgressChanged()
        }
    }
    @objc private func chooseTribe() {
        guard forumContext == nil, onSequenceContinue == nil else { return }
        guard let tribe = Lemmings3ClassicCampaign.Tribe(rawValue: menuTribe + 1), tribe != campaign.tribe else { return }
        do {
            var session = try Self.session(root: dataRoot, tribe: tribe, restoresCampaignProgress: recordsCampaignProgress)
            try session.campaign.select(menuLevel)
            let level = session.campaign.levels[session.campaign.index]
            let perm = try Lemmings3Objects(data: Data(contentsOf: dataRoot.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", level.permanentObjectsReference))))
            let temp = try Lemmings3Objects(data: Data(contentsOf: dataRoot.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", level.temporaryObjectsReference))))
            let replacement = try Lemmings3Runtime(level: level, style: session.style, permanent: perm,
                temporary: temp, total: session.campaign.population).withAttemptScoring()
            let scene = try Lemmings3Scene(level: level, style: session.style, permanent: perm, temporary: temp)
            try canvas.load(scene: scene, style: session.style, permanent: perm, temporary: temp, sprites: session.sprites, root: dataRoot, terrainStyle: level.style)
            save()
            style = session.style; sprites = session.sprites; availability = session.availability; progressKey = session.progressKey
            campaign = session.campaign; initial = replacement; freshInitial = replacement
            if recordsCampaignProgress {
                UserDefaults.standard.set(tribe.rawValue, forKey: ArcadeStore.shared.progressKey(
                    "nativeL3SelectedTribe.v1." + Self.storageIdentity(dataRoot)))
            }
            window?.title = L10n.text("\(Lemmings3Brand.current.displayName) — \(tribe.title) \(campaign.index + 1)")
            restart()
        } catch {
            message = String(describing: error); refresh()
        }
    }
    @objc private func chooseLevel() {
        guard forumContext == nil, onSequenceContinue == nil else { return }
        var proposed = campaign
        do { try proposed.select(menuLevel); try load(proposed) }
        catch { message = String(describing: error); refresh() }
    }
    @objc private func advance() {
        guard recordsCampaignProgress else { return }
        if playsEndingAfterThisResult {
            playsEndingAfterThisResult = false
            playOriginalMovie(.ending, returnsToGameWhenFinished: true,
                automaticExitDestination: usesSharedWindow ? L10n.text("the library") : L10n.text("the menu")) { [weak self] in
                guard let self else { return }
                if let onCampaignCompleted = self.onCampaignCompleted { onCampaignCompleted() }
                else if self.usesSharedWindow { self.onReturnToLibrary?() }
                else { self.showGameMenu() }
            }
            return
        }
        var proposed = campaign
        guard proposed.advance(after: game), availability[proposed.index] == nil else { return }
        do { try load(proposed) } catch { message = String(describing: error); refresh() }
    }
    nonisolated private static func objects(for level: Lemmings3Level, root: URL, fan: SequelFanPack.Level?)
      throws -> (Lemmings3Objects, Lemmings3Objects) {
        if let fan {
            guard let permanent = fan.permanentObjects, let temporary = fan.temporaryObjects else {
                throw SequelFanPack.Failure.missingObjects(fan.missingObjects)
            }
            return try (Lemmings3Objects(data: permanent), Lemmings3Objects(data: temporary))
        }
        return try (
            Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", level.permanentObjectsReference)))),
            Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", level.temporaryObjectsReference)))))
    }

    private func load(_ proposed: Lemmings3ClassicCampaign) throws {
        let level = proposed.levels[proposed.index]
        let perm = try Lemmings3Objects(data: Data(contentsOf: dataRoot.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", level.permanentObjectsReference))))
        let temp = try Lemmings3Objects(data: Data(contentsOf: dataRoot.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", level.temporaryObjectsReference))))
        let replacement = try Lemmings3Runtime(level: level, style: style, permanent: perm,
            temporary: temp, total: proposed.population).withAttemptScoring()
        let scene = try Lemmings3Scene(level: level, style: style, permanent: perm, temporary: temp)
        try canvas.load(scene: scene, style: style, permanent: perm, temporary: temp, sprites: sprites, root: dataRoot, terrainStyle: level.style)
        campaign = proposed; initial = replacement; freshInitial = replacement; save()
        window?.title = L10n.text("\(Lemmings3Brand.current.displayName) — \(campaign.tribe.title) \(campaign.index + 1)")
        restart()
    }
    private func assign(x: Int, y: Int) {
        guard let picked = canvas.target(x: x, y: y, selected: selected) else { return }
        if selected == 3 && (picked.tool == .bricks || picked.tool == .spade) {
            pendingTool = picked.id
            canvas.directionPoint = CGPoint(x: picked.x, y: picked.y)
            canvas.needsDisplay = true
            return
        }
        applyAction(to: picked.id, direction: .right)
    }
    private func selectCarrier(x: Int, y: Int) {
        manualCarrierID = game.carrier(x: x, y: y, after: manualCarrierID)?.id
        canvas.manualCarrierID = manualCarrierID
        refresh()
    }
    private func applyAction(to id: Int, direction: Lemmings3Runtime.Direction) {
        guard let lem = game.lemmings.first(where: { $0.id == id && $0.active }) else { return }
        let action = Lemmings3Runtime.Action.allCases[selected]
        let previousSoundState = Lemmings3SoundCue.Snapshot(game)
        let accepted: Bool
        if forumRun != nil {
            accepted = forumRun?.apply(.init(tick: game.tick, action: action.rawValue, lemming: id,
                direction: action == .use ? direction.rawValue : nil)) == true
            if accepted, let native = forumRun?.game { game = native }
        } else { accepted = action == .use ? game.useTool(to: id, direction: direction) : game.assign(action, to: id) }
        if accepted {
            if rewindOriginState != nil { discardRewindOrigin() }
            recoveryInputs.append(.init(tick: game.tick, action: action.rawValue, lemming: id,
                direction: action == .use ? direction.rawValue : nil, tool: action == .use ? lem.tool?.rawValue : nil))
            assignmentFocus.record(id: id, skill: selected, tick: game.tick)
            canvas.didAssign(to: id)
            warningSound.play(action == .use && lem.tool == .bomb ? .ohNo : .assignSkill, at: GameplaySoundPoint(x: Double(lem.x), y: Double(lem.y)))
            warningSound.play(Lemmings3SoundCue.positionedCues(before: previousSoundState, after: .init(game)))
            skillAssignments[action.rawValue, default: 0] += 1
            if action == .use, let tool = lem.tool { toolUses[String(describing: tool), default: 0] += 1 }
            canvas.assignmentHighlight.clearNotice()
            message = L10n.text("\(SkillVocabulary.title(action.rawValue)) assigned to lemming \(id + 1).")
        } else {
            warningSound.play(.actionRejected, at: GameplaySoundPoint(x: Double(lem.x), y: Double(lem.y)))
            message = forumContext != nil ? L10n.text("Daily challenge action limit or unavailable action") : SkillRejectionFeedback.lemmings3(action, lemming: lem,
                onSolidGround: game.isSolid(lem.x, lem.y), direction: direction, levelEnded: game.isComplete)
            canvas.assignmentHighlight.showNotice(message, in: canvas)
        }
        refresh()
    }
    func playReadySound() { warningSound.play(.ready) }
    private func showGameMenu() {
        pendingTool = nil; canvas.directionPoint = nil
        if usesSharedWindow, let onReturnToLibrary {
            paused = true; onReturnToLibrary(); return
        }
        if canvas.menuRows != nil { canvas.menuRows = nil; canvas.needsDisplay = true; return }
        canvas.menuNotice = ""
        menuTribe = campaign.tribe.rawValue - 1; menuLevel = campaign.index
        rebuildMenu()
    }
    private func rebuildMenu() {
        if onSequenceContinue != nil {
            canvas.menuRows = [L10n.text("RESUME"), L10n.text("RETRY LEVEL"),
                SequelArtworkPreference.enabled ? L10n.text("ARTWORK  MAC STYLE") : L10n.text("ARTWORK  ORIGINAL PC"),
                L10n.text("ORIGINAL MOVIES"), L10n.text("BACK TO LIBRARY")]
            canvas.needsDisplay = true
            return
        }
        let tribe = Lemmings3ClassicCampaign.Tribe.allCases[menuTribe]
        canvas.menuRows = [L10n.text("RESUME"), L10n.text("RETRY LEVEL"), L10n.text("TRIBE  \(tribe.title.uppercased())"),
            L10n.text("PREVIOUS LEVEL"), L10n.text("NEXT LEVEL"), L10n.text("PLAY LEVEL \(menuLevel + 1)"),
            SequelArtworkPreference.enabled ? L10n.text("ARTWORK  MAC STYLE") : L10n.text("ARTWORK  ORIGINAL PC"), L10n.text("ORIGINAL MOVIES"), L10n.text("BACK TO LIBRARY")]
        canvas.needsDisplay = true
    }
    private func menuAction(_ row: Int) {
        if onSequenceContinue != nil {
            switch row {
            case 0: canvas.menuRows = nil; paused = false; accumulator = 0; updateUserMusicPause(); lastTime = ProcessInfo.processInfo.systemUptime; refresh()
            case 1: retryLevel()
            case 2: toggleArtwork(); rebuildMenu()
            case 3: showOriginalMovies()
            case 4: canvas.menuRows = nil; close()
            default: break
            }
            canvas.needsDisplay = true
            return
        }
        switch row {
        case 0: canvas.menuRows = nil; paused = false; accumulator = 0; updateUserMusicPause(); lastTime = ProcessInfo.processInfo.systemUptime; refresh()
        case 1: retryLevel()
        case 2: menuTribe = (menuTribe + 1) % 3; menuLevel = 0; rebuildMenu()
        case 3: menuLevel = (menuLevel + 29) % 30; rebuildMenu()
        case 4: menuLevel = (menuLevel + 1) % 30; rebuildMenu()
        case 5:
            let selectedTribe = Lemmings3ClassicCampaign.Tribe.allCases[menuTribe]
            if let session = try? Self.session(root: dataRoot, tribe: selectedTribe,
              restoresCampaignProgress: recordsCampaignProgress), session.availability[menuLevel] != nil {
                canvas.menuNotice = L10n.text("LEVEL NOT AVAILABLE"); rebuildMenu(); return
            }
            if menuTribe != campaign.tribe.rawValue - 1 { chooseTribe() }
            else if availability[menuLevel] == nil { chooseLevel() }
            else { canvas.menuNotice = L10n.text("LEVEL NOT AVAILABLE"); rebuildMenu() }
        case 6: toggleArtwork(); rebuildMenu()
        case 7: showOriginalMovies()
        case 8: canvas.menuRows = nil; close()
        default: break
        }
        canvas.needsDisplay = true
    }
    private func showOriginalMovies() {
        guard !GamePresentationText.usesLemmixNames else {
            GameScreen.shared.message(L10n.text("Original movies"), detail: L10n.text("Restore assets"))
            return
        }
        let page = GameMenuPage(title: L10n.text("Original movies"), subtitle: Lemmings3Brand.current.displayName)
        page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
        for (index, movie) in OriginalMoviePlayer.Movie.allCases.enumerated() {
            page.addListAction(movie.title, at: index) { [weak self] in self?.playOriginalMovie(movie) }
        }
        GameScreen.shared.present(page, owner: window)
    }
    private func playOriginalMovie(_ movie: OriginalMoviePlayer.Movie,
                                   returnsToGameWhenFinished: Bool = false,
                                   automaticExitDestination: String = L10n.text("the game"),
                                   afterDismiss: (() -> Void)? = nil) {
        guard !GamePresentationText.usesLemmixNames else {
            if !returnsToGameWhenFinished {
                GameScreen.shared.message(L10n.text("Original movies"), detail: L10n.text("Restore assets"))
            }
            afterDismiss?()
            return
        }
        do {
            var soundtrack: AVAudioPlayer?
            if movie == .introduction, audioSettings.music != .silent, !movieMusicMuted,
               let root = GameResources.resourceURL {
                let url = root.appendingPathComponent("Music/All_New_World_of_Lemmings_(IBM_PC_AT)/01 Intro.m4a")
                soundtrack = try? AVAudioPlayer(contentsOf: url)
                soundtrack?.volume = musicGain
            }
            let player = try OriginalMoviePlayer(
                url: dataRoot.appendingPathComponent("MOVIE/" + movie.rawValue),
                soundtrack: soundtrack, returnsToGameWhenFinished: returnsToGameWhenFinished,
                automaticExitDestination: automaticExitDestination)
            suspendAudioOutput()
            player.onClose = { [weak self] in
                self?.originalMovie = nil
                try? self?.resumeAudioOutput()
                self?.lastTime = ProcessInfo.processInfo.systemUptime
                afterDismiss?()
            }
            originalMovie = player
            if !player.present(owner: window) {
                originalMovie = nil; try? resumeAudioOutput()
                if !returnsToGameWhenFinished {
                    message = L10n.text("The movie could not open in the game window.")
                }
                afterDismiss?()
            }
        } catch {
            if !returnsToGameWhenFinished {
                GameScreen.shared.message(L10n.text("Original movie"), detail: String(describing: error))
            }
            afterDismiss?()
        }
    }
    private func update() {
        let frameStarted = ProcessInfo.processInfo.systemUptime
        defer {
            if !paused, !game.isComplete, canvas.menuRows == nil, pendingTool == nil, !GameScreen.shared.isPresented {
                MacFXPerformance.shared.recordCPU(ProcessInfo.processInfo.systemUptime - frameStarted)
            }
        }
        gameplayKeyboard?.refreshNavigationControl()
        canvas.navigationFrame = gameplayKeyboard?.navigationFrame(in: canvas)
        let now = ProcessInfo.processInfo.systemUptime
        completionGlow.advance(at: now)
        let wallElapsed = now - lastTime; lastTime = now
        let elapsed = min(0.1, wallElapsed)
        let playing = !paused && !game.isComplete && !GameScreen.shared.isPresented && canvas.menuRows == nil && pendingTool == nil
        speedControl.update(at: now, active: !game.isComplete && !GameScreen.shared.isPresented && canvas.menuRows == nil && pendingTool == nil)
        canvas.advanceSelectionFade(at: now)
        let turn = ArcadeStore.shared.hotSeatIsActive ? ArcadeStore.shared.records.profile(arcadeProfileID) : nil
        canvas.turnBadge.show(initials: turn?.initials, portrait: turn.flatMap { ArcadeWindow.shared.arcadeView.portraitImage($0.portrait) })
        canvas.speedMultiplier = speedControl.multiplier
        canvas.speedChoiceLabel = speedControl.choiceLabel
        canvas.speedLabel = speedControl.panelLabel
        canvas.variableSpeedEnabled = speedControl.variableEnabled
        GameScreen.shared.capturePointer(in: window, enabled: canvas.confinePointer && !playing)
        canvas.capturePointer(active: playing)
        guard !GameScreen.shared.isPresented, canvas.menuRows == nil, pendingTool == nil else { accumulator = 0; return }
        canvas.panAtPointer(seconds: elapsed)
        if canvas.startCountdown.isActive {
            if canvas.startCountdown.advance(seconds: elapsed, visible: window?.isKeyWindow == true) { paused = false; playReadySound() }
            accumulator = 0; refresh(); return
        }
        guard !paused, !game.isComplete else { return }
        if needsAttemptMusic { playLevelMusic() }
        let previousTick = game.tick
        accumulator += min(0.25, wallElapsed) * speedControl.multiplier
        runMovie.beginCaptureBatch(reuseFrames: speedControl.multiplier > 1)
        defer { runMovie.endCaptureBatch() }
        let inputDeadline = ProcessInfo.processInfo.systemUptime + speedControl.simulationBudget
        while accumulator >= 1 / Lemmings3Runtime.ticksPerSecond && !game.isComplete {
            accumulator -= 1 / Lemmings3Runtime.ticksPerSecond; advanceTick()
            if ProcessInfo.processInfo.systemUptime >= inputDeadline + runMovie.batchCompositionSeconds { break }
        }
        if !game.isComplete {
            speedControl.observeThroughput(elapsed: wallElapsed, ticks: game.tick - previousTick,
                ticksPerSecond: Lemmings3Runtime.ticksPerSecond)
        }
        refresh()
    }
    private func recordCollectionVisit() {
        guard sequelFan == nil else { return }
        do {
            let selection = LevelSelection(tribe: campaign.tribe, level: campaign.index)
            let levelID = SHA256.hash(data: campaign.levels[campaign.index].rawData).map { String(format: "%02x", $0) }.joined()
            let source = LevelPreviewSource.lemmings3(root: dataRoot, selection: selection, expectedLevelID: levelID)
            if let revision = try? source.sourceRevision(),
               let entry = try? LevelPlaylistEntry(identity: .init(engine: .lemmings3,
                 packID: "chronicles-\(campaign.tribe.rawValue)", levelID: "\(campaign.index):\(levelID)"),
                 catalogueRevision: LevelCollections.catalogueRevision, sourceRevision: revision,
                 packNameSnapshot: "\(Lemmings3Brand.current.displayName) - \(campaign.tribe.title)",
                 levelNameSnapshot: "\(campaign.tribe.title) \(campaign.index + 1)", levelNumberSnapshot: campaign.index + 1) {
                LevelCollections.record(entry, profileID: arcadeProfileID, attemptID: arcadeRunID)
            }
        }
    }
    private func beginReplay() {
        resultMusic.retire()
        manualDJHandoff.cancel()
        music.stop(); dj.stop()
        needsAttemptMusic = true
        discardRewindOrigin()
        recoveryInputs = []; recoveryProgress = campaign.progress
        recoveryInitialHash = L3RunRecovery.stateHash(initial); lastCheckpointTime = 0
        assignmentFocus = AssignmentFocus(); canvas.assignmentHighlight.clear()
        warningSound.silence()
        let previousAttemptID = arcadeRunID
        arcadeRunID = UUID(); arcadeProfileID = ArcadeStore.shared.playingProfileID; arcadeHotSeatID = ArcadeStore.shared.hotSeatID
        arcadeLevelSnapshot = nil
        refreshPlayerControls()
        usedRewind = false
        if forumContext != nil {
            canvas.hotSeatGhosts = nil; canvas.setPrecisionZoom(false); canvas.precisionStatus = .init()
            arcadeReport = nil; skillAssignments = [:]; toolUses = [:]
            return
        }
        PrecisionZoomController.shared.start(attemptID: arcadeRunID, profileID: arcadeProfileID)
        syncPrecisionZoom()
        arcadeReport = nil; skillAssignments = [:]; toolUses = [:]
        arcadeLevelSnapshot = arcadeLevel
        recordCollectionVisit()
        AnonymousTelemetry.shared.start(arcadeLevel, hotSeat: arcadeHotSeatID != nil, attemptID: arcadeRunID)
        if recordsCampaignProgress || sequelFan != nil {
            ArcadeStore.shared.beginAttempt(id: arcadeRunID, profileID: arcadeProfileID,
                level: arcadeLevel, previousID: previousAttemptID)
        }
        runMovie.begin(ticksPerSecond: Lemmings3Runtime.ticksPerSecond, title: "\(Lemmings3Brand.current.displayName) - \(campaign.tribe.title) \(campaign.index + 1)")
        userPausedMusic = false
        try? music.resumeOutput(vinylSpinUp: audioSettings.gameplayMusicMotionEnabled); dj.resumeOutput(vinylSpinUp: audioSettings.gameplayMusicMotionEnabled)
        runMovie.onWillReview = { [weak self] in self?.suspendAudioOutput() }
        runMovie.onDidReview = { [weak self] in try? self?.resumeAudioOutput() }
        if let recorder = runMovie.recorder {
            warningSound.onPlay = { [weak recorder] samples, rate, gain in recorder?.sound(samples: samples, rate: rate, gain: gain) }
        }
    }
    private func togglePrecisionZoom(_ kind: PrecisionZoomKind) {
        guard forumContext == nil, !game.isComplete, canvas.menuRows == nil else { return }
        gameplayKeyboard?.revealRewards()
        let wallet = PrecisionZoomController.shared
        guard wallet.toggle(kind) else {
            if kind == .superzoom {
                message = wallet.storageError ?? L10n.text("No Superzoom uses. Earn one for every 3 no-Rewind three-star levels.")
                canvas.assignmentHighlight.showNotice(message)
                refresh()
            }
            return
        }
        syncPrecisionZoom()
        refresh()
    }

    private func scrollPrecisionZoom(_ action: PrecisionZoomScrollAction, at point: CGPoint) {
        guard forumContext == nil, !game.isComplete, canvas.menuRows == nil else { return }
        let wallet = PrecisionZoomController.shared
        switch wallet.applyScroll(action) {
        case .changed:
            gameplayKeyboard?.revealRewards()
            syncPrecisionZoom(at: point)
            refresh()
        case .unavailable: break
        case .unchanged: break
        }
    }

    private func syncPrecisionZoom(at point: CGPoint? = nil) {
        guard forumContext == nil else { return }
        let wallet = PrecisionZoomController.shared
        canvas.setPrecisionZoom(wallet.active != nil, magnification: CGFloat(wallet.magnification), at: point)
        speedControl.bulletTimeActive = wallet.active == .superzoom
        canvas.precisionStatus = PrecisionZoomStatus(superzoom: wallet.remainingSuperzoom(),
            skips: ArcadeStore.shared.records.levelSkips(profileID: arcadeProfileID).available,
            extraSkills: ArcadeStore.shared.records.extraSkills(profileID: arcadeProfileID).available,
            bonusSkillUsed: ArcadeStore.shared.records.extraSkillSpent(attemptID: arcadeRunID, profileID: arcadeProfileID) != nil,
            active: wallet.active, isEmpty: false)
    }

    private var extraSkillAvailable: Bool {
        guard forumContext == nil else { return false }
        return !game.isComplete && canvas.menuRows == nil && canvas.precisionStatus.extraSkills > 0
            && ArcadeStore.shared.records.extraSkillSpent(attemptID: arcadeRunID, profileID: arcadeProfileID) == nil
            && game.lemmings.contains { game.canGrantBonusTool(to: $0.id) }
    }
    private func selectAction(_ slot: Int) {
        if let forumRun, Lemmings3Runtime.Action.allCases.indices.contains(slot),
           forumRun.actionBudget(Lemmings3Runtime.Action.allCases[slot]) == 0 { return }
        pendingTool = nil
        canvas.directionPoint = nil
        selected = slot
        gameplayKeyboard?.showControlTip(.assignment)
        refresh()
    }

    private func useExtraSkill() {
        guard extraSkillAvailable else { return }
        let attemptID = arcadeRunID
        let choices = game.lemmings.filter { game.canGrantBonusTool(to: $0.id) }.map {
            ExtraSkillMac.Choice(id: $0.id, title: SkillVocabulary.title(String(describing: $0.tool!))
                + " · " + L10n.text("Lemming \($0.id + 1)"))
        }
        let resume = gameplayKeyboard?.pauseForHelp() ?? {}
        ExtraSkillMac.choose(choices, selected: manualCarrierID, owner: window, onDismiss: resume) { [weak self] id in
            guard let self, self.arcadeRunID == attemptID, self.extraSkillAvailable,
                  self.game.canGrantBonusTool(to: id),
                  let carrier = self.game.lemmings.first(where: { $0.id == id }), let tool = carrier.tool,
                  let conditions = self.arcadeLevel.conditions else { return }
            let skill = TrolleyCapture.skillKey(String(describing: tool))
            guard ArcadeStore.shared.spendExtraSkill(attemptID: attemptID, profileID: self.arcadeProfileID,
                skill: skill, conditions: conditions, existingLevelSkills: [skill]) else {
                self.canvas.assignmentHighlight.showNotice(ArcadeStore.shared.storageError ?? L10n.text("Bonus skill unavailable")); return
            }
            if self.rewindOriginState != nil { self.discardRewindOrigin() }
            guard self.game.grantBonusTool(to: id) else { return }
            self.recoveryInputs.append(.init(tick: self.game.tick, action: "bonusTool", lemming: id, direction: nil, tool: tool.rawValue))
            self.manualCarrierID = id
            self.syncPrecisionZoom(); self.gameplayKeyboard?.revealRewards()
            self.canvas.assignmentHighlight.showNotice("+1 " + SkillVocabulary.title(skill))
            self.refresh(); self.saveCheckpoint(immediately: true)
        }
    }

    func suspendForReplay() -> () -> Void {
        let interruption = gameplayKeyboard?.interruptionCount
        let wasPaused = paused
        paused = true; suspendAudioOutput(); refresh()
        return { [weak self] in
            guard let self else { return }
            self.paused = wasPaused || self.gameplayKeyboard?.interruptionCount != interruption
            try? self.resumeAudioOutput(); self.lastTime = ProcessInfo.processInfo.systemUptime; self.refresh()
        }
    }
    func reviewReplay() { if game.isComplete { runMovie.review() } }
    private func recordLevelChoices() -> [ArcadeLevel] {
        if sequelFan != nil { return RecordLevelNavigation.savedLevels(current: arcadeLevel) }
        let entries = campaign.levels.indices.map { (id: String(campaign.tribe.firstLevel + $0), title: "\(campaign.tribe.title) \($0 + 1)") }
        return RecordLevelNavigation.levels(current: arcadeLevel, entries: entries)
    }
    func showLevelRecords() {
        if let forumContext {
            let best = (try? forumContext.archive.loadLemmings3Ledger())?.personalBest(for: forumContext.event)
            let page = GameMenuPage(title: L10n.text("Personal best"), subtitle: MobileForumDaily.dateLabel(forumContext.event.utcDay))
            page.setStatistics([best.map { MobileForumDailyArchive.scoreLabel($0.score) } ?? L10n.text("No verified finish yet")])
            let back = page.addPrimaryAction(L10n.text("Back")) { GameScreen.shared.dismissAll() }
            GameScreen.shared.present(page, owner: window, focus: back); return
        }
        ArcadeWindow.shared.actionReplayContext = { [weak self] in self?.leaderboardReplayContext() }
        ArcadeWindow.shared.showRecords(level: arcadeLevel, owner: window, background: arcadeBackdrop, levels: recordLevelChoices())
    }
    var arcadeBackdrop: CGImage? { ArcadeWindow.captureScene(canvas) }
    func leaderboardReplayContext() -> LeaderboardReplayContext {
        let level = campaign.levels[campaign.index], root = dataRoot, style = style, sprites = sprites
        let fan = sequelFan?.entry
        return LeaderboardReplayContext(conditions: arcadeLevel.conditions!.fingerprint, initial: .lemmings3(initial), makeField: {
            let (permanent, temporary) = try Self.objects(for: level, root: root, fan: fan)
            let scene = try Lemmings3Scene(level: level, style: style, permanent: permanent, temporary: temporary)
            let field = Lemmings3Canvas()
            field.readOnlyReplay = true; field.hdEffectsEnabled = false; field.variableSpeedEnabled = false
            try field.load(scene: scene, style: style, permanent: permanent, temporary: temporary, sprites: sprites, root: root,
                           terrainStyle: level.style, spriteStyle: level.lemmingStyle)
            return (field, { state in guard case .lemmings3(let game) = state else { return }; field.game = game })
        }, suspend: { [weak self] in self?.suspendForReplay() ?? {} })
    }
    private func recordArcadeResult() {
        AnonymousTelemetry.shared.finish(arcadeLevel, hotSeat: arcadeHotSeatID != nil,
                                         attemptID: arcadeRunID, won: game.saved > 0, saved: game.saved)
        PrecisionZoomController.shared.finish(attemptID: arcadeRunID, didWin: game.saved > 0)
        syncPrecisionZoom()
        let run = ArcadeRun(id: arcadeRunID, profileID: arcadeProfileID,
            level: arcadeLevel, saved: game.saved, didWin: game.saved > 0, skills: skillAssignments,
            seconds: Double(game.tick) / Lemmings3Runtime.ticksPerSecond, assisted: usedRewind,
            telemetry: TrolleyTelemetry(released: game.released + game.configuration.extras.count,
                rewindCount: usedRewind ? 1 : 0, destructiveSkillCount: TrolleyCapture.destructiveCount(toolUses), buildVersion: TrolleyCapture.buildVersion,
                additionalStatistics: ["reserve": Double(game.reserve), "engineLost": Double(game.lost),
                                       "timeRemaining": Double(game.remainingSeconds)].merging(Dictionary(uniqueKeysWithValues: toolUses.map { ("tool." + $0.key, Double($0.value)) }), uniquingKeysWith: { _, b in b })))
        ArcadeStore.shared.preserveHotSeatGhost(run: run, sessionID: arcadeHotSeatID,
            initial: .lemmings3(initial), final: .lemmings3(game),
            commands: recoveryInputs.map(LeaderboardActionReplay.Command.l3))
        arcadeReport = (recordsCampaignProgress || onSequenceContinue != nil || sequelFan != nil)
            ? ArcadeStore.shared.record(run)
            : ArcadeStore.shared.previewReport(for: run)
        syncPrecisionZoom()
        guard let arcadeReport else { return }
        if recordsCampaignProgress || sequelFan != nil {
            runMovie.preserveRecord(arcadeReport)
            ArcadeStore.shared.preserveActions(run: run, initial: .lemmings3(initial), final: .lemmings3(game),
                commands: recoveryInputs.map(LeaderboardActionReplay.Command.l3))
        }
        ArcadeWindow.shared.actionReplayContext = { [weak self] in self?.leaderboardReplayContext() }
        ArcadeWindow.shared.showResult(arcadeReport, attemptScore: game.attemptScore, hotSeatID: arcadeHotSeatID, owner: window, retry: { [weak self] in self?.retryLevel() },
            next: { [weak self] in self?.continueArcadeResult() },
            replay: runMovie.hasFrames ? { [weak self] save in self?.runMovie.review(save: save) } : nil,
            storedReplay: { [weak self] url, title in self?.runMovie.reviewStored(url, title: title) }, continueTitle: resultContinueTitle, background: arcadeBackdrop, rewardVolume: warningSound.muted ? 0 : warningSound.volume,
            rewardVolumeProvider: { [weak self] in self?.warningSound.effectiveVolume ?? 0 },
            continueHandlesHandover: onSequenceContinue != nil,
            skip: learningResultActions != nil
                ? learningResultActions?.skip : canSkipLevel ? { [weak self] in self?.skipLevel() } : nil,
            prepareSkip: learningResultActions?.prepareSkip,
            later: learningResultActions?.later, hints: learningResultActions?.hints,
            status: needsTribeSurvivors ? L10n.text("Need 50 survivors to complete this tribe.") : nil,
            sideAction: learningResultActions?.takeBreak.map { (L10n.text("Take a break"), $0) },
            menu: { [weak self] in self?.gameplayKeyboard?.mainMenu?() })
    }
    private func presentPauseMenu() {
        paused = true; accumulator = 0; canvas.capturePointer(active: false)
        saveCheckpoint(immediately: true); updateUserMusicPause(); refresh()
        if forumContext != nil {
            let page = GameMenuPage(title: L10n.text("Paused"), subtitle: L10n.text("Daily Challenge"))
            let resume = page.addPrimaryAction(L10n.text("Resume")) { [weak self] in
                GameScreen.shared.dismissAll()
                guard let self else { return }; self.paused = false; self.updateUserMusicPause(); self.refresh()
            }
            page.addSecondaryAction(L10n.text("Retry")) { [weak self] in GameScreen.shared.dismissAll(); self?.retryLevel() }
            page.addSecondaryAction(L10n.text("Daily Challenge")) { [weak self] in GameScreen.shared.dismissAll(); self?.onReturnToLibrary?() }
            GameScreen.shared.present(page, owner: window, focus: resume); return
        }
        let learning = learningResultActions
        let level = arcadeLevel
        let skip: PauseLevelSkip? = {
            if let learning {
                return PauseLevelSkip(level: level, profileID: arcadeProfileID, prepare: learning.prepareSkip,
                    handlesHandover: true, advance: learning.skip)
            }
            return canSkipLevel ? PauseLevelSkip(level: level, profileID: arcadeProfileID,
                advance: { [weak self] in self?.skipLevel() }) : nil
        }()
        let page = GamePauseMenu.page(title: arcadeLevel.title,
            resume: { [weak self] in
                guard let self else { return }
                self.paused = false; self.accumulator = 0
                self.updateUserMusicPause(); self.refresh()
            }, retry: { [weak self] in self?.retryLevel() },
            hints: { [weak self] in self?.showLevelHints() }, later: learning?.later, skip: skip,
            sideAction: learning?.takeBreak.map { (L10n.text("Take a break"), $0) },
            leave: { [weak self] in self?.gameplayKeyboard?.mainMenu?() })
        GameScreen.shared.present(page, owner: window)
    }
    /// Level skips apply to a failed campaign level, not playlists.
    private var canSkipLevel: Bool {
        onSequenceContinue == nil && recordsCampaignProgress && (!game.isComplete || game.saved == 0) && campaign.canSkipLevel
            && availability.indices.contains(campaign.index + 1) && availability[campaign.index + 1] == nil
    }
    /// The result screen has already spent the skip. This only moves the campaign.
    private func skipLevel() {
        guard canSkipLevel else { return }
        var proposed = campaign
        guard proposed.skipLevel() else { return }
        do { try load(proposed) } catch { message = String(describing: error); refresh() }
    }
    private var needsTribeSurvivors: Bool {
        recordsCampaignProgress && onSequenceContinue == nil && game.isComplete && game.saved > 0
            && campaign.index == campaign.levels.count - 1
            && game.survivors < Lemmings3ClassicCampaign.requiredTribeSurvivors
    }
    private var resultContinueTitle: String {
        if onSequenceContinue != nil || sequelFan != nil {
            return game.saved == 0 ? L10n.text("Retry level") : sequenceContinueTitle
        }
        if needsTribeSurvivors { return L10n.text("Choose level") }
        if canAdvance { return playsEndingAfterThisResult ? L10n.text("Continue") : L10n.text("Next level") }
        return usesSharedWindow ? L10n.text("Back to library") : L10n.text("Choose level")
    }
    private func continueArcadeResult() {
        if onSequenceContinue != nil, game.saved == 0 {
            retryLevel()
            return
        }
        if onSequenceContinue?(game.saved > 0) == true { return }
        if let onFanContinue {
            if game.saved > 0 { onFanContinue() } else { retryLevel() }
            return
        }
        if needsTribeSurvivors {
            showGameMenu()
            return
        }
        if canAdvance { advance() }
        else if usesSharedWindow { onReturnToLibrary?() }
        else { showGameMenu() }
    }
    func saveCheckpoint(immediately: Bool = false, waitForDisk: Bool = true) {
        if let forumContext {
            let now = ProcessInfo.processInfo.systemUptime
            guard (immediately || now - lastCheckpointTime >= 5), let run = forumRun, !run.game.isComplete, run.game.tick < Lemmings3ForumSession.tickLimit else { return }
            do { try forumContext.archive.saveDesktopCheckpoint(run.checkpoint, for: forumContext.event); lastCheckpointTime = now }
            catch { message = error.localizedDescription }
            return
        }
        guard savesAttempt else { return }
        let engine = RunRecovery.bundledEngine
        let now = ProcessInfo.processInfo.systemUptime
        guard !engine.isEmpty, game.tick >= 0, !game.isComplete,
          let progress = recoveryProgress, !recoveryInitialHash.isEmpty,
          let fingerprint = arcadeLevel.conditions?.levelFingerprint,
          immediately || now - lastCheckpointTime >= 5 else { return }
        lastCheckpointTime = now
        let captured = game
        var checkpoint = RunRecovery(engine: engine, profileID: arcadeProfileID, runID: arcadeRunID,
          dataSetID: "lemmings3", levelIndex: progress.index,
          levelFingerprint: fingerprint, initialStateHash: recoveryInitialHash,
          tick: game.tick, events: [], stateHash: "", usedRewind: usedRewind,
          nukeCount: 0, rewindCount: 0, undoCount: 0, selectedSkill: selected,
          scrollX: Double(canvas.cameraX), scrollY: Double(canvas.cameraY))
        checkpoint.sourcePath = dataRoot.path
        checkpoint.sequelFan = sequelFan?.checkpoint
        checkpoint.l3 = L3RunRecovery(progress: progress, inputs: recoveryInputs,
          skillAssignments: skillAssignments, toolUses: toolUses)
        checkpoint.hotSeatID = arcadeHotSeatID
        checkpoint.extraSkillUse = ArcadeStore.shared.records.extraSkillUse(attemptID: arcadeRunID, profileID: arcadeProfileID)
        checkpoint.sequence = sequenceRecovery
        recoveryStore.save(checkpoint, immediately: immediately && waitForDisk, coalescing: !immediately,
            prepareStateHash: { L3RunRecovery.stateHash(captured) }) { [weak self] error in
            self?.message = L10n.text("Run recovery save failed: \(error)")
        }
    }

    func saveBeforeSessionChange() throws {
        if let forumContext, let run = forumRun {
            if !run.game.isComplete, run.game.tick < Lemmings3ForumSession.tickLimit { try forumContext.archive.saveDesktopCheckpoint(run.checkpoint, for: forumContext.event) }; return
        }
        saveCheckpoint(immediately: true)
        try recoveryStore.checkSaveSucceeded()
    }

    private func advanceTick() {
        countdownWarning.reset(seconds: game.remainingSeconds)
        let previousSoundState = Lemmings3SoundCue.Snapshot(game)
        if forumRun != nil {
            forumRun?.step()
            if let native = forumRun?.game { game = native }
        } else { game.step() }
        saveCheckpoint()
        let cues = Lemmings3SoundCue.positionedCues(before: previousSoundState, after: .init(game))
        if !paused { haptics.update(nuking: false, tick: game.tick, cues: cues, viewport: canvas.soundViewport) }
        warningSound.play(cues)
        if countdownWarning.update(seconds: game.remainingSeconds) { warningSound.play(.timerWarning) }
        canvas.flashExplosions(game)
        canvas.game = game
        guard forumContext == nil else { return }
        runMovie.setMusic(url: dj.isPlaying ? dj.currentURL : music.currentURL, gain: music.muted ? 0 : musicGain)
        runMovie.capture(ReplayFrameCapture.image(size: CGSize(width: 1280, height: 640)) {
            ReplayFrameCapture.draw(canvas, in: CGRect(x: 0, y: 0, width: 1280, height: 640))
        }, finalTick: game.isComplete)
    }
    var onSequenceResult: ((Bool) -> Void)?
    private var ghostAttemptID: UUID?
    private func refreshHotSeatGhosts() {
        guard forumContext == nil, ghostAttemptID != arcadeRunID else { return }
        ghostAttemptID = arcadeRunID
        canvas.hotSeatGhosts = ArcadeStore.shared.hotSeatGhosts(initial: .lemmings3(initial),
            level: arcadeLevel, playerID: arcadeProfileID, sessionID: arcadeHotSeatID)
    }
    private func refresh() {
        refreshHotSeatGhosts()
        if let manualCarrierID,
           !game.lemmings.contains(where: { $0.id == manualCarrierID && $0.active && $0.tool != nil }) {
            self.manualCarrierID = nil
        }
        let impossible = game.isComplete ? game.saved == 0 : canvas.menuRows == nil && FailureMoodDecision.isUnrecoverable(
            saved: game.saved, active: game.lemmings.filter(\.active).count,
            unreleased: game.reserve, required: 1)
        completionGlow.set(active: RescueCelebration.isSecured(saved: game.saved, required: 1,
            isComplete: game.isComplete, didWin: game.saved > 0),
            brief: RescueCelebration.requiresAll(required: 1, total: game.configuration.total))
        failureMood.set(active: impossible)
        let deathCounter = FailureMoodDecision.deathCounter(
            saved: game.saved, active: game.lemmings.filter(\.active).count,
            unreleased: game.reserve, required: 1, total: game.configuration.total,
            isComplete: game.isComplete, didWin: game.saved > 0)
        canvas.deathCountdownText = deathCounter.visible
        if !game.isComplete { dj.updateTelemetry(.init(totalCount: game.configuration.total, savedCount: game.saved, requiredCount: 1)) }
        let justCompleted = (game.isComplete || (forumRun != nil && game.tick >= Lemmings3ForumSession.tickLimit)) && !recorded
        if let forumContext, let run = forumRun, justCompleted {
            paused = true; recorded = true
            var detail = L10n.text("No verified finish.")
            do {
                if run.didWin {
                    let result = try forumContext.archive.recordFinish(run, event: forumContext.event, onlineEvent: forumContext.mixed)
                    detail = L10n.text("Verified daily finish") + " · " + MobileForumDailyArchive.scoreLabel(result.score)
                }
                try forumContext.archive.saveDesktopCheckpoint(nil, for: forumContext.event)
            } catch { detail = L10n.text("Daily result could not be verified or saved.") }
            canvas.game = game; canvas.needsDisplay = true
            resultMusic.begin(attempt: arcadeRunID)
            let page = GameMenuPage(title: L10n.text("Daily Challenge"), subtitle: MobileForumDaily.dateLabel(forumContext.event.utcDay))
            page.setStatistics([detail, ForumOnlinePresentation.status(try? forumContext.archive.onlineOutbox())])
            let back = page.addPrimaryAction(L10n.text("Daily Challenge")) { [weak self,weak page] in
                guard let self,let page,let window=self.window else{return}
                GameScreen.shared.dismiss(page)
                ForumOnlineDesktopMenu.finishIdentityIfNeeded(archive:forumContext.archive,window:window) { [weak self] in self?.onReturnToLibrary?() }
            }
            page.addSecondaryAction(L10n.text("Retry")) { [weak self] in self?.retryLevel() }
            if ForumOnlinePresentation.candidateEnabled(), (try? forumContext.archive.onlineOutbox().needsIdentity) == true {
                page.addSecondaryAction(L10n.text("Choose Public Initials"),at:1) { [weak self,weak page] in
                    guard let self,let page,let window=self.window else {return};GameScreen.shared.dismiss(page)
                    ForumOnlineDesktopMenu.showIdentity(archive:forumContext.archive,window:window) { [weak self] in self?.onReturnToLibrary?() }
                }
            }
            GameScreen.shared.present(page, owner: window, focus: back); return
        }
        if justCompleted {
            onSequenceResult?(game.saved > 0)
            if savesAttempt {
                do { try recoveryStore.clear(arcadeRunID) } catch { message = error.localizedDescription }
            }
            manualDJHandoff.cancel()
            resultMusic.begin(attempt: arcadeRunID)
            runMovie.finish(); recorded = true
            if let sequelFan, game.saved > 0 {
                do { try sequelFan.progress.record(survivors: game.survivors, at: sequelFan.index) }
                catch { message = error.localizedDescription }
            }
            let wasFinished = campaignFinished
            let wasTribeCompleted = campaign.hasCompletedTribe
            if recordsCampaignProgress, campaign.record(game) {
                save()
                if !wasFinished && !wasTribeCompleted && campaign.hasCompletedTribe {
                    campaignFinished = Self.hasEarnedEnding(root: dataRoot)
                }
                playsEndingAfterThisResult = Lemmings3StoryFlow.playsEnding(
                    afterLevel: campaign.index, finalLevel: campaign.levels.count - 1,
                    survivors: game.survivors, wasTribeCompleted: wasTribeCompleted,
                    wasCampaignCompleted: wasFinished, isCampaignCompleted: campaignFinished)
                onProgressChanged?()
            }
        }
        canAdvance = recordsCampaignProgress && game.isComplete && game.saved > 0
            && (playsEndingAfterThisResult
            || (availability.indices.contains(campaign.index + 1) && availability[campaign.index + 1] == nil))
        canvas.forumBudget = forumRun.map { run in Lemmings3Runtime.Action.allCases.map { run.actionBudget($0) } }
        canvas.forumAbortAllowed = forumRun.map { $0.rules.allowsAbort }
        canvas.selectedAction = selected; canvas.manualCarrierID = manualCarrierID; canvas.paused = paused; canvas.fast = fast
        canvas.updateSkillBadge()
        // Game seconds, as on the visible cue. Ticks stay out of player text.
        let transport = rewindOriginState.flatMap { RewindCue(currentTick: game.tick, originTick: $0.tick, ticksPerSecond: Lemmings3Runtime.ticksPerSecond) }
            .map { $0.accessibilityLabel + ". " + L10n.text("Hold full stop scrubs forward. Escape cancels.") } ?? ""
        canvas.rewindOriginTick = rewindOriginState?.tick
        canvas.rewindCurrentTick = game.tick
        let accessibility = audioSettings.scrollWheelZoomEnabled
            ? L10n.text("\(Lemmings3Brand.current.displayName). \(campaign.tribe.title) level \(campaign.index + 1). \(game.saved) saved, \(game.reserve) in reserve, \(game.remainingSeconds) seconds. \(deathCounter.accessibility). Selected \(Lemmings3Panel.names[selected]). \(message) \(canvas.precisionStatus.accessibility). Space pauses. F changes speed. Z or scroll up zooms. Scroll down switches Zoom off. Shift-Z superzooms. \(transport) Escape returns to the main menu. Double-click End Run to finish.")
            : L10n.text("\(Lemmings3Brand.current.displayName). \(campaign.tribe.title) level \(campaign.index + 1). \(game.saved) saved, \(game.reserve) in reserve, \(game.remainingSeconds) seconds. \(deathCounter.accessibility). Selected \(Lemmings3Panel.names[selected]). \(message) \(canvas.precisionStatus.accessibility). Space pauses. F changes speed. Z switches Zoom on or off. Shift-Z superzooms. \(transport) Escape returns to the main menu. Double-click End Run to finish.")
        let score = game.attemptScore.map { " " + AttemptScoreText.total($0) + "." } ?? ""
        canvas.setAccessibilityLabel(accessibility + score)
        let turn = ArcadeStore.shared.hotSeatIsActive ? ArcadeStore.shared.records.profile(arcadeProfileID) : nil
        canvas.turnBadge.show(initials: turn?.initials, portrait: turn.flatMap { ArcadeWindow.shared.arcadeView.portraitImage($0.portrait) })
        canvas.speedMultiplier = speedControl.multiplier
        canvas.speedChoiceLabel = speedControl.choiceLabel
        canvas.speedLabel = speedControl.panelLabel
        canvas.variableSpeedEnabled = speedControl.variableEnabled
        canvas.isFastForward = fast && !paused && !game.isComplete
        canvas.game = game; canvas.needsDisplay = true
        if justCompleted { recordArcadeResult() }
    }
}

@MainActor private final class Lemmings3Canvas: NSView, HotSeatGhostRendering {
    var hotSeatGhosts: HotSeatGhostPlayback?
    private let hotSeatGhostSprites = ReplayGhostSprites()
    var readOnlyReplay = false
    let timeline = TimelinePanelControls()
    private func layoutTimeline() {
        timeline.layoutSequelFooter(in: bounds)
        timeline.mapSize = CGSize(width: mapWidth, height: mapHeight)
        let camera = soundViewport
        timeline.visibleMapRect = CGRect(x: camera.x, y: camera.y, width: camera.width, height: camera.height)
    }
    func centreFromMap(_ point: CGPoint) {
        let camera = soundViewport
        pan(point.x - camera.x - camera.width / 2, point.y - camera.y - camera.height / 2)
    }

    var navigationFrame: CGRect?
    var confinePointer = true
    private let pointerCapture = GamePointerCapture()
    func capturePointer(active: Bool) {
        layoutTimeline()
        let game = CGRect(origin: screenOrigin, size: CGSize(width: 320 * zoom, height: 212 * zoom))
        var frame = game.union(panelRect).union(timeline.frame)
        if !timeline.tierFrame.isEmpty { frame = frame.union(timeline.tierFrame) }
        if let navigationFrame { frame = frame.union(navigationFrame) }
        if let point = pointerCapture.update(in: self, rect: frame, active: active && confinePointer && controllerPointer == nil) {
            updateSystemCursor(at: point)
            trackPointer(at: point)
        }
    }
    var hdEffectsEnabled = true {
        didSet {
            if !hdEffectsEnabled { hdrOverlay?.clear(); speedTrails.reset() }
            syncSpeedEffects(); needsDisplay = true
        }
    }
    var reduceMotion = false {
        didSet {
            if reduceMotion { speedTrails.reset(); precisionZoomAnimation.finish() }
            syncSpeedEffects(); needsDisplay = true
        }
    }
    var reduceFlashes = false {
        didSet {
            if reduceFlashes {
                hdrOverlay?.clearExplosions()
                if speedTrails.isRewinding { speedTrails.reset() }
            }
            needsDisplay = true
        }
    }
    private var usesSpeedEffects: Bool { hdEffectsEnabled && !reduceMotion && isFastForward && MacFXPerformance.shared.allowsSpeedEffects }
    private var usesTrails: Bool {
        hdEffectsEnabled && !reduceMotion && (isFastForward || (!reduceFlashes && speedTrails.isRewinding)) && MacFXPerformance.shared.allowsSpeedEffects
    }
    private func rewindActors(_ game: Lemmings3Runtime?) -> [SpeedTrails.Actor] {
        (game?.lemmings ?? []).filter { $0.active }.map {
            .init(id: $0.id, position: CGPoint(x: $0.x, y: $0.y), movement: $0.state.rawValue)
        }
    }
    func prepareRewindEffects() { speedTrails.prepareRewind(actors: rewindActors(game)) }
    func finishRewindEffects(_ restored: Lemmings3Runtime) {
        guard hdEffectsEnabled, !reduceMotion, !reduceFlashes else { return }
        speedTrails.finishRewind(tick: restored.tick, actors: rewindActors(restored)) { [weak self] in
            self?.needsDisplay = true
        }
        needsDisplay = true
    }
    var speedMultiplier: Double = 3 { didSet { speedTrails.multiplier = speedMultiplier; syncSpeedEffects() } }
    let turnBadge = TurnBadgeView()
    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(turnBadge)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    var speedLabel = "2×"
    var speedChoiceLabel = "2×"
    var variableSpeedEnabled = true
    var onSpeedPress: ((TimeInterval, Int) -> Void)?
    var onSpeedRelease: ((TimeInterval) -> Void)?
    var onSpeedStep: ((Int, TimeInterval) -> Void)?
    var isFastForward = false { didSet { syncSpeedEffects() } }
    var fullScreenHDRFlashes = true { didSet { if !fullScreenHDRFlashes { hdrOverlay?.clearExplosions() } } }
    private let speedTrails = SpeedTrails()
    private let crowdPresentation = LemmingCrowdPresentation()
    private var hdrOverlay: ExplosionHDRView?
    private(set) var selectionEffect: LemmingSelectionEffect?
    private var selectionFade = SelectionFade<Int>()
    private var directionPulse = SelectionDirectionPulse()
    private var obviousDirectionPulse = SelectionDirectionPulse()
    private var selectionOpacity: CGFloat = 1
    private var selectionWasFading = false
    func advanceSelectionFade(at now: Double) {
        let fading = selectionFade.isFading(at: now)
        if fading || selectionWasFading { needsDisplay = true }
        selectionWasFading = fading
    }
    private(set) var rescueAuras: [LemmingSelectionEffect] = []
    private var lastBlastTick = -1
    private var explosionTimeline = PixelExplosionTimeline()
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, hdrOverlay == nil {
            let overlay = ExplosionHDRView(frame: bounds)
            overlay.autoresizingMask = [.width, .height]
            addSubview(overlay, positioned: .below, relativeTo: turnBadge); hdrOverlay = overlay
        }
        syncSpeedEffects()
    }
    override func layout() { super.layout(); layoutTimeline(); syncSpeedEffects() }
    private func syncSpeedEffects() {
        let active = usesSpeedEffects && menuRows == nil && window != nil
        hdrOverlay?.setSuperSpeed(active,in:playfieldRect,immediate:!active, multiplier: speedMultiplier)
    }
    func flashExplosions(_ game: Lemmings3Runtime) {
        explosionTimeline.update(tick: game.tick, bursts: PixelExplosion.lemmings3(game))
        guard hdEffectsEnabled, !reduceFlashes else { return }
        guard game.tick != lastBlastTick else { return }
        lastBlastTick = game.tick
        let fresh = game.blasts.filter { $0.tick == game.tick }
        guard !fresh.isEmpty else { return }
        let cores = fresh.map { CGRect(x: $0.x - 3, y: $0.y - 3, width: 6, height: 6) }
        hdrOverlay?.pulse(cores: cores, fullScreen: fullScreenHDRFlashes) { [weak self] world in
            guard let self else { return nil }
            return self.precisionLens.display(CGRect(
                x: self.origin.x + (world.minX - self.cameraX) * self.zoom,
                y: self.origin.y + (world.minY - self.cameraY) * self.zoom,
                width: world.width * self.zoom, height: world.height * self.zoom))
        }
    }
    var game: Lemmings3Runtime? {
        didSet {
            if game == nil || oldValue == nil || (game?.tick ?? 0) < (oldValue?.tick ?? 0) {
                selectionFade.reset()
                directionPulse.reset(); obviousDirectionPulse.reset()
                crowdPresentation.reset()
                explosionTimeline.reset()
                lastBlastTick = -1
            }
            if let game { explosionTimeline.update(tick: game.tick, bursts: PixelExplosion.lemmings3(game)) }
            updateSpeedTrails()
        }
    }
    var rewindOriginTick: Int?
    var rewindCurrentTick = 0
    var onClick: ((Int, Int) -> Void)?
    var onCarrierClick: ((Int, Int) -> Void)?
    var onKey: ((String) -> Void)?
    private let accessibleElements = GameAccessibleElements()
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        guard !readOnlyReplay else { return [] }
        func rect(_ r: CGRect) -> CGRect { CGRect(x: screenOrigin.x + r.minX * zoom, y: screenOrigin.y + r.minY * zoom, width: r.width * zoom, height: r.height * zoom) }
        func transport(_ r: CGRect) -> CGRect { rect(r).offsetBy(dx: panelShift, dy: 0) }
        if let rows = menuRows {
            return rows.enumerated().map { index, title in
                accessibleElements.element(id: "menu-\(index)", owner: self, label: title,
                    frame: rect(CGRect(x: 32, y: 39 + index * 16, width: 256, height: 16))) { [weak self] in self?.onMenuRow?(index) }
            }
        }
        if directionPoint != nil {
            return Lemmings3Runtime.Direction.allCases.map { direction in
                let area = directionPickerRect
                let button = CGRect(x: area.minX + CGFloat(direction.dx + 1) * 14, y: area.minY + CGFloat(direction.dy + 1) * 14, width: 14, height: 14)
                return accessibleElements.element(id: "direction-\(direction.rawValue)", owner: self, label: L10n.text("Direction \(direction.rawValue)"), frame: rect(button)) { [weak self] in self?.onDirection?(direction) }
            }
        }
        var children: [Any] = []
        if !turnBadge.isHidden { children.append(turnBadge) }
        for slot in [0, 1, 2, 3, 4, 6, 7, 8] {
            if slot == 8 && forumAbortAllowed == false { continue }
            if slot < 5, let budget = forumBudget, budget[slot] == 0 { continue }
            let title = slot == 6 ? L10n.text("Game speed \(speedLabel)") : slot == 7 ? (paused ? L10n.text("Resume") : L10n.text("Pause")) : Lemmings3Panel.names[slot]
            children.append(accessibleElements.element(id: "panel-\(slot)", owner: self, label: title,
                frame: slot == 6 && variableSpeedEnabled ? transport(SpeedPanelArt.boxes(in: CGRect(x: 214, y: 172, width: 35, height: 40))[1]) : slot < 5 ? skillFrame(slot) : transport(CGRect(x: Lemmings3Panel.edges[slot], y: 172,
                    width: Lemmings3Panel.edges[slot + 1] - Lemmings3Panel.edges[slot], height: 40))) { [weak self] in self?.onPanel?(slot, slot == 8 ? 2 : 1) })
        }
        if variableSpeedEnabled {
            for direction in [-1, 1] {
                children.append(accessibleElements.element(id: "speed-\(direction)", owner: self,
                    label: direction < 0 ? L10n.text("Decrease fast speed") : L10n.text("Increase fast speed"), frame: transport(SpeedPanelArt.boxes(in: CGRect(x: 214, y: 172, width: 35, height: 40))[direction < 0 ? 0 : 2])) { [weak self] in self?.onSpeedStep?(direction, ProcessInfo.processInfo.systemUptime) })
            }
        }
        children.append(accessibleElements.element(id: "menu", owner: self, label: L10n.text("Game menu"), frame: gameMenuFrame) { [weak self] in self?.onMenu?() })
        layoutTimeline()
        return children + timeline.accessibleControls(owner: self)
    }
    var onPanel: ((Int, Int) -> Void)?
    var onMenu: (() -> Void)?
    var onMenuRow: ((Int) -> Void)?
    var onDirection: ((Lemmings3Runtime.Direction) -> Void)?
    var onCancelDirection: (() -> Void)?
    var forumBudget: [Int?]?
    var forumAbortAllowed: Bool?
    var selectedAction = 0
    var manualCarrierID: Int?
    let startCountdown = FreshLevelCountdown()
    var gameplayCursorStyle: GameplayCursorStyle = .modern { didSet { needsDisplay = true } }
    var showReticleCount = false
    var lemmingSelectionStyle: LemmingSelectionStyle = .modern { didSet { needsDisplay = true } }
    var skillCursorIconSize: SkillCursorIconSize = .one
    var favorApproachingLemmings = true
    var favorBombBlockers = true
    var favorBuilders = true
    var paused = true
    var fast = false
    var menuRows: [String]? {
        didSet {
            syncSpeedEffects()
            if oldValue != menuRows { window?.invalidateCursorRects(for: self) }
            if menuRows != nil { NSCursor.arrow.set() }
        }
    }
    var menuNotice = ""
    var directionPoint: CGPoint?
    private var pointerPosition: CGPoint?
    private var controllerPointer: CGPoint?
    func moveControllerPointer(_ dx: Double, _ dy: Double) {
        let p = controllerPointer ?? CGPoint(x: playfieldRect.midX, y: playfieldRect.midY)
        let next = CGPoint(x: max(bounds.minX, min(bounds.maxX - 1, p.x + dx * zoom)),
                           y: max(bounds.minY, min(bounds.maxY - 1, p.y + dy * zoom)))
        trackPointer(at: next); controllerPointer = next
    }
    func controllerPan(_ dx: Double, _ dy: Double) {
        guard directionPoint == nil else { return }
        assignmentHighlight.clear(); pan(dx, dy)
    }
    func confirmControllerDirection() {
        guard directionPoint != nil, let p = controllerPointer ?? pointerPosition else { return }
        let point = CGPoint(x: (p.x - screenOrigin.x) / zoom, y: (p.y - screenOrigin.y) / zoom)
        let rect = directionPickerRect
        guard rect.contains(point) else { return }
        let dx = Int((point.x - rect.minX) / 14) - 1, dy = Int((point.y - rect.minY) / 14) - 1
        if let direction = Lemmings3Runtime.Direction.allCases.first(where: { $0.dx == dx && $0.dy == dy }) { onDirection?(direction) }
    }
    func controllerMenuKey(_ key: String) {
        let code: UInt16 = ["up": 126, "down": 125, "left": 123, "right": 124, "\r": 36, "\u{1b}": 53][key] ?? 0
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window?.windowNumber ?? 0, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) { keyDown(with: event) }
    }
    let assignmentHighlight = LemmingFocusHighlight()
    private let assignmentPulse = LemmingAssignmentPulse()
    private var assignmentPulseTask: Task<Void, Never>?
    private var skillBadgeRedraw: Task<Void, Never>?
    func didAssign(to id: Int) {
        assignmentPulse.show(id)
        needsDisplay = true
        scheduleAssignmentPulseRedraw()
    }
    private func scheduleAssignmentPulseRedraw() {
        assignmentPulseTask?.cancel()
        guard assignmentPulse.isActive else { return }
        assignmentPulseTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled else { return }
            self?.needsDisplay = true
            self?.scheduleAssignmentPulseRedraw()
        }
    }
    private func scheduleSkillBadgeRedraw(active: Bool) {
        skillBadgeRedraw?.cancel()
        guard active, window?.isKeyWindow == true else { return }
        skillBadgeRedraw = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 66_666_667)
            guard !Task.isCancelled else { return }
            self?.needsDisplay = true
        }
    }
    func target(x: Int, y: Int, selected: Int) -> Lemmings3TargetCandidate? {
        guard let game else { return nil }
        let preferred = game.target(x: x, y: y, selected: selected,
            favorApproaching: favorApproachingLemmings, favorBombBlockers: favorBombBlockers,
            favorBuilders: favorBuilders, manualCarrierID: manualCarrierID)
        guard gameplayCursorStyle == .modern, zoom > 2 else { return preferred }
        if selected == 3, let preferred {
            if favorBuilders, preferred.isBuilding, preferred.tool == .bricks { return preferred }
            if favorBombBlockers, preferred.isBlocking, preferred.tool == .bomb || preferred.tool == .grenade { return preferred }
        }
        if favorBuilders, let preferred,
           Lemmings3Targeting.isPreferredWorker(preferred, selected: selected,
                favorBombBlockers: favorBombBlockers) { return preferred }
        let ordinary = game.target(x: x, y: y, selected: selected,
            favorApproaching: false, favorBombBlockers: false, favorBuilders: false)
        guard manualCarrierID == nil, preferred?.id == ordinary?.id,
              Lemmings3Runtime.Action.allCases.indices.contains(selected),
              let id = crowdPresentation.target(at: CGPoint(x: x, y: y), tick: game.tick,
                enabled: gameplayCursorStyle == .modern && zoom > 2 && menuRows == nil),
              let visible = game.lemmings.first(where: { $0.id == id && $0.active }),
              game.canAssign(Lemmings3Runtime.Action.allCases[selected], to: visible),
              abs(visible.x - x) <= 9, abs(visible.y - 8 - y) <= 12 else { return preferred }
        if favorApproachingLemmings, let preferred, preferred.direction != visible.direction { return preferred }
        return Lemmings3TargetCandidate(id: visible.id, x: visible.x, y: visible.y,
            direction: visible.direction, tool: visible.tool, isBuilding: visible.state == .building,
            active: true, isBlocking: visible.state == .blocking,
            isPerformingSkill: visible.hasSkillTargetPriority)
    }
    var pointerTarget: Int? {
        guard let p = pointerPosition ?? controllerPointer, playfieldRect.contains(p), game != nil else { return nil }
        let source = precisionLens.source(p)
        let x = (source.x - origin.x) / zoom + cameraX, y = (source.y - origin.y) / zoom + cameraY
        return target(x: Int(x), y: Int(y), selected: selectedAction)?.id
    }
    var inspectionSelectionAvailable: () -> Bool = { false }
    private var highlightedLemmingID: Int? {
        inspectionSelectionAvailable() ? inspectionPointerID : manualCarrierID ?? assignmentHighlight.target ?? pointerTarget
    }
    var inspectionPointerID: Int? {
        guard let p = pointerPosition ?? controllerPointer, playfieldRect.contains(p), let game else { return nil }
        let source = precisionLens.source(p)
        let point = CGPoint(x: (source.x - origin.x) / zoom + cameraX,
            y: (source.y - origin.y) / zoom + cameraY)
        if let id = crowdPresentation.target(at: point, tick: game.tick,
            enabled: gameplayCursorStyle == .modern && zoom > 2),
            game.lemmings.contains(where: { $0.id == id && $0.active }) { return id }
        return LemmingInspectionHover.nearestID(at: point,
            actors: game.lemmings.filter(\.active).map { ($0.id, $0.x, $0.y) })
    }
    private var hoveredLemming: Int?
    private var tracking: NSTrackingArea?
    private var panelArt: Lemmings3Panel?
    private var skillBadge: NSImage?
    private var menuSelection = 0
    var failureMoodAmount: CGFloat = 0
    var completionGlowAmount: CGFloat = 0
    private let rescueDecoration = MacRescueDecoration()
    private var terrain: NSImage?
    private var sprites: [[NSImage]] = []
    private var objects: [(Int, Int, Int, Bool, [NSImage])] = []
    private var foreground: NSImage?
    private var foregroundPixels: [UInt8] = []
    private var palette: [UInt8] = []
    private var brickPixels: [UInt8] = []
    private var renderedEdits: [Int: Bool] = [:]
    private var pickupImages: [Int: NSImage] = [:]
    private var creatureImages: [Int: [[NSImage]]] = [:]
    private var mapWidth = 320
    private var mapHeight = 160
    private(set) var cameraX: CGFloat = 0 { didSet { onCameraChanged?() } }
    private(set) var cameraY: CGFloat = 0 { didSet { onCameraChanged?() } }
    var onCameraChanged: (() -> Void)?
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onCameraChanged?()
    }
    var soundViewport: GameplaySoundViewport {
        let topLeft = precisionLens.source(playfieldRect.origin)
        let bottomRight = precisionLens.source(CGPoint(x: playfieldRect.maxX, y: playfieldRect.maxY))
        return GameplaySoundViewport(x: Double(cameraX + (topLeft.x - origin.x) / zoom),
          y: Double(cameraY + (topLeft.y - origin.y) / (zoom)),
          width: Double((bottomRight.x - topLeft.x) / zoom), height: Double((bottomRight.y - topLeft.y) / (zoom)))
    }

    private var precisionLens = AnimatedPrecisionZoomLens()
    private var precisionScroll = PrecisionZoomScrollGesture()
    var scrollWheelZoomEnabled = true
    private let precisionZoomAnimation = PrecisionZoomAnimation()
    var precisionStatus = PrecisionZoomStatus() { didSet { needsDisplay = true } }
    var rewardBadgeRect: CGRect {
        CGRect(origin: CGPoint(x: playfieldRect.minX + 12, y: playfieldRect.minY + 12),
            size: precisionStatus.size(scale: bounds.width >= 960 ? 2 : 1))
    }
    var precisionStatusOpacity: CGFloat = 1 { didSet { if oldValue != precisionStatusOpacity { needsDisplay = true } } }
    var deathCountdownText = "" { didSet { if oldValue != deathCountdownText { needsDisplay = true } } }
    var onPrecisionScroll: ((PrecisionZoomScrollAction, CGPoint) -> Void)?
    func setPrecisionZoom(_ enabled: Bool, magnification: CGFloat? = nil, at cursor: CGPoint? = nil) {
        let centre = CGPoint(x: playfieldRect.midX, y: playfieldRect.midY)
        let pointer = cursor ?? pointerPosition ?? controllerPointer
            ?? window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) } ?? centre
        let anchor = playfieldRect.contains(pointer) ? pointer : centre
        precisionZoomAnimation.start(from: precisionLens.magnification, to: enabled ? (magnification ?? 2) : 1,
            reduceMotion: reduceMotion) { [weak self] magnification in
                guard let self else { return }
                let delta = self.precisionLens.transition(toMagnification: magnification, at: anchor,
                    scaleX: self.zoom, scaleY: self.zoom)
                self.pan(delta.x, delta.y)
            }
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private var zoom: CGFloat { max(0.1, min(bounds.width / 320, (bounds.height - (readOnlyReplay ? 0 : 38)) / 212)) }
    private var screenOrigin: NSPoint { NSPoint(x: (bounds.width - 320 * zoom) / 2, y: (bounds.height - (readOnlyReplay ? 0 : 38) - 212 * zoom) / 2) }
    private var origin: NSPoint { NSPoint(x: screenOrigin.x, y: screenOrigin.y + 12 * zoom) }
    var playfieldRect: CGRect { CGRect(x: origin.x, y: origin.y, width: 320 * zoom, height: 160 * zoom) }
    private func statusColumns(_ game: Lemmings3Runtime, art: Lemmings3Panel) -> [(text: String, width: CGFloat)] {
        let font = art.font.bitmap
        func width(_ text: String) -> CGFloat {
            let limits = font.horizontalBounds(of: BitmapLatinGlyphs.uppercase(text, locale: L10n.interface.locale))
            return CGFloat(limits.right - limits.left)
        }
        let digit = (0...9).map(String.init).max { width($0) < width($1) } ?? "8"
        let count = String(repeating: digit, count: String(game.configuration.total).count)
        let percent = game.saved * 100 / max(1, game.configuration.total)
        var columns = [(L10n.text("OUT \(game.released)"), L10n.text("OUT \(count)")),
                (L10n.text("SAVE \(game.saved)") + " \(percent)%", L10n.text("SAVE \(count)") + " " + String(repeating: digit, count: 3) + "%"),
                (L10n.text("LEFT \(game.reserve)"), L10n.text("LEFT \(count)")),
                (L10n.text("LOST \(game.lost)"), L10n.text("LOST \(count)")),
                (menuRows == nil ? deathCountdownText : "", "\(count)/\(count) 💀")]
        if !readOnlyReplay, let score = game.attemptScore {
            let points = String(repeating: digit, count: max(6, String(score.total).count))
            columns.insert((AttemptScoreText.hud(String(score.total)), AttemptScoreText.hud(points)), at: 2)
        }
        return columns.map { ($0.0, max(width($0.1), width("SAFE")) + 5) }
    }
    private func statusLayout(_ columns: [(text: String, width: CGFloat)])
        -> (frame: CGRect, rows: [[(text: String, width: CGFloat)]], scale: CGFloat) {
        let available = max(0, bounds.width - 112)
        let rows = columns.reduce(4, { $0 + $1.width * 2 }) <= available
            ? [columns] : [Array(columns.prefix(3)), Array(columns.dropFirst(3))]
        let longest = rows.map { $0.reduce(0) { $0 + $1.width } }.max() ?? 1
        let width = min(available, longest * 2 + 4)
        let scale = min(2, max(0, width - 4) / max(1, longest))
        let frame = GameplayMenuLayout.readout(CGRect(x: bounds.minX + 8, y: screenOrigin.y + 2,
            width: width, height: CGFloat(rows.count) * 22), in: self, avoiding: [rewardBadgeRect])
        return (frame, rows, scale)
    }
    var statusReadoutFrame: CGRect {
        guard let game, let panelArt else { return .zero }
        return statusLayout(statusColumns(game, art: panelArt)).frame
    }
    var gameMenuFrame: CGRect {
        GameplayMenuLayout.readout(CGRect(x: bounds.maxX - 96, y: screenOrigin.y + 2,
            width: 88, height: 28), in: self)
    }
    var skillGroupFrame: CGRect {
        let height = GameHUDControlGroup.desktopHeight(forWidth: bounds.width)
        return CGRect(x: panelRect.minX, y: panelRect.maxY - height,
            width: panelRect.width - 145 * zoom, height: height)
    }
    private func skillFrame(_ index: Int) -> CGRect {
        let group = skillGroupFrame
        return CGRect(x: group.minX + CGFloat(index) * group.width / 5, y: group.minY,
            width: group.width / 5, height: group.height)
    }
    private var panelRect: CGRect {
        CGRect(x: readOnlyReplay ? screenOrigin.x : bounds.minX, y: screenOrigin.y + 172 * zoom,
            width: readOnlyReplay ? 320 * zoom : bounds.width, height: 40 * zoom)
    }
    private var panelShift: CGFloat { panelRect.maxX - (screenOrigin.x + 320 * zoom) }
    private let artworkRenderer = SequelArtworkRenderer()
    private var terrainCategory: SequelMacCategory = .organic
    private var reloadArtwork: (() throws -> Void)?
    private func image(width: Int, height: Int, pixels: [UInt8], palette: [UInt8], opaque: [Bool]? = nil,
                       category: SequelMacCategory = .sprite) throws -> NSImage {
        try artworkRenderer.image(width: width, height: height, pixels: pixels,
            palette: palette, opaque: opaque, category: category)
    }
    func refreshArtwork() throws {
        let wasFastForward = isFastForward
        try reloadArtwork?()
        isFastForward = wasFastForward
        needsDisplay = true
    }
    func refreshCharacterArtwork() {
        crowdPresentation.reset()
        hotSeatGhostSprites.clear()
        selectionEffect = nil
        needsDisplay = true
    }

    func updateSkillBadge() {
        guard let art = panelArt, (0..<5).contains(selectedAction) else {
            skillBadge = nil
            return
        }
        let left = CGFloat(Lemmings3Panel.edges[selectedAction])
        let width = CGFloat(Lemmings3Panel.edges[selectedAction + 1]) - left
        let source = CGRect(x: left, y: 0, width: width, height: 40)
        skillBadge = NSImage(size: source.size, flipped: true) { rect in
            art.normal.draw(in: rect, from: source, operation: .sourceOver, fraction: 1,
                            respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
            return true
        }
    }

    func load(scene: Lemmings3Scene, style: Lemmings3Style, permanent: Lemmings3Objects, temporary: Lemmings3Objects, sprites bank: Lemmings3Sprites, root: URL, terrainStyle: Int,
              spriteStyle: Int? = nil, resetPresentation: Bool = true) throws {
        hotSeatGhostSprites.clear()
        if resetPresentation {
            hdrOverlay?.clear()
            isFastForward = false
            lastBlastTick = -1
            speedTrails.reset()
        }
        let tribe = spriteStyle ?? [1: 4, 2: 10, 3: 5][terrainStyle] ?? 4
        panelArt = try Lemmings3Panel(root: root, tribe: tribe,
                                     renderer: artworkRenderer)
        terrainCategory = .lemmings3Terrain(style: terrainStyle)
        reloadArtwork = { [weak self] in
            try self?.load(scene: scene, style: style, permanent: permanent, temporary: temporary,
                           sprites: bank, root: root, terrainStyle: terrainStyle, spriteStyle: tribe, resetPresentation: false)
        }
        let staged = Lemmings3Canvas()
        staged.terrainCategory = terrainCategory
        let colours = try Data(contentsOf: root.appendingPathComponent(String(format: "GRAPHICS/TRIBE%03d.PAL", tribe)))
        let actorPalette = try Lemmings3Sprites.palette(colours, over: style.palette)
        try staged.populate(scene: scene, style: style, permanent: permanent, sprites: bank, actorPalette: actorPalette, root: root)
        terrain = staged.terrain; sprites = staged.sprites; objects = staged.objects
        foreground = staged.foreground; foregroundPixels = staged.foregroundPixels
        palette = staged.palette; brickPixels = staged.brickPixels; renderedEdits = [:]
        pickupImages = staged.pickupImages; creatureImages = staged.creatureImages
        mapWidth = staged.mapWidth; mapHeight = staged.mapHeight
    }
    private func populate(scene: Lemmings3Scene, style: Lemmings3Style, permanent: Lemmings3Objects,
                          sprites bank: Lemmings3Sprites, actorPalette: [UInt8], root: URL) throws {
        objects = []; pickupImages = [:]; creatureImages = [:]; renderedEdits = [:]
        mapWidth = scene.image.width; mapHeight = scene.image.height; palette = style.palette
        terrain = try image(width: mapWidth, height: mapHeight, pixels: scene.background.pixels, palette: style.palette, category: terrainCategory)
        foregroundPixels = scene.foreground
        // Native 8x8 construction tile. Its placement rules remain experimental.
        brickPixels = try style.constructionTile().pixels
        sprites = try bank.animations.enumerated().map { index, animation in
            try animation.frames.map { try image(width: animation.width, height: animation.height,
                pixels: $0.pixels, palette: actorPalette, opaque: $0.opaque,
                category: index < 90 ? .lemmings3Actor : .mechanical) }
        }
        for (placementIndex, placed) in permanent.placements.enumerated() {
            if let kind = Lemmings3Runtime.Creature.Kind(rawValue: placed.identifier / 2 * 2), creatureImages[kind.rawValue] == nil {
                let prefix = String(format: "GRAPHICS/CREAT%03d", (kind.rawValue - 10008) / 2)
                let creatureBank = try Lemmings3Sprites(index: Data(contentsOf: root.appendingPathComponent(prefix + ".IND")),
                    commands: Data(contentsOf: root.appendingPathComponent(prefix + ".CMP")))
                let colours = try Lemmings3Sprites.palette(Data(contentsOf: root.appendingPathComponent(prefix + ".PAL")), over: palette)
                creatureImages[kind.rawValue] = try creatureBank.animations.map { animation in
                    try animation.frames.map { try image(width: animation.width, height: animation.height,
                        pixels: $0.pixels, palette: colours, opaque: $0.opaque, category: .mechanical) }
                }
            }
            guard let object = style.permanent.objects[placed.identifier], placed.identifier < 5000, object.frameCount > 1 else { continue }
            let frames = try (0..<object.frameCount).map { index in
                let frame = try style.permanent.image(object: placed.identifier, frame: index, palette: style.palette)
                return try image(width: frame.width, height: frame.height, pixels: frame.pixels, palette: style.palette, opaque: frame.pixels.map { $0 != 255 }, category: object.flags == 0x4001 ? .liquid : .mechanical)
            }
            objects.append((placementIndex, placed.x, placed.y, object.flags == 0x0402, frames))
        }
        foreground = try image(width: mapWidth, height: mapHeight, pixels: foregroundPixels, palette: palette, opaque: foregroundPixels.map { $0 != 255 }, category: terrainCategory)
        for tool in Lemmings3Runtime.Tool.allCases {
            let frame = try style.permanent.image(object: tool.sourceIdentifier, palette: palette)
            pickupImages[tool.rawValue] = try image(width: frame.width, height: frame.height, pixels: frame.pixels, palette: palette, opaque: frame.pixels.map { $0 != 255 }, category: .mechanical)
        }
    }
    func resetCamera(_ level: Lemmings3Level) {
        selectionFade.reset()
        directionPulse.reset(); obviousDirectionPulse.reset()
        terrainCategory = .lemmings3Terrain(style: level.style)
        cameraX = CGFloat(min(max(0, mapWidth - 320), level.screenX))
        cameraY = CGFloat(min(max(0, mapHeight - 160), level.screenY))
    }
    private let bitmapCache = GameplayBitmapCache()
    private func drawImage(_ image: NSImage, x: CGFloat, y: CGFloat) {
        bitmapCache.draw(image, in: CGRect(x: origin.x + (x - cameraX) * zoom, y: origin.y + (y - cameraY) * zoom,
            width: image.size.width * zoom, height: image.size.height * zoom))
    }
    private func updateSpeedTrails() {
        if speedTrails.isRewinding {
            speedTrails.update(tick: game?.tick ?? 0,
                enabled: hdEffectsEnabled && !reduceMotion && !reduceFlashes, actors: [])
            if speedTrails.isRewinding { return }
        }
        let enabled = usesSpeedEffects && menuRows == nil
        let actors: [SpeedTrails.Actor] = enabled ? (game?.lemmings ?? []).compactMap { lem in
            guard lem.active else { return nil }
            switch lem.state {
            case .falling, .floating, .climbing, .walking, .swimming, .jumping, .shimmying:
                return .init(id: lem.id, position: CGPoint(x: lem.x, y: lem.y), movement: lem.state.rawValue)
            default: return nil
            }
        } : []
        speedTrails.update(tick: game?.tick ?? 0, enabled: enabled, actors: actors)
    }
    override func draw(_ dirtyRect: NSRect) {
        selectionEffect = nil
        defer {
            if let selectionEffect {
                LemmingSelectionRenderer.draw(selectionEffect)
            }
        }
        layoutTimeline()
        NSGraphicsContext.saveGraphicsState()
        defer {
            NSGraphicsContext.restoreGraphicsState()
            layoutTimeline()
            if menuRows == nil && !readOnlyReplay {
                timeline.draw()
                if !timeline.mapFrame.isEmpty { timeline.drawMap(image: foreground.flatMap(bitmapCache.pixels)) }
            }
        }
        defer { if menuRows == nil { startCountdown.draw(in: playfieldRect) } }
        defer {
            let obviousID = lemmingSelectionStyle == .obvious && !GameCursor.gameplaySuppressed && menuRows == nil ? highlightedLemmingID : nil
            let obviousDirection = game?.lemmings.first(where: { $0.id == obviousID })?.direction ?? 0
            let obviousPulseTime = obviousDirectionPulse.elapsed(target: obviousID, direction: obviousDirection, at: ProcessInfo.processInfo.systemUptime)
            if !GameCursor.gameplaySuppressed, menuRows == nil,
               let id = manualCarrierID,
               let lem = game?.lemmings.first(where: { $0.id == id && $0.active && $0.tool != nil }) {
                let centre = precisionLens.display(CGPoint(x: origin.x + (CGFloat(lem.x) - cameraX) * zoom,
                    y: origin.y + (CGFloat(lem.y - 6) - cameraY) * zoom))
                LemmingSelectionGlow.draw(at: centre, scale: zoom, tint: .systemRed, animated: false, marker: false)
            }
            if let id = obviousID,
               let lem = game?.lemmings.first(where: { $0.id == id && $0.active }) {
                let centre = precisionLens.display(CGPoint(x: origin.x + (CGFloat(lem.x) - cameraX) * zoom,
                    y: origin.y + (CGFloat(lem.y - 6) - cameraY) * zoom))
                LemmingSelectionGlow.draw(at: centre, scale: zoom,
                    tint: assignmentHighlight.target != nil ? .systemYellow : .systemGreen,
                    animated: !reduceMotion && !reduceFlashes, direction: lem.direction, pulseTime: obviousPulseTime)
            }
        }
        updateSpeedTrails()
        NSColor.black.setFill(); bounds.fill()
        guard let game, let terrain else { rescueDecoration.hideHaze(); return }
        speedTrails.draw(enabled: usesTrails && menuRows == nil, in: playfieldRect) {
            drawWorld(game, terrain: terrain)
        }
        if let context = NSGraphicsContext.current?.cgContext {
            let showsHaze = menuRows == nil
                && MacRescueDecoration.showsHaze(amount: completionGlowAmount, enabled: hdEffectsEnabled && !reduceFlashes)
            rescueDecoration.drawCue(in: self, rect: playfieldRect, amount: completionGlowAmount, context: context, showsHaze: showsHaze)
        }
        FailureMoodOverlay.draw(in: playfieldRect, amount: failureMoodAmount)
        if menuRows == nil {
            let noticeX = playfieldRect.minX + 12
            let top = playfieldRect.minY + 12
            let badgeSize = precisionStatus.draw(at: CGPoint(x: noticeX, y: top),
                scale: bounds.width >= 960 ? 2 : 1, opacity: precisionStatusOpacity)
            var noticeY = top + (badgeSize.height > 0 ? badgeSize.height + 4 : 0)
            if let origin = rewindOriginTick, origin > rewindCurrentTick {
                noticeY += RewindTransportCue.draw(origin: CGPoint(x: noticeX, y: noticeY),
                    currentTick: rewindCurrentTick, originTick: origin,
                    ticksPerSecond: Lemmings3Runtime.ticksPerSecond, scale: zoom) + 4
            }
            assignmentHighlight.drawNotice(at: CGPoint(x: noticeX, y: noticeY))
        }
    }
    private func drawLemmings(_ game: Lemmings3Runtime, ghostsOnly: Bool, hotSeatColour: ReplayGhostColour? = nil) {
        var selectedID = !ghostsOnly && hotSeatColour == nil && !GameCursor.gameplaySuppressed && menuRows == nil
            ? highlightedLemmingID : nil
        let pulseTime = !ghostsOnly && hotSeatColour == nil
            ? directionPulse.elapsed(target: lemmingSelectionStyle == .modern ? selectedID : nil,
                direction: game.lemmings.first(where: { $0.id == selectedID })?.direction ?? 0, at: ProcessInfo.processInfo.systemUptime) : nil
        if !ghostsOnly && hotSeatColour == nil {
            if lemmingSelectionStyle == .modern, !GameCursor.gameplaySuppressed, menuRows == nil {
                let now = ProcessInfo.processInfo.systemUptime
                selectionFade.set(selectedID, at: now)
                let selection = selectionFade.sample(at: now)
                selectedID = selection?.value
                selectionOpacity = selection?.opacity ?? 1
            } else { selectionFade.reset() }
        }
        var selectedSprite: (pixels: CGImage, rect: CGRect)?
        if !ghostsOnly && hotSeatColour == nil {
            crowdPresentation.begin(tick: game.tick, zoom: zoom,
                enabled: gameplayCursorStyle == .modern && menuRows == nil)
        }
        for lem in game.lemmings where lem.active {
            let pose = Lemmings3ActorPose.select(lem, in: game) { sprites.indices.contains($0) ? sprites[$0].count : 0 }
            if lem.state == .trapped && pose == nil { continue }
            let lixMapping = LixArtworkRenderer.l3Mapping(lem.state)
            let lix = GameArtworkSkin.lixEnabled ? LixArtworkRenderer.shared.frame(
                activity: lixMapping.activity, animationFrame: lem.age, facingLeft: lem.direction < 0) : nil
            guard let sprite = lix?.image ?? pose.map({ sprites[$0.animation][$0.frame] }) else { continue }
            let spriteX = CGFloat(lem.x) - (lix?.footX ?? sprite.size.width / 2 - CGFloat(pose?.offsetX ?? 0))
            let spriteY = CGFloat(lem.y) - (lix?.footY ?? sprite.size.height - CGFloat(pose?.offsetY ?? 0))
            let spriteKey = lix?.cacheKey ?? "\(pose?.animation ?? 0)-\(pose?.frame ?? 0)"
            if ghostsOnly {
                let motion = speedTrails.motion(actor: lem.id)
                let rect = CGRect(x: origin.x + (spriteX - cameraX) * zoom,
                    y: origin.y + (spriteY - cameraY) * zoom,
                    width: sprite.size.width * zoom, height: sprite.size.height * zoom)
                speedTrails.drawBehind(actor: lem.id, sprite: sprite, in: rect, motion: motion,
                    pixelSize: CGSize(width: zoom, height: zoom))
                continue
            }
            if let hotSeatColour {
                let rect = CGRect(x: origin.x + (spriteX - cameraX) * zoom,
                    y: origin.y + (spriteY - cameraY) * zoom,
                    width: sprite.size.width * zoom, height: sprite.size.height * zoom)
                hotSeatGhostSprites.draw(sprite, key: spriteKey,
                    colour: hotSeatColour, in: rect)
                continue
            }
            let spriteRect = CGRect(x: origin.x + (spriteX - cameraX) * zoom,
                y: origin.y + (spriteY - cameraY) * zoom,
                width: sprite.size.width * zoom, height: sprite.size.height * zoom)
            crowdPresentation.drawBehind(sprite, id: lem.id, rect: spriteRect,
                worldRect: CGRect(x: spriteX, y: spriteY,
                    width: sprite.size.width, height: sprite.size.height))
            drawImage(sprite, x: spriteX, y: spriteY)
            let pixels = (assignmentPulse.target == lem.id || selectedID == lem.id)
                ? sprite.cgImage(forProposedRect: nil, context: nil, hints: nil) : nil
            if assignmentPulse.target == lem.id, let pixels {
                assignmentPulse.draw(sprite: pixels, in: spriteRect, scale: zoom,
                    reduceMotion: reduceMotion, reduceFlashes: reduceFlashes)
            }
            if selectedID == lem.id, let pixels {
                selectedSprite = (pixels, spriteRect)
            }
            if lem.charmedBy != nil {
                GameTypography.annotation(L10n.text("Charmed"), at: NSPoint(x: origin.x + (CGFloat(lem.x - 8) - cameraX) * zoom,
                    y: origin.y + (CGFloat(lem.y - 30) - cameraY) * zoom), palette: .green)
            }
            if let tool = lem.tool ?? lem.mobilityTool {
                let label = lem.tool == nil ? L10n.text("\(tool.label) \((lem.mobilityTicks + 22) / 23)s") : "\(tool.label)\(lem.quantity)"
                GameTypography.annotation(label, at: NSPoint(x: origin.x + (CGFloat(lem.x - 4) - cameraX) * zoom, y: origin.y + (CGFloat(lem.y - 23) - cameraY) * zoom), palette: .blue)
            }
        }
        if !ghostsOnly && hotSeatColour == nil { crowdPresentation.finish() }
        if hotSeatColour == nil, lemmingSelectionStyle == .modern, let selectedSprite {
            selectionEffect = LemmingSelectionEffect(sprite: selectedSprite.pixels,
                rect: precisionLens.display(selectedSprite.rect), clipRect: playfieldRect,
                time: reduceMotion || reduceFlashes ? nil : Double(game.tick) / Lemmings3Runtime.ticksPerSecond,
                direction: game.lemmings.first(where: { $0.id == selectedID })?.direction ?? 0,
                directionTime: reduceMotion || reduceFlashes ? nil : pulseTime)
            selectionEffect?.opacity = selectionOpacity
        }
    }
    private func drawBackgroundImage(_ image: NSImage, x: CGFloat, y: CGFloat) {
        drawImage(image, x: x, y: y)
    }
    private func drawWorld(_ game: Lemmings3Runtime, terrain: NSImage) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: playfieldRect).addClip()
        precisionLens.applyToCurrentGraphicsContext()
        drawBackgroundImage(terrain, x: 0, y: 0)
        for (id, x, y, entrance, frames) in objects {
            let isTrap = game.configuration.traps.contains { $0.id == id }
            let index = isTrap ? game.trapFrame(id: id) : (entrance ? min(frames.count - 1, game.tick / 3) : game.tick / 3 % frames.count)
            drawBackgroundImage(frames[index], x: CGFloat(x), y: CGFloat(y))
        }
        if game.terrainEdits != renderedEdits {
            var pixels = foregroundPixels
            for (index, filled) in game.terrainEdits {
                pixels[index] = filled ? brickPixels[(index / mapWidth % 8) * 8 + index % mapWidth % 8] : 255
            }
            if let frame = try? image(width: mapWidth, height: mapHeight, pixels: pixels, palette: palette, opaque: pixels.map { $0 != 255 }, category: terrainCategory) {
                foreground = frame; renderedEdits = game.terrainEdits
            }
        }
        if let foreground { drawBackgroundImage(foreground, x: 0, y: 0) }
        if usesTrails { drawLemmings(game, ghostsOnly: true) }
        for pickup in game.pickups where pickup.quantity > 0 {
            if let frame = pickupImages[pickup.tool.rawValue] { drawImage(frame, x: CGFloat(pickup.x), y: CGFloat(pickup.y)) }
        }
        // Native sprite banks and palettes; animation IDs and anchors remain provisional.
        for creature in game.creatures where creature.alive {
            let animation = creature.direction > 0 ? 0 : 1
            if let bank = creatureImages[creature.kind.rawValue], bank.indices.contains(animation), !bank[animation].isEmpty {
                let frame = bank[animation][creature.age / 3 % bank[animation].count]
                drawImage(frame, x: CGFloat(creature.x) - frame.size.width / 2, y: CGFloat(creature.y) - frame.size.height)
            }
        }
        /**
         * Thrown explosives reuse pickup art until their native effect frames and anchors are mapped.
         */
        for item in game.explosives {
            if let frame = pickupImages[item.tool.rawValue] { drawImage(frame, x: CGFloat(item.x - 4), y: CGFloat(item.y - 7)) }
            let seconds = (item.fuseTicks - item.age + 22) / 23
            GameTypography.annotation("\(seconds)", at: NSPoint(x: origin.x + (CGFloat(item.x - 2) - cameraX) * zoom,
                y: origin.y + (CGFloat(item.y - 14) - cameraY) * zoom), palette: .green)
        }
        for blast in game.blasts {
            if !reduceFlashes {
                ExplosionHDR.drawCore(at: CGPoint(x: origin.x + (CGFloat(blast.x) - cameraX) * zoom,
                    y: origin.y + (CGFloat(blast.y) - cameraY) * zoom),
                    pixel: CGSize(width: zoom, height: zoom), phase: game.tick - blast.tick)
            }
        }
        for burst in explosionTimeline.bursts {
            ExplosionHDR.drawSpray(burst, at: game.tick,
                origin: CGPoint(x: origin.x + (CGFloat(burst.x) - cameraX) * zoom,
                    y: origin.y + (CGFloat(burst.y) - cameraY) * zoom),
                pixel: CGSize(width: zoom, height: zoom))
        }
        for shot in game.fireballs {
            let strip = Lemmings3Runtime.Fireball.animation
            if sprites.indices.contains(strip), sprites[strip].indices.contains(shot.animationFrame) {
                let sprite = sprites[strip][shot.animationFrame]
                drawImage(sprite, x: CGFloat(shot.x) - sprite.size.width / 2, y: CGFloat(shot.y) - sprite.size.height / 2)
                continue
            }
            let rect = NSRect(x: origin.x + (CGFloat(shot.x - 3) - cameraX) * zoom,
                y: origin.y + (CGFloat(shot.y - 2) - cameraY) * zoom, width: 6 * zoom, height: 4 * zoom)
            if SequelArtworkPreference.enabled, let fireball = SequelEffectArtwork.fireballImage {
                fireball.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
            } else {
                NSColor.cyan.setFill()
                NSBezierPath(ovalIn: rect).fill()
            }
        }
        for frame in visibleHotSeatFrames(at: game.tick) {
            if case .lemmings3(let ghost) = frame.state {
                drawLemmings(ghost, ghostsOnly: false, hotSeatColour: frame.colour)
            }
        }
        drawLemmings(game, ghostsOnly: false)
        NSGraphicsContext.restoreGraphicsState()
        drawInterface()
        if !GameCursor.gameplaySuppressed, let point = pointerPosition ?? controllerPointer, playfieldRect.contains(point) {
            if showReticleCount {
                let centres = game.lemmings.filter { $0.active }.map {
                    precisionLens.display(CGPoint(x: origin.x + (CGFloat($0.x) - cameraX) * zoom,
                            y: origin.y + (CGFloat($0.y - 8) - cameraY) * zoom))
                }
                let count = SkillCursorBadge.count(centres: centres, at: point, scale: zoom)
                SkillCursorBadge.drawCount(count, at: point, scale: zoom, size: skillCursorIconSize, icon: skillCursorIconSize == .none ? nil : skillBadge, in: playfieldRect)
            }
            let target = pointerTarget
            let eligible = Lemmings3Runtime.Action.allCases.indices.contains(selectedAction)
                && target.map { game.canAssign(Lemmings3Runtime.Action.allCases[selectedAction], to: $0) } == true
            GameCursor.drawPlayfieldPointer(at: point, scale: zoom,
                tint: GameCursor.targetTint(eligible: eligible, occupied: target != nil), original: gameplayCursorStyle == .original,
                occupied: target != nil, eligible: eligible)
            if (0..<5).contains(selectedAction) {
                let remaining: Int? = selectedAction == 3
                    ? target.flatMap { id in game.lemmings.first(where: { $0.id == id })?.quantity } : nil
                SkillCursorBadge.draw(icon: skillBadge, index: selectedAction, at: point,
                    scale: zoom, tint: .systemGreen, size: skillCursorIconSize, reduceMotion: reduceMotion || reduceFlashes,
                    remaining: remaining, in: playfieldRect)
                scheduleSkillBadgeRedraw(active: paused && remaining == 1 && !reduceMotion && !reduceFlashes && skillCursorIconSize != .none)
            }
        }
        if turnBadge.superview == nil { addSubview(turnBadge) }
        turnBadge.place(in: playfieldRect)
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        layoutTimeline()
        if menuRows == nil, directionPoint == nil, !readOnlyReplay, timeline.beginMapDrag(at: point) || timeline.click(at: point) { return }
        let sx = (point.x - screenOrigin.x) / zoom, sy = (point.y - screenOrigin.y) / zoom
        if let rows = menuRows {
            let row = Int((sy - 39) / 16)
            if sx >= 32 && sx < 288 && sy >= 39 && row >= 0 && row < rows.count { onMenuRow?(row) }
            return
        }
        if directionPoint != nil {
            let rect = directionPickerRect
            if rect.contains(CGPoint(x: sx, y: sy)) {
                let dx = Int((sx - rect.minX) / 14) - 1, dy = Int((sy - rect.minY) / 14) - 1
                if let direction = Lemmings3Runtime.Direction.allCases.first(where: { $0.dx == dx && $0.dy == dy }) { onDirection?(direction) }
            } else { directionPoint = nil; onCancelDirection?() }
            needsDisplay = true; return
        }
        let transportX = sx - panelShift / zoom
        if variableSpeedEnabled, let part = SpeedPanelControls.part(at: CGPoint(x: transportX, y: sy), in: CGRect(x: 214, y: 172, width: 35, height: 40)) {
            if part == 0 { onSpeedPress?(event.timestamp, event.clickCount) }
            else { onSpeedStep?(part, event.timestamp) }
            return
        }
        if skillGroupFrame.contains(point) {
            let slot = min(4, Int((point.x - skillGroupFrame.minX) / (skillGroupFrame.width / 5)))
            onPanel?(slot, event.clickCount); return
        }
        if sy >= 172 && sy < 212, let slot = Lemmings3Panel.slot(at: transportX), slot >= 6 {
            onPanel?(slot, event.clickCount); return
        }
        if gameMenuFrame.contains(point) { onMenu?(); return }
        guard playfieldRect.contains(point) else { return }
        let source = precisionLens.source(point)
        onClick?(Int((source.x - screenOrigin.x) / zoom + cameraX),
                 Int((source.y - screenOrigin.y) / zoom - 12 + cameraY))
    }
    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard menuRows == nil, directionPoint == nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard playfieldRect.contains(point) else { return }
        let source = precisionLens.source(point)
        onCarrierClick?(Int((source.x - screenOrigin.x) / zoom + cameraX),
                        Int((source.y - screenOrigin.y) / zoom - 12 + cameraY))
    }
    override func mouseDragged(with event: NSEvent) {
        if timeline.draggingMap { timeline.dragMap(to: convert(event.locationInWindow, from: nil)) }
        else { super.mouseDragged(with: event) }
    }
    override func mouseUp(with event: NSEvent) {
        if timeline.draggingMap { timeline.endMapDrag(); return }
        onSpeedRelease?(event.timestamp)
    }
    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { super.keyDown(with: event); return }
        if event.isARepeat, [" ", "p"].contains(event.charactersIgnoringModifiers ?? "") { return }
        if let rows = menuRows {
            if event.keyCode == 125 { menuSelection = (menuSelection + 1) % rows.count }
            else if event.keyCode == 126 { menuSelection = (menuSelection + rows.count - 1) % rows.count }
            else if event.keyCode == 36 || event.keyCode == 49 { onMenuRow?(menuSelection) }
            else if event.keyCode == 53 { onMenu?() }
            needsDisplay = true; return
        }
        if directionPoint != nil {
            if event.keyCode == 53 { directionPoint = nil; onCancelDirection?(); needsDisplay = true }
            return
        }
        switch event.keyCode {
        case 123: pan(-24, 0); return
        case 124: pan(24, 0); return
        case 125: pan(0, 16); return
        case 126: pan(0, -16); return
        default: break
        }
        if let text = event.charactersIgnoringModifiers { onKey?(text) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect], owner: self)
        tracking = area; addTrackingArea(area)
    }
    override func resetCursorRects() {
        guard menuRows == nil else {
            addCursorRect(bounds, cursor: NSCursor.arrow)
            return
        }
        GameCursor.addCursorRects(in: self, cursor: GameCursor.gameplayCursor, over: playfieldRect,
            elsewhere: GameCursor.controlCursor(scale: zoom))
    }
    override func cursorUpdate(with event: NSEvent) {
        updateSystemCursor(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updateSystemCursor(at: point)
        trackPointer(at: point)
    }
    private func updateSystemCursor(at point: CGPoint) {
        GameCursor.update(
            at: point,
            hidingInside: menuRows == nil && navigationFrame?.contains(point) != true ? playfieldRect : nil,
            controlScale: menuRows == nil ? zoom : nil)
    }
    private func trackPointer(at p: CGPoint) {
        controllerPointer = nil
        assignmentHighlight.clear()
        pointerPosition = navigationFrame?.contains(p) == true ? nil : p
        hoveredLemming = pointerTarget
        toolTip = nil
        needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) {
        pointerPosition = nil
        hoveredLemming = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }
    private var directionPickerRect: CGRect {
        let point = directionPoint ?? .zero
        return CGRect(x: max(1, min(277, point.x - cameraX - 21)), y: max(13, min(129, point.y - cameraY - 32)), width: 42, height: 42)
    }
    private func drawInterface() {
        guard let art = panelArt, let game else { return }
        let (readout, rows, scale) = statusLayout(statusColumns(game, art: art))
        NSColor.black.setFill()
        readout.fill()
        for (index, row) in rows.enumerated() {
            var x = readout.minX + 2
            let y = readout.minY + CGFloat(index) * 22 + 3
            for column in row {
                art.text(column.text, x: x, y: y, scale: scale)
                x += column.width * scale
            }
        }
        if !readOnlyReplay {
            let menu = gameMenuFrame
            menu.fill()
            GameControlText.draw(L10n.text("MENU"), in: menu.insetBy(dx: 4, dy: 0), alignment: .center)
        }
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform(); transform.translateX(by: screenOrigin.x, yBy: screenOrigin.y); transform.scale(by: zoom); transform.concat()
        NSGraphicsContext.current?.imageInterpolation = .none
        func local(_ frame: CGRect) -> CGRect {
            CGRect(x: (frame.minX - screenOrigin.x) / zoom, y: (frame.minY - screenOrigin.y) / zoom,
                width: frame.width / zoom, height: frame.height / zoom)
        }
        NSGraphicsContext.saveGraphicsState()
        if !readOnlyReplay {
            NSGraphicsContext.current?.cgContext.translateBy(x: panelShift / zoom, y: 0)
            CGRect(x: 175, y: 172, width: 145, height: 40).clip()
        }
        art.normal.draw(in: CGRect(x: 0, y: 172, width: 320, height: 40), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
        for slot in readOnlyReplay ? [] : (fast ? [6] : []) + (paused ? [7] : []) {
            let left = CGFloat(Lemmings3Panel.edges[slot]), width = CGFloat(Lemmings3Panel.edges[slot + 1]) - left
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: CGRect(x: left, y: 172, width: width, height: 40)).addClip()
            art.pressed.draw(in: CGRect(x: 0, y: 172, width: 320, height: 40), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
            NSGraphicsContext.restoreGraphicsState()
        }
        if forumAbortAllowed == false {
            NSColor(white: 0, alpha: 0.55).setFill()
            CGRect(x: Lemmings3Panel.edges[8], y: 172, width: Lemmings3Panel.edges[9] - Lemmings3Panel.edges[8], height: 40).fill()
        }
        if readOnlyReplay {
            NSColor(white: 0, alpha: 0.55).setFill()
            for slot in [0, 1, 2, 3, 4, 6, 7, 8] {
                CGRect(x: Lemmings3Panel.edges[slot], y: 172, width: Lemmings3Panel.edges[slot + 1] - Lemmings3Panel.edges[slot], height: 40).fill()
            }
        }
        SpeedPanelControls.draw(in: CGRect(x: 214, y: 172, width: 35, height: 40), label: speedLabel, active: fast, arrows: variableSpeedEnabled)
        // Time stays inside its own panel cell, never above a lemming.
        let seconds = max(0, game.remainingSeconds)
        let clockScale = max(0.85, min(1.9, 2 / zoom))
        art.text(String(format: "%02d", seconds / 60), x: 195 - 8 * clockScale, y: 177, scale: clockScale)
        art.text(String(format: "%02d", seconds % 60), x: 195 - 8 * clockScale, y: 177 + 9 * clockScale, scale: clockScale)
        NSGraphicsContext.restoreGraphicsState()
        if let context = NSGraphicsContext.current?.cgContext,
           let pixels = bitmapCache.pixels(art.normal) {
            NSColor.black.setFill(); local(skillGroupFrame).fill()
            for index in 0..<5 {
                let frame = local(skillFrame(index))
                context.saveGState()
                context.translateBy(x: frame.minX, y: frame.minY)
                context.scaleBy(x: 1 / zoom, y: 1 / zoom)
                let displayFrame = CGRect(origin: .zero, size: skillFrame(index).size)
                let displayGroup = CGRect(x: -CGFloat(index) * displayFrame.width, y: 0,
                    width: skillGroupFrame.width, height: skillGroupFrame.height)
                GameControlGroupArt.draw(in: context, frame: displayFrame, group: displayGroup,
                    selected: index == selectedAction, face: .skill(index))
                context.restoreGState()
                if let icon = Lemmings3PanelArt.skillGlyph(in: pixels, index: index) {
                    let box = frame.insetBy(dx: 4 / zoom, dy: 4 / zoom)
                    let fit = min(box.width * zoom / CGFloat(icon.width), box.height * zoom / CGFloat(icon.height))
                    let pixelScale = fit >= 1 ? floor(fit) : 1 / ceil(1 / fit)
                    let size = CGSize(width: CGFloat(icon.width) * pixelScale / zoom,
                        height: CGFloat(icon.height) * pixelScale / zoom)
                    context.saveGState()
                    context.clip(to: box)
                    context.setAlpha(readOnlyReplay || forumBudget?[index] == 0 ? 0.35 : 1)
                    GameStoneArt.drawImage(icon, in: CGRect(x: box.midX - size.width / 2,
                        y: box.midY - size.height / 2, width: size.width, height: size.height), context: context)
                    context.restoreGState()
                }
                if let values = forumBudget, let remaining = values[index] {
                    let label = NSAttributedString(string: String(remaining), attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .bold),
                        .foregroundColor: NSColor.white, .backgroundColor: NSColor.black])
                    label.draw(at: CGPoint(x: frame.minX + 2 / zoom, y: frame.maxY - 11 / zoom))
                }
            }
            if let id = hoveredLemming, let lem = game.lemmings.first(where: { $0.id == id }),
               let tool = lem.tool ?? lem.mobilityTool, let icon = pickupImages[tool.rawValue] {
                let frame = local(skillFrame(3)).insetBy(dx: 4 / zoom, dy: 4 / zoom)
                NSColor.black.setFill(); frame.fill()
                let height = max(1, min(frame.width, frame.height - 18 / zoom))
                icon.draw(in: CGRect(x: frame.midX - height / 2, y: frame.minY, width: height, height: height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.none.rawValue])
                art.text(String(lem.quantity), x: frame.minX, y: frame.maxY - 16 / zoom, scale: 2 / zoom)
            }
        }
        if directionPoint != nil {
            let rect = directionPickerRect
            for direction in Lemmings3Runtime.Direction.allCases {
                let x = rect.minX + CGFloat(direction.dx + 1) * 14, y = rect.minY + CGFloat(direction.dy + 1) * 14
                NSColor(calibratedWhite: 0.12, alpha: 1).setFill(); CGRect(x: x, y: y, width: 13, height: 13).fill()
                let frame = Lemmings3Panel.directionFrame(direction)
                let animation = Lemmings3Panel.directionAnimation
                if sprites.indices.contains(animation), sprites[animation].indices.contains(frame) {
                    sprites[animation][frame].draw(in: CGRect(x: x, y: y, width: 13, height: 13),
                        from: CGRect(x: 1, y: 1, width: 13, height: 13),
                        operation: .sourceOver, fraction: 1, respectFlipped: true,
                        hints: [.interpolation: NSImageInterpolation.none.rawValue])
                } else {
                    NSColor(calibratedRed: 0.8, green: 0.92, blue: 0.6, alpha: 1).setStroke()
                    let centre = CGPoint(x: x + 6, y: y + 6), dx = CGFloat(direction.dx), dy = CGFloat(direction.dy)
                    let tip = CGPoint(x: centre.x + dx * 4, y: centre.y + dy * 4)
                    let path = NSBezierPath(); path.move(to: CGPoint(x: centre.x - dx * 3, y: centre.y - dy * 3)); path.line(to: tip)
                    path.move(to: CGPoint(x: tip.x - dx * 3 - dy * 2, y: tip.y - dy * 3 + dx * 2)); path.line(to: tip)
                    path.line(to: CGPoint(x: tip.x - dx * 3 + dy * 2, y: tip.y - dy * 3 - dx * 2)); path.lineWidth = 1; path.stroke()
                }
            }
        }
        if let rows = menuRows {
            NSColor.black.withAlphaComponent(0.86).setFill(); CGRect(x: 22, y: 16, width: 276, height: 184).fill()
            art.text(L10n.text("LEMMINGS 3"), x: 112, y: 23)
            for (index, row) in rows.enumerated() {
                let text = BitmapLatinGlyphs.uppercase(row, locale: L10n.interface.locale)
                let height = art.font.bitmap.height(of: text)
                if index == menuSelection { NSColor(calibratedWhite: 0.22, alpha: 1).setFill(); CGRect(x: 30, y: 38 + index * 16, width: 260, height: max(15, height + 3)).fill() }
                let top = height == 8 ? 42 : 39 + (16 - height) / 2
                art.text(row, x: 39, y: CGFloat(top + index * 16))
            }
            if !menuNotice.isEmpty { art.text(menuNotice, x: 36, y: 182, scale: 0.75) }
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    func panAtPointer(seconds: Double) {
        guard menuRows == nil, directionPoint == nil, window?.isKeyWindow == true,
              let p = pointerPosition, playfieldRect.contains(p) else { return }
        let x = (p.x - origin.x) / zoom, y = (p.y - origin.y) / zoom
        let dx: CGFloat = x < 5 ? -1 : x > 315 ? 1 : 0
        let dy: CGFloat = y < 5 ? -1 : y > 155 ? 1 : 0
        if dx != 0 || dy != 0 { pan(dx * seconds * 100, dy * seconds * 100) }
    }
    func focusLemming(_ id: Int) {
        guard let lem = game?.lemmings.first(where: { $0.id == id && $0.active }) else { return }
        pan(CGFloat(lem.x) - 160 - cameraX, CGFloat(lem.y) - 80 - cameraY)
        assignmentHighlight.show(id); needsDisplay = true
    }
    func centre(onEntrance: Bool) {
        guard let game, let point = onEntrance ? game.configuration.entrance : game.configuration.exits.first else { return }
        pan(CGFloat(point.x) - 160 - cameraX, CGFloat(point.y) - 80 - cameraY)
    }
    func restoreCamera(x: CGFloat, y: CGFloat) { pan(x - cameraX, y - cameraY) }
    fileprivate func pan(_ x: CGFloat, _ y: CGFloat) {
        if precisionLens.active {
            let camera = precisionLens.clampedCamera(CGPoint(x: cameraX + x, y: cameraY + y),
                playfield: playfieldRect, scaleX: zoom, scaleY: zoom,
                level: CGRect(x: 0, y: 0, width: mapWidth, height: mapHeight))
            cameraX = camera.x; cameraY = camera.y; needsDisplay = true
            return
        }
        cameraX = max(0, min(CGFloat(max(0, mapWidth - 320)), cameraX + x))
        cameraY = max(0, min(CGFloat(max(0, mapHeight - 160)), cameraY + y)); needsDisplay = true
    }
    override func scrollWheel(with event: NSEvent) {
        guard menuRows == nil, directionPoint == nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        if playfieldRect.contains(point), game?.isComplete == false {
            switch precisionScroll.handle(event, zoomEnabled: scrollWheelZoomEnabled) {
            case .zoom(let action): onPrecisionScroll?(action, point); return
            case .consumed: return
            case .pan: break
            }
        }
        pan(event.modifierFlags.contains(.shift) ? event.scrollingDeltaY * 4 : event.scrollingDeltaX * 4,
            event.modifierFlags.contains(.shift) ? 0 : event.scrollingDeltaY * 4)
    }
}
#endif
