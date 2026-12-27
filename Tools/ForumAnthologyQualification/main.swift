import Foundation
import NxlvKit

struct Proposed: Codable {
  let topic:Int; let offset:Int; let post:Int; let rank:String; let number:Int; let engine:String
  let goal:String; let target:Int?; let population:Int?; let allowed:[String]?; let caps:[String:Int]
  let seconds:Int?; let edited:Int?; let adaptation:Bool; let strict:Bool
  var url:String { "https://www.lemmingsforums.net/index.php?topic=\(topic).\(offset)#msg\(post)" }
}
struct Certified: Codable {
  let entry:ClassicForumChallengeEntry; let proposal:Proposed
}
let args=CommandLine.arguments
guard args.count==5 else { fatalError("specification JSON, local original Ports, original fixtures, family fixtures") }
let rules=try JSONDecoder().decode([Proposed].self,from:Data(contentsOf:URL(fileURLWithPath:args[1])))
let ports=URL(fileURLWithPath:args[2])
var certified:[Certified]=[];var attempted=0;var prefiltered=0;var duplicate=0
var baseCache:[String:(ClassicDOSSimulation,ClassicDOSReplay,String)]=[:]; var checked=Set<String>()
for (title,folder,engine) in [(ClassicTitle.lemmings,"lemmings_dos_1991-07-30","classic-dos-original"),
                              (ClassicTitle.ohNoMoreLemmings,"oh_no_more_lemmings_dos-1991-11-14_2232","classic-dos-onml")] {
    let root=ports.appendingPathComponent(folder)
    let fixtureRoot=URL(fileURLWithPath:title == .lemmings ? args[3] : args[4])
    let set=try ClassicDataSet.detect(directory:root)
    guard set.title == title else {throw ClassicForumChallengeVerificationError.wrongLevel}
    let assets=try ClassicMainDATAssets.load(from:root)
    var grounds:[Int:ClassicGroundSet]=[:]
    var specials:[Int:ClassicSpecialGraphic]=[:]
    for proposal in rules where proposal.engine == engine {
        let label="\(proposal.topic):\(proposal.post) \(engine) \(proposal.rank) \(proposal.number)"
        do {
            let key="\(engine):\(proposal.rank):\(proposal.number)"
            let base:ClassicDOSSimulation,replay:ClassicDOSReplay,name:String
            if let stored=baseCache[key] { (base,replay,name)=stored }
            else {
                let file=fixtureRoot.appendingPathComponent(String(format:"%@-%02d.json",proposal.rank.lowercased(),proposal.number))
                replay=try JSONDecoder().decode(ClassicDOSReplay.self,from:Data(contentsOf:file))
                guard let item=set.campaign.levels.first(where:{$0.rank==proposal.rank && $0.number==proposal.number}) else {throw ClassicForumChallengeVerificationError.wrongLevel}
                let level=item.level
                let ground:ClassicGroundSet
                if let cached=grounds[level.groundStyle] {ground=cached} else {ground=try ClassicGroundSet.load(style:level.groundStyle,from:root);grounds[level.groundStyle]=ground}
                var special:ClassicSpecialGraphic?
                if level.specialStyle>0 {
                    if let cached=specials[level.specialStyle] {special=cached}
                    else {let value=try ClassicSpecialGraphic.load(index:level.specialStyle-1,from:root);special=value;specials[level.specialStyle]=value}
                }
                base=try ClassicDOSSimulation(level:level,renderedLevel:ClassicLevelRenderer.render(level,groundSet:ground,specialGraphic:special),
                    mainDATAssets:assets,mechanics:ClassicDOSMechanics(title:title,rank:item.rank))
                guard replay.initialStateHash==ClassicDOSReplayRecorder.stateHash(of:base),replay.initialLevelFingerprint==nil || replay.initialLevelFingerprint==base.levelSourceFingerprint,replay.sourceRules==nil else {throw ClassicForumChallengeVerificationError.wrongLevel}
                name=level.title
                baseCache[key]=(base,replay,name)
            }
            let population=base.configuration.totalLemmings
            if let expected=proposal.population, expected != population {
                print("PREFILTER \(label) different population \(population) expected \(expected)");prefiltered+=1;continue
            }
            let minimum:Int
            switch proposal.goal {
            case "all": minimum=population
            case "target": minimum=proposal.target ?? population
            case "percent":minimum=(population*(proposal.target ?? 100)+99)/100
            case "losses":minimum=population-(proposal.target ?? 0)
            default:minimum=base.configuration.requiredToSave
            }
            let allowed=proposal.allowed.map { Set($0.compactMap(ClassicSkill.init(rawValue:))) }
            guard proposal.allowed?.count == nil || proposal.allowed?.count == allowed?.count else {throw ClassicForumChallengeVerificationError.wrongLevel}
            let caps=Dictionary(uniqueKeysWithValues:proposal.caps.compactMap{row in ClassicSkill(rawValue:row.key).map{($0,row.value)}})
            guard caps.count==proposal.caps.count else {throw ClassicForumChallengeVerificationError.wrongLevel}
            let ticks=proposal.seconds.map { $0*ClassicDOSRules.ticksPerSecond-(proposal.strict ? 1:0) }
            let stock=proposal.edited.map { count in Dictionary(uniqueKeysWithValues:ClassicSkill.allCases.map{($0,count)}) }
            let rule=ClassicForumChallengeRules(allowedSkills:allowed,caps:caps,skillStockOverride:stock,maxTicks:ticks,
                minimumSaved:minimum,rescueRequirementOverride:minimum < base.configuration.requiredToSave ? minimum:nil)
            var counts:[ClassicSkill:Int]=[:]; var forbidden=false
            for input in replay.events {
                switch input.action {
                case .nuke,.bonusSkill:forbidden=true
                case .assign(_,let skill):counts[skill,default:0]+=1
                case .releaseRate:break
                }
            }
            // Reject a clearly noncompliant existing fixture without simulation.
            // This is not a claim that the challenge itself is impossible.
            if forbidden || counts.contains(where:{ (allowed?.contains($0.key) == false) || $0.value > (caps[$0.key] ?? Int.max) }) ||
               replay.expected.map({$0.saved < minimum || $0.ticks > (ticks ?? Int.max)}) == true {
                print("PREFILTER \(label) existing witness not compliant");prefiltered+=1;continue
            }
            attempted+=1
            if !checked.contains(key) { _=try ClassicDOSReplayPlayer.run(replay,simulation:base,verify:true);checked.insert(key) }
            let result=try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:base.levelSourceFingerprint,rules:rule,events:replay.events)
            let family="anthology-\(proposal.topic)-" + (caps.isEmpty && allowed == nil && stock == nil && ticks == nil ? "rescue" : ticks != nil ? "timed":"capped")
            let entry=ClassicForumChallengeEntry(rank:proposal.rank,number:proposal.number,title:name,family:family,
                source:"https://www.lemmingsforums.net/index.php?topic=\(proposal.topic).0",engine:engine,
                levelFingerprint:result.levelFingerprint,rules:rule,rulesFingerprint:result.rulesFingerprint,
                provenSaved:result.saved,provenTicks:result.ticks,finalStateHash:result.finalStateHash)
            if certified.contains(where:{$0.entry.id==entry.id}) { duplicate+=1 }
            certified.append(.init(entry:entry,proposal:proposal))
            print("CERTIFIED \(label) \(result.saved) saved \(result.ticks) ticks adaptation \(proposal.adaptation)")
        } catch { print("UNQUALIFIED \(label) \(error)") }
    }
}
let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
print("CATALOGUE_BEGIN");print(String(decoding:try encoder.encode(certified),as:UTF8.self));print("CATALOGUE_END")
print("SUMMARY \(rules.count) proposals \(prefiltered) structural witness mismatches \(attempted) actual simulation attempts \(certified.count) passed quotes \(certified.count-duplicate) unique identities")
