import CoreGraphics
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit
import Testing

@MainActor private struct WeeklyPresentationTransport: GameCenterServiceTransport {
    var account: GameCenterAccount? { nil }
    func authenticate(completion: @escaping @MainActor (Result<GameCenterAccount, Error>) -> Void) {}
    func submit(_ score: Int, boardID: String) async throws {}
    func load(_ boardID: String) async throws -> WorldwideBoard { .init(entries: [], personal: nil, players: 0) }
}

@MainActor struct WeeklyRescuePresentationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ULTIMATE_LEMMIX_NEO_STARTER_RESOURCES"] != nil
                  && ProcessInfo.processInfo.environment["ULTIMATE_LEMMIX_PIXEL_FONT_DIR"] != nil))
    func practiceControlsFitPhoneDuoAndTV() throws {
        let resources = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ULTIMATE_LEMMIX_NEO_STARTER_RESOURCES"]))
        let art = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ULTIMATE_LEMMIX_PIXEL_FONT_DIR"]))
        let round = try #require(WeeklyRescue.round(at: WeeklyRescue.scheduleStart, puzzles: WeeklyRescue.starterPuzzles(in: resources)))
        let storage = try AppStorage.temporary(named: "weekly-rescue-presentation")
        defer { storage.removeTemporaryFiles() }
        let records = ArcadeStore(storage: storage, bundledProofs: nil)
        let service = GameCenterService(transport: WeeklyPresentationTransport(), defaults: storage.defaults,
                                        recordsStoreProvider: { records })
        let page = WeeklyRescueArt.page(round: round, service: service, history: records.records.trolley,
                                        profileID: records.records.mainProfileID)
        let typography = try #require(GameMenuTypography(directory: art))
        for size in [CGSize(width: 320, height: 568), CGSize(width: 589, height: 794),
                     CGSize(width: 834, height: 1194), CGSize(width: 1920, height: 1080)] {
            let layout = GameFrontEnd.layout(page, width: size.width, minimumHeight: size.height)
            #expect(Set(layout.targets.map(\.action.id)) == ["weeklyPlay", "weeklyConnect", "weeklyBack"])
            let canvas = try #require(CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            canvas.translateBy(x: 0, y: layout.size.height)
            canvas.scaleBy(x: 1, y: -1)
            GameFrontEnd.draw(page, layout: layout, typography: typography, in: canvas)
            #expect(canvas.makeImage() != nil)
            for target in layout.targets {
                #expect(layout.action(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) == target.action.id)
            }
        }
    }
}
