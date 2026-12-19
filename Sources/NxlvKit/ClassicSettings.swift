import Foundation

/// What the player has chosen, and what they are allowed to choose.
///
/// A platform profile bundles a machine's look and sound together, which is
/// the right default. This lets those choices come apart, so Amiga music can
/// play over DOS graphics, or a modern remix over either.
///
/// Options are derived from what is installed rather than listed by the
/// interface. An interface that lists every source will offer Macintosh music
/// to someone who has no Macintosh disk, and then fail when they pick it.

/// Where the level and sprite artwork comes from.
public enum ClassicGraphicsSource: Equatable, Codable, Sendable {
    case dosVGA
    case amiga
    case macintosh
    case macintoshMonochrome
    /// A folder of replacement artwork the player supplied.
    case custom(name: String)

    public var displayName: String {
        switch self {
        case .dosVGA: return L10n.text("DOS (VGA)")
        case .amiga: return L10n.text("Amiga")
        case .macintosh: return L10n.text("Macintosh")
        case .macintoshMonochrome: return L10n.text("Macintosh (1-bit)")
        case let .custom(name): return name
        }
    }
}

/// Where the music comes from.
public enum ClassicMusicSource: Equatable, Codable, Sendable {
    case adaptiveDJ
    case amigaModules
    case macintoshMIDI
    case dosAdlib
    case snesSPC
    case genesisFM
    case cdAudio
    /// A folder of remixed or re-recorded tracks the player supplied.
    case remix(name: String)
    case silent

    public var displayName: String {
        switch self {
        case .adaptiveDJ: return L10n.text("Adaptive DJ Mix (The True Choice) 🎧")
        case .amigaModules: return L10n.text("Amiga Modules")
        case .macintoshMIDI: return L10n.text("Macintosh (original)")
        case .dosAdlib: return L10n.text("DOS Ad-Lib (OPL2)")
        case .snesSPC: return L10n.text("SNES SPC Synth")
        case .genesisFM: return L10n.text("Sega Genesis FM")
        case .cdAudio: return L10n.text("CD Audio Stream")
        case let .remix(name): return name
        case .silent: return L10n.text("None")
        }
    }
}

/// Where the sound effects come from.
public enum ClassicSoundSource: Equatable, Codable, Sendable {
    case macintoshResources
    case amigaVoices
    case dosAdlib
    case sampleBank
    case snes
    case arcade
    case silent

    public var displayName: String {
        switch self {
        case .macintoshResources: return L10n.text("Macintosh")
        case .amigaVoices: return L10n.text("Amiga Voices")
        case .dosAdlib: return L10n.text("DOS Ad-Lib")
        case .sampleBank: return L10n.text("Sample Bank")
        case .snes: return L10n.text("Super Nintendo")
        case .arcade: return L10n.text("Arcade")
        case .silent: return L10n.text("None")
        }
    }
}

/// How the picture is presented.
public enum ClassicDisplayMode: String, Equatable, Codable, CaseIterable, Sendable {
    /// No tube simulation. Sharp pixels on a flat panel.
    case flat
    /// A monitor of the period, as most people saw an Amiga.
    case monitor
    /// A television over composite, which is softer and bloomier.
    case television

    public var displayName: String {
        switch self {
        case .flat: return L10n.text("Flat Panel")
        case .monitor: return L10n.text("Monitor")
        case .television: return L10n.text("Television")
        }
    }
}

/// Colour depth of the output.
public enum ClassicColorDepth: String, Equatable, Codable, CaseIterable, Sendable {
    /// Whatever the artwork already holds.
    case full
    /// Four bits per channel, as an Amiga OCS or ECS chipset showed.
    case amigaOCS

    public var displayName: String {
        switch self {
        case .full: return L10n.text("Full")
        case .amigaOCS: return L10n.text("Amiga (4 bit)")
        }
    }

    /// Levels per channel, or zero to leave the artwork alone.
    public var levels: Int {
        switch self {
        case .full: return 0
        case .amigaOCS: return 16
        }
    }
}

/// How music is treated on the way out.
public enum ClassicMusicStyle: String, Equatable, Codable, CaseIterable, Sendable {
    /// Exactly as the hardware played it.
    case faithful
    /// Narrower MOD stereo, centred percussion, EQ and a small room.
    case modern

    public var displayName: String {
        switch self {
        case .faithful: return L10n.text("Faithful")
        case .modern: return L10n.text("Modern")
        }
    }
}

public enum ClassicInterfaceSize: String, Codable, CaseIterable, Sendable {
    case standard, large, extraLarge
    public var scale: Double { switch self { case .standard: 1; case .large: 1.25; case .extraLarge: 1.5 } }
    public var title: String { switch self { case .standard: L10n.text("Standard (100%)"); case .large: L10n.text("Large (125%)"); case .extraLarge: L10n.text("Extra large (150%)") } }
}

public enum SkillCursorIconSize: String, CaseIterable, Codable, Sendable {
    case none, one = "double", two = "quadruple"
    public var title: String { switch self { case .none: L10n.text("None"); case .one: "1×"; case .two: "2×" } }
    public var multiplier: Int { switch self { case .none: 0; case .one: 2; case .two: 4 } }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        // Preserve the old 2× size and raise the old 1× choice to the new minimum.
        switch value {
        case "none": self = .none
        case "one", "two", "double": self = .one
        case "quadruple": self = .two
        default: self = .one
        }
    }
}

public enum ClassicExperiencePreset: String, CaseIterable, Codable, Sendable {
    case original, modern, custom
    public var title: String {
        switch self {
        case .original: L10n.text("Original")
        case .modern: L10n.text("Modern")
        case .custom: L10n.text("Custom")
        }
    }
}

public enum GameplayCursorStyle: String, CaseIterable, Codable, Sendable {
    case original, modern
    public var title: String {
        switch self {
        case .original: L10n.text("Original")
        case .modern: L10n.text("Modern")
        }
    }
}

public enum LemmingSelectionStyle: String, CaseIterable, Codable, Sendable {
    case none, obvious, modern
    public var title: String {
        switch self {
        case .none: L10n.text("None")
        case .obvious: L10n.text("Obvious")
        case .modern: L10n.text("Modern")
        }
    }
}

public enum ClassicCounterStyle: String, CaseIterable, Codable, Sendable {
    case game, macintosh
    public var title: String { self == .macintosh ? L10n.text("Original Macintosh") : L10n.text("Game lettering") }
}

public struct NeoLemmixArtwork: Codable, Equatable, Sendable {
    public enum Source: String, CaseIterable, Codable, Sendable {
        case standard, hr, macintosh

        public var title: String {
            switch self {
            case .standard: L10n.text("Standard")
            case .hr: L10n.text("NeoLemmix HR")
            case .macintosh: L10n.text("Macintosh")
            }
        }

        public var next: Self {
            switch self {
            case .standard: .hr
            case .hr: .macintosh
            case .macintosh: .standard
            }
        }
    }

    public enum Terrain: String, CaseIterable, Codable, Sendable {
        case standard, hr, macintosh, macHR

        public var title: String {
            switch self {
            case .standard: Source.standard.title
            case .hr: Source.hr.title
            case .macintosh: Source.macintosh.title
            case .macHR: L10n.text("Mac+HR")
            }
        }

        public var usesMac: Bool { self == .macintosh || self == .macHR }
        public var usesHR: Bool { self == .hr || self == .macHR }

        public var next: Self {
            switch self {
            case .standard: .hr
            case .hr: .macintosh
            case .macintosh: .macHR
            case .macHR: .standard
            }
        }
    }

    public var sprites: Source
    public var terrain: Terrain

    public init(sprites: Source = .macintosh, terrain: Terrain = .macHR) {
        self.sprites = sprites
        self.terrain = terrain
    }

    public init(_ both: Source) {
        switch both {
        case .standard: self.init(sprites: .standard, terrain: .standard)
        case .hr: self.init(sprites: .hr, terrain: .hr)
        case .macintosh: self.init(sprites: .macintosh, terrain: .macintosh)
        }
    }

    public var title: String {
        sprites.title == terrain.title ? sprites.title : sprites.title + " / " + terrain.title
    }

    public var nextPreset: Self {
        if self == Self(.standard) { return .init(.hr) }
        if self == Self(.hr) { return .init(.macintosh) }
        if self == Self(.macintosh) { return .init() }
        return .init(.standard)
    }

    public var pixelScale: Int { sprites == .standard && terrain == .standard ? 1 : 2 }
}

public struct ClassicSettings: Equatable, Codable, Sendable {
    // Graphics
    public var graphics: ClassicGraphicsSource
    public var colorDepth: ClassicColorDepth
    public var counterStyle: ClassicCounterStyle

    // Video
    public var display: ClassicDisplayMode
    /// Strength of the tube simulation, from 0 to 1.
    public var displayIntensity: Double
    /// Horizontal stretch. PAL pixels are not square.
    public var pixelAspect: Double
    public var integerScaling: Bool
    public var modernControlsEnabled: Bool
    public var scrollWheelZoomEnabled: Bool
    public var variableSpeedEnabled: Bool
    public var ridiculousSpeedEnabled: Bool
    public var inspectWhilePaused: Bool
    public var neoLemmixArtwork = NeoLemmixArtwork()
    public var replayMovesAfterRewind: Bool
    public var pauseOnInterruption: Bool
    public var gameplayCursorStyle: GameplayCursorStyle
    public var showClassicSkillBackpacks: Bool
    public var showReticleCount: Bool
    public var skillCursorIconSize: SkillCursorIconSize
    public var lemmingSelectionStyle: LemmingSelectionStyle
    public var favorApproachingLemmings: Bool
    public var favorBombBlockers: Bool
    /// Active-skill targeting retains its original saved builder-preference key.
    public var favorBuilders: Bool
    public var experiencePreset: ClassicExperiencePreset
    public var controllerEnabled: Bool
    public var controllerTapSpeed: Bool
    public var controllerMappings: [String: String]
    public var controllerSwapSticks: Bool
    public var interfaceSize: ClassicInterfaceSize
    public var reduceMotion: Bool
    public var staticHomeScreen: Bool
    public var reduceFlashes: Bool
    public var showSongInfo: Bool
    public var fadeMenuButton: Bool
    public var speedEffectsEnabled: Bool { hdEffectsEnabled && !reduceMotion }
    public var explosionEffectsEnabled: Bool { hdEffectsEnabled && !reduceFlashes }
    public var cinematicExplosionsEnabled: Bool { explosionEffectsEnabled && !reduceMotion && fullScreenHDRFlashes }
    /// Apply the system preference to the presentation only. Keep the saved choice intact.
    public func presentation(systemReduceMotion: Bool) -> Self {
        var result = self
        result.reduceMotion = reduceMotion || systemReduceMotion
        return result
    }
    public var hdEffectsEnabled: Bool
    public var confinePointer: Bool
    public var fullScreenHDRFlashes: Bool
    private var djSoundtrackVariety: Bool
    public var djIncludesOtherSoundtracks: Bool {
        get { djSoundtrackVariety }
        set { djSoundtrackVariety = newValue }
    }
    public var djShuffleScope: SoundtrackCatalogue.ShuffleScope

    // Audio
    public var music: ClassicMusicSource
    public var musicStyle: ClassicMusicStyle
    public var musicVolume: Double
    public var gameplayMusicMotionEnabled: Bool
    public var pauseMusicBeatOnly: Bool
    /// Plays a main theme on the home screen. Off keeps the menu silent.
    public var menuMusic: Bool
    public var sound: ClassicSoundSource
    public var soundVolume: Double
    public var bottomFallSounds: Bool

    /// Picks a different artwork source for each level.
    ///
    /// Most people met this game on one machine. Shuffling means a run passes
    /// through all of them, which is the point of holding every release at
    /// once rather than picking one and staying there.
    public var shuffleGraphics: Bool
    /// Picks a different soundtrack for each level, on the same reasoning.
    public var shuffleMusic: Bool
    /// Allows direct selection of Classic levels beyond campaign progress.
    public var unlockAllClassicLevels: Bool

    public init(
        graphics: ClassicGraphicsSource = .macintosh,
        colorDepth: ClassicColorDepth = .full,
        counterStyle: ClassicCounterStyle = .game,
        display: ClassicDisplayMode = .flat,
        displayIntensity: Double = 0.8,
        pixelAspect: Double = 1.0,
        integerScaling: Bool = true,
        modernControlsEnabled: Bool = true,
        scrollWheelZoomEnabled: Bool = true,
        variableSpeedEnabled: Bool = true,
        ridiculousSpeedEnabled: Bool = false,
        inspectWhilePaused: Bool = true,
        replayMovesAfterRewind: Bool = false,
        pauseOnInterruption: Bool = true,
        gameplayCursorStyle: GameplayCursorStyle = .modern,
        showClassicSkillBackpacks: Bool = true,
        showReticleCount: Bool = false,
        skillCursorIconSize: SkillCursorIconSize = .one,
        lemmingSelectionStyle: LemmingSelectionStyle = .modern,
        favorApproachingLemmings: Bool = true,
        favorBombBlockers: Bool = true,
        favorBuilders: Bool = true,
        experiencePreset: ClassicExperiencePreset = .modern,
        controllerEnabled: Bool = true,
        controllerTapSpeed: Bool = true,
        controllerSwapSticks: Bool = false,
        controllerMappings: [String: String] = [:],
        interfaceSize: ClassicInterfaceSize = .standard,
        reduceMotion: Bool = false,
        staticHomeScreen: Bool = false,
        reduceFlashes: Bool = false,
        showSongInfo: Bool = true,
        fadeMenuButton: Bool = true,
        hdEffectsEnabled: Bool = true,
        confinePointer: Bool = true,
        fullScreenHDRFlashes: Bool = false,
        djIncludesOtherSoundtracks: Bool = true,
        music: ClassicMusicSource = .amigaModules,
        musicStyle: ClassicMusicStyle = .modern,
        musicVolume: Double = 0.8,
        gameplayMusicMotionEnabled: Bool? = nil,
        pauseMusicBeatOnly: Bool = false,
        menuMusic: Bool = true,
        sound: ClassicSoundSource = .macintoshResources,
        soundVolume: Double = 0.9,
        bottomFallSounds: Bool = true,
        shuffleGraphics: Bool = false,
        shuffleMusic: Bool = false,
        unlockAllClassicLevels: Bool = false,
        djShuffleScope: SoundtrackCatalogue.ShuffleScope = .sameTrack
    ) {
        self.graphics = graphics
        self.colorDepth = colorDepth
        self.counterStyle = counterStyle
        self.display = display
        self.displayIntensity = displayIntensity
        self.pixelAspect = pixelAspect
        self.integerScaling = integerScaling
        self.modernControlsEnabled = modernControlsEnabled
        self.scrollWheelZoomEnabled = scrollWheelZoomEnabled
        self.variableSpeedEnabled = variableSpeedEnabled
        self.ridiculousSpeedEnabled = ridiculousSpeedEnabled
        self.inspectWhilePaused = inspectWhilePaused
        self.replayMovesAfterRewind = replayMovesAfterRewind
        self.pauseOnInterruption = pauseOnInterruption
        self.gameplayCursorStyle = gameplayCursorStyle
        self.showClassicSkillBackpacks = showClassicSkillBackpacks
        self.showReticleCount = showReticleCount
        self.skillCursorIconSize = skillCursorIconSize
        self.lemmingSelectionStyle = lemmingSelectionStyle
        self.favorApproachingLemmings = favorApproachingLemmings
        self.favorBombBlockers = favorBombBlockers
        self.favorBuilders = favorBuilders
        self.experiencePreset = experiencePreset
        self.controllerEnabled = controllerEnabled
        self.controllerTapSpeed = controllerTapSpeed
        self.controllerSwapSticks = controllerSwapSticks
        self.controllerMappings = ControllerBindings.validatedMapping(controllerMappings)
        self.interfaceSize = interfaceSize
        self.reduceMotion = reduceMotion
        self.staticHomeScreen = staticHomeScreen
        self.reduceFlashes = reduceFlashes
        self.showSongInfo = showSongInfo
        self.fadeMenuButton = fadeMenuButton
        self.hdEffectsEnabled = hdEffectsEnabled
        self.confinePointer = confinePointer
        self.fullScreenHDRFlashes = fullScreenHDRFlashes
        self.djSoundtrackVariety = djIncludesOtherSoundtracks
        self.djShuffleScope = djShuffleScope
        self.music = music
        self.musicStyle = musicStyle
        self.musicVolume = musicVolume
        self.gameplayMusicMotionEnabled = gameplayMusicMotionEnabled ?? (experiencePreset != .original)
        self.pauseMusicBeatOnly = pauseMusicBeatOnly
        self.menuMusic = menuMusic
        self.sound = sound
        self.soundVolume = soundVolume
        self.bottomFallSounds = bottomFallSounds
        self.shuffleGraphics = shuffleGraphics
        self.shuffleMusic = shuffleMusic
        self.unlockAllClassicLevels = unlockAllClassicLevels
    }

    /// Reads settings written by an older build.
    ///
    /// Swift's generated decoder rejects a file that is missing any key, so a
    /// new setting would throw away everything the player had chosen. Each
    /// field falls back to its default instead.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = ClassicSettings()

        /// Reads one source, and falls back when the stored case is gone.
        ///
        /// A missing key means an older build that did not write the setting.
        /// A key that fails to decode means a build that wrote a source this
        /// one has removed, such as the DOS EGA artwork that never shipped.
        /// Both cases fall back to the default rather than throwing, because a
        /// throw here discards every other choice the player made.
        func source<T: Decodable>(_ key: CodingKeys, _ fallbackValue: T) -> T {
            // `try?` flattens the optional the decoder returns, so a missing
            // key and a case that will not decode both arrive here as nil.
            guard let decoded = try? values.decodeIfPresent(T.self, forKey: key) else {
                return fallbackValue
            }
            return decoded
        }

        graphics = source(.graphics, fallback.graphics)
        counterStyle = source(.counterStyle, fallback.counterStyle)
        colorDepth = try values.decodeIfPresent(
            ClassicColorDepth.self, forKey: .colorDepth) ?? fallback.colorDepth
        display = try values.decodeIfPresent(
            ClassicDisplayMode.self, forKey: .display) ?? fallback.display
        displayIntensity = try values.decodeIfPresent(
            Double.self, forKey: .displayIntensity) ?? fallback.displayIntensity
        pixelAspect = try values.decodeIfPresent(
            Double.self, forKey: .pixelAspect) ?? fallback.pixelAspect
        integerScaling = try values.decodeIfPresent(
            Bool.self, forKey: .integerScaling) ?? fallback.integerScaling
        modernControlsEnabled = try values.decodeIfPresent(Bool.self, forKey: .modernControlsEnabled) ?? fallback.modernControlsEnabled
        scrollWheelZoomEnabled = source(.scrollWheelZoomEnabled, fallback.scrollWheelZoomEnabled)
        variableSpeedEnabled = try values.decodeIfPresent(Bool.self, forKey: .variableSpeedEnabled) ?? fallback.variableSpeedEnabled
        ridiculousSpeedEnabled = try values.decodeIfPresent(Bool.self, forKey: .ridiculousSpeedEnabled) ?? false
        inspectWhilePaused = try values.decodeIfPresent(Bool.self, forKey: .inspectWhilePaused) ?? true
        enum Legacy: String, CodingKey { case neoLemmixHR }
        let legacy = try? decoder.container(keyedBy: Legacy.self).decode(Bool.self, forKey: .neoLemmixHR)
        neoLemmixArtwork = (try? values.decode(NeoLemmixArtwork.self, forKey: .neoLemmixArtwork))
            ?? (legacy == true ? .init(.hr) : .init())
        replayMovesAfterRewind = source(.replayMovesAfterRewind, false)
        pauseOnInterruption = try values.decodeIfPresent(Bool.self, forKey: .pauseOnInterruption) ?? modernControlsEnabled
        let savedExperience = try? values.decodeIfPresent(ClassicExperiencePreset.self, forKey: .experiencePreset)
        let modernPresentation = savedExperience == .original ? false : savedExperience == .modern ? true : modernControlsEnabled
        gameplayCursorStyle = source(.gameplayCursorStyle, modernPresentation ? .modern : .original)
        showClassicSkillBackpacks = (try? values.decodeIfPresent(Bool.self, forKey: .showClassicSkillBackpacks)) ?? modernPresentation
        showReticleCount = (try? values.decodeIfPresent(Bool.self, forKey: .showReticleCount)) ?? false
        skillCursorIconSize = (try? values.decodeIfPresent(SkillCursorIconSize.self, forKey: .skillCursorIconSize)) ?? .one
        lemmingSelectionStyle = source(.lemmingSelectionStyle, modernControlsEnabled ? .modern : .none)
        favorApproachingLemmings = try values.decodeIfPresent(Bool.self, forKey: .favorApproachingLemmings) ?? modernControlsEnabled
        favorBombBlockers = try values.decodeIfPresent(Bool.self, forKey: .favorBombBlockers) ?? modernControlsEnabled
        favorBuilders = try values.decodeIfPresent(Bool.self, forKey: .favorBuilders) ?? modernControlsEnabled
        experiencePreset = .custom
        controllerEnabled = try values.decodeIfPresent(Bool.self, forKey: .controllerEnabled) ?? modernControlsEnabled
        controllerTapSpeed = try values.decodeIfPresent(Bool.self, forKey: .controllerTapSpeed) ?? fallback.controllerTapSpeed
        controllerSwapSticks = try values.decodeIfPresent(Bool.self, forKey: .controllerSwapSticks) ?? fallback.controllerSwapSticks
        controllerMappings = ControllerBindings.validatedMapping((try? values.decodeIfPresent([String: String].self, forKey: .controllerMappings)) ?? [:])
        interfaceSize = (try? values.decodeIfPresent(ClassicInterfaceSize.self, forKey: .interfaceSize)) ?? .standard
        reduceMotion = try values.decodeIfPresent(Bool.self, forKey: .reduceMotion) ?? false
        staticHomeScreen = try values.decodeIfPresent(Bool.self, forKey: .staticHomeScreen) ?? false
        reduceFlashes = try values.decodeIfPresent(Bool.self, forKey: .reduceFlashes) ?? false
        showSongInfo = try values.decodeIfPresent(Bool.self, forKey: .showSongInfo) ?? true
        fadeMenuButton = try values.decodeIfPresent(Bool.self, forKey: .fadeMenuButton) ?? true
        hdEffectsEnabled = try values.decodeIfPresent(Bool.self, forKey: .hdEffectsEnabled) ?? fallback.hdEffectsEnabled
        confinePointer = try values.decodeIfPresent(Bool.self, forKey: .confinePointer) ?? fallback.confinePointer
        fullScreenHDRFlashes = try values.decodeIfPresent(Bool.self, forKey: .fullScreenHDRFlashes) ?? fallback.fullScreenHDRFlashes
        djSoundtrackVariety = try values.decodeIfPresent(Bool.self, forKey: .djSoundtrackVariety) ?? fallback.djSoundtrackVariety
        djShuffleScope = try values.decodeIfPresent(SoundtrackCatalogue.ShuffleScope.self, forKey: .djShuffleScope) ?? .sameTrack
        music = source(.music, fallback.music)
        musicStyle = try values.decodeIfPresent(
            ClassicMusicStyle.self, forKey: .musicStyle) ?? fallback.musicStyle
        musicVolume = try values.decodeIfPresent(
            Double.self, forKey: .musicVolume) ?? fallback.musicVolume
        gameplayMusicMotionEnabled = try values.decodeIfPresent(Bool.self, forKey: .gameplayMusicMotionEnabled) ?? (savedExperience != .original)
        pauseMusicBeatOnly = try values.decodeIfPresent(Bool.self, forKey: .pauseMusicBeatOnly) ?? false
        menuMusic = try values.decodeIfPresent(Bool.self, forKey: .menuMusic) ?? true
        sound = source(.sound, fallback.sound)
        soundVolume = try values.decodeIfPresent(
            Double.self, forKey: .soundVolume) ?? fallback.soundVolume
        bottomFallSounds = try values.decodeIfPresent(
            Bool.self, forKey: .bottomFallSounds) ?? fallback.bottomFallSounds
        shuffleGraphics = try values.decodeIfPresent(
            Bool.self, forKey: .shuffleGraphics) ?? fallback.shuffleGraphics
        shuffleMusic = try values.decodeIfPresent(
            Bool.self, forKey: .shuffleMusic) ?? fallback.shuffleMusic
        unlockAllClassicLevels = try values.decodeIfPresent(
            Bool.self, forKey: .unlockAllClassicLevels) ?? fallback.unlockAllClassicLevels
        if let saved = try? values.decodeIfPresent(ClassicExperiencePreset.self, forKey: .experiencePreset) {
            experiencePreset = saved
        } else {
            // Older saves have no preset label. Identify a matching bundle without changing any choices.
            for modern in [false, true] {
                var preset = self
                preset.applyExperiencePreset(modern: modern)
                preset.experiencePreset = .custom
                if self == preset { experiencePreset = modern ? .modern : .original; break }
            }
        }
    }

    /// Changes presentation without changing input, assistance or the chosen machine.
    public mutating func applyExperiencePreset(modern: Bool) {
        experiencePreset = modern ? .modern : .original
        skillCursorIconSize = modern ? .one : .none
        lemmingSelectionStyle = modern ? .modern : .none
        gameplayCursorStyle = modern ? .modern : .original
        showClassicSkillBackpacks = modern
        showReticleCount = false
        hdEffectsEnabled = modern
        fullScreenHDRFlashes = false
        musicStyle = modern ? .modern : .faithful
        gameplayMusicMotionEnabled = modern
    }

    /// Independent controls and volumes do not change the presentation label.
    public mutating func refreshExperiencePreset() {
        experiencePreset = .custom
        for modern in [false, true] {
            var preset = self
            preset.applyExperiencePreset(modern: modern)
            preset.experiencePreset = .custom
            if self == preset {
                experiencePreset = modern ? .modern : .original
                return
            }
        }
    }

    /// Settings that match a machine, as a starting point before mixing.
    public static func matching(_ profile: PlatformProfile) -> ClassicSettings {
        var settings = ClassicSettings()
        settings.colorDepth = profile.colorLevels == 16 ? .amigaOCS : .full
        settings.pixelAspect = profile.pixelAspect
        switch profile.display {
        case .rgbMonitor: settings.display = .monitor
        case .television: settings.display = .television
        case .flatPanel: settings.display = .flat
        }
        switch profile.music {
        case .protrackerModule: settings.music = .amigaModules
        case .midiWithSamples: settings.music = .macintoshMIDI
        case .adlibFM: settings.music = .dosAdlib
        case .none: settings.music = .silent
        }
        switch profile.sound {
        case .macResourceSounds: settings.sound = .macintoshResources
        case .adlibFM: settings.sound = .dosAdlib
        case .sampleBank: settings.sound = .sampleBank
        case .none: settings.sound = .silent
        }
        switch profile.identifier {
        case "amiga": settings.graphics = .amiga
        case "macintosh": settings.graphics = .macintosh
        default: settings.graphics = .dosVGA
        }
        return settings
    }
}

/// What can actually be chosen, given the data present.
public struct ClassicSettingsOptions: Sendable {
    public let graphics: [ClassicGraphicsSource]
    public let music: [ClassicMusicSource]
    public let sound: [ClassicSoundSource]

    public init(
        graphics: [ClassicGraphicsSource],
        music: [ClassicMusicSource],
        sound: [ClassicSoundSource]
    ) {
        self.graphics = graphics
        self.music = music
        self.sound = sound
    }

    /// Sources with a decoder behind them today.
    ///
    /// A source stays out of the offered list until something can play it. A
    /// control that changes nothing is worse than a control that is missing,
    /// because the player cannot tell which of their choices took effect.
    /// Adding a decoder means adding its source here.
    public static let playableMusic: [ClassicMusicSource] = [.amigaModules, .macintoshMIDI, .adaptiveDJ, .silent]
    public static let playableSound: [ClassicSoundSource] = [
        .macintoshResources, .amigaVoices, .silent,
    ]

    /// What the installed data supports.
    ///
    /// Sources that are not decoded yet are left out rather than listed and
    /// then failing when chosen. DOS music is the current example: the
    /// synthesizer exists but its sequencer is not decoded.
    public static func available(
        hasDOSData: Bool,
        hasAmigaDisk: Bool,
        hasMacintoshDisk: Bool,
        moduleCount: Int,
        remixFolders: [String] = [],
        customGraphics: [String] = [],
        hasSoundtracks: Bool = false,
        hasMacintoshMusic: Bool = false,
        hasMacintoshMonochromeArtwork: Bool = false
    ) -> ClassicSettingsOptions {
        var graphics: [ClassicGraphicsSource] = []
        if hasMacintoshDisk { graphics.append(.macintosh) }
        if hasMacintoshMonochromeArtwork { graphics.append(.macintoshMonochrome) }
        if hasAmigaDisk { graphics.append(.amiga) }
        if hasDOSData { graphics.append(.dosVGA) }
        graphics.append(contentsOf: customGraphics.map { .custom(name: $0) })

        // Only sources with both a decoder and installed data are offered.
        // `playableMusic` and `playableSound` name the decoders that exist;
        // the conditions below name the data that is present.
        var music: [ClassicMusicSource] = []
        if moduleCount > 0 { music.append(.amigaModules) }
        if hasMacintoshMusic { music.append(.macintoshMIDI) }
        // The mix moves between the soundtracks the player supplied, so it
        // needs at least one of them to have anything to play.
        if hasSoundtracks { music.append(.adaptiveDJ) }
        music = music.filter { playableMusic.contains($0) }
        // A soundtrack the player supplied always plays, whatever the machine.
        music.append(contentsOf: remixFolders.map { .remix(name: $0) })
        music.append(.silent)

        var sound: [ClassicSoundSource] = []
        if hasMacintoshDisk { sound.append(.macintoshResources) }
        // The Amiga banks ship with the artwork, so the same flag covers both.
        if hasAmigaDisk { sound.append(.amigaVoices) }
        sound = sound.filter { playableSound.contains($0) }
        sound.append(.silent)

        return ClassicSettingsOptions(graphics: graphics, music: music, sound: sound)
    }

    public func allows(_ settings: ClassicSettings) -> Bool {
        graphics.contains(settings.graphics)
            && music.contains(settings.music)
            && sound.contains(settings.sound)
    }

    /// Moves any unavailable choice to something that works.
    ///
    /// Data can disappear between runs when a folder is moved, so a stored
    /// setting is corrected rather than left pointing at nothing.
    public func correcting(_ settings: ClassicSettings) -> ClassicSettings {
        var corrected = settings
        if !graphics.contains(settings.graphics), let first = graphics.first {
            corrected.graphics = first
        }
        if !music.contains(settings.music) {
            corrected.music = music.first ?? .silent
        }
        if !sound.contains(settings.sound) {
            corrected.sound = sound.first ?? .silent
        }
        return corrected
    }
}
