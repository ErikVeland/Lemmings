import Foundation
import NxlvKit

let args = CommandLine.arguments
guard args.count == 3 || args.count == 4 && args[3] == "--all" else { fatalError("Supply local original L2 root and existing fixture directory [--all]") }
let root = URL(fileURLWithPath: args[1])
let fixtures = URL(fileURLWithPath: args[2])
let decoder = JSONDecoder()
var entries: [Lemmings2ForumChallengeEntry] = []
// Candidate names are local native replay fixtures, not claims about historical
// forum minima. Each rule/level/population is replayed independently below.
let candidates = args.count == 4 ? Array(0..<120) : [0,11,14,15,20,28,43,50,70,75,80,104,111]
for index in candidates {
    do {
        let source = try Lemmings2ForumSource(root: root, index: index)
        let tribe = source.tribe.lowercased() == "cavelems" ? "cavelem" : source.tribe.lowercased()
        let name = String(format: "%@-%02d", tribe, source.number)
        let witness = try decoder.decode(Lemmings2ReplayWitness.self,
            from: Data(contentsOf: fixtures.appendingPathComponent(name + ".json")))
        guard witness.population == 60 else { print("SKIP \(name) nonstandard population"); continue }
        let assignments = witness.timedEvents().compactMap { item -> Int? in
            if case let .assign(skill, _) = item.event { return skill }; return nil
        }
        let medal = Lemmings2Campaign.medal(saved: witness.expectedSaved, total: 60, allowedLosses: source.level.allowedLossesForGold)
        var rules: [Lemmings2ForumRules] = [.init(goal: .atLeastOne,metric: .totalSkills,maximum: assignments.count)]
        if medal == .gold {
            rules += [.init(goal: .gold,metric: .totalSkills,maximum: assignments.count),
                      .init(goal: .gold,metric: .distinctSkills,maximum: Set(assignments).count)]
            // Topic 1230 expressly discusses minimum Twister use on Egyptian 4
            // and Highland 1. A successful witness proves only the cap, not
            // that the skill is indispensable in every possible solution.
            if [43,50].contains(index) {
                let twister = Lemmings2Runtime.Skill.twister.rawValue
                rules.append(.init(goal: .gold,metric: .specifiedSkill,
                    maximum: assignments.filter { $0 == twister }.count,specifiedSkill: twister))
            }
        }
        for rule in rules {
            do {
                let entry = try Lemmings2ForumSession.certify(source:source,rules:rule,witness:witness)
                entries.append(entry)
                print("CERTIFIED \(name) topic \(rule.sourceTopic) cap \(rule.maximum) saved \(entry.proven.saved) medal \(entry.proven.medal.name) ticks \(entry.proven.ticks)")
            } catch { print("NOT CERTIFIED \(name) topic \(rule.sourceTopic): \(error)") }
        }
    } catch { print("SOURCE ERROR \(index): \(error)") }
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys,.prettyPrinted]
print("CATALOGUE_BEGIN")
print(String(decoding:try encoder.encode(entries),as:UTF8.self))
print("CATALOGUE_END")
