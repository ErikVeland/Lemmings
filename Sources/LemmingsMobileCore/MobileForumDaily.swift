import CryptoKit
import Foundation
import LemmingsAppCore
import NxlvKit

/// The daily calendar is pinned independently of imported original game data.
public enum MobileForumDaily {
    public static let firstUTCDay = 20814
    public static let catalogueSHA = "f178b6f292fc79ab4203a01cb928cb4a75536a28716df7761030fb5e17ec6464"
    public static func digest(_ value: Data) -> String {
        SHA256.hash(data: value).map { String(format: "%02x", $0) }.joined()
    }
    public static func schedule(data: Data) throws -> ClassicForumChallengeRotationSchedule {
        guard digest(data) == catalogueSHA else { throw ClassicForumChallengeCalendarError.invalidManifest }
        let entries = try JSONDecoder().decode([ClassicForumChallengeEntry].self, from: data)
        guard entries.count == 99 else { throw ClassicForumChallengeCalendarError.invalidManifest }
        return try .init(seasons: [.init(edition: "classic-forum-v2-20261227", firstUTCDay: firstUTCDay,
            endExclusiveUTCDay: firstUTCDay + 396, entries: entries)])
    }
    public static func bundledSchedule() throws -> ClassicForumChallengeRotationSchedule {
        // App metadata remains available even when an original-data bundle is activated.
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Progression/forum-daily-v2.json"),
            FileManager.default.fileExists(atPath: url.path) else { throw ClassicForumChallengeCalendarError.invalidManifest }
        return try schedule(data: Data(contentsOf: url))
    }
    public static let mixedEdition = "mixed-forum-v1-20261227"
    public static func mixedSchedule(classic: Data, l2: Data, neo: Data, chronicles: Data) throws -> ForumMixedCalendar {
        guard digest(classic) == catalogueSHA,
              digest(l2) == "8c9f48a949b09f589c77d7f347e12e9e2d3fde998e8ccbd43a3767e5093f07a9",
              digest(neo) == "cc3407ffb0818b6b2c75e07be1f603b40680ec91f7ac7b46d64be2bbd0338cdb",
              digest(chronicles) == "010a58a9a459fffbd075bddfedb930c409253511f2bb2a0dc59c8ce60664dc2b" else {
            throw ForumMixedCalendarError.invalidManifest
        }
        let decoder = JSONDecoder()
        let entries = try decoder.decode([ClassicForumChallengeEntry].self, from: classic).map(ForumChallengeVariant.classic)
            + decoder.decode([Lemmings2ForumChallengeEntry].self, from:l2).map(ForumChallengeVariant.lemmings2)
            + decoder.decode([NeoLemmixForumEntry].self, from:neo).map(ForumChallengeVariant.neoLemmix)
            + decoder.decode([Lemmings3ForumEntry].self, from:chronicles).map(ForumChallengeVariant.chronicles)
        guard entries.count == 156 else { throw ForumMixedCalendarError.invalidManifest }
        let season = try ForumMixedSeason(edition: mixedEdition, firstUTCDay: firstUTCDay,
            endExclusiveUTCDay: firstUTCDay + entries.count * 4, orderedEntries: ForumChallengeVariant.interleaved(entries))
        return try .init(seasons: [season])
    }
    public static let expandedEdition = "mixed-forum-v2-20261227"
    public static let expansionSHA = "a8268b6dc2e1a9a6a931634f59cc123a51ea2e22b707f5f31cd372cc7c8de702"
    public static let historicalSHA = "402c578a4ebab9f20489e1de1cb4f2f81bd7b39058fc52973fa4696b7a0e0ff7"
    public static func expandedSchedule(base: ForumMixedCalendar, expansions: Data,
                                        historical: Data, fromUTCDay day: Int) throws -> ForumMixedCalendar {
        guard base.seasons.count == 1, base.seasons.first?.edition == mixedEdition,
              digest(expansions) == expansionSHA, digest(historical) == historicalSHA else {
            throw ForumMixedCalendarError.invalidManifest
        }
        let decoder = JSONDecoder()
        let expansionEntries = try decoder.decode([ClassicForumChallengeEntry].self, from: expansions)
        let historicalEntries = try decoder.decode([ClassicForumChallengeEntry].self, from: historical)
        guard expansionEntries.allSatisfy({ $0.sourceTitle != .lemmings }),
              historicalEntries.allSatisfy({ $0.family.hasPrefix("anthology-") }) else {
            throw ForumMixedCalendarError.invalidManifest
        }
        return try base.expanding(edition: expandedEdition, fromUTCDay: day,
            additions: (expansionEntries + historicalEntries).map(ForumChallengeVariant.classic))
    }
    public static func bundledMixedSchedule() throws -> ForumMixedCalendar {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("Progression") else { throw ForumMixedCalendarError.invalidManifest }
        let mixed = root.appendingPathComponent("ForumMixed")
        return try mixedSchedule(classic: Data(contentsOf: root.appendingPathComponent("forum-daily-v2.json")),
            l2: Data(contentsOf: mixed.appendingPathComponent("L2-catalogue-v1.json")),
            neo: Data(contentsOf: mixed.appendingPathComponent("Neo-catalogue-v1.json")),
            chronicles: Data(contentsOf: mixed.appendingPathComponent("Chronicles-app-native-v1.json")))
    }
    /// The app bundle enables the mixed edition only after explicit candidate
    /// qualification. All platforms use the same signed resource marker.
    public static func activeSchedule(resources: URL? = Bundle.main.resourceURL) throws -> ForumMixedCalendar {
        guard let root = resources?.appendingPathComponent("Progression") else { throw ForumMixedCalendarError.invalidManifest }
        let mixed = root.appendingPathComponent("ForumMixed")
        let classicData = try Data(contentsOf: root.appendingPathComponent("forum-daily-v2.json"))
        let marker = mixed.appendingPathComponent("candidate-activation-v1.txt")
        let markerPresent = FileManager.default.fileExists(atPath: marker.path)
        let expandedMarker = mixed.appendingPathComponent("candidate-activation-v2.txt")
        let expandedPresent = FileManager.default.fileExists(atPath: expandedMarker.path)
        guard !(markerPresent && expandedPresent) else { throw ForumMixedCalendarError.invalidManifest }
        if markerPresent {
            guard try String(contentsOf: marker, encoding: .utf8) == mixedEdition + "\n" else { throw ForumMixedCalendarError.invalidManifest }
        }
        if expandedPresent {
            let value = try String(contentsOf: expandedMarker, encoding: .utf8)
            let prefix = expandedEdition + ":"
            guard value.hasPrefix(prefix), value.hasSuffix("\n"),
                  let day = Int(value.dropFirst(prefix.count).dropLast()), value == prefix + String(day) + "\n" else {
                throw ForumMixedCalendarError.invalidManifest
            }
            let base = try mixedSchedule(classic: classicData,
                l2: Data(contentsOf: mixed.appendingPathComponent("L2-catalogue-v1.json")),
                neo: Data(contentsOf: mixed.appendingPathComponent("Neo-catalogue-v1.json")),
                chronicles: Data(contentsOf: mixed.appendingPathComponent("Chronicles-app-native-v1.json")))
            return try expandedSchedule(base: base,
                expansions: Data(contentsOf: mixed.appendingPathComponent("Classic-expansions-v1.json")),
                historical: Data(contentsOf: mixed.appendingPathComponent("Classic-historical-v1.json")),
                fromUTCDay: day)
        }
        #if FORUM_MIXED_CHALLENGES
        let activated = true
        #else
        let activated = markerPresent
        #endif
        if activated {
            return try mixedSchedule(classic: classicData,
                l2: Data(contentsOf: mixed.appendingPathComponent("L2-catalogue-v1.json")),
                neo: Data(contentsOf: mixed.appendingPathComponent("Neo-catalogue-v1.json")),
                chronicles: Data(contentsOf: mixed.appendingPathComponent("Chronicles-app-native-v1.json")))
        }
        let classic = try schedule(data: classicData)
        return try .init(seasons: classic.seasons.map {
            try ForumMixedSeason(edition: $0.edition, firstUTCDay: $0.firstUTCDay, endExclusiveUTCDay: $0.endExclusiveUTCDay,
                orderedEntries: $0.entries.map(ForumChallengeVariant.classic))
        })
    }
    /// Hash of the exact pinned source catalogue containing this event.
    /// Expanded seasons may reuse older entries without changing their source
    /// hash or leaderboard revision. Server selects authoritative day/edition.
    static func onlineCatalogueHash(for event: ForumMixedEvent) -> String {
        switch event.variant {
        case .classic(let entry):
            if entry.family.hasPrefix("anthology-") { return historicalSHA }
            if entry.engine != "classic-dos-original" { return expansionSHA }
            return catalogueSHA
        case .lemmings2: return "8c9f48a949b09f589c77d7f347e12e9e2d3fde998e8ccbd43a3767e5093f07a9"
        case .neoLemmix: return "cc3407ffb0818b6b2c75e07be1f603b40680ec91f7ac7b46d64be2bbd0338cdb"
        case .chronicles: return "010a58a9a459fffbd075bddfedb930c409253511f2bb2a0dc59c8ce60664dc2b"
        }
    }
    public static func mixedTitle(_ event: ForumMixedEvent) -> String {
        switch event.variant {
        case .classic(let e): "\(e.sourceEditionLabel) · \(e.rank) \(e.number) · \(e.title)"
        case .lemmings2(let e): "Lemmings 2 · \(e.tribe) \(e.number) · \(e.title)"
        case .neoLemmix(let e): "NeoLemmix · \(e.title)"
        case .chronicles(let e): "Chronicles · Level \(e.number)"
        }
    }
    public static func mixedRules(_ event: ForumMixedEvent) -> [String] {
        switch event.variant {
        case .classic:
            guard let classic = event.classicCalendar()?.scheduledEvent(onUTC: event.utcDay) else { return [] }
            return [metric(classic.ranking)] + rules(classic)
        case .lemmings2(let e):
            let goal = e.rules.goal == .gold ? "Gold medal" : "Rescue at least one"
            let metric: String = switch e.rules.metric {
            case .totalSkills: "At most \(e.rules.maximum) skill assignments"
            case .distinctSkills: "At most \(e.rules.maximum) distinct skills"
            case .specifiedSkill: "At most \(e.rules.maximum) \(e.rules.specifiedSkill.flatMap(Lemmings2Runtime.Skill.init(rawValue:))?.name ?? "restricted skill") assignments"
            }
            return [goal, metric, "Population: \(e.rules.population)", e.rules.allowsNuke ? "Nuke permitted; no rewind, bonuses or solution ghosts" : "No nuke, rewind, bonuses or solution ghosts"]
        case .neoLemmix(let e):
            var lines = ["Ranking: \(e.rules.metric.rawValue)"]
            if let n = e.rules.maxTotal { lines.append("At most \(n) skill assignments") }
            if let n = e.rules.maxTypes { lines.append("At most \(n) distinct skill types") }
            if let n = e.rules.maxEach { lines.append("At most \(n) of each skill") }
            if let skill = e.rules.cappedSkill, let n = e.rules.cappedSkillMaximum { lines.append("At most \(n) \(skill.rawValue) assignments") }
            if let n = e.rules.minimumSaved { lines.append("Rescue target: \(n)") }
            if let n = e.rules.maxRecipients { lines.append("At most \(n) recipients") }
            if let n = e.rules.maxPerRecipient { lines.append("At most \(n) assignments per recipient") }
            if let n = e.rules.maxTicks { lines.append("Time limit: \(n) simulation ticks") }
            lines.append(e.rules.allowsNuke ? "Nuke permitted; no rewind, bonuses or solution ghosts" : "No nuke, rewind, bonuses or solution ghosts")
            return lines
        case .chronicles(let e):
            var lines = ["App-native Chronicles challenge", "Ranking: \(e.rules.metric.rawValue)", "Rescue target: \(e.rules.minimumSaved)"]
            if let n = e.rules.minimumSurvivors { lines.append("Survivor target, including reserves: \(n)") }
            if let n = e.rules.maxActions { lines.append("At most \(n) accepted actions") }
            if let n = e.rules.maxToolStarts { lines.append("At most \(n) actual tool starts") }
            if let n = e.rules.maxTypes { lines.append("At most \(n) action/tool types") }
            lines.append("No rewind, bonuses or solution ghosts")
            return lines
        }
    }
    public static func dateLabel(_ day: Int) -> String {
        let date = Date(timeIntervalSince1970: Double(day) * 86_400)
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    public static func rules(_ event: ClassicForumChallengeEvent) -> [String] {
        let rules = event.entry.rules
        var lines: [String] = []
        if let allowed = rules.allowedSkills { lines.append("Only: " + allowed.map(\.rawValue).sorted().joined(separator: ", ")) }
        if let max = rules.maxTotal { lines.append("At most \(max) skill assignments") }
        if let max = rules.maxTypes { lines.append("At most \(max) skill types") }
        if let max = rules.maxPerLemming { lines.append("At most \(max) assignments per lemming") }
        if let stock = rules.skillStockOverride { lines.append("Edited stock: " + stock.keys.sorted { $0.rawValue < $1.rawValue }.map { "\($0.rawValue) \(stock[$0]!)" }.joined(separator: ", ")) }
        for skill in rules.caps.keys.sorted(by: { $0.rawValue < $1.rawValue }) { lines.append("At most \(rules.caps[skill]!) \(skill.rawValue) assignments") }
        if let direction = rules.direction { lines.append("Assign only to lemmings facing \(direction == .left ? "left" : "right")") }
        if let rate = rules.fixedReleaseRate { lines.append("Release rate locked at \(rate)") }
        if let ticks = rules.maxTicks { lines.append("Time limit: \((ticks + ClassicDOSRules.ticksPerSecond - 1) / ClassicDOSRules.ticksPerSecond)s") }
        if let saved = rules.minimumSaved ?? rules.rescueRequirementOverride { lines.append("Rescue target: \(saved)") }
        if let target = rules.maxTargetLemmings { lines.append("Skills on at most \(target) lemmings") }
        if let turns = rules.maxTurnsPerLemming { lines.append("At most \(turns) turns per lemming") }
        if rules.terrainRule == .preserveOriginal { lines.append("Original terrain must remain intact") }
        if rules.terrainRule == .removeAdditionsAtEnd { lines.append("No added terrain may remain") }
        if let fall = rules.maximumSafeFallDistance { lines.append("Safe fall distance: \(fall) pixels") }
        if rules.noRewind { lines.append("No rewind") }
        lines.append("No nuke, skill bonuses or solution ghosts")
        return lines
    }
    public static func scoreLabel(_ score: ClassicForumChallengeScore) -> String {
        "\(score.saved) saved · \(score.totalSkills) skills · \(score.ticks) ticks"
    }
    public static func metric(_ ranking: ClassicForumChallengeRanking) -> String {
        switch ranking {
        case .rescueCount: "Most rescued"
        case .leastSkills: "Fewest skills"
        case .leastDistinctSkills: "Fewest skill types"
        case .leastRepeatedSkill: "Lowest repeated skill count"
        case .finishTicks: "Fastest simulation time"
        case .leastSkillsAtRescueTarget: "Fewest skills at rescue target"
        case .leastCappedSkill: "Fewest restricted skills"
        case .leastBalancedPair: "Fewest skills, balanced pair"
        }
    }
}

/// Not part of Mobile's campaign/cloud/Hot Seat data directory.
public struct MobileForumDailyArchive: Sendable {
    private let storage: MobileStorage
    public init(directory: URL) { storage = .init(directory: directory) }
    private static var archiveRoot: URL {
        FileManager.default.urls(for: MobileStorage.localDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ultimate Lemmings/ForumDaily", isDirectory: true)
    }
    public static func standard(profileID: String) -> Self {
        let folder = archiveRoot.appendingPathComponent(MobileForumDaily.digest(Data(profileID.utf8)), isDirectory: true)
        return .init(directory: folder)
    }
    // No recoverable stale consent backup: corruption must fail closed,
    // never roll back an opt-out. Serialise independent archive instances.
    private static let onlineLock = NSLock()
    private var onlineURL: URL {
        storage.directory.appendingPathComponent("private-online-rankings",isDirectory:true).appendingPathComponent("outbox-v1.json")
    }
    private func loadOnlineUnlocked() throws -> ForumOnlineOutbox {
        do { return try JSONDecoder().decode(ForumOnlineOutbox.self, from: Data(contentsOf:onlineURL)).checked() }
        catch CocoaError.fileReadNoSuchFile { return .init() }
    }
    public func onlineOutbox() throws -> ForumOnlineOutbox {
        try Self.onlineLock.withLock { try loadOnlineUnlocked() }
    }
    private func mutateOnline(_ mutation:(inout ForumOnlineOutbox)throws->Void) throws {
        try Self.onlineLock.withLock {
            var value = try loadOnlineUnlocked()
            try mutation(&value)
            _ = try value.checked()
            let folder = onlineURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(value).write(to:onlineURL,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:onlineURL.path)
            var url = folder
            var attributes = URLResourceValues(); attributes.isExcludedFromBackup = true
            try url.setResourceValues(attributes)
        }
    }
    internal var onlineKey:URL { onlineURL }
    public static func resumeExistingOnlineArchives() {
        guard ForumOnlineEndpoint.configured() != nil else { return }
        let keys:Set<URLResourceKey> = [.isDirectoryKey,.isSymbolicLinkKey]
        guard let folders = try? FileManager.default.contentsOfDirectory(at:archiveRoot,includingPropertiesForKeys:Array(keys)) else { return }
        for folder in folders {
            let name=folder.lastPathComponent
            guard name.utf8.count==64,name.utf8.allSatisfy({ (48...57).contains($0)||(97...102).contains($0) }),
                  let attributes=try? folder.resourceValues(forKeys:keys),attributes.isDirectory==true,attributes.isSymbolicLink != true else { continue }
            let archive=Self(directory:folder)
            if (try? archive.onlineOutbox().nextOperation) != nil { archive.resumeOnline() }
        }
    }
    public func resumeOnline() {
        guard let endpoint=ForumOnlineEndpoint.configured() else{return}
        Task { await ForumOnlinePump.shared.kick(archive:self,endpoint:endpoint) }
    }
    public func setOnlineConsent(_ enabled:Bool) throws {
        try mutateOnline { $0.setConsent(enabled) };resumeOnline()
    }
    public func setOnlineIdentity(_ identity:ForumOnlineIdentity) throws {
        try mutateOnline { try $0.setIdentity(identity) };resumeOnline()
    }
    public func acknowledgeOnline(_ operation:ForumOnlineOperation,receipt:ForumOnlineReceipt) throws {
        try mutateOnline { try $0.acknowledge(operation,receipt:receipt) }
    }
    internal func rejectOnline(_ operation:ForumOnlineOperation)throws {
        try mutateOnline {try $0.reject(operation)}
    }
    private func captureOnline(_ event:ForumMixedEvent?, proof: (ForumMixedEvent,String)throws->ForumOnlineProof) throws {
        guard let event, try onlineOutbox().consent == .enabled else { return }
        try mutateOnline { outbox in
            guard outbox.consent == .enabled else { return }
            try outbox.capture(proof(event,MobileForumDaily.onlineCatalogueHash(for:event)))
        }
        resumeOnline()
    }
    public var sourceStorage: MobileStorage {
        .init(directory: storage.directory.appendingPathComponent("source-isolation"))
    }
    public func checkpointStore(eventID: String) -> MobileCheckpointStore {
        .init(url: storage.directory.appendingPathComponent(MobileForumDaily.digest(Data(eventID.utf8)), isDirectory: true)
            .appendingPathComponent("checkpoint.json"))
    }
    public static func scoreLabel(_ score: Lemmings2ForumScore) -> String {
        "\(score.saved) saved · \(score.medal.name) · \(score.totalSkills) skills · \(score.distinctSkills) types"
    }
    public static func scoreLabel(_ score: NeoLemmixForumScore) -> String {
        "\(score.saved) saved · \(score.totalSkills) skills · \(score.distinctSkills) types · \(score.maxRepeat) max repeats"
    }
    public static func scoreLabel(_ score: Lemmings3ForumScore) -> String {
        "\(score.saved) saved · \(score.reserves) reserves · \(score.totalActions) actions · \(score.toolStarts) tools"
    }
    public func best(_ event: ForumMixedEvent) throws -> String? {
        switch event.variant {
        case .classic:
            guard let exact = event.classicCalendar()?.scheduledEvent(onUTC: event.utcDay) else { return nil }
            return try loadLedger().personalBest(for: exact).map { MobileForumDaily.scoreLabel($0.score) }
        case .lemmings2(let entry):
            return try loadL2Ledger().personalBest(eventID: event.leaderboardID, metric: entry.rules.metric).map { Self.scoreLabel($0.score) }
        case .neoLemmix(let entry):
            return try loadNeoLemmixLedger().personalBest(eventID: event.leaderboardID, metric: entry.rules.metric).map { Self.scoreLabel($0.score) }
        case .chronicles(let entry):
            return try loadLemmings3Ledger().personalBest(eventID: event.leaderboardID, metric: entry.rules.metric).map { Self.scoreLabel($0.score) }
        }
    }
    public func recordFinish(session: any MobileGameSession, onlineEvent: ForumMixedEvent? = nil) throws -> String {
        if let classic = session as? ClassicMobileSession { return MobileForumDaily.scoreLabel(try recordFinish(classic, onlineEvent: onlineEvent).score) }
        if let l2 = session as? Lemmings2MobileSession { return Self.scoreLabel(try recordFinish(l2, onlineEvent: onlineEvent).score) }
        if let neo = session as? NeoLemmixMobileSession { return Self.scoreLabel(try recordFinish(neo, onlineEvent: onlineEvent).score) }
        if let l3 = session as? Lemmings3MobileSession { return Self.scoreLabel(try recordFinish(l3, onlineEvent: onlineEvent).score) }
        throw ForumMixedCalendarError.invalidManifest
    }
    public func loadLedger() throws -> ClassicForumChallengeLedger {
        try storage.loadChecked(ClassicForumChallengeLedger.self, name: "ledger-v1") ?? .init()
    }
    public func recordFinish(_ session: ClassicMobileSession, onlineEvent: ForumMixedEvent? = nil) throws -> ClassicForumChallengeRecordedAttempt {
        var ledger = try loadLedger()
        let record = try session.recordForumFinish(ledger: &ledger)
        try captureOnline(onlineEvent) { try ForumOnlineProof.classic(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "ledger-v1")
        return record
    }
    public func recordFinish(_ native: ClassicForumChallengeSession, calendar: ClassicForumChallengeCalendar, onlineEvent: ForumMixedEvent? = nil) throws -> ClassicForumChallengeRecordedAttempt {
        var ledger = try loadLedger()
        let result = try native.finish(calendar: calendar, ledger: &ledger)
        try captureOnline(onlineEvent) { try ForumOnlineProof.classic(result, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "ledger-v1")
        return result
    }
    public func loadL2Ledger() throws -> Lemmings2ForumLedger {
        try storage.loadChecked(Lemmings2ForumLedger.self, name: "l2-ledger-v1") ?? .init()
    }
    public func recordFinish(_ session: Lemmings2MobileSession, onlineEvent: ForumMixedEvent? = nil) throws -> Lemmings2ForumLocalAttempt {
        var ledger = try loadL2Ledger()
        let record = try session.recordForumFinish(ledger: &ledger)
        try captureOnline(onlineEvent) { try ForumOnlineProof.lemmings2(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "l2-ledger-v1")
        return record
    }
    public func checkpointStore(for event: Lemmings2ForumEvent) -> MobileCheckpointStore {
        .init(url: storage.directory.appendingPathComponent(MobileForumDaily.digest(Data(event.leaderboardID.utf8)), isDirectory: true)
            .appendingPathComponent("checkpoint.json"))
    }
    public func recordFinish(_ run: Lemmings2ForumSession, event: Lemmings2ForumEvent, onlineEvent: ForumMixedEvent? = nil) throws -> Lemmings2ForumLocalAttempt {
        var ledger = try loadL2Ledger()
        let record = try ledger.record(run, event: event)
        try captureOnline(onlineEvent) { try ForumOnlineProof.lemmings2(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "l2-ledger-v1")
        return record
    }
    private struct L2DesktopSave: Codable { let checkpoint: Lemmings2ForumCheckpoint? }
    private func l2DesktopKey(_ event: Lemmings2ForumEvent) -> String {
        "l2-desktop-v1-" + MobileForumDaily.digest(Data(event.leaderboardID.utf8))
    }
    public func desktopCheckpoint(for event: Lemmings2ForumEvent) throws -> Lemmings2ForumCheckpoint? {
        try storage.loadChecked(L2DesktopSave.self, name: l2DesktopKey(event))?.checkpoint
    }
    public func saveDesktopCheckpoint(_ checkpoint: Lemmings2ForumCheckpoint?, for event: Lemmings2ForumEvent) throws {
        if let checkpoint, checkpoint.eventID != event.leaderboardID { throw Lemmings2ForumError.wrongEvent }
        try storage.save(L2DesktopSave(checkpoint: checkpoint), name: l2DesktopKey(event))
    }
    public func loadNeoLemmixLedger() throws -> NeoLemmixForumLedger {
        try storage.loadChecked(NeoLemmixForumLedger.self, name: "neo-ledger-v1") ?? .init()
    }
    public func recordFinish(_ session: NeoLemmixMobileSession, onlineEvent: ForumMixedEvent? = nil) throws -> NeoLemmixForumLocalAttempt {
        var ledger = try loadNeoLemmixLedger()
        let record = try session.recordForumFinish(ledger: &ledger)
        try captureOnline(onlineEvent) { try ForumOnlineProof.neo(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "neo-ledger-v1")
        return record
    }
    public func checkpointStore(for event: NeoLemmixForumEvent) -> MobileCheckpointStore {
        .init(url: storage.directory.appendingPathComponent(MobileForumDaily.digest(Data(event.leaderboardID.utf8)), isDirectory: true)
            .appendingPathComponent("checkpoint.json"))
    }
    public func loadLemmings3Ledger() throws -> Lemmings3ForumLedger {
        try storage.loadChecked(Lemmings3ForumLedger.self, name: "chronicles-ledger-v1") ?? .init()
    }
    public func recordFinish(_ session: Lemmings3MobileSession, onlineEvent: ForumMixedEvent? = nil) throws -> Lemmings3ForumLocalAttempt {
        var ledger = try loadLemmings3Ledger()
        let record = try session.recordForumFinish(ledger: &ledger)
        try captureOnline(onlineEvent) { try ForumOnlineProof.chronicles(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "chronicles-ledger-v1")
        return record
    }
    public func checkpointStore(for event: Lemmings3ForumEvent) -> MobileCheckpointStore {
        .init(url: storage.directory.appendingPathComponent(MobileForumDaily.digest(Data(event.leaderboardID.utf8)), isDirectory: true)
            .appendingPathComponent("checkpoint.json"))
    }
    public func recordFinish(_ run: NeoLemmixForumSession, event: NeoLemmixForumEvent, onlineEvent: ForumMixedEvent? = nil) throws -> NeoLemmixForumLocalAttempt {
        var ledger = try loadNeoLemmixLedger()
        let record = try ledger.record(run, event: event)
        try captureOnline(onlineEvent) { try ForumOnlineProof.neo(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "neo-ledger-v1")
        return record
    }
    private struct NeoLemmixDesktopSave: Codable { let checkpoint: NeoLemmixForumCheckpoint? }
    private func neoDesktopKey(_ event: NeoLemmixForumEvent) -> String {
        "neo-desktop-v1-" + MobileForumDaily.digest(Data(event.leaderboardID.utf8))
    }
    public func desktopCheckpoint(for event: NeoLemmixForumEvent) throws -> NeoLemmixForumCheckpoint? {
        try storage.loadChecked(NeoLemmixDesktopSave.self, name: neoDesktopKey(event))?.checkpoint
    }
    public func saveDesktopCheckpoint(_ checkpoint: NeoLemmixForumCheckpoint?, for event: NeoLemmixForumEvent) throws {
        if let checkpoint, checkpoint.eventID != event.leaderboardID { throw NeoLemmixForumError.wrongEvent }
        try storage.save(NeoLemmixDesktopSave(checkpoint: checkpoint), name: neoDesktopKey(event))
    }
    public func recordFinish(_ run: Lemmings3ForumSession, event: Lemmings3ForumEvent, onlineEvent: ForumMixedEvent? = nil) throws -> Lemmings3ForumLocalAttempt {
        var ledger = try loadLemmings3Ledger()
        let record = try ledger.record(run, event: event)
        try captureOnline(onlineEvent) { try ForumOnlineProof.chronicles(record, event:$0,catalogueHash:$1) }
        try storage.save(ledger, name: "chronicles-ledger-v1")
        return record
    }
    private struct Lemmings3DesktopSave: Codable { let checkpoint: Lemmings3ForumCheckpoint? }
    private func chroniclesDesktopKey(_ event: Lemmings3ForumEvent) -> String {
        "chronicles-desktop-v1-" + MobileForumDaily.digest(Data(event.leaderboardID.utf8))
    }
    public func desktopCheckpoint(for event: Lemmings3ForumEvent) throws -> Lemmings3ForumCheckpoint? {
        try storage.loadChecked(Lemmings3DesktopSave.self, name: chroniclesDesktopKey(event))?.checkpoint
    }
    public func saveDesktopCheckpoint(_ checkpoint: Lemmings3ForumCheckpoint?, for event: Lemmings3ForumEvent) throws {
        if let checkpoint, checkpoint.eventID != event.leaderboardID { throw Lemmings3ForumError.wrongEvent }
        try storage.save(Lemmings3DesktopSave(checkpoint: checkpoint), name: chroniclesDesktopKey(event))
    }
    private struct DesktopSave: Codable {
        let checkpoint: ClassicForumChallengeCheckpoint?
    }
    private func desktopKey(_ event: ClassicForumChallengeEvent) -> String {
        "desktop-v1-" + MobileForumDaily.digest(Data(event.leaderboardID.utf8))
    }
    public func desktopCheckpoint(for event: ClassicForumChallengeEvent) throws -> ClassicForumChallengeCheckpoint? {
        try storage.loadChecked(DesktopSave.self, name: desktopKey(event))?.checkpoint
    }
    public func saveDesktopCheckpoint(_ checkpoint: ClassicForumChallengeCheckpoint?, for event: ClassicForumChallengeEvent) throws {
        if let checkpoint, checkpoint.leaderboardID != event.leaderboardID || checkpoint.utcDay != event.utcDay {
            throw ClassicForumChallengeSessionError.wrongEvent
        }
        try storage.save(DesktopSave(checkpoint: checkpoint), name: desktopKey(event))
    }
    public func checkpointStore(for event: ClassicForumChallengeEvent) -> MobileCheckpointStore {
        .init(url: storage.directory.appendingPathComponent(MobileForumDaily.digest(Data(event.leaderboardID.utf8)), isDirectory: true)
            .appendingPathComponent("checkpoint.json"))
    }
}
