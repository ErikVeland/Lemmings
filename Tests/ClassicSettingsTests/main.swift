import Foundation
import NxlvKit

// Settings exist so choices can be mixed. What matters is that only workable
// choices are offered, and that a stored choice pointing at data which is no
// longer there gets corrected rather than left broken.

private struct Failure: Error, CustomStringConvertible {
    let description: String
}

private func require(
    _ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String
) throws {
    guard condition() else { throw Failure(description: message()) }
}

private func testOriginalMusicTransport() throws {
    var settings = ClassicSettings()
    settings.variableSpeedEnabled = true
    try require(settings.gameplayMusicMotionEnabled, "Modern music motion should remain enabled by default")
    settings.applyExperiencePreset(modern: false)
    try require(!settings.gameplayMusicMotionEnabled && settings.variableSpeedEnabled,
        "Original should disable music motion, not variable gameplay speed")
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(settings))
    let legacyOriginal = try JSONDecoder().decode(ClassicSettings.self,
        from: Data(#"{"experiencePreset":"original"}"#.utf8))
    let legacyModern = try JSONDecoder().decode(ClassicSettings.self, from: Data("{}".utf8))
    try require(!restored.gameplayMusicMotionEnabled && !legacyOriginal.gameplayMusicMotionEnabled
        && legacyModern.gameplayMusicMotionEnabled, "Existing Original and Modern settings must migrate correctly")

    var pitch = GameplayMusicPitch()
    pitch.update(speed: 10, at: 1)
    pitch.update(speed: 10, at: 2)
    try require(pitch.cents > 0, "Modern fast-forward should still glide")
    pitch.update(speed: 10, at: 2, motionEnabled: restored.gameplayMusicMotionEnabled)
    try require(pitch.cents == 0, "Selecting Original must remove a live pitch bend immediately")
    pitch.update(speed: 25, at: 3, motionEnabled: restored.gameplayMusicMotionEnabled)
    try require(pitch.cents == 0, "Original must stay at normal pitch at any speed")
    settings.applyExperiencePreset(modern: true)
    try require(settings.gameplayMusicMotionEnabled, "Modern should restore music motion")
    print("PASS Original music preference migration, persistence and pitch isolation")
}

private func testOptionsFollowInstalledData() throws {
    let upgraded = try JSONDecoder().decode(ClassicSettings.self, from: Data("{}".utf8))
    try require(!upgraded.ridiculousSpeedEnabled && !ClassicSettings().ridiculousSpeedEnabled,
        "Ridiculous speed must default off for new and existing players")
    var ridiculous = upgraded
    ridiculous.ridiculousSpeedEnabled = true
    ridiculous.applyExperiencePreset(modern: false)
    ridiculous.applyExperiencePreset(modern: true)
    let savedRidiculous = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(ridiculous))
    try require(savedRidiculous.ridiculousSpeedEnabled, "Ridiculous speed must survive persistence and presentation presets")

    try require(upgraded.showSongInfo && upgraded.fadeMenuButton,
        "Existing players must retain song notices and Menu fading by default")
    for songInfo in [false, true] {
        for fadeMenu in [false, true] {
            var saved = upgraded
            saved.showSongInfo = songInfo; saved.fadeMenuButton = fadeMenu
            saved.applyExperiencePreset(modern: false)
            saved.applyExperiencePreset(modern: true)
            let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(saved))
            try require(restored.showSongInfo == songInfo && restored.fadeMenuButton == fadeMenu,
                "Accessibility notice choices must survive presets and persistence")
        }
    }
    try require(upgraded.bottomFallSounds && ClassicSettings().bottomFallSounds, "Bottom falls must default on for new and existing players")
    try require(!upgraded.unlockAllClassicLevels && !ClassicSettings().unlockAllClassicLevels,
        "Classic levels must follow campaign progress by default")
    try require(upgraded.skillCursorIconSize == .one && upgraded.skillCursorIconSize.multiplier == 2,
        "Existing players must default to real 2× artwork labelled 1×")
    try require(upgraded.gameplayCursorStyle == .modern && ClassicSettings().gameplayCursorStyle == .modern,
        "Modern cursor must be the default")
    for style in GameplayCursorStyle.allCases {
        var saved = ClassicSettings()
        saved.gameplayCursorStyle = style
        saved.experiencePreset = .custom
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(saved))
        try require(restored == saved, "Custom cursor choice must persist")
    }
    for (json, expected) in [
        (#"{"experiencePreset":"original"}"#, GameplayCursorStyle.original),
        (#"{"modernControlsEnabled":false}"#, .original),
        (#"{"experiencePreset":"modern","modernControlsEnabled":false}"#, .modern),
        (#"{"experiencePreset":"original","gameplayCursorStyle":"modern"}"#, .modern),
        (#"{"experiencePreset":"modern","gameplayCursorStyle":"original"}"#, .original),
        (#"{"experiencePreset":"original","gameplayCursorStyle":"unknown"}"#, .original)
    ] {
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: Data(json.utf8))
        try require(restored.gameplayCursorStyle == expected, "Cursor migration lost the saved choice or preset default")
    }
    try require(upgraded.lemmingSelectionStyle == .modern, "Selection must default to Modern")
    try require(upgraded.showClassicSkillBackpacks && ClassicSettings().showClassicSkillBackpacks,
        "Modern must show skill backpacks by default")
    for value in [false, true] {
        var saved = ClassicSettings()
        saved.showClassicSkillBackpacks = value
        saved.experiencePreset = .custom
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(saved))
        try require(restored == saved, "An individual backpack choice must persist")
    }
    for (json, expected) in [
        (#"{"experiencePreset":"original"}"#, false),
        (#"{"modernControlsEnabled":false}"#, false),
        (#"{"experiencePreset":"modern","modernControlsEnabled":false}"#, true),
        (#"{"experiencePreset":"original","showClassicSkillBackpacks":true}"#, true),
        (#"{"experiencePreset":"modern","showClassicSkillBackpacks":false}"#, false),
        (#"{"experiencePreset":"original","showClassicSkillBackpacks":"invalid"}"#, false)
    ] {
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: Data(json.utf8))
        try require(restored.showClassicSkillBackpacks == expected, "Backpack migration changed an existing preference")
    }
    for style in LemmingSelectionStyle.allCases {
        var settings = upgraded
        settings.lemmingSelectionStyle = style
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(settings))
        try require(restored.lemmingSelectionStyle == style, "Selection style must persist")
    }
    let unknownSelection = try JSONDecoder().decode(ClassicSettings.self,
        from: Data("{\"lemmingSelectionStyle\":\"unknown\",\"musicVolume\":0.25}".utf8))
    try require(unknownSelection.lemmingSelectionStyle == .modern && unknownSelection.musicVolume == 0.25,
        "An unknown selection style must preserve other settings")
    for size in SkillCursorIconSize.allCases {
        var settings = upgraded
        settings.skillCursorIconSize = size
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(settings))
        try require(restored.skillCursorIconSize == size, "Skill icon size must persist")
    }
    try require(!upgraded.showReticleCount && !ClassicSettings().showReticleCount, "Reticule count must default off")
    var countSettings = upgraded
    countSettings.showReticleCount = true
    let restoredCount = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(countSettings))
    try require(restoredCount.showReticleCount, "Reticule count must persist")
    var quiet = upgraded
    quiet.bottomFallSounds = false
    let restoredQuiet = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(quiet))
    try require(!restoredQuiet.bottomFallSounds, "The bottom-fall preference was not saved")
    let bare = ClassicSettingsOptions.available(
        hasDOSData: true, hasAmigaDisk: false, hasMacintoshDisk: false, moduleCount: 0)
    try require(bare.graphics == [.dosVGA], "only DOS artwork should be offered")
    try require(
        !bare.music.contains(.amigaModules),
        "module music was offered with no modules installed")
    try require(
        !bare.sound.contains(.macintoshResources),
        "Macintosh sound was offered with no Macintosh disk")

    let full = ClassicSettingsOptions.available(
        hasDOSData: true, hasAmigaDisk: true, hasMacintoshDisk: true, moduleCount: 22)
    try require(full.graphics == [.macintosh, .amiga, .dosVGA], "Mac artwork should be listed first")
    try require(ClassicSettings().graphics == .macintosh, "Mac artwork should be the default")
    for choice in full.graphics {
        var selected = ClassicSettings()
        selected.graphics = choice
        let saved = try JSONEncoder().encode(selected)
        let restored = try JSONDecoder().decode(ClassicSettings.self, from: saved)
        try require(full.correcting(restored).graphics == choice, "A saved artwork choice was replaced")
    }
    try require(full.music.contains(.amigaModules), "modules should be offered")
    try require(!full.music.contains(.macintoshMIDI), "Macintosh music was offered without its prepared bank")
    let macMusic = ClassicSettingsOptions.available(hasDOSData: true, hasAmigaDisk: true,
        hasMacintoshDisk: true, moduleCount: 22, hasMacintoshMusic: true)
    try require(macMusic.music.contains(.macintoshMIDI), "Prepared Macintosh music was not offered")
    var native = ClassicSettings()
    native.music = .macintoshMIDI
    native.counterStyle = .macintosh
    try require(macMusic.correcting(native) == native, "Available Macintosh choices were replaced")
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(native))
    try require(restored == native, "Macintosh choices did not persist")
    let migrated = try JSONDecoder().decode(ClassicSettings.self,
        from: Data(#"{"counterStyle":"future","music":"amigaModules","soundVolume":0.3}"#.utf8))
    try require(migrated.counterStyle == .game && migrated.soundVolume == 0.3,
        "Unknown counter style discarded unrelated preferences")
    native.applyExperiencePreset(modern: false)
    try require(native.counterStyle == .macintosh, "Gameplay preset replaced the counter choice")
    try require(full.sound.contains(.macintoshResources), "Macintosh sound should be offered")
    print("PASS the options offered follow the data installed")
}

private func testTargetingPresetsAndIconMigration() throws {
    var settings = ClassicSettings()
    try require(settings.experiencePreset == .modern && settings.favorApproachingLemmings
        && settings.favorBombBlockers && settings.favorBuilders, "Modern targeting must default on")
    try require(SkillCursorIconSize.one.title == "1×" && SkillCursorIconSize.one.multiplier == 2
        && SkillCursorIconSize.two.title == "2×" && SkillCursorIconSize.two.multiplier == 4,
        "Visible sizes must map to actual 2× and 4×")
    for old in ["one", "two"] {
        let restored = try JSONDecoder().decode(ClassicSettings.self,
            from: Data("{\"skillCursorIconSize\":\"\(old)\"}".utf8))
        try require(restored.skillCursorIconSize == .one, "Old icon sizes must migrate to the readable baseline")
    }
    let originalSave = try JSONDecoder().decode(ClassicSettings.self,
        from: Data("{\"modernControlsEnabled\":false,\"skillCursorIconSize\":\"none\"}".utf8))
    try require(!originalSave.favorBombBlockers && !originalSave.favorBuilders
        && originalSave.skillCursorIconSize == .none && originalSave.lemmingSelectionStyle == .none,
        "Migration must respect Original choices")
    settings.applyExperiencePreset(modern: false)
    try require(settings.experiencePreset == .original && settings.favorApproachingLemmings
        && settings.favorBombBlockers && settings.favorBuilders && settings.skillCursorIconSize == .none
        && settings.lemmingSelectionStyle == .none && !settings.showClassicSkillBackpacks
        && settings.gameplayCursorStyle == .original,
        "Original presentation must preserve targeting assistance and hide the added markers")
    settings.applyExperiencePreset(modern: true)
    try require(settings.experiencePreset == .modern && settings.favorApproachingLemmings
        && settings.favorBombBlockers && settings.favorBuilders && settings.skillCursorIconSize == .one
        && settings.lemmingSelectionStyle == .modern && settings.showClassicSkillBackpacks
        && settings.gameplayCursorStyle == .modern,
        "Modern presentation must retain targeting assistance and restore the baseline markers")
    settings.experiencePreset = .custom
    settings.favorBombBlockers = false
    settings.favorBuilders = false
    settings.skillCursorIconSize = .two
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(settings))
    try require(restored == settings, "Custom preset, opt-outs and actual 4× must persist")
    print("PASS targeting presets, saved Custom state and readable icon migration")
}

private func testUndecodedSourcesAreNotOffered() throws {
    // The Ad-Lib synthesizer exists but its sequencer is not decoded, so
    // offering DOS music would fail the moment it was chosen.
    let options = ClassicSettingsOptions.available(
        hasDOSData: true, hasAmigaDisk: true, hasMacintoshDisk: true, moduleCount: 22)
    try require(
        !options.music.contains(.dosAdlib),
        "DOS music was offered while its sequencer is undecoded")
    try require(
        !options.sound.contains(.dosAdlib),
        "DOS sound was offered while its sequencer is undecoded")

    // The rule holds for every source, not only the ones named above. A new
    // source added to the enum must not reach the menu before its decoder
    // does. Soundtracks the player supplied are exempt, because a folder of
    // audio files always plays.
    for choice in options.music {
        if case .remix = choice { continue }
        try require(
            ClassicSettingsOptions.playableMusic.contains(choice),
            "\(choice.displayName) was offered with nothing to play it")
    }
    for choice in options.sound {
        try require(
            ClassicSettingsOptions.playableSound.contains(choice),
            "\(choice.displayName) was offered with nothing to play it")
    }
    print("PASS sources that are not decoded yet are not offered")
}

private func testMixingAcrossMachines() throws {
    let options = ClassicSettingsOptions.available(
        hasDOSData: true, hasAmigaDisk: false, hasMacintoshDisk: true, moduleCount: 22)
    var settings = ClassicSettings()
    settings.graphics = .dosVGA
    settings.music = .amigaModules
    settings.sound = .macintoshResources
    try require(
        options.allows(settings),
        "DOS artwork with Amiga music and Macintosh sound should be allowed")
    print("PASS artwork, music and sound can come from different machines")
}

private func testStoredChoicesAreCorrected() throws {
    // A folder was moved since the settings were saved.
    var stored = ClassicSettings()
    stored.graphics = .macintosh
    stored.music = .macintoshMIDI
    stored.sound = .macintoshResources

    let options = ClassicSettingsOptions.available(
        hasDOSData: true, hasAmigaDisk: false, hasMacintoshDisk: false, moduleCount: 22)
    try require(!options.allows(stored), "the stored settings should not be allowed")

    let corrected = options.correcting(stored)
    try require(options.allows(corrected), "correction produced settings still not allowed")
    try require(corrected.graphics == .dosVGA, "artwork was not corrected to what exists")
    try require(corrected.music == .amigaModules, "music was not corrected to what exists")
    try require(corrected.sound == .silent, "sound should fall back to none")
    print("PASS settings pointing at missing data are corrected")
}

private func testPresetsMatchMachines() throws {
    let amiga = ClassicSettings.matching(.amiga)
    try require(amiga.colorDepth == .amigaOCS, "the Amiga preset should reduce colour")
    try require(amiga.music == .amigaModules, "the Amiga preset should use modules")
    try require(amiga.display == .monitor, "the Amiga preset should use a monitor")

    let modern = ClassicSettings.matching(.modern)
    try require(modern.colorDepth == .full, "the modern preset should not reduce colour")
    try require(modern.display == .flat, "the modern preset should use a flat panel")
    print("PASS a machine preset fills the settings in")
}

private func testRemixesAndCustomArtwork() throws {
    let options = ClassicSettingsOptions.available(
        hasDOSData: true, hasAmigaDisk: false, hasMacintoshDisk: false, moduleCount: 0,
        remixFolders: ["Orchestral Remix"], customGraphics: ["High Resolution"])
    try require(
        options.music.contains(.remix(name: "Orchestral Remix")),
        "a supplied remix folder was not offered")
    try require(
        options.graphics.contains(.custom(name: "High Resolution")),
        "supplied artwork was not offered")
    print("PASS supplied remixes and artwork are offered alongside the originals")
}

private func testRoundTrip() throws {
    var settings = ClassicSettings.matching(.amiga)
    settings.music = .remix(name: "Orchestral Remix")
    settings.musicStyle = .modern
    let data = try JSONEncoder().encode(settings)
    let decoded = try JSONDecoder().decode(ClassicSettings.self, from: data)
    try require(decoded == settings, "settings changed across a save and load")
    print("PASS settings survive being saved and loaded")
}

/// A build that adds a setting must not throw away what the player chose.
private func testOlderSettingsStillLoad() throws {
    // Written by a build with no shuffle settings.
    let older = """
    {"graphics":{"dosVGA":{}},"colorDepth":"full","display":"monitor",
     "displayIntensity":0.5,"pixelAspect":1.2,"integerScaling":false,
     "music":{"amigaModules":{}},"musicStyle":"modern","musicVolume":0.25,
     "sound":{"macintoshResources":{}},"soundVolume":0.4}
    """
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: Data(older.utf8))
    try require(restored.display == .monitor, "the chosen screen was lost")
    try require(restored.musicVolume == 0.25, "the chosen music volume was lost")
    try require(restored.pixelAspect == 1.2, "the chosen pixel width was lost")
    try require(!restored.integerScaling, "the chosen scaling was lost")
    try require(!restored.shuffleGraphics, "a missing setting should default to off")
    try require(!restored.shuffleMusic, "a missing setting should default to off")
    try require(!restored.unlockAllClassicLevels, "a missing level-unlock setting should default to off")
    try require(restored.favorApproachingLemmings, "a missing setting should default to on")
    try require(restored.menuMusic, "older settings must keep the main menu theme")

    // And the new settings survive a round trip.
    var shuffled = restored
    shuffled.shuffleGraphics = true
    shuffled.shuffleMusic = true
    shuffled.favorApproachingLemmings = false
    shuffled.unlockAllClassicLevels = true
    shuffled.menuMusic = false
    let again = try JSONDecoder().decode(
        ClassicSettings.self, from: try JSONEncoder().encode(shuffled))
    try require(again.shuffleGraphics && again.shuffleMusic, "shuffle did not survive saving")
    try require(!again.favorApproachingLemmings, "favor-approaching did not survive saving")
    try require(again.unlockAllClassicLevels, "the Classic level unlock did not survive saving")
    try require(!again.menuMusic, "a silent main menu did not survive saving")
    print("PASS settings written by an older build still load")
}

private func testRemovedSourcesDoNotDiscardSettings() throws {
    // A file written before DOS EGA artwork was removed names a case this
    // build does not have. The removed source falls back to the default and
    // every other choice survives.
    let stored = """
    {
      "graphics": { "dosEGA": {} },
      "musicVolume": 0.25,
      "soundVolume": 0.5,
      "integerScaling": false
    }
    """
    let settings = try JSONDecoder().decode(
        ClassicSettings.self, from: Data(stored.utf8))
    try require(
        settings.graphics == ClassicSettings().graphics,
        "A removed artwork source did not fall back to the default")
    try require(settings.musicVolume == 0.25, "Music volume was discarded")
    try require(settings.soundVolume == 0.5, "Sound volume was discarded")
    try require(settings.integerScaling == false, "Integer scaling was discarded")
    print("PASS a removed source falls back without discarding other settings")
}

private func testPointerCapturePreference() throws {
    let old = try JSONDecoder().decode(ClassicSettings.self, from: Data("{\"musicVolume\":0.25}".utf8))
    try require(old.confinePointer && old.musicVolume == 0.25, "Older settings must enable capture and retain other choices")
    var disabled = old
    disabled.confinePointer = false
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: try JSONEncoder().encode(disabled))
    try require(!restored.confinePointer && restored.musicVolume == 0.25, "The pointer capture preference was not saved")
    print("PASS pointer capture defaults and saved opt-out")
}

private func testHDEffectsPreference() throws {
    let defaults = ClassicSettings()
    try require(defaults.pauseOnInterruption, "Interruptions should pause by default")
    var interruptionChoice = defaults; interruptionChoice.pauseOnInterruption = false
    let restoredInterruption = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(interruptionChoice))
    try require(restoredInterruption == interruptionChoice,
                "Interruption preference did not survive persistence")
    try require(defaults.controllerEnabled && defaults.controllerTapSpeed && !defaults.controllerSwapSticks,
        "Controller QoL must default on")
    let oldControllerSettings = try JSONDecoder().decode(ClassicSettings.self, from: Data("{\"modernControlsEnabled\":false}".utf8))
    try require(!oldControllerSettings.pauseOnInterruption, "Migration re-enabled automatic pause for OG settings")
    try require(!oldControllerSettings.controllerEnabled, "Migration re-enabled a saved OG controller choice")
    try require(!oldControllerSettings.favorApproachingLemmings, "Migration re-enabled approaching-lemming targeting for OG settings")
    let controllerChoice = ClassicSettings(controllerEnabled: true, controllerTapSpeed: false, controllerSwapSticks: true, controllerMappings: ["a": "b", "b": "a"])
    let restoredControllerChoice = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(controllerChoice))
    try require(restoredControllerChoice == controllerChoice,
        "Controller settings did not round trip")
    try require(defaults.hdEffectsEnabled && !defaults.fullScreenHDRFlashes && defaults.djIncludesOtherSoundtracks && defaults.djShuffleScope == .sameTrack,
        "New players must start with light effects and same-track DJ variety")
    for variety in [true, false] {
        var choice = ClassicSettings(djIncludesOtherSoundtracks: variety)
        for modern in [false, true] {
            choice.applyExperiencePreset(modern: modern)
            let saved = try JSONEncoder().encode(choice)
            let restored = try JSONDecoder().decode(ClassicSettings.self, from: saved)
            try require(restored.djIncludesOtherSoundtracks == variety,
                "Changing the presentation preset changed the saved DJ choice")
        }
    }
    let legacy = try JSONDecoder().decode(ClassicSettings.self, from: Data("{\"fullScreenHDRFlashes\":false,\"musicVolume\":0.25}".utf8))
    try require(legacy.hdEffectsEnabled && !legacy.fullScreenHDRFlashes && legacy.musicVolume == 0.25,
        "Migration must retain a saved explosion choice and unrelated settings")
    var oldSchool = defaults
    oldSchool.hdEffectsEnabled = false
    oldSchool.fullScreenHDRFlashes = true
    let saved = try JSONEncoder().encode(oldSchool)
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: saved)
    try require(!restored.hdEffectsEnabled && restored.fullScreenHDRFlashes,
        "Old-school mode must persist without discarding the individual effect choices")
    print("PASS HD defaults, legacy preference migration and saved old-school mode")
    try require(defaults.modernControlsEnabled && defaults.variableSpeedEnabled,
      "Modern controls and variable speed must default on")
    try require(defaults.musicStyle == .modern, "Modern music mixing must default on")
    var experience = ClassicSettings(graphics: .amiga, musicVolume: 0.25, soundVolume: 0.4)
    experience.unlockAllClassicLevels = true
    experience.applyExperiencePreset(modern: false)
    try require(experience.pauseOnInterruption && experience.modernControlsEnabled && experience.variableSpeedEnabled && experience.controllerEnabled && !experience.hdEffectsEnabled
      && experience.confinePointer && !experience.fullScreenHDRFlashes && experience.djIncludesOtherSoundtracks && experience.favorApproachingLemmings,
      "Original presentation changed independent controls or assistance")
    try require(experience.musicStyle == .faithful, "OG did not restore faithful music")
    try require(experience.graphics == .amiga && experience.musicVolume == 0.25 && experience.soundVolume == 0.4,
      "OG discarded the chosen machine or volumes")
    try require(experience.unlockAllClassicLevels, "OG changed the Classic level unlock choice")
    let savedExperience = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(experience))
    try require(savedExperience == experience, "The OG preset did not survive relaunch")
    experience.applyExperiencePreset(modern: true)
    try require(experience.pauseOnInterruption && experience.modernControlsEnabled && experience.variableSpeedEnabled && experience.controllerEnabled && experience.hdEffectsEnabled
      && experience.confinePointer && experience.favorApproachingLemmings && !experience.fullScreenHDRFlashes,
      "Modern presentation changed independent controls or enabled cinematic flashes")
    try require(experience.musicStyle == .modern, "Modern defaults did not enable the modern music mix")
    try require(experience.unlockAllClassicLevels, "Modern defaults changed the Classic level unlock choice")
    print("PASS restrained presentation defaults, independent controls and preserved machine/volumes")
}

private func testPresentationPreservesIndependentChoices() throws {
    for enabled in [false, true] {
        var value = ClassicSettings(graphics: .amiga, display: .monitor,
            modernControlsEnabled: enabled, variableSpeedEnabled: !enabled,
            pauseOnInterruption: enabled, favorApproachingLemmings: !enabled,
            favorBombBlockers: enabled, favorBuilders: !enabled,
            controllerEnabled: enabled, controllerTapSpeed: !enabled,
            controllerSwapSticks: true, controllerMappings: ["a": "b", "b": "a"],
            reduceMotion: true, reduceFlashes: true, confinePointer: !enabled,
            music: .adaptiveDJ, musicVolume: 0.25, menuMusic: false,
            sound: .amigaVoices, soundVolume: 0.4, shuffleGraphics: true, shuffleMusic: true)
        let controls = PlayerControlSettings(value)
        for modern in [false, true] {
            value.applyExperiencePreset(modern: modern)
            try require(PlayerControlSettings(value) == controls,
                "Presentation changed personal input, bindings or accessibility choices")
            try require(value.modernControlsEnabled == enabled && value.variableSpeedEnabled == !enabled
                && value.pauseOnInterruption == enabled && value.favorApproachingLemmings == !enabled
                && value.favorBombBlockers == enabled && value.favorBuilders == !enabled
                && value.confinePointer == !enabled,
                "Presentation changed independent control or assistance choices")
            try require(value.graphics == .amiga && value.display == .monitor && value.music == .adaptiveDJ
                && value.sound == .amigaVoices && value.musicVolume == 0.25 && value.soundVolume == 0.4
                && value.shuffleGraphics && value.shuffleMusic && !value.menuMusic,
                "Presentation replaced the selected machine, sources or volumes")
            value.variableSpeedEnabled.toggle()
            value.refreshExperiencePreset()
            try require(value.experiencePreset == (modern ? .modern : .original),
                "Independent assistance changed the presentation label")
            value.variableSpeedEnabled.toggle()
            let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(value))
            try require(restored == value, "Presentation and independent choices did not survive restoration")
        }
    }
    let explicit = try JSONDecoder().decode(ClassicSettings.self,
        from: Data(#"{"hdEffectsEnabled":false,"fullScreenHDRFlashes":true,"djIncludesOtherSoundtracks":true,"controllerEnabled":false,"pauseOnInterruption":false,"controllerMappings":{"a":"b","b":"a"}}"#.utf8))
    try require(!explicit.hdEffectsEnabled && explicit.fullScreenHDRFlashes && explicit.djIncludesOtherSoundtracks
        && !explicit.controllerEnabled && !explicit.pauseOnInterruption && explicit.controllerMappings == ["a": "b", "b": "a"],
        "New defaults overwrote existing saved choices")
    print("PASS independent presentation, saved opt-outs, bindings and style labels")
}

private func testStaticHomeScreen() throws {
    let old = try JSONDecoder().decode(ClassicSettings.self, from: Data("{}".utf8))
    try require(!old.staticHomeScreen, "Older settings changed Home behaviour")
    var value = ClassicSettings(staticHomeScreen: true, fullScreenHDRFlashes: true)
    try require(!value.reduceMotion && value.speedEffectsEnabled && value.cinematicExplosionsEnabled,
      "Static Home changed gameplay effects")
    value.applyExperiencePreset(modern: false)
    value.applyExperiencePreset(modern: true)
    try require(value.staticHomeScreen, "Presets erased Static Home")
    let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(value))
    try require(restored.staticHomeScreen && !restored.reduceMotion, "Static Home did not persist independently")
    var personal = PlayerControlSettings(value)
    personal.controllerSwapSticks = true
    let encoded = try JSONEncoder().encode(personal)
    var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    legacy.removeValue(forKey: "staticHomeScreen")
    let migrated = try JSONDecoder().decode(PlayerControlSettings.self, from: JSONSerialization.data(withJSONObject: legacy))
    try require(!migrated.staticHomeScreen && migrated.controllerSwapSticks,
      "Older player settings lost personal choices")
    let suite = "StaticHomeTests.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    personal.save(to: defaults, profileID: "first")
    let first = PlayerControlSettings.load(from: defaults, profileID: "first", legacy: old).applying(to: old)
    let second = PlayerControlSettings.load(from: defaults, profileID: "second", legacy: old).applying(to: value)
    try require(first.staticHomeScreen && !second.staticHomeScreen && !first.reduceMotion,
      "Static Home leaked between players")
    print("PASS independent Static Home, legacy migration, profiles, persistence and presets")
}

private func testReducedEffects() throws {
    let old = try JSONDecoder().decode(ClassicSettings.self, from: Data("{\"musicVolume\":0.25}".utf8))
    try require(!old.reduceMotion && !old.reduceFlashes && old.musicVolume == 0.25, "Older settings lost their values")
    for motion in [false, true] {
        for flashes in [false, true] {
            var value = ClassicSettings(reduceMotion: motion, reduceFlashes: flashes, fullScreenHDRFlashes: true)
            try require(value.speedEffectsEnabled == !motion, "Motion control changed flash policy")
            try require(value.explosionEffectsEnabled == !flashes, "Flash control changed motion policy")
            try require(value.cinematicExplosionsEnabled == (!motion && !flashes), "Cinematic effects bypass reductions")
            try require(value.modernControlsEnabled && value.variableSpeedEnabled && value.controllerEnabled, "Effects disabled controls")
            let restored = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(value))
            try require(restored == value, "Reduced effects did not survive relaunch")
            value.applyExperiencePreset(modern: false)
            value.applyExperiencePreset(modern: true)
            try require(value.reduceMotion == motion && value.reduceFlashes == flashes, "Experience preset erased accessibility choices")
        }
    }
    print("PASS independent reduced effects, migration, persistence and preserved controls")
}

do {
    try testPresentationPreservesIndependentChoices()
    try testStaticHomeScreen()
    try testTargetingPresetsAndIconMigration()
    for size in ClassicInterfaceSize.allCases {
        var settings = ClassicSettings()
        settings.interfaceSize = size
        settings.applyExperiencePreset(modern: false)
        settings.applyExperiencePreset(modern: true)
        try require(settings.interfaceSize == size, "Preset discarded interface size")
        let decoded = try JSONDecoder().decode(ClassicSettings.self, from: JSONEncoder().encode(settings))
        try require(decoded.interfaceSize == size, "Interface size did not persist")
    }
    for json in ["{}", "{\"interfaceSize\":\"future\"}"] {
        let decoded = try JSONDecoder().decode(ClassicSettings.self, from: Data(json.utf8))
        try require(decoded.interfaceSize == .standard, "Interface size migration failed")
    }
    print("PASS interface size persistence, migration and presets")
    try testReducedEffects()
    try testHDEffectsPreference()
    try testPointerCapturePreference()
    try testOriginalMusicTransport()
    try testOptionsFollowInstalledData()
    try testUndecodedSourcesAreNotOffered()
    try testMixingAcrossMachines()
    try testStoredChoicesAreCorrected()
    try testPresetsMatchMachines()
    try testRemixesAndCustomArtwork()
    try testRoundTrip()
    try testOlderSettingsStillLoad()
    try testRemovedSourcesDoNotDiscardSettings()
    print("Classic settings tests passed.")
} catch {
    FileHandle.standardError.write(Data("Settings tests failed: \(error)\n".utf8))
    exit(1)
}
