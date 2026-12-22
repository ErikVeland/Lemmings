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
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(18))
            var hasStarted = false
            while !Task.isCancelled {
                let status = player.currentItem?.status
                if player.timeControlStatus == .playing { hasStarted = true }
                if status == .failed || (!hasStarted && clock.now >= deadline && status != .readyToPlay)
                    || (!hasStarted && clock.now >= deadline && player.timeControlStatus == .waitingToPlayAtSpecifiedRate) {
                    self?.stop()
                    onFailure()
                    return
                }
                do { try await clock.sleep(for: .milliseconds(250)) } catch { return }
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
