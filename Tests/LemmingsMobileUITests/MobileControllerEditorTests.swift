import Foundation
import Testing
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsTVCore
import NxlvKit

struct MobileControllerEditorTests {
    typealias Button = ControllerBindings.Button

    @Test func selectingTheFinalRoleChangesOnlyTwoControlsAndRestoreReversesIt() {
        #expect(Button.allCases.count == 16)
        for physical in Button.allCases {
            for role in Button.allCases where role != physical {
                var editor = MobileControllerEditor()
                #expect(editor.handle("mapping." + physical.rawValue) == true)
                #expect(editor.handle("role." + role.rawValue) == true)
                #expect(editor.mapping.isEmpty)
                #expect(editor.displaced == role)
                #expect(editor.focus == "navigation.back")
                for television in [false, true] {
                    let preview = MobileSettingsArt.controllerMappings(editor: editor, television: television)
                    #expect(preview.details.count == 2)
                    #expect(preview.backAction?.id == "mappingCancel")
                    #expect(preview.footer.filter(\.primary).map(\.id) == ["mappingApply"])
                }
                #expect(editor.handle("mappingApply") == true)
                #expect(editor.mapping == [physical.rawValue: role.rawValue, role.rawValue: physical.rawValue])
                #expect(editor.handle("mappingApply") == false)
                #expect(editor.handle("mappingUndo") == true)
                #expect(editor.mapping.isEmpty)
                #expect(editor.handle("mappingUndo") == false)
            }
        }
    }

    @Test func cancelPreviewAndPersistOnlyTheFinalExchange() throws {
        let suite = "MobileControllerEditorTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = MobileSettings()
        var editor = MobileControllerEditor(player: "ANN")
        #expect(editor.handle("mapping.a") == true)
        #expect(editor.handle("role.b") == true)
        #expect(editor.handle("mappingCancel") == true)
        #expect(editor.focus == "role.b")
        #expect(editor.handle("role.x") == true)
        #expect(editor.mapping.isEmpty)
        #expect(editor.handle("mappingApply") == true)
        #expect(editor.assigned(to: .b) == .b)
        #expect(editor.assigned(to: .x) == .a)
        #expect(editor.assigned(to: .a) == .x)
        settings.classic.controllerMappings = editor.mapping
        settings.save(to: defaults, profileID: "ANN")
        #expect(MobileSettings.load(from: defaults, profileID: "ANN").classic.controllerMappings == editor.mapping)
        #expect(MobileSettings.load(from: defaults, profileID: "BOB").classic.controllerMappings.isEmpty)
        #expect(editor.handle("mappingReset") == true)
        #expect(editor.mapping.isEmpty)
        #expect(editor.handle("mappingUndo") == true)
        #expect(editor.mapping == settings.classic.controllerMappings)
        #expect(editor.handle("mapping.x") == true)
        #expect(editor.handle("role.a") == true)
        #expect(editor.physical == nil)
        #expect(editor.mapping == settings.classic.controllerMappings)
    }

    @Test func connectedControllerLabelsMatchGameplayAndMenuCommands() throws {
        let device = MobileControllerEditor.Device(names: [.a: "Cross", .b: "Circle", .x: "Square",
            .options: "Create", .leftTrigger: "L2"], hasTouchpad: true)
        for tv in [false, true] {
            var settings = ClassicSettings()
            settings.controllerEnabled = true
            var editor = MobileControllerEditor(device: device)
            #expect(editor.handle("mapping.a") == true)
            let roles = MobileSettingsArt.controllerMappings(editor: editor, television: tv)
            #expect(roles.rows.count == 16)
            #expect(roles.rows.filter(\.selected).map(\.id) == ["role.a"])
            #expect(editor.handle("role.x") == true)
            let preview = MobileSettingsArt.controllerMappings(editor: editor, television: tv)
            #expect(preview.details == ["Cross  /  " + L10n.text("Reset speed"), "Square  /  " + L10n.text("Assign")])
            #expect(editor.handle("mappingApply") == true)
            let modifier: Button = tv ? .options : .leftTrigger
            #expect(editor.handle("mapping.y") == true)
            #expect(editor.handle("role." + modifier.rawValue) == true)
            #expect(editor.handle("mappingApply") == true)
            settings.controllerMappings = editor.mapping
            let lines = MobileSettingsArt.controllerHelp(settings, device: device, television: tv,
                rewind: true, hasRate: true, readOnly: false)
            for line in preview.details { #expect(lines.contains(line)) }
            let key = MobileSettingsArt.buttonTitle(.y, television: tv)
            #expect(lines.contains(key + " + Square  /  " + L10n.text("Repeat last assignment")))
            #expect(lines.last?.contains("Cross") == true && lines.last?.contains("Circle") == true)
            #expect(lines.contains(L10n.text("DualSense touchpad click: Next tune")))
            let pressed = ControllerBindings.remap([.y, .x], using: editor.mapping)
            var mobile = ControllerBindings()
            var television = TVControllerBindings()
            _ = television.update(pressed: [])
            _ = mobile.update(pressed: [])
            let result = tv ? television.update(pressed: pressed) : mobile.update(pressed: pressed)
            #expect(result == [.repeatAssignment])
            _ = mobile.update(pressed: [], inMenu: true)
            #expect(mobile.update(pressed: [.a], inMenu: true) == [.assign])
            let replay = MobileSettingsArt.controllerHelp(settings, device: device, television: tv,
                rewind: false, hasRate: false, readOnly: true)
            #expect(!replay.contains("Square  /  " + L10n.text("Assign")))
            #expect(!replay.contains(key + " + Square  /  " + L10n.text("Repeat last assignment")))
        }
        #expect(TVControllerBindings.remoteHelp.count == 1)
    }

    @Test func reconnectRestoresTheSavedLayoutAndRejectsStalePreviews() {
        let saved = ControllerBindings.swapping([:], physical: .a, role: .leftStick)
        let simple = MobileControllerEditor.Device(names: [.a: "A"], unavailable: [.leftStick, .rightStick, .options])
        var editor = MobileControllerEditor(mapping: saved, player: "ANN")
        #expect(editor.handle("mapping.a") == true)
        #expect(editor.handle("role.x") == true)
        editor.refresh(mapping: saved, player: "ANN", device: simple)
        #expect(editor.handle("mappingApply") == false)
        #expect(editor.mapping == saved)
        #expect(editor.effective.isEmpty)
        #expect(editor.handle("mapping.leftStick") == false)
        #expect(ControllerBindings.remap([.a], using: saved, unavailable: simple.unavailable) == [.a])
        let rows = MobileSettingsArt.controllerMappings(editor: editor).rows
        #expect(rows.filter { !$0.enabled }.count == 3)
        #expect(editor.handle("mapping.a") == true)
        #expect(editor.handle("role.options") == false)
        #expect(editor.handle("role.x") == true)
        #expect(editor.handle("mappingApply") == true)
        #expect(editor.assigned(to: .a) == .x)
        #expect(editor.assigned(to: .x) == .a)
        #expect(editor.handle("mappingUndo") == true)
        editor.refresh(mapping: saved, player: "ANN", device: .init(names: [.a: "Cross"], hasTouchpad: true))
        #expect(editor.assigned(to: .a) == .leftStick)
        #expect(editor.assigned(to: .leftStick) == .a)
        #expect(editor.handle("mappingReset") == true)
        editor.refresh(mapping: [:], player: "BOB", device: simple)
        #expect(editor.handle("mappingUndo") == false)
    }
}
