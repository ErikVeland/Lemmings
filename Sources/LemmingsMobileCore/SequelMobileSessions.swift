import Foundation
import LemmingsAppCore
import NxlvKit

// Mutable storage is charged per snapshot even when copy-on-write currently shares it.
private func rewindFrameLimit(bytesPerFrame: Int) -> Int {
    max(0, min(30, RuntimeMemoryBudget.shared.snapshot().historyBytes / max(1, bytesPerFrame)))
}

// Inputs are ordered by tick, including commands sharing the same tick.
private func retainedReplayInputs<Input>(_ inputs: [Input], through tick: Int, inputTick: (Input) -> Int) -> [Input] {
    var lower = 0, upper = inputs.count
    while lower < upper {
        let middle = lower + (upper - lower) / 2
        if inputTick(inputs[middle]) <= tick { lower = middle + 1 } else { upper = middle }
    }
    return Array(inputs.prefix(lower))
}

// Only applied inputs belong in checkpoints and shared replays. Keep later moves
// in memory while the player steps through a paused attempt.
private struct PausedInputHistory<Input> {
    private(set) var applied: [Input]
    private var future: [Input] = []

    init(_ applied: [Input] = []) { self.applied = applied }

    mutating func append(_ input: Input) {
        discardFuture()
        applied.append(input)
    }

    mutating func discardFuture() {
        if !future.isEmpty { future.removeAll() }
    }

    mutating func rewind(to retained: [Input]) {
        future.append(contentsOf: applied.dropFirst(retained.count).reversed())
        applied = retained
    }

    func commands(at tick: Int, inputTick: (Input) -> Int) -> [Input] {
        Array(future.reversed().prefix { inputTick($0) == tick })
    }

    mutating func didReplay(_ commands: [Input]) {
        applied.append(contentsOf: commands)
        future.removeLast(commands.count)
    }
}

// Retain recent samples densely and spread the remaining budget across older play.
// Only cache entries are discarded; the complete input log remains authoritative.
private func trimRewindFrames<Frame>(_ frames: inout [Frame], limit: Int, tick: (Frame) -> Int) {
    while frames.count > limit {
        let olderEnd = max(1, frames.count - max(1, limit / 2))
        var removal = 0
        var smallestSpan = Int.max
        for index in 1..<olderEnd {
            let span = tick(frames[index + 1]) - tick(frames[index - 1])
            if span < smallestSpan { smallestSpan = span; removal = index }
        }
        frames.remove(at: removal)
    }
}

public typealias Lemmings2MobileRenderer = (
    _ runtime: Lemmings2Runtime,
    _ highlight: MobileTargetSelection?
) throws -> MobilePixelFrame

/// Draws earlier Hot Seat turns behind the live lemmings.
public typealias Lemmings2MobileGhostRenderer = (
    _ runtime: Lemmings2Runtime,
    _ highlight: MobileTargetSelection?,
    _ ghosts: [MobileReplayGhost<Lemmings2Runtime>]
) throws -> MobilePixelFrame

public final class Lemmings2MobileSession: MobileGameSession {
    public var artworkRenderer: ((Lemmings2Runtime, MobileTargetSelection?, [MobileReplayGhost<Lemmings2Runtime>], Bool) throws -> MobilePixelFrame)?
    private var macArtwork = false
    // Standalone tabletop uses the same default appearance as ClassicSettings;
    // shared sessions can opt into original VGA via the existing setting.
    public private(set) var dioramaUsesMacArtwork = true
    private let macSpriteCache = MobileSequelArtworkCache()
    public var renderScale: Double { macArtwork && artworkRenderer != nil ? 2 : 1 }
    public var availableGraphics: [ClassicGraphicsSource] { artworkRenderer == nil ? [] : [.dosVGA, .macintosh] }
    private func artworkSprite(_ value: MobileSpriteHighlight?) -> MobileSpriteHighlight? {
        guard macArtwork else { return value }
        if let value, value.frame.width == Int(value.rect.width * 2), value.frame.height == Int(value.rect.height * 2) { return value }
        return macSpriteCache.sprite(value, category: value?.cacheKey.contains("walker-") == true ? .lemmings2Walker : .lemmings2Actor,
                                     palette: runtime.configuration.palette)
    }
    public func makeReplayClone() -> (any MobileGameSession)? {
        guard forumRun == nil else { return nil }
        let copy = Lemmings2MobileSession(runtime: initial, engineFingerprint: engineFingerprint,
            levelIdentifier: levelIdentifier, levelIndex: levelIndex, levelFingerprint: levelFingerprint,
            renderer: renderer, ghostRenderer: ghostRenderer, soundBank: soundBank, danceTiming: danceTiming)
        copy.skillCursorFrames = skillCursorFrames
        copy.spriteProvider = spriteProvider
        copy.artworkRenderer = artworkRenderer
        copy.dioramaClassicTribesTiles = dioramaClassicTribesTiles
        copy.applySettings(spriteFeedback.settings)
        copy.dioramaUsesMacArtwork = dioramaUsesMacArtwork
        return copy
    }

    private var spriteFeedback = MobileSpriteFeedback<Lemmings2Runtime>()
    public var spriteProvider: ((Lemmings2Runtime, Int) -> MobileSpriteHighlight?)? {
        get { spriteFeedback.provider }
        set { spriteFeedback.provider = newValue }
    }
    public func applySettings(_ settings: ClassicSettings) {
        spriteFeedback.settings = settings
        macArtwork = settings.graphics == .macintosh || settings.graphics == .macintoshMonochrome
        dioramaUsesMacArtwork = macArtwork
    }
    public func spriteHighlight(for actor: Int) -> MobileSpriteHighlight? {
        artworkSprite(spriteFeedback.sprite(in: runtime, id: actor, tick: runtime.tick, ticksPerSecond: ticksPerSecond))
    }
    public var selectionSprite: MobileSpriteHighlight? {
        artworkSprite(spriteFeedback.selection(in: runtime, tick: runtime.tick, ticksPerSecond: ticksPerSecond))
    }
    public var assignmentProgress: Double? { spriteFeedback.progress(at: runtime.tick, ticksPerSecond: ticksPerSecond) }
    public var assignmentSprite: MobileSpriteHighlight? {
        artworkSprite(spriteFeedback.acknowledgement(in: runtime, tick: runtime.tick, ticksPerSecond: ticksPerSecond))
    }

    public var familiarNamesStore: FamiliarNamesStore? = .shared
    private enum Input: Codable, Sendable {
        case assign(tick: Int, control: Int, target: Int)
        case endRun(tick: Int)
        case fan(tick: Int, x: Int, y: Int, active: Bool)
        case bonusSkill(tick: Int, control: Int)
        case aim(tick: Int, x: Int, y: Int, held: Bool)
        case machine(tick: Int, x: Int, y: Int)
        case chain(tick: Int, x: Int, y: Int)
        case releasePointer(tick: Int)
    }

    private struct Checkpoint: Codable, Sendable {
        var version = 1
        let initialFingerprint: String
        let tick: Int
        let inputs: [Input]
        var rewindCount: Int? = nil
        var usedRewind: Bool? = nil
        var nukeCount: Int? = nil
        var undoCount: Int? = nil
        var bonusSkillID: String? = nil
    }

    public var goalPoint: MobilePoint {
        guard let point = initial.configuration.exits.first else { return entrancePoint }
        return .init(x: Double(point.x + point.width / 2), y: Double(point.y + point.height / 2))
    }

    public var hapticFuseRemainingTicks: Int? {
        runtime.lemmings.lazy.filter(\.active).compactMap(\.bombTicks).filter { $0 > 0 }.min()
    }
    public var lostLemmingCount: Int { runtime.lost }
    public let engineIdentifier = "lemmings2"
    public let engineFingerprint: String
    public let levelIdentifier: String
    public let levelIndex: Int
    public let levelFingerprint: String
    public let levelSize: MobileSize
    public let ticksPerSecond = Lemmings2Runtime.ticksPerSecond

    public var skillCursorFrames: [MobilePixelFrame?] = []
    public func skillCursorFrame(control: Int) -> MobilePixelFrame? {
        skillCursorFrames.indices.contains(control) ? skillCursorFrames[control] : nil
    }

    private let initial: Lemmings2Runtime
    private let danceTiming: MobileDioramaDance.Timing
    private let renderer: Lemmings2MobileRenderer?
    private let ghostRenderer: Lemmings2MobileGhostRenderer?
    public var hotSeatGhosts: HotSeatGhostPlayback?
    private var runtime: Lemmings2Runtime
    private var forumRun: Lemmings2ForumSession?
    public private(set) var forumEvent: Lemmings2ForumEvent?
    public var forumAllowsNuke: Bool { forumRun?.rules.allowsNuke == true }
    func beginForumAttempt(source: Lemmings2ForumSource, event: Lemmings2ForumEvent) throws {
        guard runtime.tick == 0, event.entry.accepts(source), forumRun == nil else {
            throw Lemmings2ForumError.wrongSource
        }
        let run = try Lemmings2ForumSession(source: source, entry: event.entry,
                                            utcDay: event.utcDay, edition: event.edition)
        forumRun = run
        forumEvent = event
        runtime = run.game
        familiarNamesStore = nil
    }
    private func applyForum(_ event: Lemmings2RouteEvent) -> Bool {
        guard forumRun?.apply(event) == true else { return false }
        synchroniseForumRuntime()
        return true
    }
    private func synchroniseForumRuntime() {
        guard forumRun != nil else { return }
        if let requests = forumRun?.drainSoundEvents() { appendSoundRequests(requests) }
        if let game = forumRun?.game { runtime = game }
    }
    public func recordForumFinish(ledger: inout Lemmings2ForumLedger) throws -> Lemmings2ForumLocalAttempt {
        guard let forumRun, let forumEvent else { throw Lemmings2ForumError.wrongEvent }
        return try ledger.record(forumRun, event: forumEvent)
    }
    public let soundBank: Lemmings2SoundBank?
    private var soundRequests: [Lemmings2SoundRequest] = []
    private var explosionTimeline = PixelExplosionTimeline()
    public var explosions: [MobileExplosion] {
        explosionTimeline.update(tick: runtime.tick, bursts: PixelExplosion.lemmings2(runtime))
        return explosionTimeline.bursts.map { MobileExplosion($0, at: runtime.tick) }
    }
    private var beforeEndRun: Lemmings2Runtime?
    private var history = PausedInputHistory<Input>()
    private var inputs: [Input] { history.applied }
    private var rewindFrames: [(tick: Int, runtime: Lemmings2Runtime, beforeEndRun: Lemmings2Runtime?, inputCount: Int)] = []
    private var pointerAim: (x: Int, y: Int, held: Bool)?
    private let onCompletion: ((Lemmings2Runtime) -> Void)?
    private var didNotifyCompletion = false
    public private(set) var rewindCount = 0
    public private(set) var usedRewind = false
    public private(set) var nukeCount = 0
    public private(set) var undoCount = 0
    public private(set) var bonusSkillID: String?
    public var initialRuntime: Lemmings2Runtime { initial }
    public var existingLevelSkills: Set<String> {
        Set(zip(initial.configuration.skills, initial.configuration.supplies)
            .filter { $0.1 > 0 }.map { Self.skillKey($0.0.name) })
    }
    private static func skillKey(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: " ", with: "_")
    }
    public var extraSkillChoices: [MobileExtraSkillChoice] {
        guard forumRun == nil, bonusSkillID == nil else { return [] }
        return runtime.configuration.skills.enumerated().compactMap { index, skill in
            guard runtime.canGrantBonusSkill(slot: index) else { return nil }
            return .init(skillID: Self.skillKey(skill.name), title: SkillVocabulary.title(skill.name), control: index)
        }
    }
    @discardableResult public func grantExtraSkill(_ choice: MobileExtraSkillChoice) -> Bool {
        guard extraSkillChoices.contains(choice), runtime.grantBonusSkill(slot: choice.control) else { return false }
        history.append(.bonusSkill(tick: runtime.tick, control: choice.control))
        bonusSkillID = choice.skillID
        return true
    }
    @discardableResult public func retainExtraSkillUse(_ skillID: String) -> Bool {
        guard forumRun == nil, existingLevelSkills.contains(skillID), bonusSkillID == nil || bonusSkillID == skillID else { return false }
        bonusSkillID = skillID
        return true
    }
    public var assignedSkills: [String: Int] {
        inputs.reduce(into: [:]) { counts, input in
            guard case let .assign(_, control, _) = input,
                  runtime.configuration.skills.indices.contains(control) else { return }
            counts[Self.skillKey(runtime.configuration.skills[control].name), default: 0] += 1
        }
    }

    public init(
        runtime: Lemmings2Runtime,
        engineFingerprint: String,
        levelIdentifier: String,
        levelIndex: Int,
        levelFingerprint: String,
        renderer: Lemmings2MobileRenderer? = nil,
        ghostRenderer: Lemmings2MobileGhostRenderer? = nil,
        soundBank: Lemmings2SoundBank? = nil,
        danceTiming: MobileDioramaDance.Timing? = nil,
        onCompletion: ((Lemmings2Runtime) -> Void)? = nil
    ) {
        self.ghostRenderer = ghostRenderer
        let runtime = runtime.withAttemptScoring()
        initial = runtime
        self.runtime = runtime
        self.danceTiming = danceTiming ?? .original(for: runtime.configuration.tribe)
        self.engineFingerprint = engineFingerprint
        self.levelIdentifier = levelIdentifier
        self.levelIndex = levelIndex
        self.levelFingerprint = levelFingerprint
        self.renderer = renderer
        self.soundBank = soundBank
        self.onCompletion = onCompletion
        levelSize = MobileSize(
            width: Double(runtime.configuration.width),
            height: Double(runtime.configuration.height)
        )
    }

    public var entrancePoint: MobilePoint {
        let point = initial.configuration.entrance
        return MobilePoint(x: Double(point.x), y: Double(point.y))
    }

    public var dioramaTerrain: MobileDioramaTerrain? {
        .init(width: runtime.configuration.width, height: runtime.configuration.height,
              solid: runtime.solid.map { $0 ? 1 : 0 }, initialSolid: dioramaInitialSolid,
              steel: dioramaSteel, artwork: dioramaArtwork,
              highResolutionArtwork: dioramaUsesMacArtwork ? dioramaMacArtwork : [],
              authoredSurface: runtime.configuration.tribe == 4 ? .masonry : .unspecified, ice: dioramaIce)
    }

    /// Native Classic-style L2 terrain tile IDs; never used for collision.
    public internal(set) var dioramaClassicTribesTiles: [UInt16] = []

    private lazy var dioramaArtwork = MobileIndexedTerrainCache.expand(
        initial.pixels, palette: initial.configuration.palette)
    // The facade follows static source coordinates, just like the 1×
    // texture. Native terrain edits remove mesh cells or use construction art;
    // they do not regenerate or re-register the surviving source pixels.
    private lazy var dioramaMacArtwork: [UInt8] = {
        let configuration = initial.configuration
        let palette = configuration.palette
        guard let source = try? SequelMacFrame(width: configuration.width, height: configuration.height,
            rgba: dioramaArtwork, sourcePalette: palette.count == 1024 ? palette : nil),
            let reconstructed = try? SequelMacArtwork.reconstruct(source,
                category: .lemmings2Terrain(tribe: configuration.tribe),
                preservedPixels: initial.pixels.map { $0 == 0 })
        else { return [] }
        return reconstructed.rgba
    }()
    private lazy var dioramaInitialSolid: [UInt8] = initial.solid.map { $0 ? 1 : 0 }
    private lazy var dioramaSteel: [UInt8] = initial.configuration.steel.map { $0 ? 1 : 0 }
    private lazy var dioramaIce = initial.configuration.ice.map {
        MobileRect(x: Double($0.x), y: Double($0.y), width: Double($0.width), height: Double($0.height))
    }

    public var dioramaDynamics: MobileDioramaDynamics { .tribes(runtime) }
    public var dioramaHazardContacts: [LemmingHazardContact] { runtime.hazardContacts ?? [] }
    public var dioramaTerrainContacts: [LemmingTerrainContact] { runtime.terrainContacts ?? [] }
    public var dioramaWarpCues: [LemmingWarpCue] { runtime.warpCues ?? [] }
    public var dioramaGadgetCues: [LemmingGadgetCue] { runtime.gadgetCues ?? [] }

    public var dioramaUndersideClearance: Int {
        initial.configuration.skills.contains { [.magnoBooter, .shimmier, .rockClimber, .slider].contains($0) } ? 12 : 0
    }

    public var dioramaActors: [MobileDioramaActor] {
        let launches = dioramaGadgetCues.reduce(into: [Int: LemmingGadgetCue]()) { recent, cue in
            if cue.impulse != nil { recent[cue.lemmingID] = cue }
        }
        let vaultReleases = (runtime.vaultReleases ?? []).reduce(into: [Int: Lemmings2VaultRelease]()) { recent, cue in
            recent[cue.lemmingID] = cue
        }
        let rideContacts = (runtime.rideContacts ?? []).reduce(into: [Int: Lemmings2RideContact]()) { recent, cue in
            recent[cue.lemmingID] = cue
        }
        let blockerContacts = MobileDioramaBlocker.byActor(runtime.blockerContacts, at: runtime.tick)
        let canopies = MobileDioramaCanopy.byActor(runtime.canopyCues)
        return runtime.lemmings.filter(\.active).map {
            .init(id: $0.id, foot: .init(x: Double($0.x), y: Double($0.y)),
                  direction: $0.direction, action: $0.state.rawValue,
                  animationFrame: Lemmings2MobileSceneRenderer.dioramaMotionFrame(for: $0, tribe: runtime.configuration.tribe),
                  fallDistance: $0.fallDistance, exitFrames: runtime.configuration.exitFrameCount,
                  isVisible: $0.state != .trapped
                      && ($0.state != .exploding || $0.age < Lemmings2Runtime.classicBombReleaseAge),
                  skill: .tribes($0, in: runtime), flight: .tribes($0, in: runtime),
                  watercraft: .tribes($0, in: runtime), warp: .tribes($0),
                  launch: .tribes($0, cue: launches[$0.id], tick: runtime.tick),
                  vault: .tribes($0, in: runtime, release: vaultReleases[$0.id]), magnoBoots: .init($0),
                  traversal: .tribes($0, in: runtime), ride: .tribes($0, in: runtime, contact: rideContacts[$0.id]),
                  dance: .tribes($0, in: runtime, timing: danceTiming), charge: .tribes($0, in: runtime),
                  jump: .tribes($0, in: runtime), blocker: blockerContacts[$0.id],
                  canopy: .init(kind: .tribes, action: $0.state.rawValue, frame: $0.age, x: $0.x, y: $0.y, cue: canopies[$0.id]),
                  passivePackColours: Self.passivePackColours(for: $0))
        }
    }

    private static func passivePackColours(for actor: Lemmings2Runtime.Lemming) -> [UInt32] {
        switch actor.state {
        case .exiting, .saved, .dead, .drowning, .exploding, .trapped, .trapDying: return []
        default: break
        }
        var colours: [UInt32] = []
        if actor.climber && actor.floater { colours.append(0x9B4EC6) }
        else if actor.climber { colours.append(0x975C2F) }
        else if actor.floater { colours.append(0xF08524) }
        if actor.rockClimber { colours.append(0xC9A25E) }
        if actor.parachuter { colours.append(0xF4BC67) }
        if actor.swimmer { colours.append(0x00BBEE) }
        if actor.runner { colours.append(0xB4D74D) }
        if actor.slider { colours.append(0xE63965) }
        if actor.skater { colours.append(0x9EA6EF) }
        return colours
    }

    public var dioramaProps: [MobileDioramaProp] {
        let config = runtime.configuration
        let release = config.firstReleaseTick
        let open = max(0, min(21, release - 6))
        let hatches = config.entrances.map {
            MobileDioramaProp(.hatch, x: $0.x - 12, y: $0.y - 16, width: 24, height: 16,
                              hatchOpening: open..<min(open + 6, release))
        }
        let water = config.hazards.filter { hazard in
            !config.fireHazards.contains { $0.x == hazard.x && $0.y == hazard.y
                && $0.width == hazard.width && $0.height == hazard.height }
        }
        let groups: [(MobileDioramaProp.Kind, [Lemmings2Runtime.Rect])] = [
            (.exit, config.exits), (.water, water), (.fire, config.fireHazards)
        ]
        let fixed: [MobileDioramaProp] = groups.flatMap { kind, rects in
            rects.map { .init(kind, x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        }
        let warpSites = MobileDioramaWarpGadget.tribes(in: runtime)
        let controlled = Set(config.interactiveObjects.filter { $0.kind == .valve }.compactMap(\.linkedID))
        let operators = runtime.lemmings.reduce(into: [Int: Lemmings2Runtime.Lemming]()) { operators, actor in
            if actor.state == .switchingValve, let id = actor.interactionID { operators[id] = actor }
        }
        let contacts = Dictionary(grouping: dioramaGadgetCues, by: \.gadgetID)
        let objects = config.interactiveObjects.compactMap { object -> MobileDioramaProp? in
            if object.kind == .teleporter {
                guard let warp = warpSites[object.id] else { return nil }
                let landing = Lemmings2Runtime.Rect(x: object.destinationX, y: object.destinationY, width: 1, height: 1)
                let rect = object.triggers.first ?? landing
                return .init(.teleporter, x: rect.x, y: rect.y, width: rect.width, height: rect.height,
                             motion: .warp(warp))
            }
            guard let x = object.triggers.map(\.x).min(), let y = object.triggers.map(\.y).min(),
                  let right = object.triggers.map({ $0.x + $0.width }).max(),
                  let bottom = object.triggers.map({ $0.y + $0.height }).max() else { return nil }
            if object.kind == .trap || object.kind == .timedTrap {
                return .init(.trap, x: x, y: y, width: right - x, height: bottom - y,
                             motion: .trap(.tribes(object, in: runtime)))
            }
            guard let mechanism = MobileDioramaMechanism(object, in: runtime, controlled: controlled.contains(object.id),
                                                         contacts: contacts[object.id] ?? [], operator: operators[object.id])
            else { return nil }
            return .init(.mechanism, x: x, y: y, width: right - x, height: bottom - y, motion: .mechanism(mechanism))
        }
        return hatches + fixed + objects
    }

    public var spriteActorIDs: [Int] { runtime.lemmings.compactMap { $0.active ? $0.id : nil } }
    public var activeLemmingCount: Int { runtime.lemmings.reduce(0) { $0 + ($1.active ? 1 : 0) } }
    public var minimapActorPoints: [MobilePoint] {
        runtime.lemmings.compactMap { lemming in
            guard lemming.active else { return nil }
            return .init(x: Double(lemming.x), y: Double(lemming.y))
        }
    }
    public var assignedSkillCount: Int {
        inputs.filter { if case .assign = $0 { return true }; return false }.count
    }
    public var supportsRewind: Bool { forumRun == nil }

    public var isFanActive: Bool {
        for input in inputs.reversed() {
            if case .releasePointer = input { return false }
            if case let .fan(_, _, _, active) = input { return active }
        }
        return false
    }

    /// Fan input belongs to the native replay, so checkpoints and rewinds keep its physics.
    public func setFan(at point: MobilePoint, active: Bool) {
        guard !runtime.isComplete, !runtime.isNuking || !active,
              point.x.isFinite, point.y.isFinite else { return }
        let x = Int(min(levelSize.width - 1, max(0, point.x)))
        let y = Int(min(levelSize.height - 1, max(0, point.y)))
        if let previous = inputs.last, case let .fan(_, oldX, oldY, oldActive) = previous,
           oldActive == active, (!active || (oldX == x && oldY == y)) { return }
        if !active && !isFanActive { return }
        if forumRun != nil { guard applyForum(.fan(x: x, y: y, active: active)) else { return } }
        else { runtime.setFan(x: x, y: y, active: active) }
        history.append(.fan(tick: runtime.tick, x: x, y: y, active: active))
    }

    public func setAim(at point: MobilePoint, held: Bool) {
        guard !runtime.isComplete, !runtime.isNuking, point.x.isFinite, point.y.isFinite else { return }
        let x = Int(min(levelSize.width - 1, max(0, point.x)))
        let y = Int(min(levelSize.height - 1, max(0, point.y)))
        guard pointerAim?.x != x || pointerAim?.y != y || pointerAim?.held != held else { return }
        if forumRun != nil { guard applyForum(.aim(x: x, y: y, held: held)) else { return } }
        else { runtime.setAim(x: x, y: y, held: held) }
        pointerAim = (x, y, held)
        history.append(.aim(tick: runtime.tick, x: x, y: y, held: held))
    }

    @discardableResult public func interact(at point: MobilePoint) -> Bool {
        guard !runtime.isComplete, !runtime.isNuking, point.x.isFinite, point.y.isFinite else { return false }
        let x = Int(min(levelSize.width - 1, max(0, point.x)))
        let y = Int(min(levelSize.height - 1, max(0, point.y)))
        if (forumRun != nil ? applyForum(.machine(x: x, y: y)) : runtime.moveMachine(x: x, y: y)) { history.append(.machine(tick: runtime.tick, x: x, y: y)) }
        else if (forumRun != nil ? applyForum(.chain(x: x, y: y)) : runtime.releaseChain(x: x, y: y)) { history.append(.chain(tick: runtime.tick, x: x, y: y)) }
        else { return false }
        appendSoundRequests(runtime.drainSoundEvents())
        return true
    }

    public func releasePointerInput() {
        guard pointerAim != nil || isFanActive else { return }
        if forumRun != nil { guard applyForum(.releasePointer) else { return } }
        else { runtime.releasePointerInput() }
        pointerAim = nil
        history.append(.releasePointer(tick: runtime.tick))
    }

    public var isSimulationComplete: Bool { runtime.isComplete || (forumRun != nil && runtime.tick >= Lemmings2ForumSession.maximumTicks) }

    public var maximumHUDSeconds: Int? { initial.remainingSeconds }

    public var snapshot: MobileGameSnapshot {
        let required = forumRun.map { $0.rules.goal == .gold ? $0.rules.population - $0.source.level.allowedLossesForGold : 1 } ?? 1
        return MobileGameSnapshot(
            tick: runtime.tick,
            released: runtime.released,
            total: runtime.configuration.total,
            saved: runtime.saved,
            required: required,
            remainingSeconds: runtime.remainingSeconds,
            releaseRate: nil,
            isComplete: isSimulationComplete,
            didWin: forumRun?.didWin ?? runtime.didWin,
            isEndingRun: runtime.isNuking,
            skills: runtime.configuration.skills.enumerated().map { index, skill in
                MobileSkillState(name: skill.name, count: forumRun?.permittedSupply(slot: index) ?? runtime.supplies[index])
            },
            attemptScore: forumRun == nil ? runtime.attemptScore : nil
        )
    }

    public func tick() {
        resumeFromCurrentTick()
        advanceSimulation()
    }

    private func advanceSimulation() {
        if forumRun != nil {
            forumRun?.step()
            synchroniseForumRuntime()
            explosionTimeline.update(tick: runtime.tick, bursts: PixelExplosion.lemmings2(runtime))
            return
        }
        runtime.step()
        appendSoundRequests(runtime.drainSoundEvents())
        explosionTimeline.update(tick: runtime.tick, bursts: PixelExplosion.lemmings2(runtime))
        if runtime.isComplete, !didNotifyCompletion {
            didNotifyCompletion = true
            onCompletion?(runtime)
        }
        if !runtime.isNuking { beforeEndRun = nil }
        if runtime.tick % max(1, Int(ticksPerSecond * 2)) == 0 {
            rewindFrames.append((runtime.tick, runtime, beforeEndRun, inputs.count))
            trimRewindFrames(&rewindFrames, limit: rewindFrameLimit(bytesPerFrame: runtime.rewindStorageBytes * (beforeEndRun == nil ? 1 : 2)), tick: { $0.tick })
        }
    }

    public func targetWallDirection(for target: Int) -> Int? {
        guard let lemming = runtime.lemmings.first(where: { $0.id == target }) else { return nil }
        return LemmingApproachTargeting.wallDirection(x: lemming.x, footY: lemming.y, isSolid: runtime.isSolid)
    }

    public func targetPreference(for control: Int, settings: ClassicSettings) -> MobileTargetPreference {
        guard runtime.configuration.skills.indices.contains(control) else { return .assignable }
        switch runtime.configuration.skills[control] {
        case .builder where settings.favorBuilders: return .builder
        case .bomber, .blastBomber: return settings.favorBombBlockers ? .bombBlocker : .assignable
        default: return .assignable
        }
    }

    public func targetCandidates(for control: Int) -> [MobileTargetCandidate] {
        guard runtime.configuration.skills.indices.contains(control) else { return [] }
        let skill = runtime.configuration.skills[control]
        let isBombSkill = skill == .bomber || skill == .blastBomber
        let results = runtime.assignmentResults(slot: control)
        let hasDailySupply = (forumRun?.permittedSupply(slot: control) ?? Int.max) > 0
        return runtime.lemmings.enumerated().compactMap { index, lemming in
            guard lemming.active else { return nil }
            return MobileTargetCandidate(
                id: lemming.id,
                point: MobilePoint(x: Double(lemming.x), y: Double(lemming.y - 5)),
                direction: lemming.direction,
                assignment: results[index] && hasDailySupply ? .eligible : .unavailable,
                isBuilding: lemming.state == .building,
                isBuilderContinuation: lemming.state == .building || lemming.state == .shrugging,
                isBlocking: lemming.state == .blocking,
                isPerformingSkill: lemming.hasSkillTargetPriority,
                isBombBlocker: isBombSkill && lemming.state == .blocking,
                pointerBounds: MobileRect(x: -9, y: -12, width: 18, height: 24)
            )
        }
    }

    public func assignmentRejection(control: Int, to target: Int) -> String? {
        if let forumRun, !forumRun.permittedSkill(slot: control, lemming: target), runtime.canAssign(slot: control, to: target) {
            return L10n.text("Daily challenge skill limit")
        }
        guard !runtime.canAssign(slot: control, to: target) else { return nil }
        return SkillRejectionFeedback.lemmings2(slot: control, target: target, in: runtime)
    }

    @discardableResult
    public func assign(control: Int, to target: Int) -> Bool {
        if forumRun != nil {
            guard runtime.configuration.skills.indices.contains(control),
                  applyForum(.assign(skill: runtime.configuration.skills[control].rawValue, lemming: target)) else { return false }
        } else { guard runtime.assign(slot: control, to: target) else { return false } }
        appendSoundRequests(runtime.drainSoundEvents())
        history.append(.assign(tick: runtime.tick, control: control, target: target))
        spriteFeedback.assigned(to: target, tick: runtime.tick)
        return true
    }

    public func drainLemmings2SoundRequests() -> [Lemmings2SoundRequest] {
        defer { soundRequests.removeAll(keepingCapacity: true) }
        return soundRequests
    }

    private func appendSoundRequests(_ requests: [Lemmings2SoundRequest]) {
        soundRequests += requests
        if soundRequests.count > 256 { soundRequests.removeFirst(soundRequests.count - 256) }
    }

    public func adjustReleaseRate(by delta: Int) -> Bool { false }

    @discardableResult
    public func beginEndRun() -> Bool {
        guard !runtime.isComplete, !runtime.isNuking, beforeEndRun == nil else { return false }
        if forumRun != nil {
            guard applyForum(.nuke) else { return false }
        } else {
            beforeEndRun = runtime
            runtime.nuke()
        }
        appendSoundRequests(runtime.drainSoundEvents())
        history.append(.endRun(tick: runtime.tick))
        nukeCount += 1
        return true
    }

    @discardableResult
    public func undoEndRun() -> Bool {
        guard forumRun == nil, let beforeEndRun else { return false }
        runtime = beforeEndRun
        rewindFrames.removeAll()
        soundRequests.removeAll(keepingCapacity: true)
        explosionTimeline.reset()
        spriteFeedback.reset()
        pointerAim = nil
        self.beforeEndRun = nil
        if let index = inputs.lastIndex(where: { if case .endRun = $0 { true } else { false } }) {
            history = PausedInputHistory(Array(inputs[..<index]))
        }
        pointerAim = nil
        usedRewind = true
        undoCount += 1
        return true
    }

    public func render(highlight: MobileTargetSelection?) throws -> MobilePixelFrame {
        spriteFeedback.selected = highlight?.id
        if let artworkRenderer {
            let ghosts = hotSeatGhosts?.states(at: runtime.tick) { state -> Lemmings2Runtime? in
                if case let .lemmings2(ghost) = state { return ghost }; return nil
            } ?? []
            return try artworkRenderer(runtime, highlight, ghosts, macArtwork)
        }
        guard let renderer else { throw MobileSessionError.frameUnavailable }
        if let ghostRenderer, hotSeatGhosts != nil {
            let ghosts = hotSeatGhosts!.states(at: runtime.tick) { state -> Lemmings2Runtime? in
                if case let .lemmings2(ghost) = state { return ghost }
                return nil
            }
            if !ghosts.isEmpty { return try ghostRenderer(runtime, highlight, ghosts) }
        }
        return try renderer(runtime, highlight)
    }

    public var actionReplayInitial: ActionReplayState? { forumRun == nil ? .lemmings2(initial) : nil }

    public var lemmingInspection: LemmingInspection? {
        guard let capture = actionCapture() else { return nil }
        return try? LemmingInspection(initial: capture.initial, current: capture.final, commands: capture.commands, familiarNames: familiarNamesStore)
    }

    public func actionCapture() -> MobileActionCapture? {
        guard forumRun == nil else { return nil }
        let commands = inputs.map { input -> LeaderboardActionReplay.Command in
            switch input {
            case let .assign(tick, control, target): .init(tick: tick, action: "assign", lemming: target, skill: control)
            case let .endRun(tick): .init(tick: tick, action: "nuke")
            case let .fan(tick, x, y, active): .init(tick: tick, action: "fan", x: x, y: y, held: active)
            case let .bonusSkill(tick, control): .init(tick: tick, action: "bonusSkill", skill: control)
            case let .aim(tick, x, y, held): .init(tick: tick, action: "aim", x: x, y: y, held: held)
            case let .machine(tick, x, y): .init(tick: tick, action: "machine", x: x, y: y)
            case let .chain(tick, x, y): .init(tick: tick, action: "chain", x: x, y: y)
            case let .releasePointer(tick): .init(tick: tick, action: "releasePointer")
            }
        }
        return .init(initial: .lemmings2(initial), final: .lemmings2(runtime), commands: commands)
    }

    public func checkpointPayload() throws -> Data {
        try prepareCheckpointPayload().encode()
    }

    public func prepareCheckpointPayload() -> MobileCheckpointPayload {
        if let forumRun { return MobileCheckpointPayload(forumRun.checkpoint) }
        return MobileCheckpointPayload(Checkpoint(
            initialFingerprint: levelFingerprint,
            tick: runtime.tick,
            inputs: inputs,
            rewindCount: rewindCount,
            usedRewind: usedRewind,
            nukeCount: nukeCount,
            undoCount: undoCount,
            bonusSkillID: bonusSkillID
        ))
    }

    public func restoreCheckpointPayload(_ data: Data) throws {
        if let attempt = forumRun {
            let saved = try JSONDecoder().decode(Lemmings2ForumCheckpoint.self, from: data)
            let restored = try Lemmings2ForumSession.restoring(saved, source: attempt.source, rules: attempt.rules, eventID: attempt.eventID)
            guard !restored.game.isComplete, restored.game.tick < Lemmings2ForumSession.maximumTicks else { throw MobileSessionError.invalidCheckpoint }
            forumRun = restored
            synchroniseForumRuntime()
            soundRequests.removeAll()
            explosionTimeline.reset()
            spriteFeedback.reset()
            pointerAim = nil
            history = PausedInputHistory(saved.events.compactMap { timed in
                switch timed.event {
                case let .assign(raw, target):
                    guard let slot = runtime.configuration.skills.firstIndex(where: { $0.rawValue == raw }) else { return nil }
                    return .assign(tick: timed.tick, control: slot, target: target)
                case let .aim(x, y, held): pointerAim = (x,y,held); return .aim(tick: timed.tick, x: x, y: y, held: held)
                case let .fan(x, y, active): return .fan(tick: timed.tick, x: x, y: y, active: active)
                case .releasePointer: pointerAim = nil; return .releasePointer(tick: timed.tick)
                case let .machine(x,y): return .machine(tick: timed.tick, x: x, y: y)
                case let .chain(x,y): return .chain(tick: timed.tick, x: x, y: y)
                case .nuke: return .endRun(tick: timed.tick)
                case .bonusSkill: return nil
                }
            })
            nukeCount = saved.events.filter { $0.event == .nuke }.count
            return
        }
        let checkpoint = try JSONDecoder().decode(Checkpoint.self, from: data)
        guard checkpoint.version == 1 else { throw MobileCheckpointError.version }
        guard checkpoint.initialFingerprint == levelFingerprint else { throw MobileSessionError.changedLevel }
        let (restored, restoredBeforeEndRun) = try replay(inputs: checkpoint.inputs, through: checkpoint.tick)
        runtime = restored
        rewindFrames.removeAll()
        soundRequests.removeAll(keepingCapacity: true)
        explosionTimeline.reset()
        spriteFeedback.reset()
        pointerAim = nil
        didNotifyCompletion = false
        history = PausedInputHistory(checkpoint.inputs)
        beforeEndRun = restoredBeforeEndRun
        rewindCount = checkpoint.rewindCount ?? 0
        usedRewind = checkpoint.usedRewind ?? false
        nukeCount = checkpoint.nukeCount ?? checkpoint.inputs.reduce(into: 0) { count, input in
            if case .endRun = input { count += 1 }
        }
        undoCount = checkpoint.undoCount ?? 0
        bonusSkillID = checkpoint.bonusSkillID
    }

    @discardableResult
    public func rewind(seconds: Double) -> Bool {
        guard forumRun == nil, seconds.isFinite, seconds >= 0 else { return false }
        let distance = Int(min(Double(runtime.tick), (seconds * ticksPerSecond).rounded()))
        guard distance > 0 else { return false }
        soundRequests.removeAll(keepingCapacity: true)
        return move(to: runtime.tick - distance)
    }

    @discardableResult
    public func stepBackward() -> Bool {
        guard forumRun == nil else { return false }
        soundRequests.removeAll(keepingCapacity: true)
        return move(to: runtime.tick - 1)
    }

    @discardableResult
    public func stepForward() -> Bool {
        guard !runtime.isComplete else { return false }
        let next = runtime.tick + 1
        let commands = history.commands(at: next, inputTick: inputTick)
        guard !commands.isEmpty else { advanceSimulation(); return true }
        guard let restored = try? replay(inputs: commands, through: next, base: runtime,
                                         beforeEndRun: beforeEndRun) else { return false }
        (runtime, beforeEndRun) = restored
        _ = runtime.drainSoundEvents()
        for command in commands {
            switch command {
            case let .aim(_, x, y, held): pointerAim = (x, y, held)
            case .releasePointer: pointerAim = nil
            default: break
            }
        }
        history.didReplay(commands)
        return true
    }

    public func resumeFromCurrentTick() { history.discardFuture() }

    public func prepareSeek(to tick: Int, backwardSteps: Int) -> MobileSeekOperation? {
        guard forumRun == nil, tick >= 0, tick < runtime.tick else { return nil }
        let retainedInputs = retainedReplayInputs(inputs, through: tick, inputTick: inputTick)
        let frame = rewindFrames.last { $0.tick <= tick && $0.inputCount <= retainedInputs.count }
        var restored = frame?.runtime ?? initial
        var restoredBeforeEndRun = frame?.beforeEndRun
        var inputIndex = frame?.inputCount ?? 0
        let originalTick = snapshot.tick
        return MobileSeekOperation { [weak self] deadline in
            guard let self, self.snapshot.tick == originalTick else { throw CancellationError() }
        while restored.tick <= tick {
            while inputIndex < retainedInputs.count, self.inputTick(retainedInputs[inputIndex]) == restored.tick {
                switch retainedInputs[inputIndex] {
                case let .assign(_, control, target):
                    guard restored.assign(slot: control, to: target) else { throw MobileSessionError.invalidCheckpoint }
                case .endRun:
                    guard !restored.isNuking else { throw MobileSessionError.invalidCheckpoint }
                    restoredBeforeEndRun = restored
                    restored.nuke()
                case let .fan(_, x, y, active):
                    restored.setFan(x: x, y: y, active: active)
                case let .aim(_, x, y, held): restored.setAim(x: x, y: y, held: held)
                case let .machine(_, x, y):
                    guard restored.moveMachine(x: x, y: y) else { throw MobileSessionError.invalidCheckpoint }
                case let .chain(_, x, y):
                    guard restored.releaseChain(x: x, y: y) else { throw MobileSessionError.invalidCheckpoint }
                case .releasePointer: restored.releasePointerInput()
                case let .bonusSkill(_, control):
                    guard restored.grantBonusSkill(slot: control) else { throw MobileSessionError.invalidCheckpoint }
                }
                inputIndex += 1
            }
            if restored.tick == tick { break }
            guard !restored.isComplete else { throw MobileSessionError.invalidCheckpoint }
            restored.step()
            _ = restored.drainSoundEvents()
            if ProcessInfo.processInfo.systemUptime >= deadline { return false }
        }
        guard restored.tick == tick, inputIndex == retainedInputs.count, !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
            self.runtime = restored
            self.rewindFrames.removeAll { $0.tick > tick }
            self.history.rewind(to: retainedInputs)
            self.beforeEndRun = restoredBeforeEndRun
            self.explosionTimeline.reset()
            self.spriteFeedback.reset()
            self.pointerAim = nil
            self.didNotifyCompletion = false
            self.usedRewind = true
            self.rewindCount += max(1, backwardSteps)
            return true
        }
    }

    private func move(to tick: Int) -> Bool {
        guard tick >= 0, tick < runtime.tick else { return false }
        do {
            let retainedInputs = retainedReplayInputs(inputs, through: tick, inputTick: inputTick)
            let frame = rewindFrames.last { $0.tick <= tick && $0.inputCount <= retainedInputs.count }
            let (restored, restoredBeforeEndRun) = try replay(inputs: retainedInputs, through: tick,
                base: frame?.runtime, beforeEndRun: frame?.beforeEndRun, inputIndex: frame?.inputCount ?? 0)
            runtime = restored
            rewindFrames.removeAll { $0.tick > tick }
            history.rewind(to: retainedInputs)
            beforeEndRun = restoredBeforeEndRun
            explosionTimeline.reset()
            spriteFeedback.reset()
            pointerAim = nil
            didNotifyCompletion = false
            usedRewind = true
            rewindCount += 1
            return true
        } catch {
            return false
        }
    }

    private func replay(inputs: [Input], through tick: Int, base: Lemmings2Runtime? = nil,
                        beforeEndRun: Lemmings2Runtime? = nil, inputIndex startIndex: Int = 0) throws -> (Lemmings2Runtime, Lemmings2Runtime?) {
        var restored = base ?? initial
        var restoredBeforeEndRun = beforeEndRun
        var inputIndex = startIndex
        while restored.tick <= tick {
            try Task.checkCancellation()
            while inputIndex < inputs.count, inputTick(inputs[inputIndex]) == restored.tick {
                switch inputs[inputIndex] {
                case let .assign(_, control, target):
                    guard restored.assign(slot: control, to: target) else { throw MobileSessionError.invalidCheckpoint }
                case .endRun:
                    guard !restored.isNuking else { throw MobileSessionError.invalidCheckpoint }
                    restoredBeforeEndRun = restored
                    restored.nuke()
                case let .fan(_, x, y, active):
                    restored.setFan(x: x, y: y, active: active)
                case let .aim(_, x, y, held): restored.setAim(x: x, y: y, held: held)
                case let .machine(_, x, y):
                    guard restored.moveMachine(x: x, y: y) else { throw MobileSessionError.invalidCheckpoint }
                case let .chain(_, x, y):
                    guard restored.releaseChain(x: x, y: y) else { throw MobileSessionError.invalidCheckpoint }
                case .releasePointer: restored.releasePointerInput()
                case let .bonusSkill(_, control):
                    guard restored.grantBonusSkill(slot: control) else { throw MobileSessionError.invalidCheckpoint }
                }
                inputIndex += 1
            }
            if restored.tick == tick { break }
            guard !restored.isComplete else { throw MobileSessionError.invalidCheckpoint }
            restored.step()
            _ = restored.drainSoundEvents()
        }
        guard restored.tick == tick, inputIndex == inputs.count, !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
        return (restored, restoredBeforeEndRun)
    }

    private func inputTick(_ input: Input) -> Int {
        switch input {
        case let .assign(tick, _, _), let .endRun(tick), let .fan(tick, _, _, _), let .bonusSkill(tick, _), let .aim(tick, _, _, _), let .machine(tick, _, _), let .chain(tick, _, _), let .releasePointer(tick): tick
        }
    }

    public func releaseTransientResources() {
        trimRewindFrames(&rewindFrames, limit: 0, tick: { $0.tick })
    }
}

public typealias Lemmings3MobileRenderer = (
    _ runtime: Lemmings3Runtime,
    _ highlight: MobileTargetSelection?
) throws -> MobilePixelFrame

/// Draws earlier Hot Seat turns behind the live lemmings.
public typealias Lemmings3MobileGhostRenderer = (
    _ runtime: Lemmings3Runtime,
    _ highlight: MobileTargetSelection?,
    _ ghosts: [MobileReplayGhost<Lemmings3Runtime>]
) throws -> MobilePixelFrame

public final class Lemmings3MobileSession: MobileGameSession {
    var actorPalette: [UInt8] = []
    public var artworkRenderer: ((Lemmings3Runtime, MobileTargetSelection?, [MobileReplayGhost<Lemmings3Runtime>], Bool) throws -> MobilePixelFrame)?
    private var macArtwork = false
    private let macSpriteCache = MobileSequelArtworkCache()
    public var renderScale: Double { macArtwork && artworkRenderer != nil ? 2 : 1 }
    public var availableGraphics: [ClassicGraphicsSource] { artworkRenderer == nil ? [] : [.dosVGA, .macintosh] }
    private func artworkSprite(_ value: MobileSpriteHighlight?) -> MobileSpriteHighlight? {
        guard macArtwork else { return value }
        if let value, value.frame.width == Int(value.rect.width * 2), value.frame.height == Int(value.rect.height * 2) { return value }
        return macSpriteCache.sprite(value, category: .lemmings3Actor, palette: actorPalette)
    }
    public func makeReplayClone() -> (any MobileGameSession)? {
        guard forumRun == nil else { return nil }
        let copy = Lemmings3MobileSession(runtime: initial, engineFingerprint: engineFingerprint,
            levelIdentifier: levelIdentifier, levelIndex: levelIndex, levelFingerprint: levelFingerprint,
            panelFrame: panelFrame, pressedPanelFrame: pressedPanelFrame,
            directionPickerFrames: directionPickerFrames, renderer: renderer,
            ghostRenderer: ghostRenderer, soundBank: soundBank)
        copy.actorPalette = actorPalette
        copy.dioramaImage = dioramaImage
        copy.dioramaAuthoredSurface = dioramaAuthoredSurface
        copy.spriteProvider = spriteProvider
        copy.artworkRenderer = artworkRenderer
        copy.applySettings(spriteFeedback.settings)
        return copy
    }

    private var spriteFeedback = MobileSpriteFeedback<Lemmings3Runtime>()
    public var spriteProvider: ((Lemmings3Runtime, Int) -> MobileSpriteHighlight?)? {
        get { spriteFeedback.provider }
        set { spriteFeedback.provider = newValue }
    }
    public func applySettings(_ settings: ClassicSettings) {
        spriteFeedback.settings = settings
        macArtwork = settings.graphics == .macintosh || settings.graphics == .macintoshMonochrome
    }
    public func spriteHighlight(for actor: Int) -> MobileSpriteHighlight? {
        artworkSprite(spriteFeedback.sprite(in: runtime, id: actor, tick: runtime.tick, ticksPerSecond: ticksPerSecond))
    }
    public var selectionSprite: MobileSpriteHighlight? {
        artworkSprite(spriteFeedback.selection(in: runtime, tick: runtime.tick, ticksPerSecond: ticksPerSecond))
    }
    public var assignmentProgress: Double? { spriteFeedback.progress(at: runtime.tick, ticksPerSecond: ticksPerSecond) }
    public var assignmentSprite: MobileSpriteHighlight? {
        artworkSprite(spriteFeedback.acknowledgement(in: runtime, tick: runtime.tick, ticksPerSecond: ticksPerSecond))
    }

    public var familiarNamesStore: FamiliarNamesStore? = .shared
    private let skillStates = Lemmings3Runtime.Action.allCases.map {
        MobileSkillState(name: $0.rawValue.capitalized, count: 0, isUnlimited: true)
    }
    private struct Input: Codable, Sendable {
        let tick: Int
        let action: String
        let target: Int?
        var direction: String?
        var tool: Int? = nil
    }

    private struct Checkpoint: Codable, Sendable {
        var version = 1
        let initialFingerprint: String
        let tick: Int
        let inputs: [Input]
        var rewindCount: Int? = nil
        var usedRewind: Bool? = nil
        var bonusSkillID: String? = nil
    }

    public var goalPoint: MobilePoint {
        guard let point = initial.configuration.exits.first else { return entrancePoint }
        return .init(x: Double(point.x + 4), y: Double(point.y + 1))
    }

    public let engineIdentifier = "lemmings3"
    public let engineFingerprint: String
    public let levelIdentifier: String
    public let levelIndex: Int
    public let levelFingerprint: String
    public let levelSize: MobileSize
    public let ticksPerSecond = Lemmings3Runtime.ticksPerSecond
    public let panelFrame: MobilePixelFrame?
    public let pressedPanelFrame: MobilePixelFrame?
    public let directionPickerFrames: [MobilePixelFrame]

    public func skillCursorFrame(control: Int) -> MobilePixelFrame? {
        guard (0..<5).contains(control), let panelFrame else { return nil }
        guard let tile = try? panelFrame.cropped(around: .init(x: Double(control * 35) + 17.5, y: 20), width: 35, height: 40) else { return nil }
        return MobileSkillArtwork.chroniclesSkillArt(tile)
    }
    public func skillCursorRemaining(control: Int, target: Int?) -> Int? {
        guard Lemmings3Runtime.Action.allCases.indices.contains(control),
              Lemmings3Runtime.Action.allCases[control] == .use, let target else { return nil }
        return runtime.lemmings.first { $0.id == target && $0.active }?.quantity
    }

    private let initial: Lemmings3Runtime
    private let renderer: Lemmings3MobileRenderer?
    private let ghostRenderer: Lemmings3MobileGhostRenderer?
    public var hotSeatGhosts: HotSeatGhostPlayback?
    private var runtime: Lemmings3Runtime
    private var forumRun: Lemmings3ForumSession?
    public private(set) var forumEvent: Lemmings3ForumEvent?
    public var forumAllowsNuke: Bool { forumRun?.rules.allowsAbort == true }
    public func beginForumAttempt(source: Lemmings3ForumSource, event: Lemmings3ForumEvent) throws {
        guard runtime.tick == 0, event.entry.accepts(source), forumRun == nil else { throw Lemmings3ForumError.wrongSource }
        let run = try Lemmings3ForumSession(source: source, rules: event.entry.rules, eventID: event.leaderboardID)
        forumEvent = event; forumRun = run; runtime = run.game; familiarNamesStore = nil
    }
    private func applyForum(action: String, target: Int?, direction: String? = nil) -> Bool {
        guard forumRun?.apply(.init(tick: runtime.tick, action: action, lemming: target, direction: direction)) == true,
              let native = forumRun?.game else { return false }
        runtime = native
        return true
    }
    public func recordForumFinish(ledger: inout Lemmings3ForumLedger) throws -> Lemmings3ForumLocalAttempt {
        guard let forumRun, let forumEvent else { throw Lemmings3ForumError.wrongEvent }
        return try ledger.record(forumRun, event: forumEvent)
    }
    public let soundBank: Lemmings3SoundBank?
    private var soundCues: [PositionedSoundCue] = []
    private var explosionTimeline = PixelExplosionTimeline()
    public var explosions: [MobileExplosion] {
        explosionTimeline.update(tick: runtime.tick, bursts: PixelExplosion.lemmings3(runtime))
        return explosionTimeline.bursts.map { MobileExplosion($0, at: runtime.tick) }
    }
    private var history = PausedInputHistory<Input>()
    private var inputs: [Input] { history.applied }
    private var rewindFrames: [(tick: Int, runtime: Lemmings3Runtime, inputCount: Int)] = []
    private let onCompletion: ((Lemmings3Runtime) -> Void)?
    private var didNotifyCompletion = false
    public private(set) var rewindCount = 0
    public private(set) var usedRewind = false
    public private(set) var bonusSkillID: String?
    public var initialRuntime: Lemmings3Runtime { initial }
    public var campaignSurvivors: Int { runtime.survivors }
    public var existingLevelSkills: Set<String> {
        Set(initial.configuration.pickups.map(\.tool).filter { $0 != .clock }.map { String(describing: $0) })
            .union(initial.lemmings.compactMap(\.tool).filter { $0 != .clock }.map { String(describing: $0) })
    }
    public var extraSkillChoices: [MobileExtraSkillChoice] {
        guard forumRun == nil, bonusSkillID == nil else { return [] }
        return runtime.lemmings.compactMap { lemming in
            guard runtime.canGrantBonusTool(to: lemming.id), let tool = lemming.tool else { return nil }
            let name = SkillVocabulary.title(String(describing: tool))
            return .init(skillID: String(describing: tool), title: L10n.text("\(name) - Lemming \(lemming.id + 1)"),
                control: Lemmings3Runtime.Action.allCases.firstIndex(of: .use) ?? 3, target: lemming.id)
        }
    }
    @discardableResult public func grantExtraSkill(_ choice: MobileExtraSkillChoice) -> Bool {
        guard extraSkillChoices.contains(choice), let target = choice.target,
              let tool = runtime.lemmings.first(where: { $0.id == target })?.tool,
              runtime.grantBonusTool(to: target) else { return false }
        history.append(.init(tick: runtime.tick, action: "bonusTool", target: target, tool: tool.rawValue))
        bonusSkillID = choice.skillID
        return true
    }
    @discardableResult public func retainExtraSkillUse(_ skillID: String) -> Bool {
        guard forumRun == nil, existingLevelSkills.contains(skillID), bonusSkillID == nil || bonusSkillID == skillID else { return false }
        bonusSkillID = skillID
        return true
    }
    public var assignedSkills: [String: Int] {
        inputs.reduce(into: [:]) { counts, input in
            guard Lemmings3Runtime.Action(rawValue: input.action) != nil else { return }
            counts[input.action, default: 0] += 1
        }
    }

    public init(
        runtime: Lemmings3Runtime,
        engineFingerprint: String,
        levelIdentifier: String,
        levelIndex: Int,
        levelFingerprint: String,
        panelFrame: MobilePixelFrame? = nil,
        pressedPanelFrame: MobilePixelFrame? = nil,
        directionPickerFrames: [MobilePixelFrame] = [],
        renderer: Lemmings3MobileRenderer? = nil,
        ghostRenderer: Lemmings3MobileGhostRenderer? = nil,
        soundBank: Lemmings3SoundBank? = nil,
        onCompletion: ((Lemmings3Runtime) -> Void)? = nil
    ) {
        self.ghostRenderer = ghostRenderer
        let runtime = runtime.withAttemptScoring()
        initial = runtime
        self.runtime = runtime
        self.engineFingerprint = engineFingerprint
        self.levelIdentifier = levelIdentifier
        self.levelIndex = levelIndex
        self.levelFingerprint = levelFingerprint
        self.panelFrame = panelFrame
        self.pressedPanelFrame = pressedPanelFrame
        self.directionPickerFrames = directionPickerFrames
        self.renderer = renderer
        self.soundBank = soundBank
        self.onCompletion = onCompletion
        levelSize = MobileSize(
            width: Double(runtime.configuration.width),
            height: Double(runtime.configuration.height)
        )
    }

    public var entrancePoint: MobilePoint {
        let point = initial.configuration.entrance
        return MobilePoint(x: Double(point.x), y: Double(point.y))
    }

    public var dioramaTerrain: MobileDioramaTerrain? {
        .init(width: runtime.configuration.width, height: runtime.configuration.height,
              solid: runtime.attributes.map { $0 & 0x20 == 0 ? 0 : 1 }, initialSolid: dioramaInitialSolid,
              steel: dioramaSteel, artwork: dioramaArtwork, authoredSurface: dioramaAuthoredSurface)
    }

    var dioramaAuthoredSurface: MobileDioramaAuthoredSurface = .unspecified
    var dioramaImage: SequelIndexedImage?
    private lazy var dioramaArtwork: [UInt8] = dioramaImage.map {
        MobileIndexedTerrainCache.expand($0.pixels, palette: $0.palette)
    } ?? []
    private lazy var dioramaInitialSolid: [UInt8] = initial.attributes.map { $0 & 0x20 == 0 ? 0 : 1 }
    private lazy var dioramaSteel: [UInt8] = initial.configuration.backgroundAttributes.map { $0 & 0x20 == 0 ? 0 : 1 }
    private lazy var dioramaHasWater = initial.attributes.contains { $0 & 0x0800 != 0 }
        || initial.configuration.backgroundAttributes.contains { $0 & 0x0800 != 0 }

    public var dioramaDynamics: MobileDioramaDynamics { .chronicles(runtime) }
    public var dioramaHazardContacts: [LemmingHazardContact] { runtime.hazardContacts ?? [] }
    public var dioramaTerrainContacts: [LemmingTerrainContact] { runtime.terrainContacts ?? [] }
    public var dioramaGadgetCues: [LemmingGadgetCue] { runtime.gadgetCues ?? [] }

    public var dioramaUndersideClearance: Int {
        let canHang = initial.configuration.pickups.contains { $0.tool == .shimmy }
            || initial.lemmings.contains { $0.tool == .shimmy || $0.mobilityTool == .shimmy }
        return canHang ? 12 : 0
    }

    public var dioramaActors: [MobileDioramaActor] {
        let blockerContacts = MobileDioramaBlocker.byActor(runtime.blockerContacts, at: runtime.tick)
        let canopies = MobileDioramaCanopy.byActor(runtime.canopyCues)
        return runtime.lemmings.filter(\.active).map {
            .init(id: $0.id, foot: .init(x: Double($0.x), y: Double($0.y)),
                  direction: $0.direction, action: $0.state.rawValue, animationFrame: $0.age, fallDistance: $0.fall,
                  isVisible: $0.state != .trapped,
                  chroniclesTool: .sample($0, tick: runtime.tick, motion: runtime.toolMotions[$0.id]),
                  traversal: .chronicles($0, in: runtime), jump: .chronicles($0, in: runtime), blocker: blockerContacts[$0.id],
                  canopy: .init(kind: .chronicles, action: $0.state.rawValue, frame: $0.age, x: $0.x, y: $0.y, cue: canopies[$0.id]))
        }
    }

    public var dioramaProps: [MobileDioramaProp] {
        let config = runtime.configuration
        let hatches: [MobileDioramaProp] = ([config.entrance] + config.additionalEntrances).map {
            .init(.hatch, x: $0.x - 12, y: $0.y - 16, width: 24, height: 16,
                  hatchOpening: max(0, config.releaseDelay - 6)..<max(0, config.releaseDelay))
        }
        let exits: [MobileDioramaProp] = config.exits.map {
            .init(.exit, x: $0.x - 8, y: $0.y - 23, width: 24, height: 24,
                  contact: .init(x: Double($0.x), y: Double($0.y + 1), width: 8, height: 2))
        }
        let traps: [MobileDioramaProp] = config.traps.compactMap { trap in
            guard let minX = trap.cells.lazy.map(\.x).min(), let maxX = trap.cells.lazy.map(\.x).max(),
                  let minY = trap.cells.lazy.map(\.y).min(), let maxY = trap.cells.lazy.map(\.y).max() else { return nil }
            return .init(.trap, x: minX, y: minY, width: maxX - minX + 8, height: maxY - minY + 2,
                         motion: .trap(.chronicles(trap, in: runtime)))
        }
        return hatches + exits + traps + runtime.pickups.filter { $0.quantity > 0 }.map {
            .init(.pickup, x: $0.x, y: $0.y, width: 8, height: 8)
        }
    }

    public func dioramaProps(in area: MobileRect) -> [MobileDioramaProp] {
        guard dioramaHasWater else { return dioramaProps }
        return dioramaProps + MobileDioramaWater.chronicles(runtime.attributes,
            width: runtime.configuration.width, height: runtime.configuration.height, in: area)
    }

    public var spriteActorIDs: [Int] { runtime.lemmings.compactMap { $0.active ? $0.id : nil } }
    public var activeLemmingCount: Int { runtime.lemmings.reduce(0) { $0 + ($1.active ? 1 : 0) } }
    public var minimapActorPoints: [MobilePoint] {
        runtime.lemmings.compactMap { lemming in
            guard lemming.active else { return nil }
            return .init(x: Double(lemming.x), y: Double(lemming.y))
        }
    }
    public var assignedSkillCount: Int { assignedSkills.values.reduce(0, +) }
    /// Extras start on the map and are not included in the entrance's released count.
    public var lostLemmingCount: Int { runtime.lost }
    public var supportsRewind: Bool { forumRun == nil }

    public var isSimulationComplete: Bool { runtime.isComplete || (forumRun != nil && runtime.tick >= Lemmings3ForumSession.tickLimit) }

    public var maximumHUDSeconds: Int? { initial.configuration.timeLimit + initial.pickups.filter { $0.tool == .clock }.reduce(0) { $0 + 60 * $1.quantity } }

    public var snapshot: MobileGameSnapshot {
        let stocks = forumRun.map { run in Lemmings3Runtime.Action.allCases.map { action in
            let count = run.actionBudget(action)
            return MobileSkillState(name: action.rawValue.capitalized, count: count ?? 0, isUnlimited: count == nil)
        }} ?? skillStates
        return MobileGameSnapshot(
            tick: runtime.tick,
            released: runtime.released,
            total: runtime.configuration.total,
            saved: runtime.saved,
            required: forumRun?.rules.minimumSaved ?? 1,
            remainingSeconds: runtime.remainingSeconds,
            releaseRate: nil,
            isComplete: isSimulationComplete,
            didWin: forumRun?.didWin ?? (runtime.isComplete && runtime.saved > 0),
            isEndingRun: false,
            skills: stocks,
            attemptScore: forumRun == nil ? runtime.attemptScore : nil
        )
    }

    public func tick() {
        resumeFromCurrentTick()
        advanceSimulation()
    }

    private func advanceSimulation() {
        let before = Lemmings3SoundCue.Snapshot(runtime)
        if forumRun != nil {
            forumRun?.step()
            if let native = forumRun?.game { runtime = native }
            soundCues += Lemmings3SoundCue.positionedCues(before: before, after: .init(runtime))
            explosionTimeline.update(tick: runtime.tick, bursts: PixelExplosion.lemmings3(runtime))
            return
        }
        runtime.step()
        soundCues += Lemmings3SoundCue.positionedCues(before: before, after: .init(runtime))
        explosionTimeline.update(tick: runtime.tick, bursts: PixelExplosion.lemmings3(runtime))
        if runtime.isComplete, !didNotifyCompletion {
            didNotifyCompletion = true
            onCompletion?(runtime)
        }
        if runtime.tick % max(1, Int(ticksPerSecond * 2)) == 0 {
            rewindFrames.append((runtime.tick, runtime, inputs.count))
            trimRewindFrames(&rewindFrames, limit: rewindFrameLimit(bytesPerFrame: runtime.rewindStorageBytes), tick: { $0.tick })
        }
    }

    public func targetWallDirection(for target: Int) -> Int? {
        guard let lemming = runtime.lemmings.first(where: { $0.id == target }) else { return nil }
        return LemmingApproachTargeting.wallDirection(x: lemming.x, footY: lemming.y, isSolid: runtime.isSolid)
    }

    public func targetPreference(for control: Int, settings: ClassicSettings) -> MobileTargetPreference {
        guard Lemmings3Runtime.Action.allCases.indices.contains(control) else { return .assignable }
        switch Lemmings3Runtime.Action.allCases[control] {
        case .use: return .toolUser
        case .drop: return .toolHolder
        default: return .assignable
        }
    }

    public func targetCandidates(for control: Int) -> [MobileTargetCandidate] {
        guard Lemmings3Runtime.Action.allCases.indices.contains(control) else { return [] }
        let action = Lemmings3Runtime.Action.allCases[control]
        return runtime.lemmings.filter(\.active).map { lemming in
            let accepted: Bool
            if action == .use {
                accepted = Lemmings3Runtime.Direction.allCases.contains { direction in
                    runtime.canUseTool(lemming, direction: direction)
                }
            } else {
                accepted = runtime.canAssign(action, to: lemming)
            }
            return MobileTargetCandidate(
                id: lemming.id,
                point: MobilePoint(x: Double(lemming.x), y: Double(lemming.y - 8)),
                direction: lemming.direction,
                assignment: (accepted && (forumRun?.permittedAction(action, to: lemming.id) ?? true)) ? .eligible : .unavailable,
                isBuilding: lemming.state == .building,
                isBlocking: lemming.state == .blocking,
                isPerformingSkill: lemming.hasSkillTargetPriority,
                isBombBlocker: action == .use && lemming.state == .blocking
                    && (lemming.tool == .bomb || lemming.tool == .grenade),
                hasTool: lemming.tool != nil,
                pointerBounds: MobileRect(x: -9, y: -12, width: 18, height: 24)
            )
        }
    }

    public func assignmentRejection(control: Int, to target: Int) -> String? {
        guard Lemmings3Runtime.Action.allCases.indices.contains(control),
              let lemming = runtime.lemmings.first(where: { $0.id == target && $0.active }) else { return nil }
        let action = Lemmings3Runtime.Action.allCases[control]
        if let forumRun, !forumRun.permittedAction(action, to: target) { return L10n.text("Daily challenge action limit") }
        if action == .use {
            guard !Lemmings3Runtime.Direction.allCases.contains(where: {
                runtime.canUseTool(lemming, direction: $0)
            }) else { return nil }
        } else {
            guard !runtime.canAssign(action, to: lemming) else { return nil }
        }
        return SkillRejectionFeedback.lemmings3(action, lemming: lemming,
            onSolidGround: runtime.isSolid(lemming.x, lemming.y),
            direction: lemming.direction > 0 ? .right : .left, levelEnded: runtime.isComplete)
    }

    public func toolUseRejection(to target: Int, direction: Lemmings3Runtime.Direction) -> String? {
        if let forumRun, !forumRun.permittedAction(.use, to: target, direction: direction) { return L10n.text("Daily challenge action limit or unavailable direction") }
        guard let lemming = runtime.lemmings.first(where: { $0.id == target && $0.active }),
              !runtime.canUseTool(lemming, direction: direction) else { return nil }
        return SkillRejectionFeedback.lemmings3(.use, lemming: lemming,
            onSolidGround: runtime.isSolid(lemming.x, lemming.y), direction: direction,
            levelEnded: runtime.isComplete)
    }

    @discardableResult
    public func assign(control: Int, to target: Int) -> Bool {
        guard Lemmings3Runtime.Action.allCases.indices.contains(control) else { return false }
        let action = Lemmings3Runtime.Action.allCases[control]
        let lemming = runtime.lemmings.first { $0.id == target }
        let before = Lemmings3SoundCue.Snapshot(runtime)
        if forumRun != nil {
            let direction = action == .use ? lemming.map { ($0.direction > 0 ? Lemmings3Runtime.Direction.right : .left).rawValue } : nil
            guard applyForum(action: action.rawValue, target: target, direction: direction) else { return false }
        } else { guard runtime.assign(action, to: target) else { return false } }
        spriteFeedback.assigned(to: target, tick: runtime.tick)
        if let lemming {
            soundCues.append(.init(action == .use && lemming.tool == .bomb ? .ohNo : .assignSkill,
                at: .init(x: Double(lemming.x), y: Double(lemming.y))))
        }
        soundCues += Lemmings3SoundCue.positionedCues(before: before, after: .init(runtime))
        // A tool use follows the facing direction. Recording it keeps the shared action format exact.
        let facing = action == .use ? lemming.map { ($0.direction > 0 ? Lemmings3Runtime.Direction.right : .left).rawValue } : nil
        history.append(Input(tick: runtime.tick, action: action.rawValue, target: target, direction: facing,
            tool: action == .use ? lemming?.tool?.rawValue : nil))
        return true
    }

    /**
     * Uses the selected tool in a requested direction and records it for replay.
     */
    @discardableResult
    public func useTool(direction: Lemmings3Runtime.Direction, to target: Int) -> Bool {
        guard !runtime.isComplete else { return false }
        let lemming = runtime.lemmings.first { $0.id == target }
        let before = Lemmings3SoundCue.Snapshot(runtime)
        if forumRun != nil {
            guard applyForum(action: "use", target: target, direction: direction.rawValue) else { return false }
        } else { guard runtime.useTool(to: target, direction: direction) else { return false } }
        spriteFeedback.assigned(to: target, tick: runtime.tick)
        if let lemming {
            soundCues.append(.init(lemming.tool == .bomb ? .ohNo : .assignSkill,
                at: .init(x: Double(lemming.x), y: Double(lemming.y))))
        }
        soundCues += Lemmings3SoundCue.positionedCues(before: before, after: .init(runtime))
        history.append(Input(tick: runtime.tick, action: Lemmings3Runtime.Action.use.rawValue,
                            target: target, direction: direction.rawValue, tool: lemming?.tool?.rawValue))
        return true
    }

    public func drainSoundCues() -> [PositionedSoundCue] {
        defer { soundCues.removeAll(keepingCapacity: true) }
        return soundCues
    }

    public func adjustReleaseRate(by delta: Int) -> Bool { false }

    @discardableResult
    public func beginEndRun() -> Bool {
        guard !runtime.isComplete else { return false }
        let before = Lemmings3SoundCue.Snapshot(runtime)
        if forumRun != nil {
            guard applyForum(action: "abort", target: nil) else { return false }
        } else { runtime.abort() }
        history.append(Input(tick: runtime.tick, action: "abort", target: nil))
        soundCues += Lemmings3SoundCue.positionedCues(before: before, after: .init(runtime))
        return true
    }

    public func undoEndRun() -> Bool { false }

    public func render(highlight: MobileTargetSelection?) throws -> MobilePixelFrame {
        spriteFeedback.selected = highlight?.id
        if let artworkRenderer {
            let ghosts = hotSeatGhosts?.states(at: runtime.tick) { state -> Lemmings3Runtime? in
                if case let .lemmings3(ghost) = state { return ghost }; return nil
            } ?? []
            return try artworkRenderer(runtime, highlight, ghosts, macArtwork)
        }
        guard let renderer else { throw MobileSessionError.frameUnavailable }
        if let ghostRenderer, hotSeatGhosts != nil {
            let ghosts = hotSeatGhosts!.states(at: runtime.tick) { state -> Lemmings3Runtime? in
                if case let .lemmings3(ghost) = state { return ghost }
                return nil
            }
            if !ghosts.isEmpty { return try ghostRenderer(runtime, highlight, ghosts) }
        }
        return try renderer(runtime, highlight)
    }

    public var actionReplayInitial: ActionReplayState? { forumRun == nil ? .lemmings3(initial) : nil }

    public var lemmingInspection: LemmingInspection? {
        guard forumRun == nil else { return nil }
        let commands = inputs.map {
            LeaderboardActionReplay.Command(tick: $0.tick, action: $0.action, lemming: $0.target, skill: $0.tool, direction: $0.direction)
        }
        return try? LemmingInspection(initial: .lemmings3(initial), current: .lemmings3(runtime), commands: commands, familiarNames: familiarNamesStore)
    }

    public func actionCapture() -> MobileActionCapture? {
        // Runs saved before tool directions were recorded cannot be expressed exactly.
        guard forumRun == nil, inputs.allSatisfy({ $0.action != Lemmings3Runtime.Action.use.rawValue || $0.direction != nil }) else { return nil }
        let commands = inputs.map {
            LeaderboardActionReplay.Command(tick: $0.tick, action: $0.action, lemming: $0.target, skill: $0.tool, direction: $0.direction)
        }
        return .init(initial: .lemmings3(initial), final: .lemmings3(runtime), commands: commands)
    }

    public func checkpointPayload() throws -> Data {
        try prepareCheckpointPayload().encode()
    }

    public func prepareCheckpointPayload() throws -> MobileCheckpointPayload {
        guard !isSimulationComplete else { throw MobileSessionError.invalidCheckpoint }
        if let forumRun { return MobileCheckpointPayload(forumRun.checkpoint) }
        return MobileCheckpointPayload(Checkpoint(
            initialFingerprint: levelFingerprint,
            tick: runtime.tick,
            inputs: inputs,
            rewindCount: rewindCount,
            usedRewind: usedRewind,
            bonusSkillID: bonusSkillID
        ))
    }

    public func restoreCheckpointPayload(_ data: Data) throws {
        if let attempt = forumRun {
            let checkpoint = try JSONDecoder().decode(Lemmings3ForumCheckpoint.self, from: data)
            let restored = try Lemmings3ForumSession.restoring(checkpoint, source: attempt.source, rules: attempt.rules, eventID: attempt.eventID)
            guard !restored.game.isComplete, restored.game.tick < Lemmings3ForumSession.tickLimit else { throw MobileSessionError.invalidCheckpoint }
            forumRun = restored; runtime = restored.game
            rewindFrames.removeAll(); soundCues.removeAll(); explosionTimeline.reset(); spriteFeedback.reset()
            history = PausedInputHistory(checkpoint.inputs.map { .init(tick: $0.tick, action: $0.action, target: $0.lemming, direction: $0.direction) })
            return
        }
        let checkpoint = try JSONDecoder().decode(Checkpoint.self, from: data)
        guard checkpoint.version == 1 else { throw MobileCheckpointError.version }
        guard checkpoint.initialFingerprint == levelFingerprint else { throw MobileSessionError.changedLevel }
        let restored = try replay(inputs: checkpoint.inputs, through: checkpoint.tick)
        runtime = restored
        rewindFrames.removeAll()
        soundCues.removeAll(keepingCapacity: true)
        explosionTimeline.reset()
        spriteFeedback.reset()
        history = PausedInputHistory(checkpoint.inputs)
        didNotifyCompletion = false
        rewindCount = checkpoint.rewindCount ?? 0
        usedRewind = checkpoint.usedRewind ?? false
        bonusSkillID = checkpoint.bonusSkillID
    }

    @discardableResult
    public func rewind(seconds: Double) -> Bool {
        guard forumRun == nil, seconds.isFinite, seconds >= 0 else { return false }
        let distance = Int(min(Double(runtime.tick), (seconds * ticksPerSecond).rounded()))
        guard distance > 0 else { return false }
        soundCues.removeAll(keepingCapacity: true)
        return move(to: runtime.tick - distance)
    }

    @discardableResult
    public func stepBackward() -> Bool {
        guard forumRun == nil else { return false }
        soundCues.removeAll(keepingCapacity: true)
        return move(to: runtime.tick - 1)
    }

    @discardableResult
    public func stepForward() -> Bool {
        guard !runtime.isComplete else { return false }
        let next = runtime.tick + 1
        let commands = history.commands(at: next, inputTick: { $0.tick })
        guard !commands.isEmpty else { advanceSimulation(); return true }
        guard let restored = try? replay(inputs: commands, through: next, base: runtime) else { return false }
        runtime = restored
        history.didReplay(commands)
        return true
    }

    public func resumeFromCurrentTick() { history.discardFuture() }

    public func prepareSeek(to tick: Int, backwardSteps: Int) -> MobileSeekOperation? {
        guard forumRun == nil, tick >= 0, tick < runtime.tick else { return nil }
        let retainedInputs = retainedReplayInputs(inputs, through: tick, inputTick: { $0.tick })
        let frame = rewindFrames.last { $0.tick <= tick && $0.inputCount <= retainedInputs.count }
        var restored = frame?.runtime ?? initial
        var inputIndex = frame?.inputCount ?? 0
        let originalTick = snapshot.tick
        return MobileSeekOperation { [weak self] deadline in
            guard let self, self.snapshot.tick == originalTick else { throw CancellationError() }
        while restored.tick <= tick {
            while inputIndex < retainedInputs.count, retainedInputs[inputIndex].tick == restored.tick {
                let input = retainedInputs[inputIndex]
                if input.action == "abort" {
                    restored.abort()
                } else if input.action == "bonusTool", let target = input.target,
                          restored.lemmings.first(where: { $0.id == target })?.tool?.rawValue == input.tool,
                          restored.grantBonusTool(to: target) {
                    // The extra charge belongs to this point in the attempt.
                } else if input.action == Lemmings3Runtime.Action.use.rawValue,
                          let target = input.target,
                          let rawDirection = input.direction,
                          let direction = Lemmings3Runtime.Direction(rawValue: rawDirection) {
                    _ = restored.useTool(to: target, direction: direction)
                } else if let action = Lemmings3Runtime.Action(rawValue: input.action),
                          let target = input.target,
                          restored.assign(action, to: target) {
                    // The input is now part of the reconstructed timeline.
                } else {
                    throw MobileSessionError.invalidCheckpoint
                }
                inputIndex += 1
            }
            if restored.tick == tick { break }
            guard !restored.isComplete else { throw MobileSessionError.invalidCheckpoint }
            restored.step()
            if ProcessInfo.processInfo.systemUptime >= deadline { return false }
        }
        guard restored.tick == tick, inputIndex == retainedInputs.count, !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
            self.runtime = restored
            self.rewindFrames.removeAll { $0.tick > tick }
            self.history.rewind(to: retainedInputs)
            self.explosionTimeline.reset()
            self.spriteFeedback.reset()
            self.didNotifyCompletion = false
            self.usedRewind = true
            self.rewindCount += max(1, backwardSteps)
            return true
        }
    }

    private func move(to tick: Int) -> Bool {
        guard tick >= 0, tick < runtime.tick else { return false }
        do {
            let retainedInputs = inputs.filter { $0.tick <= tick }
            let frame = rewindFrames.last { $0.tick <= tick && $0.inputCount <= retainedInputs.count }
            let restored = try replay(inputs: retainedInputs, through: tick, base: frame?.runtime,
                inputIndex: frame?.inputCount ?? 0)
            runtime = restored
            rewindFrames.removeAll { $0.tick > tick }
            history.rewind(to: retainedInputs)
            explosionTimeline.reset()
            spriteFeedback.reset()
            didNotifyCompletion = false
            usedRewind = true
            rewindCount += 1
            return true
        } catch {
            return false
        }
    }

    private func replay(inputs: [Input], through tick: Int, base: Lemmings3Runtime? = nil,
                        inputIndex startIndex: Int = 0) throws -> Lemmings3Runtime {
        var restored = base ?? initial
        var inputIndex = startIndex
        while restored.tick <= tick {
            try Task.checkCancellation()
            while inputIndex < inputs.count, inputs[inputIndex].tick == restored.tick {
                let input = inputs[inputIndex]
                if input.action == "abort" {
                    restored.abort()
                } else if input.action == "bonusTool", let target = input.target,
                          restored.lemmings.first(where: { $0.id == target })?.tool?.rawValue == input.tool,
                          restored.grantBonusTool(to: target) {
                    // The extra charge belongs to this point in the attempt.
                } else if input.action == Lemmings3Runtime.Action.use.rawValue,
                          let target = input.target,
                          let rawDirection = input.direction,
                          let direction = Lemmings3Runtime.Direction(rawValue: rawDirection) {
                    _ = restored.useTool(to: target, direction: direction)
                } else if let action = Lemmings3Runtime.Action(rawValue: input.action),
                          let target = input.target,
                          restored.assign(action, to: target) {
                    // The input is now part of the reconstructed timeline.
                } else {
                    throw MobileSessionError.invalidCheckpoint
                }
                inputIndex += 1
            }
            if restored.tick == tick { break }
            guard !restored.isComplete else { throw MobileSessionError.invalidCheckpoint }
            restored.step()
        }
        guard restored.tick == tick, inputIndex == inputs.count, !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
        return restored
    }

    public func releaseTransientResources() {
        trimRewindFrames(&rewindFrames, limit: 0, tick: { $0.tick })
    }
}

public typealias NeoLemmixMobileRenderer = (
    _ simulation: NeoLemmixSimulation,
    _ highlight: MobileTargetSelection?
) throws -> MobilePixelFrame

/**
 * Adapts the supported NeoLemmix simulation to the shared mobile session contract.
 */
public final class NeoLemmixMobileSession: MobileGameSession {
    public var lesson: NeoLemmixLesson?
    public var skillCursorFrames: [MobilePixelFrame?] = []
    public func skillCursorFrame(control: Int) -> MobilePixelFrame? {
        skillCursorFrames.indices.contains(control) ? skillCursorFrames[control] : nil
    }
    public func makeReplayClone() -> (any MobileGameSession)? {
        guard forumRun == nil else { return nil }
        let copy = NeoLemmixMobileSession(simulation: initial, controls: controls, engineFingerprint: engineFingerprint,
            levelIdentifier: levelIdentifier, levelIndex: levelIndex, levelFingerprint: levelFingerprint,
            renderer: renderer, ghostRenderer: ghostRenderer, gadgetSounds: gadgetSounds, soundDirectory: soundDirectory)
        copy.spriteProvider = spriteProvider
        copy.skillCursorFrames = skillCursorFrames
        copy.artworkProvider = artworkProvider
        copy.dioramaArtwork = dioramaArtwork
        copy.dioramaHighResolutionArtwork = dioramaHighResolutionArtwork
        copy.dioramaSpatialTerrainDetails = dioramaSpatialTerrainDetails
        copy.dioramaAuthoredSurface = dioramaAuthoredSurface
        copy.applySettings(spriteFeedback.settings)
        return copy
    }

    private var spriteFeedback = MobileSpriteFeedback<NeoLemmixSimulation>()
    public struct Presentation {
        public typealias Render = (NeoLemmixSimulation, MobileTargetSelection?, [MobileReplayGhost<NeoLemmixSimulation>]) throws -> MobilePixelFrame
        public typealias Sprite = (NeoLemmixSimulation, Int) -> MobileSpriteHighlight?
        let render: Render
        let sprite: Sprite

        public init(render: @escaping Render, sprite: @escaping Sprite) {
            self.render = render
            self.sprite = sprite
        }
    }

    public var artworkProvider: ((NeoLemmixArtwork, Bool) -> Presentation)?
    private var presentation: Presentation?
    public var renderScale: Double {
        presentation == nil ? 1 : Double(spriteFeedback.settings.neoLemmixArtwork.pixelScale)
    }
    public var spriteProvider: Presentation.Sprite? {
        didSet { spriteFeedback.provider = presentation?.sprite ?? spriteProvider }
    }
    public func applySettings(_ settings: ClassicSettings) {
        let previous = spriteFeedback.settings
        if let artworkProvider, presentation == nil || previous.neoLemmixArtwork != settings.neoLemmixArtwork
            || previous.showClassicSkillBackpacks != settings.showClassicSkillBackpacks {
            presentation = artworkProvider(settings.neoLemmixArtwork, settings.showClassicSkillBackpacks)
            spriteFeedback.provider = presentation?.sprite ?? spriteProvider
        }
        spriteFeedback.settings = settings
    }
    public func spriteHighlight(for actor: Int) -> MobileSpriteHighlight? {
        spriteFeedback.sprite(in: simulation, id: actor, tick: simulation.tickCount, ticksPerSecond: ticksPerSecond)
    }
    public var selectionSprite: MobileSpriteHighlight? {
        spriteFeedback.selection(in: simulation, tick: simulation.tickCount, ticksPerSecond: ticksPerSecond)
    }
    public var assignmentProgress: Double? { spriteFeedback.progress(at: simulation.tickCount, ticksPerSecond: ticksPerSecond) }
    public var assignmentSprite: MobileSpriteHighlight? {
        spriteFeedback.acknowledgement(in: simulation, tick: simulation.tickCount, ticksPerSecond: ticksPerSecond)
    }

    private enum Input: Codable, Sendable {
        case assign(tick: Int, skill: NeoLemmixSkill, target: Int)
        case spawnInterval(tick: Int, value: Int)
        case nuke(tick: Int)
        case bonusSkill(tick: Int, skill: NeoLemmixSkill)
    }

    private struct Checkpoint: Codable, Sendable {
        var version = 1
        let levelFingerprint: String
        let simulation: NeoLemmixSimulation
        let simulationBeforeNuke: NeoLemmixSimulation?
        let requestedSpawnInterval: Int?
        var inputs: [Input]? = nil
        var historyBase: NeoLemmixSimulation? = nil
        var historyBaseBeforeNuke: NeoLemmixSimulation? = nil
        var historyBaseRequestedInterval: Int? = nil
        var rewindCount: Int? = nil
        var usedRewind: Bool? = nil
        var nukeCount: Int? = nil
        var undoCount: Int? = nil
        var bonusSkillID: String? = nil
    }

    public var entrancePoint: MobilePoint {
        guard let point = initial.configuration.entrances.first?.position else { return .init(x: 160, y: 80) }
        return .init(x: Double(point.x), y: Double(point.y))
    }
    public var goalPoint: MobilePoint {
        guard let zone = initial.configuration.zones.first(where: { $0.effect == .exit || $0.effect == .lockedExit }) else { return entrancePoint }
        return .init(x: Double(zone.bounds.x + zone.bounds.width / 2), y: Double(zone.bounds.y + zone.bounds.height / 2))
    }

    public var dioramaArtwork: [UInt8] = []
    public var dioramaHighResolutionArtwork: [UInt8] = []
    public var dioramaSpatialTerrainDetails: [UInt8] = []
    public var dioramaAuthoredSurface: MobileDioramaAuthoredSurface = .unspecified

    public static func dioramaSurface(for level: NxlvLevel) -> MobileDioramaAuthoredSurface {
        guard !level.terrainPieces.isEmpty, level.terrainGroups.isEmpty else { return .unspecified }
        let styles = Set(level.terrainPieces.map { ($0.style ?? level.themeStyle).lowercased() })
        if styles.isSubset(of: ["orig_dirt", "ohno_rock"]) { return .bedrock }
        if styles.isSubset(of: ["orig_pillar", "ohno_brick", "orig_marble"]) { return .masonry }
        return .unspecified
    }
    public var dioramaHazardContacts: [LemmingHazardContact] { simulation.hazardContacts ?? [] }
    public var dioramaTerrainContacts: [LemmingTerrainContact] { simulation.terrainContacts ?? [] }
    public var dioramaWarpCues: [LemmingWarpCue] { simulation.warpCues ?? [] }
    public var dioramaGadgetCues: [LemmingGadgetCue] { simulation.gadgetCues ?? [] }
    public var dioramaDynamics: MobileDioramaDynamics { .neo(simulation) }

    public var dioramaUndersideClearance: Int {
        controls.contains(.shimmier) ? 12 : 0
    }

    public var dioramaTerrain: MobileDioramaTerrain? {
        .init(width: simulation.terrain.width, height: simulation.terrain.height,
              solid: simulation.terrain.solidMask, initialSolid: initial.terrain.solidMask,
              steel: simulation.terrain.steelMask, artwork: dioramaArtwork,
              highResolutionArtwork: dioramaHighResolutionArtwork, authoredSurface: dioramaAuthoredSurface,
              spatialTerrainDetails: dioramaSpatialTerrainDetails, stonerOwners: simulation.terrain.stonerOwnerMask)
    }

    public var dioramaActors: [MobileDioramaActor] {
        let lasers = Dictionary(MobileDioramaLaser.neo(simulation).map { ($0.lemmingID, $0) },
                                uniquingKeysWith: { _, last in last })
        let blockerContacts = MobileDioramaBlocker.byActor(simulation.blockerContacts, at: simulation.tickCount)
        let canopies = MobileDioramaCanopy.byActor(simulation.canopyCues)
        let tick = simulation.tickCount
        let identity = Dictionary((simulation.identityCues ?? []).lazy.filter { $0.isVisible(at: tick) }
            .map { ($0.actorID, $0) }, uniquingKeysWith: { _, latest in latest })
        return simulation.lemmings.filter(\.isActive).map {
            let action = $0.portalWarpFrame == nil ? $0.action.rawValue : "teleporting"
            return .init(id: $0.id, foot: .init(x: Double($0.position.x), y: Double($0.position.y)),
                  direction: $0.direction.rawValue, action: action,
                  animationFrame: $0.portalWarpFrame ?? $0.animationFrame, fallDistance: $0.fallDistance,
                  isVisible: $0.action != .teleporting, skill: .neo($0, laser: lasers[$0.id]),
                  flight: .neo($0, in: simulation),
                  warp: .portal($0), disarming: .init($0), traversal: .neo($0, in: simulation.terrain),
                  charge: .neo($0, in: simulation), jump: .neo($0, in: simulation.terrain), blocker: blockerContacts[$0.id],
                  isNeutral: $0.traits.contains(.neutral),
                  canopy: .init(kind: .neo, action: action, frame: $0.animationFrame, x: $0.position.x, y: $0.position.y,
                                cue: canopies[$0.id]), isZombie: $0.traits.contains(.zombie), identityCue: identity[$0.id],
                  passivePackColours: NeoLemmixSpritePixels.packColours(action: $0.action, traits: $0.traits))
        }
    }

    public var dioramaProps: [MobileDioramaProp] {
        let config = simulation.configuration
        let open = config.entranceOpenTick
        let swing = min(6, config.firstSpawnDelay, Int.max - open)
        let hatches: [MobileDioramaProp] = config.entrances.map {
            .init(.hatch, x: $0.position.x - 12, y: $0.position.y - 16, width: 24, height: 16,
                  hatchOpening: open..<(open + swing))
        }
        let exitLocked = config.zones.contains { $0.effect == .unlockButton && !simulation.disabledZoneIDs.contains($0.id) }
        let remainingAdmissions = simulation.snapshot().remainingZoneLemmingCounts
        let tick = simulation.tickCount
        let trapHits = Set(dioramaGadgetCues.lazy.filter {
            $0.kind == .trapHit && $0.tick == tick
        }.map(\.gadgetID))
        let warpSites = MobileDioramaWarpGadget.neo(in: simulation)
        let utilityContacts = Dictionary(grouping: simulation.utilityCues ?? [], by: \.zoneID)
        return hatches + config.zones.compactMap { zone in
            let kind: MobileDioramaProp.Kind
            let motion: MobileDioramaProp.Motion
            switch zone.effect {
            case .exit, .lockedExit:
                kind = .exit
                motion = zone.effect == .exit && zone.lemmingLimit == nil ? .still : .exitGate(.init(zone,
                    in: simulation, locked: zone.effect == .lockedExit && exitLocked, remaining: remainingAdmissions?[zone.id]))
            case .water: kind = .water; motion = .still
            case .fire: kind = .fire; motion = .still
            case .trap, .oneShotTrap:
                kind = .trap
                motion = .trap(.neo(zone, in: simulation, hitThisTick: trapHits.contains(zone.id)))
            case .unlockButton: kind = .button; motion = .button(.init(zone, in: simulation))
            case .teleporter, .receiver, .portal:
                guard let warp = warpSites[zone.id] else { return nil }
                kind = .teleporter; motion = .warp(warp)
            default:
                guard let utility = MobileDioramaUtility(zone, in: simulation, contacts: utilityContacts[zone.id] ?? []) else { return nil }
                kind = .utility; motion = .utility(utility)
            }
            return .init(kind, x: zone.bounds.x, y: zone.bounds.y,
                         width: zone.bounds.width, height: zone.bounds.height, motion: motion)
        }
    }

    public var spriteActorIDs: [Int] { simulation.lemmings.compactMap { $0.isActive ? $0.id : nil } }
    public var activeLemmingCount: Int { simulation.lemmings.reduce(0) { $0 + ($1.isActive ? 1 : 0) } }
    public var minimapActorPoints: [MobilePoint] {
        simulation.lemmings.compactMap { lemming in
            guard lemming.action != .removed else { return nil }
            return .init(x: Double(lemming.position.x), y: Double(lemming.position.y))
        }
    }
    public var hapticFuseRemainingTicks: Int? {
        simulation.lemmings.lazy.filter(\.isActive).compactMap(\.bomberCountdown).filter { $0 > 0 }.min()
    }
    public var lostLemmingCount: Int { simulation.lostCount }
    public let engineIdentifier = "neolemmix"
    public let engineFingerprint: String
    public let levelIdentifier: String
    public let levelIndex: Int
    public let levelFingerprint: String
    public let levelSize: MobileSize
    public let ticksPerSecond = Double(NeoLemmixRules.ticksPerSecond)
    public let gadgetSounds: [Int: String]
    public let soundDirectory: URL?

    private let initial: NeoLemmixSimulation
    private let controls: [NeoLemmixSkill]
    private let renderer: NeoLemmixMobileRenderer?
    private let ghostRenderer: ((_ simulation: NeoLemmixSimulation, _ highlight: MobileTargetSelection?,
        _ ghosts: [MobileReplayGhost<NeoLemmixSimulation>]) throws -> MobilePixelFrame)?
    public var hotSeatGhosts: HotSeatGhostPlayback?
    private let onCompletion: ((NeoLemmixSimulation) -> Void)?
    private var historyBase: NeoLemmixSimulation
    private var historyBaseBeforeNuke: NeoLemmixSimulation?
    private var historyBaseRequestedInterval: Int?
    private var simulation: NeoLemmixSimulation
    private var forumRun: NeoLemmixForumSession?
    public private(set) var forumEvent: NeoLemmixForumEvent?
    public var forumAllowsNuke: Bool { forumRun?.rules.allowsNuke == true }
    public func beginForumAttempt(source: NeoLemmixForumSource, event: NeoLemmixForumEvent) throws {
        guard simulation.tickCount == 0, event.entry.accepts(source), forumRun == nil else { throw NeoLemmixForumError.wrongSource }
        let run = try NeoLemmixForumSession(source: source, rules: event.entry.rules, eventID: event.leaderboardID)
        forumRun = run; forumEvent = event; simulation = run.game
    }
    private func applyForum(_ command: NeoLemmixCommand) -> Bool {
        guard forumRun?.apply(command) == true, let native = forumRun?.game else { return false }
        simulation = native
        return true
    }
    public func recordForumFinish(ledger: inout NeoLemmixForumLedger) throws -> NeoLemmixForumLocalAttempt {
        guard let forumRun, let forumEvent else { throw NeoLemmixForumError.wrongEvent }
        return try ledger.record(forumRun, event: forumEvent)
    }
    private var simulationBeforeNuke: NeoLemmixSimulation?
    private var requestedSpawnInterval: Int?
    private var history = PausedInputHistory<Input>()
    private var inputs: [Input] { history.applied }
    private var rewindFrames: [(tick: Int, simulation: NeoLemmixSimulation, beforeNuke: NeoLemmixSimulation?, requestedInterval: Int?, inputCount: Int)] = []
    private var soundCues: [PositionedSoundCue] = []
    private var didNotifyCompletion = false
    public private(set) var rewindCount = 0
    public private(set) var usedRewind = false
    public private(set) var nukeCount = 0
    public private(set) var undoCount = 0
    public private(set) var bonusSkillID: String?
    public var actualSpawnInterval: Int { simulation.spawnInterval }
    public var existingLevelSkills: Set<String> {
        Set(initial.configuration.skills.compactMap { skill, supply in
            if case let .finite(count) = supply, count > 0 { return skill.rawValue }
            return nil
        })
    }
    public var extraSkillChoices: [MobileExtraSkillChoice] {
        guard forumRun == nil, bonusSkillID == nil else { return [] }
        return controls.enumerated().compactMap { control, skill in
            simulation.canGrantBonusSkill(skill)
                ? .init(skillID: skill.rawValue, title: SkillVocabulary.title(skill.rawValue), control: control) : nil
        }
    }
    @discardableResult public func grantExtraSkill(_ choice: MobileExtraSkillChoice) -> Bool {
        guard extraSkillChoices.contains(choice), controls.indices.contains(choice.control),
              simulation.grantBonusSkill(controls[choice.control]) else { return false }
        history.append(.bonusSkill(tick: simulation.tickCount, skill: controls[choice.control]))
        bonusSkillID = choice.skillID
        return true
    }
    @discardableResult public func retainExtraSkillUse(_ skillID: String) -> Bool {
        guard forumRun == nil, existingLevelSkills.contains(skillID), bonusSkillID == nil || bonusSkillID == skillID else { return false }
        bonusSkillID = skillID
        return true
    }

    public init(simulation: NeoLemmixSimulation, controls: [NeoLemmixSkill],
                engineFingerprint: String, levelIdentifier: String, levelIndex: Int,
                levelFingerprint: String, renderer: NeoLemmixMobileRenderer? = nil,
                ghostRenderer: ((_ simulation: NeoLemmixSimulation, _ highlight: MobileTargetSelection?,
                    _ ghosts: [MobileReplayGhost<NeoLemmixSimulation>]) throws -> MobilePixelFrame)? = nil,
                gadgetSounds: [Int: String] = [:], soundDirectory: URL? = nil,
                onCompletion: ((NeoLemmixSimulation) -> Void)? = nil) {
        let simulation = simulation.withAttemptScoring()
        initial = simulation
        historyBase = simulation
        historyBaseBeforeNuke = nil
        historyBaseRequestedInterval = nil
        self.simulation = simulation
        self.controls = controls
        self.engineFingerprint = engineFingerprint
        self.levelIdentifier = levelIdentifier
        self.levelIndex = levelIndex
        self.levelFingerprint = levelFingerprint
        self.renderer = renderer
        self.ghostRenderer = ghostRenderer
        self.gadgetSounds = gadgetSounds
        self.soundDirectory = soundDirectory
        self.onCompletion = onCompletion
        levelSize = MobileSize(width: Double(simulation.terrain.width), height: Double(simulation.terrain.height))
    }

    public var isSimulationComplete: Bool { simulation.isComplete || (forumRun.map { simulation.tickCount >= ($0.rules.maxTicks ?? NeoLemmixForumSession.hardTickLimit) } ?? false) }

    public var maximumHUDPopulation: Int {
        let config = initial.configuration
        guard case let .finite(inventory) = config.skills[.cloner] ?? .finite(0) else { return Int.max }
        let pickups = config.zones.filter { $0.effect == .pickupSkill && $0.skill == .cloner }
        let bonus = controls.contains(.cloner) ? 1 : 0
        return pickups.reduce(config.totalLemmings + inventory + bonus) { $0 + ($1.skillCount ?? 0) }
    }

    public var maximumHUDSeconds: Int? { initial.configuration.timeLimitTicks.map { $0 / NeoLemmixRules.ticksPerSecond } }

    public var snapshot: MobileGameSnapshot {
        let state = simulation.snapshot()
        let interval = requestedSpawnInterval ?? state.spawnInterval
        let fixed = simulation.configuration.spawnIntervalLocked
            || simulation.configuration.spawnInterval == NeoLemmixRules.minimumSpawnInterval
        let skillStates = controls.map { skill -> MobileSkillState in
            switch forumRun?.permittedSupply(skill) ?? state.skills[skill] ?? .finite(0) {
            case let .finite(count): MobileSkillState(name: skill.rawValue.capitalized, count: count)
            case .infinite: MobileSkillState(name: skill.rawValue.capitalized, count: 0, isUnlimited: true)
            }
        }
        return MobileGameSnapshot(
            tick: state.tickCount,
            released: state.releasedCount + simulation.configuration.preplacedLemmings.count + simulation.clonedCount,
            total: simulation.totalPopulation,
            saved: state.savedCount,
            required: max(simulation.configuration.requiredToSave, forumRun?.rules.minimumSaved ?? 0),
            remainingSeconds: state.remainingTimeTicks.map { max(0, $0 / NeoLemmixRules.ticksPerSecond) },
            releaseRate: max(1, min(99, (53 - interval) * 2)),
            releaseRateLimit: fixed ? .locked : (interval == NeoLemmixRules.minimumSpawnInterval ? .maximum : nil),
            isComplete: isSimulationComplete,
            didWin: forumRun?.didWin ?? state.didWin,
            isEndingRun: state.isNuking || simulationBeforeNuke != nil,
            skills: skillStates,
            attemptScore: forumRun == nil ? simulation.attemptScore : nil
        )
    }

    public var supportsRewind: Bool { forumRun == nil }
    public var assignedSkillCount: Int {
        inputs.filter { if case .assign = $0 { return true }; return false }.count
    }

    public func tick() {
        resumeFromCurrentTick()
        advanceSimulation()
    }

    private func advanceSimulation() {
        if forumRun != nil {
            forumRun?.step()
            if let native = forumRun?.game { simulation = native }
            appendSoundCues(for: simulation.lastTickEvents)
            requestedSpawnInterval = simulation.spawnInterval
            return
        }
        let events = simulation.tick()
        appendSoundCues(for: events)
        requestedSpawnInterval = simulation.spawnInterval
        if simulation.tickCount % max(1, Int(ticksPerSecond * 2)) == 0 {
            rewindFrames.append((simulation.tickCount, simulation, simulationBeforeNuke, requestedSpawnInterval, inputs.count))
            trimRewindFrames(&rewindFrames, limit: rewindFrameLimit(bytesPerFrame: simulation.rewindStorageBytes * (simulationBeforeNuke == nil ? 1 : 2)), tick: { $0.tick })
        }
        if simulation.isComplete, !didNotifyCompletion {
            didNotifyCompletion = true
            onCompletion?(simulation)
        }
    }

    public func targetWallDirection(for target: Int) -> Int? {
        guard let lemming = simulation.lemmings.first(where: { $0.id == target }) else { return nil }
        return LemmingApproachTargeting.wallDirection(x: lemming.position.x, footY: lemming.position.y) {
            simulation.terrain.isSolid(x: $0, y: $1)
        }
    }

    public func targetPreference(for control: Int, settings: ClassicSettings) -> MobileTargetPreference {
        guard controls.indices.contains(control) else { return .assignable }
        switch controls[control] {
        case .builder where settings.favorBuilders: return .builder
        case .bomber where settings.favorBombBlockers: return .bombBlocker
        default: return .assignable
        }
    }

    public func targetCandidates(for control: Int) -> [MobileTargetCandidate] {
        guard controls.indices.contains(control) else { return [] }
        let skill = controls[control]
        return simulation.lemmings.filter(\.canReceiveSkills).map { lemming in
            var probe = simulation
            let accepted = probe.assign(skill: skill, to: lemming.id).wasAssigned
            return MobileTargetCandidate(
                id: lemming.id,
                point: MobilePoint(x: Double(lemming.position.x), y: Double(lemming.position.y - 5)),
                direction: lemming.direction == .left ? -1 : 1,
                assignment: (accepted && (forumRun?.permitted(skill, to: lemming.id) ?? true)) ? .eligible : .unavailable,
                isBuilding: lemming.action == .building || lemming.action == .platforming,
                isBuilderContinuation: lemming.action == .building || lemming.action == .platforming || lemming.action == .shrugging,
                isBlocking: lemming.action == .blocking,
                isPerformingSkill: lemming.hasSkillTargetPriority,
                isBombBlocker: skill == .bomber && lemming.action == .blocking,
                hasTool: lemming.traits.contains(.climber) || lemming.traits.contains(.floater),
                pointerBounds: MobileRect(x: -8, y: -10, width: 16, height: 20)
            )
        }
    }

    public func assignmentRejection(control: Int, to target: Int) -> String? {
        guard controls.indices.contains(control) else { return nil }
        let skill = controls[control]
        if let forumRun, !forumRun.permitted(skill, to: target) { return L10n.text("Daily challenge skill limit") }
        var probe = simulation
        guard case let .rejected(_, _, reason) = probe.assign(skill: skill, to: target) else { return nil }
        let lemming = simulation.lemmings.first { $0.id == target }
        let action = lemming?.portalWarpFrame == nil ? lemming?.action.rawValue : "teleporting"
        return SkillRejectionFeedback.neoLemmix(reason, skill: skill.rawValue, action: action)
    }

    @discardableResult
    public func assign(control: Int, to target: Int) -> Bool {
        guard controls.indices.contains(control), !simulation.isComplete,
              simulationBeforeNuke == nil else { return false }
        let skill = controls[control]
        // A rejected command replaces the engine's event list but never enters the replay.
        if forumRun != nil {
            guard applyForum(.assign(lemmingID: target, skill: skill)) else { return false }
        } else {
            var candidate = simulation
            guard candidate.assign(skill: skill, to: target).wasAssigned else { return false }
            simulation = candidate
        }
        appendSoundCues(for: simulation.lastTickEvents)
        history.append(.assign(tick: simulation.tickCount, skill: skill, target: target))
        spriteFeedback.assigned(to: target, tick: simulation.tickCount)
        return true
    }

    public func drainSoundCues() -> [PositionedSoundCue] {
        defer { soundCues.removeAll(keepingCapacity: true) }
        return soundCues
    }

    private func appendSoundCues(for events: [NeoLemmixEvent]) {
        soundCues += NeoLemmixSoundCue.positionedCues(
            for: events,
            lemmings: simulation.lemmings,
            entrances: simulation.configuration.entrances,
            zones: simulation.configuration.zones,
            gadgetSounds: gadgetSounds
        )
        if soundCues.count > 256 { soundCues.removeFirst(soundCues.count - 256) }
    }

    public var adjustableSpawnInterval: (current: Int, limits: ClosedRange<Int>)? {
        guard !simulation.isComplete, !simulation.isNuking, simulationBeforeNuke == nil,
              !simulation.configuration.spawnIntervalLocked else { return nil }
        return (requestedSpawnInterval ?? simulation.snapshot().spawnInterval,
                NeoLemmixRules.minimumSpawnInterval...simulation.configuration.spawnInterval)
    }

    @discardableResult
    public func adjustReleaseRate(by delta: Int) -> Bool {
        guard delta != 0, let (current, limits) = adjustableSpawnInterval else { return false }
        let next = min(limits.upperBound, max(limits.lowerBound, current - delta))
        guard next != current else { return false }
        if forumRun != nil { guard applyForum(.setSpawnInterval(next)) else { return false } }
        else { simulation.enqueue(.setSpawnInterval(next)) }
        requestedSpawnInterval = next
        history.append(.spawnInterval(tick: simulation.tickCount, value: next))
        return true
    }

    @discardableResult public func setSpawnInterval(_ value: Int) -> Bool {
        guard !simulation.isComplete, !simulation.isNuking, !simulation.configuration.spawnIntervalLocked,
              (NeoLemmixRules.minimumSpawnInterval...simulation.configuration.spawnInterval).contains(value) else { return false }
        if forumRun != nil { guard applyForum(.setSpawnInterval(value)) else { return false } }
        else { simulation.enqueue(.setSpawnInterval(value)) }
        requestedSpawnInterval = value
        history.append(.spawnInterval(tick: simulation.tickCount, value: value))
        return true
    }

    @discardableResult
    public func beginEndRun() -> Bool {
        guard !simulation.isComplete, !simulation.isNuking, simulationBeforeNuke == nil else { return false }
        if forumRun != nil { guard applyForum(.nuke) else { return false } }
        else { simulationBeforeNuke = simulation; simulation.enqueue(.nuke) }
        history.append(.nuke(tick: simulation.tickCount))
        nukeCount += 1
        return true
    }

    @discardableResult
    public func undoEndRun() -> Bool {
        guard forumRun == nil, let simulationBeforeNuke, !simulation.isComplete else { return false }
        rewindFrames.removeAll()
        soundCues.removeAll(keepingCapacity: true)
        spriteFeedback.reset()
        let restoredRequestedInterval = inputs.reversed().compactMap { input -> Int? in
            if case let .spawnInterval(_, value) = input { return value }
            return nil
        }.first ?? requestedSpawnInterval ?? simulation.snapshot().spawnInterval
        simulation = simulationBeforeNuke
        self.simulationBeforeNuke = nil
        if case .nuke = inputs.last {
            history = PausedInputHistory(Array(inputs.dropLast()))
        } else if historyBaseBeforeNuke != nil {
            historyBase = simulation
            historyBaseBeforeNuke = nil
            history = PausedInputHistory()
            historyBaseRequestedInterval = restoredRequestedInterval
        }
        requestedSpawnInterval = restoredRequestedInterval
        didNotifyCompletion = false
        usedRewind = true
        undoCount += 1
        return true
    }

    public func render(highlight: MobileTargetSelection?) throws -> MobilePixelFrame {
        spriteFeedback.selected = highlight?.id
        guard let renderer else { throw MobileSessionError.frameUnavailable }
        if let ghostRenderer = presentation?.render ?? ghostRenderer, hotSeatGhosts != nil {
            let ghosts = hotSeatGhosts!.states(at: simulation.tickCount) { state -> NeoLemmixSimulation? in
                if case let .neolemmix(ghost) = state { return ghost }
                return nil
            }
            if !ghosts.isEmpty { return try ghostRenderer(simulation, highlight, ghosts) }
        }
        if let presentation { return try presentation.render(simulation, highlight, []) }
        return try renderer(simulation, highlight)
    }

    public var actionReplayInitial: ActionReplayState? {
        forumRun == nil && initial.tickCount == 0 && historyBase.tickCount == 0 ? .neolemmix(initial) : nil
    }

    public var assignedSkills: [String: Int] {
        inputs.reduce(into: [:]) { counts, input in
            if case let .assign(_, skill, _) = input { counts[skill.rawValue, default: 0] += 1 }
        }
    }

    public func actionCapture() -> MobileActionCapture? {
        // Legacy saves with only a mid-level state cannot reconstruct the whole attempt.
        guard forumRun == nil, initial.tickCount == 0, historyBase.tickCount == 0 else { return nil }
        let order = NeoLemmixSkill.allCases.filter { initial.configuration.skills[$0] != nil }
        var interval = initial.spawnInterval
        var requested = interval
        var rateTick = initial.tickCount
        var commands: [LeaderboardActionReplay.Command] = []
        for input in inputs {
            switch input {
            case let .assign(tick, skill, target):
                guard let control = order.firstIndex(of: skill) else { return nil }
                commands.append(.init(tick: tick, action: "assign", lemming: target, skill: control))
            case let .spawnInterval(tick, value):
                // Queued rate changes at one tick all use that tick's actual interval.
                if tick > rateTick { interval = requested }
                commands.append(.init(tick: tick, action: "rate", value: value - interval))
                requested = value; rateTick = tick
            case let .nuke(tick): commands.append(.init(tick: tick, action: "nuke"))
            case let .bonusSkill(tick, skill):
                guard let control = order.firstIndex(of: skill) else { return nil }
                commands.append(.init(tick: tick, action: "bonusSkill", skill: control))
            }
        }
        return .init(initial: .neolemmix(initial), final: .neolemmix(simulation), commands: commands)
    }

    public func checkpointPayload() throws -> Data {
        try prepareCheckpointPayload().encode()
    }

    public func prepareCheckpointPayload() throws -> MobileCheckpointPayload {
        guard !isSimulationComplete else { throw MobileSessionError.invalidCheckpoint }
        if let forumRun { return MobileCheckpointPayload(forumRun.checkpoint) }
        return MobileCheckpointPayload(Checkpoint(
            levelFingerprint: levelFingerprint,
            simulation: simulation,
            simulationBeforeNuke: simulationBeforeNuke,
            requestedSpawnInterval: requestedSpawnInterval,
            inputs: inputs,
            historyBase: historyBase == initial ? nil : historyBase,
            historyBaseBeforeNuke: historyBaseBeforeNuke,
            historyBaseRequestedInterval: historyBaseRequestedInterval,
            rewindCount: rewindCount,
            usedRewind: usedRewind,
            nukeCount: nukeCount,
            undoCount: undoCount,
            bonusSkillID: bonusSkillID
        ))
    }

    public func restoreCheckpointPayload(_ data: Data) throws {
        if let attempt = forumRun {
            let checkpoint = try JSONDecoder().decode(NeoLemmixForumCheckpoint.self, from: data)
            let restored = try NeoLemmixForumSession.restoring(checkpoint, source: attempt.source, rules: attempt.rules, eventID: attempt.eventID)
            guard !restored.game.isComplete, restored.game.tickCount < (restored.rules.maxTicks ?? NeoLemmixForumSession.hardTickLimit) else { throw MobileSessionError.invalidCheckpoint }
            forumRun = restored; simulation = restored.game; requestedSpawnInterval = simulation.spawnInterval
            rewindFrames.removeAll(); soundCues.removeAll(); spriteFeedback.reset()
            history = PausedInputHistory(checkpoint.commands.map {
                switch $0.command {
                case let .assign(id,skill): return .assign(tick: $0.tick, skill: skill, target: id)
                case let .setSpawnInterval(value): return .spawnInterval(tick: $0.tick, value: value)
                case .nuke: return .nuke(tick: $0.tick)
                }
            })
            return
        }
        let checkpoint = try JSONDecoder().decode(Checkpoint.self, from: data)
        guard checkpoint.version == 1 else { throw MobileCheckpointError.version }
        guard checkpoint.levelFingerprint == levelFingerprint else { throw MobileSessionError.changedLevel }
        guard checkpoint.simulation.configuration == initial.configuration,
              !checkpoint.simulation.isComplete else { throw MobileSessionError.invalidCheckpoint }
        if let beforeNuke = checkpoint.simulationBeforeNuke,
           beforeNuke.configuration != initial.configuration || beforeNuke.isComplete {
            throw MobileSessionError.invalidCheckpoint
        }
        if let checkpointInputs = checkpoint.inputs {
            let base = (checkpoint.historyBase ?? initial).withAttemptScoring()
            guard base.configuration == initial.configuration, !base.isComplete else {
                throw MobileSessionError.invalidCheckpoint
            }
            let (restored, restoredBeforeNuke, restoredRequestedInterval) = try replay(
                inputs: checkpointInputs,
                from: base,
                beforeNuke: checkpoint.historyBaseBeforeNuke,
                requestedInterval: checkpoint.historyBaseRequestedInterval,
                through: checkpoint.simulation.tickCount
            )
            guard matchesReplay(restored, saved: checkpoint.simulation),
                  matchesReplay(restoredBeforeNuke, saved: checkpoint.simulationBeforeNuke) else {
                throw MobileSessionError.invalidCheckpoint
            }
            historyBase = base
            historyBaseBeforeNuke = checkpoint.historyBaseBeforeNuke
            historyBaseRequestedInterval = checkpoint.historyBaseRequestedInterval
            simulation = restored
            simulationBeforeNuke = restoredBeforeNuke
            history = PausedInputHistory(checkpointInputs)
            requestedSpawnInterval = checkpoint.requestedSpawnInterval ?? restoredRequestedInterval
        } else {
            // Older checkpoints retained only the current state, so rewind begins here.
            historyBase = checkpoint.simulation
            historyBaseBeforeNuke = checkpoint.simulationBeforeNuke
            historyBaseRequestedInterval = checkpoint.requestedSpawnInterval
            simulation = checkpoint.simulation
            simulationBeforeNuke = checkpoint.simulationBeforeNuke
            history = PausedInputHistory()
            requestedSpawnInterval = checkpoint.requestedSpawnInterval ?? checkpoint.simulation.snapshot().spawnInterval
        }
        didNotifyCompletion = false
        rewindFrames.removeAll()
        soundCues.removeAll(keepingCapacity: true)
        spriteFeedback.reset()
        rewindCount = checkpoint.rewindCount ?? 0
        usedRewind = checkpoint.usedRewind ?? false
        nukeCount = checkpoint.nukeCount ?? (checkpoint.simulationBeforeNuke == nil ? 0 : 1)
        undoCount = checkpoint.undoCount ?? 0
        bonusSkillID = checkpoint.bonusSkillID
    }

    private func matchesReplay(_ replay: NeoLemmixSimulation?, saved: NeoLemmixSimulation?) -> Bool {
        // Legacy inputs can reconstruct a score that the old checkpoint never stored.
        let expected = saved?.attemptScore == nil ? replay?.withoutAttemptScoring() : replay
        if let expected, let saved, expected.matchesReplayState(saved) { return true }
        if expected == nil, saved == nil { return true }
        // Older saves kept the last rejected assignment. Reproduce it and compare every field.
        guard var probe = expected, let saved, saved.lastTickEvents.count == 1,
              case let .assignment(.rejected(target, skill, _)) = saved.lastTickEvents[0],
              controls.contains(skill), !probe.assign(skill: skill, to: target).wasAssigned else { return false }
        return probe.matchesReplayState(saved)
    }

    @discardableResult
    public func rewind(seconds: Double) -> Bool {
        guard forumRun == nil else { return false }
        guard seconds.isFinite, seconds >= 0 else { return false }
        let currentTick = simulation.snapshot().tickCount
        let distance = Int(min(Double(currentTick - historyBase.tickCount), (seconds * ticksPerSecond).rounded()))
        guard distance > 0 else { return false }
        soundCues.removeAll(keepingCapacity: true)
        spriteFeedback.reset()
        return move(to: currentTick - distance)
    }

    @discardableResult
    public func stepBackward() -> Bool {
        guard forumRun == nil else { return false }
        soundCues.removeAll(keepingCapacity: true)
        spriteFeedback.reset()
        return move(to: simulation.snapshot().tickCount - 1)
    }

    @discardableResult
    public func stepForward() -> Bool {
        guard !simulation.isComplete else { return false }
        let next = simulation.tickCount + 1
        let commands = history.commands(at: next, inputTick: inputTick)
        guard !commands.isEmpty else { advanceSimulation(); return true }
        guard let restored = try? replay(inputs: commands, from: simulation, beforeNuke: simulationBeforeNuke,
                                         requestedInterval: requestedSpawnInterval, through: next) else { return false }
        (simulation, simulationBeforeNuke, requestedSpawnInterval) = restored
        history.didReplay(commands)
        return true
    }

    public func resumeFromCurrentTick() { history.discardFuture() }

    public var earliestRewindTick: Int { historyBase.tickCount }

    public func prepareSeek(to tick: Int, backwardSteps: Int) -> MobileSeekOperation? {
        guard forumRun == nil else { return nil }
        guard tick >= historyBase.tickCount, tick < simulation.tickCount else { return nil }
        let retainedInputs = retainedReplayInputs(inputs, through: tick, inputTick: inputTick)
        let frame = rewindFrames.last { $0.tick <= tick && $0.inputCount <= retainedInputs.count }
        var restored = frame?.simulation ?? historyBase
        var restoredBeforeNuke = frame == nil ? historyBaseBeforeNuke : frame!.beforeNuke
        var requestedInterval = frame?.requestedInterval ?? historyBaseRequestedInterval
        var inputIndex = frame?.inputCount ?? 0
        let originalTick = snapshot.tick
        return MobileSeekOperation { [weak self] deadline in
            guard let self, self.snapshot.tick == originalTick else { throw CancellationError() }
        while restored.tickCount <= tick {
            while inputIndex < retainedInputs.count, self.inputTick(retainedInputs[inputIndex]) == restored.tickCount {
                switch retainedInputs[inputIndex] {
                case let .assign(_, skill, target):
                    guard restored.assign(skill: skill, to: target).wasAssigned else {
                        throw MobileSessionError.invalidCheckpoint
                    }
                case let .spawnInterval(_, value):
                    guard !restored.configuration.spawnIntervalLocked else {
                        throw MobileSessionError.invalidCheckpoint
                    }
                    restored.enqueue(.setSpawnInterval(value))
                    requestedInterval = value
                case let .bonusSkill(_, skill):
                    guard restored.grantBonusSkill(skill) else { throw MobileSessionError.invalidCheckpoint }
                case .nuke:
                    guard !restored.isComplete, !restored.isNuking, restoredBeforeNuke == nil else {
                        throw MobileSessionError.invalidCheckpoint
                    }
                    restoredBeforeNuke = restored
                    restored.enqueue(.nuke)
                }
                inputIndex += 1
            }
            if restored.tickCount == tick { break }
            guard !restored.isComplete else { throw MobileSessionError.invalidCheckpoint }
            _ = restored.tick()
            requestedInterval = restored.snapshot().spawnInterval
            if ProcessInfo.processInfo.systemUptime >= deadline { return false }
        }
        guard restored.tickCount == tick, inputIndex == retainedInputs.count, !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
            self.simulation = restored
            self.rewindFrames.removeAll { $0.tick > tick }
            self.simulationBeforeNuke = restoredBeforeNuke
            self.requestedSpawnInterval = requestedInterval
            self.history.rewind(to: retainedInputs)
            self.didNotifyCompletion = false
            self.usedRewind = true
            self.rewindCount += max(1, backwardSteps)
            return true
        }
    }

    private func move(to tick: Int) -> Bool {
        guard tick >= historyBase.tickCount, tick < simulation.snapshot().tickCount else { return false }
        do {
            let retainedInputs = retainedReplayInputs(inputs, through: tick, inputTick: inputTick)
            let frame = rewindFrames.last { $0.tick <= tick && $0.inputCount <= retainedInputs.count }
            let (restored, restoredBeforeNuke, restoredRequestedInterval) = try replay(
                inputs: retainedInputs,
                from: frame?.simulation ?? historyBase,
                beforeNuke: frame == nil ? historyBaseBeforeNuke : frame!.beforeNuke,
                requestedInterval: frame?.requestedInterval ?? historyBaseRequestedInterval,
                through: tick, inputIndex: frame?.inputCount ?? 0
            )
            simulation = restored
            rewindFrames.removeAll { $0.tick > tick }
            simulationBeforeNuke = restoredBeforeNuke
            requestedSpawnInterval = restoredRequestedInterval
            history.rewind(to: retainedInputs)
            didNotifyCompletion = false
            usedRewind = true
            rewindCount += 1
            return true
        } catch {
            return false
        }
    }

    private func replay(
        inputs: [Input],
        from base: NeoLemmixSimulation,
        beforeNuke initialBeforeNuke: NeoLemmixSimulation?,
        requestedInterval initialRequestedInterval: Int?,
        through tick: Int,
        inputIndex startIndex: Int = 0
    ) throws -> (NeoLemmixSimulation, NeoLemmixSimulation?, Int?) {
        var restored = base
        var restoredBeforeNuke = initialBeforeNuke
        var requestedInterval = initialRequestedInterval
        var inputIndex = startIndex
        while restored.tickCount <= tick {
            try Task.checkCancellation()
            while inputIndex < inputs.count, inputTick(inputs[inputIndex]) == restored.tickCount {
                switch inputs[inputIndex] {
                case let .assign(_, skill, target):
                    guard restored.assign(skill: skill, to: target).wasAssigned else {
                        throw MobileSessionError.invalidCheckpoint
                    }
                case let .spawnInterval(_, value):
                    guard !restored.configuration.spawnIntervalLocked else {
                        throw MobileSessionError.invalidCheckpoint
                    }
                    restored.enqueue(.setSpawnInterval(value))
                    requestedInterval = value
                case let .bonusSkill(_, skill):
                    guard restored.grantBonusSkill(skill) else { throw MobileSessionError.invalidCheckpoint }
                case .nuke:
                    guard !restored.isComplete, !restored.isNuking, restoredBeforeNuke == nil else {
                        throw MobileSessionError.invalidCheckpoint
                    }
                    restoredBeforeNuke = restored
                    restored.enqueue(.nuke)
                }
                inputIndex += 1
            }
            if restored.tickCount == tick { break }
            guard !restored.isComplete else { throw MobileSessionError.invalidCheckpoint }
            _ = restored.tick()
            requestedInterval = restored.snapshot().spawnInterval
        }
        guard restored.tickCount == tick, inputIndex == inputs.count, !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
        return (restored, restoredBeforeNuke, requestedInterval)
    }

    private func inputTick(_ input: Input) -> Int {
        switch input {
        case let .assign(tick, _, _), let .spawnInterval(tick, _), let .nuke(tick), let .bonusSkill(tick, _): tick
        }
    }

    public func releaseTransientResources() {
        trimRewindFrames(&rewindFrames, limit: 0, tick: { $0.tick })
    }
}
