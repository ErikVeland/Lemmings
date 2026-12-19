#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsMobileCore
import UIKit

extension MobileLibraryViewController {
    func makeLibraryInput() -> MobileInputAdapter {
        let adapter = MobileInputAdapter()
        adapter.settings = { [weak self] in self?.mobileSettings.classic ?? MobileSettings().classic }
        adapter.settingsProfileID = { [weak self] in self?.settingsProfileID ?? MobileProfiles.defaultID }
        #if os(tvOS)
        canvas.requiresNeutralActivation = true
        #endif
        adapter.isMenu = { true }
        adapter.onPlayNextTune = { MobileMusic.shared.playNextTune() }
        adapter.isNextTuneShortcutActive = { [weak self] in
            guard let self else { return false }
            return !self.deskClockBlocksInput && self.game == nil
                && self.view.window?.windowScene?.activationState == .foregroundActive
        }
        adapter.isActive = { [weak self] in
            guard let self else { return false }
            return !self.deskClockBlocksInput && self.game == nil && self.presentedViewController == nil && !self.searchField.isFirstResponder && self.mobileInsights.field?.isFirstResponder != true && self.view.window?.windowScene?.activationState == .foregroundActive
        }
        adapter.onMenuMove = { [weak self] delta in
            guard let self else { return }
            #if os(iOS) || os(visionOS)
            self.deskClockEntry.noteInput()
            #endif
            if self.browserShown {
                let actions = self.globalNavigation.actions
                if let focused = self.globalNavigation.focusedID,
                   let index = actions.firstIndex(where: { $0.id == focused }) {
                    let next = index + delta
                    self.globalNavigation.focusedID = actions.indices.contains(next) ? actions[next].id : nil
                } else if self.selectedIndex == 0, delta < 0 {
                    self.globalNavigation.focusedID = actions.last?.id
                } else { self.selectLevel(max(0, min((self.library?.levels.count ?? 1) - 1, self.selectedIndex + delta))) }
            }
            else { self.canvas.moveFocus(delta) }
        }
        adapter.onMenuActivate = { [weak self] in
            guard let self else { return }
            #if os(tvOS)
            if self.browserShown, let focused = UIFocusSystem(for: self)?.focusedItem as? UIView,
               focused.isDescendant(of: self.browser) || focused.isDescendant(of: self.globalNavigation) {
                _ = focused.accessibilityActivate()
                return
            }
            #endif
            #if os(iOS) || os(visionOS)
            self.deskClockEntry.noteInput()
            #endif
            if let focused = self.globalNavigation.focusedID, self.globalNavigation.actions.contains(where: { $0.id == focused }) {
                self.globalNavigation.activate(focused)
            }
            else if self.browserShown { self.startLevel(self.selectedIndex, checkpoint: nil) }
            else { self.canvas.activateFocused() }
        }
        canvas.onPageChanged = { [weak adapter] in adapter?.reset() }
        adapter.onMenuScroll = { [weak self] delta in
            guard let self else { return }
            #if os(iOS) || os(visionOS)
            self.deskClockEntry.noteInput()
            #endif
            self.canvas.scrollInput(delta: delta)
        }
        adapter.onMenuBack = { [weak self] in
            guard let self else { return }
            #if os(iOS) || os(visionOS)
            self.deskClockEntry.noteInput()
            #endif
            self.goBack()
        }
        return adapter
    }
    @objc func pollLibraryInput(_ link: CADisplayLink) {
        guard !deskClockBlocksInput, game == nil, view.window?.windowScene?.activationState == .foregroundActive else { return }
        libraryInput.poll(context: ObjectIdentifier(canvas), at: link.timestamp)
        advanceHomeBackdrop(at: link.timestamp)
    }
}
#endif
