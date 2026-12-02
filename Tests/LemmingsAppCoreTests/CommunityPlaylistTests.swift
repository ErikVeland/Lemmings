import Foundation
import NxlvKit
import XCTest
@testable import LemmingsAppCore

final class CommunityPlaylistTests: XCTestCase {
    func testPublishedEntriesKeepOrderAndRequireExactRevision() throws {
        let first = CommunityPlaylist.Level(identity: .init(engine: .classic, packID: "fan:pack", levelID: "one"),
                                            sourceRevision: "exact", packName: "Pack", levelName: "One")
        let second = CommunityPlaylist.Level(identity: .init(engine: .lemmings3, packID: "chronicles", levelID: "two"),
                                             sourceRevision: "other", packName: "Chronicles", levelName: "Two")
        let published = CommunityPlaylist(id: UUID(), revision: 2, name: "Bridges", creator: "EKV", entries: [second, first])
        let copy = try published.makeCopy { level in
            try level.localEntry(catalogueRevision: "local", sourceRevision: level.sourceRevision, number: 1)
        }
        XCTAssertEqual(copy.entries.map(\.identity), [second.identity, first.identity])
        XCTAssertNotEqual(copy.id, published.id)
        XCTAssertThrowsError(try first.localEntry(catalogueRevision: "local", sourceRevision: "different", number: 1))
    }

    @MainActor func testFollowsAreProfileOwnedAndTrackTheCurrentRevision() throws {
        let storage = try AppStorage.temporary(named: "community-follow")
        defer { storage.removeTemporaryFiles() }
        let service = HostedRankingsService(defaults: storage.defaults, recordsStoreProvider: { ArcadeStore(storage: storage, bundledProofs: nil) })
        let id = UUID()
        let first = CommunityPlaylist(id: id, revision: 1, name: "One", creator: "EKV", entries: [])
        let update = CommunityPlaylist(id: id, revision: 2, name: "Two", creator: "EKV", entries: [])
        service.playlists.toggleFollow(first.summary, profile: "one")
        service.playlists.refreshFollow(update.summary, profile: "two")
        XCTAssertTrue(service.playlists.following("two").isEmpty)
        service.playlists.refreshFollow(update.summary, profile: "one")
        XCTAssertEqual(service.playlists.following("one").first, update.summary)
        service.playlists.hide(id, profile: "one")
        XCTAssertTrue(service.playlists.isHidden(id, profile: "one"))
        XCTAssertTrue(service.playlists.following("one").isEmpty)
        XCTAssertFalse(service.playlists.isHidden(id, profile: "two"))
    }

    func testLinkAcceptsOnlyPlaylistCodeAndServiceLink() throws {
        let base = try XCTUnwrap(URL(string: "https://example.org/lemmings-api/rankings"))
        let id = UUID()
        let link = CommunityPlaylist.link(id, endpoint: base)
        XCTAssertEqual(CommunityPlaylist.linkID(link.absoluteString, endpoint: base), id)
        XCTAssertEqual(CommunityPlaylist.linkID("  " + id.uuidString + "\n", endpoint: base), id)
        XCTAssertNil(CommunityPlaylist.linkID(link.absoluteString.replacingOccurrences(of: "example.org", with: "example.net"), endpoint: base))
        XCTAssertNil(CommunityPlaylist.linkID(link.absoluteString + "?q=unexpected", endpoint: base))
        let app = try XCTUnwrap(URL(string: "ultimatelemmix://playlist/" + id.uuidString))
        XCTAssertEqual(CommunityPlaylist.appLinkID(app, schemes: ["ultimatelemmix"]), id)
        XCTAssertNil(CommunityPlaylist.appLinkID(app, schemes: ["ultimatelemmings"]))
        let query = try XCTUnwrap(URL(string: app.absoluteString + "?save=true"))
        XCTAssertNil(CommunityPlaylist.appLinkID(query, schemes: ["ultimatelemmix"]))
    }
}
