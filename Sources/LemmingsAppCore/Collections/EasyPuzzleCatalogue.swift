import Foundation
import NxlvKit

public enum EasyPuzzleCatalogue {
    public struct Puzzle: Decodable, Sendable {
        public let entry: LevelPlaylistEntry
        public let score: Int
        public let skills: [String]
    }

    public static var title: String { L10n.text("Easy puzzles") }
    public static let puzzles = puzzles(storage: .current())
    public static let journeyBreakPuzzles = journeyBreakPuzzles(storage: .current())
    public static let maximumWins = 3
    public static let queueSize = 6

    public static func puzzles(storage: AppStorage) -> [Puzzle] {
        let url = storage.resources.appendingPathComponent("Progression/easy-puzzles.json")
        guard let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([Puzzle].self, from: data) else { return [] }
        return values.filter {
            $0.entry.identity.engine == .classic && (0..<200).contains($0.score)
                && !$0.skills.isEmpty && LearningJourney.isSinglePlayer($0.entry)
        }
    }

    public static func journeyBreakPuzzles(storage: AppStorage) -> [Puzzle] {
        let url = storage.resources.appendingPathComponent("Progression/journey-breaks.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Puzzle].self, from: data)) ?? []
    }

    public static func journeyBreakScore(for entry: LevelPlaylistEntry, in journey: LearningJourney?) -> Double? {
        if let lesson = journey?.lessons.first(where: { $0.entry.identity == entry.identity }) { return lesson.score }
        return DifficultyLibrary.cachedProfiles().reversed().first {
            $0.key.identity == entry.identity && $0.key.levelRevision == entry.sourceRevision
        }?.overallScore
    }

    public static func neoLemmixPuzzle(entry: LevelPlaylistEntry, file: URL) -> Puzzle? {
        guard !Task.isCancelled, let level = neoLemmixLevel(at: file) else { return nil }
        let key = DifficultyCacheKey(identity: entry.identity, levelRevision: entry.sourceRevision)
        let profile = DifficultyScorer.analyse(key: key, metadata: .init(level: level))
        return Puzzle(entry: entry, score: Int(profile.overallScore.rounded()), skills: [])
    }

    private static func neoLemmixLevel(at file: URL) -> NxlvLevel? {
        guard let data = try? Data(contentsOf: file),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let level = NxlvLevel(text: text) else { return nil }
        return level
    }

    public static func canOpenNeoLemmixPuzzle(file: URL, styles: URL) -> Bool {
        guard !Task.isCancelled, let level = neoLemmixLevel(at: file) else { return false }
        let resolution = NxlvStyleResolver(stylesRootURL: styles).resolve(level: level)
        guard resolution.isComplete else { return false }
        let result = NxlvRenderer().render(level: level, resolution: resolution)
        guard let rendered = result.renderedLevel, !result.hasErrors else { return false }
        return (try? NeoLemmixSimulation(level: level, renderedLevel: rendered)) != nil
    }

    public static func journeyBreakQueue(from puzzles: [Puzzle], currentScore: Double,
                                         excluding: Set<LevelCatalogueIdentity>, seed: UInt64,
                                         limit: Int = queueSize) -> [LevelPlaylistEntry] {
        guard currentScore.isFinite, currentScore > 0, limit > 0 else { return [] }
        let target = currentScore / 2
        let band = max(12, target / 4)
        let playedNeoRevisions = Set(puzzles.compactMap { puzzle in
            puzzle.entry.identity.engine == .neolemmix && excluding.contains(puzzle.entry.identity)
                ? puzzle.entry.sourceRevision : nil
        })
        var seen: Set<LevelCatalogueIdentity> = []
        var neoRevisions: Set<String> = []
        let ordered = puzzles.sorted {
            let a = $0.entry.identity, b = $1.entry.identity
            return (a.engine.rawValue, a.packID, a.levelID) < (b.engine.rawValue, b.packID, b.levelID)
        }
        let eligible = ordered.filter { puzzle in
            let entry = puzzle.entry, identity = entry.identity
            return (identity.engine == .neolemmix || (identity.engine == .classic && identity.packID.hasPrefix("fan:")))
                && (0...1000).contains(puzzle.score) && Double(puzzle.score) < currentScore
                && !excluding.contains(identity) && LearningJourney.isSinglePlayer(entry)
                && seen.insert(identity).inserted
                && (identity.engine != .neolemmix || (!playedNeoRevisions.contains(entry.sourceRevision)
                    && neoRevisions.insert(entry.sourceRevision).inserted))
        }
        let scores = Dictionary(uniqueKeysWithValues: eligible.map { ($0.entry.identity, $0.score) })
        guard let shuffled = try? LevelShuffleAlgorithm.splitMix64FisherYatesV1.ordered(eligible.map(\.entry), seed: seed)
        else { return [] }
        func distanceBand(_ entry: LevelPlaylistEntry) -> Int {
            Int(abs(Double(scores[entry.identity] ?? 0) - target) / band)
        }
        var bands = Dictionary(grouping: shuffled, by: distanceBand)
        var result: [LevelPlaylistEntry] = []
        for distance in bands.keys.sorted() {
            var entries = bands.removeValue(forKey: distance) ?? []
            while !entries.isEmpty && result.count < limit {
                let index = entries.firstIndex { $0.identity.packID != result.last?.identity.packID } ?? 0
                result.append(entries.remove(at: index))
            }
            if result.count == limit { break }
        }
        return result
    }

    @MainActor public static func journeyBreakExclusions(
        from entries: [LevelPlaylistEntry], current: LevelCatalogueIdentity, profileID: String, sessionID: String?,
        players: Set<String>, records: ArcadeRecords, recentlyPlayed: [LevelPlaylistEntry],
        defaults: UserDefaults = .standard
    ) -> Set<LevelCatalogueIdentity> {
        var excluded: Set<LevelCatalogueIdentity> = [current]
        excluded.formUnion(recentlyPlayed.map { entry in
            let identity = entry.identity
            if identity.engine == .classic && (identity.packID.hasPrefix("lldb-") || identity.packID.hasPrefix("file-")) {
                return .init(engine: .classic, packID: "fan:" + identity.packID, levelID: identity.levelID)
            }
            return identity
        })
        let owners = players.union([profileID])
        var scopes = owners.map { ($0, Optional<String>.none) }
        if let sessionID { scopes.append((profileID, sessionID)) }
        var clearedFans: Set<String> = []
        var clearedIndices: [String: Set<Int>] = [:]
        for (owner, session) in scopes {
            let progress = GameProgressPreferences.learning(profileID: owner, sessionID: session, defaults: defaults)
            excluded.formUnion(progress.completed)
            excluded.formUnion(progress.later)
            excluded.formUnion(swaps(profileID: owner, sessionID: session, defaults: defaults))
            clearedFans.formUnion(GameProgressPreferences.fanLevels(profileID: owner, sessionID: session, defaults: defaults))
            let captured = GameProgressPreferences.capture(defaults: defaults, profileID: owner,
                profileIDs: records.profiles.map(\.id), sessionID: session)
            for (key, value) in captured.values {
                if key.hasPrefix("cleared/"), case let .completed(indices) = value {
                    clearedIndices[String(key.dropFirst(8)), default: []].formUnion(indices)
                }
            }
        }
        for entry in entries where entry.identity.engine == .classic && entry.identity.packID.hasPrefix("fan:") {
            let identity = entry.identity
            let pack = String(identity.packID.dropFirst(4))
            let label = identity.levelID.hasSuffix("#-1")
                ? (String(identity.levelID.dropLast(3)) as NSString).lastPathComponent : entry.levelNameSnapshot
            if clearedFans.contains("v2|catalogue:\(pack)|\(label)")
                || clearedFans.contains("\(entry.packNameSnapshot)|\(label)")
                || clearedIndices[pack, default: []].contains(entry.levelNumberSnapshot - 1) {
                excluded.insert(identity)
            }
        }
        for start in records.trolley.starts where owners.contains(start.profileID) {
            if let identity = communityIdentity(start.conditions) { excluded.insert(identity) }
        }
        for run in records.runs + records.trolley.attempts.map(\.run) where owners.contains(run.profileID) {
            if let conditions = run.level.conditions, let identity = communityIdentity(conditions) { excluded.insert(identity) }
        }
        return excluded
    }

    static func communityIdentity(_ conditions: TrolleyConditions) -> LevelCatalogueIdentity? {
        switch conditions.gameID {
        case "neolemmix":
            return .init(engine: .neolemmix, packID: conditions.packID, levelID: conditions.levelID)
        case "fan":
            let pack = conditions.packID
            let id = pack.hasPrefix("fan:") ? String(pack.dropFirst(4))
                : pack.hasPrefix("lldb-") || pack.hasPrefix("file-") ? pack
                : ClassicFanPack.catalogueID(URL(fileURLWithPath: pack))
            let level = conditions.levelID
            if level.hasPrefix("fan/"), let member = level.split(separator: "/", maxSplits: 3).last {
                return .init(engine: .classic, packID: "fan:" + id, levelID: String(member))
            }
            guard let separator = level.lastIndex(of: ":") else {
                return .init(engine: .classic, packID: "fan:" + id, levelID: level)
            }
            let section = level[level.index(after: separator)...]
            let member = level[..<separator] + "#" + (section == "whole-file" ? "-1" : section)
            return .init(engine: .classic, packID: "fan:" + id, levelID: String(member))
        default:
            return nil
        }
    }

    public static func queue(from puzzles: [Puzzle], familiarSkills: Set<String>,
                             excluding: Set<LevelCatalogueIdentity>, seed: UInt64,
                             limit: Int = queueSize) -> [LevelPlaylistEntry] {
        var pool = puzzles.filter { !excluding.contains($0.entry.identity) }
        let ordered = pool.map(\.entry).sorted {
            ($0.identity.packID, $0.identity.levelID) < ($1.identity.packID, $1.identity.levelID)
        }
        guard let shuffled = try? LevelShuffleAlgorithm.splitMix64FisherYatesV1.ordered(ordered, seed: seed)
        else { return [] }
        let tieBreak = Dictionary(uniqueKeysWithValues: shuffled.enumerated().map { ($0.element.identity, $0.offset) })
        var result: [Puzzle] = []
        var familiar = familiarSkills
        while !pool.isEmpty && result.count < limit {
            let previous = result.last
            let preferFan = result.count.isMultiple(of: 2)
            func cost(_ puzzle: Puzzle) -> Int {
                let identity = puzzle.entry.identity
                let skills = Set(puzzle.skills)
                let newSkills = familiar.isEmpty ? 0 : skills.subtracting(familiar).count
                let repeatedPack = previous?.entry.identity.packID == identity.packID
                let step = previous.map { max(0, puzzle.score - $0.score - 25) / 5 } ?? 0
                let preferredSource = identity.packID.hasPrefix("fan:") == preferFan
                return puzzle.score / 20 + step + newSkills * 4 + (repeatedPack ? 16 : 0) + (preferredSource ? 0 : 4)
            }
            guard let index = pool.indices.min(by: {
                (cost(pool[$0]), tieBreak[pool[$0].entry.identity, default: 0])
                    < (cost(pool[$1]), tieBreak[pool[$1].entry.identity, default: 0])
            }) else { break }
            let next = pool.remove(at: index)
            familiar.formUnion(next.skills)
            result.append(next)
        }
        return result.map(\.entry)
    }

    public static func run(entries: [LevelPlaylistEntry], journeyBreak: Bool = false,
                           returningTo originID: UUID? = nil) throws -> LevelSequenceRun {
        try LevelSequenceRun(source: .easyPuzzles,
            pool: LevelPool(id: journeyBreak ? LevelSequenceRun.journeyBreakPoolID : "easy-puzzles-v1", summary: title),
            entries: Array(entries.prefix(journeyBreak ? 1 : queueSize)), journeyBreakOriginID: originID)
    }

    public static func isJourneyBreak(_ run: LevelSequenceRun) -> Bool {
        run.source == .easyPuzzles && run.pool.id == LevelSequenceRun.journeyBreakPoolID
    }

    public static func canContinue(_ run: LevelSequenceRun, wins: Set<LevelCatalogueIdentity>,
                                  excluding: Set<LevelCatalogueIdentity> = []) -> Bool {
        !isJourneyBreak(run)
            && run.entries.dropFirst(run.currentIndex + 1).contains { !excluding.contains($0.identity) }
            && run.entries.prefix(run.currentIndex + 1).filter { wins.contains($0.identity) }.count < maximumWins
    }

    @MainActor public static func exclusions(profileID: String, sessionID: String?,
                                             current: LevelCatalogueIdentity? = nil) -> Set<LevelCatalogueIdentity> {
        let progress = GameProgressPreferences.learning(profileID: profileID, sessionID: sessionID)
        let clearedFans = GameProgressPreferences.fanLevels(profileID: profileID, sessionID: sessionID)
        let progressOwner = sessionID.map { "hotseat." + $0 } ?? profileID
        var exclude = progress.completed.union(progress.later)
            .union(swaps(profileID: profileID, sessionID: sessionID))
        if let current { exclude.insert(current) }
        var clearedCampaigns: [String: Set<Int>] = [:]
        for puzzle in puzzles {
            let entry = puzzle.entry
            let identity = entry.identity
            if identity.packID.hasPrefix("fan:lldb-") {
                let label = identity.levelID.hasSuffix("#-1")
                    ? String(identity.levelID.dropLast(3)).components(separatedBy: "/").last ?? entry.levelNameSnapshot
                    : entry.levelNameSnapshot
                if clearedFans.contains("v2|catalogue:\(identity.packID.dropFirst(4))|\(label)") {
                    exclude.insert(identity)
                }
            } else if let release = identity.packID.split(separator: "-").first,
                      let number = identity.levelID.split(separator: ":").first.flatMap({ Int($0) }) {
                let key = "release/" + release
                if clearedCampaigns[key] == nil {
                    clearedCampaigns[key] = GameProgressPreferences.completed(pack: key, profileID: progressOwner)
                }
                if clearedCampaigns[key]?.contains(number) == true { exclude.insert(identity) }
            }
        }
        return exclude
    }

    @MainActor public static func swaps(profileID: String, sessionID: String?, defaults: UserDefaults = .standard)
        -> Set<LevelCatalogueIdentity> {
        guard let data = defaults.data(forKey: swapKey(profileID: profileID, sessionID: sessionID)) else { return [] }
        return (try? JSONDecoder().decode(Set<LevelCatalogueIdentity>.self, from: data)) ?? []
    }

    @MainActor public static func rememberSwap(_ entry: LevelPlaylistEntry, profileID: String, sessionID: String?,
                                    defaults: UserDefaults = .standard) throws {
        var saved = swaps(profileID: profileID, sessionID: sessionID, defaults: defaults)
        guard saved.insert(entry.identity).inserted else { return }
        defaults.set(try JSONEncoder().encode(saved), forKey: swapKey(profileID: profileID, sessionID: sessionID))
    }

    @MainActor private static func swapKey(profileID: String, sessionID: String?) -> String {
        sessionID.map { "HotSeat.\($0).EasyPuzzleSwaps" } ?? ArcadeStore.progressKey("EasyPuzzleSwaps", profileID: profileID)
    }
}
