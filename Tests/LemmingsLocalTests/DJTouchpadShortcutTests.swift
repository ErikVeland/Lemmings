#if os(macOS)
import Testing
@testable import LemmingsLocal

@MainActor struct DJTouchpadShortcutTests {
    @Test func touchpadClickWorksInMenusAndDoesNotRepeatAcrossTransitions() {
        let keyboard = GameplayKeyboard(window: nil)
        var nextCount = 0
        var shuffleCount = 0
        keyboard.playNextTune = { nextCount += 1 }
        keyboard.djShuffle = { shuffleCount += 1 }
        let input = GameplayController(keyboard: keyboard, pollsAutomatically: false)

        input.processButtons([], at: 0, playing: false)
        input.processTouchpadClick(false)
        input.processTouchpadClick(true)
        input.processTouchpadClick(true)
        #expect(nextCount == 1)
        #expect(shuffleCount == 0)

        input.processButtons([], at: 1, playing: true)
        input.processTouchpadClick(true)
        #expect(nextCount == 1)
        input.processTouchpadClick(false)
        input.processTouchpadClick(true)
        #expect(nextCount == 2)
        #expect(shuffleCount == 0)

        input.disconnect()
        input.processTouchpadClick(true)
        #expect(nextCount == 2)
    }
}
#endif
