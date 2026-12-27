import Foundation
import NxlvKit

/// Exact named challenge cases sampled from first posts of topic 263 and 946.
/// No imported solutions, no assertion that a failed witness proves impossibility.
struct Historic {
    let title: ClassicTitle
    let rank: String
    let number: Int
    let topic: Int
    let family: String
    let rule: (ClassicDOSSimulation) -> ClassicForumChallengeRules
}
let args = CommandLine.arguments
guard args.count == 4 else { fatalError("Original DOS data, original replay directory, ONML fixture directory under authorised local sources") }
let originalRoot = URL(fileURLWithPath: args[1])
let originalFixtures = URL(fileURLWithPath: args[2])
let onmlFixtures = URL(fileURLWithPath: args[3])
let onmlRoot = originalRoot.deletingLastPathComponent().appendingPathComponent("oh_no_more_lemmings_dos-1991-11-14_2232")
func classic(_ rank: String,_ number: Int,_ metric: String = "rescue",
             _ rule: @escaping (ClassicDOSSimulation) -> ClassicForumChallengeRules) -> Historic {
    .init(title: .lemmings, rank:rank, number:number, topic:263, family:"anthology-263-" + metric, rule:rule)
}
func onml(_ rank: String,_ number: Int,_ metric: String = "rescue",
           _ rule: @escaping (ClassicDOSSimulation) -> ClassicForumChallengeRules) -> Historic {
    .init(title: .ohNoMoreLemmings,rank:rank,number:number,topic:263,family:"anthology-263-" + metric,rule:rule)
}
func all(_ base: ClassicDOSSimulation) -> ClassicForumChallengeRules { .init(minimumSaved:base.configuration.totalLemmings) }
func target(_ n: Int) -> (ClassicDOSSimulation) -> ClassicForumChallengeRules {
    { base in .init(minimumSaved:n,rescueRequirementOverride:n < base.configuration.requiredToSave ? n:nil) }
}
func withoutBuilder(_ base: ClassicDOSSimulation) -> ClassicForumChallengeRules {
    .init(caps:[.builder:0],minimumSaved:base.configuration.totalLemmings)
}
let twoMinutes = 120 * ClassicDOSRules.ticksPerSecond
var cases: [Historic] = [
    classic("Fun",6,"capped") { b in .init(allowedSkills:[.bomber,.blocker],caps:[.bomber:1,.blocker:3],minimumSaved:(9*b.configuration.totalLemmings+9)/10) },
    classic("Fun",8,"capped",withoutBuilder),
    classic("Fun",10,"capped") { b in .init(allowedSkills:[.miner,.digger],caps:[.miner:2,.digger:2],minimumSaved:b.configuration.totalLemmings) },
    classic("Fun",10,"capped") { b in .init(allowedSkills:[.miner,.digger],caps:[.miner:1,.digger:1],minimumSaved:b.configuration.totalLemmings-1) },
    classic("Fun",10,"capped") { b in .init(allowedSkills:[.digger],caps:[.digger:1],minimumSaved:b.configuration.totalLemmings-2) },
    classic("Fun",12,"capped",withoutBuilder),
    classic("Tricky",23,"rescue",target(73)),
    classic("Taxing",6,"rescue",all),
    onml("Crazy",8,"rescue",all),
    onml("Wicked",6,"rescue",target(79)),
    onml("Havoc",4,"capped") { _ in .init(caps:[.climber:1]) },
    onml("Havoc",16,"rescue",all),
    classic("Tricky",26,"capped",withoutBuilder), // PC reply explicitly says no builders.
    classic("Taxing",13,"rescue",all),
    classic("Taxing",26,"capped") { b in .init(caps:[.builder:8],minimumSaved:b.configuration.totalLemmings-1) },
    classic("Mayhem",25,"capped") { _ in .init(caps:[.builder:6]) },
    onml("Crazy",16,"capped") { b in .init(caps:[.builder:1],minimumSaved:b.configuration.totalLemmings) },
    onml("Wicked",1,"capped") { _ in .init(caps:[.bomber:2]) },
    onml("Havoc",7,"rescue",all),
    classic("Tricky",19,"capped") { _ in .init(caps:[.basher:0]) },
    classic("Tricky",19,"capped") { _ in .init(caps:[.miner:0]) },
    classic("Taxing",23,"rescue",all),
    classic("Mayhem",1,"rescue",all),
    classic("Mayhem",9,"rescue",all),
    classic("Mayhem",18,"timed") { _ in .init(maxTicks:twoMinutes) },
    classic("Taxing",18,"capped") { b in .init(allowedSkills:[.builder],minimumSaved:b.configuration.totalLemmings) },
    classic("Fun",20,"capped") { b in .init(allowedSkills:[.builder,.basher,.digger,.climber,.floater],caps:[.builder:8,.basher:1,.digger:2,.climber:1,.floater:1],minimumSaved:b.configuration.totalLemmings) },
    classic("Fun",22,"capped",withoutBuilder),
    classic("Taxing",19,"timed") { _ in .init(maxTicks:60*ClassicDOSRules.ticksPerSecond,minimumSaved:65) },
    classic("Mayhem",5,"rescue",target(76)),
    classic("Mayhem",15,"timed") { b in .init(maxTicks:twoMinutes-1,minimumSaved:b.configuration.totalLemmings) },
    classic("Mayhem",29,"rescue",target(76)),
    onml("Crazy",20,"rescue",all),
    onml("Wild",13,"rescue",target(77)),
    Historic(title:.lemmings,rank:"Taxing",number:7,topic:946,family:"anthology-946-capped",rule:{ _ in .init(caps:[.builder:5],minimumSaved:78) }),
    Historic(title:.lemmings,rank:"Taxing",number:7,topic:946,family:"anthology-946-capped",rule:{ _ in .init(caps:[.builder:5],minimumSaved:79) }),
    Historic(title:.lemmings,rank:"Taxing",number:22,topic:946,family:"anthology-946-capped",rule:{ b in .init(allowedSkills:[.digger,.builder],caps:[.digger:1,.builder:5],minimumSaved:b.configuration.totalLemmings) }),
]
let initialCampaign = try ClassicCampaignDefinition.originalDOSLemmings.load(from: originalRoot)
for item in initialCampaign.levels where item.level.title.lowercased().contains("we all fall down") {
    cases.append(classic(item.rank,item.number,"capped") { b in
        .init(allowedSkills:[.digger],caps:[.digger:(b.configuration.initialSkills[.digger] ?? 0)/4])
    })
}
var candidates:[ClassicForumChallengeEntry] = []
for title in [ClassicTitle.lemmings,.ohNoMoreLemmings] {
    let root = title == .lemmings ? originalRoot : onmlRoot
    let fixtures = title == .lemmings ? originalFixtures : onmlFixtures
    let engine = title == .lemmings ? "classic-dos-original" : "classic-dos-onml"
    let set = try ClassicDataSet.detect(directory:root)
    guard set.title == title else { throw ClassicForumChallengeVerificationError.wrongLevel }
    let assets = try ClassicMainDATAssets.load(from:root)
    var sourceCache:[String:(ClassicDOSSimulation,ClassicDOSReplay,String)] = [:]
    for candidate in cases where candidate.title == title {
        do {
            let key = "\(candidate.rank):\(candidate.number)"
            let base: ClassicDOSSimulation, replay: ClassicDOSReplay, name: String
            if let stored = sourceCache[key] { (base,replay,name) = stored }
            else {
                guard let level = set.campaign.levels.first(where: {$0.rank == candidate.rank && $0.number == candidate.number}) else { throw ClassicForumChallengeVerificationError.wrongLevel }
                let ground = try ClassicGroundSet.load(style:level.level.groundStyle,from:root)
                let special = level.level.specialStyle == 0 ? nil : try ClassicSpecialGraphic.load(index:level.level.specialStyle-1,from:root)
                let rendered = try ClassicLevelRenderer.render(level.level,groundSet:ground,specialGraphic:special)
                base = try ClassicDOSSimulation(level:level.level,renderedLevel:rendered,mainDATAssets:assets,mechanics:ClassicDOSMechanics(title:title,rank:level.rank))
                replay = try JSONDecoder().decode(ClassicDOSReplay.self,from:Data(contentsOf:fixtures.appendingPathComponent(String(format:"%@-%02d.json",candidate.rank.lowercased(),candidate.number))))
                guard replay.initialStateHash == ClassicDOSReplayRecorder.stateHash(of:base),replay.initialLevelFingerprint == nil || replay.initialLevelFingerprint == base.levelSourceFingerprint,replay.sourceRules == nil else { throw ClassicForumChallengeVerificationError.wrongLevel }
                _ = try ClassicDOSReplayPlayer.run(replay,simulation:base,verify:true)
                name=level.level.title;sourceCache[key]=(base,replay,name)
            }
            let rule=candidate.rule(base)
            let witness=try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:base.levelSourceFingerprint,rules:rule,events:replay.events)
            let row=ClassicForumChallengeEntry(rank:candidate.rank,number:candidate.number,title:name,family:candidate.family,source:"https://www.lemmingsforums.net/index.php?topic=\(candidate.topic).0",engine:engine,levelFingerprint:witness.levelFingerprint,rules:rule,rulesFingerprint:witness.rulesFingerprint,provenSaved:witness.saved,provenTicks:witness.ticks,finalStateHash:witness.finalStateHash)
            if !candidates.contains(where:{$0.id == row.id}) { candidates.append(row) }
            print("CERTIFIED \(engine) \(candidate.rank) \(candidate.number) \(candidate.family) saved \(witness.saved) ticks \(witness.ticks)")
        } catch { print("UNQUALIFIED \(engine) \(candidate.rank) \(candidate.number) \(candidate.family): \(error)") }
    }
}
let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
print("CATALOGUE_BEGIN")
print(String(decoding:try encoder.encode(candidates),as:UTF8.self))
print("CATALOGUE_END")
print("CERTIFIED_COUNT \(candidates.count)/\(cases.count)")
