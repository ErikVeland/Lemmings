import Foundation
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import LemmingsTVCore
import NxlvKit

struct MobileFirstPlay {
    private let defaults: UserDefaults
    private let key = "mobile.firstPlay.sharing.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func profile(_ profiles: MobileProfiles, draft: String, portrait: Int) -> MobileProfiles {
        var saved = profiles
        saved.rename(saved.activeID, to: MobileCareerArt.firstInitials(draft))
        saved.setPortrait(saved.activeID, to: portrait)
        return saved
    }

    func deferSharing() { defaults.set("playing", forKey: key) }
    func recordResult() {
        if defaults.string(forKey: key) == "playing" { defaults.set("result", forKey: key) }
    }
    func offerSharingOnHome(available: Bool, decided: Bool) -> Bool {
        guard defaults.string(forKey: key) == "result" else { return false }
        // Keep the pending choice across a restart until it actually has an answer.
        if decided { defaults.removeObject(forKey: key) }
        return available && !decided
    }
}

#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit

extension MobileLibraryViewController {
    private var mobileBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0 }
    var mobileVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0" }

    static let firstPlayerCompleteKey = "FirstLaunchProfileCompleteV1"

    func beginFirstLaunch() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.firstPlayerCompleteKey) == nil {
            let saved = MobileStorage.standard(profile: "_players").load(MobileProfiles.self, name: "players")
            var returning = saved != nil || defaults.object(forKey: "mobile.effectsChoice.v1") != nil
                || defaults.object(forKey: "mobile.whatsNew.seenBuild") != nil
                || defaults.object(forKey: "mobile.completed.Lemmings") != nil
                || defaults.object(forKey: "mobile.completed.release/lemmings") != nil
            #if os(tvOS)
            returning = returning || TVMobileMigration.hasLegacyPlayer(in: defaults)
            #endif
            defaults.set(returning, forKey: Self.firstPlayerCompleteKey)
        }
        guard !defaults.bool(forKey: Self.firstPlayerCompleteKey) else {
            MobileForumDailyArchive.resumeExistingOnlineArchives()
            MobileForumDailyArchive.standard(profileID:profiles.activeID).resumeOnline()
            if ForumOnlinePresentation.candidateEnabled(),hotSeat == nil,
                (try? MobileForumDailyArchive.standard(profileID:profiles.activeID).onlineOutbox().consent) == .undecided {
                route = .forumOnlineConsent; forumOnlineConsentReturn = .home
            } else if firstPlay.offerSharingOnHome(available: AnonymousTelemetry.shared.sharingAvailable,
                                            decided: AnonymousTelemetry.shared.consentDecided) {
                route = .telemetryConsent
            }
            return
        }
        route = .firstPlayer
        nameDraft = MobileCareerArt.firstInitials(profiles.active.name)
        draftPortrait = profiles.active.portrait
        searchField.text = nameDraft
    }

    func syncSavedCountRefresh(visible: Bool) {
        guard visible, AnonymousTelemetry.shared.sharingAvailable else {
            savedCountTask?.cancel()
            savedCountTask = nil
            return
        }
        guard savedCountTask == nil else { return }
        savedCountTask = Task { [weak self] in
            while !Task.isCancelled, let nextRefresh = self?.nextSavedTotalRefresh {
                let delay = nextRefresh - ProcessInfo.processInfo.systemUptime
                if delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                let total = try? await AnonymousTelemetry.shared.publicSavedTotal()
                guard !Task.isCancelled, let self else { return }
                nextSavedTotalRefresh = ProcessInfo.processInfo.systemUptime + 60
                if total != worldwideSavedTotal {
                    worldwideSavedTotal = total
                    rebuild()
                }
            }
        }
    }

    var firstPlayerStarterRoot: URL? {
        guard configuration == .ultimateLemmix, !GameMenuLogo.usesRestoredArtwork else { return nil }
        return NeoLemmixStarter.root()
    }

    var firstPlayerPack: MobileContentPack? {
        catalogue?.pack(id: "release/lemmings") ?? catalogue?.packs(in: .classic).first
    }

    func startFirstLevel(guided: Bool = false, browse: Bool = false) {
        guard let initials = nameDraft, !loading else { return }
        searchField.resignFirstResponder()
        let previous = profiles
        profiles = firstPlay.profile(profiles, draft: initials, portrait: draftPortrait)
        guard saveProfiles() else { profiles = previous; rebuild(); return }
        UserDefaults.standard.set(true, forKey: Self.firstPlayerCompleteKey)
        if AnonymousTelemetry.shared.sharingAvailable, !AnonymousTelemetry.shared.consentDecided {
            firstPlay.deferSharing()
        }
        guideFirstRescue = guided && firstPlayerStarterRoot != nil
        if ForumOnlinePresentation.candidateEnabled(),
           (try? MobileForumDailyArchive.standard(profileID:profiles.activeID).onlineOutbox().consent) == .undecided {
            forumOnlineContinue = { [weak self] in
                if browse { self?.navigate(.home) } else { self?.playFirstLevel() }
            }
            forumOnlineConsentReturn = .home
            navigate(.forumOnlineConsent)
        } else if browse { navigate(.home) }
        else { playFirstLevel() }
    }

    func playFirstLevel() {
        if let root = firstPlayerStarterRoot {
            openNeoLemmix(starterRoot: root)
        } else if let pack = firstPlayerPack {
            openPack(pack, back: .home, play: 0)
        } else if library?.levels.isEmpty == false {
            startLevel(0, checkpoint: nil)
        } else {
            navigate(.data)
            dataBackRoute = .home
        }
    }

    func effectsWelcomePage() -> GameFrontEnd.Page { MobileInformationArt.effectsWelcome() }

    func whatsNewPage() -> GameFrontEnd.Page {
        #if os(tvOS)
        MobileInformationArt.whatsNew(build: tvBuildInfo)
        #else
        MobileInformationArt.whatsNew(version: mobileVersion)
        #endif
    }
    func telemetryConsentPage() -> GameFrontEnd.Page {
        switch sharingPromptScreen {
        case .choice:
            MobileInformationArt.telemetryConsent(worldwide: SavedLemmingsCounter.worldwideText(worldwideSavedTotal),
                                                   country: sharingPromptCountry)
        case .country:
            MobileInformationArt.countryChooser(country: sharingPromptCountry, prefix: "telemetryCountry.", backID: "telemetryBack")
        case .privacy:
            MobileInformationArt.rescueSharingPrivacy(backID: "telemetryBack")
        }
    }
    func handleWelcome(_ id: String) -> Bool {
        switch id {
        case "whatsNew":
            whatsNewReturn = route == .whatsNew ? whatsNewReturn : route
            navigate(.whatsNew)
        case "welcomeOriginal", "welcomeModern":
            var saved = mobileSettings
            saved.applyExperiencePreset(modern: id == "welcomeModern")
            mobileSettings = saved
            UserDefaults.standard.set(true, forKey: "mobile.effectsChoice.v1")
            UserDefaults.standard.set(mobileBuild, forKey: "mobile.whatsNew.seenBuild")
            navigate(.home)
        case "welcomeContinue":
            #if os(tvOS)
            tvBuildInfo.acknowledge(in: .standard)
            #endif
            UserDefaults.standard.set(mobileBuild, forKey: "mobile.whatsNew.seenBuild")
            let source = whatsNewReturn ?? .home
            whatsNewReturn = nil
            navigate(source)
        case "telemetryCountry", "telemetryPrivacy":
            guard route == .telemetryConsent, sharingPromptScreen == .choice else { return true }
            sharingPromptScreen = id == "telemetryCountry" ? .country : .privacy
            refreshSharingPrompt()
        case "telemetryBack":
            guard route == .telemetryConsent else { return true }
            let focus = sharingPromptScreen == .privacy ? "telemetryPrivacy" : "telemetryCountry"
            sharingPromptScreen = .choice
            refreshSharingPrompt(focus: focus)
        case "telemetryYes", "telemetryNo":
            guard route == .telemetryConsent, sharingPromptScreen == .choice else { return true }
            AnonymousTelemetry.shared.decideInitialSharing(id == "telemetryYes", country: sharingPromptCountry)
            navigate(.home)
        default:
            guard route == .telemetryConsent, sharingPromptScreen == .country,
                  id.hasPrefix("telemetryCountry.") else { return false }
            let code = String(id.dropFirst("telemetryCountry.".count))
            guard code == "none" || RescueCountry.codes.contains(code) else { return true }
            sharingPromptCountry = code == "none" ? nil : code
            sharingPromptScreen = .choice
            refreshSharingPrompt(focus: "telemetryCountry")
        }
        return true
    }

    private func refreshSharingPrompt(focus: String? = nil) {
        canvas.focusedID = nil
        scrollView.setContentOffset(.zero, animated: false)
        rebuild()
        if let focus {
            view.layoutIfNeeded()
            canvas.focusAction(focus)
        }
    }
}
#endif
