import CoreGraphics
import Foundation
import ImageIO
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import Testing
#if os(iOS) || os(tvOS)
import UIKit
@testable import LemmingsMobileUI
#endif

struct CatalogueReviewTests {
    private let packs = [
        [MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Over", packName: "River"),
         .init(index: 1, rank: "Fun", number: 2, title: "Under", packName: "River"),
         .init(index: 2, rank: "Mayhem", number: 3, title: "Beyond", packName: "River")],
        [.init(index: 3, rank: "Fun", number: 1, title: "Over", packName: "Forest"),
         .init(index: 4, rank: "Fun", number: 2, title: "Finale", packName: "Forest")]
    ]

    @Test func orderSearchProgressEmptyResetAndTargets() throws {
        func page(_ query: String, _ filter: CatalogueProgressFilter) -> GameFrontEnd.Page {
            CatalogueLevelArt.page(title: "NeoLemmix", packs: packs, cleared: [0, 3], unavailable: [4],
                query: query, filter: filter, editing: false, pageIndex: 0, status: "")
        }
        let all = page("", .all), cleared = page("over", .cleared), empty = page("over", .incomplete)
        #expect(all.rows.map(\.id) == [1, 2, 0, 4, 3].map { "catalogue.level.\($0)" })
        #expect(all.rows.first { $0.id == "catalogue.level.4" }?.enabled == false)
        #expect(cleared.rows.map(\.id) == ["catalogue.level.0", "catalogue.level.3"])
        #expect(empty.rows.isEmpty && empty.details == [NxlvKit.L10n.text("No matching levels")])
        #expect(empty.listTools.contains { $0.id == "catalogueReset" && $0.enabled })
        #expect(empty.backAction?.id == "catalogueBack")
        #expect(page("  MAYHEM  ", .all).rows.map(\.id) == ["catalogue.level.2"])
        #expect(page("forest", .incomplete).rows.map(\.id) == ["catalogue.level.4"])
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let typography = try #require(GameMenuTypography(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings")))
        let output = root.appendingPathComponent(".build/catalogue-review")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (device, width, height, scale) in [("phone", 375.0, 667.0, 1.0), ("ipad", 834, 1100, 1),
                                               ("duo", 465, 700, 1), ("tv", 1920, 1080, 2)] {
            for (state, original) in [("all", all), ("cleared", cleared), ("empty", empty)] {
                let shelf = GameListToolsArt.layout(width: width, actions: original.listTools, scale: scale)
                var page = original
                page.listTools = []
                let layout = GameFrontEnd.layout(page, width: width, minimumHeight: height - shelf.size.height)
                for target in shelf.targets + layout.targets {
                    #expect(target.frame.width >= 44 && target.frame.height >= 44)
                }
                for target in layout.targets where target.action.enabled {
                    #expect(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == target.action.id)
                }
                let totalHeight = ceil(shelf.size.height + layout.size.height)
                let context = try #require(CGContext(data: nil, width: Int(width), height: Int(totalHeight), bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.translateBy(x: 0, y: totalHeight)
                context.scaleBy(x: 1, y: -1)
                GameListToolsArt.draw(shelf, typography: typography, scale: scale, in: context)
                context.translateBy(x: 0, y: shelf.size.height)
                GameFrontEnd.draw(page, layout: layout, typography: typography, in: context)
                let url = output.appendingPathComponent(device + "-" + state + ".png")
                let writer = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(writer, try #require(context.makeImage()), nil)
                #expect(CGImageDestinationFinalize(writer))
            }
        }
    }

    @Test func longActionTitlesLeaveAStageInShortLandscape() {
        let safe = CGRect(x: 0, y: 0, width: 600, height: 300)
        let geometry = LevelBrowserGeometry(safe: safe, actionCount: 5, titleText: "Level",
            subtitleText: "Source\nRank 1/30 Attempted\nEngine: Unverified",
            actionTitles: Array(repeating: String(repeating: "Wide translated action ", count: 4), count: 5))
        #expect(geometry.stage.height > 0)
        #expect(geometry.actions.count == 5)
        for frame in geometry.actions {
            #expect(frame.width >= 44 && frame.height >= 44)
            #expect(geometry.board.contains(frame))
            #expect(!frame.intersects(geometry.subtitle) && !frame.intersects(geometry.stage))
        }
    }

    @Test func personalProgressAndEngineWarningsFitLevelPagesWithoutCoveringActions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let typography = try #require(GameMenuTypography(directory: root.appendingPathComponent(".build/mac-artwork/export/lemmings")))
        let output = root.appendingPathComponent(".build/catalogue-review/progress")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let level = MobileLevelSummary(index: 0, rank: "Fun", number: 1, title: "Just dig!",
            origin: .official, packName: "Lemmings")
        let actions: [GameFrontEnd.Action] = [
            .init("rankPrevious", NxlvKit.L10n.text("< Rank")), .init("rankNext", NxlvKit.L10n.text("Rank >")),
            .init("previous", NxlvKit.L10n.text("< Level"), enabled: false), .init("next", NxlvKit.L10n.text("Level >")),
            .init("levelDetails", NxlvKit.L10n.text("Details")),
            .init("favourite", NxlvKit.L10n.text("Add favourite"), icon: .favourite),
            .init("addPlaylist", NxlvKit.L10n.text("Playlist")), .init("back", NxlvKit.L10n.text("Back")),
            .init("play", NxlvKit.L10n.text("Play"), primary: true)
        ]
        let devices: [(String, CGFloat, CGFloat)] = [
            ("phone", 375, 667), ("ipad", 834, 1100), ("duo", 465, 700),
            ("short-landscape", 600, 300), ("tv", 1920, 1080)
        ]
        func expectCompleteText(_ text: String, in frame: CGRect, television: Bool) {
            let lines = GameTextLayout.lines(text, width: frame.width, font: typography.font(.small), preservesWords: television)
            #expect(lines.joined().filter { !$0.isWhitespace }
                == GameMenuTypography.menuText(text).filter { !$0.isWhitespace })
            #expect(CGFloat(lines.count) * GameTextLayout.linePitch(text, font: typography.font(.small)) <= frame.height)
        }
        for (device, width, height) in devices {
            for (stateIndex, progress) in [LevelPersonalProgress.notPlayed, .attempted, .finished].enumerated() {
                for verification in [LevelContentStatus.complete, .beta, .unverified] {
                    let subtitle = level.selectionSubtitle(rankCount: 30, personalProgress: progress, verificationStatus: verification)
                    let page = GameFrontEnd.Page(title: level.title, subtitle: subtitle,
                        details: [NxlvKit.L10n.text("\(80) Lemmings   Save \(10)"), NxlvKit.L10n.text("No time limit")],
                        footer: actions, preview: true, footerColumns: 2)
                    let layout = GameFrontEnd.layout(page, width: width, minimumHeight: height)
                    let bounds = CGRect(origin: .zero, size: layout.size)
                    expectCompleteText(page.subtitle, in: layout.subtitle, television: device == "tv")
                    #expect(bounds.contains(layout.subtitle))
                    #expect(!layout.subtitle.intersects(layout.preview))
                    #expect(layout.preview.width > 0 && layout.preview.height > 0)
                    #expect(Set(layout.targets.map { $0.action.id }) == Set(actions.map(\.id)))
                    for target in layout.targets {
                        #expect(target.frame.width >= 44 && target.frame.height >= 44)
                        #expect(bounds.contains(target.frame))
                        #expect(!target.frame.intersects(layout.subtitle))
                        let point = CGPoint(x: target.frame.midX, y: target.frame.midY)
                        #expect(layout.action(at: point) == (target.action.enabled ? target.action.id : nil))
                    }
                    if width >= 600 {
                        let hasRankButtons = height >= 430
                        let titles = [NxlvKit.L10n.text("Back")]
                            + (hasRankButtons ? [NxlvKit.L10n.text("< Rank"), NxlvKit.L10n.text("Rank >")] : [])
                            + [NxlvKit.L10n.text("Details"), "", NxlvKit.L10n.text("Playlist"), NxlvKit.L10n.text("Play")]
                        let geometry = LevelBrowserGeometry(safe: CGRect(x: 0, y: 0, width: width, height: height),
                            actionCount: titles.count, titleText: level.title, subtitleText: page.subtitle,
                            actionTitles: titles, rankActions: hasRankButtons ? 1..<3 : nil)
                        expectCompleteText(page.subtitle, in: geometry.subtitle, television: device == "tv")
                        #expect(geometry.stage.height > 0)
                        #expect(!geometry.stage.intersects(geometry.subtitle))
                        for (index, frame) in geometry.actions.enumerated() {
                            #expect(frame.width >= 44 && frame.height >= 44)
                            #expect(geometry.board.contains(frame))
                            #expect(!frame.intersects(geometry.subtitle) && !frame.intersects(geometry.stage))
                            let point = CGPoint(x: frame.midX, y: frame.midY)
                            #expect(geometry.actions.firstIndex { $0.contains(point) } == index)
                        }
                    }
                    let context = try #require(CGContext(data: nil, width: Int(ceil(layout.size.width)), height: Int(ceil(layout.size.height)),
                        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                    context.translateBy(x: 0, y: layout.size.height)
                    context.scaleBy(x: 1, y: -1)
                    GameFrontEnd.draw(page, layout: layout, typography: typography, fullButtonFocus: device == "tv", in: context)
                    let url = output.appendingPathComponent("\(device)-\(stateIndex)-\(verification.rawValue).png")
                    let writer = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
                    CGImageDestinationAddImage(writer, try #require(context.makeImage()), nil)
                    #expect(CGImageDestinationFinalize(writer))
                }
            }
        }
    }

    @Test func reopenedProfilesCountRecordedAttemptsAndDistinctClears() throws {
        var records = ArcadeRecords()
        let player = records.activeProfileID
        let guest = try #require(records.addProfile(initials: "TWO", portrait: 1)?.id)
        let first = ArcadeLevel(id: "one", title: "One", game: "Classic", rules: "A", total: 5, required: 2)
        let conditions = TrolleyConditions(gameID: "neolemmix", packID: "forest", levelID: "fun/1",
            levelFingerprint: "original", rulesetVersion: "A", physicsMode: "A", population: 5, rescueRequirement: 2,
            startingSkills: [:], timeLimitSeconds: nil)
        let second = ArcadeLevel(id: "two", title: "One", game: "NeoLemmix", rules: "A", total: 5, required: 2, conditions: conditions)
        for (owner, level, win, assisted) in [(player, first, true, false), (player, first, true, false),
                                               (player, second, false, false), (player, second, true, true),
                                               (guest, second, true, false)] {
            let run = ArcadeRun(profileID: owner, level: level, saved: win ? 3 : 0, didWin: win,
                                skills: [:], seconds: 5, assisted: assisted)
            let recorded = records.record(run)
            #expect(recorded != nil)
        }
        let reopened = try JSONDecoder().decode(ArcadeRecords.self, from: JSONEncoder().encode(records))
        #expect(reopened.clearedNeoLemmixLevels(profileID: player) == [.init(engine: .neolemmix, packID: "forest", levelID: "fun/1")])
        #expect(reopened.clearedNeoLemmixLevels(profileID: "unknown").isEmpty)
        let stats = MobileCareerArt.profileStatisticsPage(records: reopened, profileID: player, name: "ONE")
        #expect(stats.backAction?.id == "records" && stats.subtitle == "ONE")
        let label = stats.details
        let hub = MobileCareerArt.progressPage(records: reopened, profileID: player, profileName: "ONE", subtitle: "")
        #expect(hub.rows.contains { $0.id == "profileStatistics" && $0.enabled })
        #expect(label.contains(NxlvKit.L10n.text("Recorded attempts: \(4)")))
        #expect(label.contains(NxlvKit.L10n.text("Levels cleared: \(2)")))
        #expect(MobileCareerArt.profileStatistics(records: reopened, profileID: guest).contains(NxlvKit.L10n.text("Recorded attempts: \(1)")))
    }
}

#if os(iOS) || os(tvOS)
@MainActor struct CatalogueProgressAccessibilityTests {
    @Test func compactAndCarouselAccessibilityFollowPersonalProgressRefreshes() throws {
        let level = MobileLevelSummary(index: 7, rank: "Fun", number: 1, title: "Just dig!",
            origin: .official, packName: "Lemmings")
        let browser = MobileLevelBrowserView(frame: CGRect(x: 0, y: 0, width: 834, height: 549))
        browser.artworkLoadingEnabled = false
        browser.canPlay = true
        browser.setPlayTitle(NxlvKit.L10n.text("Play"))
        var played: [Int] = []
        browser.onPlay = { played.append($0) }
        var progress = LevelPersonalProgress.notPlayed
        var verification = LevelContentStatus.complete
        browser.personalProgress = { _ in progress }
        browser.verificationStatus = { _ in verification }
        browser.configure(levels: [level], selected: level.index)
        let selector = try #require(browser.subviews.compactMap { $0 as? MobileCoverFlowView }.first)
        for size in [CGSize(width: 375, height: 667), .init(width: 465, height: 700),
                     .init(width: 600, height: 300), .init(width: 834, height: 1100), .init(width: 1920, height: 1080)] {
            if size.width >= 600 { browser.frame = CGRect(origin: .zero, size: size) }
            let canvas = MobileMenuCanvas()
            for state in [LevelPersonalProgress.notPlayed, .attempted, .finished] {
                progress = state
                for engine in [LevelContentStatus.complete, .beta, .unverified] {
                    verification = engine
                    let subtitle = level.selectionSubtitle(rankCount: 1, personalProgress: state, verificationStatus: engine)
                    canvas.page = .init(title: level.title, subtitle: subtitle,
                        footer: [.init("back", NxlvKit.L10n.text("Back")), .init("play", NxlvKit.L10n.text("Play"), primary: true)], preview: true)
                    canvas.frame = CGRect(origin: .zero, size: canvas.size(width: size.width, minimumHeight: size.height))
                    canvas.layoutIfNeeded()
                    let expected = GamePresentationText.display(subtitle)
                    let reading = canvas.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement } ?? []
                    #expect(reading.contains { $0.accessibilityLabel == expected && $0.accessibilityTraits.contains(.staticText) })
                    browser.refreshSelectionDetails()
                    browser.layoutIfNeeded()
                    #expect(browser.selectedLevel == level.index)
                    #expect(selector.accessibilityValue == GamePresentationText.display(
                        [level.title, subtitle].joined(separator: "\n")))
                    #expect(browser.subviews.compactMap { $0 as? MobilePixelLabel }.contains {
                        $0.accessibilityLabel == expected
                    })
                }
            }
            if size.width >= 600 {
                let controls = browser.subviews.compactMap { $0 as? MobilePixelButton }.filter { !$0.isHidden }
                for button in controls {
                    #expect(button.frame.width >= 44 && button.frame.height >= 44)
                    #expect(browser.bounds.contains(button.frame))
                    let point = CGPoint(x: button.frame.midX, y: button.frame.midY)
                    #expect(browser.hitTest(point, with: nil) === button)
                }
                let play = try #require(controls.first { $0.isPrimary })
                let previousCount = played.count
                #expect(play.accessibilityActivate())
                #expect(played.count == previousCount + 1 && played.last == level.index)
            }
        }
        browser.statusText = "The attempt was not saved."
        browser.layoutIfNeeded()
        #expect(selector.accessibilityValue == GamePresentationText.display(level.title + "\nThe attempt was not saved."))
        #expect(browser.subviews.compactMap { $0 as? MobilePixelLabel }.contains {
            $0.accessibilityLabel == "The attempt was not saved."
        })
    }
}
#endif
