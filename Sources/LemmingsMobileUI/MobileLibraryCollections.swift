#if os(iOS) || os(tvOS)
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import UIKit

/// Collections, playlists and playlist runs, as the Mac library offers them.
extension MobileLibraryViewController {
    // MARK: - Pages

    private var personalPlaylists: [MobilePlaylist] {
        playlists.playlists.filter { starterRoute($0.id) == nil }
    }

    private func starterRoute(_ id: UUID) -> StarterPlaylistRoute? {
        StarterPlaylistCatalogue.routes.first { $0.id == id }
    }

    func collectionsPage(subtitle: String) -> GameFrontEnd.Page {
        var rows: [GameFrontEnd.Action] = [
            .init("playlists", L10n.text("Playlists")),
            .init("favourites", L10n.text("Favourites  \(favourites.entries.count)"), enabled: !favourites.entries.isEmpty),
            .init("recents", L10n.text("Recently played  \(recents.entries.count)"), enabled: !recents.entries.isEmpty),
            .init("shortGames", L10n.text("Short games")),
            .init("progression", L10n.text("Progression playlists")),
            .init("shuffleAll", L10n.text("Shuffle all"), enabled: catalogue?.packs(in: .fan).isEmpty == false),
        ]
        if !CreatorSpotlight.published().isEmpty {
            rows.insert(.init("creatorSpotlights", L10n.text("Creator Spotlight")), at: 1)
        }
        var footer = [GameFrontEnd.Action("home", L10n.text("Back"))]
        if let run = playlists.run {
            footer.append(.init("runResume", L10n.text("Resume \(run.name)  \(run.position + 1)/\(run.entries.count)"), primary: true))
        }
        return .init(title: L10n.text("Collections"), subtitle: subtitle, rows: rows, footer: footer)
    }

    func creatorSpotlightsPage(subtitle: String) -> GameFrontEnd.Page {
        .init(title: L10n.text("Creator Spotlight"), subtitle: subtitle,
              rows: CreatorSpotlight.published().map { .init("spotlight.\($0.month)", $0.title, enabled: !loading) },
              footer: [.init("creatorSpotlightsBack", L10n.text("Back"), backNavigation: true)])
    }

    func playlistsPage(subtitle: String) -> GameFrontEnd.Page {
        // Every route stays listed. An incomplete route shows available/total.
        let starters = catalogue == nil ? [] : StarterPlaylistCatalogue.routes
        let collections = starters.filter { $0.kind == .collection }
        let journeys = starters.filter { $0.kind == .tinyJourney }
        let curated = (journeys + collections).map { route in
            let count = catalogue.map { MobileStarterPlaylists.countLabel(for: route, in: $0) } ?? "\(route.identities.count)"
            return GameFrontEnd.Action("list." + route.id.uuidString, route.title + "  " + count)
        }
        let personal = personalPlaylists.map { list in
            GameFrontEnd.Action("list." + list.id.uuidString, list.name + "  \(list.entries.count)")
        }
        let rows = curated + personal + [.init("listNew", L10n.text("New playlist"), primary: curated.isEmpty && personal.isEmpty)]
        var page = GameFrontEnd.Page(title: L10n.text("Playlists"), subtitle: subtitle, rows: rows,
                                     footer: [.init("collections", L10n.text("Back"))])
        if let first = collections.first { page.rowHeadings["list." + first.id.uuidString] = L10n.text("Starter collections") }
        if let first = journeys.first { page.rowHeadings["list." + first.id.uuidString] = L10n.text("Tiny journeys") }
        if !curated.isEmpty { page.rowHeadings[personal.first?.id ?? "listNew"] = L10n.text("Your playlists") }
        return page
    }

    func playlistPage(_ id: UUID, subtitle: String) -> GameFrontEnd.Page {
        if let starter = starterRoute(id) { return starterPlaylistPage(starter, subtitle: subtitle) }
        guard let list = playlists.playlist(id) else { return playlistsPage(subtitle: subtitle) }
        if let draft = nameDraft {
            return .init(title: L10n.text("Rename"), subtitle: subtitle,
                         rows: [.init("nameField", L10n.text("Name: \(draft.uppercased())_"), selected: true)],
                         footer: [.init("nameCancel", L10n.text("Cancel")), .init("nameDone", L10n.text("Done"), primary: true)])
        }
        // Entries whose pack or level is gone stay listed, so the player can remove them.
        var titles = [Int: String]()
        if let catalogue {
            let shown = MobileListLibrary(entries: list.entries, name: list.name, catalogue: catalogue)
            for (offset, index) in shown.entryIndices.enumerated() { titles[index] = shown.levels[offset].title }
            if communityNeoSource != nil {
                for (index, entry) in list.entries.enumerated() where entry.pack.hasPrefix(MobileCommunityPlaylistContent.neoPrefix) {
                    titles[index] = entry.title ?? entry.level
                }
            }
        }
        if let checked = checkedCommunityPlaylist, checked.id == id {
            for (index, entry) in list.entries.enumerated() where entry.communityReference != nil && checked.entries.contains(entry) {
                titles[index] = entry.title ?? entry.level
            }
        }
        let tribes = Lemmings2ShortPlayMobileLibrary.matches(list.entries)
        if tribes, store?.resolvedDataDirectory(for: .lemmings2) != nil {
            for (index, entry) in list.entries.enumerated() { titles[index] = entry.title ?? entry.level }
        }
        let rows = list.entries.enumerated().map { index, entry -> GameFrontEnd.Action in
            let title: String
            if let available = titles[index] { title = "\(index + 1)  " + available }
            else if let reference = entry.communityReference {
                title = ["\(index + 1)  " + reference.levelName, reference.packName, L10n.text("Unavailable")].joined(separator: "  ·  ")
            } else { title = L10n.text("\(index + 1)  Unavailable") }
            return .init("entry.\(index)", title, enabled: true, selected: playlistSelection == index)
        }
        let playable = !list.entries.isEmpty && (tribes ? store?.resolvedDataDirectory(for: .lemmings2) != nil : titles.count == list.entries.count)
        var footer: [GameFrontEnd.Action] = [.init("listPlay", L10n.text("Play"), enabled: playable, primary: true)]
        if !tribes && list.entries.count > 1 {
            footer.append(.init("listShuffle", L10n.text("Shuffle"), enabled: playable))
        }
        if let selected = playlistSelection, list.entries.indices.contains(selected) {
            if list.entries.count > 1 {
                footer.append(.init("entryUp", L10n.text("Up"), enabled: selected > 0))
                footer.append(.init("entryDown", L10n.text("Down"), enabled: selected + 1 < list.entries.count))
            }
            footer.append(.init("entryRemove", L10n.text("Remove")))
        }
        if communityPlaylists.available, !list.entries.isEmpty || communityPlaylists.isPublished(id, profile: profiles.activeID) {
            footer.append(.init("communityPublish.\(id.uuidString)", L10n.text("Share playlist")))
        }
        footer += [.init("listRename", L10n.text("Rename")),
                   .init("listDelete", confirmingDelete ? L10n.text("Confirm delete") : L10n.text("Delete"), selected: confirmingDelete),
                   .init("playlists", L10n.text("Back"))]
        return .init(title: list.name, subtitle: subtitle.isEmpty ? L10n.plural("count.levels", count: list.entries.count, one: "%ld level", other: "%ld levels") : subtitle,
                     rows: rows, footer: footer)
    }

    private func starterPlaylistPage(_ route: StarterPlaylistRoute, subtitle: String) -> GameFrontEnd.Page {
        guard let resolution = starterResolution, resolution.route.id == route.id else {
            return .init(title: route.title, subtitle: subtitle,
                         footer: [.init("playlists", L10n.text("Back")),
                                  .init("starterPlay", L10n.text("Play"), enabled: false, primary: true)])
        }
        // Missing levels stay in place, greyed out, so the route shows what it still needs.
        let rows = zip(route.identities, resolution.entries).enumerated().map { index, pair -> GameFrontEnd.Action in
            let (identity, entry) = pair
            if let title = entry?.title { return .init("starterLevel.\(index)", "\(index + 1)  " + title) }
            let label = StarterPlaylistRoute.placeholder(for: identity)
            return .init("starterLevel.\(index)", "\(index + 1)  " + label.title + "  ·  " + label.source, enabled: false)
        }
        let primary: GameFrontEnd.Action
        let offersData = !resolution.isComplete && resolution.needsOfficialData
            && MobileResourceAccess.isStore && MobileResourceAccess.library != nil
        if offersData {
            #if os(iOS)
            primary = .init("starterDownload", GameAssetPack.actionTitle, enabled: !loading, primary: true)
            #else
            // Apple TV receives game data by transfer, so it opens Game Data rather than downloading.
            primary = .init("data", L10n.text("Game Data"), enabled: !loading, primary: true)
            #endif
        } else {
            primary = .init("starterPlay", L10n.text("Play"), enabled: resolution.isComplete && collectionsBridge != nil, primary: true)
        }
        let count = resolution.isComplete ? "" : "  \(resolution.availableCount)/\(resolution.entries.count)"
        return .init(title: route.title + count, subtitle: subtitle, rows: rows,
                     footer: [.init("playlists", L10n.text("Back")), primary])
    }

    func addToPlaylistPage(subtitle: String) -> GameFrontEnd.Page {
        var rows = personalPlaylists.map { GameFrontEnd.Action("add." + $0.id.uuidString, $0.name + "  \($0.entries.count)") }
        rows.append(.init("addNew", L10n.text("New playlist")))
        return .init(title: L10n.text("Add to playlist"), subtitle: subtitle, rows: rows, footer: [.init("addPlaylistBack", L10n.text("Back"))])
    }

    // MARK: - Actions

    /// Handles the collection and playlist actions. Returns false for any other action.
    func handleCollections(_ id: String) -> Bool {
        switch id {
        case "collections": navigate(.collections)
        case "creatorSpotlights":
            navigate(.creatorSpotlights)
        case "creatorSpotlightsBack": navigate(previousRoute == .play ? .play : .collections)
        case _ where id.hasPrefix("spotlight."):
            guard route == .creatorSpotlights, !loading,
                  let month = Int(id.dropFirst("spotlight.".count)),
                  let issue = CreatorSpotlight.published().first(where: { $0.month == month }) else { return true }
            let entries = issue.levels.map {
                MobileFavourites.Entry(pack: $0.packID, level: $0.key, sourceFingerprint: $0.archiveSHA256)
            }
            openList(entries, name: issue.title, back: .creatorSpotlights, singleRank: L10n.text("Level"))
        case "shortGames": openShortGames()
        case "shortPlay": playShortGame()
        case "players": navigate(.players)
        case "fanBack": navigate(.family(.fan))
        case "shuffleAll": shuffleBackID = route == .collections ? "collections" : "fanBack"; beginShuffleAll()
        case "shuffleStart": startShuffleAll()
        case "playerNew": newPlayer()
        case "playerRename": beginRenamingPlayer()
        case "playerDelete": deleteActivePlayer()
        case "playerDeleteCancel": confirmingDelete = false; rebuild()
        case "playerPortrait": cyclePlayerPortrait()
        case "favourites": openList(favourites.entries, name: "Favourites", back: .collections)
        case "recents": openList(recents.entries, name: "Recently played", back: .collections)
        case "playlists": navigate(.playlists)
        case "listNew": if let created = playlists.create(name: L10n.text("Playlist \(personalPlaylists.count + 1)")) { savePlaylists(); openPlaylist(created) }
        case "addPlaylist": navigate(.addToPlaylist)
        case "addNew": addCurrentLevel(to: playlists.create(name: L10n.text("Playlist \(personalPlaylists.count + 1)")))
        case "random": makeRandomPlaylist()
        case "runResume": resumeRun()
        case "starterPlay": playStarterPlaylist()
        case "starterDownload":
            guard let id = openPlaylistID else { return true }
            downloadGameAssets(cancelReturn: .playlist(id), installedReturn: .playlists)
        case _ where id.hasPrefix("starterLevel."): break
        case "listPlay": playPlaylist(shuffle: false)
        case "listShuffle": playPlaylist(shuffle: true)
        case "entryUp", "entryDown": moveSelectedEntry(id == "entryUp" ? -1 : 1)
        case "entryRemove": removeSelectedEntry()
        case "listRename": beginNaming()
        case "nameField": if nameDraft != nil { searchField.becomeFirstResponder() }
        case "nameCancel": endNaming(commit: false)
        case "nameDone": endNaming(commit: true)
        case "listDelete": deleteSelectedPlaylist()
        default:
            if id.hasPrefix("shortSelect.") {
                let selection = String(id.dropFirst("shortSelect.".count))
                if shortGamesEntries[selection] != nil || (selection == "easy-puzzles" && !EasyPuzzleCatalogue.puzzles.isEmpty) { shortGamesSelection = selection; rebuild() }
            }
            else if id.hasPrefix("player."), case let key = String(id.dropFirst(7)), profiles.players.contains(where: { $0.id == key }) { switchPlayer(key) }
            else if id.hasPrefix("list."), let uuid = UUID(uuidString: String(id.dropFirst(5))) { openPlaylist(uuid) }
            else if id.hasPrefix("add."), let uuid = UUID(uuidString: String(id.dropFirst(4))) { addCurrentLevel(to: uuid) }
            else if id.hasPrefix("entry."), let index = Int(id.dropFirst(6)) {
                playlistSelection = playlistSelection == index ? nil : index
                rebuild()
            } else { return false }
        }
        return true
    }

    func savePlaylists() { saveSharedCollections() }

    private func openPlaylist(_ id: UUID) {
        playlistSelection = nil
        confirmingDelete = false
        starterResolution = nil
        checkedCommunityPlaylist = nil
        navigate(.playlist(id))
        guard let catalogue else { return }
        guard let starter = starterRoute(id) else {
            if let list = playlists.playlist(id), list.entries.contains(where: { $0.communityReference != nil }) {
                checkCommunityPlaylist(list, catalogue: catalogue)
            }
            return
        }
        let ports = catalogue.portsRoot, fan = catalogue.fanFolders
        let owner = profiles.activeID, scope = hotSeat?.scope
        loading = true
        rebuild()
        learningTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                try MobileStarterPlaylists.resolve(starter, portsRoot: ports, fanFolders: fan)
            }
            let playlist = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            guard let self, !Task.isCancelled, route == .playlist(id),
                  profiles.activeID == owner, hotSeat?.scope == scope else { return }
            learningTask = nil; loading = false
            starterResolution = playlist
            if playlist == nil { notice = L10n.text("Matching game data unavailable") }
            rebuild()
        }
    }

    private func checkCommunityPlaylist(_ list: MobilePlaylist, catalogue: MobileCatalogue) {
        let ports = catalogue.portsRoot, fan = catalogue.fanFolders, neo = communityNeoSource
        let owner = profiles.activeID, scope = hotSeat?.scope
        loading = true
        rebuild()
        learningTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                Self.playlistLibrary(entries: list.entries, name: list.name,
                    catalogue: MobileCatalogue(portsRoot: ports, fanFolders: fan),
                    neo: neo, lazy: false).entryIndices
            }
            let indices = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self, !Task.isCancelled, route == .playlist(list.id),
                  profiles.activeID == owner, hotSeat?.scope == scope else { return }
            checkedCommunityPlaylist = (list.id, Set(indices.map { list.entries[$0] }))
            learningTask = nil
            loading = false
            rebuild()
        }
    }

    private var openPlaylistID: UUID? {
        if case let .playlist(id) = route { return id }
        return nil
    }

    private var editablePlaylistID: UUID? {
        openPlaylistID.flatMap { starterRoute($0) == nil ? $0 : nil }
    }

    private func moveSelectedEntry(_ offset: Int) {
        guard let id = editablePlaylistID, let selected = playlistSelection else { return }
        playlists.move(at: selected, by: offset, in: id)
        playlistSelection = selected + offset
        savePlaylists()
        rebuild()
    }

    private func removeSelectedEntry() {
        guard let id = editablePlaylistID, let selected = playlistSelection else { return }
        playlists.remove(at: selected, from: id)
        playlistSelection = nil
        savePlaylists()
        rebuild()
    }

    /// The first tap asks for confirmation. A second tap deletes the playlist and its saved run.
    private func deleteSelectedPlaylist() {
        guard let id = editablePlaylistID else { return }
        if communityPlaylists.isPublished(id, profile: profiles.activeID) {
            notice = L10n.text("Unpublish this playlist before deleting it.")
            rebuild()
            return
        }
        if !confirmingDelete { confirmingDelete = true; rebuild(); return }
        playlists.delete(id)
        savePlaylists()
        confirmingDelete = false
        navigate(.playlists)
    }

    private func beginNaming() {
        guard let id = editablePlaylistID, let list = playlists.playlist(id) else { return }
        nameDraft = list.name
        searchField.text = list.name
        searchField.becomeFirstResponder()
        rebuild()
    }

    private func endNaming(commit: Bool) {
        searchField.resignFirstResponder()
        if renamingPlayer {
            finishProfileNaming(commit: commit)
            return
        }
        if commit, let id = editablePlaylistID, let draft = nameDraft { playlists.rename(id, to: draft); savePlaylists() }
        nameDraft = nil
        searchField.text = searchQuery
        rebuild()
    }

    // MARK: - Adding levels

    func playlistEntryForSelection(_ index: Int) -> MobileFavourites.Entry? {
        guard let library, library.levels.indices.contains(index) else { return nil }
        if let neo = library as? NeoLemmixMobileLibrary, !neo.unavailableIndices.contains(index) {
            return MobileCommunityPlaylistContent.neoEntry(neo.communityLevel(at: index))
        }
        if let list = library as? MobileListLibrary, let source = list.resolvedOrigin(of: index),
           let neo = source.library as? NeoLemmixMobileLibrary {
            return MobileCommunityPlaylistContent.neoEntry(neo.communityLevel(at: source.index))
        }
        guard let identity = favouriteIdentity(index) else { return nil }
        return .init(pack: identity.pack, level: identity.level, title: library.levels[index].title)
    }

    private func addCurrentLevel(to id: UUID?) {
        guard let id, starterRoute(id) == nil, let entry = playlistEntryForSelection(selectedIndex) else { return }
        let added = playlists.add(entry, to: id)
        savePlaylists()
        notice = added ? L10n.text("ADDED") : L10n.text("ALREADY IN PLAYLIST")
        navigate(.levels)
        notice = ""
        rebuild()
    }

    /// Ten distinct levels from the open pack, in a random order.
    private func makeRandomPlaylist() {
        guard let library, currentPack != nil, library.levels.count > 1 else { return }
        let pool = library.levels.indices.compactMap { index in
            favouriteIdentity(index).map { MobileFavourites.Entry(pack: $0.pack, level: $0.level, title: library.levels[index].title) }
        }
        let picks = MobilePlaylistStore.random(10, from: pool, seed: UInt64.random(in: 0...UInt64.max))
        let name = L10n.text("Random 10 \((currentPack?.title ?? ""))")
        guard let created = playlists.create(name: name, entries: picks) else { return }
        savePlaylists()
        openPlaylist(created)
    }

    // MARK: - Lists and runs

    /// Opens a list of levels from any packs as the current library.
    func openList(_ entries: [MobileFavourites.Entry], name: String, back: Route, run: MobilePlaylistRun? = nil, position: Int = 0,
                  checkpoint: MobileCheckpointEnvelope? = nil, startImmediately: Bool = false,
                  restoringMatchingCheckpoint: Bool = false, singleRank: String? = nil,
                  beforeInstall: (() -> Bool)? = nil) {
        if let run, Lemmings2ShortPlayMobileLibrary.matches(entries) {
            openTribesShortRun(run, back: back, position: position, checkpoint: checkpoint, startImmediately: startImmediately)
            return
        }
        guard let catalogue else { return }
        // A long list shows its titles without opening every pack.
        let lazy = run != nil || (entries.count > 100 && entries.allSatisfy { $0.title != nil })
        let ports = catalogue.portsRoot, fan = listFanFolders(for: run, catalogue: catalogue)
        let sequels = catalogue.sequelStore
        let neo = communityNeoSource
        let isPortable = entries.contains { $0.communityReference != nil || $0.pack.hasPrefix(MobileCommunityPlaylistContent.neoPrefix) }
        openLibrary({
            Self.playlistLibrary(entries: entries, name: name, catalogue: MobileCatalogue(portsRoot: ports, fanFolders: fan, sequelStore: sequels),
                                 neo: neo, lazy: lazy, singleRank: singleRank)
        }) { [self] opened in
            guard let list = opened as? MobileListLibrary, !list.levels.isEmpty else {
                if back == .creatorSpotlights || isPortable { notice = L10n.text("Matching game data unavailable") }
                rebuild()
                return
            }
            if isPortable, list.entryIndices != Array(entries.indices) {
                notice = L10n.text("Matching game data unavailable")
                rebuild()
                return
            }
            if let beforeInstall, !beforeInstall() { rebuild(); return }
            library = list
            currentPack = nil
            activeRun = run
            previewLoader = MobileMenuPreviewLoader {
                Self.playlistLibrary(entries: entries, name: name, catalogue: MobileCatalogue(portsRoot: ports, fanFolders: fan, sequelStore: sequels),
                                     neo: neo, lazy: lazy, singleRank: singleRank)
            }
            selectedIndex = min(position, list.levels.count - 1)
            selectedPreview = nil
            browserShown = false
            levelsBackRoute = back
            navigate(.levels)
            if startImmediately {
                startLevel(selectedIndex, checkpoint: checkpoint, restoringMatchingCheckpoint: restoringMatchingCheckpoint)
            } else { selectLevel(selectedIndex) }
        }
    }

    private func playPlaylist(shuffle: Bool) {
        guard let id = editablePlaylistID, let list = playlists.playlist(id) else { return }
        if list.entries.contains(where: { $0.communityReference != nil }) {
            let previous = playlists, owner = profiles.activeID, scope = hotSeat?.scope
            var next = previous
            guard !loading, let run = next.startRun(id, shuffle: shuffle), collectionsBridge != nil else { return }
            openList(run.entries, name: run.name, back: .playlist(id), run: run) { [weak self] in
                guard let self, profiles.activeID == owner, hotSeat?.scope == scope, playlists == previous else { return false }
                playlists = next
                savePlaylists()
                return playlists.run?.id == run.id
            }
            return
        }
        guard let run = playlists.startRun(id, shuffle: shuffle) else { return }
        savePlaylists()
        openList(run.entries, name: run.name, back: .playlist(id), run: run)
    }

    private func playStarterPlaylist() {
        guard !loading, collectionsBridge != nil, let id = openPlaylistID,
              let starterPlaylist = starterResolution?.playlist, starterPlaylist.id == id,
              let run = playlists.startStarterRun(starterPlaylist) else { return }
        savePlaylists()
        guard playlists.run?.id == run.id else { rebuild(); return }
        openList(run.entries, name: run.name, back: .playlist(id), run: run, startImmediately: true)
    }

    func isStarterPlaylistRun(_ run: MobilePlaylistRun?) -> Bool {
        run?.playlist.flatMap(starterRoute) != nil
    }

    private func listFanFolders(for run: MobilePlaylistRun?, catalogue: MobileCatalogue) -> [URL] {
        isStarterPlaylistRun(run) ? [] : catalogue.fanFolders
    }

    func resumeRun() {
        guard let run = playlists.run, let catalogue else { return }
        if Lemmings2ShortPlayMobileLibrary.matches(run.entries) {
            openTribesShortRun(run, back: .collections, position: run.position, checkpoint: pendingCheckpoint, startImmediately: true)
            return
        }
        let owner = profiles.activeID, scope = hotSeat?.scope
        learningTask?.cancel()
        learningTask = Task { [weak self] in
            guard let self, let checkpointStore else { return }
            do {
                let checkpoint = try await checkpointStore.load(owner: owner, scope: scope)
                guard !Task.isCancelled, profiles.activeID == owner, hotSeat?.scope == scope else { return }
                let sources = MobileCatalogue(portsRoot: catalogue.portsRoot, fanFolders: listFanFolders(for: run, catalogue: catalogue),
                                              sequelStore: catalogue.sequelStore)
                let queue = Self.playlistLibrary(entries: run.entries, name: run.name, catalogue: sources,
                                                 neo: communityNeoSource, lazy: true)
                guard queue.entryIndices == Array(run.entries.indices) else { throw CommunityPlaylistError.contentUnavailable }
                let identifier = try queue.checkpointLevelIdentifier(at: run.position)
                let matching = checkpoint.flatMap {
                    checkpointMatchesSession($0) && $0.matchesJourney(runID: run.id, position: run.position,
                        levelIdentifier: identifier) ? $0 : nil
                }
                openList(run.entries, name: run.name, back: .collections, run: run, position: run.position,
                         checkpoint: matching, startImmediately: true, restoringMatchingCheckpoint: true)
            } catch { notice = error.localizedDescription; rebuild() }
        }
    }

    /// Records a level start in Recently played and moves a running playlist forward.
    func levelStarted(_ index: Int) -> Bool {
        let startingRun = activeRun
        if let identity = favouriteIdentity(index) {
            recents.record(.init(pack: identity.pack, level: identity.level))
            saveSharedCollections()
        }
        if activeRun != nil {
            playlists.advance(to: index)
            savePlaylists()
            activeRun = playlists.run
        }
        if let startingRun, isStarterPlaylistRun(startingRun),
           activeRun?.id != startingRun.id || activeRun?.position != index {
            selectedIndex = startingRun.position
            if notice.isEmpty { notice = L10n.text("Playlist not saved") }
            return false
        }
        return true
    }

    /// The run finished or the player left it. Nothing remains to resume.
    func finishRunIfNeeded(afterLast index: Int) {
        guard activeRun != nil, let count = library?.levels.count, index + 1 >= count else { return }
        playlists.endRun()
        savePlaylists()
        activeRun = nil
    }

    // MARK: - Shuffle all

    func shuffleAllPage(subtitle: String) -> GameFrontEnd.Page {
        var details: [String] = []
        if shuffleScanning { details = [L10n.text("Counting levels...")] }
        else if let pool = shufflePool { details = [L10n.plural("count.levels", count: pool.entries.count, one: "%ld level", other: "%ld levels"), L10n.plural("count.packs", count: pool.packs, one: "%ld pack", other: "%ld packs")] }
        else { details = [L10n.text("Fan levels are not available.")] }
        return .init(title: L10n.text("Shuffle all"), subtitle: subtitle, details: details,
                     footer: [.init(shuffleBackID, L10n.text("Back")),
                              .init("shuffleStart", L10n.text("Start"), enabled: !shuffleScanning && (shufflePool?.entries.isEmpty == false),
                                    primary: true)])
    }

    /// Counts the installed fan levels away from the main thread, then offers to start.
    func beginShuffleAll() {
        guard let catalogue, !shuffleScanning else { return }
        shuffleScanning = true
        shufflePool = nil
        navigate(.shuffleAll)
        let ports = catalogue.portsRoot, folders = catalogue.fanFolders
        shuffleTask = Task {
            let worker = Task.detached(priority: .utility) {
                MobileCatalogue(portsRoot: ports, fanFolders: folders).fanPool()
            }
            let pool = await withTaskCancellationHandler {
                await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, game == nil else { return }
            shuffleTask = nil
            shufflePool = pool
            shuffleScanning = false
            if route == .shuffleAll { rebuild() }
        }
    }

    private func startShuffleAll() {
        guard let pool = shufflePool, let run = playlists.startShuffleAll(pool.entries) else { return }
        savePlaylists()
        openList(run.entries, name: run.name, back: .family(.fan), run: run)
    }
}
#endif
