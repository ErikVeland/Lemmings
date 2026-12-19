#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAudio
import LemmingsAppCore
import LemmingsMobileCore
import NxlvKit
import UIKit
import AVFAudio

/// Uses the shared music decks and level-theme assignment on iPad.
@MainActor final class MobileMusic {
    static let shared = MobileMusic()
    private var module = ModuleMusicPlayer()
    private var recordings = SoundtrackPlayer()
    private var dj = AdaptiveDJPlayer()
    private lazy var resultFade = ResultMusicFade(module: module, recordings: recordings, dj: dj)
    private var playing: String?
    private var usingRecording = false
    private var usingDJ = false
    private var journeyAttempt: UUID?
    private var paused = true
    private var resultComplete = false
    private var inactive = false
    private var speed = 1.0
    private var rewinding = false
    private var pitch = GameplayMusicPitch()
    private var failureMusic = FailureMusicTransition()
    private let nukeMood = NukeMusicSweep()
    private var resultTransitionTask: Task<Void, Never>?
    private var lastTrack: URL?
    private var lastPitchCents: Double?
    private var appliedRespectMuteSetting: Bool?
    private var cachedSettings = MobileSettings.current(from: .standard)
    private var cachedSoundtrackNames: [String]?
    private var profileID = MobileProfiles.defaultID
    private var compositionID: String?
    /// The starting library theme stays fixed unless the user skips it.
    private var menuTheme: MenuThemeSelection.Choice?
    /// Launch loads art, saves and sync on many threads at once. A first theme
    /// started during that burst underruns its render thread and crackles.
    private static let launchSettleSeconds = 1.5
    private var launchSettled = false
    var startupAuthenticationPending = false
    private var launchSettleTask: Task<Void, Never>?
    private var requestedMenu = (visible: false, active: false)
    private static let menuSpinDownSeconds = 0.12
    // Includes the tracker's existing 186 ms PCM reserve before its short brake.
    private static let menuSpinDownParkSeconds = 0.35
    private var menuSpinDownTask: Task<Void, Never>?
    private let menuAudio = MobileAudioSessionController()
    private var menuAudioReady = false
    private var menuActivationPending = false
    private var menuKey: String { "menu|" + soundtrack }
    private(set) var currentTrackTitle: String?
    private(set) var currentSoundtrackName: String?
    var onTrackChange: ((String, String) -> Void)?
    var currentTrackURL: URL? { usingDJ ? dj.currentURL : lastTrack }
    private let audioObservers = MobileNotificationObserverBag()
    var audioDiagnostics: [AudioBufferStatistics] {
        usingDJ ? dj.audioDiagnostics : usingRecording ? [recordings.audioDiagnostics].compactMap { $0 } : [module.audioDiagnostics]
    }
    private init() {
        MobileAudioEventLog.start()
        connectFailureMusic()
        audioObservers.append(NotificationCenter.default.addObserver(
            forName: MusicLibrary.changed, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshSoundtrackRoster() }
        })
        audioObservers.append(NotificationCenter.default.addObserver(
            forName: GameResources.changed, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let requestedMenu = self.requestedMenu
                self.stop()
                self.cachedSoundtrackNames = nil
                self.menuTheme = nil
                self.macintoshMusic = GameResources.resourceURL.flatMap {
                    ClassicMacMusicLibrary(root: $0.appendingPathComponent("MacMusic"))
                }
                self.applySettings()
                self.setMenu(visible: requestedMenu.visible, active: requestedMenu.active)
            }
        })
        audioObservers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Background entry also stops gameplay and invalidates delayed activation.
                self.requestedMenu.active = false
                self.suspend()
            }
        })
        audioObservers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let resumeMenu = self.playing == self.menuKey && !self.inactive
                self.stop()
                // Media-services resets invalidate every existing engine and audio unit.
                self.module = ModuleMusicPlayer()
                self.recordings = SoundtrackPlayer()
                self.dj = AdaptiveDJPlayer()
                self.resultFade = ResultMusicFade(module: self.module, recordings: self.recordings, dj: self.dj)
                self.appliedRespectMuteSetting = nil
                self.applySettings()
                if resumeMenu && UIApplication.shared.applicationState == .active {
                    self.setMenu(visible: true, active: true)
                }
            }
        })
    }
    private func connectFailureMusic() {
        failureMusic.onChange = { [weak self] rate in
            self?.module.setTempoScale(rate); self?.recordings.setPlaybackRate(rate); self?.dj.setPlaybackRate(rate)
        }
        nukeMood.onChange = { [weak self] amount in
            self?.module.setNukeAmount(Float(amount)); self?.recordings.setNukeAmount(Float(amount)); self?.dj.setNukeAmount(Float(amount))
        }
    }

    private var settings: MobileSettings { cachedSettings }
    private var musicRoot: URL? { GameResources.resourceURL?.appendingPathComponent("Music") }
    /// The rendered Macintosh SONG bank, as in the Mac app.
    private(set) var macintoshMusic = GameResources.resourceURL.flatMap { ClassicMacMusicLibrary(root: $0.appendingPathComponent("MacMusic")) }
    private var isTestAudioMuted: Bool { ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] == "muted" }

    var soundtrackNames: [String] {
        if let cachedSoundtrackNames { return cachedSoundtrackNames }
        let names = ["Original"] + (macintoshMusic == nil ? [] : [Self.macintosh]) + ["Adaptive DJ"] + (musicRoot.map { SoundtrackPlayer.soundtracks(at: $0).keys.sorted() } ?? [])
        cachedSoundtrackNames = names
        return names
    }
    private func refreshSoundtrackRoster() {
        cachedSoundtrackNames = nil
        if let root = musicRoot { loadDJLibrary(at: root) }
    }

    private func loadDJLibrary(at root: URL, source: URL? = nil) {
        var pools = SoundtrackPlayer.djSoundtracks(at: root, seasonal: false)
        for (name, tracks) in SoundtrackPlayer.djSoundtracks(at: root, seasonal: true) {
            pools[name, default: []].append(contentsOf: tracks)
        }
        if let source { pools["Original", default: []].append(source) }
        dj.load(soundtracks: pools, catalogueRoot: root)
    }
    var soundtrack: String {
        get {
            if settings.soundtrack == "Original", !hasOriginalMusic {
                if soundtrackNames.contains("Traditional Remixes") { return "Traditional Remixes" }
                if soundtrackNames.contains("Lix") { return "Lix" }
            }
            return soundtrackNames.contains(settings.soundtrack) ? settings.soundtrack : "Original"
        }
        set {
            var value = settings; value.soundtrack = newValue
            value.classic.music = Self.source(soundtrack: newValue)
            value.save(to: .standard, profileID: profileID)
            cachedSettings = value
            stop()
        }
    }
    var isEnabled: Bool {
        get { settings.musicEnabled }
        set { var value = settings; value.musicEnabled = newValue; value.save(to: .standard, profileID: profileID); applySettings() }
    }
    static let macintosh = "Macintosh"
    /// The shared setting that matches a mobile soundtrack choice.
    static func source(soundtrack: String) -> ClassicMusicSource {
        if soundtrack == "Lix" || soundtrack == "Traditional Remixes" { return .remix(name: soundtrack) }
        return soundtrack == "Adaptive DJ" ? .adaptiveDJ : soundtrack == macintosh ? .macintoshMIDI : .amigaModules
    }

    private var hasOriginalMusic: Bool {
        macintoshMusic != nil || ["lemmings_music_mod", "lemmings_2_music_mod_tsyu", "lemmings_3_music_mod_tsyu"]
            .contains { BundledGameResources.music($0, in: GameResources.bundle) != nil }
    }

    private func playLix(index: Int, identity: String, menu: Bool = false) -> Bool {
        guard LixSoundtrack.start(player: dj, resources: Bundle.main.resourceURL,
            position: index, identity: identity, menu: menu, preferRemixes: soundtrack != "Lix",
            continuingJourney: !menu && journeyAttempt != nil && usingDJ) else { return false }
        module.stop(); recordings.stop()
        usingDJ = true; usingRecording = false; playing = identity
        dj.onTrackChange = { [weak self] _ in self?.announce(self?.dj.currentURL, soundtrack: self?.dj.currentURL?.path.contains("Traditional Remixes/") == true ? "Traditional Remixes" : "Lix") }
        announce(dj.currentURL, soundtrack: dj.currentURL?.path.contains("Traditional Remixes/") == true ? "Traditional Remixes" : "Lix")
        applyOutputState()
        return true
    }
    func cycleSoundtrack() {
        let names = soundtrackNames
        soundtrack = names[((names.firstIndex(of: soundtrack) ?? 0) + 1) % names.count]
    }
    func selectProfile(_ id: String) {
        profileID = id
        applySettings()
    }
    func applySettings(profileID: String? = nil) {
        if let profileID { self.profileID = profileID }
        let previousMotion = settings.classic.gameplayMusicMotionEnabled
        cachedSettings = MobileSettings.load(from: .standard, profileID: self.profileID)
        if appliedRespectMuteSetting != settings.respectMuteSetting {
            appliedRespectMuteSetting = settings.respectMuteSetting
            MobileAudioSessionController.applySettings()
        }
        let c = settings.classic
        if !c.gameplayMusicMotionEnabled { pitch = GameplayMusicPitch(); applyPitch() }
        if let playing, !playing.hasSuffix("|" + soundtrack) { stop() }
        module.setEnhancements(c.musicStyle == .modern ? .modern : .faithful)
        dj.setEnhancements(c.musicStyle == .modern ? .modern : .faithful)
        let volume = c.musicVolume
        module.setVolume(volume); recordings.setVolume(volume); dj.setVolume(volume)
        module.setMuted(!isEnabled || isTestAudioMuted)
        recordings.setMuted(!isEnabled || isTestAudioMuted)
        dj.setMuted(!isEnabled || isTestAudioMuted)
        if !isEnabled || volume <= 0 || isTestAudioMuted || (playing == menuKey && !c.menuMusic) { stop() }
        else if previousMotion && !c.gameplayMusicMotionEnabled && paused && playing != menuKey { applyOutputState() }
    }

    /// Plays the main theme while the library shows and no level is open.
    func setMenu(visible: Bool, active: Bool) {
        let active = active && !startupAuthenticationPending && MobileAudioSessionWorkQueue.shared.playbackAllowed
        requestedMenu = (visible, active)
        // Begin braking before settings or layout work during a Duo fold/unfold.
        if !active {
            if MobileAudioSessionWorkQueue.shared.playbackAllowed, playing == menuKey {
                spinDownMenu()
            } else if (playing == menuKey && !inactive) || menuAudioReady || menuActivationPending {
                suspend()
            }
            return
        }
        applySettings()
        guard visible, isEnabled, settings.classic.menuMusic, settings.classic.musicVolume > 0, !isTestAudioMuted else {
            releaseMenuAudio()
            if playing == menuKey { stop() }
            return
        }
        if active, !menuAudioReady, playing == nil || playing == menuKey {
            guard !menuActivationPending else { return }
            menuActivationPending = true
            menuAudio.resume { [weak self] succeeded in
                guard let self else { return }
                self.menuActivationPending = false
                self.menuAudioReady = succeeded
                guard succeeded else { self.releaseMenuAudio(); return }
                self.setMenu(visible: self.requestedMenu.visible, active: self.requestedMenu.active)
            }
            return
        }
        if playing == menuKey {
            if inactive { resume() }
            return
        }
        // A level's attempt owns the decks until it exits and stops them.
        guard active, playing == nil else { return }
        guard launchSettled else {
            guard launchSettleTask == nil else { return }
            launchSettleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.launchSettleSeconds * 1_000_000_000))
                guard let self else { return }
                self.launchSettled = true
                self.launchSettleTask = nil
                // Use the latest library state: a level or the clock may have opened meanwhile.
                self.setMenu(visible: self.requestedMenu.visible, active: self.requestedMenu.active)
            }
            return
        }
        let theme = menuTheme ?? MenuThemeSelection.choose(macintoshAvailable: macintoshMusic != nil,
            otherVersions: musicRoot.map(MenuThemeSelection.otherVersions(at:)) ?? [])
        menuTheme = theme
        usingDJ = false; dj.stop()
        paused = false; inactive = false; resultComplete = false
        speed = 1; rewinding = false; pitch = GameplayMusicPitch(); lastPitchCents = nil
        applyPitch()
        if (soundtrack == "Lix" || soundtrack == "Traditional Remixes" || !hasOriginalMusic), playLix(index: 0, identity: menuKey, menu: true) { return }
        let recording: URL? = switch theme {
        case .macintoshLemming1: macintoshMusic?.root.appendingPathComponent("classic/lemming1.m4a")
        case let .recording(path): musicRoot?.appendingPathComponent(path)
        case .amigaIntro: nil
        }
        if let url = recording {
            module.stop()
            recordings.load([url], originalMix: theme == .macintoshLemming1 || settings.classic.musicStyle == .faithful)
            if recordings.play(index: 0) != nil {
                usingRecording = true; playing = menuKey
                announce(url, soundtrack: soundtrack); applyOutputState(); return
            }
        }
        // Any recording that fails to open falls back to the Amiga intro.
        recordings.stop(); usingRecording = false
        guard let intro = BundledGameResources.music("lemmings_music_mod", in: GameResources.bundle)?.appendingPathComponent("intro.mod") else { return }
        do {
            try module.start()
            guard module.play(url: intro) != nil else { return }
            playing = menuKey; announce(intro, soundtrack: "Original")
            applyOutputState()
        } catch { playing = nil }
    }

    func play(identifier: String, index: Int, title: String, attemptID: UUID, context: MobileMusicContext = .init(),
              usesNeoLemmix: Bool = false) {
        guard !startupAuthenticationPending, MobileAudioSessionWorkQueue.shared.playbackAllowed else { return }
        applySettings()
        guard isEnabled, settings.classic.musicVolume > 0, !isTestAudioMuted else {
            dj.startDownloadedTrack(attempt: attemptID, matching: nil, enabled: false)
            return
        }
        let key = attemptID.uuidString + "|" + soundtrack
        guard resultFade.owner != attemptID, playing != key else { return }
        journeyAttempt = context.isLearningJourney ? attemptID : nil
        resultFade.retire()
        resultTransitionTask?.cancel()
        resultTransitionTask = nil
        resultComplete = false
        nukeMood.reset()
        lastPitchCents = nil
        let position = context.scorePosition ?? index
        let adaptive = soundtrack == "Adaptive DJ"
        let sequelAssignment = MobileMusicAssignment.sequel(identifier: identifier, index: index)
        let sequel = adaptive ? sequelAssignment : nil
        let tune = sequel?.tune ?? MobileMusicAssignment.tune(identifier: identifier, index: position, title: title)
        compositionID = tune.game + "." + tune.track.lowercased()
        dj.setCelebrationAlternates(settings.classic.djIncludesOtherSoundtracks)
        let highlightTune = sequelAssignment?.tune ?? tune
        if dj.startDownloadedTrack(attempt: attemptID, matching: highlightTune.game + "." + highlightTune.track.lowercased(),
                                   enabled: settings.classic.music != .silent) {
            useDJForLevel(key: key)
            return
        }
        if (soundtrack == "Lix" || soundtrack == "Traditional Remixes"), playLix(index: position, identity: key) { return }
        let seasonal = tune.game == "holiday"
        let keepsScore = usesNeoLemmix || context.isLearningJourney
        let cycle = sequel?.cycle ?? (seasonal || keepsScore
            ? MobileMusicAssignment.cycle(tune: tune, index: position, titles: context.titles, isFan: context.isFan) : 0)
        let showcaseIndex: Int?
        if keepsScore {
            showcaseIndex = nil
        } else if let sequel {
            showcaseIndex = sequel.showcaseIndex
        } else {
            showcaseIndex = LevelMusicSelection.showcaseIndex(index: position, titles: context.titles,
                                                             holiday: seasonal, ohNo: tune.game == "ohno")
        }
        let source = moduleURL(tune)
        if playMacintosh(tune: tune, index: position, title: title) {
            module.stop(); usingDJ = false; dj.stop(); usingRecording = true; playing = key
            applyOutputState(); return
        }
        if let root = musicRoot {
            loadDJLibrary(at: root, source: source)
            let started: Bool
            if adaptive {
                started = dj.startJourney(trackID: tune.game + "." + tune.track.lowercased(), cycle: cycle,
                    identity: attemptID.uuidString, fallback: source, includeAlternates: settings.classic.djIncludesOtherSoundtracks,
                    showcaseIndex: showcaseIndex)
            } else {
                let selected = recordingURL(tune: tune) ?? source
                    ?? SoundtrackPlayer.recording(trackID: tune.game + "." + tune.track.lowercased(), root: root)
                started = selected.map { dj.startLevel(url: $0, identity: attemptID.uuidString) } ?? false
            }
            if started {
                useDJForLevel(key: key)
                return
            }
        }
        usingDJ = false; dj.stop()
        if playRecording(tune: tune) {
            module.stop(); usingRecording = true; playing = key
            applyOutputState(); return
        }
        recordings.stop(); usingRecording = false
        guard let source else {
            _ = playLix(index: position, identity: key)
            return
        }
        do {
            try module.start()
            guard module.play(url: source) != nil else { return }
            playing = key; announce(source, soundtrack: "Original")
            applyOutputState()
        } catch { playing = nil }
    }

    private func useDJForLevel(key: String) {
        module.stop(); recordings.stop(); usingDJ = true; usingRecording = false
        playing = key
        dj.onTrackChange = { [weak self] _ in self?.announce(self?.dj.currentURL, soundtrack: self?.soundtrack ?? "Original") }
        announce(dj.currentURL, soundtrack: soundtrack)
        applyOutputState()
    }

    var canShuffle: Bool {
        usingDJ && isEnabled && !paused && !inactive && !resultComplete && !isTestAudioMuted
    }

    @discardableResult func shuffle(scope: SoundtrackCatalogue.ShuffleScope) -> Bool {
        guard canShuffle else { return false }
        return dj.shuffle(scope: scope, fallbackTrackID: compositionID)
    }

    /// The transport shortcut changes tunes without altering the shuffle preference.
    @discardableResult func playNextTune() -> Bool {
        guard let playing, isEnabled, settings.classic.musicVolume > 0, !isTestAudioMuted,
              !paused, !inactive, !resultComplete, !rewinding,
              MobileAudioSessionWorkQueue.shared.playbackAllowed else { return false }
        if playing == menuKey {
            guard settings.classic.menuMusic, requestedMenu.visible, requestedMenu.active else { return false }
        }
        let trackID = playing == menuKey ? nil : compositionID
        if usingDJ { return dj.shuffle(scope: .allTracks, fallbackTrackID: trackID) }
        guard let root = musicRoot, let source = lastTrack else { return false }
        loadDJLibrary(at: root, source: source)
        guard dj.shuffle(from: source, scope: .allTracks, identity: playing, fallbackTrackID: trackID) else { return false }
        useDJForLevel(key: playing)
        return true
    }

    private func moduleURL(_ tune: MobileMusicAssignment.Tune) -> URL? {
        guard let root = BundledGameResources.music(tune.folder, in: GameResources.bundle) else { return nil }
        return (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil))?.first {
            $0.deletingPathExtension().lastPathComponent.lowercased() == tune.track.lowercased()
                && $0.pathExtension.lowercased() == "mod"
        }
    }
    private func recordingURL(tune: MobileMusicAssignment.Tune) -> URL? {
        guard soundtrack != "Original", soundtrack != "Adaptive DJ", let root = musicRoot,
              let tracks = SoundtrackPlayer.soundtracks(at: root)[soundtrack] else { return nil }
        return tracks.first {
            SoundtrackPlayer.matches($0, trackID: tune.game + "." + tune.track.lowercased(), root: root)
        }
    }
    /// The Mac app's Macintosh source: the original song for this level, without the modern mix.
    private func playMacintosh(tune: MobileMusicAssignment.Tune, index: Int, title: String) -> Bool {
        guard soundtrack == Self.macintosh, let macintoshMusic else { return false }
        let release: ClassicTitle? = tune.game == "holiday" ? .xmasLemmings1991 : tune.game == "ohno" ? .ohNoMoreLemmings : nil
        guard let url = macintoshMusic.track(index: index, levelTitle: title, title: release) else { return false }
        recordings.load([url], originalMix: true)
        guard recordings.play(index: 0) != nil else { return false }
        announce(url, soundtrack: soundtrack)
        return true
    }
    private func playRecording(tune: MobileMusicAssignment.Tune) -> Bool {
        guard let selected = recordingURL(tune: tune) else { return false }
        recordings.load([selected], originalMix: settings.classic.musicStyle == .faithful)
        guard recordings.play(index: 0) != nil else { return false }
        announce(selected, soundtrack: soundtrack)
        return true
    }
    private func announce(_ url: URL?, soundtrack: String) {
        guard let url else { return }
        guard url != lastTrack else { return }
        lastTrack = url
        // Name Macintosh songs as the Mac app does: the catalogue title of the composition.
        if let macintoshMusic, let relative = SoundtrackPlayer.relativePath(url, under: macintoshMusic.root),
           ClassicMacMusicLibrary.requiredPaths.contains(relative) {
            let family = relative.split(separator: "/").first.map(String.init) ?? "classic"
            let name = url.deletingPathExtension().lastPathComponent
            let catalogue = musicRoot.flatMap { SoundtrackCatalogue.load(at: $0) }
            let title = catalogue?.track(id: (family == "xmas" ? "holiday" : family) + "." + name)?.title ?? name.capitalized
            currentTrackTitle = title
            currentSoundtrackName = L10n.text("Macintosh (original)")
            onTrackChange?(title, L10n.text("Macintosh (original)"))
            return
        }
        let path = SoundtrackPlayer.cataloguePath(url, root: musicRoot)
        let entry = SoundtrackPlayer.installedCatalogueEntry(for: url) ?? musicRoot.flatMap { root in
            path.flatMap { SoundtrackCatalogue.load(at: root)?.entry(path: $0) }
        }
        let title = entry?.track.title ?? url.deletingPathExtension().lastPathComponent
        // The composition can stay the same when its celebratory arrangement starts.
        // Identify the recording, rather than repeating the soundtrack preference.
        let library = path.flatMap { path in
            MusicLibrary.catalogue(at: musicRoot)?.packs.first { pack in
                pack.files.contains { $0.path == "Music/" + path }
            }?.title
        }
        let source = library ?? entry.map {
            $0.variant.remix == "original"
                ? ($0.variant.port == "amiga" ? L10n.text("Amiga") : $0.variant.port.uppercased())
                : $0.variant.remix.replacingOccurrences(of: "-", with: " ").capitalized
        } ?? soundtrack
        currentTrackTitle = title
        currentSoundtrackName = source
        onTrackChange?(title, source)
    }

    /// Pause, speed and reverse scratches use the shared Mac transports.
    func setGameplayState(paused: Bool, speed: Double, rewinding: Bool = false, attemptID: UUID) {
        guard acceptsGameplay(attemptID: attemptID) else { return }
        guard self.paused != paused || self.speed != speed || self.rewinding != rewinding else { return }
        let changed = self.paused != paused
        self.paused = paused; self.speed = speed; self.rewinding = rewinding
        pitch.update(speed: settings.classic.variableSpeedEnabled ? speed : 1, at: ProcessInfo.processInfo.systemUptime,
            motionEnabled: settings.classic.gameplayMusicMotionEnabled)
        applyPitch()
        if changed { applyOutputState() }
    }
    func update(_ snapshot: MobileGameSnapshot, attemptID: UUID, active: Int? = nil, nukeRemainingTicks: Int? = nil,
                allNukePopped: Bool? = nil, ticksPerSecond: Double = 17) {
        guard playing?.hasPrefix(attemptID.uuidString + "|") == true else { return }
        if resultComplete != snapshot.isComplete { resultComplete = snapshot.isComplete; applyOutputState() }
        let failed = snapshot.isComplete ? !snapshot.didWin : active.map {
            FailureMoodDecision.isUnrecoverable(saved: snapshot.saved, active: $0,
                unreleased: snapshot.total - snapshot.released, required: snapshot.required)
        } ?? false
        let allPopped = snapshot.isComplete || (allNukePopped ?? (active == 0))
        let now = ProcessInfo.processInfo.systemUptime
        failureMusic.update(failed: failed, isNuking: snapshot.isEndingRun, allPopped: allPopped,
            remainingTicks: nukeRemainingTicks, oneCountTicks: Int(ticksPerSecond), tick: snapshot.tick, now: now)
        nukeMood.update(active: snapshot.isEndingRun && settings.classic.hdEffectsEnabled,
            tick: snapshot.tick, durationTicks: 79, remainingTicks: nukeRemainingTicks, allPopped: allPopped, now: now)
        if snapshot.isComplete, nukeMood.amount > 0, resultTransitionTask == nil, !inactive {
            // Results have no frame loop. Finish this finite audio transition separately.
            resultTransitionTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                    guard let self, !self.inactive else { return }
                    self.nukeMood.advanceReturn(at: ProcessInfo.processInfo.systemUptime)
                    if self.nukeMood.amount == 0 { self.resultTransitionTask = nil; return }
                }
            }
        }
        defer { if snapshot.isComplete { resultFade.begin(attempt: attemptID) } }
        guard usingDJ, resultFade.owner == nil,
              !snapshot.isComplete || (snapshot.didWin && journeyAttempt == attemptID) else { return }
        dj.updateTelemetry(.init(releasedCount: snapshot.released, totalCount: snapshot.total,
            savedCount: snapshot.saved, requiredCount: snapshot.required, releaseRate: snapshot.releaseRate ?? 50,
            remainingSeconds: snapshot.remainingSeconds, isNuking: snapshot.isEndingRun,
            didWin: snapshot.didWin, isComplete: snapshot.isComplete))
    }
    func advance() {
        guard !menuAudioReady, !menuActivationPending, playing != menuKey, !inactive, !isTestAudioMuted else { return }
        let now = ProcessInfo.processInfo.systemUptime
        failureMusic.advance(at: now); nukeMood.advanceReturn(at: now)
        pitch.update(speed: settings.classic.variableSpeedEnabled ? speed : 1, at: now,
            motionEnabled: settings.classic.gameplayMusicMotionEnabled)
        applyPitch()
    }
    private func applyPitch() {
        if let lastPitchCents, abs(lastPitchCents - pitch.cents) < 0.1 { return }
        lastPitchCents = pitch.cents
        module.setSpeedPitch(pitch.cents); recordings.setSpeedPitch(pitch.cents); dj.setSpeedPitch(pitch.cents)
    }
    private func applyOutputState() {
        // Retry clears the track key before its vinyl brake finishes.
        // Lifecycle suspension must still park every existing transport.
        if inactive || !MobileAudioSessionWorkQueue.shared.playbackAllowed {
            module.suspendOutput(immediately: true)
            recordings.suspendOutput(immediately: true)
            dj.suspendOutput(immediately: true)
            return
        }
        guard playing != nil else { return }
        let motion = playing == menuKey || settings.classic.gameplayMusicMotionEnabled
        // The result keeps the muffled track. Returning to the foreground restores it.
        if resultComplete { try? module.resumeOutput(vinylSpinUp: motion); recordings.resumeOutput(vinylSpinUp: motion); dj.resumeOutput(vinylSpinUp: motion); return }
        if paused {
            let rhythm = settings.classic.pauseMusicBeatOnly
            module.suspendOutput(rhythmOnly: rhythm, immediately: !motion)
            recordings.suspendOutput(rhythmOnly: rhythm, immediately: !motion)
            dj.suspendOutput(rhythmOnly: rhythm, immediately: !motion)
        } else {
            try? module.resumeOutput(vinylSpinUp: motion); recordings.resumeOutput(vinylSpinUp: motion); dj.resumeOutput(vinylSpinUp: motion)
        }
    }
    func playRewind() {
        guard !inactive, isEnabled, !isTestAudioMuted else { return }
        module.playRewind(); recordings.playRewind(); dj.playRewind()
    }
    func vinylStop() {
        if resultFade.owner != nil { stop(); return }
        module.vinylStop(); recordings.vinylStop(); dj.vinylStop(); playing = nil
    }
    func suspend(attemptID: UUID? = nil) {
        if let attemptID, !acceptsGameplay(attemptID: attemptID) { return }
        menuSpinDownTask?.cancel(); menuSpinDownTask = nil
        inactive = true
        resultTransitionTask?.cancel(); resultTransitionTask = nil
        // Park the graphs before mood cleanup or asynchronous session deactivation.
        applyOutputState()
        releaseMenuAudio()
        failureMusic.finish()
        nukeMood.advanceReturn(at: ProcessInfo.processInfo.systemUptime + NukeMusicSweep.returnDuration)
    }
    func resume() {
        guard !startupAuthenticationPending, MobileAudioSessionWorkQueue.shared.playbackAllowed else { return }
        menuSpinDownTask?.cancel(); menuSpinDownTask = nil
        if playing == menuKey, !menuAudioReady {
            setMenu(visible: requestedMenu.visible, active: requestedMenu.active)
            return
        }
        inactive = false; applyOutputState()
    }
    func transferJourney(from old: UUID, to next: UUID) {
        guard journeyAttempt == old, playing?.hasPrefix(old.uuidString + "|") == true else {
            retireAttempt(old)
            return
        }
        suspend(attemptID: old)
        resultFade.continuePlayback()
        resultComplete = false
        journeyAttempt = next
        // Reserve the decks until Ready selects the lesson's arrangement.
        playing = next.uuidString + "|"
    }

    func retireAttempt(_ attempt: UUID) {
        if playing?.hasPrefix(attempt.uuidString + "|") == true { stop() }
    }

    func stop() {
        resultFade.retire()
        menuSpinDownTask?.cancel(); menuSpinDownTask = nil
        releaseMenuAudio()
        resultTransitionTask?.cancel(); resultTransitionTask = nil
        module.stop(); recordings.stop(); dj.stop()
        journeyAttempt = nil
        playing = nil; lastTrack = nil; currentTrackTitle = nil; currentSoundtrackName = nil; resultComplete = false
        lastPitchCents = nil
        nukeMood.reset(); failureMusic = FailureMusicTransition(); connectFailureMusic()
        module.setTempoScale(1); recordings.setPlaybackRate(1); dj.setPlaybackRate(1)
    }

    private func releaseMenuAudio() {
        guard menuAudioReady || menuActivationPending else { return }
        menuAudioReady = false
        menuActivationPending = false
        menuAudio.suspend()
    }

    private func spinDownMenu() {
        guard !inactive else { return }
        inactive = true
        module.suspendOutput(spinDownDuration: Self.menuSpinDownSeconds)
        recordings.suspendOutput(spinDownDuration: Self.menuSpinDownSeconds)
        dj.suspendOutput(spinDownDuration: Self.menuSpinDownSeconds)
        menuSpinDownTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(Self.menuSpinDownParkSeconds)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.menuSpinDownTask = nil
            if !self.requestedMenu.active { self.suspend() }
        }
    }

    private func acceptsGameplay(attemptID: UUID) -> Bool {
        !menuAudioReady && !menuActivationPending
            && (playing == nil || playing?.hasPrefix(attemptID.uuidString + "|") == true)
    }
}
#endif
