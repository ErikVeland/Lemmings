import Foundation
import NxlvKit

public struct WorldwideEntry: Equatable, Sendable {
    public let rank: Int
    public let name: String
    public let score: Int
    public init(rank: Int, name: String, score: Int) { self.rank = rank; self.name = name; self.score = score }
}
public struct WorldwideBoard: Equatable, Sendable {
    public let entries: [WorldwideEntry]
    public let personal: WorldwideEntry?
    public let players: Int
    public init(entries: [WorldwideEntry], personal: WorldwideEntry?, players: Int) { self.entries = entries; self.personal = personal; self.players = players }
}
public struct GameCenterAccount: Equatable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}
@MainActor public protocol GameCenterServiceTransport {
    var account: GameCenterAccount? { get }
    func authenticate(completion: @escaping @MainActor (Result<GameCenterAccount, Error>) -> Void)
    func submit(_ score: Int, boardID: String) async throws
    func load(_ boardID: String) async throws -> WorldwideBoard
    func weeklyBoard(round: WeeklyRescue.Round, score: Int?, accountID: String) async throws -> WorldwideBoard
}

extension GameCenterServiceTransport {
    public func weeklyBoard(round: WeeklyRescue.Round, score: Int?, accountID: String) async throws -> WorldwideBoard {
        throw URLError(.resourceUnavailable)
    }
}

@MainActor open class GameCenterService {
    private let recordsStoreProvider: @MainActor () -> ArcadeStore
    public let configuration: TrolleyOnlineConfiguration?
    private let transport: any GameCenterServiceTransport
    private let defaults: UserDefaults
    private var operation: Task<Void, Never>?
    private var generation = UUID()
    private var authenticationRequest: UUID?
    private var submitted: [String: Int] = [:]
    private var loadedBoard: WorldwideBoard?
    private var boardAccountID: String?
    private lazy var weeklyPuzzles = WeeklyRescue.starterPuzzles()
    private var weeklyRequest: Task<Void, Never>?
    private var weeklySubmission: Task<Void, Never>?
    private var weeklyLoaded: (start: Date, accountID: String, board: WorldwideBoard)?
    public var onWeeklyChange: (() -> Void)?
    public var board: WorldwideBoard? {
        guard let account, account.id == boardAccountID else { return nil }
        return loadedBoard
    }
    public private(set) var boardID: String?
    public private(set) var previousRank: Int?
    public private(set) var status = L10n.text("Connect Game Center to compare worldwide.")
    public private(set) var busy = false
    public var onChange: (() -> Void)?
    public var available: Bool { configuration?.enabled == true && configuration?.isValid == true }
    public var account: GameCenterAccount? { transport.account }
    public func weeklyRound(at date: Date = Date()) -> WeeklyRescue.Round? {
        guard available, configuration?.starsID.hasPrefix("ulx.") == true else { return nil }
        return WeeklyRescue.round(at: date, puzzles: weeklyPuzzles)
    }
    public func weeklyFriends(for round: WeeklyRescue.Round) -> WorldwideBoard? {
        guard let weeklyLoaded, weeklyLoaded.start == round.start,
              weeklyLoaded.accountID == account?.id else { return nil }
        return weeklyLoaded.board
    }
    /// Game Center ranks one person, so exactly one local profile owns the
    /// worldwide scores: the first one created on this device.
    public var linkedProfileID: String? { recordsStoreProvider().records.mainProfileID }
    public var linkedProfileInitials: String? {
        linkedProfileID.flatMap { recordsStoreProvider().records.profile($0)?.initials }
    }
    public init(configuration: TrolleyOnlineConfiguration? = nil, transport: any GameCenterServiceTransport, defaults: UserDefaults = .standard, recordsStoreProvider: @escaping @MainActor () -> ArcadeStore) {
        self.recordsStoreProvider = recordsStoreProvider
        self.configuration = configuration ?? Bundle.main.url(forResource: "leaderboards", withExtension: "json", subdirectory: "GameCenter")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(TrolleyOnlineConfiguration.self, from: $0) }
        self.transport = transport; self.defaults = defaults
        if !available { status = L10n.text("Worldwide rankings are not enabled in this build. Local records are saved.") }
    }
    public func connect(profileID: String, boardID: String, history: TrolleyHistory,
                        onAuthenticated: (@MainActor () -> Void)? = nil) {
        guard available else { onChange?(); return }
        if account != nil {
            if !busy { refresh(profileID: profileID, boardID: boardID, history: history) }
            onAuthenticated?()
            return
        }
        guard !busy else { return }
        let request = UUID(); authenticationRequest = request
        busy = true; status = L10n.text("Connecting to Game Center..."); onChange?()
        transport.authenticate() { [weak self] result in
            guard let self else { return }
            guard self.authenticationRequest == request else { return }
            self.authenticationRequest = nil
            self.busy = false
            switch result {
            case .success:
                self.refresh(profileID: profileID, boardID: boardID, history: history)
                onAuthenticated?()
            case .failure(let error):
                self.operation?.cancel(); self.generation = UUID()
                self.status = error.localizedDescription; self.loadedBoard = nil; self.previousRank = nil
                self.onChange?()
            }
        }
    }
    public func refresh(profileID: String, boardID: String, history: TrolleyHistory) {
        operation?.cancel(); generation = UUID()
        previousRank = self.boardID == boardID ? board?.personal?.rank : nil
        self.boardID = boardID; loadedBoard = nil; busy = false
        guard available, let account else {
            authenticationRequest = nil
            status = available ? L10n.text("Connect Game Center to compare worldwide.")
                : L10n.text("Worldwide rankings are not enabled in this build. Local records are saved.")
            onChange?(); return
        }
        let ticket = generation
        let isMainProfile = linkedProfileID == profileID
        let linked = isMainProfile && ownsScores(account: account, profileID: profileID)
        busy = true
        status = linked ? L10n.text("Syncing your saved records...")
            : L10n.text("Viewing worldwide scores. \(linkedProfileInitials ?? "The main profile") holds this Mac's worldwide place. This player keeps local records.")
        onChange?()
        operation = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.generation == ticket {
                    self.busy = false
                    if self.account?.id != account.id {
                        self.loadedBoard = nil
                        self.status = L10n.text("Game Center account changed. Your local records are saved.")
                    }
                    self.onChange?()
                }
            }
            var syncFailed = false
            if linked, let config = self.configuration {
                let scores = config.scores(attempts: history.attempts, profileID: profileID)
                for (id, score) in scores.sorted(by: { $0.key < $1.key }) {
                    guard !Task.isCancelled, self.account?.id == account.id, self.generation == ticket else { return }
                    let key = account.id + ":" + profileID + ":" + id
                    guard self.submitted[key] != score else { continue }
                    do {
                        try await self.transport.submit(score, boardID: id)
                        guard !Task.isCancelled, self.generation == ticket, self.account?.id == account.id else { return }
                        self.submitted[key] = score
                    } catch { syncFailed = true }
                }
            }
            guard !Task.isCancelled, self.generation == ticket, self.account?.id == account.id else { return }
            do {
                let loaded = try await self.transport.load(boardID)
                guard !Task.isCancelled, self.generation == ticket, self.account?.id == account.id else { return }
                self.loadedBoard = loaded
                self.boardAccountID = account.id
                if syncFailed { self.status = L10n.text("Scores are saved locally. Retry to finish syncing.") }
                else if linked { self.status = L10n.text("Connected as \(account.name). Records synced.") }
                else if isMainProfile { self.status = L10n.text("Viewing as \(account.name). Scores belong to a different Game Center account.") }
                else { self.status = L10n.text("Viewing as \(account.name). Scores belong to a different local player.") }
            } catch {
                guard self.generation == ticket else { return }
                self.status = L10n.text("Game Center is unavailable. Your records are saved. Retry when connected.")
            }
            self.busy = false; self.onChange?()
        }
    }
    private func ownsScores(account: GameCenterAccount, profileID: String) -> Bool {
        let key = "GameCenter.scoreAccount." + profileID
        if let owner = defaults.string(forKey: key) { return owner == account.id }
        let previousPrefix = "GameCenter.profile."
        let previousAccounts = defaults.dictionaryRepresentation().compactMap { name, value in
            name.hasPrefix(previousPrefix) && value as? String == profileID
                ? String(name.dropFirst(previousPrefix.count)) : nil
        }
        let owner = previousAccounts.count == 1 ? previousAccounts[0] : account.id
        defaults.set(owner, forKey: key)
        return owner == account.id
    }
    public func completed(profileID: String, history: TrolleyHistory) {
        guard available, account != nil, linkedProfileID == profileID, let config = configuration else { return }
        reportWeekly(profileID: profileID, history: history)
        refresh(profileID: profileID, boardID: boardID ?? config.starsID, history: history)
    }
    public func refreshWeekly() {
        weeklyRequest?.cancel()
        guard let round = weeklyRound(), let account else { return }
        weeklyRequest = Task { [weak self] in
            guard let self else { return }
            let board = try? await transport.weeklyBoard(round: round, score: nil, accountID: account.id)
            guard !Task.isCancelled, self.account?.id == account.id, round.contains(Date()) else { return }
            weeklyLoaded = board.map { (round.start, account.id, $0) }
            onWeeklyChange?()
        }
    }
    private func reportWeekly(profileID: String, history: TrolleyHistory) {
        guard let account, ownsScores(account: account, profileID: profileID),
              let round = weeklyRound(), let run = history.attempts.last?.run, run.profileID == profileID,
              let score = round.score(run, start: history.starts.last(where: { $0.id == run.id })) else { return }
        let pending = weeklySubmission
        weeklySubmission = Task { [weak self] in
            await pending?.value
            guard let self, self.account?.id == account.id, round.contains(Date()) else { return }
            // A challenge counts each new attempt. Game Center retains the best score for the board.
            let board = try? await transport.weeklyBoard(round: round, score: score, accountID: account.id)
            guard self.account?.id == account.id, round.contains(Date()), let board else { return }
            weeklyLoaded = (round.start, account.id, board)
            onWeeklyChange?()
        }
    }
    public var rankLabel: String? {
        guard let rank = board?.personal?.rank else { return nil }
        return previousRank.map { $0 > rank ? "#\($0) > #\(rank)" : "#\(rank)" } ?? "#\(rank)"
    }
}

