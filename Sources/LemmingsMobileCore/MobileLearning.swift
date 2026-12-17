import Foundation
import LemmingsAppCore
import NxlvKit

/// Learning visits and the immutable queue belong to the current player or Hot Seat.
public struct MobileLearningState: Codable, Equatable, Sendable {
    public var progress = LearningJourneyProgress()
    public var run: LevelSequenceRun?
    public var journeySession: JourneySessionSnapshot?
    public private(set) var savedRuns: [LevelSequenceRun] = []
    public init() {}
    private enum CodingKeys: String, CodingKey { case progress, run, journeySession, savedRuns }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        progress = try values.decode(LearningJourneyProgress.self, forKey: .progress)
        run = try values.decodeIfPresent(LevelSequenceRun.self, forKey: .run)?.removingMultiplayerLevels()
        journeySession = try values.decodeIfPresent(JourneySessionSnapshot.self, forKey: .journeySession)
        savedRuns = try values.decodeIfPresent([LevelSequenceRun].self, forKey: .savedRuns) ?? []
        try removeExcludedJourneyLessons(LearningJourneyLibrary.excludedIdentities)
    }

    public mutating func removeExcludedJourneyLessons(_ excluded: Set<LevelCatalogueIdentity>) throws {
        run = try run?.removingExcludedJourneyLessons(excluded)
        journeySession = try journeySession?.removingExcludedJourneyLessons(excluded)
        savedRuns = try savedRuns.compactMap { try $0.removingExcludedJourneyLessons(excluded) }
    }

    public mutating func refreshJourneySession() {
        // A progression run does not end the journey saved alongside it.
        guard let run, run.source == .playlist(LearningJourney.playlistID) else { return }
        let current = run
        guard journeySession?.run != current else { return }
        let l2 = current.id == journeySession?.run?.id ? journeySession?.l2Progress ?? [:] : [:]
        journeySession = .init(editing: journeySession, run: current, l2Progress: l2)
    }
    public mutating func importJourneySession(_ snapshot: JourneySessionSnapshot,
                                              excluding excluded: Set<LevelCatalogueIdentity> = LearningJourneyLibrary.excludedIdentities) {
        guard snapshot.updatedAt > (journeySession?.updatedAt ?? .distantPast),
              let incoming = try? snapshot.removingExcludedJourneyLessons(excluded) else { return }
        if run == nil || run?.source == .playlist(LearningJourney.playlistID) { run = incoming.run }
        journeySession = incoming
    }
    public mutating func start(_ entries: [LevelPlaylistEntry], name: String, poolID: String,
                               playlistID: UUID = LearningJourney.playlistID) throws {
        let next = try LevelSequenceRun(source: .playlist(playlistID),
            pool: LevelPool(id: poolID, summary: name), entries: entries.filter { LearningJourney.isSinglePlayer($0) })
        refreshJourneySession()
        preserveRun(run)
        run = next
    }
    public mutating func startEasyPuzzles(_ entries: [LevelPlaylistEntry], journeyBreak: Bool = false) throws {
        let originID = journeyBreak && run?.source == .playlist(LearningJourney.playlistID) ? run?.id : nil
        let next = try EasyPuzzleCatalogue.run(entries: entries, journeyBreak: journeyBreak, returningTo: originID)
        refreshJourneySession()
        preserveRun(run)
        run = next
    }

    @discardableResult public mutating func resumeEasyPuzzles() -> Bool {
        if let run, run.source == .easyPuzzles, !EasyPuzzleCatalogue.isJourneyBreak(run) { return true }
        guard let saved = savedRuns.first(where: { $0.source == .easyPuzzles && !EasyPuzzleCatalogue.isJourneyBreak($0) })
        else { return false }
        refreshJourneySession()
        preserveRun(run)
        savedRuns.removeAll { $0.id == saved.id }
        run = saved
        return true
    }

    public mutating func endEasyPuzzles() {
        guard let breakRun = run, breakRun.source == .easyPuzzles else { return }
        run = nil
        if let originID = breakRun.journeyBreakOriginID,
           journeySession == nil || journeySession?.run != nil,
           journeySession?.run?.id != originID,
           let index = savedRuns.firstIndex(where: {
               $0.id == originID && $0.source == .playlist(LearningJourney.playlistID)
           }) {
            run = savedRuns.remove(at: index)
            preserveRun(journeySession?.run)
            refreshJourneySession()
            return
        }
        resumeJourney()
    }

    private mutating func preserveRun(_ run: LevelSequenceRun?) {
        guard let run else { return }
        savedRuns.removeAll { $0.id == run.id }
        savedRuns.insert(run, at: 0)
    }
    public mutating func resumeJourney() {
        if journeySession == nil, run?.source == .playlist(LearningJourney.playlistID) { return }
        let saved = journeySession.map { $0.run } ?? savedRuns.first {
            $0.source == .playlist(LearningJourney.playlistID)
        }
        guard let saved, saved.id != run?.id else { return }
        preserveRun(run)
        savedRuns.removeAll { $0.id == saved.id }
        run = saved
    }
    public mutating func select(_ index: Int) throws {
        guard let current = run else { return }
        run = try LevelSequenceRun(id: current.id, source: current.source, pool: current.pool,
            entries: current.entries, currentIndex: index, seed: current.seed,
            algorithm: current.algorithm, createdAt: current.createdAt,
            journeyBreakOriginID: current.journeyBreakOriginID)
    }

    public mutating func record(won: Bool) {
        guard let run else { return }
        if run.pool.id.hasPrefix("learning-") || (run.source == .easyPuzzles && won) {
            progress.record(run.currentEntry.identity, won: won)
        }
    }
    /// Persist a won result's next position when leaving without pressing Next.
    /// A retry of the same exit, or an old result from another run, is a no-op.
    @discardableResult public mutating func advanceAfterWonResult(runID: UUID, position: Int,
                                                          excluding: Set<LevelCatalogueIdentity> = []) -> Bool {
        guard let run, run.id == runID, run.currentIndex == position else { return false }
        if run.source == .easyPuzzles && !EasyPuzzleCatalogue.canContinue(run, wins: progress.completed, excluding: excluding) {
            endEasyPuzzles()
        } else {
            advance(excluding: excluding)
        }
        return true
    }

    @discardableResult public mutating func advance(excluding: Set<LevelCatalogueIdentity> = []) -> Bool {
        guard var current = run else { return false }
        var advanced = current.advance()
        if current.source == .playlist(LearningJourney.playlistID) {
            while advanced && progress.completed.contains(current.currentEntry.identity) { advanced = current.advance() }
        }
        while advanced && excluding.contains(current.currentEntry.identity) { advanced = current.advance() }
        guard advanced else {
            if EasyPuzzleCatalogue.isJourneyBreak(current) { return false }
            if current.source == .playlist(LearningJourney.playlistID) {
                journeySession = .init(editing: journeySession, run: nil)
            }
            run = nil
            return false
        }
        run = current; return true
    }
}

/// A saved journey retains its solo owner or complete Hot Seat roster and turn.
public struct MobileLearningResume: Sendable {
    public let state: MobileLearningState
    public let seat: MobileHotSeat?
    public let owner: String
    public var scope: String { seat?.scope ?? owner }
    public var resumeTitle: String {
        guard let run = state.run else { return L10n.text("Resume") }
        if run.pool.id.hasPrefix("learning-") { return L10n.text("Resume journey") }
        return L10n.text("Resume \(run.pool.summary)  \(run.currentIndex + 1)/\(run.entries.count)")
    }

    public static func find(owner: String, seats: MobileHotSeatStore,
                            storage: (String) -> MobileStorage, journeyOnly: Bool = true,
                            currentSessionOnly: Bool = true,
                            snapshot: (String?) -> JourneySessionSnapshot? = { _ in nil }) -> Self? {
        if currentSessionOnly, let current = seats.current, !current.players.contains(owner) { return nil }
        let candidates = [seats.current].compactMap { $0 }.filter { $0.players.contains(owner) }
            + seats.sharedSessions(player: owner)
        let allScopes: [(String, MobileHotSeat?)] = seats.current?.players.contains(owner) == true
            ? [(seats.current!.scope, seats.current)] + [(owner, nil)]
                + candidates.filter { $0.id != seats.current?.id }.map { ($0.scope, $0) }
            : [(owner, nil)] + candidates.map { ($0.scope, $0) }
        let scopes = currentSessionOnly ? Array(allScopes.prefix(1)) : allScopes
        var visited: Set<String> = []
        for (scope, seat) in scopes where visited.insert(scope).inserted {
            var state = storage(scope).load(MobileLearningState.self, name: "learning") ?? .init()
            if let incoming = snapshot(seat?.id) { state.importJourneySession(incoming) }
            if journeyOnly || state.run == nil { state.resumeJourney() }
            guard let run = state.run else { continue }
            if journeyOnly, !(run.source == .playlist(LearningJourney.playlistID) && run.pool.id.hasPrefix("learning-")) { continue }
            return Self(state: state, seat: seat, owner: owner)
        }
        return nil
    }
}

/// A shared catalogue queue opens only its current pack. Missing entries never disappear.
public final class MobileJourneyLibrary: MobileCampaignPreviewLibrary {
    public let entries: [LevelPlaylistEntry]
    public let displayName: String
    public let levels: [MobileLevelSummary]
    private let catalogue: MobileCatalogue
    private let openNeoLemmix: (() throws -> any MobileGameLibrary)?
    private var neoLemmix: (any MobileGameLibrary)?
    private var opened: [String: (any MobileGameLibrary)] = [:]
    private var revisions: [String: String] = [:]
    public init(entries: [LevelPlaylistEntry], name: String, catalogue: MobileCatalogue,
                openNeoLemmix: (() throws -> any MobileGameLibrary)? = nil) {
        self.entries = entries; displayName = name; self.catalogue = catalogue
        self.openNeoLemmix = openNeoLemmix
        levels = entries.enumerated().map {
            MobileLevelSummary(index: $0.offset, rank: $0.element.packNameSnapshot,
                               number: $0.offset + 1, title: $0.element.levelNameSnapshot,
                               origin: $0.element.identity.packID.hasPrefix("fan:") || $0.element.identity.engine == .neolemmix ? .fanMade : .official,
                               packName: $0.element.packNameSnapshot)
        }
    }
    public func levelKey(at index: Int) -> String {
        guard entries.indices.contains(index) else { return "" }
        return entries[index].identity.packID + "|" + entries[index].identity.levelID
    }
    public static func sourcePack(for identity: LevelCatalogueIdentity, in catalogue: MobileCatalogue) -> MobileContentPack? {
        guard identity.engine == .classic else { return nil }
        if identity.packID.hasPrefix("fan:") {
            return catalogue.pack(id: String(identity.packID.dropFirst(4)))
        }
        let release = identity.packID.split(separator: "-").first.map(String.init) ?? ""
        return catalogue.pack(id: "release/" + release)
    }
    public func origin(of index: Int) throws -> (pack: String, index: Int, library: any MobileGameLibrary) {
        guard entries.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let entry = entries[index], identity = entry.identity
        if identity.engine == .neolemmix {
            guard let openNeoLemmix else { throw MobileSessionError.journeyEngineUnavailable }
            if neoLemmix == nil { neoLemmix = try openNeoLemmix() }
            let key = "neolemmix/\(identity.packID)/\(identity.levelID)/\(entry.sourceRevision)"
            guard let neoLemmix, let source = neoLemmix.levels.indices.first(where: { neoLemmix.levelKey(at: $0) == key })
            else { throw MobileSessionError.changedLevel }
            return (identity.packID, source, neoLemmix)
        }
        guard identity.engine == .classic else { throw MobileSessionError.journeyEngineUnavailable }
        guard let pack = Self.sourcePack(for: identity, in: catalogue) else { throw MobileSessionError.changedLevel }
        if opened[pack.id] == nil {
            let current = try catalogue.library(for: pack)
            opened = [pack.id: current]
        }
        guard let library = opened[pack.id] else { throw MobileSessionError.changedLevel }
        let index: Int?
        if let fan = library as? ClassicFanMobileLibrary {
            revisions[pack.id] = fan.pack.fingerprint
            index = fan.entries.firstIndex { $0.key == identity.levelID }
        } else {
            let parts = identity.levelID.split(separator: ":", omittingEmptySubsequences: false)
            index = parts.first.flatMap { Int($0) }
            guard let index, library.levels.indices.contains(index), parts.count == 5,
                  library.levels[index].rank == parts[1], library.levels[index].number == Int(parts[2]),
                  library.levels[index].title == entry.levelNameSnapshot else { throw MobileSessionError.changedLevel }
            if revisions[pack.id] == nil {
                let data = try? Data(contentsOf: catalogue.portsRoot.appendingPathComponent("source-revisions.json"))
                let staged = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
                if let revision = staged?[identity.packID] ?? staged?[String(identity.packID.split(separator: "-").first ?? "")] {
                    revisions[pack.id] = revision
                }
                else if let stock = library as? ClassicMobileLibrary {
                    revisions[pack.id] = ClassicSourceRevision.bundledCampaign(stock.dataSet.title, root: stock.directory)
                } else if library is ClassicOhYesMobileLibrary {
                    revisions[pack.id] = ClassicSourceRevision.bundledCampaign(.ohYesMoreLemmings, root: catalogue.portsRoot)
                }
            }
        }
        guard let index, revisions[pack.id] == entry.sourceRevision else { throw MobileSessionError.changedLevel }
        return (pack.id, index, library)
    }
    public func checkpointLevelIdentifier(at index: Int) throws -> String? {
        let source = try origin(of: index)
        return try source.library.checkpointLevelIdentifier(at: source.index)
    }
    public func verificationStatus(at index: Int) -> LevelContentStatus? {
        guard entries.indices.contains(index) else { return nil }
        let id = entries[index].identity
        if id.engine == .neolemmix { return LevelVerificationPolicy.campaign(engine: .neolemmix) }
        // The worker already loaded and checked this origin before requesting its metadata.
        guard let source = try? origin(of: index) else { return nil }
        return source.library.verificationStatus(at: source.index)
    }

    public func loadLevel(at index: Int) throws -> MobileLevelContent {
        let origin = try origin(of: index)
        let loaded = try origin.library.loadLevel(at: origin.index)
        return .init(summary: levels[index], session: loaded.session)
    }

    public func loadPreviewLevel(at index: Int) throws -> MobileLevelContent {
        let origin = try origin(of: index)
        let loaded = try origin.library.levelForInspection(at: origin.index)
        return .init(summary: levels[index], session: loaded.session)
    }
}
