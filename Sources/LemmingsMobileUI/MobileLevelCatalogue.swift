import Foundation
import LemmingsAppCore
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit

struct MobileCataloguePersonalProgress {
    enum Source {
        case classicFan(archive: URL, entries: [ClassicFanPack.Entry], archiveRevisionPrefix: String? = nil)
        case sequelFan(addresses: [FanProgressAddress.Sequel])
        case campaign(gameID: String, packID: String, levelIDs: [String])
    }

    static func clearedIndices(records: ArcadeRecords, profileID: String, source: Source,
                               soloLegacyCleared: Set<Int> = []) -> Set<Int> {
        let indexForConditions: (TrolleyConditions) -> Int?
        switch source {
        case let .classicFan(archive, entries, revision):
            let catalogueID = ClassicFanPack.catalogueID(archive)
            var indices: [String: Int] = [:]
            for (index, entry) in entries.enumerated() {
                indices[entry.key] = index
                indices[entry.file + ":" + (entry.section.map(String.init) ?? "whole-file")] = index
                if let revision {
                    indices["fan/" + catalogueID + "/" + revision + "/" + entry.key] = index
                }
            }
            let aliases = indices
            indexForConditions = { conditions in
                guard conditions.gameID == "fan",
                      conditions.packID == catalogueID || conditions.packID == archive.lastPathComponent
                else { return nil }
                return aliases[conditions.levelID]
            }
        case let .campaign(gameID, packID, levelIDs):
            let indices = Dictionary(uniqueKeysWithValues: levelIDs.enumerated().map { ($0.element, $0.offset) })
            indexForConditions = { conditions in
                guard conditions.gameID == gameID, conditions.packID == packID else { return nil }
                return indices[conditions.levelID]
            }
        case let .sequelFan(addresses):
            let byPath = Dictionary(addresses.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            let byFingerprint = Dictionary(addresses.compactMap { address in
                address.mobileFingerprint.map { ($0, address) }
            }, uniquingKeysWith: { first, _ in first })
            indexForConditions = { conditions in
                let address = byPath[conditions.levelID] ?? byFingerprint[conditions.levelFingerprint]
                guard let address, address.matches(conditions) else { return nil }
                return address.index
            }
        }
        var cleared = soloLegacyCleared
        func include(_ run: ArcadeRun) {
            guard run.profileID == profileID, run.qualifies, let conditions = run.level.conditions,
                  let index = indexForConditions(conditions) else { return }
            cleared.insert(index)
        }
        for run in records.runs { include(run) }
        for attempt in records.trolley.attempts { include(attempt.run) }
        return cleared
    }
}

#if os(iOS) || os(tvOS) || os(visionOS)
import UIKit

extension MobileLibraryViewController {
    var cataloguePersonalCleared: Set<Int> {
        let owner = hotSeat?.turn ?? profiles.activeID
        if let neo = library as? NeoLemmixMobileLibrary {
            return neo.clearedIndices(in: arcadeStore.records.clearedNeoLemmixLevels(profileID: owner))
        }
        let source: MobileCataloguePersonalProgress.Source
        if let fan = library as? ClassicFanMobileLibrary {
            source = .classicFan(archive: fan.pack.url, entries: fan.entries,
                archiveRevisionPrefix: String(fan.pack.fingerprint.prefix(12)))
        } else if let fan = library as? SequelFanMobileLibrary {
            source = .sequelFan(addresses: fan.progressAddresses)
        } else if let tribes = library as? Lemmings2MobileLibrary {
            source = .campaign(gameID: "lemmings2", packID: "tribes",
                levelIDs: tribes.levels.indices.map { "\($0 / 10):\($0 % 10)" })
        } else if let chronicles = library as? Lemmings3MobileLibrary {
            source = .campaign(gameID: "lemmings3", packID: "chronicles",
                levelIDs: chronicles.levels.indices.map { String(($0 / 30) * 100 + 1 + $0 % 30) })
        } else if let classic = library as? ClassicMobileLibrary, !classic.isStarter,
                  let title = classic.dataSet.title {
            source = .campaign(gameID: title.rawValue, packID: classic.dataSet.identifierKey,
                levelIDs: classic.levels.indices.map { "level-\($0)" })
        } else if let ohYes = library as? ClassicOhYesMobileLibrary {
            source = .campaign(gameID: ClassicTitle.ohYesMoreLemmings.rawValue, packID: ohYes.dataSet.identifierKey,
                levelIDs: ohYes.levels.indices.map { "level-\($0)" })
        } else {
            return hotSeat == nil ? solved : []
        }
        var legacy = hotSeat == nil ? solved : []
        if hotSeat == nil, let tribes = library as? Lemmings2MobileLibrary {
            legacy.formUnion(tribes.legacyClearedIndices)
        } else if hotSeat == nil, let chronicles = library as? Lemmings3MobileLibrary {
            legacy.formUnion(chronicles.legacyClearedIndices)
        }
        return MobileCataloguePersonalProgress.clearedIndices(records: arcadeStore.records, profileID: owner,
            source: source, soloLegacyCleared: legacy)
    }

    var previewBrowseLevels: [MobileLevelSummary] {
        if let run = activeRun, isStarterPlaylistRun(run) {
            return library?.levels.filter { $0.index == run.position } ?? []
        }
        if levelsBackRoute == .levelCatalogue, !cataloguePreviewLevels.isEmpty { return cataloguePreviewLevels }
        guard let library else { return [] }
        return MobileLevelDestinations(library).previews(library.levels)
    }

    private var catalogueChoices: MobileLevelDestinations {
        if let id = catalogueNeoPackID, let neo = library as? NeoLemmixMobileLibrary {
            return MobileLevelDestinations(packs: [neo.levels(inPack: id)], unavailable: neo.unavailableIndices)
        }
        return MobileLevelDestinations(library)
    }

    func openLevelCatalogue(back: Route, neoPackID: String? = nil) {
        catalogueNeoPackID = neoPackID
        cataloguePreviewLevels = []
        catalogueReturn = back
        catalogueQuery = ""
        catalogueFilter = .all
        cataloguePageIndex = 0
        levelsBackRoute = .levelCatalogue
        navigate(.levelCatalogue)
    }

    func levelCataloguePage(subtitle: String) -> GameFrontEnd.Page {
        let choices = catalogueChoices
        let title = catalogueNeoPackID == nil ? currentPack?.title : choices.packs.first?.first?.packName
        var page = CatalogueLevelArt.page(title: title ?? library?.displayName ?? L10n.text("Levels"),
            packs: choices.packs, cleared: cataloguePersonalCleared, unavailable: choices.unavailable, query: catalogueQuery, filter: catalogueFilter,
            editing: searchField.isFirstResponder, pageIndex: cataloguePageIndex, status: subtitle)
        if let currentPack, case let .sequelFan(listing) = currentPack.source, listing.sourcePage != nil {
            page.listTools.append(.init("sequelFan.packSource", L10n.text("Pack source")))
        }
        return page
    }

    func handleLevelCatalogue(_ id: String) -> Bool {
        guard route == .levelCatalogue else { return false }
        switch id {
        case "catalogueBack":
            if catalogueReturn == .home { navigateToBrowseRoot() } else { navigate(catalogueReturn) }
        case "catalogueProgress":
            catalogueFilter = catalogueFilter.next
            cataloguePageIndex = 0
            scrollView.setContentOffset(.zero, animated: false)
            rebuild()
        case "catalogueReset":
            catalogueQuery = ""
            searchField.text = ""
            catalogueFilter = .all
            cataloguePageIndex = 0
            scrollView.setContentOffset(.zero, animated: false)
            rebuild()
        case "cataloguePrevious", "catalogueNext":
            guard canvas.page.footer.contains(where: { $0.id == id && $0.enabled }) else { return true }
            cataloguePageIndex += id == "catalogueNext" ? 1 : -1
            scrollView.setContentOffset(.zero, animated: false)
            rebuild()
        default:
            let prefix = "catalogue.level."
            guard id.hasPrefix(prefix), let index = Int(id.dropFirst(prefix.count)),
                  canvas.page.rows.contains(where: { $0.id == id && $0.enabled }) else { return false }
            let choices = catalogueChoices
            cataloguePreviewLevels = choices.previews(CatalogueLevelArt.matchingLevels(packs: choices.packs,
                cleared: cataloguePersonalCleared, query: catalogueQuery, filter: catalogueFilter))
            selectedIndex = index
            selectedPreview = nil
            browserShown = false
            navigate(.levels)
            selectLevel(index)
        }
        return true
    }
}
#endif
