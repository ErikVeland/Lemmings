import Foundation
import NxlvKit

let args = CommandLine.arguments
guard args.count == 3 else {
  fatalError("Supply original local Chronicles root and existing fixture directory")
}
let root = URL(fileURLWithPath: args[1])
let fixtures = URL(fileURLWithPath: args[2])
var rows: [Lemmings3ForumEntry] = []
for number in [1, 2, 3, 101, 201] {
  do {
    let witness = try JSONDecoder().decode(
      Lemmings3ForumWitness.self,
      from: Data(contentsOf: fixtures.appendingPathComponent(String(format: "%03d.json", number))))
    let source = try Lemmings3ForumSource(
      root: root, number: number, population: witness.population)
    guard witness.population == 20, !witness.inputs.contains(where: { $0.action == "abort" }) else {
      continue
    }
    let unrestricted = Lemmings3ForumRules(metric: .totalActions)
    let run = try Lemmings3ForumSession.restoring(
      .init(eventID: "qualify", tick: witness.expected.ticks, inputs: witness.inputs),
      source: source, rules: unrestricted, eventID: "qualify")
    let score = run.score
    let rules: [Lemmings3ForumRules] = [
      .init(metric: .totalActions, maxActions: score.totalActions, minimumSaved: score.saved),
      .init(metric: .toolStarts, maxToolStarts: score.toolStarts, minimumSaved: score.saved),
      .init(metric: .distinctTypes, maxTypes: score.distinctTypes, minimumSaved: score.saved),
      .init(metric: .rescues, minimumSaved: score.saved),
      .init(metric: .survivors, minimumSaved: 1, minimumSurvivors: score.survivors),
    ]
    for rule in rules {
      do {
        let entry = try Lemmings3ForumSession.certify(source: source, rules: rule, witness: witness)
        rows.append(entry)
        print(
          "CERTIFIED app-native \(number) \(rule.metric.rawValue) saved \(score.saved), reserves \(score.reserves), actions \(score.totalActions), tool starts \(score.toolStarts)"
        )
      } catch { print("NOT CERTIFIED \(number) \(rule.metric.rawValue): \(error)") }
    }
  } catch { print("SOURCE ERROR \(number): \(error)") }
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
print("CATALOGUE_BEGIN")
print(String(decoding: try encoder.encode(rows), as: UTF8.self))
print("CATALOGUE_END")
