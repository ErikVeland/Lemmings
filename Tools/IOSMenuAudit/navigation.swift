import Foundation
import CoreGraphics
import ImageIO
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

extension MenuAudit {
    @MainActor static func checkNavigation(typography: GameMenuTypography, output: URL, journeyHomeOnly: Bool = false) throws {
        typealias Action = GameFrontEnd.Action
        let families: [Action] = [.init("classic", "Classic"), .init("l2", "Lemmings 2", gameLogo: .lemmings2),
            .init("l3", "Lemmings 3", gameLogo: .lemmings3)]
        var pages: [(String, GameFrontEnd.Page)] = [
            ("home", MobileHomeArt.page(journey: MobileHomeArt.journeyAction(run: nil), families: families, initials: "LEM",
                subtitle: SavedLemmingsCounter(local: 42, global: 130662).homeCaption)),
            ("home-saves", MobileHomeArt.page(resume: [.init("resume", "Resume level - LEM")],
                journey: MobileHomeArt.journeyAction(run: nil), families: families, initials: "LEM v PAL", nextPlayerIndex: 1,
                subtitle: SavedLemmingsCounter(local: 42, global: nil).homeCaption)),
            ("play", MobileHomeArt.playPage(journey: MobileHomeArt.journeyAction(run: nil), families: families)),
            ("play-saved", MobileHomeArt.playPage(journey: MobileHomeArt.journeyAction(run: nil),
                resume: [.init("resume", "Resume level")], families: families)),
            ("play-spotlight", MobileHomeArt.playPage(journey: MobileHomeArt.journeyAction(run: nil),
                families: families, showsCreatorSpotlight: true)),
            ("result-details-offline", MobileCareerArt.resultDetails(footer: [.init("0", "Back")],
                board: ("Most saved", ["Connection unavailable"]))),
            ("result-details-tied", MobileCareerArt.resultDetails(footer: [.init("0", "Back"), .init("1", "Records")],
                board: ("Most saved", ["#1  AB  10", "#1  CD  10"]))),
            ("journey-progress", MobileHomeArt.journeyPage(title: "Journey", completed: 812,
                solved: 12, total: 227, revisit: 2, resume: nil, canContinue: true)),
            ("journey-resume", MobileHomeArt.journeyPage(title: "Journey", completed: 812,
                solved: 12, total: 227, revisit: 2, resume: (13, 227), canContinue: true)),
            ("journey-complete", MobileHomeArt.journeyPage(title: "Journey", completed: 1234,
                solved: 227, total: 227, revisit: 0, resume: nil, canContinue: false)),
            ("welcome", MobileInformationArt.effectsWelcome()),
            ("whats-new", MobileInformationArt.whatsNew(version: "2.0")),
            ("consent", MobileInformationArt.telemetryConsent()),
            ("pause-choice", MobileSettingsArt.skillSelectionPauseChoice()),
            ("settings", MobileSettingsArt.groups()),
            ("game-settings", MobileSettingsArt.groups(inGame: true)),
            ("mapping", MobileSettingsArt.controllerMappings(.init())),
            ("tv-mapping", MobileSettingsArt.controllerMappings(.init(), television: true)),
            ("save-error", GameRecoveryArt.page(title: "Run was not saved")),
            ("handover-error", GameRecoveryArt.page(title: "Hot Seat was not saved")),
            ("migration-error", GameRecoveryArt.migrationFailure("Saved data could not be opened")),
            ("migration-long-error", GameRecoveryArt.migrationFailure(String(repeating: "Saved data could not be opened. ", count: 24))),
            ("records-recovery", GameRecoveryArt.recordsReset("Records could not be read.")),
            ("insights-token-empty", MobileInformationArt.insightsToken(length: 0)),
            ("insights-token", MobileInformationArt.insightsToken(length: 12)),
            ("insights-clear", MobileInformationArt.insightsClear()),
            ("short-games-ready", ShortGamesArt.page(available: ["classic", "classic-follow-up"], selected: "classic-follow-up")),
            ("short-games-missing", ShortGamesArt.page(available: [],
                subtitle: "Matching Classic game data unavailable")),
            ("short-games-loading", ShortGamesArt.page(available: [], loading: true)),
        ]
        let entry = try LevelPlaylistEntry(identity: .init(engine: .classic, packID: "fixture", levelID: "one"),
            catalogueRevision: "v1", sourceRevision: "v1", packNameSnapshot: "Fixture",
            levelNameSnapshot: "Saved level", levelNumberSnapshot: 1)
        let run = try LevelSequenceRun(source: .playlist(LearningJourney.playlistID),
            pool: .init(id: LearningJourney.version, summary: LearningJourney.title), entries: [entry])
        for (name, saved, initials) in [("home-solo-resume", Optional(run), "EKV"),
                                      ("home-seat-start", nil, "EKV v UVA"),
                                      ("home-seat-resume", Optional(run), "EKV v UVA")] {
            let page = MobileHomeArt.page(resume: [.init("resume", "Resume level - EKV")],
                journey: MobileHomeArt.journeyAction(run: saved), families: families, initials: initials)
            guard page.rows.first?.id == "journey", page.rows.first?.primary == true,
                  page.rows.first?.title == (saved == nil ? "Start journey" : "Resume journey (1/1)"),
                  page.rows.filter({ $0.id == "journey" }).count == 1 else { throw invalidTargets(line: #line) }
            pages.append((name, page))
        }
        let shortGames = ShortGamesArt.page(available: ["classic", "classic-follow-up"], selected: "classic-follow-up")
        let completedJourney = MobileHomeArt.journeyPage(title: "Journey", completed: 1234,
            solved: 227, total: 227, revisit: 0, resume: nil, canContinue: false)
        guard completedJourney.footer.filter({ $0.primary && $0.enabled }).map(\.id) == ["home"],
              !completedJourney.footer.contains(where: { $0.id == "learningStart" }) else { throw invalidTargets(line: #line) }
        guard shortGames.rows.count == 4,
              shortGames.rows.filter(\.enabled).map(\.id) == ["shortSelect.classic", "shortSelect.classic-follow-up"],
              shortGames.footer.first?.isBackNavigation == true,
              shortGames.footer.last?.id == "shortPlay", shortGames.footer.last?.primary == true,
              !ShortGamesArt.page(available: ["classic"], selected: "classic-follow-up").footer.last!.enabled else { throw invalidTargets(line: #line) }
        guard MobileInformationArt.effectsWelcome().backAction?.id == "welcomeOriginal",
              MobileInformationArt.telemetryConsent().backAction?.id == "telemetryNo",
              MobileInformationArt.whatsNew(version: "2.0").backAction?.id == "welcomeContinue",
              MobileSettingsArt.skillSelectionPauseChoice().backAction?.id == "1",
              !MobileSettingsArt.groups(inGame: true).rows.contains(where: { $0.id == "data" }) else { throw invalidTargets(line: #line) }
        for group in MobileSettingsGroup.allCases {
            for inGame in [false, true] {
                let page = MobileSettingsArt.page(group, settings: .init(), sharingAvailable: false, inGame: inGame)
                if inGame, page.rows.contains(where: { $0.id == "cloudSaves" }) { throw invalidTargets(line: #line) }
                pages.append(("settings-\(group.rawValue)-\(inGame)", page))
            }
        }
        if !journeyHomeOnly { pages += try careerPages() }
        for busy in [false, true] {
            for enabled in [false, true] {
                let page = CloudSyncArt.page(testerEnabled: enabled, busy: busy)
                pages.append(("cloud-tester-\(enabled)-\(busy)", page))
                pages.append(("tv-cloud-tester-\(enabled)-\(busy)", page))
            }
        }
        for loading in [false, true] {
            pages.append(("insights-\(loading)", MobileInformationArt.insights(counts: [:], shared: false, days: 30,
                sharingAvailable: false, loading: loading)))
        }
        for game in ["Classic", "Lemmings 2", "Lemmings 3"] {
            for won in [false, true] {
                var result = GameFrontEnd.Page(title: won ? "Level complete" : "Try again", subtitle: game,
                    details: ["Saved \(won ? 10 : 0)/10   Goal 5"], footer: [
                        .init("retry", won ? "NEXT LEVEL" : "RETRY", primary: true), .init("back", "BACK"), .init("menu", "MENU")], preview: true)
                result.result = true
                pages.append(("\(game)-result-\(won)", result))
            }
        }
        for won in [false, true] {
            var result = GameFrontEnd.Page(title: won ? "Level complete" : "Try again", subtitle: "Easy puzzle",
                details: ["Saved \(won ? 10 : 0)/10   Goal 5"], footer: [
                    .init("0", won ? L10n.text("Resume journey") : L10n.text("Retry"), primary: true),
                    .init("1", won ? L10n.text("Back") : L10n.text("Back to journey"), backNavigation: true),
                    .init("2", L10n.text("Details"))], preview: true, footerColumns: 3)
            result.result = true
            pages.append(("journey-break-result-\(won)", result))
        }
        if journeyHomeOnly { pages = pages.filter { $0.0.hasPrefix("home") } }
        let noBackNeeded: Set<String> = ["home", "home-saves", "home-solo-resume", "home-seat-start", "home-seat-resume", "migration-error", "migration-long-error"]
        let devices: [(String, CGSize, Bool)] = [("phone-narrow", .init(width: 320, height: 548), false),
            ("phone", .init(width: 390, height: 763), false), ("phone-landscape", .init(width: 568, height: 300), false),
            ("tablet", .init(width: 1194, height: 834), false), ("mac", .init(width: 1120, height: 720), false),
            ("duo-book", .init(width: 1096, height: 768), false), ("duo-stacked", .init(width: 768, height: 1096), false),
            ("tv", .init(width: 1920, height: 1080), true)]
        var evidence: [[String: Any]] = []
        var renders = 0
        for (name, page) in pages {
            let actions = page.rows + page.footer
            guard actions.contains(where: \.enabled), Set(actions.map(\.id)).count == actions.count,
                  noBackNeeded.contains(name) || page.backAction != nil else { throw invalidTargets(line: #line) }
            for (device, size, television) in devices {
                for setting in ClassicInterfaceSize.allCases {
                    let scale = MobileSettingsArt.interfaceScale(setting, width: size.width, television: television)
                    let toolScale: CGFloat = television ? 2 : 1
                    let toolbar = GameListToolsArt.layout(width: size.width, actions: page.listTools, scale: toolScale)
                    let toolHeight = toolbar.size.height / scale
                    let height = max(0, size.height / scale - toolHeight)
                    let layout = television && name == "play-spotlight"
                        ? TVMenuPresentation.homeLayout(page, width: size.width / scale, height: height)
                        : GameFrontEnd.layout(page, width: size.width / scale, minimumHeight: height)
                    for target in toolbar.targets {
                        guard target.frame.width >= 44, target.frame.height >= 44,
                              toolbar.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == (target.action.enabled ? target.action.id : nil)
                        else { throw invalidTargets(line: #line) }
                    }
                    let canvas = CGRect(origin: .zero, size: layout.size)
                    guard (page.home || footerNavigationIsValid(page, layout: layout)), layout.targets.count == actions.count else {
                        FileHandle.standardError.write(Data("Navigation: \(name), \(device), \(setting)\n".utf8))
                        throw invalidTargets(line: #line)
                    }
                    if page.home, !page.subtitle.isEmpty {
                        guard !layout.subtitle.intersects(layout.heading),
                              layout.targets.allSatisfy({ !$0.frame.intersects(layout.subtitle) }) else { throw invalidTargets(line: #line) }
                    }
                    for (index, target) in layout.targets.enumerated() {
                        guard canvas.contains(target.frame), target.frame.width * scale >= 44, target.frame.height * scale >= 44,
                              layout.action(at: .init(x: target.frame.midX, y: target.frame.midY)) == (target.action.enabled ? target.action.id : nil),
                              layout.targets.dropFirst(index + 1).allSatisfy({ !$0.frame.intersects(target.frame) }) else {
                            FileHandle.standardError.write(Data("Target: \(name), \(device), \(setting), \(target.action.id), \(target.frame)\n".utf8))
                            throw invalidTargets(line: #line)
                        }
                    }
                    let scrolls = layout.size.height * scale > size.height
                    if setting == .standard {
                        let context = try makeNavigationContext(.init(width: layout.size.width, height: layout.size.height + toolHeight))
                        context.saveGState()
                        context.scaleBy(x: 1 / scale, y: 1 / scale)
                        GameListToolsArt.draw(toolbar, typography: typography, scale: toolScale, in: context)
                        context.restoreGState()
                        context.translateBy(x: 0, y: toolHeight)
                        GameFrontEnd.draw(page, layout: layout, typography: typography,
                            highlighted: page.backAction?.id ?? actions.first(where: \.enabled)?.id, in: context)
                        guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(
                            output.appendingPathComponent("\(device)-\(name).png") as CFURL, "public.png" as CFString, 1, nil) else { throw Failure.missingArtwork }
                        CGImageDestinationAddImage(destination, image, nil)
                        guard CGImageDestinationFinalize(destination) else { throw Failure.missingArtwork }
                        renders += 1
                    }
                    evidence.append(["page": name, "device": device, "scale": scale, "scrolls": scrolls,
                        "enabledActions": actions.filter(\.enabled).count, "backAction": page.backAction?.id ?? "root-or-continue"])
                }
            }
        }
        let report: [String: Any] = ["pages": pages.count, "layoutChecks": evidence.count, "renders": renders,
            "windows": "none", "audio": "muted", "physicalTouchRemoteAndVoiceOver": "pending", "checks": evidence]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("navigation.json"), options: .atomic)
        print("PASS \(pages.count) navigation states, \(evidence.count) layouts and \(renders) bitmap renders")
    }

    private static func makeNavigationContext(_ size: CGSize) throws -> CGContext {
        guard let context = CGContext(data: nil, width: Int(ceil(size.width)), height: Int(ceil(size.height)), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.missingArtwork }
        context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1)
        return context
    }
}
