#if os(iOS) || os(tvOS)
import AVFAudio
import Foundation
import LemmingsMobileCore
import Testing
import UIKit
@testable import LemmingsMobileUI

@MainActor private final class LoadingIntroPlaybackFixture: MobileLoadingIntroPlayback {
    var onEvent: (@MainActor (MobileAudioSessionController.Event) -> Void)?
    var events: [String] = []
    var completions: [@MainActor (Bool) -> Void] = []
    var volumes: [Double] = []
    var playSucceeds = true
    var plays = 0

    func resume(completion: @escaping @MainActor (Bool) -> Void) {
        events.append("audio.resume")
        completions.append(completion)
    }

    func suspend() { events.append("audio.suspend") }

    func play(volume: Double) -> Bool {
        events.append("mod.play")
        volumes.append(volume)
        plays += 1
        return playSucceeds
    }

    func setVolume(_ volume: Double) { volumes.append(volume) }
    func stop() { events.append("mod.stop") }
}

@MainActor private final class LoadingIntroFixture {
    let host = UIView(frame: CGRect(x: 0, y: 0, width: 640, height: 360))
    let foreground = UIButton(frame: CGRect(x: 20, y: 20, width: 180, height: 80))
    let playback = LoadingIntroPlaybackFixture()
    var settings = MobileSettings()
    var active = true
    var allowed = true
    var muted = false
    var visible = true
    var loading = true
    var presentationChanges: [Bool] = []
    lazy var intro = MobileLoadingIntro(isForeground: { [weak self] _ in self?.active == true },
        playbackAllowed: { [weak self] in self?.allowed == true },
        isAudioMuted: { [weak self] in self?.muted != false },
        suppressMenuMusic: { [weak self] in self?.playback.events.append("menu.stop") },
        makePlayback: { [weak self] in self?.playback ?? LoadingIntroPlaybackFixture() })

    init() {
        foreground.accessibilityIdentifier = "cancel"
        host.addSubview(foreground)
    }

    func start(startedAt: DispatchTime = DispatchTime(uptimeNanoseconds: 1)) async {
        intro.start(in: host, configuration: .preservation, message: "", behind: foreground, startedAt: startedAt,
            settings: { [weak self] in self?.settings ?? MobileSettings() },
            musicChanged: { [weak self] in
                guard let self, !self.intro.ownsMusic else { return }
                self.playback.events.append("menu.restore")
            }, presentationChanged: { [weak self] in self?.presentationChanges.append($0) },
            isVisible: { [weak self] in self?.visible == true },
            isLoading: { [weak self] in self?.loading == true })
        for _ in 0..<20 { await Task.yield() }
    }
}

@Suite(.serialized)
@MainActor struct MobileLoadingIntroTests {
    @Test func manualIntroStartsImmediatelyAndReleasesTheMenu() {
        let fixture = LoadingIntroFixture()
        fixture.settings.classic.reduceMotion = true
        fixture.intro.start(in: fixture.host, configuration: .ultimateLemmix, message: "", immediate: true,
            settings: { fixture.settings }, musicChanged: {
                fixture.playback.events.append(fixture.intro.ownsMusic ? "menu.pause" : "menu.restore")
            },
            isLoading: { true })
        #expect(fixture.intro.isPresented)
        #expect(fixture.intro.ownsMusic)
        #expect(fixture.playback.events.contains("menu.pause"))
        #expect(!fixture.playback.events.contains("menu.restore"))
        #expect(fixture.host.subviews.last?.isUserInteractionEnabled == false)
        fixture.intro.stop()
        #expect(!fixture.intro.isPresented)
        #expect(!fixture.intro.ownsMusic)
        #expect(fixture.host.subviews == [fixture.foreground])
        #expect(fixture.playback.events.last == "menu.restore")
    }

    @Test func fastLoadsAndCancelledRequestsNeverStartTheIntro() async {
        let fixture = LoadingIntroFixture()
        await fixture.start(startedAt: .now())
        #expect(!fixture.intro.isPresented)
        #expect(fixture.playback.completions.isEmpty)
        fixture.loading = false
        fixture.intro.refresh()
        for _ in 0..<20 { await Task.yield() }
        #expect(!fixture.intro.isPresented)
        #expect(!fixture.intro.ownsMusic)
        #expect(fixture.playback.completions.isEmpty)
        #expect(fixture.presentationChanges.isEmpty)
    }

    @Test func delayedBackdropKeepsTheExistingInputAndAccessibilityTargets() async throws {
        let fixture = LoadingIntroFixture()
        fixture.settings.classic.reduceFlashes = true
        await fixture.start()
        defer { fixture.intro.stop() }
        let backdrop = try #require(fixture.host.subviews.first { $0.accessibilityIdentifier == "loading.cracktro.backdrop" })
        #expect(backdrop.frame == fixture.host.bounds)
        #expect(!backdrop.isUserInteractionEnabled)
        #expect(backdrop.accessibilityElementsHidden)
        #expect(!backdrop.accessibilityViewIsModal)
        #expect(fixture.host.subviews.last === fixture.foreground)
        #expect(fixture.host.hitTest(CGPoint(x: 30, y: 30), with: nil) === fixture.foreground)
        #expect(fixture.presentationChanges == [true])
        fixture.intro.stop()
        #expect(fixture.host.subviews == [fixture.foreground])
        #expect(fixture.presentationChanges == [true, false])
    }

    @Test func introReservesMusicBeforeActivationAndRetiresItBeforeMenuRestoration() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        #expect(fixture.intro.isPresented)
        #expect(fixture.intro.ownsMusic)
        #expect(!fixture.intro.isPlayingMusic)
        #expect(fixture.playback.events == ["menu.stop", "audio.resume"])
        let activation = try #require(fixture.playback.completions.first)
        activation(true)
        #expect(fixture.intro.isPlayingMusic)
        #expect(fixture.playback.plays == 1)
        fixture.intro.stop()
        #expect(!fixture.intro.isPresented)
        #expect(!fixture.intro.ownsMusic)
        #expect(Array(fixture.playback.events.suffix(3)) == ["mod.stop", "audio.suspend", "menu.restore"])
    }

    @Test func aCancelledActivationCannotPlayAfterTheNextScreenOpens() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let activation = try #require(fixture.playback.completions.first)
        fixture.intro.stop(restoreMenuMusic: false)
        activation(true)
        #expect(fixture.playback.plays == 0)
        #expect(!fixture.intro.ownsMusic)
        #expect(!fixture.playback.events.contains("menu.restore"))
    }

    @Test func authenticationAndForegroundReadinessRetryWithoutAnotherDelay() async {
        let fixture = LoadingIntroFixture()
        fixture.active = false
        fixture.allowed = false
        await fixture.start()
        defer { fixture.intro.stop() }
        #expect(!fixture.intro.isPresented)
        fixture.active = true
        fixture.intro.refresh()
        #expect(fixture.intro.isPresented)
        #expect(fixture.playback.completions.isEmpty)
        fixture.allowed = true
        fixture.intro.refresh()
        fixture.intro.refresh()
        #expect(fixture.playback.completions.count == 1)
        #expect(fixture.intro.ownsMusic)
    }

    @Test func suspensionInvalidatesActivationAndForegroundCanResumeTheSameLoad() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let firstActivation = try #require(fixture.playback.completions.first)
        fixture.visible = false
        fixture.intro.suspend()
        firstActivation(true)
        #expect(fixture.playback.plays == 0)
        #expect(!fixture.intro.isPlayingMusic)
        fixture.visible = true
        fixture.intro.resume()
        #expect(fixture.playback.completions.count == 2)
        fixture.playback.completions[1](true)
        #expect(fixture.intro.isPlayingMusic)
        #expect(fixture.presentationChanges == [true])
        fixture.intro.stop()
    }

    @Test func interruptionsKeepMenuOwnershipUntilTheModuleCanResume() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let activation = try #require(fixture.playback.completions.first)
        activation(true)
        fixture.playback.onEvent?(.interruptionBegan)
        #expect(!fixture.intro.isPlayingMusic)
        #expect(fixture.intro.ownsMusic)
        #expect(!fixture.playback.events.contains("menu.restore"))
        fixture.intro.refresh()
        #expect(fixture.playback.completions.count == 1)
        fixture.playback.onEvent?(.interruptionEnded)
        #expect(fixture.playback.completions.count == 2)
        fixture.playback.completions[1](true)
        #expect(fixture.intro.isPlayingMusic)
        fixture.intro.stop()
    }

    @Test func disconnectedOutputStaysSilentUntilAReplacementRouteAppears() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let activation = try #require(fixture.playback.completions.first)
        activation(true)
        fixture.playback.onEvent?(.outputRouteLost)
        fixture.intro.refresh()
        #expect(!fixture.intro.isPlayingMusic)
        #expect(fixture.playback.completions.count == 1)
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue])
        #expect(fixture.playback.completions.count == 2)
        fixture.playback.completions[1](true)
        #expect(fixture.intro.isPlayingMusic)
        fixture.intro.stop()
    }

    @Test func aFailedAudioActivationRetriesWithoutKeepingTheMenuMuted() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let activation = try #require(fixture.playback.completions.first)
        activation(false)
        #expect(!fixture.intro.ownsMusic)
        #expect(fixture.playback.events.contains("menu.restore"))
        try await Task.sleep(for: .milliseconds(1_100))
        #expect(fixture.playback.completions.count == 2)
        fixture.playback.completions[1](true)
        #expect(fixture.intro.isPlayingMusic)
        fixture.intro.stop()
    }

    @Test func engineConfigurationChangesResumeTheExistingPlaybackOwner() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let activation = try #require(fixture.playback.completions.first)
        activation(true)
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: nil)
        #expect(fixture.intro.isPlayingMusic)
        #expect(fixture.intro.ownsMusic)
        #expect(fixture.playback.completions.count == 1)
        #expect(fixture.playback.plays == 2)
        #expect(!fixture.playback.events.contains("menu.restore"))
        fixture.intro.stop()
    }

    @Test func musicPreferencesAndMechanicalTestMuteKeepTheArtworkSilent() async {
        for choice in 0..<5 {
            let fixture = LoadingIntroFixture()
            switch choice {
            case 0: fixture.settings.musicEnabled = false
            case 1: fixture.settings.classic.menuMusic = false
            case 2: fixture.settings.classic.music = .silent
            case 3: fixture.settings.classic.musicVolume = 0
            default: fixture.muted = true
            }
            await fixture.start()
            #expect(fixture.intro.isPresented)
            #expect(!fixture.intro.ownsMusic)
            #expect(fixture.playback.completions.isEmpty)
            fixture.intro.stop()
        }
    }

    @Test func changingVolumeKeepsTheSameModuleAndMutingStopsItImmediately() async throws {
        let fixture = LoadingIntroFixture()
        await fixture.start()
        let activation = try #require(fixture.playback.completions.first)
        activation(true)
        fixture.settings.classic.musicVolume = 0.3
        fixture.intro.refresh()
        #expect(fixture.playback.plays == 1)
        #expect(fixture.playback.volumes.last == 0.3)
        fixture.settings.musicEnabled = false
        fixture.intro.refresh()
        #expect(!fixture.intro.isPlayingMusic)
        #expect(!fixture.intro.ownsMusic)
        #expect(fixture.playback.completions.count == 1)
        fixture.intro.stop()
    }
}
#endif
