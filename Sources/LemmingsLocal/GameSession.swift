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

  var released: Int { get }
  var total: Int { get }
  var saved: Int { get }
  var required: Int { get }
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

  var canStillReachRequirement: Bool {
    !FailureMoodDecision.isUnrecoverable(saved: saved, active: lemmings.count,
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
    initialSimulation = simulation
    initialStateHash = ClassicDOSReplayRecorder.stateHash(of: simulation)
    history = ClassicDOSRewind(simulation: simulation)
    levelWidth = width
    levelHeight = height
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
    initialSimulation = start; initialStateHash = ClassicDOSReplayRecorder.stateHash(of: start)
    usedRewind = recovery.usedRewind; nukeCount = recovery.nukeCount
    rewindCount = recovery.rewindCount; undoCount = recovery.undoCount
    lastCues = []
  }

  var supportsRewind: Bool { true }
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
  var required: Int { simulation.configuration.requiredToSave }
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
        count: simulation.remainingSkillCount($0),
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
    guard !simulation.isComplete, !simulation.isNuking, beforeNuke == nil else { return }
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
  private var beforeNuke: NeoLemmixSimulation?
  private let initialSimulation: NeoLemmixSimulation
  private var recoveryInputs: [NeoRunRecovery.Input] = []
  private var beforeNukeInputCount = 0
  private var beforeNukeSkills: [String: Int] = [:]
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
    self.gadgetSounds = gadgetSounds
    self.simulation = simulation
    initialSimulation = simulation
    levelWidth = width
    levelHeight = height
    // Show only the skills this level grants, in a stable order.
    skillOrder = NeoLemmixSkill.allCases.filter { simulation.skills[$0] != nil }
  }

  var recovery: NeoRunRecovery {
    NeoRunRecovery(initialState: initialSimulation, state: simulation, inputs: recoveryInputs)
  }

  /// Continue a saved run: replay its inputs, or continue from its saved
  /// state when this build no longer replays them to the same result.
  func restore(_ checkpoint: RunRecovery) throws {
    lastPositionedCues = []
    _ = try checkpoint.validated()
    guard let saved = checkpoint.neo, currentTick == 0 else { throw RunRecoveryError.differentGame }
    guard saved.initialState.configuration == initialSimulation.configuration,
      saved.initialState.terrain == initialSimulation.terrain else {
      throw RunRecoveryError.differentGame
    }
    if saved.initialState == initialSimulation, (try? replay(checkpoint, saved)) != nil { return }
    guard saved.state.tickCount == checkpoint.tick else { throw RunRecoveryError.differentGame }
    simulation = saved.state; recoveryInputs = saved.inputs
    beforeNuke = nil; beforeNukeSkills = [:]; beforeNukeInputCount = 0
    // The inputs no longer prove this state, so the run counts as assisted.
    usedRewind = true; nukeCount = checkpoint.nukeCount
    rewindCount = checkpoint.rewindCount; undoCount = checkpoint.undoCount
  }

  private func replay(_ checkpoint: RunRecovery, _ saved: NeoRunRecovery) throws {
    let restored = NeoLemmixSession(simulation: initialSimulation, width: levelWidth, height: levelHeight)
    func advance(to tick: Int) throws {
      while restored.currentTick < tick && !restored.isComplete { restored.tick() }
      guard restored.currentTick == tick else { throw RunRecoveryError.invalid }
    }
    for input in saved.inputs {
      try advance(to: input.tick)
      switch input.action {
      case let .assign(skill, lemming):
        guard restored.assign(skillIndex: skill, to: lemming) == nil else { throw RunRecoveryError.invalid }
      case let .rate(delta):
        guard (-10_000...10_000).contains(delta) else { throw RunRecoveryError.invalid }
        restored.adjustRate(by: delta)
      case let .bonusSkill(skill):
        guard restored.grantExtraSkill(at: skill) else { throw RunRecoveryError.invalid }
      case .nuke:
        guard !restored.isNuking, !restored.canUndoNuke else { throw RunRecoveryError.invalid }
        restored.nuke()
      }
    }
    try advance(to: checkpoint.tick)
    guard !restored.isComplete, restored.simulation == saved.state else { throw RunRecoveryError.invalid }
    simulation = restored.simulation; recoveryInputs = restored.recoveryInputs
    beforeNuke = restored.beforeNuke; beforeNukeSkills = restored.beforeNukeSkills
    beforeNukeInputCount = restored.beforeNukeInputCount
    skillAssignments = restored.skillAssignments
    usedRewind = checkpoint.usedRewind; nukeCount = checkpoint.nukeCount
    rewindCount = checkpoint.rewindCount; undoCount = checkpoint.undoCount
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
  var released: Int { simulation.releasedCount }
  var total: Int { simulation.configuration.totalLemmings }
  var saved: Int { simulation.savedCount }
  var required: Int { simulation.configuration.requiredToSave }
  var rate: Int { simulation.spawnInterval }
  var rateLabel: String { L10n.text("Interval") }
  var remainingSeconds: Int? {
    simulation.remainingTimeTicks.map {
      ($0 + NeoLemmixRules.ticksPerSecond - 1) / NeoLemmixRules.ticksPerSecond
    }
  }
  var isComplete: Bool { simulation.isComplete }
  var didWin: Bool { simulation.didWin }
  var isNuking: Bool { simulation.isNuking }

  var skills: [SessionSkill] {
    skillOrder.map { skill in
      switch simulation.skills[skill] {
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

  var supportsRewind: Bool { false }
  var currentTick: Int { simulation.tickCount }
  @discardableResult func rewind(seconds: Double) -> Bool { false }
  @discardableResult func stepBackward() -> Bool { false }
  @discardableResult func stepForward() -> Bool {
    guard !simulation.isComplete else { return false }
    tick()
    return true
  }

  func tick() {
    _ = simulation.tick()
    updateSoundCues()
  }

  func assignmentState(skillIndex: Int, to lemmingID: Int) -> AssignmentState {
    guard skillOrder.indices.contains(skillIndex) else { return .unavailable }
    let skill = skillOrder[skillIndex]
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
    let result = simulation.assign(skill: skill, to: lemmingID)
    updateSoundCues()
    if case let .rejected(_, _, reason) = result {
      let lemming = simulation.lemmings.first { $0.id == lemmingID }
      let action = lemming?.portalWarpFrame == nil ? lemming?.action.rawValue : "teleporting"
      return SkillRejectionFeedback.neoLemmix(reason, skill: skill.rawValue, action: action)
    }
    recoveryInputs.append(.init(tick: currentTick, action: .assign(skill: skillIndex, lemming: lemmingID)))
    skillAssignments[skillOrder[skillIndex].rawValue, default: 0] += 1
    return nil
  }

  func canGrantExtraSkill(at index: Int) -> Bool {
    skillOrder.indices.contains(index) && simulation.canGrantBonusSkill(skillOrder[index])
  }
  @discardableResult func grantExtraSkill(at index: Int) -> Bool {
    guard canGrantExtraSkill(at: index), simulation.grantBonusSkill(skillOrder[index]) else { return false }
    recoveryInputs.append(.init(tick: currentTick, action: .bonusSkill(skill: index)))
    return true
  }

  // NeoLemmix routes rate and nuke through the replay command queue, so both
  // stay reproducible.
  func adjustRate(by delta: Int) {
    recoveryInputs.append(.init(tick: currentTick, action: .rate(delta: delta)))
    _ = simulation.enqueue(.setSpawnInterval(simulation.spawnInterval + delta))
  }

  /// The highest release rate is the shortest spawn interval. Record the exact
  /// step, so the input log replays the same change.
  func setRateLimit(maximum: Bool) {
    guard !simulation.configuration.spawnIntervalLocked else { return }
    let target = maximum ? NeoLemmixRules.minimumSpawnInterval : simulation.configuration.spawnInterval
    let delta = target - simulation.spawnInterval
    if delta != 0 { adjustRate(by: delta) }
  }

  var canUndoNuke: Bool { beforeNuke != nil }
  func nuke() {
    lastPositionedCues = []
    guard !simulation.isComplete, !simulation.isNuking, beforeNuke == nil else { return }
    nukeCount += 1
    beforeNukeInputCount = recoveryInputs.count
    recoveryInputs.append(.init(tick: currentTick, action: .nuke))
    beforeNuke = simulation
    beforeNukeSkills = skillAssignments
    _ = simulation.enqueue(.nuke)
  }
  func undoNuke() {
    lastPositionedCues = []
    guard let beforeNuke else { return }
    recoveryInputs = Array(recoveryInputs.prefix(beforeNukeInputCount))
    simulation = beforeNuke
    skillAssignments = beforeNukeSkills; usedRewind = true; undoCount += 1
    self.beforeNuke = nil
  }
}
#endif
