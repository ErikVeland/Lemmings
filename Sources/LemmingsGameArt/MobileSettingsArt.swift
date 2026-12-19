import CoreGraphics
import Foundation
import LemmingsAppCore
import LemmingsMobileCore
import NxlvKit

/// UIKit and the headless menu audit use the same settings pages and action identifiers.
public enum MobileSettingsArt {
    public static func skillSelectionPauseChoice() -> GameFrontEnd.Page {
        var page = GameFrontEnd.Page(title: L10n.text("Skill selection"), subtitle: L10n.text("Keep pausing?"),
              footer: [.init("1", L10n.text("Keep pausing")), .init("0", L10n.text("Turn off"), primary: true)], footerColumns: 2)
        page.backActionID = "1"
        return page
    }
    /// Compact menus wrap their labels and scroll at the requested size.
    public static func interfaceScale(_ size: ClassicInterfaceSize, width: CGFloat, television: Bool = false) -> CGFloat {
        if television {
            switch size { case .standard: return 2; case .large: return 3; case .extraLarge: return 4 }
        }
        return min(CGFloat(size.scale), max(1, width / GameFrontEnd.minimumLogicalWidth))
    }
    /// About-the-app actions live in Settings rather than on Home.
    public static var aboutActions: [GameFrontEnd.Action] {
        [.init("whatsNew", L10n.text("What's New")), GameSupport.menuAction]
    }

    public static func groups(inGame: Bool = false, television: Bool = false,
                              deskClockAvailable: Bool = true) -> GameFrontEnd.Page {
        // The Desk Clock is an iPhone and iPad menu feature, so a level and the TV leave it out.
        let groups = MobileSettingsGroup.sections.flatMap { $0 }.filter {
            $0 != .deskClock || (!television && !inGame && deskClockAvailable)
        }
        var page = GameFrontEnd.Page(title: L10n.text("Settings"), rows: groups.map {
            .init("settingsGroup." + $0.rawValue, $0.title)
        } + (inGame ? [] : [.init("data", L10n.text("Game Data"))]), footer: [.init("home", L10n.text("Back"))])
        page.televisionGrid = television
        page.rowGroupStarts = Set(MobileSettingsGroup.sections.dropFirst().compactMap {
            $0.first.map { "settingsGroup." + $0.rawValue }
        })
        page.settingsTabs = MobileSettingsTabsArt.actions(selected: .gameplay, inGame: inGame, television: television)
        page.settingsIndex = true
        return page
    }

    public static func page(_ group: MobileSettingsGroup, settings: MobileSettings,
                            sharing: Bool = false, sharingAvailable: Bool = false,
                            displayAvailable: Bool = false, inGame: Bool = false,
                            language: InterfaceLanguage = .system, respectMuteAvailable: Bool = true,
                            foldable: Bool = false, calendarDenied: Bool = false,
                            ghostsVisible: Bool? = nil, television: Bool = false) -> GameFrontEnd.Page {
        let c = settings.classic
        typealias Action = GameFrontEnd.Action
        func toggle(_ id: String, _ title: String, _ selected: Bool, enabled: Bool = true) -> Action {
            var action = Action("setting." + id, title, enabled: enabled, selected: selected)
            action.toggleValue = selected
            return action
        }
        func choice(_ id: String, _ title: String, _ value: String, enabled: Bool = true) -> Action {
            .init("setting." + id, title + ": " + value, enabled: enabled)
        }
        var rows: [Action]
        switch group {
        case .gameplay:
            rows = [choice("language", L10n.text("Language"), language.title),
                    choice("preset", L10n.text("Presentation"), c.experiencePreset.title),
                    toggle("inspect", L10n.text("Inspect lemmings while paused"), c.inspectWhilePaused),
                    toggle("planning", L10n.text("Pause to assign"), settings.pauseToAssign),
                    toggle("replayMovesAfterRewind", L10n.text("Replay moves after rewind"), c.replayMovesAfterRewind),
                    choice("speed", L10n.text("Fast speed"), "\(settings.fastSpeed)X"),
                    toggle("variableSpeed", L10n.text("Variable speed"), c.variableSpeedEnabled),
                    toggle("ridiculousSpeed", L10n.text("Ridiculous speed (25×)"), c.ridiculousSpeedEnabled, enabled: c.variableSpeedEnabled),
                    toggle("interrupt", L10n.text("Pause on interruption"), c.pauseOnInterruption),
                    toggle("approaching", L10n.text("Target approaching lemmings"), c.favorApproachingLemmings),
                    toggle("bombBlockers", L10n.text("Target blockers for bombs"), c.favorBombBlockers),
                    toggle("builders", L10n.text("Target active workers"), c.favorBuilders),
                    choice("cursor", L10n.text("Cursor style"), c.gameplayCursorStyle.title),
                    choice("skillIcon", L10n.text("Skill icon size"), c.skillCursorIconSize.title),
                    toggle("reticule", L10n.text("Reticule count"), c.showReticleCount),
                    choice("selection", L10n.text("Selection effect"), c.lemmingSelectionStyle.title),
                    toggle("backpacks", L10n.text("Skill backpacks"), c.showClassicSkillBackpacks),
                    choice("levelAccess", L10n.text("Levels"), c.unlockAllClassicLevels ? L10n.text("All") : L10n.text("Unlocked"))]
        case .controller:
            rows = [toggle("controller", L10n.text("Enable controller"), c.controllerEnabled),
                    toggle("controllerTap", L10n.text("Tap RT for fast-forward"), c.controllerTapSpeed, enabled: c.controllerEnabled),
                    toggle("controllerSwap", L10n.text("Swap sticks"), c.controllerSwapSticks, enabled: c.controllerEnabled),
                    .init("controllerMappings", L10n.text("Remap buttons"), enabled: c.controllerEnabled)]
        case .graphics:
            rows = [choice("machine", L10n.text("Machine preset"), c.graphics.displayName),
                    choice("neoSprites", L10n.text("Sprites"), c.neoLemmixArtwork.sprites.title),
                    choice("neoTerrain", L10n.text("Terrain"), c.neoLemmixArtwork.terrain.title),
                    choice("artwork", L10n.text("Artwork"), c.graphics.displayName),
                    choice("colour", L10n.text("Colour depth"), c.colorDepth.displayName),
                    toggle("shuffleArtwork", L10n.text("Shuffle artwork"), c.shuffleGraphics),
                    choice("counters", L10n.text("Counters"), c.counterStyle == .game ? L10n.text("Game") : L10n.text("Macintosh"))]
        case .display:
            rows = [choice("screen", L10n.text("Screen"), c.display.displayName, enabled: displayAvailable),
                    choice("tube", L10n.text("Tube strength"), "\(Int(c.displayIntensity * 100))%", enabled: displayAvailable && c.display != .flat),
                    toggle("pixels", L10n.text("Whole pixels"), c.integerScaling, enabled: displayAvailable),
                    toggle("hd", L10n.text("HD effects"), c.hdEffectsEnabled, enabled: displayAvailable),
                    toggle("explosions", L10n.text("Cinematic explosions"), c.fullScreenHDRFlashes, enabled: displayAvailable && c.hdEffectsEnabled)]
        case .audio:
            rows = [toggle("music", L10n.text("Music"), settings.musicEnabled),
                    choice("musicStyle", L10n.text("Music style"), c.musicStyle.displayName),
                    choice("musicVolume", L10n.text("Music volume"), "\(Int(c.musicVolume * 100))%"),
                    choice("soundSource", L10n.text("Sound effects"), c.sound.displayName),
                    choice("effectsVolume", L10n.text("Effects volume"), "\(Int(c.soundVolume * 100))%"),
                    toggle("menuMusic", L10n.text("Main menu music"), c.menuMusic),
                    toggle("pauseBeat", L10n.text("Rhythm on pause"),
                           c.gameplayMusicMotionEnabled && c.pauseMusicBeatOnly, enabled: c.gameplayMusicMotionEnabled),
                    toggle("fall", L10n.text("Fall sounds"), c.bottomFallSounds),
                    choice("soundtrackChoice", L10n.text("Soundtrack"), SoundtrackCatalogue.interfaceTitle(settings.soundtrack)),
                    toggle("djOther", L10n.text("DJ uses other soundtracks"), c.djIncludesOtherSoundtracks),
                    choice("djShuffleScope", L10n.text("DJ shuffle"), settings.djShuffleScope.title),
                    .init("soundtrack", L10n.text("Soundtrack libraries"))]
            if respectMuteAvailable {
                rows.insert(toggle("respectMute", L10n.text("Respect Mute Setting"), settings.respectMuteSetting), at: 0)
            }
        case .accessibility:
            rows = [choice("uiSize", television ? L10n.text("Menu text size") : L10n.text("UI size"), c.interfaceSize.title),
                    toggle("songInfo", L10n.text("Show song info"), c.showSongInfo),
                    toggle("staticHome", L10n.text("Static home screen"), c.staticHomeScreen),
                    toggle("motion", L10n.text("Reduce motion"), c.reduceMotion),
                    toggle("flashes", L10n.text("Reduce flashes"), c.reduceFlashes),
                    toggle("gameplayHaptics", L10n.text("Haptics"), GameplayHapticsPreference.enabled)]
        case .deskClock:
            let clock = settings.deskClock
            rows = foldable ? [toggle("deskClockStacked", L10n.text("Open in Stacked pose when idle"), clock.openWhenStacked),
                               toggle("deskClockCharging", L10n.text("Open when closed and charging"), clock.openWhenCharging)] : []
            // Without calendar access the row stays off and opens iOS Settings.
            rows.append(toggle("deskClockEvents", L10n.text("Show next event"), clock.showNextEvent && !calendarDenied))
            rows.append(toggle("deskClockRedNight", L10n.text("Red night vision"), clock.redNightVision))
        case .privacy:
            rows = [toggle("telemetry", L10n.text("Share counts and records"), sharing, enabled: sharingAvailable),
                    .init("familiarNames", L10n.text("Familiar names")),
                    .init("cloudSaves", L10n.text("Cloud saves"))]
        }
        if television, group == .accessibility, let flashes = rows.firstIndex(where: { $0.id == "setting.flashes" }) {
            let action = rows.remove(at: flashes)
            rows.insert(action, at: 1)
        }
        // Hot Seat ghosts belong to the Hot Seat page. During a Hot Seat level, in-game Settings is the point of use.
        if group == .gameplay, let ghostsVisible,
           let index = rows.firstIndex(where: { $0.id == "setting.inspect" }) {
            rows.insert(toggle("hotSeatGhosts", L10n.text("Hot Seat ghosts"), ghostsVisible), at: index + 1)
        }
        if inGame { rows.removeAll { $0.id == "cloudSaves" || $0.id == "familiarNames" } }
        var page = GameFrontEnd.Page(title: group.title, rows: rows,
                                     footer: [.init("settings", L10n.text("Back"))])
        page.settingsTabs = MobileSettingsTabsArt.actions(selected: group, inGame: inGame)
        page.pairsRows = true
        switch group {
        case .gameplay:
            page.rowHeadings = ["setting.language": L10n.text("Presentation"),
                "setting.cursor": L10n.text("Pointer and selection"),
                "setting.inspect": L10n.text("Controls and assistance"),
                "setting.approaching": L10n.text("Skill targeting"),
                "setting.levelAccess": L10n.text("Level access")]
        case .graphics:
            page.rowHeadings = ["setting.machine": L10n.text("Presentation"), "setting.neoSprites": L10n.text("NeoLemmix"), "setting.artwork": L10n.text("Classic artwork")]
        case .audio:
            page.rowHeadings = ["setting.music": L10n.text("Music"), "setting.soundSource": L10n.text("Sound effects"),
                "setting.menuMusic": L10n.text("Playback"), "setting.soundtrackChoice": L10n.text("Soundtrack")]
        default: break
        }
        return page
    }

    /**
     * Each installed language remains selectable independently of system language support.
     */
    public static func languages(selection: InterfaceLanguage) -> GameFrontEnd.Page {
        var page = GameFrontEnd.Page(title: L10n.text("Language"),
            rows: L10n.languageOptions.map { .init("language." + $0.rawValue, $0.title, selected: $0 == selection) },
            footer: [.init("language.cancel", L10n.text("Back"), backNavigation: true),
                     .init("language.apply", L10n.text("Apply"), primary: true)])
        page.pairsRows = true
        return page
    }

    public static func controllerMappings(_ settings: MobileSettings, television: Bool = false) -> GameFrontEnd.Page {
        controllerMappings(editor: .init(mapping: settings.classic.controllerMappings), television: television)
    }

    public static func controllerMappings(editor: MobileControllerEditor, television: Bool = false) -> GameFrontEnd.Page {
        typealias Button = ControllerBindings.Button
        func name(_ button: Button) -> String {
            editor.device.names[button] ?? buttonTitle(button, television: television)
        }
        func role(_ button: Button) -> String { roleTitle(button, television: television) }
        let cancel = GameFrontEnd.Action("mappingCancel", L10n.text("Cancel"), backNavigation: true)
        if let physical = editor.physical {
            let current = editor.assigned(to: physical)
            if let choice = editor.role, let displaced = editor.displaced {
                return .init(title: L10n.text("Button mapping"), details: [
                    name(physical) + "  /  " + role(choice),
                    name(displaced) + "  /  " + role(current)
                ], footer: [cancel, .init("mappingApply", L10n.text("Apply"), primary: true)])
            }
            return .init(title: L10n.text("Gameplay action"), subtitle: name(physical),
                rows: Button.allCases.map { button in
                    .init("role." + button.rawValue, role(button), enabled: !editor.device.unavailable.contains(button),
                          selected: button == current)
                }, footer: [cancel])
        }
        var page = GameFrontEnd.Page(title: L10n.text("Remap buttons"), rows: Button.allCases.map { button in
            let enabled = !editor.device.unavailable.contains(button)
            let title = enabled ? role(editor.assigned(to: button)) : L10n.text("Unavailable")
            return .init("mapping." + button.rawValue, name(button) + "  /  " + title, enabled: enabled)
        }, footer: [.init("mappingReset", L10n.text("Reset"), enabled: !editor.mapping.isEmpty),
                    .init("settingsGroup.controller", L10n.text("Back"), backNavigation: true)])
        if editor.previous != nil { page.footer.insert(.init("mappingUndo", L10n.text("Restore")), at: 0) }
        page.pairsRows = true
        return page
    }

    public static func controllerHelp(_ settings: ClassicSettings, device: MobileControllerEditor.Device,
                                      television: Bool, rewind: Bool, hasRate: Bool, readOnly: Bool) -> [String] {
        typealias Button = ControllerBindings.Button
        func name(_ button: Button) -> String {
            device.names[button] ?? buttonTitle(button, television: television)
        }
        let mapping = ControllerBindings.effectiveMapping(settings.controllerMappings, unavailable: device.unavailable)
        func key(_ role: Button) -> String {
            name(Button.allCases.first { (mapping[$0.rawValue] ?? $0.rawValue) == role.rawValue } ?? role)
        }
        var lines = [L10n.text("Controller")]
        if settings.controllerEnabled {
            lines.append(L10n.text("Sticks: aim and pan, following the Swap sticks setting."))
            for role in Button.allCases where !device.unavailable.contains(role) {
                if readOnly && [.a, .y, .leftShoulder, .rightShoulder].contains(role) { continue }
                if (!hasRate || readOnly) && ([.up, .down].contains(role) || television && [.left, .right].contains(role)) { continue }
                if television && role == .leftTrigger && !rewind { continue }
                let title: String
                if role == .rightTrigger {
                    if settings.variableSpeedEnabled {
                        title = settings.controllerTapSpeed ? L10n.text("Tap: toggle fast-forward; hold: ramp up; release: previous speed")
                            : L10n.text("Hold: ramp up; release: previous speed")
                    } else {
                        title = settings.controllerTapSpeed ? L10n.text("Tap: toggle fast-forward; hold: fixed fast-forward")
                            : L10n.text("Hold: fixed fast-forward")
                    }
                } else if !television && role == .b { title = ControllerBindings.roleName(role) }
                else { title = roleTitle(role, television: television) }
                lines.append(key(role) + "  /  " + title)
            }
            let modifier: Button = television ? .options : .leftTrigger
            func chord(_ button: Button, _ title: String) {
                guard !device.unavailable.contains(modifier), !device.unavailable.contains(button) else { return }
                lines.append(key(modifier) + " + " + key(button) + "  /  " + title)
            }
            if !readOnly {
                chord(.a, L10n.text("Repeat last assignment"))
                chord(.y, L10n.text("Level hints"))
                chord(.menu, L10n.text("Retry"))
            }
            if rewind { chord(.leftShoulder, L10n.text("Step back")) }
            chord(.rightShoulder, L10n.text("Step forward"))
            if settings.variableSpeedEnabled {
                chord(.left, L10n.text("Decrease speed"))
                chord(.right, L10n.text("Increase speed"))
            }
            chord(.up, television ? L10n.text("Previous unassigned lemming") : L10n.text("Entrance"))
            chord(.down, television ? L10n.text("Next unassigned lemming") : L10n.text("Goal"))
            chord(.x, L10n.text("Reset speed"))
            if television || rewind { chord(.b, television ? L10n.text("Focus last assignment") : L10n.text("Rewind")) }
            chord(.leftStick, L10n.text("DJ shuffle"))
            chord(.rightStick, television ? L10n.text("Settings") : L10n.text("Focus last assignment"))
            if !television { chord(.options, L10n.text("Settings")) }
            if device.hasTouchpad {
                lines.append(L10n.text("DualSense touchpad click: Next tune"))
                lines.append(L10n.text("DualSense touchpad swipe: step back / forward"))
            }
        }
        lines.append(L10n.text("Menus always use standard controls: D-pad selects, \(name(.a)) confirms, \(name(.b)) returns."))
        return lines
    }

    public static func buttonTitle(_ button: ControllerBindings.Button, television: Bool = false) -> String {
        if television {
            switch button {
            case .a: return L10n.text("Cross / A")
            case .b: return L10n.text("Circle / B")
            case .x: return L10n.text("Square / X")
            case .y: return L10n.text("Triangle / Y")
            case .leftShoulder: return L10n.text("L1 / LB")
            case .rightShoulder: return L10n.text("R1 / RB")
            case .leftTrigger: return L10n.text("L2 / LT")
            case .rightTrigger: return L10n.text("R2 / RT")
            case .menu: return L10n.text("Options / Menu")
            case .options: return L10n.text("Create / View")
            default: break
            }
        }
        return switch button {
        case .a, .b, .x, .y: button.rawValue.uppercased()
        case .leftShoulder: "LB"
        case .rightShoulder: "RB"
        case .leftTrigger: "LT"
        case .rightTrigger: "RT"
        case .up: L10n.text("Up")
        case .down: L10n.text("Down")
        case .left: L10n.text("Left")
        case .right: L10n.text("Right")
        case .menu: L10n.text("Menu")
        case .options: L10n.text("Options")
        case .leftStick: "L3"
        case .rightStick: "R3"
        }
    }
    private static func roleTitle(_ button: ControllerBindings.Button, television: Bool = false) -> String {
        if television && button == .leftTrigger { return L10n.text("Rewind") }
        if television && button == .rightTrigger { return L10n.text("Fast-forward") }
        if television && button == .options { return L10n.text("Help / extra actions") }
        if television && button == .b { return L10n.text("Pause / play") }
        if television && button == .x { return L10n.text("Reset speed") }
        if television && button == .y { return L10n.text("End run / undo") }
        if television && button == .left { return L10n.text("Minimum release rate") }
        if television && button == .right { return L10n.text("Maximum release rate") }
        if television && button == .menu { return L10n.text("Menu") }
        return switch button {
        case .a: L10n.text("Assign")
        case .b: L10n.text("Pause / play")
        case .x: L10n.text("Reset speed")
        case .y: L10n.text("End run / undo")
        case .leftShoulder: L10n.text("Previous skill")
        case .rightShoulder: L10n.text("Next skill")
        case .leftTrigger: L10n.text("Extra actions")
        case .rightTrigger: L10n.text("Fast-forward")
        case .up: L10n.text("Increase release rate")
        case .down: L10n.text("Decrease release rate")
        case .left: L10n.text("Previous unassigned")
        case .right: L10n.text("Next unassigned")
        case .menu: L10n.text("Menu")
        case .options: L10n.text("Controls help")
        case .leftStick: L10n.text("Entrance")
        case .rightStick: L10n.text("Goal")
        }
    }
}
