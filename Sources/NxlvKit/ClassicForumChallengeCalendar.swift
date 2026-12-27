import Foundation

/// Immutable, release-versioned candidate metadata. A certified entry can be
/// launched only on the matching engine and level source, with the exact rule
/// fingerprint checked again. The solution inputs are intentionally absent.
public struct ClassicForumChallengeEntry: Codable, Equatable, Sendable {
    public let rank: String
    public let number: Int
    public let title: String
    public let family: String
    public let source: String
    public let engine: String
    public let levelFingerprint: String
    public let rules: ClassicForumChallengeRules
    public let rulesFingerprint: String
    public let provenSaved: Int
    public let provenTicks: Int
    public let finalStateHash: String

    public var id: String { [engine,rank.lowercased(),String(number),family,levelFingerprint,rulesFingerprint].joined(separator:":") }

    public init(rank: String, number: Int, title: String, family: String, source: String,
                engine: String, levelFingerprint: String, rules: ClassicForumChallengeRules,
                rulesFingerprint: String, provenSaved: Int, provenTicks: Int, finalStateHash: String) {
        self.rank=rank;self.number=number;self.title=title;self.family=family;self.source=source
        self.engine=engine;self.levelFingerprint=levelFingerprint;self.rules=rules
        self.rulesFingerprint=rulesFingerprint;self.provenSaved=provenSaved;self.provenTicks=provenTicks
        self.finalStateHash=finalStateHash
    }

    internal static func safeIdentifier(_ value: String) -> Bool {
        (1...96).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    /// Each release remains in a distinct leaderboard namespace; converted
    /// Macintosh Holiday resources retain their native adaptation identity.
    public var sourceTitle: ClassicTitle? {
        switch engine {
        case "classic-dos-original": .lemmings
        case "classic-dos-onml": .ohNoMoreLemmings
        case "classic-dos-xmas-1991": .xmasLemmings1991
        case "classic-dos-xmas-1992": .xmasLemmings1992
        case "classic-native-mac-holiday-1993": .holidayLemmings1993
        case "classic-native-mac-holiday-1994": .holidayLemmings1994
        default: nil
        }
    }
    public var sourceEditionLabel: String {
        switch engine {
        case "classic-dos-original": "Classic"
        case "classic-dos-onml": "Oh No! More Lemmings · DOS"
        case "classic-dos-xmas-1991": "Xmas Lemmings 1991 · DOS"
        case "classic-dos-xmas-1992": "Xmas Lemmings 1992 · DOS"
        case "classic-native-mac-holiday-1993": "Holiday 1993 · native Mac-source adaptation"
        case "classic-native-mac-holiday-1994": "Holiday 1994 · native Mac-source adaptation"
        default: engine
        }
    }
    private var rankLimit: Int? {
        switch sourceTitle {
        case .lemmings: ["Fun","Tricky","Taxing","Mayhem"].contains(rank) ? 30 : nil
        case .ohNoMoreLemmings: ["Tame","Crazy","Wild","Wicked","Havoc"].contains(rank) ? 20 : nil
        case .xmasLemmings1991, .xmasLemmings1992: rank == "Xmas" ? 4 : nil
        case .holidayLemmings1993: ["Flurry","Blizzard"].contains(rank) ? 16 : nil
        case .holidayLemmings1994: ["Frost","Hail"].contains(rank) ? 16 : nil
        default: nil
        }
    }

    internal var isValid: Bool {
        func hash(_ s: String) -> Bool { s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
        guard let url = URLComponents(string:source), let rankLimit else { return false }
        // Original catalogue IDs remain byte-identical. Expansion eligibility
        // requires exact known forum scope and is never a generic alias.
        let topic = url.queryItems?.first(where: { $0.name == "topic" })?.value
        if sourceTitle != .lemmings {
            guard family == "speed" && topic == "1033.0" ||
                  sourceTitle == .ohNoMoreLemmings && family == "undamaged" && topic == "1494.0" ||
                  sourceTitle == .ohNoMoreLemmings && ["anthology-263-rescue","anthology-263-capped","anthology-263-timed"].contains(family) && topic == "263.0" else { return false }
        }
        return (1...rankLimit).contains(number) && !title.isEmpty && Self.safeIdentifier(family)
            && url.scheme == "https" && url.host == "www.lemmingsforums.net"
            && hash(levelFingerprint) && hash(finalStateHash) && rulesFingerprint == rules.fingerprint
            && provenSaved >= 0 && (1...ClassicDOSReplayPlayer.defaultTickLimit).contains(provenTicks)
    }

    public func start(base: ClassicDOSSimulation) -> ClassicDOSSimulation? {
        guard isValid, let sourceTitle, base.configuration.mechanics == ClassicDOSMechanics(title: sourceTitle, rank: rank),
              base.levelSourceFingerprint == levelFingerprint,
              provenSaved <= base.configuration.totalLemmings,
              provenSaved >= max(rules.rescueRequirementOverride ?? base.configuration.requiredToSave,rules.minimumSaved ?? 0)
        else { return nil }
        return base.startingWithChallenge(rules)
    }
}

public enum ClassicForumChallengeCalendarError: Error, Equatable, Sendable {
    case invalidManifest
}

/// An explicit UTC day and ordered, immutable entries make all platforms agree
/// about today's event. The app must preserve old editions and results; never
/// replace or wrap a published day when a new pool is appended.
public struct ClassicForumChallengeCalendar: Sendable {
    public let edition: String
    public let firstUTCDay: Int
    public let entries: [ClassicForumChallengeEntry]

    public init(edition: String, firstUTCDay: Int, entries: [ClassicForumChallengeEntry]) throws {
        guard ClassicForumChallengeEntry.safeIdentifier(edition), (0...1_000_000).contains(firstUTCDay),
              !entries.isEmpty, entries.count <= 366,
              entries.allSatisfy(\.isValid),
              Set(entries.map(\.id)).count == entries.count
        else { throw ClassicForumChallengeCalendarError.invalidManifest }
        self.edition=edition;self.firstUTCDay=firstUTCDay;self.entries=entries
    }

    public static func utcDay(_ date: Date) -> Int? {
        let day = floor(date.timeIntervalSince1970 / 86_400)
        guard day.isFinite, (0...1_000_000).contains(day) else { return nil }
        return Int(day)
    }
    public func challenge(on date: Date) -> ClassicForumChallengeEntry? {
        guard let day=Self.utcDay(date), entries.indices.contains(day-firstUTCDay) else { return nil }
        return entries[day-firstUTCDay]
    }
    public func eventID(on date: Date) -> String? {
        guard let day=Self.utcDay(date), let entry=challenge(on:date)
        else { return nil }
        return "\(edition):\(day):\(entry.id)"
    }
}


/// An explicitly versioned rotation period. It may repeat a certified pool
/// after every member has appeared; each recurrence is a new dated event and
/// leaderboard. The period's cutoff and ordered pool must never be rewritten
/// after publishing. A later season appends at the previous period boundary.
public struct ClassicForumChallengeRotationSeason: Codable, Equatable, Sendable {
    public let edition: String
    public let firstUTCDay: Int
    public let endExclusiveUTCDay: Int
    public let entries: [ClassicForumChallengeEntry]

    public init(edition: String, firstUTCDay: Int, endExclusiveUTCDay: Int,
                entries: [ClassicForumChallengeEntry]) throws {
        guard edition.utf8.count <= 70, (0...1_000_000).contains(firstUTCDay),
              endExclusiveUTCDay > firstUTCDay, endExclusiveUTCDay <= 1_000_001,
              entries.allSatisfy({ ClassicForumChallengeRanking.forFamily($0.family) != nil })
        else { throw ClassicForumChallengeCalendarError.invalidManifest }
        _ = try ClassicForumChallengeCalendar(edition: edition, firstUTCDay: firstUTCDay, entries: entries)
        self.edition = edition; self.firstUTCDay = firstUTCDay
        self.endExclusiveUTCDay = endExclusiveUTCDay; self.entries = entries
    }

    public func calendar(onUTC day: Int) -> ClassicForumChallengeCalendar? {
        guard (0...1_000_000).contains(firstUTCDay), (0...1_000_000).contains(day),
              endExclusiveUTCDay > firstUTCDay, endExclusiveUTCDay <= 1_000_001,
              day >= firstUTCDay, day < endExclusiveUTCDay, (1...366).contains(entries.count)
        else { return nil }
        let cycle = (day - firstUTCDay) / entries.count
        let start = firstUTCDay + cycle * entries.count
        // Any final partial cycle is explicit: no prior day's assignment changes
        // when the following season brings in newly verified challenge families.
        let count = min(entries.count, endExclusiveUTCDay - start)
        guard count > 0 else { return nil }
        return try? .init(edition:"\(edition)-cycle-\(cycle)",firstUTCDay:start,
                          entries:Array(entries.prefix(count)))
    }

    /// Interleave families deterministically from the signed source catalogue.
    /// Within each family keep the input order; don't rank on forum popularity.
    public static func interleaved(_ certified: [ClassicForumChallengeEntry]) -> [ClassicForumChallengeEntry] {
        var firstSeen: [String] = [], byFamily: [String:[ClassicForumChallengeEntry]] = [:]
        for entry in certified {
            if byFamily[entry.family] == nil { firstSeen.append(entry.family) }
            byFamily[entry.family,default:[]].append(entry)
        }
        let largest = byFamily.values.map(\.count).max() ?? 0
        return (0..<largest).flatMap { index in
            firstSeen.compactMap { family in
                guard let group = byFamily[family],group.indices.contains(index) else { return nil }
                return group[index]
            }
        }
    }
}

/// Append-only collection of fixed seasons. Use the returned finite calendar
/// for local/native proof verification and per-date leaderboard identities.
public struct ClassicForumChallengeRotationSchedule: Sendable {
    public let seasons: [ClassicForumChallengeRotationSeason]
    public init(seasons: [ClassicForumChallengeRotationSeason]) throws {
        guard !seasons.isEmpty, Set(seasons.map(\.edition)).count == seasons.count else {
            throw ClassicForumChallengeCalendarError.invalidManifest
        }
        for (index, season) in seasons.enumerated() {
            // Revalidate even a decoded season, including all descriptor hashes.
            _ = try ClassicForumChallengeRotationSeason(edition:season.edition,firstUTCDay:season.firstUTCDay,
                endExclusiveUTCDay:season.endExclusiveUTCDay,entries:season.entries)
            if index > 0 && seasons[index-1].endExclusiveUTCDay != season.firstUTCDay {
                throw ClassicForumChallengeCalendarError.invalidManifest
            }
        }
        self.seasons = seasons
    }
    public func appending(_ season: ClassicForumChallengeRotationSeason) throws -> Self {
        try .init(seasons: seasons + [season])
    }
    public func calendar(onUTC day: Int) -> ClassicForumChallengeCalendar? {
        seasons.first { day >= $0.firstUTCDay && day < $0.endExclusiveUTCDay }?.calendar(onUTC: day)
    }
    public func event(onUTC day: Int) -> ClassicForumChallengeEvent? {
        calendar(onUTC: day)?.scheduledEvent(onUTC: day)
    }
}
