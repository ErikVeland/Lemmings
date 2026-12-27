import Foundation
import NxlvKit
let args=CommandLine.arguments
guard args.count==2 else { fatalError("Supply local NeoLemmix data root") }
let root=URL(fileURLWithPath:args[1])
let pack="Original Lemmings / Lemmings"
let levels=root.appendingPathComponent("levels/Original_Lemmings/Lemmings")
let styles=root.appendingPathComponent("styles")
var rows:[NeoLemmixForumEntry]=[]
let candidates:[(String,NeoLemmixSkill,Int)] = [("Fun/01_Just_dig!.nxlv",.digger,1),
    ("Fun/02_Only_floaters_can_survive_this.nxlv",.floater,1),
    ("Fun/02_Only_floaters_can_survive_this.nxlv",.floater,10)]
for (path,skill,budget) in candidates {
    do {
        let source=try NeoLemmixForumSource(pack:pack,relativePath:path,levelURL:levels.appendingPathComponent(path),stylesRoot:styles)
        let initial=NeoLemmixForumRules(metric:.totalSkills,topic:5199,maxTotal:budget,allowsNuke:false)
        var run=try NeoLemmixForumSession(source:source,rules:initial,eventID:"native-qualification")
        while !run.game.isComplete,run.game.tickCount<8000 {
            if run.score.totalSkills<budget {
                for lem in run.game.lemmings where lem.isActive && run.recipients[lem.id]==nil &&
                  (skill == .digger ? lem.action == .walking : lem.action == .falling || lem.action == .walking) {
                    if run.score.totalSkills>=budget { break }
                    _=run.apply(.assign(lemmingID:lem.id,skill:skill))
                }
            }
            run.step()
        }
        guard run.didWin else { print("NOT CERTIFIED \(path) \(budget) saved \(run.score.saved) ticks \(run.score.ticks)"); continue }
        let score=run.score
        let rules:[NeoLemmixForumRules] = [
            .init(metric:.totalSkills,topic:5199,maxTotal:score.totalSkills,allowsNuke:false),
            .init(metric:.distinctSkills,topic:5278,maxTypes:score.distinctSkills,allowsNuke:false),
            .init(metric:.mostRepeatedSkill,topic:5330,maxEach:score.maxRepeat,allowsNuke:false),
            .init(metric:.specifiedSkill,topic:4614,cappedSkill:skill,cappedSkillMaximum:score.totalSkills,allowsNuke:false),
            .init(metric:.saved,topic:4612,minimumSaved:score.saved,allowsNuke:false),
        ]
        for rule in rules {
            do {
                let candidate=try NeoLemmixForumSession.restoring(run.checkpoint,source:source,rules:rule,eventID:run.eventID)
                let entry=try candidate.certifiedEntry()
                if !rows.contains(where:{$0.id==entry.id}) {
                    rows.append(entry)
                    print("CERTIFIED \(path) topic \(rule.topic) saved \(score.saved) skills \(score.totalSkills) ticks \(score.ticks)")
                }
            } catch { print("RULE ERROR \(path) topic \(rule.topic): \(error)") }
        }
    } catch { print("SOURCE ERROR \(path): \(error)") }
}
let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.prettyPrinted]
print("CATALOGUE_BEGIN")
print(String(decoding:try encoder.encode(rows),as:UTF8.self))
print("CATALOGUE_END")
