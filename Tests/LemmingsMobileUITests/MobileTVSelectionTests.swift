#if os(tvOS)
import Testing
import UIKit
import LemmingsGameArt
@testable import LemmingsMobileUI

@MainActor private final class MenuSelectPress: UIPress {
    override var type: UIPress.PressType { .select }
}

@MainActor struct MobileTVSelectionTests {
    @Test func tvHomeExposesContinueAndShortGames() {
        let home = MobileHomeArt.page(continueAction: .init("resume", "Resume fixture"),
            initials: "", showsAbout: true, television: true)
        #expect(home.rows.map(\.id) == ["resume", "play", "shortGames", "hotSeat", "profile", "worldwide"])
        #expect(home.rows.filter(\.primary).map(\.id) == ["resume"])
        #expect(home.footer.contains { $0.id == "about" && $0.enabled })
    }

    @Test func tvStoreSupportWorksWithoutLoadedPurchases() throws {
        let purchases = MobileSupportPurchases()
        #expect(purchases.homeAction(storeBuild: false) == nil)
        let support = try #require(purchases.homeAction(storeBuild: true))
        #expect(support.id == "support.open")
        #expect(support.enabled)
        let canvas = MobileMenuCanvas(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        canvas.requiresNeutralActivation = true
        var home = MobileHomeArt.page(continueAction: nil, initials: "", showsAbout: true, television: true)
        home.footer.append(support)
        canvas.page = home
        canvas.layoutIfNeeded()
        let homeSupport = try #require(canvas.subviews.compactMap { $0 as? MobileFocusButton }
            .first { $0.accessibilityIdentifier == "menu.support.open" })
        #expect(homeSupport.isEnabled)
        #expect(canvas.subviews.contains { $0.accessibilityIdentifier == "menu.about" })
        var actions: [String] = []
        canvas.onAction = { actions.append($0) }
        homeSupport.pressesBegan([MenuSelectPress()], with: nil)
        homeSupport.sendActions(for: .gameActivation)
        #expect(actions == ["support.open"])

        canvas.page = purchases.page
        canvas.layoutIfNeeded()
        let restore = try #require(canvas.subviews.compactMap { $0 as? MobileFocusButton }
            .first { $0.accessibilityIdentifier == "menu.support.restore" })
        #expect(restore.isEnabled)
        #expect(canvas.preferredFocusEnvironments.first === restore)
        #expect(canvas.page.rows.map(\.id) == ["support.restore"])
        restore.sendActions(for: .gameActivation)
        #expect(actions == ["support.open"])
        restore.pressesBegan([MenuSelectPress()], with: nil)
        restore.sendActions(for: .gameActivation)
        canvas.goBack()
        #expect(actions == ["support.open", "support.restore", "support.back"])
    }

    @Test func firstPlayerKeepsFocusWhenTheWorldwideCountArrives() throws {
        let canvas = MobileMenuCanvas(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        canvas.requiresNeutralActivation = true
        canvas.page = MobileCareerArt.firstPlayer(initials: "", portrait: 0, status: "", busy: false)
        canvas.layoutIfNeeded()
        let buttons = canvas.subviews.compactMap { $0 as? UIButton }
        let name = try #require(buttons.first { $0.accessibilityIdentifier == "menu.nameField" })
        let play = try #require(buttons.first { $0.accessibilityIdentifier == "menu.firstPlay" })
        #expect(play.isEnabled)
        #expect(canvas.preferredFocusEnvironments.first === play)
        canvas.focusAction("nameField")
        canvas.page = MobileCareerArt.firstPlayer(initials: "TV", portrait: 2, status: "", busy: false)
        canvas.layoutIfNeeded()
        #expect(canvas.preferredFocusEnvironments.first === name)
        #expect(play.isEnabled)
        var selected: String?
        canvas.onAction = { selected = $0 }
        play.pressesBegan([MenuSelectPress()], with: nil)
        play.sendActions(for: .gameActivation)
        #expect(selected == "firstPlay")
    }

    @Test func tvFocusPrefersCancelOnConfirmationsAndPrimaryOnOrdinaryMenus() throws {
        let canvas = MobileMenuCanvas(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        canvas.page = GameFrontEnd.Page(title: "Confirm", footer: [
            .init("cancel", "Cancel"), .init("continue", "Continue", primary: true)
        ])
        canvas.layoutIfNeeded()
        let cancel = try #require(canvas.subviews.compactMap { $0 as? UIButton }
            .first { $0.accessibilityIdentifier == "menu.cancel" })
        #expect(canvas.preferredFocusEnvironments.first === cancel)

        canvas.page = GameFrontEnd.Page(title: "Browse", footer: [
            .init("back", "Back"), .init("play", "Play", primary: true)
        ])
        canvas.layoutIfNeeded()
        let play = try #require(canvas.subviews.compactMap { $0 as? UIButton }
            .first { $0.accessibilityIdentifier == "menu.play" })
        #expect(canvas.preferredFocusEnvironments.first === play)
    }

    @Test func nativeSelectActivatesReadyAfterRebuildWithoutProfilePolling() throws {
        let canvas = MobileMenuCanvas(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        canvas.requiresNeutralActivation = true
        let ready = GameFrontEnd.Page(title: "Ready", footer: [.init("ready", "Ready", primary: true)])
        canvas.page = ready
        canvas.layoutIfNeeded()
        var starts = 0
        canvas.onAction = { _ in starts += 1; canvas.page = ready }
        let button = try #require(canvas.subviews.compactMap { $0 as? MobileFocusButton }.first)
        button.sendActions(for: .gameActivation)
        #expect(starts == 0)
        button.pressesBegan([MenuSelectPress()], with: nil)
        button.sendActions(for: .gameActivation)
        #expect(starts == 1)
        // A release delivered to the next Ready page cannot start another turn.
        button.sendActions(for: .gameActivation)
        #expect(starts == 1)
        button.pressesBegan([MenuSelectPress()], with: nil)
        button.sendActions(for: .gameActivation)
        #expect(starts == 2)
        #expect(button.accessibilityActivate())
        #expect(starts == 3)
        button.isEnabled = false
        #expect(!button.accessibilityActivate())
        #expect(starts == 3)
    }

    @Test func nativeSelectAlsoArmsTheSolutionAndGhostTargets() throws {
        let selector = MobileSolutionSwitchView(frame: CGRect(x: 0, y: 0, width: 480, height: 168))
        selector.showsGhost = true; selector.isHidden = false
        selector.layoutIfNeeded()
        var switches = 0, ghosts = 0
        selector.onSelect = { _ in switches += 1; selector.resetActivation() }
        selector.onToggleGhost = { ghosts += 1; selector.resetActivation() }
        let buttons = selector.subviews.compactMap { $0 as? MobileFocusButton }
        #expect(buttons.count == 3)
        for (index, button) in buttons.enumerated() {
            button.sendActions(for: .gameActivation)
            #expect(switches + ghosts == index)
            button.pressesBegan([MenuSelectPress()], with: nil)
            button.sendActions(for: .gameActivation)
        }
        #expect(switches == 2 && ghosts == 1)
    }
}
#endif
