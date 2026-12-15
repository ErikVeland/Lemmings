import Foundation
import LemmingsAppCore

@MainActor public final class GameLoadingIntroMusic {
    private var player: ModuleMusicPlayer?

    public init() {}

    @discardableResult public func play(volume: Double) -> Bool {
        guard volume.isFinite, volume > 0, ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" else {
            stop()
            return false
        }
        let gain = min(1, volume) * 0.55
        if let player, player.isRunning {
            player.setVolume(gain)
            do {
                try player.resumeOutput()
                return true
            } catch {
                stop()
            }
        }

        let modules = GameLoadingIntroModules.urls().shuffled()
        guard !modules.isEmpty else { return false }
        let next = ModuleMusicPlayer()
        next.setVolume(gain)
        for url in modules {
            guard next.play(url: url) != nil else { continue }
            do {
                try next.start()
                player = next
                return true
            } catch {
                next.stop()
                return false
            }
        }
        return false
    }

    public func setVolume(_ volume: Double) {
        let gain = volume.isFinite ? min(1, max(0, volume)) * 0.55 : 0
        player?.setVolume(gain)
    }

    public func stop() {
        player?.setMuted(true)
        player?.stop()
        player = nil
    }
}
