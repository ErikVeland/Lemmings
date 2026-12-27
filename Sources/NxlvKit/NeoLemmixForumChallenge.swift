import CryptoKit
import Foundation

public enum NeoLemmixForumError: Error, Equatable, Sendable { case wrongSource, invalidRules, wrongEvent, invalidInput, incomplete, outcomeMismatch }

/// Original NXLV data and the actual resolved collision assets; no absolute
/// file paths or original binary material appear in candidate metadata.
public struct NeoLemmixForumSource: Sendable {
    public let pack: String
    public let relativePath: String
    public let level: NxlvLevel
    public let pristine: NeoLemmixSimulation
    public let sourceRevision: String
    public let fingerprint: String

    public init(pack: String, relativePath: String, levelURL: URL, stylesRoot: URL) throws {
        guard !pack.isEmpty, !relativePath.isEmpty, !relativePath.hasPrefix("/"),
              !relativePath.split(separator:"/").contains("..") else { throw NeoLemmixForumError.wrongSource }
        let bytes = try Data(contentsOf:levelURL)
        guard let text = String(data:bytes,encoding:.utf8), let level = NxlvLevel(text:text),
              level.id != nil else { throw NeoLemmixForumError.wrongSource }
        let resolution = NxlvStyleResolver(stylesRootURL:stylesRoot).resolve(level:level)
        guard resolution.isComplete else { throw NeoLemmixForumError.wrongSource }
        let result = NxlvRenderer().render(level:level,resolution:resolution)
        guard !result.hasErrors, let rendered = result.renderedLevel else { throw NeoLemmixForumError.wrongSource }
        let root = stylesRoot.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let urls = Set(resolution.assets.flatMap { $0.graphicURLs + [$0.metadataURL].compactMap{$0} })
        var assets: [String] = []
        for url in urls {
            let location = url.resolvingSymlinksInPath().standardizedFileURL
            guard location.path.hasPrefix(root) else { throw NeoLemmixForumError.wrongSource }
            let relative = String(location.path.dropFirst(root.count))
            assets.append(relative + ":" + Self.hash(try Data(contentsOf:location)))
        }
        self.pack = pack; self.relativePath = relativePath; self.level = level
        self.sourceRevision = Self.hash(bytes)
        self.pristine = try NeoLemmixSimulation(level:level,renderedLevel:rendered)
        let masks = [rendered.solidMask,rendered.steelMask,rendered.oneWayMask,rendered.oneWayEligibleMask,rendered.terrainOpaqueMask].map { Self.hash(Data($0)) }
        fingerprint = Self.hash(Data((["neo-forum-source-v1",pack,relativePath,sourceRevision] + masks + assets.sorted()).joined(separator:"|").utf8))
    }
    static func hash(_ data: Data) -> String { SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined() }
}

public struct NeoLemmixForumRules: Codable, Equatable, Sendable {
    public enum Metric: String, Codable, Sendable {
        case saved, totalSkills, distinctSkills, mostRepeatedSkill, specifiedSkill, firstRescueTick, repeatThenLoss, lossThenRepeat
    }
    public let metric: Metric
    public let topic: Int
    public let maxTotal: Int?
    public let maxTypes: Int?
    public let maxEach: Int?
    public let cappedSkill: NeoLemmixSkill?
    public let cappedSkillMaximum: Int?
    public let allowedSkills: Set<NeoLemmixSkill>?
    public let editedStock: [NeoLemmixSkill:Int]?
    public let maxRecipients: Int?
    public let maxPerRecipient: Int?
    public let direction: NeoLemmixDirection?
    public let minimumSaved: Int?
    public let maxTicks: Int?
    public let allowsNuke: Bool

    public init(metric: Metric, topic: Int, maxTotal: Int? = nil, maxTypes: Int? = nil, maxEach: Int? = nil,
                cappedSkill: NeoLemmixSkill? = nil, cappedSkillMaximum: Int? = nil,
                allowedSkills: Set<NeoLemmixSkill>? = nil, editedStock: [NeoLemmixSkill:Int]? = nil,
                maxRecipients: Int? = nil, maxPerRecipient: Int? = nil, direction: NeoLemmixDirection? = nil,
                minimumSaved: Int? = nil, maxTicks: Int? = nil, allowsNuke: Bool = true) {
        self.metric=metric;self.topic=topic;self.maxTotal=maxTotal;self.maxTypes=maxTypes;self.maxEach=maxEach
        self.cappedSkill=cappedSkill;self.cappedSkillMaximum=cappedSkillMaximum
        self.allowedSkills=allowedSkills;self.editedStock=editedStock;self.maxRecipients=maxRecipients
        self.maxPerRecipient=maxPerRecipient;self.direction=direction;self.minimumSaved=minimumSaved;self.maxTicks=maxTicks;self.allowsNuke=allowsNuke
    }
    var valid: Bool {
        let values = [maxTotal,maxTypes,maxEach,cappedSkillMaximum,maxRecipients,maxPerRecipient,minimumSaved,maxTicks].compactMap{$0}
        let expected: Bool
        switch topic {
        case 4612: expected = metric == .saved
        case 4614: expected = metric == .specifiedSkill
        case 5199: expected = metric == .totalSkills
        case 5200: expected = metric == .firstRescueTick
        case 5278: expected = metric == .distinctSkills
        case 5330: expected = metric == .mostRepeatedSkill
        case 4516: expected = metric == .repeatThenLoss || metric == .lossThenRepeat
        case 5375,5477: expected = true // per-rule variants require explicit candidate certification
        default: expected = false
        }
        return expected && values.allSatisfy{(0...100_000).contains($0)} &&
            (cappedSkill == nil) == (cappedSkillMaximum == nil) &&
            (metric != .specifiedSkill || cappedSkill != nil) &&
            (editedStock.map { $0.count <= 10 && $0.values.allSatisfy{(0...100_000).contains($0)} } ?? true)
    }
    public var fingerprint: String {
        func f(_ value:Int?) -> String { value.map(String.init) ?? "-" }
        var fields = ["neo-forum-rules-v1",metric.rawValue,String(topic),f(maxTotal),f(maxTypes),f(maxEach),
                      cappedSkill?.rawValue ?? "-",f(cappedSkillMaximum),f(maxRecipients),f(maxPerRecipient),
                      f(direction?.rawValue),f(minimumSaved),f(maxTicks),allowsNuke ? "1":"0"]
        for skill in NeoLemmixSkill.allCases {
            fields.append(allowedSkills.map{$0.contains(skill) ? "1":"0"} ?? "-")
            fields.append(editedStock.map{String($0[skill] ?? 0)} ?? "-")
        }
        return NeoLemmixForumSource.hash(Data(fields.joined(separator:"|").utf8))
    }
}

public struct NeoLemmixForumScore: Codable, Equatable, Sendable {
    public let saved: Int
    public let lost: Int
    public let ticks: Int
    public let firstRescueTick: Int?
    public let totalSkills: Int
    public let distinctSkills: Int
    public let maxRepeat: Int
    public let specifiedSkillUses: Int?
    public func compare(to other: Self, metric: NeoLemmixForumRules.Metric) -> ComparisonResult {
        func key(_ s: Self) -> [Int] {
            switch metric {
            case .saved: [Int.max-max(0,s.saved)]
            case .totalSkills: [s.totalSkills]
            case .distinctSkills: [s.distinctSkills]
            case .mostRepeatedSkill: [s.maxRepeat]
            case .specifiedSkill: [s.specifiedSkillUses ?? Int.max]
            case .firstRescueTick: [s.firstRescueTick ?? Int.max]
            case .repeatThenLoss: [s.maxRepeat,s.lost]
            case .lossThenRepeat: [s.lost,s.maxRepeat]
            }
        }
        let a=key(self),b=key(other)
        return a==b ? .orderedSame : a.lexicographicallyPrecedes(b) ? .orderedAscending : .orderedDescending
    }
}

public struct NeoLemmixForumCheckpoint: Codable, Equatable, Sendable {
    public let eventID: String
    public let tick: Int
    public let commands: [NeoLemmixReplayCommand]
}

public struct NeoLemmixForumEntry: Codable, Equatable, Sendable {
    public let pack: String
    public let relativePath: String
    public let title: String
    public let source: String
    public let sourceRevision: String
    public let sourceFingerprint: String
    public let rules: NeoLemmixForumRules
    public let rulesFingerprint: String
    public let proven: NeoLemmixForumScore
    public let proofDigest: String
    public var id: String { "neo-native-v1:\(sourceFingerprint):\(rulesFingerprint)" }
    public func accepts(_ actual: NeoLemmixForumSource) -> Bool {
        rules.valid && pack==actual.pack && relativePath==actual.relativePath && title==actual.level.title &&
        sourceRevision==actual.sourceRevision && sourceFingerprint==actual.fingerprint &&
        rulesFingerprint==rules.fingerprint && source=="https://www.lemmingsforums.net/index.php?topic=\(rules.topic).0" &&
        proofDigest.utf8.count==64 && proofDigest.utf8.allSatisfy{(48...57).contains($0)||(97...102).contains($0)} &&
        (1...NeoLemmixForumSession.hardTickLimit).contains(proven.ticks) &&
        proven.saved >= max(actual.pristine.configuration.requiredToSave,rules.minimumSaved ?? 0) &&
        (0...100_000).contains(proven.totalSkills) && (0...proven.totalSkills).contains(proven.distinctSkills) &&
        (0...proven.totalSkills).contains(proven.maxRepeat) &&
        (rules.maxTotal.map{proven.totalSkills<=$0} ?? true) &&
        (rules.maxTypes.map{proven.distinctSkills<=$0} ?? true) &&
        (rules.maxEach.map{proven.maxRepeat<=$0} ?? true) &&
        (rules.maxTicks.map{proven.ticks<=$0} ?? true)
    }
}

/// Owns the only mutable native simulation used for a challenge attempt.
/// Every accepted player assignment is counted, including Cloner; the
/// authored skill supply, pickups and preplaced permanent traits are not.
public struct NeoLemmixForumSession: Sendable {
    public let source: NeoLemmixForumSource
    public let rules: NeoLemmixForumRules
    public let eventID: String
    public private(set) var game: NeoLemmixSimulation
    public private(set) var commands: [NeoLemmixReplayCommand] = []
    public private(set) var usage: [NeoLemmixSkill:Int] = [:]
    public private(set) var recipients: [Int:Int] = [:]
    public private(set) var firstRescueTick: Int?
    public static let hardTickLimit = 100_000

    public init(source:NeoLemmixForumSource,rules:NeoLemmixForumRules,eventID:String) throws {
        guard rules.valid,!eventID.isEmpty,eventID.utf8.count<=4096 else { throw NeoLemmixForumError.invalidRules }
        self.source=source;self.rules=rules;self.eventID=eventID
        if let stock=rules.editedStock {
            guard let edited=source.pristine.startingWithForumStock(stock) else { throw NeoLemmixForumError.invalidRules }
            game=edited
        } else { game=source.pristine }
    }
    public var score:NeoLemmixForumScore {
        .init(saved:game.savedCount,lost:game.lostCount,ticks:game.tickCount,firstRescueTick:firstRescueTick,
              totalSkills:usage.values.reduce(0,+),distinctSkills:usage.count,maxRepeat:usage.values.max() ?? 0,
              specifiedSkillUses:rules.cappedSkill.map{usage[$0,default:0]})
    }
    public var didWin:Bool { game.didWin && game.savedCount>=max(game.configuration.requiredToSave,rules.minimumSaved ?? 0)
        && game.tickCount<=(rules.maxTicks ?? Self.hardTickLimit) }
    public func permitted(_ skill:NeoLemmixSkill, to id:Int) -> Bool {
        guard !game.isComplete, let lem=game.lemmings.first(where:{$0.id==id&&$0.isActive}),
              rules.allowedSkills?.contains(skill) != false, rules.direction==nil || rules.direction==lem.direction,
              score.totalSkills < (rules.maxTotal ?? Int.max),
              usage[skill,default:0] < (rules.maxEach ?? Int.max),
              usage[skill] != nil || usage.count < (rules.maxTypes ?? Int.max),
              recipients[id] != nil || recipients.count < (rules.maxRecipients ?? Int.max),
              recipients[id,default:0] < (rules.maxPerRecipient ?? Int.max),
              rules.cappedSkill != skill || usage[skill,default:0] < (rules.cappedSkillMaximum ?? Int.max)
        else { return false }
        return true
    }
    public func permittedSupply(_ skill: NeoLemmixSkill) -> NeoLemmixSkillSupply {
        let stock = game.snapshot().skills[skill] ?? .finite(0)
        if rules.allowedSkills?.contains(skill) == false || usage[skill] == nil && usage.count >= (rules.maxTypes ?? Int.max) { return .finite(0) }
        let limit = [rules.maxTotal.map { max(0, $0 - score.totalSkills) },
                     rules.maxEach.map { max(0, $0 - usage[skill,default:0]) },
                     rules.cappedSkill == skill ? rules.cappedSkillMaximum.map { max(0, $0 - usage[skill,default:0]) } : nil].compactMap { $0 }.min()
        guard let limit else { return stock }
        switch stock { case .finite(let value): return .finite(min(value,limit)); case .infinite: return .finite(limit) }
    }
    @discardableResult public mutating func apply(_ command:NeoLemmixCommand) -> Bool {
        guard !game.isComplete,game.tickCount < min(rules.maxTicks ?? Self.hardTickLimit,Self.hardTickLimit),
              commands.count<100_000 else { return false }
        switch command {
        case let .assign(id,skill):
            guard permitted(skill,to:id) else { return false }
            var candidate=game
            guard candidate.assign(skill:skill,to:id).wasAssigned else { return false }
            game=candidate;usage[skill,default:0]+=1;recipients[id,default:0]+=1
        case let .setSpawnInterval(value):
            guard !game.configuration.spawnIntervalLocked,
                  (NeoLemmixRules.minimumSpawnInterval...game.configuration.spawnInterval).contains(value),
                  value != game.spawnInterval,
                  !game.queuedCommands.contains(where:{if case .setSpawnInterval = $0.command{return true};return false})
            else { return false }
            game.enqueue(command,atTick:game.tickCount+1)
        case .nuke:
            guard rules.allowsNuke,!game.isNuking,
                  !game.queuedCommands.contains(where:{$0.command == .nuke}) else { return false }
            game.enqueue(command,atTick:game.tickCount+1)
        }
        commands.append(.init(tick:game.tickCount,sequence:UInt64(commands.count),command:command))
        return true
    }
    public mutating func step() {
        guard !game.isComplete,game.tickCount<min(rules.maxTicks ?? Self.hardTickLimit,Self.hardTickLimit) else{return}
        game.tick()
        if firstRescueTick==nil,game.savedCount>=game.configuration.requiredToSave { firstRescueTick=game.tickCount }
    }
    public var checkpoint:NeoLemmixForumCheckpoint { .init(eventID:eventID,tick:game.tickCount,commands:commands) }
    public static func restoring(_ checkpoint:NeoLemmixForumCheckpoint,source:NeoLemmixForumSource,
                                 rules:NeoLemmixForumRules,eventID:String) throws -> Self {
        guard checkpoint.eventID==eventID,(0...Self.hardTickLimit).contains(checkpoint.tick),
              checkpoint.commands.count<=100_000,
              checkpoint.commands.enumerated().allSatisfy({$0.element.sequence==UInt64($0.offset)&&(0...checkpoint.tick).contains($0.element.tick)}),
              zip(checkpoint.commands,checkpoint.commands.dropFirst()).allSatisfy({$0.tick<=$1.tick})
        else { throw NeoLemmixForumError.invalidInput }
        var run=try Self(source:source,rules:rules,eventID:eventID)
        var index=0
        while run.game.tickCount<=checkpoint.tick {
            while index<checkpoint.commands.count,checkpoint.commands[index].tick==run.game.tickCount {
                guard run.apply(checkpoint.commands[index].command) else { throw NeoLemmixForumError.invalidInput }
                index+=1
            }
            if run.game.tickCount==checkpoint.tick{break}
            let before=run.game.tickCount;run.step()
            guard run.game.tickCount>before else{throw NeoLemmixForumError.incomplete}
        }
        guard index==checkpoint.commands.count else{throw NeoLemmixForumError.invalidInput}
        return run
    }
    public func certifiedEntry() throws -> NeoLemmixForumEntry {
        guard didWin,game.queuedCommands.isEmpty else{throw NeoLemmixForumError.incomplete}
        let replay=try Self.restoring(checkpoint,source:source,rules:rules,eventID:eventID)
        guard replay.didWin,replay.game==game,replay.score==score else{throw NeoLemmixForumError.outcomeMismatch}
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let proof=try encoder.encode(commands)
        let digest=NeoLemmixForumSource.hash(Data((source.fingerprint+":"+rules.fingerprint+":"+NeoLemmixForumSource.hash(proof)).utf8))
        return .init(pack:source.pack,relativePath:source.relativePath,title:source.level.title,
            source:"https://www.lemmingsforums.net/index.php?topic=\(rules.topic).0",sourceRevision:source.sourceRevision,
            sourceFingerprint:source.fingerprint,rules:rules,rulesFingerprint:rules.fingerprint,proven:score,proofDigest:digest)
    }
}
