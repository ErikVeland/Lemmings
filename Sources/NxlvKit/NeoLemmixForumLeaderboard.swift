import Foundation

public struct NeoLemmixForumEvent: Equatable, Sendable {
    public let edition:String
    public let utcDay:Int
    public let entry:NeoLemmixForumEntry
    public var leaderboardID:String {"\(edition):\(utcDay):\(entry.id):ranking-v1"}
    public init(edition:String,utcDay:Int,entry:NeoLemmixForumEntry,source:NeoLemmixForumSource) throws {
        guard ClassicForumChallengeEntry.safeIdentifier(edition),(0...1_000_000).contains(utcDay),entry.accepts(source)
        else{throw NeoLemmixForumError.wrongEvent}
        self.edition=edition;self.utcDay=utcDay;self.entry=entry
    }
}

public struct NeoLemmixForumSubmission:Codable,Equatable,Sendable {
    public let version:Int
    public let eventID:String
    public let participantToken:String
    public let finalTick:Int
    public let commands:[NeoLemmixReplayCommand]
    public init(version:Int=1,eventID:String,participantToken:String,finalTick:Int,commands:[NeoLemmixReplayCommand]){
        self.version=version;self.eventID=eventID;self.participantToken=participantToken;self.finalTick=finalTick;self.commands=commands
    }
}
public struct NeoLemmixForumVerifiedScore:Equatable,Sendable {
    public let eventID:String
    public let participantToken:String
    public let score:NeoLemmixForumScore
    public let proofDigest:String
    fileprivate init(eventID:String,participantToken:String,score:NeoLemmixForumScore,proofDigest:String){
        self.eventID=eventID;self.participantToken=participantToken;self.score=score;self.proofDigest=proofDigest
    }
}
public enum NeoLemmixForumLeaderboardVerifier {
    public static func verify(_ request:NeoLemmixForumSubmission,event:NeoLemmixForumEvent,
                              source:NeoLemmixForumSource) throws -> NeoLemmixForumVerifiedScore {
        guard request.version==1,request.eventID==event.leaderboardID,
              request.participantToken==UUID(uuidString:request.participantToken)?.uuidString.lowercased(),event.entry.accepts(source)
        else{throw NeoLemmixForumError.wrongEvent}
        let replay=try NeoLemmixForumSession.restoring(.init(eventID:event.leaderboardID,tick:request.finalTick,commands:request.commands),
                 source:source,rules:event.entry.rules,eventID:event.leaderboardID)
        let proof=try replay.certifiedEntry()
        return .init(eventID:event.leaderboardID,participantToken:request.participantToken,score:proof.proven,proofDigest:proof.proofDigest)
    }
}

public struct NeoLemmixForumLocalAttempt:Codable,Equatable,Sendable {
    public let eventID:String
    public let score:NeoLemmixForumScore
    public let proofDigest:String
    public let checkpoint:NeoLemmixForumCheckpoint
}

/// Local-only archive; event-specific consent and revocation survive app
/// restarts. No Nxrp user/author fields, device/account IDs or ordinary saves.
public struct NeoLemmixForumLedger:Codable,Equatable,Sendable {
    private var attempts:[String:[NeoLemmixForumLocalAttempt]]=[:]
    private var tokens:[String:String]=[:]
    private var revocations:[String:[String]]=[:]
    public init(){}
    public func records(for event:NeoLemmixForumEvent)->[NeoLemmixForumLocalAttempt] {
        (attempts[event.leaderboardID] ?? []).filter{$0.eventID==event.leaderboardID}
    }
    public func personalBest(for event:NeoLemmixForumEvent)->NeoLemmixForumLocalAttempt? {
        records(for:event).min{$0.score.compare(to:$1.score,metric:event.entry.rules.metric) == .orderedAscending}
    }
    public mutating func setOptIn(_ optedIn:Bool,event:NeoLemmixForumEvent) {
        if optedIn {
            if tokens[event.leaderboardID]==nil{tokens[event.leaderboardID]=UUID().uuidString.lowercased()}
        } else if let token=tokens.removeValue(forKey:event.leaderboardID){
            revocations[event.leaderboardID,default:[]].append(token)
        }
    }
    public func personalBest(eventID: String, metric: NeoLemmixForumRules.Metric) -> NeoLemmixForumLocalAttempt? {
        (attempts[eventID] ?? []).filter { $0.eventID == eventID }.min { $0.score.compare(to: $1.score, metric: metric) == .orderedAscending }
    }
    public func revocationTokens(for event:NeoLemmixForumEvent)->[String]{revocations[event.leaderboardID] ?? []}
    public mutating func acknowledgeRevocation(_ token:String,event:NeoLemmixForumEvent){
        revocations[event.leaderboardID]?.removeAll{$0==token}
        if revocations[event.leaderboardID]?.isEmpty==true {revocations.removeValue(forKey:event.leaderboardID)}
    }
    @discardableResult public mutating func record(_ run:NeoLemmixForumSession,event:NeoLemmixForumEvent) throws -> NeoLemmixForumLocalAttempt {
        guard run.eventID==event.leaderboardID,run.rules==event.entry.rules,event.entry.accepts(run.source),run.didWin
        else{throw NeoLemmixForumError.wrongEvent}
        let proof=try run.certifiedEntry()
        if let existing=records(for:event).first(where:{$0.proofDigest==proof.proofDigest}){return existing}
        let record=NeoLemmixForumLocalAttempt(eventID:event.leaderboardID,score:proof.proven,proofDigest:proof.proofDigest,checkpoint:run.checkpoint)
        attempts[event.leaderboardID,default:[]].append(record);return record
    }
    public func submission(event:NeoLemmixForumEvent,source:NeoLemmixForumSource) throws -> NeoLemmixForumSubmission?{
        guard revocationTokens(for:event).isEmpty,let token=tokens[event.leaderboardID],let best=personalBest(for:event) else{return nil}
        let request=NeoLemmixForumSubmission(eventID:event.leaderboardID,participantToken:token,finalTick:best.checkpoint.tick,commands:best.checkpoint.commands)
        let checked=try NeoLemmixForumLeaderboardVerifier.verify(request,event:event,source:source)
        guard checked.score==best.score,checked.proofDigest==best.proofDigest else{throw NeoLemmixForumError.outcomeMismatch}
        return request
    }
}
public struct NeoLemmixForumStandings:Sendable {
    public struct Row:Equatable,Sendable{public let rank:Int;public let alias:String;public let score:NeoLemmixForumScore}
    public let event:NeoLemmixForumEvent
    private var best:[String:NeoLemmixForumVerifiedScore]=[:]
    public init(event:NeoLemmixForumEvent){self.event=event}
    public mutating func accept(_ score:NeoLemmixForumVerifiedScore) throws {
        guard score.eventID==event.leaderboardID else{throw NeoLemmixForumError.wrongEvent}
        if let old=best[score.participantToken],score.score.compare(to:old.score,metric:event.entry.rules.metric) != .orderedAscending{return}
        best[score.participantToken]=score
    }
    public mutating func remove(participantToken:String){best.removeValue(forKey:participantToken)}
    public var rows:[Row]{
        let sorted=best.values.sorted{a,b in
            let order=a.score.compare(to:b.score,metric:event.entry.rules.metric)
            return order == .orderedSame ? a.participantToken<b.participantToken : order == .orderedAscending
        }
        var previous:NeoLemmixForumScore?,rank=0
        return sorted.enumerated().map{index,result in
            if previous?.compare(to:result.score,metric:event.entry.rules.metric) != .orderedSame{rank=index+1}
            previous=result.score
            let alias=String(NeoLemmixForumSource.hash(Data((event.leaderboardID+":"+result.participantToken).utf8)).prefix(8))
            return .init(rank:rank,alias:alias,score:result.score)
        }
    }
}
