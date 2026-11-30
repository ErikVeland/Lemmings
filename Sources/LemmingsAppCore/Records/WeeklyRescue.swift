import Foundation
import NxlvKit

public enum WeeklyRescue {
    public static let gameID = "weekly-rescue"
    public static let boardID = "ulx.v1.weekly_rescue"
    public static let activityID = "ulx.v1.weekly_rescue"
    public static let challengeID = "ulx.v1.weekly_rescue_friends"
    public static let interval: TimeInterval = 7 * 24 * 60 * 60
    // Monday, 30 November 2026, at 00:00 UTC.
    public static let scheduleStart = Date(timeIntervalSince1970: 1_795_996_800)

    public struct Puzzle: Sendable {
        public let source: NeoLemmixPackLevel?
        public let stylesRoot: URL?
        public let title: String
        public let conditions: TrolleyConditions
        public let rescueTarget: Int
        public let forbiddenSkill: String?

        public init(title: String, conditions: TrolleyConditions, rescueTarget: Int,
                    forbiddenSkill: String? = nil, source: NeoLemmixPackLevel? = nil, stylesRoot: URL? = nil) {
            self.source = source
            self.stylesRoot = stylesRoot
            self.title = title
            self.conditions = conditions
            self.rescueTarget = rescueTarget
            self.forbiddenSkill = forbiddenSkill
        }

        public func matches(_ candidate: TrolleyConditions) -> Bool {
            let original = conditions
            return candidate.gameID == original.gameID && candidate.packID == original.packID
                && candidate.levelID == original.levelID && candidate.levelFingerprint == original.levelFingerprint
                && candidate.rulesetVersion == original.rulesetVersion && candidate.physicsMode == original.physicsMode
                && candidate.population == original.population && candidate.rescueRequirement == original.rescueRequirement
                && candidate.startingSkills == original.startingSkills && candidate.timeLimitSeconds == original.timeLimitSeconds
                && candidate.modifiers == original.modifiers && candidate.rewindPolicy == original.rewindPolicy
        }
    }

    public struct Round: Sendable {
        public let start: Date
        public let puzzle: Puzzle
        public var end: Date { start.addingTimeInterval(WeeklyRescue.interval) }

        public init(start: Date, puzzle: Puzzle) {
            self.start = start
            self.puzzle = puzzle
        }

        public func contains(_ date: Date) -> Bool { date >= start && date < end }

        public func matchesOccurrence(start: Date?, duration: TimeInterval) -> Bool {
            start == self.start && duration == WeeklyRescue.interval
        }

        public func score(_ run: ArcadeRun, start attempt: TrolleyStart?) -> Int? {
            guard let attempt, let conditions = run.level.conditions,
                  attempt.id == run.id, attempt.profileID == run.profileID, attempt.conditions == conditions,
                  contains(attempt.date), contains(run.date), run.date >= attempt.date,
                  !run.assisted, !run.usedBonusSkill, run.qualifies, run.saved >= puzzle.rescueTarget,
                  puzzle.matches(conditions), TrolleyHistory.isLegitimate(run) else { return nil }
            if let forbidden = puzzle.forbiddenSkill, run.skills[forbidden] != nil { return nil }
            return run.skillCount
        }

        public func bestScore(history: TrolleyHistory, profileID: String) -> Int? {
            let starts = Dictionary(history.starts.lazy.filter { $0.profileID == profileID && contains($0.date) }
                .map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return history.attempts.lazy.filter { $0.run.profileID == profileID && contains($0.run.date) }
                .compactMap { score($0.run, start: starts[$0.id]) }.min()
        }
    }

    public static func round(at date: Date, puzzles: [Puzzle]) -> Round? {
        let elapsed = date.timeIntervalSince(scheduleStart)
        guard elapsed >= 0, elapsed < Double(Int.max), !puzzles.isEmpty else { return nil }
        let week = Int(elapsed / interval)
        return .init(start: scheduleStart.addingTimeInterval(Double(week) * interval),
                     puzzle: puzzles[week % puzzles.count])
    }

    public static func starterPuzzles(in resources: URL? = Bundle.main.resourceURL) -> [Puzzle] {
        guard let intro = NeoLemmixStarter.pack(in: resources) else { return [] }
        // Keep this playlist order stable for every build using the v1 board.
        let playlist = ["Caught_And_Released.nxlv", "The_Detour.nxlv", "Victory_Lap.nxlv", "The_Fiddler.nxlv"]
        let puzzles: [Puzzle] = playlist.compactMap { name -> Puzzle? in
            guard let source = intro.pack.levels.first(where: { $0.url.lastPathComponent == name }),
                  let styles = intro.stylesRoot(for: source),
                  let text = try? String(contentsOf: source.url, encoding: .utf8),
                  let level = NxlvLevel(text: text) else { return nil }
            let skills = Dictionary(uniqueKeysWithValues: level.skillQuantities.map { skill, quantity in
                let key = skill.rawValue.lowercased().replacingOccurrences(of: " ", with: "_")
                return (key, quantity == .infinite ? -1 : quantity.legacyCount)
            })
            let seconds: Double?
            if case let .seconds(limit) = level.timeLimit { seconds = Double(limit) }
            else { seconds = nil }
            let conditions = TrolleyConditions(gameID: gameID, packID: intro.pack.id,
                levelID: source.levelID, levelFingerprint: source.sourceRevision,
                rulesetVersion: "weekly-neolemmix-v1", physicsMode: "weekly-neolemmix-v1",
                population: level.lemmingsCount, rescueRequirement: level.saveRequirement, startingSkills: skills,
                timeLimitSeconds: seconds,
                modifiers: ["spawnInterval": String(level.spawnInterval), "spawnIntervalLocked": String(level.spawnIntervalLocked)])
            return .init(title: level.title, conditions: conditions, rescueTarget: level.saveRequirement,
                         source: source, stylesRoot: styles)
        }
        return puzzles.count == playlist.count ? puzzles : []
    }
}
