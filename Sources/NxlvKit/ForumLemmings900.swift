import CryptoKit
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum Forum900Error: Error, Equatable, Sendable {
    case invalidPlaylist, wrongSource, wrongLevel, activeLevel, noActiveLevel, expired
    case malformedReplay, rejectedInput, resultMismatch, nonMonotonicClock
}

/// Lemmings 900 is a separately identified local multi-level challenge:
/// https://www.lemmingsforums.net/index.php?topic=7446.0
/// One predeclared public list; 900 real seconds including loading and menus.
/// This first native adapter is original Classic only. No online ranking or
/// proof of real-world elapsed time is implied by a deterministic action log.
public struct Forum900ClassicLevel: Codable, Equatable, Sendable {
    public let edition: ClassicTitle
    public let rank: String
    public let number: Int
    public let title: String
    public let sourceFingerprint: String
    public let initialStateHash: String
    public let population: Int
    public var id: String {
        "classic-900:\(edition.rawValue):\(rank):\(number):\(sourceFingerprint)"
    }
    public init(edition:ClassicTitle, rank:String, number:Int, title:String, pristine:ClassicDOSSimulation) throws {
        guard pristine.tickCount == 0, pristine.lemmings.isEmpty, pristine.challengeRules == nil,
            pristine.configuration.mechanics == ClassicDOSMechanics(title:edition,rank:rank),
            pristine.configuration.totalLemmings > 0 else { throw Forum900Error.wrongSource }
        self.edition=edition;self.rank=rank;self.number=number;self.title=title
        sourceFingerprint=pristine.levelSourceFingerprint
        initialStateHash=ClassicDOSReplayRecorder.stateHash(of:pristine)
        population=pristine.configuration.totalLemmings
        guard valid else { throw Forum900Error.wrongSource }
    }
    fileprivate static func hash(_ s:String)->Bool {
        s.utf8.count==64 && s.utf8.allSatisfy{(48...57).contains($0)||(97...102).contains($0)}
    }
    fileprivate var valid:Bool {
        let limit:Int?
        switch edition {
        case .lemmings: limit=["Fun","Tricky","Taxing","Mayhem"].contains(rank) ? 30:nil
        case .ohNoMoreLemmings: limit=["Tame","Crazy","Wild","Wicked","Havoc"].contains(rank) ? 20:nil
        case .xmasLemmings1991,.xmasLemmings1992: limit=rank=="Xmas" ? 4:nil
        default: limit=nil // separately qualify Macintosh-source Holiday and other ports
        }
        guard let limit else {return false}
        return ClassicForumChallengeEntry.safeIdentifier(rank) && (1...limit).contains(number) &&
            !title.isEmpty && title.utf8.count<=256 &&
            Self.hash(sourceFingerprint) && Self.hash(initialStateHash) && (1...1000).contains(population)
    }
    public func accepts(_ pristine:ClassicDOSSimulation)->Bool {
        valid && pristine.tickCount==0 && pristine.lemmings.isEmpty && pristine.challengeRules==nil &&
        pristine.configuration.mechanics==ClassicDOSMechanics(title:edition,rank:rank) &&
        pristine.configuration.totalLemmings==population &&
        pristine.levelSourceFingerprint==sourceFingerprint &&
        ClassicDOSReplayRecorder.stateHash(of:pristine)==initialStateHash
    }
}

public struct Forum900ClassicPlaylist: Codable, Equatable, Sendable {
    public static let source = "https://www.lemmingsforums.net/index.php?topic=7446.0"
    public let edition: String
    public let levels: [Forum900ClassicLevel]
    public init(edition:String,levels:[Forum900ClassicLevel]) throws {
        guard ClassicForumChallengeEntry.safeIdentifier(edition),(1...128).contains(levels.count),
            levels.allSatisfy(\.valid),Set(levels.map(\.id)).count==levels.count else {throw Forum900Error.invalidPlaylist}
        self.edition=edition;self.levels=levels
    }
    private enum CodingKeys:String,CodingKey {case edition,levels}
    public init(from decoder:Decoder)throws {
        let b=try decoder.container(keyedBy:CodingKeys.self)
        try self.init(edition:b.decode(String.self,forKey:.edition),levels:b.decode([Forum900ClassicLevel].self,forKey:.levels))
    }
    /// Ordered list identity is independent of a mutable player result.
    public var fingerprint:String {
        let bytes=Data(([edition]+levels.map{$0.id+":"+$0.initialStateHash}).joined(separator:"\n").utf8)
        return SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
    }
}

/// Exact final branch of an original native Classic level, which may be
/// incomplete. An outcome is computed by replaying accepted live inputs from
/// pristine, never by trusting a caller's saved count. Rewind input does not
/// inflate the result: only the branch active at exit/deadline is evidence.
public struct Forum900ClassicPrefix: Codable, Equatable, Sendable {
    public static let version=1
    public let version:Int
    public let levelID:String
    public let tick:Int
    public let events:[ClassicDOSReplayEvent]
    public init(version:Int=Self.version,levelID:String,tick:Int,events:[ClassicDOSReplayEvent]) {
        self.version=version;self.levelID=levelID;self.tick=tick;self.events=events
    }
}

public struct Forum900VerifiedPrefix: Equatable, Sendable {
    public let levelID:String
    public let saved:Int
    public let tick:Int
    public let complete:Bool
    public let finalStateHash:String
    public let proofDigest:String
    fileprivate init(levelID:String,saved:Int,tick:Int,complete:Bool,finalStateHash:String,proofDigest:String) {
        self.levelID=levelID;self.saved=saved;self.tick=tick;self.complete=complete
        self.finalStateHash=finalStateHash;self.proofDigest=proofDigest
    }
}

public enum Forum900ClassicPrefixVerifier {
    public static func verify(_ prefix:Forum900ClassicPrefix, level:Forum900ClassicLevel,
                              pristine:ClassicDOSSimulation) throws -> Forum900VerifiedPrefix {
        guard level.accepts(pristine),prefix.levelID==level.id else {throw Forum900Error.wrongSource}
        guard prefix.version==Forum900ClassicPrefix.version,
              (0...ClassicDOSReplayPlayer.defaultTickLimit).contains(prefix.tick),
              prefix.events.count<=50_000,
              prefix.events.allSatisfy({$0.afterTick == true && (0...prefix.tick).contains($0.tick)}),
              zip(prefix.events,prefix.events.dropFirst()).allSatisfy({$0.0.tick <= $0.1.tick})
        else {throw Forum900Error.malformedReplay}
        var sim=pristine
        var cursor=0
        func apply() throws {
            while cursor<prefix.events.count && prefix.events[cursor].tick==sim.tickCount {
                guard !sim.isComplete else {throw Forum900Error.rejectedInput}
                let event=prefix.events[cursor]
                switch event.action {
                case let .assign(id,skill):
                    guard sim.assign(skill,to:id) == .assigned else {throw Forum900Error.rejectedInput}
                case .releaseRate(let rate):
                    guard (1...99).contains(rate) else {throw Forum900Error.rejectedInput}
                    sim.setReleaseRate(rate)
                    guard sim.releaseRate==rate else {throw Forum900Error.rejectedInput}
                case .nuke:
                    guard !sim.isNuking else {throw Forum900Error.rejectedInput}
                    sim.beginNuke()
                    guard sim.isNuking else {throw Forum900Error.rejectedInput}
                case .bonusSkill:
                    // Classic original-baseline candidate: no unrelated
                    // campaign-earned added stock. Pause, frame-step, rewind,
                    // fast-forward and native nuke are allowed.
                    throw Forum900Error.rejectedInput
                }
                cursor+=1
            }
        }
        try apply()
        while sim.tickCount<prefix.tick {
            guard !sim.isComplete else {throw Forum900Error.malformedReplay}
            _=sim.tick()
            try apply()
        }
        guard sim.tickCount==prefix.tick,cursor==prefix.events.count,
              (0...level.population).contains(sim.savedCount) else {throw Forum900Error.resultMismatch}
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let digest=SHA256.hash(data:try encoder.encode(prefix)).map{String(format:"%02x",$0)}.joined()
        return .init(levelID:level.id,saved:sim.savedCount,tick:sim.tickCount,complete:sim.isComplete,
                     finalStateHash:ClassicDOSReplayRecorder.stateHash(of:sim),proofDigest:digest)
    }
}

/// Local auditable result: exact partial native replay for each banked level,
/// timing observations are explicitly NOT authenticated real-time proof.
public struct Forum900BankedLevel: Codable, Equatable, Sendable {
    public enum Reason:String,Codable,Sendable {case completed,manualExit,deadline}
    public let levelID:String
    public let saved:Int
    public let elapsedMilliseconds:Int
    public let reason:Reason
    public let prefix:Forum900ClassicPrefix
    public let proofDigest:String
    public let finalStateHash:String
}
public struct Forum900LocalResult: Codable, Equatable, Sendable {
    public let playlistFingerprint:String
    public let levels:[Forum900BankedLevel]
    public let elapsedMilliseconds:Int
    public var saved:Int {levels.reduce(0){$0+$1.saved}}
    /// A native proof can establish saved counts, not a human's live
    /// uninterrupted timing. Never submit this local result as online evidence.
    public var eligibleForOnlineRanking:Bool {false}
}

/// Session owns the native original simulation and a monotonic clock. Scene
/// pauses, menus, loading and rewinds do not pause the independent timer.
/// The timer starts when this session is initialised, before any level load.
/// Process death abandons an active attempt; no resumable clock snapshot
/// allows a restart or device clock change to gain time.
public struct Forum900ClassicSession: Sendable {
    public static let duration:TimeInterval = 900
    public enum State:String,Sendable {case running,finished,invalidated}
    private struct Active:Sendable {
        let level:Forum900ClassicLevel
        let pristine:ClassicDOSSimulation
        var history:ClassicDOSRewind
    }
    public let playlist:Forum900ClassicPlaylist
    public let attemptID:UUID
    private let now:@Sendable ()->TimeInterval
    private var sampled:TimeInterval = 0
    private var active:Active?
    private var banked:[String:Forum900BankedLevel]=[:]
    public private(set) var state:State = .running
    public init(playlist:Forum900ClassicPlaylist) {
        #if canImport(Darwin)
        var timebase=mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let scale=Double(timebase.numer)/Double(timebase.denom)/1_000_000_000
        let anchor=mach_continuous_time()
        self.init(playlist:playlist,now:{Double(mach_continuous_time()-anchor)*scale})
        #elseif canImport(Glibc)
        let anchor=Self.bootSeconds()
        self.init(playlist:playlist,now:{Self.bootSeconds()-anchor})
        #endif
    }
    /// Internal deterministic testing clock. It never changes the public result
    /// into remotely auditable evidence.
    internal init(playlist:Forum900ClassicPlaylist,now:@escaping @Sendable ()->TimeInterval) {
        self.playlist=playlist;attemptID=UUID();self.now=now
    }
    public var simulation:ClassicDOSSimulation? {active?.history.simulation}
    public var activeLevel:Forum900ClassicLevel? {active?.level}
    public var bankedSaved:Int {banked.values.reduce(0){$0+$1.saved}}
    public var unbankedSaved:Int {active?.history.simulation.savedCount ?? 0}
    public var remaining:TimeInterval {max(0,Self.duration-sampled)}
    public var records:[Forum900BankedLevel] {playlist.levels.compactMap{banked[$0.id]}}
    #if canImport(Glibc)
    private static func bootSeconds()->TimeInterval {
        var stamp=timespec()
        guard clock_gettime(CLOCK_BOOTTIME,&stamp)==0 else {return .nan}
        return Double(stamp.tv_sec)+Double(stamp.tv_nsec)/1_000_000_000
    }
    #endif
    private func milliseconds(_ time:TimeInterval)->Int {
        Int(max(0,min(900_000,time*1000)))
    }
    private mutating func sample() throws -> TimeInterval {
        let time=now()
        guard time.isFinite,time>=sampled,time>=0 else {
            state = .invalidated;active=nil
            throw Forum900Error.nonMonotonicClock
        }
        sampled=min(time,Self.duration)
        return time
    }
    private mutating func bank(reason:Forum900BankedLevel.Reason,at timestamp:TimeInterval) throws {
        guard let current=active else {return}
        let prefix=Forum900ClassicPrefix(levelID:current.level.id,tick:current.history.currentTick,
            events:current.history.appliedCommands.map{.init(tick:$0.tick,action:$0.action,afterTick:true)})
        let checked=try Forum900ClassicPrefixVerifier.verify(prefix,level:current.level,pristine:current.pristine)
        guard checked.finalStateHash==ClassicDOSReplayRecorder.stateHash(of:current.history.simulation),
              checked.saved==current.history.simulation.savedCount,
              reason != .completed || checked.complete else {
            state = .invalidated;active=nil;throw Forum900Error.resultMismatch
        }
        banked[current.level.id] = .init(levelID:current.level.id,saved:checked.saved,
            elapsedMilliseconds:milliseconds(timestamp),reason:reason,prefix:prefix,
            proofDigest:checked.proofDigest,finalStateHash:checked.finalStateHash)
        active=nil
    }
    /// Poll even when a game is paused or the UI enters a menu.
    public mutating func refreshDeadline() throws {
        guard state == .running else {return}
        if try sample() >= Self.duration {
            // Freeze the last admissible native state at the deadline;
            // automatically exit the active level, with no post-deadline input.
            do {try bank(reason:.deadline,at:Self.duration);state = .finished}
            catch {state = .invalidated;active=nil;throw error}
        }
    }
    private mutating func checkBefore() throws {
        try refreshDeadline()
        guard state == .running else {throw Forum900Error.expired}
    }
    /// Any listed level may be selected. A reload/revisit clears its previous
    /// bank contribution immediately, including results banked on an earlier exit.
    /// Source load time is spent after the real timer starts.
    public mutating func enter(levelID:String,pristine:ClassicDOSSimulation) throws {
        try checkBefore()
        guard let level=playlist.levels.first(where:{$0.id==levelID}) else {throw Forum900Error.wrongLevel}
        guard level.accepts(pristine) else {throw Forum900Error.wrongSource}
        guard active==nil || active?.level.id==levelID else {throw Forum900Error.activeLevel}
        try checkBefore()
        banked.removeValue(forKey:levelID)
        active=Active(level:level,pristine:pristine,history:.init(simulation:pristine))
    }
    /// Manual exit is a legitimate partial bank. Verification latency counts
    /// toward the subsequent menu/loading time, but cannot move the captured
    /// result after the deadline.
    public mutating func exitLevel() throws {
        try checkBefore()
        guard active != nil else {throw Forum900Error.noActiveLevel}
        let stamp=try sample()
        if stamp>=Self.duration {try refreshDeadline();return}
        do {try bank(reason:.manualExit,at:stamp)}
        catch {state = .invalidated;active=nil;throw error}
        try refreshDeadline()
    }
    /// A single native tick; fast-forward callers may call it repeatedly but
    /// never bypass deadline checks. A tick completed across the wall clock
    /// boundary is rolled back to the last accepted native tick.
    @discardableResult public mutating func tick() throws -> [ClassicDOSEvent] {
        try checkBefore()
        guard let previousTick=active?.history.currentTick else {throw Forum900Error.noActiveLevel}
        guard active?.history.simulation.isComplete==false else {return []}
        let events=active!.history.tick()
        let stamp=try sample()
        if stamp>=Self.duration {
            guard active!.history.seek(toTick:previousTick) else {
                state = .invalidated;active=nil;throw Forum900Error.resultMismatch
            }
            try refreshDeadline();return []
        }
        if active!.history.simulation.isComplete {
            do {try bank(reason:.completed,at:stamp)}
            catch {state = .invalidated;active=nil;throw error}
            try refreshDeadline()
        }
        return events
    }
    private mutating func input<T>(_ mutate:(inout ClassicDOSRewind)->T) throws -> T? {
        try checkBefore()
        guard let previous=active?.history else {throw Forum900Error.noActiveLevel}
        let value=mutate(&active!.history)
        let stamp=try sample()
        if stamp >= Self.duration {
            active!.history=previous
            try refreshDeadline();return nil
        }
        if active!.history.simulation.isComplete {
            do {try bank(reason:.completed,at:stamp)}
            catch {state = .invalidated;active=nil;throw error}
            try refreshDeadline()
        }
        return value
    }
    @discardableResult public mutating func assign(_ skill:ClassicSkill,to id:Int) throws -> ClassicDOSAssignmentResult? {
        try input{$0.assign(skill,to:id)}
    }
    @discardableResult public mutating func setReleaseRate(_ value:Int) throws -> Bool {
        try input{ state in let before=state.simulation.releaseRate;state.setReleaseRate(value);return state.simulation.releaseRate != before } ?? false
    }
    @discardableResult public mutating func nuke() throws -> Bool {
        try input{state in let before=state.simulation.isNuking;state.beginNuke();return !before && state.simulation.isNuking} ?? false
    }
    @discardableResult public mutating func seek(to tick:Int) throws -> Bool {
        guard (0...ClassicDOSReplayPlayer.defaultTickLimit).contains(tick) else { throw Forum900Error.malformedReplay }
        try checkBefore()
        guard let current=active?.history.currentTick else {throw Forum900Error.noActiveLevel}
        if tick > current {
            // Fast-forward/frame-step uses the same per-tick deadline check.
            // At the boundary, preserve every fully admitted tick rather than
            // discard an entire long forward seek.
            while state == .running, let live=active?.history.currentTick, live<tick {
                _=try self.tick()
            }
            if let live=active?.history.currentTick {return live == tick}
            return false
        }
        // A backward seek may need to replay keyframes; if the real clock
        // expires during reconstruction, retain the previously admitted state.
        return try input{$0.seek(toTick:tick)} ?? false
    }
    public mutating func finishIfExpired() throws -> Forum900LocalResult? {
        try refreshDeadline()
        guard state == .finished else {return nil}
        return .init(playlistFingerprint:playlist.fingerprint,levels:records,elapsedMilliseconds:900_000)
    }
}
