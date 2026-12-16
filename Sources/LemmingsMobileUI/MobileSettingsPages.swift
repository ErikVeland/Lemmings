#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsTVCore
import NxlvKit
import UIKit

extension MobileLibraryViewController {
    var usesSettingsTabs: Bool {
        MobileSettingsTabsArt.usesTabs(width: view.bounds.width, height: view.bounds.height)
    }
    var settingsProfileID: String { hotSeat?.turn ?? profiles.activeID }
    var mobileSettings: MobileSettings {
        get { MobileSettings.load(from: .standard, profileID: settingsProfileID) }
        set { newValue.save(to: .standard, profileID: settingsProfileID) }
    }
    var interfaceLanguage: InterfaceLanguage { L10n.currentLanguagePreference }

    func beginLanguageSelection() {
        if languageSelectionOriginal == nil { languageSelectionOriginal = interfaceLanguage }
    }

    func finishLanguageSelection(apply: Bool) {
        guard let original = languageSelectionOriginal else { return }
        if apply { InterfaceLanguagePreference.save(interfaceLanguage, to: .standard) }
        else { L10n.setLanguage(original) }
        languageSelectionOriginal = nil
    }

    func languagePage() -> GameFrontEnd.Page {
        beginLanguageSelection()
        var page = MobileSettingsArt.languages(selection: interfaceLanguage)
        #if os(tvOS)
        page.televisionGrid = true
        #endif
        return page
    }

    func settingsGroupsPage(inGame: Bool = false) -> GameFrontEnd.Page {
        if usesSettingsTabs {
            return settingsPage(inGame && selectedSettingsGroup == .deskClock ? .gameplay : selectedSettingsGroup, inGame: inGame)
        }
        #if os(tvOS)
        var page = MobileSettingsArt.groups(inGame: inGame, television: true)
        #else
        var page = MobileSettingsArt.groups(inGame: inGame)
        #endif
        if !inGame { setSettingsFooter(&page) }
        return page
    }
    func controllerMappingsPage() -> GameFrontEnd.Page {
        #if os(tvOS)
        var page = MobileSettingsArt.controllerMappings(mobileSettings, television: true)
        page.televisionGrid = true
        return page
        #else
        MobileSettingsArt.controllerMappings(mobileSettings)
        #endif
    }
    func settingsPage(_ group: MobileSettingsGroup, inGame: Bool = false) -> GameFrontEnd.Page {
        #if os(iOS) || os(visionOS)
        let television = false
        let respectMuteAvailable = true
        let foldable = MobileSystemRegions.isFoldable(in: view)
        let calendarDenied = group == .deskClock && EventKitDeskClockSource.authorization() == .denied
        #else
        let television = true
        let respectMuteAvailable = false
        let foldable = false, calendarDenied = false
        #endif
        var page = MobileSettingsArt.page(group, settings: mobileSettings,
                               sharing: AnonymousTelemetry.shared.sharesCounts,
                               sharingAvailable: AnonymousTelemetry.shared.sharingAvailable, displayAvailable: true, inGame: inGame,
                               language: interfaceLanguage, respectMuteAvailable: respectMuteAvailable,
                               foldable: foldable, calendarDenied: calendarDenied,
                               ghostsVisible: inGame && hotSeat != nil ? arcadeStore.hotSeatGhostsVisible : nil,
                               television: television)
        if group == .graphics, GameArtworkResources.lixArtwork != nil {
            let source = GameArtworkSkin.lixEnabled ? "Lix" : L10n.text("Original")
            page.rows.insert(.init("setting.characterArtwork", L10n.text("Art set") + ": " + source,
                                   enabled: MobileResourceAccess.hasOriginalGameData), at: 0)
            page.rowHeadings["setting.characterArtwork"] = L10n.text("Art set")
        }
        #if os(tvOS)
        page.televisionGrid = true
        page.settingsTabs = MobileSettingsTabsArt.actions(selected: group, inGame: inGame, television: true)
        if group == .controller {
            let input = TVPreferences.inputPreferences(from: .standard, profileID: settingsProfileID)
            page.rows += [.init("setting.tvAim", L10n.text("Aim sensitivity: \(Int(input.aimSensitivity * 100))%")),
                          .init("setting.tvDeadZone", L10n.text("Stick dead zone: \(Int(input.deadZone * 100))%")),
                          .init("setting.tvTriggerFeedback", L10n.text("Adaptive triggers"), selected: input.triggerFeedback != false)]
        }
        #endif
        if group == .deskClock, !inGame, deskClockAvailable {
            page.rows.insert(.init("deskClock", L10n.text("Open Desk Clock")), at: 0)
        }
        if usesSettingsTabs && !inGame { setSettingsFooter(&page) }
        return page
    }
    private func setSettingsFooter(_ page: inout GameFrontEnd.Page) {
        page.footer = [.init("settingsBack", L10n.text("Back"), backNavigation: true)]
        #if os(iOS) || os(visionOS)
        page.footer += MobileSettingsArt.aboutActions
        #endif
    }

    func offerSoundtracks(afterInstallationReturningTo destination: Route) {
        guard !MobileMusicLibraries.shared.downloadable.isEmpty else {
            navigate(destination)
            return
        }
        openSoundtracks(returningTo: destination, afterInstallation: true)
    }

    func openSoundtracks(returningTo destination: Route, afterInstallation: Bool = false) {
        soundtrackReturn = destination
        soundtrackSetup = afterInstallation
        MobileMusicLibraries.shared.onChange = { [weak self] in
            guard let self, self.route == .soundtrack else { return }
            self.rebuild()
        }
        navigate(.soundtrack)
    }

    func soundtrackPage() -> GameFrontEnd.Page {
        let libraries = MobileMusicLibraries.shared
        let packs = libraries.catalogue?.packs ?? []
        let status = libraries.failure ?? "\(packs.filter { libraries.isBundled($0) || libraries.isInstalled($0) }.count)/\(packs.count)"
        let credit = L10n.text("WillLem arranged and produced the eight Christmas tracks referenced by the NeoLemmix packs Xmas Lemmings and Holiday Lemmings.")
        let remaining = libraries.downloadable.filter { libraries.progress[$0.id] == nil }
        let batchProgress = libraries.downloadAllProgress
        var downloadAll = GameFrontEnd.Action("soundtrack.downloadAll", L10n.text("Download All") + "  " +
            MobileMusicLibraries.size(remaining.reduce(Int64(0)) { $0 + $1.bytes }), enabled: batchProgress == nil, primary: true)
        if let batchProgress {
            downloadAll.title = L10n.text("Download All")
            downloadAll.downloadProgress = GameButtonProgress(batchProgress, label: L10n.text("Downloading"))
        }
        let backTitle = soundtrackSetup
            ? (libraries.isDownloading || remaining.isEmpty ? L10n.text("Continue") : L10n.text("Skip"))
            : L10n.text("Back")
        var page = GameFrontEnd.Page(title: L10n.text("Soundtracks"), subtitle: status,
            rows: (remaining.isEmpty && batchProgress == nil ? [] : [downloadAll]) + packs.map { pack in
                let included = libraries.isBundled(pack)
                let installed = libraries.isInstalled(pack)
                var row = GameFrontEnd.Action("lib." + pack.id,
                    pack.title + "  " + (included ? L10n.text("Included") : MobileMusicLibraries.size(pack.bytes)),
                    enabled: !included && !(soundtrackSetup && installed), selected: included || installed)
                row.downloadProgress = libraries.progress[pack.id].map { GameButtonProgress($0, label: pack.title) }
                return row
            },
            details: [credit],
            footer: [.init("soundtrack.back", backTitle, backNavigation: true)])
        #if os(tvOS)
        page.televisionGrid = true
        page.reading = true
        #endif
        return page
    }

    func insightsPage() -> GameFrontEnd.Page {
        let summary = AnonymousTelemetry.shared.localSummary()
        return .init(title: L10n.text("Play Insights"), details: [L10n.text("Started: \(summary.total(.levelStart))"),
            L10n.text("Won: \(summary.total(.levelWin))"), L10n.text("Saved: \(summary.total(.lemmingsSaved))")],
                     footer: [.init("settingsGroup.privacy", L10n.text("Back"))])
    }

    /// Each row changes one choice. Individual gameplay edits retain the Custom preset.
    #if os(tvOS)
    func tvPresetPreview(_ id: String) -> GameFrontEnd.Page? {
        guard id == "setting.preset" || id == "setting.machine" else { return nil }
        let current = mobileSettings
        var next = current
        let title: String
        if id == "setting.preset" {
            next.applyExperiencePreset(modern: current.classic.experiencePreset != .modern)
            title = next.classic.experiencePreset.title
        } else {
            applyMachinePreset(to: &next)
            title = next.classic.graphics.displayName
        }
        let fields: Set<String> = ["setting.cursor", "setting.skillIcon", "setting.reticule", "setting.selection",
            "setting.backpacks", "setting.hd", "setting.explosions", "setting.artwork", "setting.colour",
            "setting.musicStyle", "setting.soundSource"]
        let groups: [MobileSettingsGroup] = [.gameplay, .display, .graphics, .audio]
        let details = groups.flatMap { group -> [String] in
            let before = MobileSettingsArt.page(group, settings: current).rows
            return MobileSettingsArt.page(group, settings: next).rows.compactMap { row in
                guard fields.contains(row.id), let old = before.first(where: { $0.id == row.id }),
                      row.title != old.title || row.toggleValue != old.toggleValue else { return nil }
                return row.toggleValue.map { row.title + ": " + ($0 ? L10n.text("On") : L10n.text("Off")) } ?? row.title
            }
        }
        return .init(title: title, details: details, footer: [
            .init("presetCancel", L10n.text("Cancel"), primary: true, backNavigation: true),
            .init("presetApply", L10n.text("Apply")),
        ])
    }
    #endif

    func handleSettings(_ id: String, applyingTVPreset: Bool = false) -> Bool {
        #if os(tvOS)
        if let pending = tvPresetAction, id == "presetCancel" || id == "presetApply" {
            navigate(route)
            if id == "presetApply" { _ = handleSettings(pending, applyingTVPreset: true) }
            return true
        }
        if !applyingTVPreset, let page = tvPresetPreview(id) {
            tvPresetAction = id
            showLibraryDetail(page)
            return true
        }
        #endif
        if id == "setting.characterArtwork" {
            let useLix = !GameArtworkSkin.lixEnabled
            if useLix || MobileResourceAccess.hasOriginalGameData {
                _ = GameArtworkSkin.setLixEnabled(useLix)
                MobileLixArtwork.activate()
                MobileWidgetResources.publish()
                selectedPreview = nil
            }
            rebuild()
            return true
        }
        if handleFamiliarNames(id) { return true }
        if id.hasPrefix("settingsTab."), let group = MobileSettingsGroup(rawValue: String(id.dropFirst(12))) {
            selectedSettingsGroup = group
            if case .settingsGroup = route { route = .settingsGroup(group) }
            scrollView.setContentOffset(.zero, animated: false)
            rebuild()
            canvas.focusAction(id)
            #if os(tvOS)
            view.layoutIfNeeded()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            #endif
            return true
        }
        #if os(tvOS)
        if id == "setting.tvAim" || id == "setting.tvDeadZone" || id == "setting.tvTriggerFeedback" {
            var input = TVPreferences.inputPreferences(from: .standard, profileID: settingsProfileID)
            if id == "setting.tvAim" { input.aimSensitivity = input.aimSensitivity >= 2 ? 0.5 : input.aimSensitivity + 0.25 }
            else if id == "setting.tvDeadZone" { input.deadZone = input.deadZone >= 0.349 ? 0.05 : input.deadZone + 0.05 }
            else { input.triggerFeedback = !(input.triggerFeedback ?? true) }
            input.saveInputPreferences(to: .standard, profileID: settingsProfileID)
            rebuild(); return true
        }
        #endif
        if id.hasPrefix("settingsGroup."), let group = MobileSettingsGroup(rawValue: String(id.dropFirst(14))) {
            selectedSettingsGroup = group
            navigate(.settingsGroup(group)); return true
        }
        if id == "controllerMappings" { navigate(.controllerMappings); return true }
        if id == "playInsights" {
            if route == .progress { insightsBackID = "records" }
            else if case .settingsGroup = route { insightsBackID = "settingsGroup.privacy" }
            navigate(.playInsights); return true
        }
        if id == "setting.language" { beginLanguageSelection(); navigate(.language); return true }
        if id == "language.cancel" || id == "language.apply" {
            finishLanguageSelection(apply: id == "language.apply")
            navigate(.settingsGroup(.gameplay)); return true
        }
        if id.hasPrefix("language."), let language = InterfaceLanguage(rawValue: String(id.dropFirst(9))),
           L10n.languageOptions.contains(language) {
            beginLanguageSelection()
            L10n.setLanguage(language)
            rebuild(); return true
        }
        if id == "setting.hotSeatGhosts" {
            arcadeStore.hotSeatGhostsVisible.toggle()
            game?.session.hotSeatGhosts?.hidden = !arcadeStore.hotSeatGhostsVisible
            rebuild(); return true
        }
        var settings = mobileSettings
        if id == "mappingReset" { settings.classic.controllerMappings = [:] }
        else if id.hasPrefix("mapping."), let physical = ControllerBindings.Button(rawValue: String(id.dropFirst(8))) {
            let buttons = ControllerBindings.Button.allCases
            let current = settings.classic.controllerMappings[physical.rawValue].flatMap(ControllerBindings.Button.init(rawValue:)) ?? physical
            let index = buttons.firstIndex(of: current) ?? 0
            settings.classic.controllerMappings = ControllerBindings.swapping(settings.classic.controllerMappings,
                physical: physical, role: buttons[(index + 1) % buttons.count])
        } else if id.hasPrefix("setting.") {
            let key = String(id.dropFirst(8))
            switch key {
            case "preset": settings.applyExperiencePreset(modern: settings.classic.experiencePreset != .modern)
            case "cursor": settings.classic.gameplayCursorStyle = cycle(settings.classic.gameplayCursorStyle, GameplayCursorStyle.allCases)
            case "inspect": settings.classic.inspectWhilePaused.toggle()
            case "planning": settings.chooseSkillSelectionPause(!settings.pauseToAssign)
            case "speed": settings.fastSpeed = cycle(settings.fastSpeed, settings.availableFastSpeeds)
            case "ridiculousSpeed":
                settings.classic.ridiculousSpeedEnabled.toggle()
                if !settings.classic.ridiculousSpeedEnabled { settings.fastSpeed = min(10, settings.fastSpeed) }
            case "variableSpeed": settings.classic.variableSpeedEnabled.toggle()
            case "interrupt": settings.classic.pauseOnInterruption.toggle()
            case "approaching": settings.classic.favorApproachingLemmings.toggle()
            case "bombBlockers": settings.classic.favorBombBlockers.toggle()
            case "builders": settings.classic.favorBuilders.toggle()
            case "skillIcon": settings.classic.skillCursorIconSize = cycle(settings.classic.skillCursorIconSize, SkillCursorIconSize.allCases)
            case "reticule": settings.classic.showReticleCount.toggle()
            case "selection": settings.classic.lemmingSelectionStyle = cycle(settings.classic.lemmingSelectionStyle, LemmingSelectionStyle.allCases)
            case "backpacks": settings.classic.showClassicSkillBackpacks.toggle()
            case "levelAccess": settings.classic.unlockAllClassicLevels.toggle()
            case "controller": settings.classic.controllerEnabled.toggle()
            case "controllerTap": settings.classic.controllerTapSpeed.toggle()
            case "controllerSwap": settings.classic.controllerSwapSticks.toggle()
            case "machine": applyMachinePreset(to: &settings)
            case "artwork": settings.classic.graphics = cycle(settings.classic.graphics, [.dosVGA, .amiga, .macintosh, .macintoshMonochrome])
            case "colour": settings.classic.colorDepth = cycle(settings.classic.colorDepth, ClassicColorDepth.allCases)
            case "shuffleArtwork": settings.classic.shuffleGraphics.toggle()
            case "counters": settings.classic.counterStyle = cycle(settings.classic.counterStyle, ClassicCounterStyle.allCases)
            case "screen": settings.classic.display = cycle(settings.classic.display, ClassicDisplayMode.allCases)
            case "tube": settings.classic.displayIntensity = nextVolume(settings.classic.displayIntensity)
            case "pixels": settings.classic.integerScaling.toggle()
            case "hd": settings.classic.hdEffectsEnabled.toggle()
            case "explosions": settings.classic.fullScreenHDRFlashes.toggle()
            case "respectMute": settings.respectMuteSetting.toggle()
            case "music": settings.musicEnabled.toggle()
            case "musicStyle": settings.classic.musicStyle = cycle(settings.classic.musicStyle, ClassicMusicStyle.allCases)
            case "musicVolume": settings.classic.musicVolume = nextVolume(settings.classic.musicVolume)
            case "effectsVolume": settings.classic.soundVolume = nextVolume(settings.classic.soundVolume)
            case "soundSource": settings.classic.sound = cycle(settings.classic.sound, ClassicSettingsOptions.playableSound)
            case "pauseBeat": settings.classic.pauseMusicBeatOnly.toggle()
            case "menuMusic": settings.classic.menuMusic.toggle()
            case "fall": settings.classic.bottomFallSounds.toggle()
            case "soundtrackChoice":
                settings.soundtrack = cycle(settings.soundtrack, MobileMusic.shared.soundtrackNames)
                settings.classic.music = MobileMusic.source(soundtrack: settings.soundtrack)
            case "djOther": settings.classic.djIncludesOtherSoundtracks.toggle()
            case "djShuffleScope": settings.djShuffleScope = cycle(settings.djShuffleScope, SoundtrackCatalogue.ShuffleScope.allCases)
            case "uiSize": settings.classic.interfaceSize = cycle(settings.classic.interfaceSize, ClassicInterfaceSize.allCases)
            case "songInfo": settings.classic.showSongInfo.toggle()
            case "staticHome": settings.classic.staticHomeScreen.toggle()
            case "motion": settings.classic.reduceMotion.toggle()
            case "flashes": settings.classic.reduceFlashes.toggle()
            case "telemetry": AnonymousTelemetry.shared.setSharing(!AnonymousTelemetry.shared.sharesCounts)
            case "deskClockStacked": settings.deskClock.openWhenStacked.toggle()
            case "deskClockCharging": settings.deskClock.openWhenCharging.toggle()
            case "deskClockRedNight": settings.deskClock.redNightVision.toggle()
            case "deskClockEvents":
                #if os(iOS) || os(visionOS)
                if DeskClockEventsRowAction(access: EventKitDeskClockSource.authorization()) == .openSettings {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    return true
                }
                #endif
                settings.deskClock.showNextEvent.toggle()
            default: return false
            }
            if key != "preset" { settings.classic.refreshExperiencePreset() }
        } else { return false }
        mobileSettings = settings
        MobileMusic.shared.applySettings(profileID: settingsProfileID)
        syncMenuMusic()
        rebuild()
        return true
    }

    private func cycle<T: Equatable>(_ value: T, _ values: [T]) -> T {
        values[((values.firstIndex(of: value) ?? -1) + 1) % values.count]
    }
    private func applyMachinePreset(to settings: inout MobileSettings) {
        settings.classic.graphics = cycle(settings.classic.graphics, [.dosVGA, .amiga, .macintosh, .macintoshMonochrome])
        let amiga = settings.classic.graphics == .amiga
        settings.classic.colorDepth = amiga ? .amigaOCS : .full
        settings.classic.musicStyle = amiga ? .faithful : .modern
        settings.classic.sound = amiga ? .amigaVoices : .macintoshResources
    }
    private func nextVolume(_ value: Double) -> Double { value >= 0.999 ? 0 : min(1, (Double(Int((value * 10).rounded())) + 1) / 10) }
}
#endif
