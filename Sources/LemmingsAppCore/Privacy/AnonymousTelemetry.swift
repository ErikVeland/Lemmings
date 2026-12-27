import Foundation
import NxlvKit

@MainActor public protocol AnonymousTelemetryTransport {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

private final class AnonymousTelemetryNoRedirect:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping @Sendable (URLRequest?)->Void) {completionHandler(nil)}
}

@MainActor private final class URLSessionAnonymousTelemetryTransport: AnonymousTelemetryTransport {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        session = URLSession(configuration: config,delegate:AnonymousTelemetryNoRedirect(),delegateQueue:nil)
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

/**
 * A fixed, identifier-free event sent only after the player agrees to share counts.
 */
public struct AnonymousTelemetryEvent: Encodable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case installationOptIn = "installation_opt_in"
        case activeDay = "active_day"
        case levelStart = "level_start"
        case levelWin = "level_win"
        case levelFail = "level_fail"
        case levelAbandon = "level_abandon"
        case lemmingsSaved = "lemmings_saved"
        case allSoundtracksSelected = "all_soundtracks_selected"
        case allSoundtracksDownloaded = "all_soundtracks_downloaded"
    }

    public var v: Int { country == nil ? 1 : 2 }
    public let event: Kind
    public let game: String?
    public let level: String?
    public let mode: String?
    public let amount: Int?
    public let country: String?

    public init(_ event: Kind, game: String? = nil, level: String? = nil,
         mode: String? = nil, amount: Int? = nil, country: String? = nil) {
        self.event = event
        self.game = game
        self.level = level
        self.mode = mode
        self.amount = amount
        self.country = event == .lemmingsSaved && country.map(RescueCountry.codes.contains) == true ? country : nil
    }

    private enum CodingKeys: String, CodingKey { case v, event, game, level, mode, amount, country }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(v, forKey: .v)
        try values.encode(event, forKey: .event)
        if let country {
            // Country participation sends only amount and the chosen country,
            // never the level, game, mode or identifiers.
            try values.encode(country, forKey: .country)
            try values.encode(amount, forKey: .amount)
            return
        }
        try values.encode(game, forKey: .game)
        try values.encode(level, forKey: .level)
        try values.encode(mode, forKey: .mode)
        if let amount { try values.encode(amount, forKey: .amount) }
    }
}

public struct AnonymousTelemetryCount: Codable, Sendable {
    public let day: String?
    public let event: String
    public let game: String?
    public let level: String?
    public let mode: String?
    public let count: Int
    public init(day: String?, event: String, game: String?, level: String?, mode: String?, count: Int) {
        self.day = day; self.event = event; self.game = game; self.level = level; self.mode = mode; self.count = count
    }
}

public struct AnonymousTelemetrySummary: Codable, Sendable {
    public let days: Int
    public let counts: [AnonymousTelemetryCount]
    /// Lifetime registrations. Nil means the collector does not support this count.
    public let optedInInstalls: Int?
    public init(days: Int, counts: [AnonymousTelemetryCount], optedInInstalls: Int? = nil) {
        self.days = days; self.counts = counts; self.optedInInstalls = optedInInstalls
    }

    public func total(_ event: AnonymousTelemetryEvent.Kind, mode: String? = nil) -> Int {
        counts.filter { $0.event == event.rawValue && (mode == nil || $0.mode == mode) }
            .reduce(0) { $0 + $1.count }
    }

    public struct LevelAttempts: Equatable, Sendable {
        public let key: String
        public let starts: Int
        public let wins: Int
        public let fails: Int
    }

    /// Levels needing this many starts before their fail rate outranks smaller samples.
    public static let minimumRankedStarts = 5

    /// Levels ordered by fails per start, so a popular first level does not outrank a hard one.
    /// Levels with fewer than `minimumRankedStarts` starts follow the rest, so 1 fail in 1 start
    /// does not lead the list.
    public var hardestLevels: [LevelAttempts] {
        let grouped = Dictionary(grouping: counts.filter { $0.game != nil && $0.level != nil },
                                 by: { ($0.game ?? "") + "|" + ($0.level ?? "") })
        return grouped.map { key, rows in
            func sum(_ kind: AnonymousTelemetryEvent.Kind) -> Int {
                rows.filter { $0.event == kind.rawValue }.reduce(0) { $0 + $1.count }
            }
            return LevelAttempts(key: key, starts: sum(.levelStart), wins: sum(.levelWin), fails: sum(.levelFail))
        }.filter { $0.starts > 0 }
            .sorted { lhs, rhs in
                let lhsSampled = lhs.starts >= Self.minimumRankedStarts
                let rhsSampled = rhs.starts >= Self.minimumRankedStarts
                if lhsSampled != rhsSampled { return lhsSampled }
                // Compare fails / starts without division: a/b > c/d ⇔ a·d > c·b for positive b, d.
                let lhsRate = lhs.fails * rhs.starts, rhsRate = rhs.fails * lhs.starts
                if lhsRate != rhsRate { return lhsRate > rhsRate }
                if lhs.starts != rhs.starts { return lhs.starts > rhs.starts }
                return lhs.key < rhs.key
            }
    }
}

public struct SavedLemmingsCounter: Sendable {
    public let local: Int
    public let global: Int?

    public init(local: Int, global: Int?) { self.local = local; self.global = global }

    public var text: String {
        "LEMMINGS SAVED   LOCAL \(Self.grouped(local))   GLOBAL \(global.map(Self.grouped) ?? "—")"
    }

    public static func worldwideText(_ total: Int?) -> String {
        L10n.text("Lemmings saved worldwide") + "   " + (total.map(grouped) ?? "—")
    }

    public var homeCaption: String {
        let device = L10n.text("Lemmings saved") + " " + Self.grouped(local)
        let worldwide = L10n.text("Worldwide") + " " + (global.map(Self.grouped) ?? "—")
        return device + "\n" + worldwide
    }

    public var resultLines: [String] {
        [L10n.text("This device") + "  " + Self.grouped(local),
         L10n.text("Worldwide") + "  " + (global.map(Self.grouped) ?? "—")]
    }

    private static func grouped(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_AU")
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? String(count)
    }
}

/**
 * Keeps local aggregate counts. The optional network copy has no player, device,
 * profile, run, replay, timestamp, pack name or free-form level title.
 */
@MainActor public final class AnonymousTelemetry {
    public static let shared = AnonymousTelemetry()
    public static let consentKey = "AnonymousTelemetryConsentV1"
    public static let decidedKey = "AnonymousTelemetryDecisionV1"
    private static let rescueCountryKey = "AnonymousTelemetryRescueCountryV1"
    private static let countsKey = "AnonymousTelemetryCountsV1"
    private static let countsBackupKey = "AnonymousTelemetryCountsBeforeResetV1"
    private static let activeDayKey = "AnonymousTelemetryActiveDayV1"
    private static let installationRecordedKey = "AnonymousTelemetryInstallationRecordedV1"
    private static let installationDeliveredKey = "AnonymousTelemetryInstallationDeliveredV1"
    private static let soundtrackSelectedKey = "AnonymousTelemetryAllSoundtracksSelectedV1"
    private static let soundtrackDownloadedKey = "AnonymousTelemetryAllSoundtracksDownloadedV1"

    private struct Level: Equatable {
        let game: String
        let level: String
        let mode: String
    }

    private struct Attempt {
        let id: UUID
        let level: Level
    }

    private let defaults: UserDefaults
    private let transport: any AnonymousTelemetryTransport
    public let endpoint: URL?
    private var active: Attempt?
    private var finishedAttempts = Set<UUID>()
    private var uploads: [UUID: Task<Void, Never>] = [:]
    private var installationUploadID: UUID?
    private let rescueOutbox:AnonymousRescueOutboxStore?
    private let rescueRetryBase:UInt64
    private var rescueWorker:Task<Void,Never>?
    private var rescueWorkerID:UUID?
    public private(set) var rescueQueueUnavailable=false
    public var pendingRescueEvents:Int {(try? rescueOutbox?.load().pending.count) ?? 0}
    public var onCountsChanged: (() -> Void)?
    public var onSharingChanged: (() -> Void)?

    /// A nil `defaults` uses `storage.defaults`. A nil `endpoint` uses the Info.plist value of `storage.bundle`.
    public init(storage: AppStorage = .current(), defaults: UserDefaults? = nil, endpoint: URL? = nil,
                transport: (any AnonymousTelemetryTransport)? = nil, rescueEventsV3:Bool?=nil, rescueRetryNanoseconds:UInt64=2_000_000_000) {
        self.defaults = defaults ?? storage.defaults
        let isolated=storage.isIntegrationTestBuild || (storage.bundle.bundleIdentifier?.contains("integration-tests") ?? false)
        let supplied = endpoint ?? (isolated ? nil : (storage.bundle.object(forInfoDictionaryKey:"AnonymousTelemetryURL") as? String).flatMap(URL.init(string:)))
        self.endpoint = supplied.flatMap { url in
            guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
                  url.query == nil, url.fragment == nil else { return nil }
            return url
        }
        self.transport = transport ?? URLSessionAnonymousTelemetryTransport()
        self.rescueRetryBase=max(1_000_000,min(300_000_000_000,rescueRetryNanoseconds))
        let v3=rescueEventsV3 ?? (!isolated && storage.bundle.object(forInfoDictionaryKey:"AnonymousRescueEventsV3") as? Bool == true)
        self.rescueOutbox=v3 ? .init(storage:storage):nil
        if v3 {
            if sharesCounts { reconcileQueuedCountry();resumeRescueEvents() }
            else { clearQueuedRescues() }
        }
    }

    public var sharingAvailable: Bool { endpoint != nil }
    public var consentDecided: Bool { defaults.bool(forKey: Self.decidedKey) }
    public var sharesCounts: Bool { endpoint != nil && defaults.bool(forKey: Self.consentKey) }

    /// Separate, explicit country participation. No default or inference from
    /// locale, IP address or GPS. Revoking general sharing also clears it.
    public var rescueCountry: String? {
        guard sharesCounts, let code = defaults.string(forKey: Self.rescueCountryKey),
              RescueCountry.codes.contains(code) else { return nil }
        return code
    }

    @discardableResult public func setRescueCountry(_ code: String?) -> Bool {
        if let code {
            guard sharesCounts, RescueCountry.codes.contains(code) else { return false }
            defaults.set(code, forKey: Self.rescueCountryKey)
        } else {
            defaults.removeObject(forKey: Self.rescueCountryKey)
        }
        reconcileQueuedCountry();resumeRescueEvents()
        return true
    }

    /// Commit the first-run choice only when the player answers Join or Not now.
    /// A selected country is staged in the UI, not the store, until consent.
    public func decideInitialSharing(_ enabled: Bool, country: String?) {
        guard !consentDecided else { return }
        if enabled, sharingAvailable, let country, RescueCountry.codes.contains(country) {
            defaults.set(country, forKey: Self.rescueCountryKey)
        } else {
            defaults.removeObject(forKey: Self.rescueCountryKey)
        }
        setSharing(enabled)
    }

    public func setSharing(_ enabled: Bool) {
        let wasSharing = sharesCounts
        defaults.set(true, forKey: Self.decidedKey)
        defaults.set(enabled && endpoint != nil, forKey: Self.consentKey)
        if !enabled {
            defaults.removeObject(forKey: Self.rescueCountryKey)
            uploads.values.forEach { $0.cancel() }
            uploads.removeAll()
            installationUploadID = nil
            rescueWorker?.cancel();rescueWorker=nil;rescueWorkerID=nil
            clearQueuedRescues()
        }
        if enabled { recordActiveDay();resumeRescueEvents() }
        if sharesCounts != wasSharing { onSharingChanged?(); onCountsChanged?() }
    }

    public func clearLocalCounts() {
        if let counts = defaults.dictionary(forKey: Self.countsKey), !counts.isEmpty {
            defaults.set(counts, forKey: Self.countsBackupKey)
        }
        defaults.removeObject(forKey: Self.countsKey)
        onCountsChanged?()
    }

    public var hasLocalCountsBackup: Bool {
        !(defaults.dictionary(forKey: Self.countsBackupKey) ?? [:]).isEmpty
    }

    /// Restore the last reset, retaining counts earned since then. Never upload a recovery.
    public func restoreLocalCounts() {
        guard let backup = defaults.dictionary(forKey: Self.countsBackupKey) as? [String: Int] else { return }
        var counts = defaults.dictionary(forKey: Self.countsKey) as? [String: Int] ?? [:]
        for (key, value) in backup {
            let (sum, overflow) = counts[key, default: 0].addingReportingOverflow(value)
            counts[key] = overflow ? Int.max : sum
        }
        defaults.set(counts, forKey: Self.countsKey)
        defaults.removeObject(forKey: Self.countsBackupKey)
        onCountsChanged?()
    }

    public func recordActiveDay() {
        guard sharesCounts else { return }
        recordInstallationOptIn()
        let day = Self.utcDay()
        guard defaults.string(forKey: Self.activeDayKey) != day else { return }
        defaults.set(day, forKey: Self.activeDayKey)
        record(.init(.activeDay))
    }

    private func recordInstallationOptIn() {
        guard !defaults.bool(forKey: Self.installationDeliveredKey), installationUploadID == nil else { return }
        let event = AnonymousTelemetryEvent(.installationOptIn)
        if !defaults.bool(forKey: Self.installationRecordedKey) {
            defaults.set(true, forKey: Self.installationRecordedKey)
            recordLocal(event)
        }
        // Keep unacknowledged registrations pending for the next launch or activity.
        installationUploadID = upload(event) { [weak self] in
            self?.defaults.set(true, forKey: Self.installationDeliveredKey)
        }
    }

    public func start(_ level: ArcadeLevel, hotSeat: Bool, attemptID: UUID) {
        guard let next = Self.safeLevel(level, hotSeat: hotSeat) else { return }
        guard active?.id != attemptID else { return }
        if let active {
            record(.init(.levelAbandon, game: active.level.game,
                         level: active.level.level, mode: active.level.mode))
        }
        active = .init(id: attemptID, level: next)
        recordActiveDay()
        record(.init(.levelStart, game: next.game, level: next.level, mode: next.mode))
    }

    public func finish(_ level: ArcadeLevel, hotSeat: Bool, attemptID: UUID, won: Bool, saved: Int) {
        guard let current = Self.safeLevel(level, hotSeat: hotSeat) else { return }
        guard finishedAttempts.insert(attemptID).inserted else { return }
        if active?.id != attemptID {
            if let active {
                record(.init(.levelAbandon, game: active.level.game,
                             level: active.level.level, mode: active.level.mode))
            }
            record(.init(.levelStart, game: current.game, level: current.level, mode: current.mode))
        }
        active = nil
        record(.init(won ? .levelWin : .levelFail,
                     game: current.game, level: current.level, mode: current.mode))
        if saved > 0 && saved <= 1_000_000 {
            let rescue=AnonymousTelemetryEvent(.lemmingsSaved,game:current.game,level:current.level,mode:current.mode,amount:saved)
            if rescueOutbox != nil {
                recordLocal(rescue)
                captureRescueEvent(attempt:attemptID,amount:saved)
            } else {record(rescue)}
            onCountsChanged?()
        }
    }

    public func soundtrackAllSelected() {
        guard !defaults.bool(forKey: Self.soundtrackSelectedKey) else { return }
        defaults.set(true, forKey: Self.soundtrackSelectedKey)
        record(.init(.allSoundtracksSelected))
    }

    public func soundtrackAllDownloaded() {
        guard !defaults.bool(forKey: Self.soundtrackDownloadedKey) else { return }
        defaults.set(true, forKey: Self.soundtrackDownloadedKey)
        record(.init(.allSoundtracksDownloaded))
    }

    public func localSummary() -> AnonymousTelemetrySummary {
        let counts = defaults.dictionary(forKey: Self.countsKey) as? [String: Int] ?? [:]
        let rows = counts.compactMap { key, count -> AnonymousTelemetryCount? in
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, count > 0 else { return nil }
            return .init(day: nil, event: parts[0], game: parts[1].isEmpty ? nil : parts[1],
                         level: parts[2].isEmpty ? nil : parts[2],
                         mode: parts[3].isEmpty ? nil : parts[3], count: count)
        }
        return .init(days: 0, counts: rows)
    }

    public var localSavedTotal: Int { localSummary().total(.lemmingsSaved) }

    public func publicSavedTotal() async throws -> Int {
        guard let endpoint else { throw URLError(.badURL) }
        let request = URLRequest(url: endpoint.appendingPathComponent("v1/saved"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (data, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200, data.count <= 64 else { throw URLError(.badServerResponse) }
        let total = try JSONDecoder().decode(PublicSavedTotal.self, from: data).saved
        guard total >= 0 else { throw URLError(.badServerResponse) }
        return total
    }

    private struct PublicSavedTotal: Decodable { let saved: Int }

    public func publicCountryLeaderboard() async throws -> CountryRescueLeaderboard {
        guard let endpoint else { throw URLError(.badURL) }
        let request = URLRequest(url: endpoint.appendingPathComponent("v1/saved-by-country"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (data, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count <= 48_000 else { throw URLError(.badServerResponse) }
        let board = try JSONDecoder().decode(CountryRescueLeaderboard.self, from: data)
        guard board.valid else { throw URLError(.badServerResponse) }
        return board
    }


    #if os(macOS)
    /// Owner credentials stay in this Mac's preferences, scoped to the service.
    public var savedDashboardToken: String? {
        guard let endpoint,
              let saved = defaults.dictionary(forKey: "AnonymousTelemetryDashboardTokenV1") as? [String: String],
              saved["endpoint"] == endpoint.absoluteString else { return nil }
        return saved["token"]
    }
    #endif

    public func sharedSummary(token: String, days: Int = 30) async throws -> AnonymousTelemetrySummary {
        guard let endpoint, [7, 30].contains(days), !token.isEmpty else {
            throw URLError(.badURL)
        }
        var url = URLComponents(url: endpoint.appendingPathComponent("v1/dashboard"), resolvingAgainstBaseURL: false)!
        url.queryItems = [URLQueryItem(name: "days", value: String(days))]
        var request = URLRequest(url: url.url!)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await transport.data(for: request)
        #if os(macOS)
        if let http = response as? HTTPURLResponse, [401, 403].contains(http.statusCode),
           savedDashboardToken == token {
            defaults.removeObject(forKey: "AnonymousTelemetryDashboardTokenV1")
        }
        #endif
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count <= 2_000_000 else { throw URLError(.badServerResponse) }
        let summary = try JSONDecoder().decode(AnonymousTelemetrySummary.self, from: data)
        #if os(macOS)
        defaults.set(["endpoint": endpoint.absoluteString, "token": token],
                     forKey: "AnonymousTelemetryDashboardTokenV1")
        #endif
        return summary
    }

    // MARK: - Durable anonymous aggregate v3 delivery
    private func clearQueuedRescues() {
        guard let rescueOutbox else{return}
        do {try rescueOutbox.clear();rescueQueueUnavailable=false}
        catch {rescueQueueUnavailable=true}
    }
    private func reconcileQueuedCountry() {
        guard let rescueOutbox,sharesCounts else{return}
        do {
            let initial=try rescueOutbox.load();var updated=initial
            updated.reconcileCountry(rescueCountry)
            if updated != initial {try rescueOutbox.save(updated)}
        } catch {rescueQueueUnavailable=true}
    }
    private func captureRescueEvent(attempt:UUID,amount:Int) {
        guard sharesCounts,let rescueOutbox else{return}
        do {
            var value=try rescueOutbox.load()
            try value.capture(attempt:attempt,amount:amount,country:rescueCountry)
            try rescueOutbox.save(value);rescueQueueUnavailable=false
            resumeRescueEvents()
        } catch {rescueQueueUnavailable=true}
    }
    /// Invoked at launch and after a new eligible rescue. Only explicitly
    /// authorised, already-captured queue entries are considered, never old
    /// local aggregate history. No fallback after a possible v3 write.
    public func resumeRescueEvents() {
        guard rescueWorker==nil,sharesCounts,let rescueOutbox else{return}
        do {guard try !rescueOutbox.load().pending.isEmpty else{return}}
        catch {rescueQueueUnavailable=true;return}
        let token=UUID();rescueWorkerID=token
        rescueWorker=Task { [weak self] in await self?.drainRescueEvents(token:token) }
    }
    private func drainRescueEvents(token:UUID)async {
        defer {if rescueWorkerID==token {rescueWorker=nil;rescueWorkerID=nil}}
        guard let endpoint,let rescueOutbox else{return}
        var capable=false,delay=rescueRetryBase
        while !Task.isCancelled,sharesCounts,rescueWorkerID==token {
            do {
                var queue=try rescueOutbox.load()
                guard !queue.pending.isEmpty else{return}
                // Explicit authenticated HTTPS service capability. An older
                // collector is left untouched; the new client keeps its v3
                // queue instead of issuing any ambiguous legacy count write.
                if !capable {
                    let url=endpoint.appendingPathComponent("v3/capabilities")
                    var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)
                    request.setValue("UltimateLemmingsCounts/3",forHTTPHeaderField:"User-Agent")
                    let (data,response)=try await transport.data(for:request)
                    guard !Task.isCancelled,sharesCounts,rescueWorkerID==token else{return}
                    guard let http=response as? HTTPURLResponse,http.url==url,http.statusCode==200,data.count<=4096,
                          let body=try JSONSerialization.jsonObject(with:data) as? [String:Any],Set(body.keys)==["rescueEvents"],body["rescueEvents"] as? Int==1 else{throw URLError(.badServerResponse)}
                    capable=true;delay=rescueRetryBase
                    // The actor may have reentered on consent/country changes.
                    continue
                }
                let before=queue;queue.reconcileCountry(rescueCountry)
                if queue != before {try rescueOutbox.save(queue)}
                guard let entry=queue.begin() else{return}
                try rescueOutbox.save(queue) // persistent attempted identity before any packet
                let url=endpoint.appendingPathComponent("v3/rescue-events")
                var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)
                request.httpMethod="POST";request.httpBody=try JSONEncoder().encode(entry.wire)
                request.setValue("application/json",forHTTPHeaderField:"Content-Type")
                request.setValue("UltimateLemmingsCounts/3",forHTTPHeaderField:"User-Agent")
                let (data,response)=try await transport.data(for:request)
                guard !Task.isCancelled,sharesCounts,rescueWorkerID==token else{return}
                // Re-read durable head: an opt-out or changed country may
                // have removed this uncertain contribution during the await.
                var current=try rescueOutbox.load()
                guard current.pending.first==entry else{delay=rescueRetryBase;continue}
                guard let http=response as? HTTPURLResponse,http.url==url,data.count<=4096 else{throw URLError(.badServerResponse)}
                if http.statusCode==200 {
                    guard let body=try JSONSerialization.jsonObject(with:data) as? [String:Any],Set(body.keys)==["outcome"],
                          let outcome=body["outcome"] as? String,["accepted","unchanged"].contains(outcome) else{throw URLError(.cannotParseResponse)}
                    current.retire(entry);try rescueOutbox.save(current);rescueQueueUnavailable=false;delay=rescueRetryBase
                } else if http.statusCode==400 || http.statusCode==409 {
                    // A permanently rejected nonce is not silently reissued
                    // under a new identity, which might duplicate a count.
                    current.retire(entry,rejected:true);try rescueOutbox.save(current);rescueQueueUnavailable=true;delay=rescueRetryBase
                } else {throw URLError(.badServerResponse)}
            } catch {
                guard sharesCounts,!Task.isCancelled,rescueWorkerID==token else{return}
                rescueQueueUnavailable=true
                do {try await Task.sleep(nanoseconds:delay)} catch {return}
                delay=min(300_000_000_000,delay*2)
            }
        }
    }

    private func record(_ event: AnonymousTelemetryEvent) {
        recordLocal(event)
        _ = upload(event)
    }

    private func recordLocal(_ event: AnonymousTelemetryEvent) {
        let key = [event.event.rawValue, event.game ?? "", event.level ?? "", event.mode ?? ""].joined(separator: "|")
        var counts = defaults.dictionary(forKey: Self.countsKey) as? [String: Int] ?? [:]
        let increment = event.amount ?? 1
        let (updated, overflow) = counts[key, default: 0].addingReportingOverflow(increment)
        counts[key] = overflow ? Int.max : updated
        defaults.set(counts, forKey: Self.countsKey)
    }

    @discardableResult private func upload(_ event: AnonymousTelemetryEvent,
                                          onSuccess: (@MainActor () -> Void)? = nil) -> UUID? {
        guard sharesCounts, let endpoint else { return nil }
        let chosenCountry = event.event == .lemmingsSaved ? rescueCountry : nil
        let id = UUID()
        uploads[id] = Task { [weak self, transport] in
            guard let self else { return }
            defer {
                self.uploads[id] = nil
                if self.installationUploadID == id { self.installationUploadID = nil }
            }
            guard !Task.isCancelled, self.sharesCounts else { return }
            // Recheck the opt-in just before transmittal. A queued rescue
            // becomes a normal untagged count if participation was withdrawn.
            let country = chosenCountry == self.rescueCountry ? chosenCountry : nil
            let outgoing = AnonymousTelemetryEvent(event.event, game: event.game, level: event.level,
                 mode: event.mode, amount: event.amount, country: country)
            func request(_ value: AnonymousTelemetryEvent) throws -> URLRequest {
                var result = URLRequest(url: endpoint.appendingPathComponent("v1/event"))
                result.httpMethod = "POST"
                result.httpBody = try JSONEncoder().encode(value)
                result.setValue("application/json", forHTTPHeaderField: "Content-Type")
                result.setValue("UltimateLemmingsCounts/1", forHTTPHeaderField: "User-Agent")
                return result
            }
            guard let (_, response) = try? await transport.data(for: request(outgoing)),
                  let http = response as? HTTPURLResponse,
                  !Task.isCancelled, self.sharesCounts else { return }
            if http.statusCode == 400, outgoing.country != nil {
                // A legacy collector explicitly rejected v2 before writing.
                // Fall back only on that rejection, never on an ambiguous timeout.
                guard let (_, legacyResponse) = try? await transport.data(for: request(event)),
                      let legacy = legacyResponse as? HTTPURLResponse, (200..<300).contains(legacy.statusCode),
                      !Task.isCancelled, self.sharesCounts else { return }
            } else if !(200..<300).contains(http.statusCode) { return }
            onSuccess?()
        }
        return id
    }

    private static func safeLevel(_ level: ArcadeLevel, hotSeat: Bool) -> Level? {
        guard let source = level.conditions else { return nil }
        let mode = hotSeat ? "hot_seat" : "solo"
        let game = source.gameID
        if game == "fan" { return .init(game: "fan", level: "all", mode: mode) }
        if game == "lemmings2" {
            if source.levelID.hasPrefix("practice-") {
                return .init(game: game, level: "practice", mode: mode)
            }
            let parts = source.levelID.split(separator: ":")
            guard parts.count == 2, let tribe = Int(parts[0]), let number = Int(parts[1]),
                  (0..<12).contains(tribe), (0..<10).contains(number) else { return nil }
            return .init(game: game, level: "t\(tribe + 1)-l\(number + 1)", mode: mode)
        }
        if game == "lemmings3" {
            guard let number = Int(source.levelID) else { return nil }
            let tribe = (number - 1) / 100, index = (number - 1) % 100
            guard (0..<3).contains(tribe), (0..<30).contains(index) else { return nil }
            return .init(game: game, level: "level-\(tribe * 30 + index + 1)", mode: mode)
        }
        guard let title = ClassicTitle(rawValue: game), title != .lemmings2TheTribes,
              title != .lemmings3TheChronicles,
              source.levelID.hasPrefix("level-"),
              let index = Int(source.levelID.dropFirst(6)),
              let maximum = title.expectedLevelCount, (0..<maximum).contains(index) else { return nil }
        return .init(game: game, level: "level-\(index + 1)", mode: mode)
    }

    private static func utcDay() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
