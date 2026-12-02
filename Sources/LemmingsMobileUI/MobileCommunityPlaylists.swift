#if os(iOS) || os(tvOS)
import Foundation
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

struct MobileCommunityPlaylistMenu {
    enum Input {
        case search, link
        var title: String { self == .search ? L10n.text("Search playlists") : L10n.text("Open link") }
        var placeholder: String { self == .search ? L10n.text("Title or creator") : L10n.text("Playlist link or code") }
    }

    var items: [CommunityPlaylist.Summary] = []
    var selected: CommunityPlaylist?
    var resolved: [MobileFavourites.Entry]?
    var checkingContent = false
    var following = false
    var input = Input.search
    var query = ""
    var page = 0
    var more = false
    var busy = false
    var status = ""
    var confirmation: String?
    var unavailableFollow: CommunityPlaylist.Summary?
    var generation = UUID()
}

struct MobileCommunityNeoSource: Sendable {
    let directory: URL
    let bundled: NeoLemmixLibrary.Source?
    let storage: MobileStorage

    func open() throws -> NeoLemmixMobileLibrary {
        try NeoLemmixMobileLibrary(directory: directory, storage: storage, bundledStarter: bundled, isolatesProgress: true)
    }

    func index(of entry: MobileFavourites.Entry, in library: NeoLemmixMobileLibrary) -> Int? {
        guard entry.pack.hasPrefix(MobileCommunityPlaylistContent.neoPrefix) else { return nil }
        return library.communityIndex(pack: String(entry.pack.dropFirst(MobileCommunityPlaylistContent.neoPrefix.count)),
                                      level: entry.level, revision: entry.sourceFingerprint)
    }
}

extension MobileLibraryViewController {
    var communityNeoSource: MobileCommunityNeoSource? {
        guard let directory = neoLemmixDirectory else { return nil }
        let bundled = configuration == .ultimateLemmix && directory != NeoLemmixStarter.root() ? NeoLemmixStarter.source() : nil
        return .init(directory: directory, bundled: bundled, storage: storage)
    }

    nonisolated static func playlistLibrary(entries: [MobileFavourites.Entry], name: String, catalogue: MobileCatalogue,
                                           neo: MobileCommunityNeoSource?, lazy: Bool, singleRank: String? = nil) -> MobileListLibrary {
        let references = entries.compactMap(\.communityReference)
        let classic = references.filter { $0.identity.engine == .classic }
        let matching = MobileCommunityPlaylistContent.matchingEntries(classic, catalogue: catalogue)
        let classicEntries = Dictionary(zip(classic.map(\.identity), matching), uniquingKeysWith: { first, _ in first })
        let localEntries = entries.map { entry in
            guard let reference = entry.communityReference else { return entry }
            if reference.identity.engine == .neolemmix { return MobileCommunityPlaylistContent.neoEntry(reference) }
            return classicEntries[reference.identity].flatMap { $0 } ?? entry
        }
        let exactOrder = !references.isEmpty
        guard let neo, localEntries.contains(where: { $0.pack.hasPrefix(MobileCommunityPlaylistContent.neoPrefix) }),
              let source = try? neo.open() else {
            return MobileListLibrary(entries: localEntries, name: name, catalogue: catalogue,
                                     lazy: lazy && !exactOrder, singleRank: singleRank)
        }
        return MobileListLibrary(entries: localEntries, name: name, catalogue: catalogue, singleRank: singleRank) { entry in
            neo.index(of: entry, in: source).map { (source, $0) }
        }
    }

    func communityPlaylistPage() -> GameFrontEnd.Page {
        let menu = communityPlaylistMenu
        let profile = profiles.activeID
        switch route {
        case .communityPlaylists:
            let items = menu.following ? communityPlaylists.following(profile) : menu.items
            var rows: [GameFrontEnd.Action] = items.filter { !communityPlaylists.isHidden($0.id, profile: profile) }.map {
                .init("communityOpen.\($0.id.uuidString)", $0.label, enabled: !menu.busy)
            }
            if menu.unavailableFollow != nil { rows.append(.init("communityUnfollowUnavailable", L10n.text("Unfollow"))) }
            if !menu.following && menu.page > 0 { rows.append(.init("communityPrevious", L10n.text("Previous page"), enabled: !menu.busy)) }
            if !menu.following && menu.more { rows.append(.init("communityNext", L10n.text("Next page"), enabled: !menu.busy)) }
            let subtitle = menu.status.isEmpty ? (menu.following ? L10n.text("Following") : menu.query) : menu.status
            return .init(title: L10n.text("Community Playlists"), subtitle: subtitle,
                         rows: rows, details: rows.isEmpty && !menu.busy && menu.status.isEmpty ? [L10n.text("No playlists")] : [],
                         footer: [
                            .init("communityExit", L10n.text("Back"), backNavigation: true),
                            .init("communityScope", menu.following ? L10n.text("Browse") : L10n.text("Following"), enabled: !menu.busy),
                            .init("communityLink", L10n.text("Open link"), enabled: !menu.busy),
                            .init("communitySearch", L10n.text("Search"), enabled: !menu.busy, primary: true)
                         ], footerColumns: 2)
        case .communityPlaylistInput:
            let text = searchField.text ?? ""
            return .init(title: menu.input.title, subtitle: menu.status,
                         rows: [.init("communityField", text.isEmpty ? menu.input.placeholder : text, selected: true)],
                         footer: [.init("communityListBack", L10n.text("Back"), backNavigation: true),
                                  .init("communitySubmit", menu.input == .search ? L10n.text("Search") : L10n.text("Open"), primary: true)])
        case .communityPlaylist:
            guard let item = menu.selected else { return .init(title: L10n.text("Community Playlists")) }
            let following = communityPlaylists.following(profile).contains { $0.id == item.id }
            let playable = menu.resolved != nil && !menu.busy && collectionsBridge != nil
            return CommunityPlaylistArt.detail(item, following: following, playable: playable,
                checking: menu.checkingContent, canSaveCopy: collectionsBridge != nil && !menu.busy,
                contentAvailable: menu.resolved != nil,
                busy: menu.busy, confirmingReport: menu.confirmation == "report", status: menu.status)
        case let .communityPublication(id):
            let published = communityPlaylists.isPublished(id, profile: profile)
            let list = playlists.playlist(id)
            let initials = arcadeStore.records.profile(profile)?.initials ?? profiles.active.name
            var footer: [GameFrontEnd.Action] = [.init("communityPublishBack", L10n.text("Back"), backNavigation: true)]
            if published {
                footer += [
                    .init("communityShare", L10n.text("Share link")),
                    .init("communityWithdraw", menu.confirmation == "withdraw" ? L10n.text("Confirm unpublish") : L10n.text("Unpublish"),
                          enabled: !menu.busy, selected: menu.confirmation == "withdraw")
                ]
            }
            footer.append(.init("communityPublishNow", published ? L10n.text("Publish update") : L10n.text("Publish"),
                                enabled: list?.entries.isEmpty == false && !menu.busy, primary: true))
            return .init(title: L10n.text("Share playlist"), subtitle: list?.name ?? "",
                         details: [menu.status.isEmpty ? L10n.text("Publish the level list and your initials (\(initials)).") : menu.status],
                         footer: footer, footerColumns: 2)
        default: return .init(title: L10n.text("Community Playlists"))
        }
    }

    func handleCommunityPlaylist(_ action: String) -> Bool {
        let route = self.route
        switch action {
        case "communityPlaylists":
            communityPlaylistMenu = MobileCommunityPlaylistMenu()
            navigate(.communityPlaylists)
            loadCommunityPlaylists()
        case "communityExit":
            navigate(.rankings)
        case "communityListBack":
            communityPlaylistMenu.generation = UUID()
            communityPlaylistMenu.busy = false
            communityPlaylistMenu.status = ""
            communityPlaylistMenu.confirmation = nil
            navigate(.communityPlaylists)
        case "communitySearch", "communityLink":
            let searching = action == "communitySearch"
            communityPlaylistMenu.input = searching ? .search : .link
            communityPlaylistMenu.status = ""
            navigate(.communityPlaylistInput)
            searchField.text = searching ? communityPlaylistMenu.query : ""
            searchField.accessibilityLabel = communityPlaylistMenu.input.placeholder
            searchField.becomeFirstResponder()
            rebuild()
        case "communityField": searchField.becomeFirstResponder()
        case "communitySubmit": submitCommunityPlaylistInput()
        case "communityUnfollowUnavailable":
            if let item = communityPlaylistMenu.unavailableFollow {
                communityPlaylists.toggleFollow(item, profile: profiles.activeID)
                communityPlaylistMenu.unavailableFollow = nil
                communityPlaylistMenu.status = ""
                rebuild()
            }
        case "communityScope":
            communityPlaylistMenu.unavailableFollow = nil
            communityPlaylistMenu.following.toggle()
            communityPlaylistMenu.status = ""
            if communityPlaylistMenu.following { rebuild() } else { loadCommunityPlaylists() }
        case "communityPrevious", "communityNext":
            communityPlaylistMenu.page += action == "communityPrevious" ? -1 : 1
            loadCommunityPlaylists()
        case "communityFollow":
            if let item = communityPlaylistMenu.selected {
                communityPlaylists.toggleFollow(item.summary, profile: profiles.activeID)
                rebuild()
            }
        case "communityShare":
            if case let .communityPublication(id) = route { shareCommunityPlaylist(id) }
            else if let id = communityPlaylistMenu.selected?.id { shareCommunityPlaylist(id) }
        case "communityReport":
            if communityPlaylistMenu.confirmation == "report", let item = communityPlaylistMenu.selected {
                let profile = profiles.activeID
                runPlaylistRequest { [weak self] in
                    try await self?.communityPlaylists.report(item.id, profile: profile)
                    guard let self, self.route == .communityPlaylist, self.profiles.activeID == profile else { return }
                    self.communityPlaylistMenu.busy = false
                    self.navigate(.communityPlaylists)
                    if !self.communityPlaylistMenu.following { self.loadCommunityPlaylists() }
                }
            } else {
                communityPlaylistMenu.confirmation = "report"; rebuild()
            }
        case "communityCopy", "communityPlay": saveCommunityPlaylist(play: action == "communityPlay")
        case "communityPublishBack":
            if case let .communityPublication(id) = route { navigate(.playlist(id)) }
        case "communityPublishNow":
            if case let .communityPublication(id) = route { publishCommunityPlaylist(id) }
        case "communityWithdraw":
            if case let .communityPublication(id) = route {
                if communityPlaylistMenu.confirmation == "withdraw" {
                    let profile = profiles.activeID
                    runPlaylistRequest { [weak self] in
                        try await self?.communityPlaylists.withdraw(id, profile: profile)
                        guard let self, self.route == route, self.profiles.activeID == profile else { return }
                        self.communityPlaylistMenu.confirmation = nil
                        self.communityPlaylistMenu.status = L10n.text("Playlist unpublished")
                    }
                } else { communityPlaylistMenu.confirmation = "withdraw"; rebuild() }
            }
        default:
            if action.hasPrefix("communityOpen."), let id = UUID(uuidString: String(action.dropFirst("communityOpen.".count))) {
                openCommunityPlaylist(id)
            } else if action.hasPrefix("communityPublish."),
                      let id = UUID(uuidString: String(action.dropFirst("communityPublish.".count))) {
                communityPlaylistMenu.status = ""
                communityPlaylistMenu.confirmation = nil
                communityPlaylistMenu.generation = UUID()
                communityPlaylistMenu.busy = false
                navigate(.communityPublication(id))
            } else { return false }
        }
        return true
    }

    func submitCommunityPlaylistInput() {
        guard route == .communityPlaylistInput else { return }
        let value = searchField.text ?? ""
        searchField.resignFirstResponder()
        switch communityPlaylistMenu.input {
        case .search:
            communityPlaylistMenu.query = value
            communityPlaylistMenu.page = 0
            communityPlaylistMenu.following = false
            navigate(.communityPlaylists)
            loadCommunityPlaylists()
        case .link:
            guard let id = communityPlaylists.linkID(value) else {
                communityPlaylistMenu.status = CommunityPlaylistError.invalidLink.localizedDescription
                rebuild()
                return
            }
            communityPlaylistMenu.status = ""
            navigate(.communityPlaylists)
            openCommunityPlaylist(id)
        }
    }

    private func loadCommunityPlaylists() {
        let query = communityPlaylistMenu.query
        let page = communityPlaylistMenu.page
        runPlaylistRequest { [weak self] in
            guard let self else { return }
            let result = try await self.communityPlaylists.browse(query: query, page: page)
            guard self.route == .communityPlaylists, self.communityPlaylistMenu.query == query,
                  self.communityPlaylistMenu.page == page else { return }
            self.communityPlaylistMenu.items = result.playlists
            self.communityPlaylistMenu.more = result.hasMore
        }
    }

    func openCommunityPlaylistLink(_ id: UUID) {
        guard communityPlaylists.available else { return }
        switch route {
        case .firstPlayer, .telemetryConsent, .effectsWelcome:
            pendingCommunityPlaylist = id
            return
        default: break
        }
        guard game == nil, !preparingCloudLevel, !deskClockBlocksInput else {
            pendingCommunityPlaylist = id
            return
        }
        pendingCommunityPlaylist = nil
        communityPlaylistMenu = MobileCommunityPlaylistMenu()
        navigate(.communityPlaylists)
        openCommunityPlaylist(id)
    }

    private func openCommunityPlaylist(_ id: UUID) {
        let profile = profiles.activeID
        guard !communityPlaylists.isHidden(id, profile: profile) else { return }
        communityPlaylistMenu.unavailableFollow = nil
        runPlaylistRequest { [weak self] in
            guard let self else { return }
            let item: CommunityPlaylist
            do { item = try await self.communityPlaylists.open(id) }
            catch CommunityPlaylistError.unavailable {
                if self.route == .communityPlaylists, self.communityPlaylistMenu.following, self.profiles.activeID == profile {
                    self.communityPlaylistMenu.unavailableFollow = self.communityPlaylists.following(profile).first { $0.id == id }
                }
                throw CommunityPlaylistError.unavailable
            }
            guard self.route == .communityPlaylists, self.profiles.activeID == profile else { return }
            self.communityPlaylists.refreshFollow(item.summary, profile: profile)
            self.communityPlaylistMenu.selected = item
            self.communityPlaylistMenu.status = ""
            self.communityPlaylistMenu.resolved = nil
            let hasSequel = item.entries.contains { [.lemmings2, .lemmings3].contains($0.identity.engine) }
            self.communityPlaylistMenu.checkingContent = self.catalogue != nil && !hasSequel
            self.navigate(.communityPlaylist)
            if !hasSequel, let catalogue = self.catalogue {
                let ports = catalogue.portsRoot, fan = catalogue.fanFolders, neo = self.communityNeoSource
                let result = await Task.detached(priority: .utility) { () -> [MobileFavourites.Entry]? in
                    let classic = item.entries.filter { $0.identity.engine == .classic }
                    guard let resolved = try? MobileCommunityPlaylistContent.localEntries(classic,
                                catalogue: MobileCatalogue(portsRoot: ports, fanFolders: fan)) else { return nil }
                    let sources = Dictionary(uniqueKeysWithValues: zip(classic.map(\.identity), resolved))
                    let neoLibrary = item.entries.contains { $0.identity.engine == .neolemmix } ? try? neo?.open() : nil
                    var entries: [MobileFavourites.Entry] = []
                    for level in item.entries {
                        if let entry = sources[level.identity] { entries.append(entry); continue }
                        guard level.identity.engine == .neolemmix, let neo, let neoLibrary else { return nil }
                        let entry = MobileCommunityPlaylistContent.neoEntry(level)
                        guard neo.index(of: entry, in: neoLibrary) != nil else { return nil }
                        entries.append(entry)
                    }
                    return entries
                }.value
                guard self.route == .communityPlaylist, self.communityPlaylistMenu.selected?.id == id,
                      self.profiles.activeID == profile else { return }
                self.communityPlaylistMenu.resolved = result
                self.communityPlaylistMenu.checkingContent = false
            }
        }
    }

    private func saveCommunityPlaylist(play: Bool) {
        guard let item = communityPlaylistMenu.selected, collectionsBridge != nil, !communityPlaylistMenu.busy else { return }
        let entries: [MobileFavourites.Entry]
        if play {
            guard let resolved = communityPlaylistMenu.resolved else { return }
            entries = resolved
        } else {
            entries = item.entries.map(MobileFavourites.Entry.init(communityReference:))
        }
        let profile = profiles.activeID
        let old = play ? communityPlaylists.copyID(item, profile: profile).flatMap(playlists.playlist) : nil
        let matching = old.flatMap { list in
            list.name == item.name && list.entries == entries
                && list.entries.map(\.sourceFingerprint) == entries.map(\.sourceFingerprint) ? list.id : nil
        }
        guard let id = matching ?? playlists.create(name: item.name, entries: entries) else {
            communityPlaylistMenu.status = L10n.text("Playlist not saved")
            rebuild()
            return
        }
        if play {
            guard let run = playlists.startRun(id, shuffle: false) else { return }
            savePlaylists()
            guard playlists.run?.id == run.id else { return }
            communityPlaylists.rememberCopy(id, of: item, profile: profile)
            openList(run.entries, name: run.name, back: .communityPlaylist, run: run)
        } else {
            savePlaylists()
            communityPlaylistMenu.status = playlists.playlist(id) == nil ? L10n.text("Playlist not saved") : L10n.text("Playlist saved")
            rebuild()
        }
    }

    private func publishCommunityPlaylist(_ id: UUID) {
        guard let list = playlists.playlist(id), let catalogue else { return }
        let profile = profiles.activeID
        let creator = arcadeStore.records.profile(profile)?.initials ?? profiles.active.name
        let ports = catalogue.portsRoot, fan = catalogue.fanFolders, neo = communityNeoSource
        runPlaylistRequest { [weak self] in
            let entries = try await Task.detached(priority: .utility) {
                let isNeo: (MobileFavourites.Entry) -> Bool = { $0.pack.hasPrefix(MobileCommunityPlaylistContent.neoPrefix) }
                let classic = list.entries.filter { $0.communityReference == nil && !isNeo($0) }
                let refs = try MobileCommunityPlaylistContent.publication(classic, catalogue: MobileCatalogue(portsRoot: ports, fanFolders: fan))
                let sources = Dictionary(zip(classic, refs), uniquingKeysWith: { first, _ in first })
                let neoLibrary = list.entries.contains(where: isNeo) ? try neo?.open() : nil
                return try list.entries.map { entry in
                    if let reference = entry.communityReference { return reference }
                    if let value = sources[entry] { return value }
                    guard let neo, let neoLibrary, let index = neo.index(of: entry, in: neoLibrary) else {
                        throw CommunityPlaylistError.contentUnavailable
                    }
                    return neoLibrary.communityLevel(at: index)
                }
            }.value
            guard let self, self.route == .communityPublication(id), self.profiles.activeID == profile else { return }
            _ = try await self.communityPlaylists.publish(id: id, name: list.name, creator: creator, entries: entries, profile: profile)
            self.communityPlaylistMenu.status = L10n.text("Playlist published")
        }
    }

    private func shareCommunityPlaylist(_ id: UUID) {
        guard let link = communityPlaylists.link(id) else { return }
        #if os(iOS)
        let sheet = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(sheet, animated: true)
        #else
        communityPlaylistMenu.status = id.uuidString.lowercased()
        #endif
        rebuild()
    }

    private func runPlaylistRequest(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !communityPlaylistMenu.busy else { return }
        let generation = UUID()
        communityPlaylistMenu.generation = generation
        communityPlaylistMenu.busy = true
        communityPlaylistMenu.status = L10n.text("Loading…")
        let caller = route
        rebuild()
        Task { [weak self] in
            guard let self else { return }
            do {
                try await operation()
                guard self.communityPlaylistMenu.generation == generation else { return }
                if self.communityPlaylistMenu.status == L10n.text("Loading…") { self.communityPlaylistMenu.status = "" }
            } catch {
                guard self.communityPlaylistMenu.generation == generation, self.route == caller else { return }
                self.communityPlaylistMenu.status = error.localizedDescription
            }
            self.communityPlaylistMenu.busy = false
            self.rebuild()
        }
    }
}
#endif
