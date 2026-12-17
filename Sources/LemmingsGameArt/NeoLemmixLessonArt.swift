import Foundation
import LemmingsAppCore
import LemmingsMobileCore
import NxlvKit

public enum NeoLemmixLessonArt {
    public static func controller(_ settings: ClassicSettings, device: MobileControllerEditor.Device,
                                  television: Bool) -> NeoLemmixLesson.Input {
        typealias Button = ControllerBindings.Button
        let mapping = ControllerBindings.effectiveMapping(settings.controllerMappings, unavailable: device.unavailable)
        func name(_ role: Button) -> String {
            let physical = Button.allCases.first { (mapping[$0.rawValue] ?? $0.rawValue) == role.rawValue } ?? role
            return device.names[physical] ?? MobileSettingsArt.buttonTitle(physical, television: television)
        }
        let modifier: Button = television ? .options : .leftTrigger
        return .controller(assign: name(.a), pause: name(.b), nextSkill: name(.rightShoulder),
            speed: name(.rightTrigger), modifier: device.unavailable.contains(modifier) ? "" : name(modifier),
            previousSkill: name(.leftShoulder), restart: name(.menu))
    }

    public static func guidedPage(_ lesson: LevelHintDeck.Stage, textScale: CGFloat = 1,
                                  increasedContrast: Bool = false) -> GameFrontEnd.Page {
        var page = GameFrontEnd.Page(title: L10n.text("First rescue"),
            details: [lesson.title] + lesson.body.components(separatedBy: "\n\n"),
            footer: [.init("0", L10n.text("Play"), primary: true),
                     .init("1", L10n.text("Back to library"), backNavigation: true)])
        page.reading = true
        page.detailHeadings = [0, 2]
        page.actionTextScale = min(2, max(1, textScale))
        page.increasedContrast = increasedContrast
        page.backActionID = "1"
        return page
    }
}
