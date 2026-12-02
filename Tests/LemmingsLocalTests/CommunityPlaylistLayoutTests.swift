#if os(macOS)
import AppKit
import LemmingsAppCore
import LemmingsGameArt
import NxlvKit
import XCTest

final class CommunityPlaylistLayoutTests: XCTestCase {
    @MainActor func testMobileAndTVPlaylistStatesRenderWithMatchingTargets() throws {
        let entries = (1...20).map { index in
            CommunityPlaylist.Level(identity: .init(engine: .classic, packID: "fan:pack", levelID: "level-\(index)"),
                                    sourceRevision: "exact", packName: "A pack of levels", levelName: "Level \(index)")
        }
        let item = CommunityPlaylist(id: UUID(), revision: 1, name: "Community puzzles", creator: "EKV", entries: entries)
        let workspace = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let artwork = workspace.appendingPathComponent(".build/mac-artwork/export/lemmings")
        guard let typography = GameMenuTypography(directory: artwork) else { throw XCTSkip("The Macintosh artwork export is unavailable") }
        let output = workspace.appendingPathComponent(".build/community-playlist-renders")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let sizes: [CGSize] = [.init(width: 320, height: 568), .init(width: 834, height: 390),
                               .init(width: 768, height: 1024), .init(width: 960, height: 540)]
        for size in sizes {
            var rendered: [Data] = []
            for available in [true, false] {
                let shown: CommunityPlaylist
                if available { shown = item }
                else {
                    let sequel = CommunityPlaylist.Level(identity: .init(engine: .lemmings2, packID: "tribes-1", levelID: "2:exact"),
                                                         sourceRevision: "missing", packName: "Beach", levelName: "Sand")
                    shown = CommunityPlaylist(id: item.id, revision: item.revision, name: item.name, creator: item.creator,
                                              entries: [sequel] + Array(entries.dropFirst()))
                }
                let page = CommunityPlaylistArt.detail(shown, following: available, playable: available, checking: false,
                    canSaveCopy: true, contentAvailable: available, busy: false, confirmingReport: !available, status: "")
                let layout = GameFrontEnd.layout(page, width: size.width, minimumHeight: size.height)
                let byID = Dictionary(uniqueKeysWithValues: layout.targets.map { ($0.action.id, $0) })
                XCTAssertEqual(layout.details.count, available ? 20 : 21)
                if !available { XCTAssertEqual(page.details.first, L10n.text("Preview only on this device")) }
                XCTAssertEqual(page.backAction?.id, "communityListBack")
                XCTAssertEqual(byID["communityFollow"]?.action.selected, available)
                let play = try XCTUnwrap(byID["communityPlay"])
                XCTAssertEqual(play.action.enabled, available)
                XCTAssertEqual(play.action.primary, available)
                let save = try XCTUnwrap(byID["communityCopy"])
                XCTAssertTrue(save.action.enabled)
                XCTAssertEqual(save.action.primary, !available)
                XCTAssertLessThan(play.frame.maxY, try XCTUnwrap(layout.details.first).minY)
                XCTAssertLessThan(play.frame.maxY, size.height)
                for target in layout.targets {
                    let point = CGPoint(x: target.frame.midX, y: target.frame.midY)
                    XCTAssertEqual(layout.action(at: point), target.action.enabled ? target.action.id : nil)
                    XCTAssertGreaterThanOrEqual(target.frame.height, 44)
                }
                let image = try XCTUnwrap(CGContext(data: nil, width: Int(ceil(layout.size.width)),
                    height: Int(ceil(layout.size.height)), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                image.translateBy(x: 0, y: layout.size.height)
                image.scaleBy(x: 1, y: -1)
                GameFrontEnd.draw(page, layout: layout, typography: typography, in: image)
                let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(image.makeImage()))
                let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                rendered.append(png)
                let state = available ? "playable" : "missing"
                try png.write(to: output.appendingPathComponent("\(Int(size.width))-\(state).png"))
            }
            XCTAssertNotEqual(rendered[0], rendered[1])
        }
    }
}
#endif
