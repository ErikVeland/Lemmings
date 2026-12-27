#if os(macOS)
import AppKit
// Standalone test scripts compile the shared files into the same module.
#if canImport(LemmingsAppCore)
import LemmingsAppCore
#endif
import NxlvKit

/// One lemming, reduced to what the views need to draw it.
struct SessionLemming {
  let id: Int
  let x: Int
  let y: Int
  let pose: ClassicLemmingPose
  let facingLeft: Bool
  let animationFrame: Int
  let countdown: Int?
  let hasClimber: Bool
  let hasFloater: Bool
  let neoAction: NeoLemmixAction?
  let neoTraits: Set<NeoLemmixTrait>
  private let skillTargetPriority: Bool?

  var isPerformingSkill: Bool {
    skillTargetPriority ?? neoAction?.isPerformingSkill ?? pose.isPerformingSkill
  }

  init(
    id: Int,
    x: Int,
    y: Int,
    pose: ClassicLemmingPose,
    facingLeft: Bool,
    animationFrame: Int,
    countdown: Int?,
    hasClimber: Bool = false,
    hasFloater: Bool = false,
    neoAction: NeoLemmixAction? = nil,
    neoTraits: Set<NeoLemmixTrait> = [],
    hasSkillTargetPriority: Bool? = nil
  ) {
    self.id = id
    self.x = x
    self.y = y
    self.pose = pose
    self.facingLeft = facingLeft
    self.animationFrame = animationFrame
    self.countdown = countdown
    self.hasClimber = hasClimber
    self.hasFloater = hasFloater
    self.neoAction = neoAction
    self.neoTraits = neoTraits
    self.skillTargetPriority = hasSkillTargetPriority
  }
}

struct SessionSkill {
  let name: String
  let count: Int
  /// A supply that never runs out, which NeoLemmix levels may declare.
  let isInfinite: Bool
}

enum AssignmentState { case eligible, alreadyAssigned, unavailable }

/// The behavior the app needs from either ruleset.
///
/// The DOS and NeoLemmix engines share no types, so this is the seam that lets
/// one playfield, panel and run loop drive both.
protocol GameSession: AnyObject {
  var levelWidth: Int { get }
  var levelHeight: Int { get }
  var ticksPerSecond: Int { get }

  var lemmings: [SessionLemming] { get }
  func terrainIsSolid(x: Int, y: Int) -> Bool
  func lemmingsForRendering(selectedID: Int?, highlightedID: Int?) -> [SessionLemming]
  var entranceX: Int? { get }
  var exitX: Int? { get }
  var entranceY: Int? { get }
  var exitY: Int? { get }

  var activeCount: Int { get }
  var released: Int { get }
  var total: Int { get }
  var saved: Int { get }
  var required: Int { get }
  var attemptScore: AttemptScore? { get }
  var rate: Int { get }
  var rateLabel: String { get }
  var remainingSeconds: Int? { get }
  var isComplete: Bool { get }
  var didWin: Bool { get }
  /// True while the remaining active and unreleased lemmings can still meet the target.
  var canStillReachRequirement: Bool { get }
  var isNuking: Bool { get }

  var skills: [SessionSkill] { get }
  var skillAssignments: [String: Int] { get }
  var usedRewind: Bool { get }
  var nukeCount: Int { get }
  var rewindCount: Int { get }
  var undoCount: Int { get }
  func canGrantExtraSkill(at index: Int) -> Bool
  @discardableResult func grantExtraSkill(at index: Int) -> Bool

  func tick()
  /// Sounds the last tick asked for. Empty when nothing happened.
  var lastCues: [ClassicSoundEffect] { get }
  var lastPositionedCues: [PositionedSoundCue] { get }
  /// Returns nil when the assignment lands, or a reason when it does not.
  func assign(skillIndex: Int, to lemmingID: Int) -> String?
  func assignmentState(skillIndex: Int, to lemmingID: Int) -> AssignmentState
  func adjustRate(by delta: Int)
  /// Moves the release rate to its maximum or minimum in one step.
  func setRateLimit(maximum: Bool)
  func nuke()
  var canUndoNuke: Bool { get }
  func undoNuke()

  /// Rewind needs a deterministic engine. Not every ruleset has one yet.
  var supportsRewind: Bool { get }
  var currentTick: Int { get }
  @discardableResult func rewind(seconds: Double) -> Bool
  @discardableResult func stepBackward() -> Bool
  @discardableResult func stepForward() -> Bool
  /// Commits the current point before live play, without changing forward scrubbing.
  func resumeFromRewind()
}

extension GameSession {
  func terrainIsSolid(x: Int, y: Int) -> Bool { false }
  var lastPositionedCues: [PositionedSoundCue] { lastCues.map { PositionedSoundCue($0) } }
  func lemmingsForRendering(selectedID: Int?, highlightedID: Int?) -> [SessionLemming] {
    lemmings
  }

  var activeCount: Int { lemmings.count }
  var canStillReachRequirement: Bool {
    !FailureMoodDecision.isUnrecoverable(saved: saved, active: activeCount,
      unreleased: total - released, required: required)
  }
  func canAssign(skillIndex: Int, to lemmingID: Int) -> Bool {
    assignmentState(skillIndex: skillIndex, to: lemmingID) == .eligible
  }
  func isPerforming(skill: String, lemmingID: Int) -> Bool {
    guard let lemming = lemmings.first(where: { $0.id == lemmingID }) else { return false }
    if skill == "bomber" { return lemming.countdown != nil }
    let poses: [String: ClassicLemmingPose] = ["blocker": .blocking, "builder": .building,
      "basher": .bashing, "fencer": .bashing, "laserer": .bashing,
      "miner": .mining, "digger": .digging]
    return poses[skill] == lemming.pose
  }
  var exitX: Int? { nil }
  var entranceY: Int? { nil }
  var exitY: Int? { nil }
  var attemptScore: AttemptScore? { nil }
  var skillAssignments: [String: Int] { [:] }
  var usedRewind: Bool { false }
  var nukeCount: Int { 0 }
  var rewindCount: Int { 0 }
  var undoCount: Int { 0 }
  func canGrantExtraSkill(at index: Int) -> Bool { false }
  func grantExtraSkill(at index: Int) -> Bool { false }
  func resumeFromRewind() {}
}

// MARK: - Classic DOS

final class ClassicSession: GameSession {
  func terrainIsSolid(x: Int, y: Int) -> Bool { simulation.terrain.isSolid(x: x, y: y) }
  /// Wraps the engine so any earlier tick can be reached exactly.
  private(set) var initialStateHash: String
  private(set) var initialSimulation: ClassicDOSSimulation
  private var history: ClassicDOSRewind
  private struct ForumContext {
    let base: ClassicDOSSimulation
    let calendar: ClassicForumChallengeCalendar
    let event: ClassicForumChallengeEvent
    let attemptID: UUID
  }
  private var forumContext: ForumContext?
  var forumEvent: ClassicForumChallengeEvent? { forumContext?.event }
  private var beforeNuke: ClassicDOSRewind?
  private(set) var terrainRevision: UInt64 = 0
  private(set) var usedRewind = false
  private(set) var nukeCount = 0
  private(set) var rewindCount = 0
  private(set) var undoCount = 0
  var skillAssignments: [String: Int] {
    var result: [String: Int] = [:]
    for skill in ClassicSkill.allCases {
      let used = (simulation.configuration.initialSkills[skill] ?? 0)
        + (simulation.bonusSkill == skill ? 1 : 0) - simulation.remainingSkillCount(skill)
      if used > 0 { result[skill.rawValue] = used }
    }
    return result
  }
  var simulation: ClassicDOSSimulation { history.simulation }
  func canGrantExtraSkill(at index: Int) -> Bool {
    ClassicSkill.allCases.indices.contains(index) && history.canGrantBonusSkill(ClassicSkill.allCases[index])
  }
  @discardableResult func grantExtraSkill(at index: Int) -> Bool {
    guard canGrantExtraSkill(at: index) else { return false }
    return history.grantBonusSkill(ClassicSkill.allCases[index])
  }
  let levelWidth: Int
  let levelHeight: Int

  init(simulation: ClassicDOSSimulation, width: Int, height: Int) {
    let simulation = simulation.withAttemptScoring()
    initialSimulation = simulation
    initialStateHash = ClassicDOSReplayRecorder.stateHash(of: simulation)
    history = ClassicDOSRewind(simulation: simulation)
    levelWidth = width
    levelHeight = height
  }

  convenience init(forumBase: ClassicDOSSimulation, calendar: ClassicForumChallengeCalendar, day: Int,
                   saved: ClassicForumChallengeCheckpoint?, width: Int, height: Int) throws {
    let fresh = try ClassicForumChallengeSession(calendar: calendar, onUTC: day, base: forumBase)
    self.init(simulation: fresh.simulation, width: width, height: height)
    let run = try saved.map { try ClassicForumChallengeSession.restoring($0, calendar: calendar, base: forumBase) } ?? fresh
    guard run.event == fresh.event, run.mode == .replayVerified, !run.simulation.isComplete else {
      throw ClassicForumChallengeSessionError.wrongEvent
    }
    history = run.history
    forumContext = .init(base: forumBase, calendar: calendar, event: fresh.event, attemptID: run.attemptID)
  }

  var forumCheckpoint: ClassicForumChallengeCheckpoint? {
    guard let context = forumContext else { return nil }
    return .init(leaderboardID: context.event.leaderboardID, utcDay: context.event.utcDay, attemptID: context.attemptID,
      mode: .replayVerified, tick: simulation.tickCount, events: recoveryEvents)
  }

  func verifiedForumFinish() throws -> ClassicForumChallengeSession {
    guard let context = forumContext, let checkpoint = forumCheckpoint else { throw ClassicForumChallengeSessionError.wrongEvent }
    let native = try ClassicForumChallengeSession.restoring(checkpoint, calendar: context.calendar, base: context.base)
    guard native.simulation.didWin,
      ClassicDOSReplayRecorder.stateHash(of: native.simulation) == ClassicDOSReplayRecorder.stateHash(of: simulation) else {
      throw ClassicForumChallengeSessionError.resultMismatch
    }
    return native
  }

  var recoveryEvents: [ClassicDOSReplayEvent] {
    history.appliedCommands.map { ClassicDOSReplayEvent(tick: $0.tick, action: $0.action, afterTick: true) }
  }

  /// Continue a saved run. A build must never strand a saved run, so this
  /// tries, in order: the saved inputs under this build's rules, the saved
  /// inputs under the rule set the run started with, and the saved engine
  /// state. Each path must reproduce the saved state exactly.
  func restore(_ recovery: RunRecovery) throws {
    _ = try recovery.validated()
    guard currentTick == 0 else { throw RunRecoveryError.differentGame }
    var starts = [initialSimulation]
    for mechanics in [ClassicDOSMechanics.original, .ohNoMore] where mechanics != initialSimulation.configuration.mechanics {
      if let start = initialSimulation.startingWithMechanics(mechanics) { starts.append(start) }
    }
    for start in starts where ClassicDOSReplayRecorder.stateHash(of: start) == recovery.initialStateHash {
      if (try? replay(recovery, from: start)) != nil { return }
    }
    if let saved = recovery.classicState, saved.terrain.width == initialSimulation.terrain.width,
       saved.terrain.height == initialSimulation.terrain.height,
       ClassicDOSReplayRecorder.stateHash(of: saved) == recovery.stateHash, !saved.isComplete {
      history = ClassicDOSRewind(simulation: saved); beforeNuke = nil
      terrainRevision &+= 1
      // The inputs no longer prove this state, so the run counts as assisted.
      usedRewind = true; nukeCount = recovery.nukeCount
      rewindCount = recovery.rewindCount; undoCount = recovery.undoCount
      lastCues = []
      return
    }
    throw RunRecoveryError.differentGame
  }

  private func replay(_ recovery: RunRecovery, from start: ClassicDOSSimulation) throws {
    let restored = ClassicSession(simulation: start, width: levelWidth, height: levelHeight)
    func advance(to tick: Int) throws {
      while restored.currentTick < tick && !restored.isComplete { restored.tick() }
      guard restored.currentTick == tick else { throw RunRecoveryError.invalid }
    }
    for event in recovery.events {
      try advance(to: event.tick)
      guard !restored.isComplete else { throw RunRecoveryError.invalid }
      switch event.action {
      case let .assign(id, skill):
        guard let index = ClassicSkill.allCases.firstIndex(of: skill),
          restored.assign(skillIndex: index, to: id) == nil else { throw RunRecoveryError.invalid }
      case let .releaseRate(value):
        restored.history.setReleaseRate(value)
        guard restored.rate == value else { throw RunRecoveryError.invalid }
      case let .bonusSkill(skill):
        guard let index = ClassicSkill.allCases.firstIndex(of: skill),
              restored.grantExtraSkill(at: index) else { throw RunRecoveryError.invalid }
      case .nuke:
        guard !restored.isNuking else { throw RunRecoveryError.invalid }
        restored.nuke()
      }
    }
    if restored.currentTick > recovery.tick {
      guard restored.history.seek(toTick: recovery.tick) else { throw RunRecoveryError.invalid }
      if !restored.isNuking { restored.beforeNuke = nil }
    } else { try advance(to: recovery.tick) }
    guard !restored.isComplete, ClassicDOSReplayRecorder.stateHash(of: restored.simulation) == recovery.stateHash else {
      throw RunRecoveryError.invalid
    }
    history = restored.history; beforeNuke = restored.beforeNuke
    terrainRevision &+= 1
    initialSimulation = restored.initialSimulation
    initialStateHash = restored.initialStateHash
    usedRewind = recovery.usedRewind; nukeCount = recovery.nukeCount
    rewindCount = recovery.rewindCount; undoCount = recovery.undoCount
    lastCues = []
  }

  var supportsRewind: Bool { simulation.challengeRules?.noRewind != true }
  var currentTick: Int { history.currentTick }

  @discardableResult func rewind(seconds: Double) -> Bool {
    let moved = history.rewind(seconds: seconds)
    if moved { terrainRevision &+= 1; usedRewind = true; rewindCount += 1; lastCues = []; if !simulation.isNuking { beforeNuke = nil } }
    return moved
  }

  @discardableResult func stepBackward() -> Bool {
    let moved = history.stepBackward()
    if moved { terrainRevision &+= 1; usedRewind = true; rewindCount += 1; lastCues = []; if !simulation.isNuking { beforeNuke = nil } }
    return moved
  }

  @discardableResult func stepForward() -> Bool {
    guard !history.simulation.isComplete else { return false }
    tick()
    return true
  }

  func resumeFromRewind() { history.resumeFromCurrentTick() }

  var ticksPerSecond: Int { ClassicDOSRules.ticksPerSecond }

  var lemmings: [SessionLemming] {
    simulation.lemmings.filter(\.isActive).map {
      SessionLemming(
        id: $0.id, x: $0.foot.x, y: $0.foot.y,
        pose: spritePose(for: $0.action),
        facingLeft: $0.direction == .left,
        animationFrame: $0.animationFrame,
        countdown: $0.bomberCountdown,
        hasClimber: $0.hasClimber, hasFloater: $0.hasFloater,
        hasSkillTargetPriority: $0.hasSkillTargetPriority)
    }
  }

  var entranceX: Int? { simulation.configuration.entrances.first?.x }
  var entranceY: Int? { simulation.configuration.entrances.first?.y }
  var exitY: Int? {
    simulation.configuration.triggers.first { $0.effect == .exit }.map { ($0.bounds.y1 + $0.bounds.y2) / 2 }
  }
  var exitX: Int? {
    simulation.configuration.triggers.first { $0.effect == .exit }.map { ($0.bounds.x1 + $0.bounds.x2) / 2 }
  }
  var released: Int { simulation.releasedCount }
  var total: Int { simulation.configuration.totalLemmings }
  var saved: Int { simulation.savedCount }
  var required: Int { simulation.effectiveRequiredToSave }
  var attemptScore: AttemptScore? { forumContext == nil ? simulation.attemptScore : nil }
  var rate: Int { simulation.releaseRate }
  var rateLabel: String { L10n.text("Rate") }
  var remainingSeconds: Int? { simulation.remainingTimeSeconds }
  var isComplete: Bool { simulation.isComplete }
  var didWin: Bool { simulation.didWin }
  var isNuking: Bool { simulation.isNuking }

  var skills: [SessionSkill] {
    ClassicSkill.allCases.map {
      SessionSkill(
        name: $0.rawValue.capitalized,
        count: simulation.challengeRemainingSkillCount($0),
        isInfinite: false)
    }
  }

  private(set) var lastCues: [ClassicSoundEffect] = []
  var lastPositionedCues: [PositionedSoundCue] {
    guard !lastCues.isEmpty else { return [] }
    return ClassicSoundCue.positionedCues(for: simulation.lastTickEvents,
      lemmings: simulation.lemmings, entrances: simulation.configuration.entrances)
  }


  func tick() {
    let erasureRevision = simulation.terrain.visualErasureRevision
    let events = history.tick()
    if simulation.terrain.visualErasureRevision != erasureRevision || events.contains(where: { event in
      switch event { case .terrainAdded, .terrainRemoved: return true; default: return false }
    }) { terrainRevision &+= 1 }
    lastCues = ClassicSoundCue.cues(for: events)
  }

  /// Probe a value copy so targeting follows the engine without changing the run.
  func assignmentState(skillIndex: Int, to lemmingID: Int) -> AssignmentState {
    guard ClassicSkill.allCases.indices.contains(skillIndex) else { return .unavailable }
    let skill = ClassicSkill.allCases[skillIndex]
    var probe = simulation
    let result = probe.assign(skill, to: lemmingID)
    if result == .assigned { return .eligible }
    if let lemming = simulation.lemmings.first(where: { $0.id == lemmingID && $0.isActive }),
       (skill == .climber && lemming.hasClimber) || (skill == .floater && lemming.hasFloater) { return .alreadyAssigned }
    if result == .alreadyHasSkill || (result == .invalidAction && isPerforming(skill: skill.rawValue, lemmingID: lemmingID)) { return .alreadyAssigned }
    return .unavailable
  }

  func assign(skillIndex: Int, to lemmingID: Int) -> String? {
    guard ClassicSkill.allCases.indices.contains(skillIndex) else { return L10n.text("no such skill") }
    let skill = ClassicSkill.allCases[skillIndex]
    let result = history.assign(skill, to: lemmingID)
    // An assignment happens between ticks and produces its own events. Publish
    // them here, or the click that starts a digger would make no sound: the
    // next tick overwrites `lastTickEvents` before anything reads it.
    lastCues = ClassicSoundCue.cues(for: simulation.lastTickEvents)
    guard result != .assigned else { return nil }
    let action = simulation.lemmings.first { $0.id == lemmingID }?.action.rawValue
    return SkillRejectionFeedback.classic(result, skill: skill.rawValue, action: action)
  }

  func adjustRate(by delta: Int) { history.setReleaseRate(simulation.releaseRate + delta) }
  // The simulation clamps to the level's own rate and 99.
  func setRateLimit(maximum: Bool) { history.setReleaseRate(maximum ? 99 : 0) }
  var canUndoNuke: Bool { beforeNuke != nil }
  func nuke() {
    guard forumContext == nil, !simulation.isComplete, !simulation.isNuking, beforeNuke == nil else { return }
    nukeCount += 1
    beforeNuke = history
    history.beginNuke()
    lastCues = ClassicSoundCue.cues(for: simulation.lastTickEvents)
  }
  func undoNuke() {
    guard let beforeNuke else { return }
    usedRewind = true; undoCount += 1
    history = beforeNuke
    terrainRevision &+= 1
    self.beforeNuke = nil
    lastCues = []
  }
}

// MARK: - NeoLemmix

/// Maps a NeoLemmix action onto the DOS sprite set.
///
/// NeoLemmix styles ship their own lemming sprites. Until those load, the
/// imported DOS sprites stand in, so actions with no DOS equivalent reuse the
/// nearest pose.
func spritePose(for action: ClassicDOSAction) -> ClassicLemmingPose {
  switch action {
  case .walking: return .walking
  case .falling: return .falling
  case .jumping: return .jumping
  case .climbing: return .climbing
  case .hoisting: return .postClimb
  case .floating: return .floating
  case .splatting: return .splatting
  case .exiting: return .exiting
  case .drowning: return .drowning
  case .vaporizing: return .frying
  case .blocking: return .blocking
  case .building: return .building
  case .shrugging: return .shrugging
  case .bashing: return .bashing
  case .mining: return .mining
  case .digging: return .digging
  case .ohNo: return .ohNo
  case .exploding: return .explosion
  }
}

func spritePose(for action: NeoLemmixAction) -> ClassicLemmingPose {
  switch action {
  case .walking, .reaching, .shimmying, .sliding, .disarming, .teleporting: return .walking
  case .ascending, .jumping: return .jumping
  case .falling: return .falling
  case .climbing: return .climbing
  case .hoisting, .dehoisting: return .postClimb
  case .floating, .gliding: return .floating
  case .swimming, .drowning: return .drowning
  case .blocking: return .blocking
  case .building, .platforming, .stacking: return .building
  case .bashing, .fencing, .lasering: return .bashing
  case .mining: return .mining
  case .digging: return .digging
  case .shrugging: return .shrugging
  case .ohNo, .stoning: return .ohNo
  case .exploding, .stoneFinish: return .explosion
  case .splatting: return .splatting
  case .exiting: return .exiting
  case .vaporizing: return .frying
  case .removed: return .walking
  }
}

final class NeoLemmixSession: GameSession {
  func terrainIsSolid(x: Int, y: Int) -> Bool { simulation.terrain.isSolid(x: x, y: y) }
  private(set) var simulation: NeoLemmixSimulation
  private var forumRun: NeoLemmixForumSession?
  private(set) var forumEvent: NeoLemmixForumEvent?
  var forumCheckpoint: NeoLemmixForumCheckpoint? { forumRun?.checkpoint }
  var forumAllowsNuke: Bool { forumRun?.rules.allowsNuke == true }
  func verifiedForumFinish() throws -> NeoLemmixForumSession {
    guard let forumRun, forumRun.didWin else { throw NeoLemmixForumError.incomplete }
    let replay = try NeoLemmixForumSession.restoring(forumRun.checkpoint, source: forumRun.source, rules: forumRun.rules, eventID: forumRun.eventID)
    guard replay.game == simulation, replay.didWin else { throw NeoLemmixForumError.outcomeMismatch }
    return replay
  }
  convenience init(forumSource: NeoLemmixForumSource, event: NeoLemmixForumEvent, saved: NeoLemmixForumCheckpoint?,
                   width: Int, height: Int, gadgetSounds: [Int: String]) throws {
    let fresh = try NeoLemmixForumSession(source: forumSource, rules: event.entry.rules, eventID: event.leaderboardID)
    self.init(simulation: fresh.game, width: width, height: height, gadgetSounds: gadgetSounds)
    let run = try saved.map { try NeoLemmixForumSession.restoring($0, source: forumSource, rules: event.entry.rules, eventID: event.leaderboardID) } ?? fresh
    guard event.entry.accepts(forumSource), !run.game.isComplete else { throw NeoLemmixForumError.wrongSource }
    forumRun = run; forumEvent = event; simulation = run.game
    skillAssignments = Dictionary(uniqueKeysWithValues: run.usage.map { ($0.key.rawValue, $0.value) })
  }
  private func applyForum(_ command: NeoLemmixCommand) -> Bool {
    guard forumRun?.apply(command) == true, let game = forumRun?.game else { return false }
    simulation = game; return true
  }
  private struct Frame {
    let simulation: NeoLemmixSimulation
    let assignments: [String: Int]
    let inputCount: Int
  }
  private struct Keyframe {
    let frame: Frame
    let beforeNuke: Frame?
    var bytes: Int { frame.simulation.rewindStorageBytes + (beforeNuke?.simulation.rewindStorageBytes ?? 0) }
  }
  private var beforeNuke: Frame?
  private let initialSimulation: NeoLemmixSimulation
  private var historyBase: Frame
  private var keyframes: [Keyframe] = []
  private var recoveryInputs: [NeoRunRecovery.Input] = []
  private var appliedInputCount = 0
  private var bonusSpent = false
  var cachedFrameCount: Int { keyframes.count }
  private(set) var skillAssignments: [String: Int] = [:]
  private(set) var usedRewind = false
  private(set) var nukeCount = 0
  private(set) var rewindCount = 0
  private(set) var undoCount = 0
  let levelWidth: Int
  let levelHeight: Int
  private let skillOrder: [NeoLemmixSkill]

  private let gadgetSounds: [Int: String]

  init(simulation: NeoLemmixSimulation, width: Int, height: Int, gadgetSounds: [Int: String] = [:]) {
    let simulation = simulation.withAttemptScoring()
    self.gadgetSounds = gadgetSounds
    self.simulation = simulation
    initialSimulation = simulation
    historyBase = Frame(simulation: simulation, assignments: [:], inputCount: 0)
    levelWidth = width
    levelHeight = height
    // Show only the skills this level grants, in a stable order.
    skillOrder = NeoLemmixSkill.allCases.filter { simulation.skills[$0] != nil }
  }

  var recovery: NeoRunRecovery {
    NeoRunRecovery(initialState: initialSimulation, state: simulation,
      inputs: Array(recoveryInputs.prefix(appliedInputCount)))
  }

  /// Continue a saved run: replay its inputs, or continue from its saved
  /// state when this build no longer replays them to the same result.
  func restore(_ checkpoint: RunRecovery) throws {
    _ = try checkpoint.validated()
    guard let saved = checkpoint.neo, currentTick == 0 else { throw RunRecoveryError.differentGame }
    guard saved.initialState.configuration == initialSimulation.configuration,
      saved.initialState.terrain == initialSimulation.terrain else {
      throw RunRecoveryError.differentGame
    }
    lastPositionedCues = []
    recoveryInputs = saved.inputs
    nukeCount = checkpoint.nukeCount
    rewindCount = checkpoint.rewindCount
    undoCount = checkpoint.undoCount
    bonusSpent = checkpoint.extraSkillUse != nil || saved.state.bonusSkillUsed
    func matches(_ replay: NeoLemmixSimulation, _ checkpoint: NeoLemmixSimulation) -> Bool {
      checkpoint.attemptScore == nil ? replay.withoutAttemptScoring() == checkpoint : replay == checkpoint
    }
    if matches(initialSimulation, saved.initialState),
       advance(through: checkpoint.tick),
       !simulation.isComplete, matches(simulation, saved.state) {
      usedRewind = checkpoint.usedRewind
      return
    }
    // Earlier builds can leave a state that the current engine cannot reproduce.
    // Start a new history at that state. Never rewind into an unverified prefix.
    simulation = saved.state
    appliedInputCount = saved.inputs.count
    skillAssignments = [:]
    beforeNuke = nil
    historyBase = frame
    keyframes.removeAll()
    usedRewind = true
  }

  private var frame: Frame {
    Frame(simulation: simulation, assignments: skillAssignments, inputCount: appliedInputCount)
  }

  private func restoreFrame(_ value: Frame) {
    simulation = value.simulation
    skillAssignments = value.assignments
    appliedInputCount = value.inputCount
  }

  private func record(_ action: NeoRunRecovery.Input.Action) {
    resumeFromRewind()
    recoveryInputs.append(.init(tick: currentTick, action: action))
    appliedInputCount += 1
  }

  private func applyRecordedInputs() -> Bool {
    while appliedInputCount < recoveryInputs.count {
      let input = recoveryInputs[appliedInputCount]
      if input.tick > currentTick { break }
      guard input.tick == currentTick, !simulation.isComplete else { return false }
      switch input.action {
      case let .assign(index, lemming):
        guard skillOrder.indices.contains(index),
              simulation.assign(skill: skillOrder[index], to: lemming).wasAssigned else { return false }
        skillAssignments[skillOrder[index].rawValue, default: 0] += 1
      case let .rate(delta):
        guard (-10_000...10_000).contains(delta) else { return false }
        simulation.enqueue(.setSpawnInterval(simulation.spawnInterval + delta))
      case let .bonusSkill(index):
        guard skillOrder.indices.contains(index), simulation.grantBonusSkill(skillOrder[index]) else { return false }
      case .nuke:
        guard !isNuking, beforeNuke == nil else { return false }
        beforeNuke = frame
        simulation.enqueue(.nuke)
      }
      appliedInputCount += 1
    }
    return true
  }

  private func advance(through target: Int) -> Bool {
    guard applyRecordedInputs() else { return false }
    while currentTick < target {
      guard !simulation.isComplete else { return false }
      simulation.tick()
      guard applyRecordedInputs() else { return false }
      cacheFrame()
    }
    return currentTick == target
  }

  private func cacheFrame() {
    guard currentTick % (2 * ticksPerSecond) == 0, keyframes.last?.frame.simulation.tickCount != currentTick else { return }
    keyframes.append(Keyframe(frame: frame, beforeNuke: beforeNuke))
    let budget = RuntimeMemoryBudget.shared.snapshot().historyBytes
    var bytes = keyframes.reduce(0) { $0 + $1.bytes }
    while keyframes.count > 30 || bytes > budget {
      bytes -= keyframes.removeFirst().bytes
    }
  }

  private func seekBack(to target: Int) -> Bool {
    guard target >= historyBase.simulation.tickCount, target < currentTick else { return false }
    let previous = frame, previousNuke = beforeNuke
    keyframes.removeAll { $0.frame.simulation.tickCount > target }
    restoreFrame(keyframes.last?.frame ?? historyBase)
    beforeNuke = keyframes.last?.beforeNuke
    guard advance(through: target) else {
      restoreFrame(previous)
      beforeNuke = previousNuke
      return false
    }
    lastPositionedCues = []
    usedRewind = true
    rewindCount += 1
    return true
  }

  var ticksPerSecond: Int { NeoLemmixRules.ticksPerSecond }

  var lemmings: [SessionLemming] {
    simulation.lemmings.filter { $0.isActive && $0.action != .teleporting }.map(sessionLemming)
  }

  func lemmingsForRendering(selectedID: Int?, highlightedID: Int?) -> [SessionLemming] {
    // CE sorts removed and teleporting entries too, then skips them while
    // drawing. Their positions in the unstable sort affect overlapping actors.
    NeoLemmixRenderOrder.sorted(
      simulation.lemmings,
      selectedID: selectedID,
      highlightedID: highlightedID
    ).filter { $0.isActive && $0.action != .teleporting }.map(sessionLemming)
  }

  private func sessionLemming(_ lemming: NeoLemmixLemming) -> SessionLemming {
    SessionLemming(
      id: lemming.id, x: lemming.position.x, y: lemming.position.y,
      pose: spritePose(for: lemming.action),
      facingLeft: lemming.direction == .left,
      animationFrame: lemming.animationFrame,
      countdown: lemming.bomberCountdown,
      neoAction: lemming.action,
      neoTraits: lemming.traits,
      hasSkillTargetPriority: lemming.hasSkillTargetPriority)
  }

  var entranceX: Int? { simulation.configuration.entrances.first?.position.x }
  var entranceY: Int? { simulation.configuration.entrances.first?.position.y }
  var exitY: Int? {
    simulation.configuration.zones.first { $0.effect == .exit }.map { $0.bounds.y + $0.bounds.height / 2 }
  }
  var exitX: Int? {
    simulation.configuration.zones.first { $0.effect == .exit }.map { $0.bounds.x + $0.bounds.width / 2 }
  }
  var activeCount: Int { simulation.lemmings.lazy.filter(\.isActive).count }
  var released: Int { total - simulation.originalLemmingsRemainingToRelease }
  var total: Int { simulation.totalPopulation }
  var saved: Int { simulation.savedCount }
  var required: Int { max(simulation.configuration.requiredToSave, forumRun?.rules.minimumSaved ?? 0) }
  var attemptScore: AttemptScore? { forumRun == nil ? simulation.attemptScore : nil }
  var rate: Int {
    guard !simulation.configuration.spawnIntervalLocked else { return simulation.spawnInterval }
    for command in simulation.queuedCommands.reversed() where command.tick == currentTick + 1 {
      if case let .setSpawnInterval(interval) = command.command {
        return min(simulation.configuration.spawnInterval, max(NeoLemmixRules.minimumSpawnInterval, interval))
      }
    }
    return simulation.spawnInterval
  }
  var rateLabel: String { L10n.text("Interval") }
  var remainingSeconds: Int? {
    simulation.remainingTimeTicks.map {
      ($0 + NeoLemmixRules.ticksPerSecond - 1) / NeoLemmixRules.ticksPerSecond
    }
  }
  var isComplete: Bool { simulation.isComplete || (forumRun.map { simulation.tickCount >= ($0.rules.maxTicks ?? NeoLemmixForumSession.hardTickLimit) } ?? false) }
  var didWin: Bool { forumRun?.didWin ?? simulation.didWin }
  var isNuking: Bool { simulation.isNuking }

  var skills: [SessionSkill] {
    skillOrder.map { skill in
      switch forumRun?.permittedSupply(skill) ?? simulation.skills[skill] {
      case let .finite(count):
        return SessionSkill(name: skill.rawValue.capitalized, count: count, isInfinite: false)
      case .infinite:
        return SessionSkill(name: skill.rawValue.capitalized, count: 0, isInfinite: true)
      case nil:
        return SessionSkill(name: skill.rawValue.capitalized, count: 0, isInfinite: false)
      }
    }
  }

  private(set) var lastPositionedCues: [PositionedSoundCue] = []
  var lastCues: [ClassicSoundEffect] { lastPositionedCues.map(\.effect) }

  private func updateSoundCues() {
    lastPositionedCues = NeoLemmixSoundCue.positionedCues(
      for: simulation.lastTickEvents, lemmings: simulation.lemmings,
      entrances: simulation.configuration.entrances,
      zones: simulation.configuration.zones, gadgetSounds: gadgetSounds)
  }

  var supportsRewind: Bool { forumRun == nil }
  var currentTick: Int { simulation.tickCount }
  @discardableResult func rewind(seconds: Double) -> Bool {
    guard forumRun == nil, seconds.isFinite, seconds > 0 else { return false }
    let available = currentTick - historyBase.simulation.tickCount
    let ticks = min(Double(available), (seconds * Double(ticksPerSecond)).rounded())
    return seekBack(to: currentTick - Int(ticks))
  }
  @discardableResult func stepBackward() -> Bool { forumRun == nil && seekBack(to: currentTick - 1) }
  @discardableResult func stepForward() -> Bool {
    guard !simulation.isComplete else { return false }
    if appliedInputCount == recoveryInputs.count {
      tick()
    } else {
      let previous = frame, previousNuke = beforeNuke
      guard advance(through: currentTick + 1) else {
        restoreFrame(previous)
        beforeNuke = previousNuke
        return false
      }
      lastPositionedCues = []
    }
    return true
  }

  func resumeFromRewind() {
    if recoveryInputs.count > appliedInputCount {
      recoveryInputs.removeSubrange(appliedInputCount...)
    }
  }

  func tick() {
    resumeFromRewind()
    if forumRun != nil {
      forumRun?.step()
      if let native = forumRun?.game { simulation = native }
      updateSoundCues(); return
    }
    _ = simulation.tick()
    cacheFrame()
    updateSoundCues()
  }

  func assignmentState(skillIndex: Int, to lemmingID: Int) -> AssignmentState {
    guard skillOrder.indices.contains(skillIndex) else { return .unavailable }
    let skill = skillOrder[skillIndex]
    if let forumRun, !forumRun.permitted(skill, to: lemmingID) { return .unavailable }
    var probe = simulation
    if case let .rejected(_, _, reason) = probe.assign(skill: skill, to: lemmingID) {
      if let lemming = simulation.lemmings.first(where: { $0.id == lemmingID && $0.canReceiveSkills }),
         lemming.traits.contains(where: { $0.rawValue == skill.rawValue }) { return .alreadyAssigned }
      if reason == .duplicatePermanentSkill || (reason == .invalidCurrentAction && isPerforming(skill: skill.rawValue, lemmingID: lemmingID)) { return .alreadyAssigned }
      return .unavailable
    }
    return .eligible
  }

  func assign(skillIndex: Int, to lemmingID: Int) -> String? {
    lastPositionedCues = []
    guard skillOrder.indices.contains(skillIndex) else { return L10n.text("no such skill") }
    let skill = skillOrder[skillIndex]
    if forumRun != nil {
      guard applyForum(.assign(lemmingID: lemmingID, skill: skill)) else { return L10n.text("Daily challenge skill limit") }
      updateSoundCues()
      skillAssignments[skill.rawValue, default: 0] += 1
      return nil
    }
    var candidate = simulation
    let result = candidate.assign(skill: skill, to: lemmingID)
    if case let .rejected(_, _, reason) = result {
      let lemming = simulation.lemmings.first { $0.id == lemmingID }
      let action = lemming?.portalWarpFrame == nil ? lemming?.action.rawValue : "teleporting"
      return SkillRejectionFeedback.neoLemmix(reason, skill: skill.rawValue, action: action)
    }
    simulation = candidate
    updateSoundCues()
    record(.assign(skill: skillIndex, lemming: lemmingID))
    skillAssignments[skillOrder[skillIndex].rawValue, default: 0] += 1
    return nil
  }

  func canGrantExtraSkill(at index: Int) -> Bool {
    forumRun == nil && !bonusSpent && skillOrder.indices.contains(index) && simulation.canGrantBonusSkill(skillOrder[index])
  }
  @discardableResult func grantExtraSkill(at index: Int) -> Bool {
    guard canGrantExtraSkill(at: index), simulation.grantBonusSkill(skillOrder[index]) else { return false }
    bonusSpent = true
    record(.bonusSkill(skill: index))
    return true
  }

  // NeoLemmix routes rate and nuke through the replay command queue, so both
  // stay reproducible.
  func adjustRate(by delta: Int) {
    guard !simulation.configuration.spawnIntervalLocked, !simulation.isComplete else { return }
    let current = rate
    let maximum = simulation.configuration.spawnInterval
    let next = current + min(maximum - current, max(NeoLemmixRules.minimumSpawnInterval - current, delta))
    guard next != current else { return }
    if forumRun != nil { _ = applyForum(.setSpawnInterval(next)); return }
    // Old checkpoints and shared replays measure every delta from the last applied interval.
    record(.rate(delta: next - simulation.spawnInterval))
    simulation.enqueue(.setSpawnInterval(next))
  }

  /// The highest release rate is the shortest spawn interval. Record the exact
  /// step, so the input log replays the same change.
  func setRateLimit(maximum: Bool) {
    guard !simulation.configuration.spawnIntervalLocked else { return }
    let target = maximum ? NeoLemmixRules.minimumSpawnInterval : simulation.configuration.spawnInterval
    let delta = target - rate
    if delta != 0 { adjustRate(by: delta) }
  }

  var canUndoNuke: Bool { beforeNuke != nil }
  func nuke() {
    lastPositionedCues = []
    guard !simulation.isComplete, !simulation.isNuking, beforeNuke == nil else { return }
    if forumRun != nil { if applyForum(.nuke) { nukeCount += 1 }; return }
    nukeCount += 1
    beforeNuke = frame
    record(.nuke)
    _ = simulation.enqueue(.nuke)
  }
  func undoNuke() {
    lastPositionedCues = []
    guard forumRun == nil, let beforeNuke else { return }
    restoreFrame(beforeNuke)
    keyframes.removeAll { $0.frame.inputCount > appliedInputCount || $0.frame.simulation.tickCount > currentTick }
    resumeFromRewind()
    usedRewind = true
    undoCount += 1
    self.beforeNuke = nil
  }
}
#endif
