#if os(iOS) || os(tvOS) || os(visionOS)
import AVFAudio
import LemmingsAudio
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

@MainActor protocol MobileLoadingIntroPlayback: AnyObject, Sendable {
    var onEvent: (@MainActor (MobileAudioSessionController.Event) -> Void)? { get set }
    func resume(completion: @escaping @MainActor (Bool) -> Void)
    func suspend()
    func play(volume: Double) -> Bool
    func setVolume(_ volume: Double)
    func stop()
}

@MainActor private final class MobileLoadingIntroAudio: MobileLoadingIntroPlayback {
    private let audio = MobileAudioSessionController()
    private var music: GameLoadingIntroMusic?
    var onEvent: (@MainActor (MobileAudioSessionController.Event) -> Void)?

    init() {
        audio.onEvent = { [weak self] event in self?.onEvent?(event) }
    }

    func resume(completion: @escaping @MainActor (Bool) -> Void) { audio.resume(completion: completion) }
    func suspend() { audio.suspend() }

    func play(volume: Double) -> Bool {
        if let music { return music.play(volume: volume) }
        let music = GameLoadingIntroMusic()
        guard music.play(volume: volume) else { return false }
        self.music = music
        return true
    }

    func setVolume(_ volume: Double) { music?.setVolume(volume) }
    func stop() { music?.stop(); music = nil }
}

@MainActor final class MobileLoadingIntro {
    @MainActor private final class Request {
        weak var host: UIView?
        weak var foreground: UIView?
        let title: String
        let message: String
        let hasForeground: Bool
        let honoursStaticHomeScreen: Bool
        let settings: @MainActor () -> MobileSettings
        let isVisible: @MainActor () -> Bool
        let isLoading: @MainActor () -> Bool
        let musicChanged: (@MainActor () -> Void)?
        let presentationChanged: (@MainActor (Bool) -> Void)?

        init(host: UIView, foreground: UIView?, configuration: LemmingsMobileConfiguration, message: String,
             honoursStaticHomeScreen: Bool, settings: @escaping @MainActor () -> MobileSettings,
             isVisible: @escaping @MainActor () -> Bool, isLoading: @escaping @MainActor () -> Bool,
             musicChanged: (@MainActor () -> Void)?, presentationChanged: (@MainActor (Bool) -> Void)?) {
            self.host = host
            self.foreground = foreground
            hasForeground = foreground != nil
            title = foreground != nil ? "" : (configuration == .ultimateLemmix ? "Ultimate Lemmix" : "Ultimate Lemmings")
            self.message = message
            self.honoursStaticHomeScreen = honoursStaticHomeScreen
            self.settings = settings
            self.isVisible = isVisible
            self.isLoading = isLoading
            self.musicChanged = musicChanged
            self.presentationChanged = presentationChanged
        }
    }

    private let isForeground: @MainActor (UIView) -> Bool
    private let playbackAllowed: @MainActor () -> Bool
    private let isAudioMuted: @MainActor () -> Bool
    private let suppressMenuMusic: @MainActor () -> Void
    private let makePlayback: @MainActor () -> any MobileLoadingIntroPlayback
    private let observers = MobileNotificationObserverBag()
    private var request: Request?
    private var pending: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var overlay: MobileLoadingIntroView?
    private var playback: (any MobileLoadingIntroPlayback)?
    private var audioGeneration = UUID()
    private var audioClaimed = false
    private var presentationReady = false
    private var suspended = false
    private var interrupted = false
    private var outputRouteLost = false
    private var refreshing = false
    private(set) var ownsMusic = false
    private(set) var isPlayingMusic = false
    var isPresented: Bool { overlay != nil }

    init(isForeground: @escaping @MainActor (UIView) -> Bool = {
             $0.window?.windowScene?.activationState == .foregroundActive
         }, playbackAllowed: @escaping @MainActor () -> Bool = {
             !MobileMusic.shared.startupAuthenticationPending && MobileAudioSessionWorkQueue.shared.playbackAllowed
         }, isAudioMuted: @escaping @MainActor () -> Bool = {
             ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] == "muted"
         }, suppressMenuMusic: @escaping @MainActor () -> Void = {
             MobileMusic.shared.setMenu(visible: false, active: true)
         }, makePlayback: @escaping @MainActor () -> any MobileLoadingIntroPlayback = { MobileLoadingIntroAudio() }) {
        self.isForeground = isForeground
        self.playbackAllowed = playbackAllowed
        self.isAudioMuted = isAudioMuted
        self.suppressMenuMusic = suppressMenuMusic
        self.makePlayback = makePlayback
        let centre = NotificationCenter.default
        for name in [UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification,
                     UIScene.didDisconnectNotification, UIScene.didActivateNotification] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let scene = notification.object as? UIWindowScene
                MainActor.assumeIsolated {
                    guard let self, let scene, scene === self.request?.host?.window?.windowScene else { return }
                    if name == UIScene.didActivateNotification { self.refresh() }
                    else { self.park() }
                }
            })
        }
        for name in [UIApplication.didBecomeActiveNotification, UserDefaults.didChangeNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification, GameResources.changed,
                     .AVAudioEngineConfigurationChange] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh(recoverAudio: name == .AVAudioEngineConfigurationChange || name == UIApplication.didBecomeActiveNotification)
                }
            })
        }
        observers.append(centre.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                guard let self, let raw, AVAudioSession.RouteChangeReason(rawValue: raw) == .newDeviceAvailable else { return }
                self.outputRouteLost = false
                self.refresh(recoverAudio: true)
            }
        })
    }

    func start(in host: UIView, configuration: LemmingsMobileConfiguration, message: String,
               behind foreground: UIView? = nil, startedAt: DispatchTime = .now(), immediate: Bool = false,
               honoursStaticHomeScreen: Bool = false,
               settings: @escaping @MainActor () -> MobileSettings,
               musicChanged: (@MainActor () -> Void)? = nil, presentationChanged: (@MainActor (Bool) -> Void)? = nil,
               isVisible: @escaping @MainActor () -> Bool = { true }, isLoading: @escaping @MainActor () -> Bool) {
        stop()
        let request = Request(host: host, foreground: foreground, configuration: configuration, message: message,
            honoursStaticHomeScreen: honoursStaticHomeScreen, settings: settings, isVisible: isVisible, isLoading: isLoading,
            musicChanged: musicChanged, presentationChanged: presentationChanged)
        self.request = request
        if immediate {
            presentationReady = true
            refresh()
            return
        }
        pending = Task { [weak self, weak request] in
            do { try await GameLoadingIntroArt.waitForPresentation(since: startedAt) }
            catch { return }
            guard let self, let request, self.request === request, !Task.isCancelled else { return }
            self.pending = nil
            self.presentationReady = true
            self.refresh()
        }
    }

    func refresh(recoverAudio: Bool = false) {
        guard !refreshing, let request else { return }
        refreshing = true
        defer { refreshing = false }
        guard request.isLoading(), let host = request.host else { stop(); return }
        guard presentationReady else { return }
        guard !suspended, request.isVisible(), isForeground(host) else { park(); return }
        let settings = request.settings()
        if overlay == nil {
            let view = MobileLoadingIntroView(title: request.title, message: request.message, backdrop: request.hasForeground)
            view.frame = host.bounds
            if request.hasForeground {
                guard let foreground = request.foreground, foreground.superview === host else { stop(); return }
                host.insertSubview(view, belowSubview: foreground)
            } else {
                host.addSubview(view)
            }
            overlay = view
            request.presentationChanged?(true)
            guard self.request === request else { return }
            host.setNeedsLayout()
        }
        overlay?.update(active: true,
            reduceMotion: settings.classic.reduceMotion || (request.honoursStaticHomeScreen && settings.classic.staticHomeScreen),
            reduceFlashes: settings.classic.reduceFlashes)
        let volume = Self.musicVolume(settings)
        guard volume > 0, !isAudioMuted() else {
            retry?.cancel(); retry = nil
            stopPlayback(releaseOwnership: true)
            return
        }
        guard playbackAllowed(), !interrupted, !outputRouteLost else {
            stopPlayback(releaseOwnership: false)
            return
        }
        if isPlayingMusic {
            if recoverAudio {
                if playback?.play(volume: volume) != true { retryPlayback() }
            } else {
                playback?.setVolume(volume)
            }
            return
        }
        guard !audioClaimed, retry == nil else { return }
        startMusic(request: request)
    }

    func suspend() { suspended = true; park() }
    func resume() { suspended = false; refresh() }

    func stop(restoreMenuMusic: Bool = true) {
        let previous = request
        request = nil
        pending?.cancel(); pending = nil
        retry?.cancel(); retry = nil
        presentationReady = false
        suspended = false
        interrupted = false
        outputRouteLost = false
        let ownedMusic = ownsMusic
        stopPlayback(releaseOwnership: true, notify: false)
        playback = nil
        let host = overlay?.superview
        let wasPresented = overlay != nil
        overlay?.removeFromSuperview()
        overlay = nil
        if wasPresented { previous?.presentationChanged?(false) }
        host?.setNeedsLayout()
        if ownedMusic, restoreMenuMusic { previous?.musicChanged?() }
    }

    private static func musicVolume(_ settings: MobileSettings) -> Double {
        guard settings.musicEnabled, settings.classic.menuMusic, settings.classic.music != .silent,
              settings.classic.musicVolume.isFinite else { return 0 }
        return min(1, max(0, settings.classic.musicVolume))
    }

    private func park() {
        retry?.cancel(); retry = nil
        overlay?.update(active: false)
        stopPlayback(releaseOwnership: false)
    }

    private func startMusic(request: Request) {
        if playback == nil {
            let playback = makePlayback()
            playback.onEvent = { [weak self] event in
                guard let self else { return }
                switch event {
                case .interruptionBegan:
                    self.interrupted = true
                    self.stopPlayback(releaseOwnership: false)
                case .interruptionEnded:
                    self.interrupted = false
                    self.refresh()
                case .outputRouteLost:
                    self.outputRouteLost = true
                    self.stopPlayback(releaseOwnership: false)
                }
            }
            self.playback = playback
        }
        guard let playback else { return }
        let generation = UUID()
        audioGeneration = generation
        audioClaimed = true
        ownsMusic = true
        suppressMenuMusic()
        request.musicChanged?()
        guard self.request === request, audioGeneration == generation else { return }
        playback.resume { [weak self, weak request] ready in
            guard let self, let request, self.request === request, self.audioGeneration == generation else { return }
            guard request.isLoading() else { self.stop(); return }
            guard ready else { self.retryPlayback(); return }
            guard let host = request.host, !self.suspended, request.isVisible(), self.isForeground(host),
                  self.playbackAllowed(), !self.interrupted, !self.outputRouteLost else {
                self.stopPlayback(releaseOwnership: false)
                return
            }
            let volume = Self.musicVolume(request.settings())
            guard volume > 0, !self.isAudioMuted() else { self.stopPlayback(releaseOwnership: true); return }
            guard playback.play(volume: volume) else { self.retryPlayback(); return }
            self.isPlayingMusic = true
        }
    }

    private func retryPlayback() {
        guard let request else { return }
        retry = Task { [weak self, weak request] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, let request, self.request === request, !Task.isCancelled else { return }
            self.retry = nil
            self.refresh()
        }
        stopPlayback(releaseOwnership: true)
    }

    private func stopPlayback(releaseOwnership: Bool, notify: Bool = true) {
        audioGeneration = UUID()
        playback?.stop()
        isPlayingMusic = false
        if audioClaimed { playback?.suspend(); audioClaimed = false }
        if releaseOwnership, ownsMusic {
            ownsMusic = false
            if notify { request?.musicChanged?() }
        }
    }

    deinit {
        pending?.cancel()
        retry?.cancel()
        let playback = playback
        let overlay = overlay
        Task { @MainActor in
            playback?.stop()
            playback?.suspend()
            overlay?.removeFromSuperview()
        }
    }
}

@MainActor private final class MobileLoadingIntroView: UIView {
    private let title: String
    private let message: String
    private let backdrop: Bool
    private let start = CACurrentMediaTime()
    private var active = false
    private var reduceMotion = false
    private var reduceFlashes = false
    nonisolated(unsafe) private var displayLink: CADisplayLink?

    init(title: String, message: String, backdrop: Bool) {
        self.title = title
        self.message = message
        self.backdrop = backdrop
        super.init(frame: .zero)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentMode = .redraw
        contentScaleFactor = 1
        backgroundColor = .black
        isUserInteractionEnabled = false
        accessibilityElementsHidden = backdrop
        isAccessibilityElement = !backdrop && !message.isEmpty
        accessibilityLabel = message
        accessibilityIdentifier = "loading.cracktro.backdrop"
    }

    required init?(coder: NSCoder) { nil }

    func update(active: Bool, reduceMotion: Bool? = nil, reduceFlashes: Bool? = nil) {
        self.active = active
        if let reduceMotion { self.reduceMotion = reduceMotion }
        if let reduceFlashes { self.reduceFlashes = reduceFlashes }
        isHidden = !active
        updateDisplayLink()
        if active { setNeedsDisplay() }
    }

    private func updateDisplayLink() {
        let animate = active && window != nil && !reduceMotion && !reduceFlashes && !UIAccessibility.isReduceMotionEnabled
        guard animate else { displayLink?.invalidate(); displayLink = nil; return }
        guard displayLink == nil else { return }
        let target = MobileDisplayLinkTarget { [weak self] _ in self?.setNeedsDisplay() }
        let link = CADisplayLink(target: target, selector: #selector(MobileDisplayLinkTarget.frame(_:)))
        link.preferredFramesPerSecond = 15
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    override func didMoveToWindow() { super.didMoveToWindow(); updateDisplayLink() }
    deinit { displayLink?.invalidate() }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let elapsed = GameLoadingIntroArt.frameElapsed(CACurrentMediaTime() - start,
            reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled, reduceFlashes: reduceFlashes)
        if backdrop { GameLoadingIntroArt.drawBackdrop(in: bounds, elapsed: elapsed, context: context) }
        else {
            GameLoadingIntroArt.draw(in: bounds, title: title, message: message, elapsed: elapsed,
                context: context, fillsFrame: message.isEmpty)
        }
    }
}
#endif
