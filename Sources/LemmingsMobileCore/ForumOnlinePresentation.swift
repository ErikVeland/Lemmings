import Foundation
import NxlvKit

/// Shared menu/picker state across native Apple frontends. Neither a
/// consent choice nor a display label implies a configured score service.
public enum ForumOnlinePresentation {
    public static func candidateEnabled(resources:URL? = Bundle.main.resourceURL) -> Bool {
        #if FORUM_MIXED_CHALLENGES
        return true
        #else
        guard let root=resources?.appendingPathComponent("Progression/ForumMixed") else { return false }
        let old=root.appendingPathComponent("candidate-activation-v1.txt")
        let new=root.appendingPathComponent("candidate-activation-v2.txt")
        return FileManager.default.fileExists(atPath:old.path) != FileManager.default.fileExists(atPath:new.path)
            && (try? MobileForumDaily.activeSchedule(resources:resources)) != nil
        #endif
    }
    public static var countryGroups:[String] {
        Set(ForumOnlineIdentity.countryCodes.map { String($0.prefix(1)) }).sorted()
    }
    public static func countries(group:String) -> [String] {
        ForumOnlineIdentity.countryCodes.filter { $0.hasPrefix(group) }.sorted()
    }
    public static func countryLabel(_ code:String?,locale:Locale = .current) -> String {
        guard let code, ForumOnlineIdentity.countryCodes.contains(code) else { return L10n.text("No country") }
        return (locale.localizedString(forRegionCode:code) ?? code) + " · " + code
    }
    public static func status(_ outbox:ForumOnlineOutbox?) -> String {
        guard let outbox else { return L10n.text("Daily rankings settings unavailable.") }
        let connected=ForumOnlineEndpoint.configured() != nil
        switch outbox.consent {
        case .undecided: return L10n.text("Online daily rankings are optional.")
        case .disabled: return outbox.pendingCount == 0 ? L10n.text("Playing privately.") : L10n.text(connected ? "Withdrawal queued." : "Withdrawal queued; service is not connected.")
        case .enabled:
            if outbox.needsIdentity { return L10n.text("Choose public initials once to queue your verified daily scores.") }
            if outbox.pendingCount > 0 { return L10n.text(connected ? "Verified scores queued for automatic submission." : "Verified scores queued locally. Online service is not connected.") }
            if outbox.rejectedSubmissionCount>0 {return L10n.text("Some scores could not be verified by the service.")}
            return L10n.text(connected ? "Automatic daily rankings enabled." : "Online daily rankings selected. Online service is not connected.")
        }
    }
    public static var consentText:[String] { [
        L10n.text("Share new verified daily challenge scores automatically, once you choose public initials."),
        L10n.text("Your public entry uses 1–3 uppercase initials and an optional country. No country is the default."),
        L10n.text(ForumOnlineEndpoint.configured() == nil ? "This candidate build stores your choice and proof locally. It has no online score connection." : "Verified replays are submitted to the ranking service. Public initials and optional country are shown with your score, not your account or location. Network providers process your address during delivery; no country is inferred."),
        L10n.text("You can play privately, change your choice or request removal separately from anonymous rescue counts.")
    ] }
    public static func identity(_ draft:String,country:String?) -> ForumOnlineIdentity? {
        try? .init(initials:draft,country:country)
    }
    public static func adding(_ letter:String,to draft:String) -> String {
        guard draft.utf8.count < 3, letter.utf8.count == 1,
              letter.utf8.first.map({ (65...90).contains($0) }) == true else { return draft }
        return draft + letter
    }
}

public struct ForumOnlinePublicRow: Codable, Equatable, Sendable {
    public enum Result:Codable,Equatable,Sendable {
        case classic(ClassicForumChallengeScore)
        case lemmings2(Lemmings2ForumScore)
        case neoLemmix(NeoLemmixForumScore)
        case chronicles(Lemmings3ForumScore)
        private enum CodingKeys:String,CodingKey { case engine,metrics }
        private enum Engine:String,Codable { case classic,lemmings2,neoLemmix,chronicles }
        public init(from decoder:Decoder)throws {
            let b=try decoder.container(keyedBy:CodingKeys.self)
            switch try b.decode(Engine.self,forKey:.engine) {
            case .classic:self = .classic(try b.decode(ClassicForumChallengeScore.self,forKey:.metrics))
            case .lemmings2:self = .lemmings2(try b.decode(Lemmings2ForumScore.self,forKey:.metrics))
            case .neoLemmix:self = .neoLemmix(try b.decode(NeoLemmixForumScore.self,forKey:.metrics))
            case .chronicles:self = .chronicles(try b.decode(Lemmings3ForumScore.self,forKey:.metrics))
            }
        }
        public func encode(to encoder:Encoder)throws {
            var b=encoder.container(keyedBy:CodingKeys.self)
            switch self {
            case .classic(let score):try b.encode(Engine.classic,forKey:.engine);try b.encode(score,forKey:.metrics)
            case .lemmings2(let score):try b.encode(Engine.lemmings2,forKey:.engine);try b.encode(score,forKey:.metrics)
            case .neoLemmix(let score):try b.encode(Engine.neoLemmix,forKey:.engine);try b.encode(score,forKey:.metrics)
            case .chronicles(let score):try b.encode(Engine.chronicles,forKey:.engine);try b.encode(score,forKey:.metrics)
            }
        }
        var label:String {
            switch self {
            case .classic(let score): MobileForumDaily.scoreLabel(score)
            case .lemmings2(let score): MobileForumDailyArchive.scoreLabel(score)
            case .neoLemmix(let score): MobileForumDailyArchive.scoreLabel(score)
            case .chronicles(let score): MobileForumDailyArchive.scoreLabel(score)
            }
        }
    }
    public let rank:Int
    public let boardToken:String
    public let initials:String
    public let country:String?
    public let result:Result
    public init(rank:Int,boardToken:String,initials:String,country:String?,result:Result) throws {
        guard rank > 0, (8...128).contains(boardToken.utf8.count),
          boardToken.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
          (try? ForumOnlineIdentity(initials:initials,country:country)) != nil else { throw ForumOnlineError.invalidEvidence }
        self.rank=rank; self.boardToken=boardToken; self.initials=initials; self.country=country; self.result=result
    }
    private enum CodingKeys:String,CodingKey {case rank,boardToken = "anonymousEntrantID",initials,country,result = "score"}
    public init(from decoder:Decoder)throws {
        let b=try decoder.container(keyedBy:CodingKeys.self)
        try self.init(rank:b.decode(Int.self,forKey:.rank),boardToken:b.decode(String.self,forKey:.boardToken),
                      initials:b.decode(String.self,forKey:.initials),country:b.decodeIfPresent(String.self,forKey:.country),result:b.decode(Result.self,forKey:.result))
    }
    public func encode(to encoder:Encoder)throws {
        var b=encoder.container(keyedBy:CodingKeys.self)
        try b.encode(rank,forKey:.rank);try b.encode(boardToken,forKey:.boardToken);try b.encode(initials,forKey:.initials)
        if let country {try b.encode(country,forKey:.country)} else {try b.encodeNil(forKey:.country)}
        try b.encode(result,forKey:.result)
    }
    public var label:String { "\(rank). \(initials)" + (country.map { " · " + $0 } ?? "") + " · " + result.label }
}

/// There is no production data provider. A fixture or eventual qualified
/// service may inject only verified public rows (no raw proof or secret).
public enum ForumOnlineBoardState: Equatable, Sendable {
    case unavailable
    case loading
    case failed
    case verified([ForumOnlinePublicRow])
    public func details(country:String?) -> [String] {
        if let country, !ForumOnlineIdentity.countryCodes.contains(country) { return [L10n.text("Country unavailable.")] }
        switch self {
        case .unavailable: return [L10n.text("Online standings are not connected in this build."),L10n.text("No public scores have been loaded.")]
        case .loading: return [L10n.text("Loading verified standings…")]
        case .failed: return [L10n.text("Standings could not be loaded. Try again.")]
        case .verified(let rows):
            // Country responses are independently ranked server-side, never
            // filtered from the worldwide ranking and relabelled.
            guard country == nil || rows.allSatisfy({ $0.country == country }) else {
                return [L10n.text("Country standings unavailable.")]
            }
            return rows.isEmpty ? [L10n.text("No verified public scores yet.")] : rows.map(\.label)
        }
    }
}


public struct ForumOnlineBoardResponse:Codable,Equatable,Sendable {
    public let challengeID:String
    public let standings:[ForumOnlinePublicRow]
    public func presentation(for query:ForumOnlineBoardQuery)throws -> ForumOnlineBoardState {
        let expected:String,country:String?
        switch query {
        case .worldwide(let id):expected=id;country=nil
        case .country(let id,let code):expected=id;country=code
        }
        _ = try query.path()
        guard challengeID == expected, standings.count <= 1_000,
              Set(standings.map(\.boardToken)).count == standings.count,
              country == nil || standings.allSatisfy({$0.country == country}),
              standings.enumerated().allSatisfy({ index,row in
                index == 0 ? row.rank == 1 : row.rank == standings[index-1].rank || row.rank == index+1
              }) else {throw ForumOnlineError.invalidEvidence}
        return .verified(standings)
    }
}
