#if os(iOS) || os(tvOS) || os(visionOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

extension MobileGameViewController {
    /// Draws a separate replay at the current camera position for the share sheet.
    func shareReplayMovie(document: Data, returningTo caller: (() -> Void)? = nil) {
        let back = caller ?? overlayReturnAction()
        // Export runs after gameplay and can wait for encoder capacity.
        let recorder = ReplayMovieRecorder(ticksPerSecond: session.ticksPerSecond,
            admissionTimeout: .milliseconds(500))
        let viewport = playfieldView.gameViewport
        let cancelled = MobileReplayExportCancellation()
        showCustomOverlay(title: L10n.text("Replay movie"), details: [], actions: [(L10n.text("CANCEL"), {
            cancelled.cancelled = true
            recorder.discard()
            back()
        })])
        let request = replayExportRequestID
        Task { @MainActor [weak self] in
            guard let self else { recorder.discard(); return }
            do {
                guard let replay = try self.session.makeReplaySession(document: document) else {
                    throw MobileSessionError.unsupportedControl
                }
                let settings = MobileSettings.current(from: .standard)
                if ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted",
                   settings.musicEnabled, settings.classic.music != .silent {
                    recorder.setMusic(url: MobileMusic.shared.currentTrackURL, gain: Float(settings.classic.musicVolume))
                }
                let movieEffects = await effects.movieEffects()
                let expected = replay.replayEndTick
                repeat {
                    guard !cancelled.cancelled, self.replayExportRequestID == request else { recorder.discard(); return }
                    let frame = try replay.render(highlight: nil)
                    guard let bitmap = MobileBitmapRenderer.image(frame),
                          let image = Self.movieFrame(bitmap, viewport: viewport, renderScale: replay.renderScale, level: self.summary) else {
                        throw MobileSessionError.invalidFrame
                    }
                    movieEffects.record(session: replay, viewport: viewport, into: recorder)
                    recorder.append(image)
                    guard recorder.isAcceptingFrames else { break }
                    if replay.snapshot.isComplete || expected.map({ replay.snapshot.tick >= $0 }) == true { break }
                    replay.tick()
                    await Task.yield()
                } while !cancelled.cancelled
                guard !cancelled.cancelled, self.replayExportRequestID == request else { recorder.discard(); return }
                recorder.finish { [weak self] result in
                    guard let self, !cancelled.cancelled, self.replayExportRequestID == request else { return }
                    switch result {
                    case let .success(url):
                        #if os(tvOS)
                        MobileTVFileTransfer.exportFile(url, from: self) {
                            try? FileManager.default.removeItem(at: url)
                            back()
                        }
                        #else
                        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                        sheet.popoverPresentationController?.sourceView = self.view
                        sheet.popoverPresentationController?.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1, height: 1)
                        sheet.completionWithItemsHandler = { _, _, _, _ in
                            back()
                        }
                        self.present(sheet, animated: true)
                        #endif
                    case let .failure(error):
                        self.showCustomOverlay(title: error.localizedDescription, details: [], actions: [
                            (L10n.text("TRY AGAIN"), { [weak self] in self?.shareReplayMovie(document: document, returningTo: back) }),
                            (L10n.text("BACK"), back),
                            (L10n.text("LIBRARY"), { [weak self] in self?.leaveToLibrary() }),
                        ])
                    }
                }
            } catch {
                recorder.discard()
                guard !cancelled.cancelled, self.replayExportRequestID == request else { recorder.discard(); return }
                self.showCustomOverlay(title: error.localizedDescription, details: [], actions: [
                    (L10n.text("TRY AGAIN"), { [weak self] in self?.shareReplayMovie(document: document, returningTo: back) }),
                    (L10n.text("BACK"), back),
                ])
            }
        }
    }

    private static func movieFrame(_ image: CGImage, viewport: MobileViewport, renderScale: Double, level: MobileLevelSummary) -> CGImage? {
        let visible = viewport.visibleLevelRect
        let source = CGRect(x: visible.x * renderScale, y: visible.y * renderScale, width: visible.width * renderScale, height: visible.height * renderScale)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !source.isEmpty, let crop = image.cropping(to: source) else { return nil }
        let width = 960
        let height = max(2, Int(Double(width) * source.height / source.width / viewport.pixelAspect) / 2 * 2)
        let titleSize = MobileReplayTitleArt.size(level: level, width: CGFloat(width))
        let movieHeight = height + Int(titleSize.height)
        guard let context = CGContext(data: nil, width: width, height: movieHeight, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(movieHeight))
        context.scaleBy(x: 1, y: -1)
        MobileReplayTitleArt.draw(level: level, in: CGRect(origin: .zero, size: titleSize),
            typography: MobileGameArt.typography, context: context)
        return context.makeImage()
    }
}

@MainActor private final class MobileReplayExportCancellation {
    var cancelled = false
}
#endif
