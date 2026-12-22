#if canImport(AVFoundation)
import AVFoundation
import Foundation

/// A user-requested remote video session; it never preloads on the About page.
@MainActor public final class AboutShowcasePlayback {
    public let player: AVPlayer
    private var monitor: Task<Void, Never>?

    public init(url: URL) {
        player = AVPlayer(url: url)
        player.isMuted = ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] == "muted"
    }

    public func start(onFailure: @escaping @MainActor () -> Void) {
        guard monitor == nil else { return }
        player.play()
        let player = self.player
        monitor = Task { [weak self] in
            let deadline = ProcessInfo.processInfo.systemUptime + 18
            var hasStarted = false
            while !Task.isCancelled {
                let status = player.currentItem?.status
                if player.timeControlStatus == .playing { hasStarted = true }
                if status == .failed || (!hasStarted && ProcessInfo.processInfo.systemUptime >= deadline && status != .readyToPlay)
                    || (!hasStarted && ProcessInfo.processInfo.systemUptime >= deadline && player.timeControlStatus == .waitingToPlayAtSpecifiedRate) {
                    self?.stop()
                    onFailure()
                    return
                }
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
        }
    }

    public func stop() {
        monitor?.cancel()
        monitor = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    deinit { monitor?.cancel() }
}
#endif
