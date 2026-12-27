import Foundation
import NxlvKit

struct Proposal {
    let rank: String
    let number: Int
    let family: String
    let topic: Int
    let fixedRate: Int?
    init(rank:String,number:Int,family:String,topic:Int,fixedRate:Int? = nil) {
        self.rank = rank; self.number = number; self.family = family; self.topic = topic; self.fixedRate = fixedRate
    }
}
struct Entry: Codable {
    let rank: String
    let number: Int
    let title: String
    let family: String
    let source: String
    let engine: String
    let levelFingerprint: String
    let rules: ClassicForumChallengeRules
    let rulesFingerprint: String
    let provenSaved: Int
    let provenTicks: Int
    let finalStateHash: String
}
let args = CommandLine.arguments
guard args.count == 3 || (args.count == 4 && ["--expanded","--recovery"].contains(args[3])) else {
    fatalError("Supply local Classic DOS data and existing replay directory [--expanded|--recovery]")
}
let expanded = args.count == 4 && args[3] == "--expanded"
let recovery = args.count == 4 && args[3] == "--recovery"
let root = URL(fileURLWithPath:args[1],isDirectory:true)
let fixtures = URL(fileURLWithPath:args[2],isDirectory:true)
let campaign = try ClassicCampaignDefinition.originalDOSLemmings.load(from:root)
let assets = try ClassicMainDATAssets.load(from:root)
var grounds: [Int:ClassicGroundSet] = [:]
for style in 0..<5 { grounds[style] = try ClassicGroundSet.load(style:style,from:root) }
var specials: [Int:ClassicSpecialGraphic] = [:]
for index in 0..<4 { specials[index+1] = try ClassicSpecialGraphic.load(index:index,from:root) }

// Curated from existing known native replays, not a scrape of forum record tables.
// Retry nothing automatically: only independently certified proposals may enter the pool.
let initialProposals: [Proposal] = [
    .init(rank:"Fun",number:1,family:"one-each",topic:1000),
    .init(rank:"Tricky",number:2,family:"one-per-lemming",topic:1050),
    .init(rank:"Taxing",number:23,family:"single-type",topic:1034),
    .init(rank:"Mayhem",number:16,family:"one-minute",topic:1005),
    .init(rank:"Fun",number:7,family:"one-per-lemming",topic:1050),
    .init(rank:"Tricky",number:19,family:"one-each",topic:1000),
    .init(rank:"Taxing",number:21,family:"one-per-lemming",topic:1050),
    .init(rank:"Mayhem",number:4,family:"single-type",topic:1034),
    .init(rank:"Fun",number:21,family:"one-each",topic:1000),
    .init(rank:"Tricky",number:18,family:"one-per-lemming",topic:1050),
    .init(rank:"Taxing",number:6,family:"rescue-target",topic:1383),
    .init(rank:"Mayhem",number:3,family:"one-each",topic:1000),
    .init(rank:"Fun",number:13,family:"one-per-lemming",topic:1050),
    .init(rank:"Tricky",number:15,family:"rescue-target",topic:1383),
    .init(rank:"Taxing",number:24,family:"single-type",topic:1034),
    .init(rank:"Mayhem",number:27,family:"one-minute",topic:1005),
    .init(rank:"Fun",number:5,family:"single-type",topic:1034),
    .init(rank:"Tricky",number:26,family:"one-minute",topic:1005),
    .init(rank:"Taxing",number:30,family:"one-per-lemming",topic:1050),
    .init(rank:"Mayhem",number:24,family:"one-per-lemming",topic:1050),
    .init(rank:"Fun",number:9,family:"right-only",topic:1317),
    .init(rank:"Tricky",number:20,family:"right-only",topic:1317),
    .init(rank:"Taxing",number:15,family:"single-type",topic:1034),
    .init(rank:"Mayhem",number:10,family:"rescue-target",topic:1383),
    .init(rank:"Fun",number:8,family:"rate-99",topic:1038),
    .init(rank:"Tricky",number:17,family:"single-type",topic:1034),
    .init(rank:"Taxing",number:19,family:"rescue-target",topic:1383),
    .init(rank:"Mayhem",number:29,family:"rescue-target",topic:1383),
    .init(rank:"Fun",number:2,family:"one-per-lemming",topic:1050),
    .init(rank:"Tricky",number:8,family:"single-type",topic:1034),
    .init(rank:"Taxing",number:9,family:"one-minute",topic:1005),
    .init(rank:"Mayhem",number:11,family:"one-per-lemming",topic:1050),
    .init(rank:"Tricky",number:23,family:"rescue-target",topic:1383),
    .init(rank:"Mayhem",number:19,family:"rescue-target",topic:1383),
    .init(rank:"Fun",number:1,family:"rate-99",topic:1038),
    .init(rank:"Fun",number:30,family:"rate-99",topic:1038),
    .init(rank:"Fun",number:20,family:"rate-99",topic:1038)
]
// Each is a *candidate* on existing local native replay evidence. This is not
// a scrape or an optimum claim; the exact challenge re-simulation below must
// succeed before any row is emitted. Spread the candidate pool across ranks.
func variants(_ family: String, _ topic: Int, _ levels: [(String,Int)]) -> [Proposal] {
    levels.map { .init(rank:$0.0,number:$0.1,family:family,topic:topic) }
}
let families: [[Proposal]] = [
    variants("minimum-skills",1018,[("Fun",8),("Tricky",1),("Taxing",24),("Mayhem",4)]),
    variants("fewest-types",1094,[("Fun",10),("Tricky",9),("Taxing",9),("Mayhem",12)]),
    variants("least-repeated",1666,[("Fun",9),("Tricky",15),("Taxing",21),("Mayhem",19)]),
    variants("skill-recipient-limit",1059,[("Fun",1),("Fun",5),("Tricky",17),("Taxing",23),("Mayhem",4)]),
    variants("default-release",1079,[("Fun",2),("Tricky",2),("Taxing",2),("Mayhem",13)]),
    [.init(rank:"Tricky",number:18,family:"fixed-release",topic:1054,fixedRate:87),
     .init(rank:"Taxing",number:23,family:"fixed-release",topic:1054,fixedRate:91),
     .init(rank:"Mayhem",number:10,family:"fixed-release",topic:1054,fixedRate:89)],
    variants("turn-limit",1449,[("Fun",1),("Fun",5),("Fun",7),("Fun",9),("Tricky",1),("Tricky",2),("Taxing",2),("Mayhem",4)]),
    variants("undamaged",1490,[("Fun",7),("Fun",8),("Fun",10),("Fun",11),("Tricky",1),("Taxing",9),("Mayhem",11)]),
    variants("damage-only",4706,[("Fun",1),("Fun",5),("Tricky",17),("Taxing",23),("Mayhem",4)]),
    variants("fall-distance",1712,[("Fun",1),("Fun",2),("Fun",7),("Tricky",2),("Taxing",21),("Mayhem",11)]),
    variants("save-all-one-minute",1756,[("Fun",1),("Fun",7),("Tricky",12),("Taxing",9),("Mayhem",4)]),
    variants("one-minute-one-each",1014,[("Fun",1),("Fun",2),("Fun",5),("Tricky",19),("Mayhem",3)]),
    variants("builders-floaters",1890,[("Fun",2),("Fun",7),("Fun",8),("Fun",11),("Fun",13),("Fun",16),("Fun",20)]),
    variants("builders-bashers",5188,[("Fun",5),("Fun",7),("Fun",9),("Tricky",1),("Taxing",9)]),
    variants("one-rescued",1601,[("Fun",3),("Tricky",3),("Taxing",15),("Mayhem",10)]),
    variants("min-skills-max-save",1068,[("Fun",4),("Tricky",15),("Taxing",6),("Mayhem",10)]),
    variants("required-skill",1084,[("Fun",8),("Tricky",17),("Taxing",24),("Mayhem",4)]),
    variants("save-all",1383,[("Fun",7),("Tricky",13),("Taxing",24),("Mayhem",4)]),
    variants("speed",1033,[("Fun",5),("Tricky",4),("Taxing",10),("Mayhem",13)]),
    variants("edited-stock-eight",1173,[("Fun",8),("Tricky",1),("Taxing",2),("Mayhem",4)]),
    variants("left-only",1317,[("Fun",14),("Tricky",20),("Taxing",15),("Mayhem",10)])
]
// Interleave families rather than scheduling a block of the same modifier.
let extraProposals = (0..<(families.map(\.count).max() ?? 0)).flatMap { index in
    families.compactMap { $0.indices.contains(index) ? $0[index] : nil }
}
// The first pass found no left-facing or sub-99 fixed-rate witness. Try
// independently existing fixtures for other exact source-mentioned levels,
// and lower fixed trial rates (never claim an optimum from a failed attempt).
let recoveryProposals = variants("left-only",1317,[("Fun",1),("Fun",4),("Fun",6),("Fun",9),("Fun",11),
    ("Fun",12),("Fun",15),("Fun",18),("Fun",21),("Fun",22),("Fun",24),("Fun",25),("Fun",28),("Fun",30),
    ("Tricky",6),("Tricky",8),("Tricky",11),("Tricky",14),("Tricky",15),("Tricky",26),("Tricky",28)])
    + [50,55,60,65].map { .init(rank:"Tricky",number:18,family:"fixed-release",topic:1054,fixedRate:$0) }
    + [40,45,50,60].map { .init(rank:"Taxing",number:23,family:"fixed-release",topic:1054,fixedRate:$0) }
    + [3,20,63].map { .init(rank:"Taxing",number:28,family:"fixed-release",topic:1054,fixedRate:$0) }
    + [1,3,47].map { .init(rank:"Mayhem",number:10,family:"fixed-release",topic:1054,fixedRate:$0) }
let proposals = recovery ? recoveryProposals : expanded ? extraProposals : initialProposals
let stock = Dictionary(uniqueKeysWithValues:ClassicSkill.allCases.map { ($0,1) })
var rows:[Entry] = []
var cache: [String:(String,ClassicDOSSimulation,ClassicDOSReplay,ClassicDOSReplayOutcome)] = [:]
for p in proposals {
    do {
        let key = "\(p.rank):\(p.number)"
        let base:ClassicDOSSimulation, replay:ClassicDOSReplay, baseline:ClassicDOSReplayOutcome, title:String
        if let existing = cache[key] {
            title = existing.0; base = existing.1; replay = existing.2; baseline = existing.3
        } else {
            guard let level = campaign.levels.first(where:{$0.rank == p.rank && $0.number == p.number}),
                  let ground = grounds[level.level.groundStyle] else { throw ClassicForumChallengeVerificationError.wrongLevel }
            let rendered = try ClassicLevelRenderer.render(level.level,groundSet:ground,specialGraphic:specials[level.level.specialStyle])
            base = try ClassicDOSSimulation(level:level.level,renderedLevel:rendered,mainDATAssets:assets)
            let url = fixtures.appendingPathComponent(String(format:"%@-%02d.json",p.rank.lowercased(),p.number))
            replay = try JSONDecoder().decode(ClassicDOSReplay.self,from:Data(contentsOf:url))
            guard replay.rank == p.rank, replay.number == p.number, replay.sourceRules == nil,
                  replay.initialStateHash == ClassicDOSReplayRecorder.stateHash(of:base),
                  replay.initialLevelFingerprint == nil || replay.initialLevelFingerprint == base.levelSourceFingerprint
            else { throw ClassicForumChallengeVerificationError.wrongLevel }
            baseline = try ClassicDOSReplayPlayer.run(replay,simulation:base,verify:true)
            guard baseline.didWin else { throw ClassicForumChallengeVerificationError.incomplete }
            title = level.level.title.trimmingCharacters(in:.whitespaces)
            cache[key] = (title,base,replay,baseline)
        }
        let assigned = replay.events.compactMap { event -> ClassicSkill? in
            guard case .assign(_,let skill) = event.action else { return nil }
            return skill
        }
        let counts = Dictionary(grouping:assigned,by:{$0}).mapValues(\.count)
        let rules:ClassicForumChallengeRules
        var events=replay.events
        switch p.family {
        case "one-each": rules = .init(skillStockOverride:stock)
        case "one-per-lemming": rules = .init(maxPerLemming:1)
        case "single-type": rules = .init(maxTypes:1)
        case "one-minute": rules = .init(maxTicks:60*ClassicDOSRules.ticksPerSecond)
        case "right-only": rules = .init(direction:.right)
        case "rate-99":
            rules = .init(fixedReleaseRate:99)
            events=events.filter{if case .releaseRate = $0.action{return false};return true}
        case "rescue-target":
            // Match only independently evidenced target, not an assertion of optimality.
            guard let goal=replay.expected?.saved, goal>base.configuration.requiredToSave else {
                throw ClassicForumChallengeVerificationError.invalidRules
            }
            rules = .init(minimumSaved:goal)
        case "minimum-skills": rules = .init(maxTotal:assigned.count)
        case "fewest-types": rules = .init(maxTypes:counts.count)
        case "least-repeated":
            rules = .init(caps:Dictionary(uniqueKeysWithValues:ClassicSkill.allCases.map{($0,counts.values.max() ?? 0)}))
        case "skill-recipient-limit": rules = .init(maxTargetLemmings:1)
        case "default-release", "fixed-release":
            rules = .init(fixedReleaseRate:p.fixedRate ?? base.configuration.initialReleaseRate)
            events=events.filter{if case .releaseRate = $0.action{return false};return true}
        case "turn-limit": rules = .init(maxTurnsPerLemming:1)
        case "undamaged": rules = .init(terrainRule:.preserveOriginal)
        case "damage-only": rules = .init(terrainRule:.removeAdditionsAtEnd)
        case "fall-distance": rules = .init(maximumSafeFallDistance:47)
        case "save-all-one-minute":
            guard base.configuration.requiredToSave < base.configuration.totalLemmings else { throw ClassicForumChallengeVerificationError.invalidRules }
            rules = .init(maxTicks:60*ClassicDOSRules.ticksPerSecond,minimumSaved:base.configuration.totalLemmings)
        case "one-minute-one-each": rules = .init(skillStockOverride:stock,maxTicks:60*ClassicDOSRules.ticksPerSecond)
        case "builders-floaters": rules = .init(allowedSkills:[.builder,.floater],skillStockOverride:[.builder:100_000,.floater:100_000])
        case "builders-bashers": rules = .init(allowedSkills:[.builder,.basher],skillStockOverride:[.builder:100_000,.basher:100_000])
        case "one-rescued":
            guard base.configuration.requiredToSave > 1 else { throw ClassicForumChallengeVerificationError.invalidRules }
            rules = .init(maxTotal:assigned.count,rescueRequirementOverride:1)
        case "min-skills-max-save": rules = .init(maxTotal:assigned.count,minimumSaved:baseline.saved)
        case "required-skill":
            // A single replay shows a feasible cap; it never proves individual indispensability.
            guard base.remainingSkillCount(.builder) > 0 else { throw ClassicForumChallengeVerificationError.invalidRules }
            rules = .init(caps:[.builder:counts[.builder,default:0]])
        case "save-all":
            guard base.configuration.requiredToSave < base.configuration.totalLemmings else { throw ClassicForumChallengeVerificationError.invalidRules }
            rules = .init(minimumSaved:base.configuration.totalLemmings)
        case "speed": rules = .init(maxTicks:baseline.ticks)
        case "edited-stock-eight": rules = .init(maxTotal:8,skillStockOverride:Dictionary(uniqueKeysWithValues:ClassicSkill.allCases.map{($0,8)}))
        case "left-only": rules = .init(direction:.left)
        default: throw ClassicForumChallengeVerificationError.invalidRules
        }
        let witness=try ClassicForumChallengeVerifier.certify(base:base,expectedLevelFingerprint:base.levelSourceFingerprint,rules:rules,events:events)
        rows.append(.init(rank:p.rank,number:p.number,title:title,
            family:p.family,source:"https://www.lemmingsforums.net/index.php?topic=\(p.topic).0",
            engine:"classic-dos-original",levelFingerprint:witness.levelFingerprint,rules:rules,rulesFingerprint:witness.rulesFingerprint,
            provenSaved:witness.saved,provenTicks:witness.ticks,finalStateHash:witness.finalStateHash))
        print("CERTIFIED \(p.rank) \(p.number) \(p.family) saved \(witness.saved) ticks \(witness.ticks)")
    } catch {
        print("NOT CERTIFIED \(p.rank) \(p.number) \(p.family): \(error)")
    }
}
let encoder=JSONEncoder()
encoder.outputFormatting=[.sortedKeys,.prettyPrinted]
print("CATALOGUE_BEGIN")
print(String(decoding:try encoder.encode(rows),as:UTF8.self))
print("CATALOGUE_END")
print("CERTIFIED_COUNT \(rows.count)/\(proposals.count)")
