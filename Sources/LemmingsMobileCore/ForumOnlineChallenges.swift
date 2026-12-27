import Foundation
import NxlvKit

/// Independent of ordinary rescue totals, country contribution, Game Center
/// names, profile UUIDs and cloud saves. Never infer a country from device data.
public enum ForumOnlineConsent: String, Codable, Sendable { case undecided, disabled, enabled }
public enum ForumOnlineError: Error, Equatable, Sendable { case invalidIdentity, invalidEvidence, invalidReceipt, invalidOutbox }

public struct ForumOnlineIdentity: Codable, Equatable, Sendable {
    public static let countryCodes = Set("AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW".split(separator:" ").map(String.init))
    public let initials: String
    public let country: String?
    public init(initials: String, country: String? = nil) throws {
        guard (1...3).contains(initials.utf8.count), initials.utf8.allSatisfy({ (65...90).contains($0) }),
              country.map(Self.countryCodes.contains) ?? true else { throw ForumOnlineError.invalidIdentity }
        self.initials = initials; self.country = country
    }
    private enum CodingKeys: String, CodingKey { case initials, country }
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(initials: box.decode(String.self, forKey: .initials), country: box.decodeIfPresent(String.self, forKey: .country))
    }
}

/// Canonical, typed native proof. The server must independently load the exact
/// catalogue/source/rules and replay the action log. No claimed score or clock.
/// No player identity, account ID, local file location or original assets here.
public struct ForumOnlineProof: Codable, Equatable, Sendable {
    public enum ActionLog: Codable, Equatable, Sendable {
        case classic([ClassicDOSReplayEvent])
        case lemmings2([Lemmings2TimedEvent])
        case neoLemmix([NeoLemmixReplayCommand])
        case chronicles([Lemmings3ForumInput])
        private enum CodingKeys: String,CodingKey { case engine, events, commands, inputs }
        private enum Engine: String,Codable { case classic, lemmings2, neoLemmix, chronicles }
        public init(from decoder:Decoder) throws {
            let box = try decoder.container(keyedBy:CodingKeys.self)
            switch try box.decode(Engine.self,forKey:.engine) {
            case .classic: self = .classic(try box.decode([ClassicDOSReplayEvent].self,forKey:.events))
            case .lemmings2: self = .lemmings2(try box.decode([Lemmings2TimedEvent].self,forKey:.events))
            case .neoLemmix: self = .neoLemmix(try box.decode([NeoLemmixReplayCommand].self,forKey:.commands))
            case .chronicles: self = .chronicles(try box.decode([Lemmings3ForumInput].self,forKey:.inputs))
            }
        }
        public func encode(to encoder:Encoder) throws {
            var box = encoder.container(keyedBy:CodingKeys.self)
            switch self {
            case .classic(let events): try box.encode(Engine.classic,forKey:.engine); try box.encode(events,forKey:.events)
            case .lemmings2(let events): try box.encode(Engine.lemmings2,forKey:.engine); try box.encode(events,forKey:.events)
            case .neoLemmix(let commands): try box.encode(Engine.neoLemmix,forKey:.engine); try box.encode(commands,forKey:.commands)
            case .chronicles(let inputs): try box.encode(Engine.chronicles,forKey:.engine); try box.encode(inputs,forKey:.inputs)
            }
        }
    }
    public let replayVersion: Int
    public let canonicalChallengeID: String
    public let utcDay: Int
    public let edition: String
    public let catalogueHash: String
    public let sourceHash: String
    public let rulesHash: String
    public let proofDigest: String
    public let finalTick: Int
    public let actionLog: ActionLog
    fileprivate static func hash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    fileprivate var valid: Bool {
        guard replayVersion == 1, (0...1_000_000).contains(utcDay),
              canonicalChallengeID.utf8.count <= 4096,
              canonicalChallengeID.hasPrefix(edition + ":" + String(utcDay) + ":"),
              [catalogueHash,sourceHash,rulesHash,proofDigest].allSatisfy(Self.hash),
              (1...100_000).contains(finalTick) else { return false }
        switch actionLog {
        case .classic(let actions): return finalTick <= ClassicDOSReplayPlayer.defaultTickLimit && actions.count <= 50_000 && actions.allSatisfy { $0.tick >= 0 && $0.tick <= finalTick }
        case .lemmings2(let actions): return finalTick <= Lemmings2ForumSession.maximumTicks && actions.count <= 50_000 && actions.allSatisfy { $0.tick >= 0 && $0.tick <= finalTick }
        case .neoLemmix(let actions): return finalTick <= NeoLemmixForumSession.hardTickLimit && actions.count <= 50_000 && actions.allSatisfy { $0.tick >= 0 && $0.tick <= finalTick }
        case .chronicles(let actions): return finalTick <= Lemmings3ForumSession.tickLimit && actions.count <= 50_000 && actions.allSatisfy { $0.tick >= 0 && $0.tick <= finalTick }
        }
    }
    private init(event: ForumMixedEvent, catalogueHash: String, proofDigest: String, finalTick: Int,
                 sourceHash: String, rulesHash: String, actionLog: ActionLog) throws {
        self.replayVersion = 1; canonicalChallengeID = event.leaderboardID; utcDay = event.utcDay; edition = event.edition
        self.catalogueHash = catalogueHash; self.sourceHash = sourceHash; self.rulesHash = rulesHash
        self.proofDigest = proofDigest; self.finalTick = finalTick; self.actionLog = actionLog
        guard valid else { throw ForumOnlineError.invalidEvidence }
    }
    // These constructors consume the freshly verified outcome from the native
    // archive, never a user-entered score/identity. A remote verifier must
    // independently repeat qualification even for locally decoded records.
    static func classic(_ record: ClassicForumChallengeRecordedAttempt, event: ForumMixedEvent, catalogueHash: String) throws -> Self {
        guard case .classic(let e) = event.variant, record.mode == .replayVerified, !e.rules.noRewind,
              record.leaderboardID == event.leaderboardID, record.utcDay == event.utcDay else { throw ForumOnlineError.invalidEvidence }
        return try .init(event:event,catalogueHash:catalogueHash,proofDigest:record.proofDigest,finalTick:record.score.ticks,
                         sourceHash:e.levelFingerprint,rulesHash:e.rulesFingerprint,actionLog:.classic(record.events))
    }
    static func lemmings2(_ record: Lemmings2ForumLocalAttempt,event: ForumMixedEvent,catalogueHash:String) throws -> Self {
        guard case .lemmings2(let e) = event.variant, record.eventID == event.leaderboardID,
              record.checkpoint.eventID == record.eventID, record.score.ticks == record.checkpoint.tick else { throw ForumOnlineError.invalidEvidence }
        return try .init(event:event,catalogueHash:catalogueHash,proofDigest:record.proofDigest,finalTick:record.checkpoint.tick,
                         sourceHash:e.sourceFingerprint,rulesHash:e.rulesFingerprint,actionLog:.lemmings2(record.checkpoint.events))
    }
    static func neo(_ record: NeoLemmixForumLocalAttempt,event: ForumMixedEvent,catalogueHash:String) throws -> Self {
        guard case .neoLemmix(let e) = event.variant, record.eventID == event.leaderboardID,
              record.checkpoint.eventID == record.eventID, record.score.ticks == record.checkpoint.tick else { throw ForumOnlineError.invalidEvidence }
        return try .init(event:event,catalogueHash:catalogueHash,proofDigest:record.proofDigest,finalTick:record.checkpoint.tick,
                         sourceHash:e.sourceFingerprint,rulesHash:e.rulesFingerprint,actionLog:.neoLemmix(record.checkpoint.commands))
    }
    static func chronicles(_ record: Lemmings3ForumLocalAttempt,event: ForumMixedEvent,catalogueHash:String) throws -> Self {
        guard case .chronicles(let e) = event.variant, record.eventID == event.leaderboardID,
              record.checkpoint.eventID == record.eventID, record.score.ticks == record.checkpoint.tick else { throw ForumOnlineError.invalidEvidence }
        return try .init(event:event,catalogueHash:catalogueHash,proofDigest:record.proofDigest,finalTick:record.checkpoint.tick,
                         sourceHash:e.sourceFingerprint,rulesHash:e.rulesFingerprint,actionLog:.chronicles(record.checkpoint.inputs))
    }
}

public struct ForumOnlineSubmission: Codable, Equatable, Sendable {
    public let proof: ForumOnlineProof
    public let claimSecret: UUID
    public let initials: String
    public let country: String?
    fileprivate var valid: Bool { proof.valid && (try? ForumOnlineIdentity(initials: initials, country: country)) != nil }
    fileprivate init(proof:ForumOnlineProof,claimSecret:UUID,initials:String,country:String?) {
        self.proof=proof; self.claimSecret=claimSecret; self.initials=initials; self.country=country
    }
    private enum CodingKeys:String,CodingKey { case proof,claimSecret,initials,country }
    public init(from decoder:Decoder) throws {
        let box = try decoder.container(keyedBy:CodingKeys.self)
        let raw = try box.decode(String.self,forKey:.claimSecret)
        guard let claim = UUID(uuidString:raw), claim.uuidString.lowercased() == raw else { throw ForumOnlineError.invalidEvidence }
        self.init(proof:try box.decode(ForumOnlineProof.self,forKey:.proof),claimSecret:claim,
            initials:try box.decode(String.self,forKey:.initials),country:try box.decodeIfPresent(String.self,forKey:.country))
        guard valid else { throw ForumOnlineError.invalidEvidence }
    }
    public func encode(to encoder:Encoder) throws {
        var box = encoder.container(keyedBy:CodingKeys.self)
        try box.encode(proof,forKey:.proof); try box.encode(claimSecret.uuidString.lowercased(),forKey:.claimSecret)
        try box.encode(initials,forKey:.initials)
        if let country { try box.encode(country,forKey:.country) } else { try box.encodeNil(forKey:.country) }
    }
}
public struct ForumOnlineWithdrawal: Codable, Equatable, Sendable {
    public let challengeID: String
    public let claimSecret: UUID
    fileprivate init(challengeID:String,claimSecret:UUID) { self.challengeID=challengeID; self.claimSecret=claimSecret }
    private enum CodingKeys:String,CodingKey { case challengeID,claimSecret }
    public init(from decoder:Decoder) throws {
        let box = try decoder.container(keyedBy:CodingKeys.self)
        let raw = try box.decode(String.self,forKey:.claimSecret)
        let challenge = try box.decode(String.self,forKey:.challengeID)
        guard let claim=UUID(uuidString:raw), claim.uuidString.lowercased() == raw,
              !challenge.isEmpty, challenge.utf8.count <= 4096 else { throw ForumOnlineError.invalidEvidence }
        self.init(challengeID:challenge,claimSecret:claim)
    }
    public func encode(to encoder:Encoder) throws {
        var box=encoder.container(keyedBy:CodingKeys.self)
        try box.encode(challengeID,forKey:.challengeID); try box.encode(claimSecret.uuidString.lowercased(),forKey:.claimSecret)
    }
}
public enum ForumOnlineOperation: Codable, Equatable, Sendable {
    case submit(ForumOnlineSubmission)
    case withdraw(ForumOnlineWithdrawal)
    public var path: String {
        switch self {
        case .submit: "/lemmings-challenges/v1/submissions"
        case .withdraw: "/lemmings-challenges/v1/withdrawals"
        }
    }
    /// Canonical request bytes. No network operation is implied.
    public func body() throws -> Data {
        let encoder=JSONEncoder(); encoder.outputFormatting=[.sortedKeys]
        switch self { case .submit(let value): return try encoder.encode(value)
        case .withdraw(let value): return try encoder.encode(value) }
    }
}
public struct ForumOnlineReceipt: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable { case accepted, unchanged, revoked, withdrawn }
    public let outcome: Outcome
    public let changed: Bool
    public init(outcome: Outcome, changed: Bool) { self.outcome = outcome; self.changed = changed }
}

/// Every new completion after explicit opt-in is captured durably. The first
/// completion waits locally for initials. Existing archive history is never
/// enumerated. Per-board opaque claim secrets persist for withdrawal across
/// restarts, never as a cross-board or profile ID.
public struct ForumOnlineOutbox: Codable, Equatable, Sendable {
    public private(set) var consent: ForumOnlineConsent = .undecided
    public private(set) var identity: ForumOnlineIdentity?
    private var awaitingIdentity: [ForumOnlineProof] = []
    private var submissions: [ForumOnlineSubmission] = []
    private var withdrawals: [ForumOnlineWithdrawal] = []
    private var claims: [String:UUID] = [:]
    private var seen: Set<String> = []
    private var rejectedCount: Int?
    public var rejectedSubmissionCount:Int {rejectedCount ?? 0}
    public init() {}
    public var needsIdentity: Bool { consent == .enabled && identity == nil && !awaitingIdentity.isEmpty }
    public var pendingCount: Int { awaitingIdentity.count + submissions.count + withdrawals.count }
    public var nextOperation: ForumOnlineOperation? {
        if let first = withdrawals.first { return .withdraw(first) }
        if consent == .enabled, let first = submissions.first { return .submit(first) }
        return nil
    }
    public mutating func setConsent(_ enabled: Bool) {
        if enabled {
            consent = .enabled
        } else {
            consent = .disabled
            for (board,secret) in claims.sorted(by: { $0.key < $1.key }) {
                let revoke = ForumOnlineWithdrawal(challengeID:board,claimSecret:secret)
                if !withdrawals.contains(revoke) { withdrawals.append(revoke) }
            }
            claims.removeAll(); awaitingIdentity.removeAll(); submissions.removeAll(); seen.removeAll(); rejectedCount=nil; identity = nil
        }
    }
    public mutating func setIdentity(_ value: ForumOnlineIdentity) throws {
        guard consent == .enabled, needsIdentity else { throw ForumOnlineError.invalidIdentity }
        identity = value
        let pending = awaitingIdentity; awaitingIdentity.removeAll()
        for proof in pending { enqueue(proof, identity:value) }
    }
    private func identityKey(_ proof: ForumOnlineProof) -> String {
        proof.canonicalChallengeID + ":" + proof.proofDigest
    }
    mutating func capture(_ proof: ForumOnlineProof) throws {
        guard consent == .enabled else { return }
        guard proof.valid else { throw ForumOnlineError.invalidEvidence }
        guard seen.insert(identityKey(proof)).inserted else { return }
        if let identity { enqueue(proof, identity:identity) }
        else { awaitingIdentity.append(proof) }
    }
    private mutating func enqueue(_ proof: ForumOnlineProof, identity:ForumOnlineIdentity) {
        let board = proof.canonicalChallengeID
        let claim = claims[board] ?? UUID()
        claims[board] = claim
        submissions.append(.init(proof:proof,claimSecret:claim,initials:identity.initials,country:identity.country))
    }
    public mutating func acknowledge(_ operation: ForumOnlineOperation, receipt: ForumOnlineReceipt) throws {
        // A response for a different operation, or a late submit after opt-out,
        // cannot retire a pending withdrawal.
        guard nextOperation == operation else { throw ForumOnlineError.invalidReceipt }
        switch operation {
        case .submit:
            guard receipt.outcome == .accepted || receipt.outcome == .unchanged else { throw ForumOnlineError.invalidReceipt }
            submissions.removeFirst()
        case .withdraw:
            guard receipt.outcome == .withdrawn || receipt.outcome == .revoked || receipt.outcome == .unchanged else {
                throw ForumOnlineError.invalidReceipt
            }
            withdrawals.removeFirst()
        }
    }
    mutating func reject(_ operation:ForumOnlineOperation)throws {
        guard nextOperation==operation,case .submit=operation else{throw ForumOnlineError.invalidReceipt}
        submissions.removeFirst()
        rejectedCount=min(1_000_000,(rejectedCount ?? 0)+1)
    }
    func checked() throws -> Self {
        guard submissions.allSatisfy({ $0.valid && claims[$0.proof.canonicalChallengeID] == $0.claimSecret }),
              awaitingIdentity.allSatisfy(\.valid),
              (consent == .enabled || (submissions.isEmpty && awaitingIdentity.isEmpty && claims.isEmpty && identity == nil)),
              (identity == nil || awaitingIdentity.isEmpty),
              (identity != nil || submissions.isEmpty),
              submissions.allSatisfy({ seen.contains(identityKey($0.proof)) }),
              awaitingIdentity.allSatisfy({ seen.contains(identityKey($0)) }) else { throw ForumOnlineError.invalidOutbox }
        return self
    }
}

/// Canonical query paths; the gated transport exclusively controls destination.
public enum ForumOnlineBoardQuery: Equatable, Sendable {
    case worldwide(challengeID:String)
    case country(challengeID:String, code:String)
    public func path() throws -> String {
        let board: String, country: String?
        switch self {
        case .worldwide(let id): board=id; country=nil
        case .country(let id, let code): board=id; country=code
        }
        guard !board.isEmpty, board.utf8.count <= 4096,
              country.map(ForumOnlineIdentity.countryCodes.contains) ?? true,
              let encoded = board.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn:"-._~"))) else {
            throw ForumOnlineError.invalidIdentity
        }
        return "/lemmings-challenges/v1/boards/" + encoded + (country.map { "/country/" + $0 } ?? "")
    }
}
