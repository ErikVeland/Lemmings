#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS)
import Foundation
import NxlvKit

/// One deck can play either a recording or a native ProTracker module.
@MainActor private final class DJDeck {
  private var recording: MusicFileDeck?
  private var module: ModuleMusicPlayer?
  let url: URL
  let timing: MusicTimingCatalogue.Entry?
  var openingHoldEndSourceSeconds: Double?
  var mixGain: Float = 0
  private var baseRate: Float = 1
  private var matchRatio: Float = 1
  private var tempoRelease: Task<Void, Never>?
  private var releasingTempo = false
  var volume: Float = 0 { didSet { recording?.volume = volume; module?.setVolume(Double(volume)) } }
  var playbackRate: Float = 1 {
    didSet {
      recording?.setDJPlaybackRate(playbackRate)
      module?.setDJPlaybackRate(Double(playbackRate))
    }
  }
  var isPlaying: Bool { recording?.isPlaying == true || module?.isOutputRunning == true }
  func setBaseRate(_ rate: Float) {
    baseRate = rate
    playbackRate = rate * matchRatio
    let compensation = Double(playbackRate / rate)
    recording?.setMixTempoRatio(compensation); module?.setMixTempoRatio(compensation)
  }
  func matchTempo(_ ratio: Float, base: Float) {
    let limits = MusicAlignmentCatalogue.tempoRatios
    matchRatio = min(Float(limits.upperBound), max(Float(limits.lowerBound), ratio))
    setBaseRate(base)
  }
  func holdTempo() {
    tempoRelease?.cancel(); tempoRelease = nil; releasingTempo = false
  }
  func releaseTempo() {
    holdTempo()
    guard abs(matchRatio - 1) > 0.001 else { matchTempo(1, base: baseRate); return }
    releasingTempo = true
    let initialRatio = matchRatio
    tempoRelease = Task { @MainActor [weak self] in
      for step in 1...48 {
        do { try await Task.sleep(nanoseconds: 33_333_333) } catch { return }
        guard let self, !Task.isCancelled else { return }
        let remaining = 1 - Float(step) / 48
        self.matchTempo(1 + (initialRatio - 1) * remaining, base: self.baseRate)
      }
      self?.holdTempo()
    }
  }
  func setSpeedPitch(_ cents: Double) { recording?.setSpeedPitch(cents); module?.setSpeedPitch(cents) }

  init?(_ url: URL, repeats: Bool = true, timing: MusicTimingCatalogue.Entry? = nil, rhythmURL: URL? = nil,
        enhancements: ProTrackerEnhancements = .modern, profile: MusicPlaybackCatalogue.Entry? = nil) {
    self.url = url
    self.timing = timing
    if url.pathExtension.lowercased() == "mod" {
      let player = ModuleMusicPlayer()
      player.setEnhancements(enhancements)
      player.setVolume(0)
      guard player.play(url: url) != nil else { return nil }
      module = player
    } else {
      guard let player = MusicFileDeck(url: url, repeats: repeats, rhythmURL: rhythmURL, profile: profile) else { return nil }
      player.volume = 0
      recording = player
    }
  }
  var audioDiagnostics: AudioBufferStatistics? { recording?.audioDiagnostics ?? module?.audioDiagnostics }
  var sourceSeconds: Double { recording?.sourceSeconds ?? module?.sourceSeconds ?? 0 }
  var beatInfo: (bpm: Double, delay: Double)? {
    if let timing { return timing.nextBeat(at: sourceSeconds, rate: Double(playbackRate)) }
    return module?.beatInfo
  }
  func setEnhancements(_ value: ProTrackerEnhancements) { module?.setEnhancements(value) }
  func setNukeAmount(_ amount: Float) { recording?.setNukeAmount(amount); module?.setNukeAmount(amount) }
  func setResultFilter(_ amount: Float) { recording?.setResultFilter(amount); module?.setResultFilter(amount) }
  func setMixBass(_ gain: Float) { recording?.setMixBass(gain); module?.setMixBass(gain) }
  @discardableResult
  func play(from sourcePosition: Double? = nil, positionAtLaunch: (() -> Double?)? = nil) -> Bool {
    if let recording {
      if let sourcePosition {
        guard recording.start(atSourceSeconds: sourcePosition, positionAtLaunch: positionAtLaunch) else { return false }
      } else { recording.play() }
      if recording.isPlaying && releasingTempo { releaseTempo() }
      return recording.isPlaying
    }
    if let module {
      if let sourcePosition, !module.prepareStart(atSourceSeconds: sourcePosition) { return false }
      do {
        if module.isRunning { try module.resumeOutput() } else { try module.start(positionAtLaunch: positionAtLaunch) }
      } catch { return false }
      if module.isOutputRunning && releasingTempo { releaseTempo() }
      return module.isOutputRunning
    }
    return false
  }
  func setVinyl(rate: Double, gain: Double) {
    recording?.setVinyl(rate: rate, gain: gain)
    module?.applyVinyl(rate: rate, gain: gain)
  }
  func cancelRewind() { recording?.cancelRewind(); module?.cancelRewind() }
  func playRewind() { recording?.playRewind(); module?.playRewind() }
  func pause(rhythmOnly: Bool = false, immediately: Bool = false, spinDownDuration: Double? = nil) {
    tempoRelease?.cancel(); tempoRelease = nil
    recording?.suspendOutput(rhythmOnly: rhythmOnly, immediately: immediately, spinDownDuration: spinDownDuration)
    module?.suspendOutput(rhythmOnly: rhythmOnly, immediately: immediately, spinDownDuration: spinDownDuration)
  }
  func recoverOutput() { recording?.recoverOutput(); module?.recoverOutput() }
  func stop() { holdTempo(); recording?.stop(); module?.stop() }
}

/// Mixes versions of the level theme, including a lift at the rescue target.
@MainActor public final class AdaptiveDJPlayer {
  public var audioDiagnostics: [AudioBufferStatistics] { allDecks.compactMap(\.audioDiagnostics) }
  /// How long each kind of change takes.
  private enum Fade {
    /// Long enough to read as a mix rather than a cut.
    static let phrase = 2.6
    /// A new level should reveal its selected tune at once.
    static let levelEntry = 2.6
    static let maximumPhraseWait = 4.0
    static let step = 1.0 / 30.0
  }

  private enum Opening {
    static let minimumSourceSeconds = 30.0
    static let measuredBars = 16
  }

  public struct SourceClock {
    public let url: URL
    let rate: Double
    let position: () -> Double
    let setTempo: ((Double, Double) -> Void)?

    public init(url: URL, rate: Double, setTempo: ((Double, Double) -> Void)? = nil, position: @escaping () -> Double) {
      self.url = url
      self.rate = rate
      self.setTempo = setTempo
      self.position = position
    }
  }

  private struct OutgoingLayer {
    let deck: DJDeck
    let gain: Float
    var startedAt: Double
    var deadline: Double
  }

  private struct TempoRamp {
    let passage: MusicAlignmentCatalogue.Passage?
    let sourceRate: Double
    let incomingPerOutgoing: Double
    var correction = 0.0

    var initialIncomingRatio: Double { sourceRate * incomingPerOutgoing }
    var finalOutgoingRatio: Double { 1 / incomingPerOutgoing }

    init?(sourceRate: Double, incomingPerOutgoing: Double, passage: MusicAlignmentCatalogue.Passage? = nil) {
      let limits = MusicAlignmentCatalogue.tempoRatios
      guard limits.contains(sourceRate * incomingPerOutgoing), limits.contains(1 / incomingPerOutgoing) else { return nil }
      self.sourceRate = sourceRate
      self.incomingPerOutgoing = incomingPerOutgoing
      self.passage = passage
    }

    mutating func ratios(at position: Double, error: Double?, baseRate: Double) -> (outgoing: Double, incoming: Double) {
      let blend = position * position * (3 - 2 * position)
      let incoming = initialIncomingRatio + (1 - initialIncomingRatio) * blend
      // GenErik DJ's bar sync bounds phase correction and changes the rate without seeking.
      let desired = error.flatMap { abs($0) <= 0.25 ? $0 / (incoming * baseRate * 2) : nil } ?? 0
      let step = 0.06 * Fade.step
      correction += min(step, max(-step, min(0.06, max(-0.06, desired)) - correction))
      return (incoming / incomingPerOutgoing, incoming * (1 + correction * (1 - blend)))
    }
  }

  private struct LegacyMix {
    let source: SourceClock
    let timing: MusicTimingCatalogue.Entry
    var tempo: TempoRamp
  }

  private struct WaitingMix {
    let deck: DJDeck
    let source: DJDeck
    let seconds: Double
    let passageStart: Double
  }

  private var deckA: DJDeck?
  private var deckB: DJDeck?
  private var carryDecks: [DJDeck] = []
  private var outgoingMix: [OutgoingLayer] = []
  private var incomingStartGain: Float = 0
  private var activeIsA = true
  private var director = AdaptiveDJDirector()
  private var fadeTask: Task<Void, Never>?
  private var waitingMix: WaitingMix?
  private var phraseTask: Task<Void, Never>?
  private var fadeGeneration = 0
  private var fadePosition = 0.0
  private var outputSuspended = false
  private var suspendedAtUptime: Double?
  private var pauseUsesRhythm = false
  private var resumeDeckA = false
  private var resumeDeckB = false
  private var resumeCarry: [DJDeck] = []
  private var fadingIn: DJDeck?
  private var fadingOut: DJDeck?
  private var tempoRamp: TempoRamp?
  private var legacyMix: LegacyMix?
  private weak var legacyAlignedDeck: DJDeck?
  private var fadeIsLevelEntry = false
  private var fadeBass = true
  private var levelOpeningHoldEndSourceSeconds: Double?
  private var playbackRate: Float = 1
  private var speedPitch: Double = 0
  private var enhancements: ProTrackerEnhancements = .modern
  private var journeyCycle = 0
  private var allowCelebrationAlternates = true


  /// Soundtracks the player supplied, keyed by folder name.
  private var pools: [String: [URL]] = [:]
  private var currentPool: String?
  public private(set) var currentURL: URL?
  private var catalogue: SoundtrackCatalogue?
  private var timingCatalogue: MusicTimingCatalogue?
  private var installedTiming: [URL: MusicTimingCatalogue] = [:]
  private var alignmentCatalogue: MusicAlignmentCatalogue?
  private var catalogueRoot: URL?
  private var availablePaths: Set<String> = []
  private var availableURLs: [String: URL] = [:]
  private var recentShuffleTrackIDs: [String] = []

  public private(set) var masterVolume: Float = 0.8
  public private(set) var isMuted = false

  public private(set) var currentTrackName = ""
  /// Called when the mix moves, so the status line can say what is playing.
  public var onTrackChange: ((String) -> Void)?

  public init() {}

  public var isPlaying: Bool { playingDeckCount > 0 }
  /// A suspended fade keeps its decks and position but drops its task until resume.
  public var isCrossfading: Bool { waitingMix != nil || fadeTask != nil || (outputSuspended && fadingIn != nil) }
  public var playingDeckCount: Int { allDecks.filter(\.isPlaying).count }
  /// The mix needs somewhere to travel between.
  public var hasTracks: Bool { !pools.isEmpty }

  private var activeDeck: DJDeck? { activeIsA ? deckA : deckB }
  private var idleDeck: DJDeck? { activeIsA ? deckB : deckA }
  private var allDecks: [DJDeck] {
    var seen = Set<ObjectIdentifier>()
    return ([deckA, deckB].compactMap { $0 } + carryDecks).filter {
      seen.insert(ObjectIdentifier($0)).inserted
    }
  }

  private func setGain(_ gain: Float, for deck: DJDeck?) {
    guard let deck else { return }
    deck.mixGain = max(0, min(1, gain))
    deck.volume = (isMuted ? 0 : masterVolume) * resultGain * deck.mixGain
  }

  private func refreshVolumes() {
    for deck in allDecks { deck.volume = (isMuted ? 0 : masterVolume) * resultGain * deck.mixGain }
  }

  private func retiringLayers(for decks: [DJDeck]) -> [OutgoingLayer] {
    let now = ProcessInfo.processInfo.systemUptime
    return decks.map { deck in
      let previous = fadeIsLevelEntry ? outgoingMix.first(where: { $0.deck === deck }) : nil
      return OutgoingLayer(deck: deck, gain: deck.mixGain, startedAt: now, deadline: previous?.deadline ?? now + Fade.levelEntry)
    }
  }

  public func load(soundtracks: [String: [URL]], catalogueRoot: URL? = nil) {
    pools = soundtracks.filter { !$0.value.isEmpty }
    if self.catalogueRoot != catalogueRoot || alignmentCatalogue == nil {
      alignmentCatalogue = catalogueRoot.flatMap { MusicAlignmentCatalogue.load(at: $0) }
    }
    self.catalogueRoot = catalogueRoot
    timingCatalogue = catalogueRoot.flatMap { MusicTimingCatalogue.load(at: $0) }
    availableURLs = [:]
    for url in pools.values.flatMap({ $0 }).sorted(by: { $0.path < $1.path }) {
      if let path = relativePath(url), availableURLs[path] == nil { availableURLs[path] = url }
    }
    availablePaths = Set(availableURLs.keys)
    let libraryRoots = MusicLibrary.installedRoots()
    installedTiming = [:]
    for root in libraryRoots { installedTiming[root] = MusicTimingCatalogue.load(at: root) }
    let roots = [catalogueRoot].compactMap { $0 } + libraryRoots
    catalogue = SoundtrackCatalogue.merged(roots.compactMap { SoundtrackCatalogue.load(at: $0) },
                                           availablePaths: availablePaths)
  }

  private func relativePath(_ url: URL) -> String? {
    SoundtrackPlayer.cataloguePath(url, root: catalogueRoot)
  }

  @discardableResult
  public func startDownloadedTrack(attempt: UUID, matching trackID: String?, enabled: Bool = true) -> Bool {
    let canPlay = enabled && !isMuted && ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted"
    return MusicLibrary.startDownloadHighlight(attempt: attempt, matching: trackID, enabled: canPlay) { url in
      startLevel(url: url, identity: attempt.uuidString + ":download")
    }
  }

  @discardableResult
  public func startJourney(trackID: String, cycle: Int, identity: String, fallback: URL? = nil,
                           includeAlternates: Bool = true) -> Bool {
    startJourney(trackID: trackID, cycle: cycle, identity: identity, fallback: fallback,
                 includeAlternates: includeAlternates, showcaseIndex: nil)
  }

  /// Resolve a composition once per level from the caller's score position.
  @discardableResult
  public func startJourney(trackID: String, cycle: Int, identity: String, fallback: URL? = nil,
                           includeAlternates: Bool, showcaseIndex: Int?) -> Bool {
    journeyCycle = cycle
    allowCelebrationAlternates = includeAlternates
    if includeAlternates, let showcaseIndex,
       let pick = catalogue?.showcase(trackID: trackID, index: showcaseIndex, availablePaths: availablePaths),
       let url = availableURLs[pick.path], FileManager.default.isReadableFile(atPath: url.path),
       startLevel(url: url, identity: identity) { return true }
    let selected = catalogue?.select(trackID: trackID, cycle: cycle,
      availablePaths: availablePaths, includeAlternates: includeAlternates)
    guard let url = selected.flatMap({ availableURLs[$0.path] }) ?? fallback,
          FileManager.default.isReadableFile(atPath: url.path) else { return false }
    return startLevel(url: url, identity: identity)
  }

  /// Starts the mix, or leaves it alone when it is already running.
  public func start() {
    // A suspended or crossfading deck may not report isPlaying yet (the engine
    // starts asynchronously), so treat those states as already running too.
    guard !vinylStopping else { return }
    if vinylHeld { vinylRelease(); return }
    guard !pools.isEmpty, !outputSuspended, fadeTask == nil,
          activeDeck == nil || activeDeck?.isPlaying != true else { return }
    guard let first = pickTrack(avoiding: nil) else { return }
    cancelWaitingMix()
    // A deck can be left behind in the other slot when a crossfade was
    // interrupted before it finished (a level ending mid-fade, for example).
    // Clear both decks before starting fresh, or the old one can resurface
    // later - resumed by a later suspend/resume cycle - and play alongside
    // the new track.
    deckA?.stop()
    deckB?.stop()
    carryDecks.forEach { $0.stop() }
    carryDecks = []
    outgoingMix = []
    deckB = nil
    resumeDeckA = false
    resumeDeckB = false
    resumeCarry = []
    deckA = makeDeck(first.url)
    activeIsA = true
    currentPool = first.pool
    currentURL = first.url
    setGain(1, for: deckA)
    deckA?.play()
    announce(first.url)
  }

  /// Level entry owns track selection. Repeated UI refreshes leave it playing.
  @discardableResult
  public func startLevel(url: URL, identity: String, continuingFrom source: SourceClock? = nil) -> Bool {
    guard identity != levelIdentity else { return true }
    guard FileManager.default.isReadableFile(atPath: url.path) else { return false }
    let canonicalURL = url.resolvingSymlinksInPath().standardizedFileURL
    if !vinylStopping && !vinylHeld && !outputSuspended,
       let continuing = allDecks.first(where: {
         $0.url.resolvingSymlinksInPath().standardizedFileURL == canonicalURL && $0.isPlaying
       }) {
      cancelWaitingMix()
      if fadeTask != nil {
        if fadingIn !== continuing || !fadeIsLevelEntry { retargetFade(to: continuing) }
      } else {
        keepPlaying(continuing)
      }
      levelIdentity = identity
      resetLevel()
      // The same recording or module keeps its original opening. A new level
      // does not restart the song or impose another opening hold.
      levelOpeningHoldEndSourceSeconds = selectedOpeningHold(for: continuing)
      return true
    }
    guard let selected = makeDeck(url) else { return false }
    if outputSuspended { pendingLevel = (url, identity); return true }
    if vinylStopping {
      // The braking record finishes first. Its release starts this track.
      vinylPending = (url, identity)
      resetLevel()
      return true
    }
    if vinylHeld {
      setGain(1, for: selected)
      guard selected.play() else { selected.stop(); return false }
      vinylHeld = false
      allDecks.forEach { $0.stop() }
      carryDecks = []
      outgoingMix = []
      deckA = selected; deckB = nil; activeIsA = true; currentURL = url
      currentPool = url.deletingLastPathComponent().lastPathComponent
      vinylRamp.run(.start, apply: { selected.setVinyl(rate: $0, gain: $1) }) { selected.setVinyl(rate: 1, gain: 1) }
      announce(url)
      levelIdentity = identity
      resetLevel()
      levelOpeningHoldEndSourceSeconds = selectedOpeningHold(for: selected)
      return true
    }
    if isPlaying {
      if !crossfade(seconds: Fade.levelEntry, destination: url, prepared: selected, immediate: true) {
        guard let continuing = audibleDeck, sameComposition(continuing.url, url) else { return false }
        cancelWaitingMix()
        levelIdentity = identity
        resetLevel()
        levelOpeningHoldEndSourceSeconds = selectedOpeningHold(for: continuing)
        return true
      }
    } else {
      clearLegacyMix()
      let offset = source.flatMap { prepareLegacyHandoff(from: $0, to: selected) }
      if let source, offset == nil, sameComposition(source.url, url) { return false }
      cancelWaitingMix()
      fadeTask?.cancel()
      fadeGeneration += 1
      fadeTask = nil
      fadingIn = nil
      fadingOut = nil
      tempoRamp = nil
      fadeIsLevelEntry = false
      fadeBass = true
      allDecks.forEach { $0.stop() }
      carryDecks = []
      outgoingMix = []
      setGain(1, for: selected)
      let launch = legacyMix.map { mix in
        { mix.tempo.passage?.position(matching: mix.timing.position(at: mix.source.position())) }
      }
      guard selected.play(from: offset, positionAtLaunch: launch) else {
        clearLegacyMix()
        selected.stop()
        deckA = nil; deckB = nil; currentURL = nil; currentPool = nil
        return false
      }
      legacyAlignedDeck = offset == nil ? nil : selected
      deckA = selected; deckB = nil; activeIsA = true; currentURL = url
      currentPool = url.deletingLastPathComponent().lastPathComponent
      announce(url)
    }
    levelIdentity = identity
    resetLevel()
    levelOpeningHoldEndSourceSeconds = selectedOpeningHold(for: selected)
    return true
  }
  private var levelIdentity: String?
  private var pendingLevel: (url: URL, identity: String)?

  private func openingHoldEnd(for deck: DJDeck) -> Double {
    let minimum = deck.sourceSeconds + Opening.minimumSourceSeconds
    guard let timing = deck.timing, timing.supportsBarMixing,
          timing.downbeats.count > Opening.measuredBars else { return minimum }
    return max(minimum, timing.downbeats[Opening.measuredBars])
  }

  private func selectedOpeningHold(for deck: DJDeck) -> Double {
    if let hold = deck.openingHoldEndSourceSeconds { return hold }
    let hold = openingHoldEnd(for: deck)
    deck.openingHoldEndSourceSeconds = hold
    return hold
  }

  private func retargetFade(to deck: DJDeck) {
    let otherDecks = allDecks.filter { $0 !== deck && $0.isPlaying }
    guard !otherDecks.isEmpty else { keepPlaying(deck); return }
    let originalGain = deck.mixGain
    let layers = retiringLayers(for: otherDecks)
    fadeTask?.cancel()
    fadeGeneration += 1
    let generation = fadeGeneration
    let primaryOutgoing = otherDecks.max(by: { $0.mixGain < $1.mixGain })!
    outgoingMix = layers
    incomingStartGain = originalGain
    carryDecks = otherDecks.filter { $0 !== primaryOutgoing }
    deckA = primaryOutgoing
    deckB = deck
    activeIsA = false
    fadingOut = primaryOutgoing
    fadingIn = deck
    tempoRamp = nil
    fadeIsLevelEntry = true
    fadeBass = false
    deck.setMixBass(0)
    otherDecks.forEach { $0.setMixBass(0) }
    currentURL = deck.url
    currentPool = deck.url.deletingLastPathComponent().lastPathComponent
    announce(deck.url)
    let position = originalGain < 0.08 ? 0.08 : 0
    applyFade(position: position)
    runLevelEntryFade(from: position, generation: generation)
  }

  private func runLevelEntryFade(from position: Double, generation: Int) {
    let duration = Fade.levelEntry
    fadeTask = Task { @MainActor [weak self] in
      var elapsed = duration * position
      var last = ProcessInfo.processInfo.systemUptime
      while elapsed < duration, !Task.isCancelled {
        do { try await Task.sleep(nanoseconds: UInt64(Fade.step * 1_000_000_000)) }
        catch { return }
        guard !Task.isCancelled, self?.fadeGeneration == generation else { return }
        if self?.fadePosition == 0, let error = self?.currentPhaseError(), abs(error) > 0.14 {
          self?.settleInterruptedFade()
          if let restored = self?.currentURL { self?.announce(restored) }
          return
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { last = now }
        if self?.outputSuspended == true { continue }
        elapsed += now - last
        self?.applyFade(position: min(1, elapsed / duration))
      }
      guard !Task.isCancelled, self?.fadeGeneration == generation else { return }
      self?.finishFade()
    }
  }

  private func keepPlaying(_ deck: DJDeck) {
    fadeTask?.cancel()
    fadeGeneration += 1
    fadeTask = nil
    fadingIn = nil
    fadingOut = nil
    tempoRamp = nil
    outgoingMix = []
    incomingStartGain = 0
    fadeIsLevelEntry = false
    allDecks.filter { $0 !== deck }.forEach { $0.stop() }
    carryDecks = []
    deckA = deck
    deckB = nil
    activeIsA = true
    deck.setMixBass(0)
    deck.matchTempo(1, base: playbackRate)
    setGain(1, for: deck)
    currentURL = deck.url
    currentPool = deck.url.deletingLastPathComponent().lastPathComponent
  }

  // MARK: - Vinyl

  private let vinylRamp = VinylRamp()
  private var vinylStopping = false
  private var vinylHeld = false
  private var vinylPending: (url: URL, identity: String)?
  private var vinylReleaseRequested = false
  private var vinylIdentity: String?

  /// Brakes the level track like a record stopped by hand.
  ///
  /// A retry calls this. `vinylRelease()` lets the track run on from the
  /// finger hold. A `startLevel` releases its own track instead, even when
  /// the attempt keeps the same identity.
  public func vinylStop() {
    guard !outputSuspended, !vinylStopping, !vinylHeld else { return }
    cancelWaitingMix()
    fadeTask?.cancel()
    fadeGeneration += 1
    finishFade()
    guard let deck = activeDeck, deck.isPlaying else { return }
    idleDeck?.stop()
    if activeIsA { deckB = nil } else { deckA = nil }
    vinylIdentity = levelIdentity
    levelIdentity = nil
    vinylStopping = true
    vinylRamp.run(.stop, apply: { deck.setVinyl(rate: $0, gain: $1) }) { [weak self] in
      guard let self else { return }
      self.vinylStopping = false
      let release = self.vinylReleaseRequested
      self.vinylReleaseRequested = false
      // A resting record keeps turning silently at the slowest speed.
      self.vinylHeld = true
      if let pending = self.vinylPending {
        self.vinylPending = nil
        self.levelIdentity = nil
        self.startLevel(url: pending.url, identity: pending.identity)
      } else if release {
        self.vinylRelease()
      }
    }
  }

  /// Lets a braked track run on from the finger hold.
  public func vinylRelease() {
    if vinylStopping { vinylReleaseRequested = true; return }
    guard vinylHeld, let deck = activeDeck else { return }
    vinylHeld = false
    if levelIdentity == nil { levelIdentity = vinylIdentity }
    vinylRamp.run(.start, apply: { deck.setVinyl(rate: $0, gain: $1) }) { deck.setVinyl(rate: 1, gain: 1) }
  }

  private func resetVinyl() {
    vinylRamp.cancel()
    vinylStopping = false
    vinylHeld = false
    vinylPending = nil
    vinylReleaseRequested = false
  }

  /// A new level, so every cue may happen again.
  public func resetLevel() {
    director.reset()
  }

  public func setCelebrationAlternates(_ enabled: Bool) { allowCelebrationAlternates = enabled }

  /// Lift a legacy deck's composition without restarting its original recording.
  public func startCelebration(after url: URL, identity: String, sourceClock: SourceClock? = nil) -> Bool {
    guard isPlaying || sourceClock != nil, let path = relativePath(url),
          let variant = celebrationVersion(path: path, source: timingEntry(for: url),
            position: sourceClock?.position() ?? 0, rate: sourceClock?.rate ?? 1, maximumWait: 0),
          let selected = availableURLs[variant.path] else { return false }
    if let sourceClock {
      guard let outgoing = timingEntry(for: url), let incoming = timingEntry(for: selected),
            matchedPassage(from: outgoing, to: incoming, at: sourceClock.position(),
              rate: sourceClock.rate, duration: Fade.phrase + 0.12) != nil else { return false }
    }
    guard startLevel(url: selected, identity: identity, continuingFrom: sourceClock) else { return false }
    _ = director.cue(for: .init(didWin: true, isComplete: true))
    return true
  }

  /// Reaching the rescue target allows one musical transition.
  public func updateTelemetry(_ telemetry: AdaptiveDJEngine.Telemetry) {
    guard isPlaying, !outputSuspended else { return }
    guard let cue = director.cue(for: telemetry) else { return }
    _ = crossfade(seconds: Fade.phrase, victory: cue.reason == .won, failure: cue.reason == .lost,
                  immediate: cue.timing == .immediate)
  }

  // MARK: - Decks

  private var nukeAmount: Float = 0
  public func setNukeAmount(_ amount: Float) {
    nukeAmount = amount
    allDecks.forEach { $0.setNukeAmount(amount) }
  }
  var resultFilter: Float = 0 { didSet { allDecks.forEach { $0.setResultFilter(resultFilter) } } }

  private func timingEntry(for url: URL) -> MusicTimingCatalogue.Entry? {
    if let location = SoundtrackPlayer.installedLocation(for: url),
       let entry = installedTiming[location.root]?.entry(path: location.path) { return entry }
    return relativePath(url).flatMap { timingCatalogue?.entry(path: $0) }
  }

  private func verifiedTiming(for url: URL) -> MusicTimingCatalogue.Entry? {
    guard let candidate = timingEntry(for: url), (try? MusicLibrary.hash(url)) == candidate.expectedSHA256
    else { return nil }
    return candidate
  }

  private func makeDeck(_ url: URL) -> DJDeck? {
    let role = relativePath(url).flatMap { catalogue?.entry(path: $0)?.track.role }
    let repeats = !["victory", "failure", "cue", "medal", "milestone"].contains(role ?? "")
    let deck = DJDeck(url, repeats: repeats, timing: verifiedTiming(for: url),
      rhythmURL: MusicLibrary.rhythmURL(for: url, musicRoot: catalogueRoot), enhancements: enhancements,
      profile: SoundtrackPlayer.playbackProfile(for: url, musicRoot: catalogueRoot))
    deck?.setBaseRate(playbackRate)
    deck?.setSpeedPitch(speedPitch)
    deck?.setNukeAmount(nukeAmount)
    deck?.setResultFilter(resultFilter)
    return deck
  }

  /// Apply the shared MOD mix to every deck and all later tracks.
  public func setEnhancements(_ value: ProTrackerEnhancements) {
    guard enhancements != value else { return }
    enhancements = value
    allDecks.forEach { $0.setEnhancements(value) }
  }

  /// Scratch every audible layer of the current mix at its existing gain.
  public func playRewind() {
    guard !isMuted, masterVolume > 0 else { return }
    allDecks.filter { $0.mixGain > 0 }.forEach { $0.playRewind() }
  }

  public func setPlaybackRate(_ value: Double) {
    playbackRate = Float(min(1, max(0.5, value)))
    allDecks.forEach { $0.setBaseRate(playbackRate) }
  }

  public func setSpeedPitch(_ cents: Double) {
    speedPitch = cents
    allDecks.forEach { $0.setSpeedPitch(cents) }
  }

  private func pickTrack(avoiding pool: String?, victory: Bool = false, failure: Bool = false) -> (pool: String, url: URL)? {
    guard let catalogue else { return nil }
    let variant: SoundtrackCatalogue.Variant?
    if victory || failure {
      guard let currentURL, let path = relativePath(currentURL) else { return nil }
      if victory {
        let reference = audibleDeck
        variant = celebrationVersion(path: path, source: reference?.timing, position: reference?.sourceSeconds ?? 0,
          rate: Double(reference?.playbackRate ?? 1))
      } else {
        variant = catalogue.result(won: false, currentPath: path, availablePaths: availablePaths)
      }
    } else {
      variant = catalogue.select(trackID: "classic.cancan", cycle: 0, availablePaths: availablePaths)
    }
    guard let variant, !victory || variant.path != currentURL.flatMap({ relativePath($0) }) else { return nil }
    guard let url = availableURLs[variant.path] ?? catalogueRoot?.appendingPathComponent(variant.path),
          FileManager.default.isReadableFile(atPath: url.path) else { return nil }
    return (url.deletingLastPathComponent().lastPathComponent, url)
  }

  /// A manual change uses the same beat-matched mix as an automatic transition.
  @discardableResult
  public func shuffle(scope: SoundtrackCatalogue.ShuffleScope, fallbackTrackID: String? = nil) -> Bool {
    guard !isMuted, !outputSuspended, !vinylHeld, !vinylStopping, activeDeck != nil,
          let currentURL, let catalogue else { return false }
    let candidates = catalogue.shuffledVariants(currentPath: relativePath(currentURL) ?? "",
      scope: scope, availablePaths: availablePaths, fallbackTrackID: fallbackTrackID, recentTrackIDs: recentShuffleTrackIDs)
    let reference = audibleDeck
    let composition = relativePath(currentURL).flatMap { catalogue.entry(path: $0)?.track.id } ?? fallbackTrackID
    let ordered = scope == .sameTrack ? preferAligned(candidates, source: reference?.timing,
      position: reference?.sourceSeconds ?? 0, rate: Double(reference?.playbackRate ?? 1),
      maximumWait: Fade.maximumPhraseWait) : candidates
    for variant in ordered {
      guard let destination = availableURLs[variant.path], destination.standardizedFileURL != currentURL.standardizedFileURL,
            FileManager.default.isReadableFile(atPath: destination.path) else { continue }
      if let composition, catalogue.entry(path: variant.path)?.track.id == composition, reference?.timing == nil { continue }
      if crossfade(seconds: Fade.phrase, destination: destination) {
        rememberShuffle(variant, scope: scope, catalogue: catalogue)
        return true
      }
    }
    return false
  }

  /// The caller fades its existing legacy player into this deck without changing preferences.
  @discardableResult
  public func shuffle(from source: URL, scope: SoundtrackCatalogue.ShuffleScope, identity: String,
                      fallbackTrackID: String? = nil, sourceClock: SourceClock? = nil) -> Bool {
    guard !isMuted, !outputSuspended, !vinylHeld, !vinylStopping, let catalogue else { return false }
    if activeDeck != nil { return shuffle(scope: scope, fallbackTrackID: fallbackTrackID) }
    let candidates = catalogue.shuffledVariants(currentPath: relativePath(source) ?? "",
      scope: scope, availablePaths: availablePaths, fallbackTrackID: fallbackTrackID, recentTrackIDs: recentShuffleTrackIDs)
    let composition = relativePath(source).flatMap { catalogue.entry(path: $0)?.track.id } ?? fallbackTrackID
    let sourceTiming = sourceClock.flatMap { _ in verifiedTiming(for: source) }
    let ordered = scope == .sameTrack && sourceClock != nil ? preferAligned(candidates, source: sourceTiming,
      position: sourceClock?.position() ?? 0, rate: sourceClock?.rate ?? 1, maximumWait: 0) : candidates
    for variant in ordered {
      guard let url = availableURLs[variant.path], url.resolvingSymlinksInPath() != source.resolvingSymlinksInPath() else { continue }
      if let composition, catalogue.entry(path: variant.path)?.track.id == composition, sourceTiming == nil { continue }
      if startLevel(url: url, identity: identity + ":shuffle:" + UUID().uuidString, continuingFrom: sourceClock) {
        rememberShuffle(variant, scope: scope, catalogue: catalogue)
        return true
      }
    }
    return false
  }

  private var audibleDeck: DJDeck? { allDecks.filter(\.isPlaying).max { $0.mixGain < $1.mixGain } }

  private func sameComposition(_ first: URL, _ second: URL) -> Bool {
    guard let catalogue, let a = relativePath(first), let b = relativePath(second),
          let composition = catalogue.entry(path: a)?.track.id else { return false }
    return catalogue.entry(path: b)?.track.id == composition
  }

  private func celebrationVersion(path: String, source: MusicTimingCatalogue.Entry?, position: Double,
                                  rate: Double, maximumWait: Double = Fade.maximumPhraseWait) -> SoundtrackCatalogue.Variant? {
    let versions = catalogue?.celebrationVersions(currentPath: path, cycle: journeyCycle,
      availablePaths: availablePaths, includeAlternates: allowCelebrationAlternates) ?? []
    return preferAligned(versions, source: source, position: position, rate: rate, maximumWait: maximumWait).first
  }

  private func preferAligned(_ candidates: [SoundtrackCatalogue.Variant], source: MusicTimingCatalogue.Entry?,
                             position: Double, rate: Double, maximumWait: Double) -> [SoundtrackCatalogue.Variant] {
    guard let source, alignmentCatalogue != nil else { return candidates }
    var aligned: [SoundtrackCatalogue.Variant] = []
    var upcoming: [SoundtrackCatalogue.Variant] = []
    var others: [SoundtrackCatalogue.Variant] = []
    for candidate in candidates {
      if let url = availableURLs[candidate.path], let timing = timingEntry(for: url),
         let match = matchedPassage(from: source, to: timing, at: position, rate: rate, duration: Fade.phrase + 0.12,
                                    maximumWait: maximumWait) {
        if match.sourcePosition == source.position(at: position) { aligned.append(candidate) }
        else { upcoming.append(candidate) }
      } else {
        others.append(candidate)
      }
    }
    return aligned + upcoming + others
  }

  private func prepareLegacyHandoff(from source: SourceClock, to incoming: DJDeck) -> Double? {
    guard let outgoingTiming = verifiedTiming(for: source.url), let incomingTiming = incoming.timing else { return nil }
    let seconds = source.position()
    guard let match = matchedPassage(from: outgoingTiming, to: incomingTiming, at: seconds,
      rate: source.rate, duration: Fade.phrase + 0.12) else { return nil }
    let passage = match.passage
    guard let offset = passage.position(matching: match.sourcePosition),
      let tempo = TempoRamp(sourceRate: source.rate / Double(playbackRate), incomingPerOutgoing: passage.rate,
        passage: passage) else { return nil }
    incoming.matchTempo(Float(tempo.initialIncomingRatio), base: playbackRate)
    legacyMix = LegacyMix(source: source, timing: outgoingTiming, tempo: tempo)
    return offset
  }

  public func updateLegacyHandoff(position: Double) {
    guard (0...1).contains(position), !outputSuspended, let deck = legacyAlignedDeck, deck === activeDeck, var mix = legacyMix,
          let setTempo = mix.source.setTempo else { return }
    let error = phaseError(for: mix.tempo.passage, from: mix.timing.position(at: mix.source.position()), to: deck)
    let rates = mix.tempo.ratios(at: position, error: error, baseRate: Double(playbackRate))
    setTempo(rates.outgoing, Double(playbackRate))
    deck.matchTempo(Float(rates.incoming), base: playbackRate)
    legacyMix = mix
  }

  private func clearLegacyMix() {
    if let mix = legacyMix { mix.source.setTempo?(1, mix.tempo.sourceRate * Double(playbackRate)) }
    legacyMix = nil
    legacyAlignedDeck = nil
  }

  public func finishLegacyHandoff() {
    if let deck = legacyAlignedDeck, deck === activeDeck, !isCrossfading { deck.releaseTempo() }
    clearLegacyMix()
  }

  private func rememberShuffle(_ variant: SoundtrackCatalogue.Variant, scope: SoundtrackCatalogue.ShuffleScope,
                               catalogue: SoundtrackCatalogue) {
    guard scope == .allTracks, let trackID = catalogue.entry(path: variant.path)?.track.id else { return }
    recentShuffleTrackIDs.removeAll { $0 == trackID }
    recentShuffleTrackIDs.append(trackID)
    if recentShuffleTrackIDs.count > 8 { recentShuffleTrackIDs.removeFirst() }
  }

  private func matchedPassage(from outgoing: MusicTimingCatalogue.Entry, to incoming: MusicTimingCatalogue.Entry,
                              at sourceSeconds: Double, rate: Double, duration: Double,
                              maximumWait: Double = 0) -> MusicAlignmentCatalogue.Match? {
    guard let catalogue, let sourceID = catalogue.entry(path: outgoing.path)?.track.id,
          catalogue.entry(path: incoming.path)?.track.id == sourceID else { return nil }
    return alignmentCatalogue?.match(from: outgoing, to: incoming,
      at: outgoing.position(at: sourceSeconds), outgoingRate: rate, incomingNativeRate: Double(playbackRate),
      duration: duration, maximumWait: maximumWait)
  }

  private func cancelWaitingMix() {
    phraseTask?.cancel()
    phraseTask = nil
    waitingMix = nil
  }

  private func runWaitingMix() {
    guard let waiting = waitingMix, let timing = waiting.source.timing else { return }
    phraseTask = Task { @MainActor [weak self] in
      let deadline = ProcessInfo.processInfo.systemUptime + Fade.maximumPhraseWait
      while !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline {
        guard let self, self.audibleDeck === waiting.source else { break }
        if timing.position(at: waiting.source.sourceSeconds) >= waiting.passageStart,
           self.crossfade(seconds: waiting.seconds, destination: waiting.deck.url, prepared: waiting.deck,
                          immediate: true, allowWaiting: false) { return }
        do { try await Task.sleep(nanoseconds: UInt64(Fade.step * 1_000_000_000)) } catch { return }
      }
      if !Task.isCancelled { self?.cancelWaitingMix() }
    }
  }

  /// Brings the next track up as the current one goes down.
  ///
  /// The two curves are equal power rather than linear, so the middle of the
  /// change does not sag. A linear pair sounds like a dip.
  @discardableResult
  private func crossfade(seconds: Double, victory: Bool = false, failure: Bool = false,
                         destination: URL? = nil, prepared: DJDeck? = nil, immediate: Bool = false,
                         allowWaiting: Bool = true) -> Bool {
    guard let next = destination.map({ (pool: $0.deletingLastPathComponent().lastPathComponent, url: $0) }) ?? pickTrack(avoiding: currentPool, victory: victory, failure: failure), let incoming = prepared ?? makeDeck(next.url) else {
      return false
    }
    let reference = audibleDeck
    var tempo: TempoRamp?
    var incomingPosition: Double?
    var positionAtLaunch: (() -> Double?)?
    if let reference, sameComposition(reference.url, incoming.url) {
      guard let outgoingTiming = reference.timing, let incomingTiming = incoming.timing else { return false }
      let sourcePosition = reference.sourceSeconds
      guard let match = matchedPassage(from: outgoingTiming, to: incomingTiming, at: sourcePosition,
        rate: Double(reference.playbackRate), duration: seconds + 0.12,
        maximumWait: allowWaiting ? Fade.maximumPhraseWait : 0) else { return false }
      if match.sourcePosition > outgoingTiming.position(at: sourcePosition) {
        cancelWaitingMix()
        waitingMix = WaitingMix(deck: incoming, source: reference, seconds: seconds, passageStart: match.sourcePosition)
        runWaitingMix()
        return true
      }
      let passage = match.passage
      tempo = TempoRamp(sourceRate: Double(reference.playbackRate) / Double(playbackRate),
                       incomingPerOutgoing: passage.rate, passage: passage)
      guard tempo != nil, let position = passage.position(matching: match.sourcePosition) else { return false }
      incomingPosition = position
      positionAtLaunch = {
        passage.position(matching: outgoingTiming.position(at: reference.sourceSeconds))
      }
    }
    let startNow = immediate || incomingPosition != nil
    if startNow {
      setGain(0, for: incoming)
      if let tempo {
        incoming.matchTempo(Float(tempo.initialIncomingRatio), base: playbackRate)
      }
      guard incoming.play(from: incomingPosition, positionAtLaunch: positionAtLaunch) else { incoming.stop(); return false }
    }
    cancelWaitingMix()
    let oldMix = startNow ? allDecks.filter(\.isPlaying) : []
    let oldLayers = startNow ? retiringLayers(for: oldMix) : []
    fadeTask?.cancel()
    fadeGeneration += 1
    let generation = fadeGeneration
    if startNow {
      let primaryOutgoing = reference
      outgoingMix = oldLayers
      incomingStartGain = 0
      carryDecks = oldMix.filter { $0 !== primaryOutgoing }
      deckA = primaryOutgoing
      deckB = incoming
      activeIsA = false
      fadingOut = primaryOutgoing
    } else {
      settleInterruptedFade()
      fadingOut = activeDeck
      outgoingMix = []
      incomingStartGain = 0
    }
    fadingIn = incoming
    fadePosition = 0
    fadeIsLevelEntry = startNow
    fadeBass = !startNow
    tempoRamp = tempo
    clearLegacyMix()
    setGain(0, for: incoming)
    fadingOut?.holdTempo()
    incoming.setMixBass(startNow ? 0 : -18)
    if startNow {
      _ = selectedOpeningHold(for: incoming)
      currentPool = next.pool
      currentURL = next.url
      announce(next.url)
      let position = tempo == nil ? 0.08 : 0
      applyFade(position: position)
      runLevelEntryFade(from: position, generation: generation)
      return true
    }

    let outgoingBeat = fadingOut?.beatInfo
    let incomingBeat = incoming.beatInfo
    var beatDelay = min(1, outgoingBeat?.delay ?? 0)
    if let outgoing = fadingOut, let outgoingBeat, let incomingBeat {
      let sourceRate = Double(outgoing.playbackRate / playbackRate)
      tempoRamp = TempoRamp(sourceRate: sourceRate, incomingPerOutgoing: outgoingBeat.bpm / incomingBeat.bpm / sourceRate)
    }
    incoming.matchTempo(Float(tempoRamp?.initialIncomingRatio ?? 1), base: playbackRate)
    var duration = seconds
    var preRoll = 0.0
    if let outgoing = fadingOut, let grid = outgoing.timing, let incomingGrid = incoming.timing,
       let plan = grid.barTransition(to: incomingGrid, at: outgoing.sourceSeconds,
         outgoingRate: Double(outgoing.playbackRate), incomingRate: Double(incoming.playbackRate), minimumDuration: seconds) {
      beatDelay = plan.delay
      preRoll = plan.preRoll
      let startRate = Double(outgoing.playbackRate / playbackRate)
      let endRate = tempoRamp?.finalOutgoingRatio ?? startRate
      duration = plan.duration * 2 * startRate / (startRate + endRate)
    }
    if activeIsA { deckB = incoming } else { deckA = incoming }
    activeIsA.toggle()
    currentPool = next.pool
    currentURL = next.url
    announce(next.url)

    // The fade runs on the main actor, because a deck is not safe to touch
    // from anywhere else.
    fadeTask = Task { @MainActor [weak self] in
      var delay = beatDelay
      var delayTime = ProcessInfo.processInfo.systemUptime
      while delay > 0, !Task.isCancelled {
        do { try await Task.sleep(nanoseconds: UInt64(Fade.step * 1_000_000_000)) } catch { return }
        let now = ProcessInfo.processInfo.systemUptime
        if self?.outputSuspended != true { delay -= now - delayTime }
        delayTime = now
      }
      guard !Task.isCancelled, self?.fadeGeneration == generation else { return }
      while self?.outputSuspended == true {
        do { try await Task.sleep(nanoseconds: UInt64(Fade.step * 1_000_000_000)) } catch { return }
      }
      guard !Task.isCancelled, self?.fadeGeneration == generation else { return }
      guard incoming.play() else {
        self?.settleInterruptedFade()
        if let restored = self?.currentURL { self?.announce(restored) }
        return
      }
      _ = self?.selectedOpeningHold(for: incoming)
      // Let a short pickup play silently so the fade starts on both downbeats.
      var pickup = preRoll
      var pickupTime = ProcessInfo.processInfo.systemUptime
      while pickup > 0, !Task.isCancelled {
        do { try await Task.sleep(nanoseconds: UInt64(Fade.step * 1_000_000_000)) } catch { return }
        guard self?.fadeGeneration == generation else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if self?.outputSuspended != true { pickup -= now - pickupTime }
        pickupTime = now
      }
      // Measure the clock, not the callbacks. A delayed main actor must not
      // stretch the fade, and suspended time must not advance it.
      var elapsed = 0.0
      var last = ProcessInfo.processInfo.systemUptime
      while elapsed < duration, !Task.isCancelled {
        do { try await Task.sleep(nanoseconds: UInt64(Fade.step * 1_000_000_000)) }
        catch { return }
        guard !Task.isCancelled, self?.fadeGeneration == generation else { return }
        let now = ProcessInfo.processInfo.systemUptime
        defer { last = now }
        if self?.outputSuspended == true { continue }
        elapsed += now - last
        self?.applyFade(position: min(1, elapsed / duration))
      }
      guard !Task.isCancelled, self?.fadeGeneration == generation else { return }
      self?.finishFade()
    }
    return true
  }

  /// Equal-power curves rather than linear ones. A linear pair sags in the
  /// middle of the change and sounds like a dip.
  private func applyFade(position: Double) {
    fadePosition = position
    if position > 0 { applyTempoRamp(position: position) }
    let incomingGain = sin(Float(position) * .pi / 2)
    let outgoingGain = cos(Float(position) * .pi / 2)
    if fadeIsLevelEntry {
      let now = ProcessInfo.processInfo.systemUptime
      for item in outgoingMix {
        let remaining = max(0.001, item.deadline - item.startedAt)
        let progress = min(1, max(0, (now - item.startedAt) / remaining))
        setGain(item.gain * cos(Float(progress) * .pi / 2), for: item.deck)
        if progress >= 1 { item.deck.stop() }
      }
      let remaining = incomingStartGain * outgoingGain
      setGain(sqrt(remaining * remaining + incomingGain * incomingGain), for: fadingIn)
      return
    }
    if fadeBass {
      fadingIn?.setMixBass(-18 * Float(max(0, 1 - position * 2)))
      fadingOut?.setMixBass(-18 * Float(min(1, position * 2)))
    }
    setGain(incomingGain, for: fadingIn)
    setGain(outgoingGain, for: fadingOut)
  }

  private func phaseError(for passage: MusicAlignmentCatalogue.Passage?, from position: Double, to incoming: DJDeck) -> Double? {
    guard let target = passage?.position(matching: position), let timing = incoming.timing else { return nil }
    return target - timing.position(at: incoming.sourceSeconds)
  }

  private func currentPhaseError() -> Double? {
    guard let passage = tempoRamp?.passage, let outgoing = fadingOut, let timing = outgoing.timing,
          let incoming = fadingIn else { return nil }
    return phaseError(for: passage, from: timing.position(at: outgoing.sourceSeconds), to: incoming)
  }

  /// Both decks move towards the incoming track's native tempo during the fade.
  private func applyTempoRamp(position: Double) {
    guard var tempo = tempoRamp, let outgoing = fadingOut, let incoming = fadingIn else { return }
    let rates = tempo.ratios(at: position, error: currentPhaseError(), baseRate: Double(playbackRate))
    outgoing.matchTempo(Float(rates.outgoing), base: playbackRate)
    incoming.matchTempo(Float(rates.incoming), base: playbackRate)
    tempoRamp = tempo
  }

  private func finishFade() {
    guard let incoming = fadingIn else { return }
    allDecks.filter { $0 !== incoming }.forEach { $0.stop() }
    carryDecks = []
    deckA = incoming
    deckB = nil
    activeIsA = true
    incoming.setMixBass(0)
    incoming.releaseTempo()
    setGain(1, for: incoming)
    fadingIn = nil
    fadingOut = nil
    tempoRamp = nil
    outgoingMix = []
    incomingStartGain = 0
    fadeTask = nil
    fadeIsLevelEntry = false
    fadeBass = true
  }

  private func settleInterruptedFade() {
    guard let outgoing = fadingOut, let incoming = fadingIn else { return }
    let keep = incoming.isPlaying && fadePosition >= 0.5 ? incoming : outgoing
    allDecks.filter { $0 !== keep }.forEach { $0.stop() }
    carryDecks = []
    deckA = keep
    deckB = nil
    activeIsA = true
    keep.setMixBass(0); keep.releaseTempo()
    setGain(1, for: keep)
    currentURL = keep.url
    fadingIn = nil; fadingOut = nil; fadeTask = nil
    tempoRamp = nil
    outgoingMix = []
    incomingStartGain = 0
    fadeIsLevelEntry = false
    fadeBass = true
  }

  private func announce(_ url: URL) {
    currentTrackName = url.deletingPathExtension().lastPathComponent
    onTrackChange?(currentTrackName)
  }

  // MARK: - Levels

  var resultGain: Float = 1 { didSet { refreshVolumes() } }

  public func setVolume(_ volume: Double) {
    masterVolume = Float(min(1, max(0, volume)))
    refreshVolumes()
  }

  public func setMuted(_ muted: Bool) {
    isMuted = muted
    refreshVolumes()
  }

  public func stop() {
    resetVinyl()
    cancelWaitingMix()
    outputSuspended = false
    suspendedAtUptime = nil
    resumeDeckA = false
    resumeDeckB = false
    resumeCarry = []
    fadeTask?.cancel()
    fadeGeneration += 1
    fadeTask = nil
    fadingIn = nil
    fadingOut = nil
    tempoRamp = nil
    fadeIsLevelEntry = false
    allDecks.forEach { $0.stop() }
    deckA = nil
    deckB = nil
    carryDecks = []
    outgoingMix = []
    incomingStartGain = 0
    currentPool = nil
    currentURL = nil
    levelIdentity = nil
    pendingLevel = nil
    clearLegacyMix()
    director.reset()
    levelOpeningHoldEndSourceSeconds = nil
    fadeBass = true
  }

  public func suspendOutput(rhythmOnly: Bool = false, immediately: Bool = false, spinDownDuration: Double? = nil) {
    if immediately {
      resetVinyl()
      allDecks.forEach { $0.setVinyl(rate: 1, gain: 1) }
    }
    allDecks.forEach { $0.cancelRewind() }
    guard immediately || !outputSuspended || rhythmOnly != pauseUsesRhythm else { return }
    if !outputSuspended {
      suspendedAtUptime = ProcessInfo.processInfo.systemUptime
      resumeDeckA = deckA?.isPlaying == true
      resumeDeckB = deckB?.isPlaying == true
      resumeCarry = carryDecks.filter(\.isPlaying)
    }
    outputSuspended = true
    phraseTask?.cancel(); phraseTask = nil
    // Resume rebuilds the fade from its saved position or current beat grid.
    // A suspended fade must not poll the main actor thirty times per second.
    fadeTask?.cancel(); fadeTask = nil
    fadeGeneration += 1
    pauseUsesRhythm = rhythmOnly
    if immediately {
      allDecks.forEach { $0.pause(immediately: true) }
    } else {
      if resumeDeckA { deckA?.pause(rhythmOnly: rhythmOnly, spinDownDuration: spinDownDuration) }
      if resumeDeckB { deckB?.pause(rhythmOnly: rhythmOnly, spinDownDuration: spinDownDuration) }
      resumeCarry.forEach { $0.pause(rhythmOnly: rhythmOnly, spinDownDuration: spinDownDuration) }
    }
  }

  public func resumeOutput() {
    guard outputSuspended else {
      allDecks.forEach { $0.recoverOutput() }
      return
    }
    let interruptedDestination = fadingIn?.url
    let interruptedLevelEntry = fadeIsLevelEntry
    let needsNewAlignment = tempoRamp?.passage != nil && pauseUsesRhythm
    if let suspendedAtUptime {
      let paused = ProcessInfo.processInfo.systemUptime - suspendedAtUptime
      for index in outgoingMix.indices {
        outgoingMix[index].startedAt += paused
        outgoingMix[index].deadline += paused
      }
    }
    suspendedAtUptime = nil
    outputSuspended = false
    pauseUsesRhythm = false
    if let pending = pendingLevel {
      pendingLevel = nil
      cancelWaitingMix()
      // Select from silence before resuming any outgoing track.
      let canonicalURL = pending.url.resolvingSymlinksInPath().standardizedFileURL
      let resumable = [resumeDeckA ? deckA : nil, resumeDeckB ? deckB : nil].compactMap { $0 } + resumeCarry
      let continuing = resumable.first {
        $0.url.resolvingSymlinksInPath().standardizedFileURL == canonicalURL
      }
      resumeDeckA = false
      resumeDeckB = false
      resumeCarry = []
      if let continuing {
        keepPlaying(continuing)
        continuing.play()
      }
      startLevel(url: pending.url, identity: pending.identity)
      return
    }
    if resumeDeckA { deckA?.play() }
    if resumeDeckB { deckB?.play() }
    resumeCarry.forEach { _ = $0.play() }
    resumeDeckA = false
    resumeDeckB = false
    resumeCarry = []
    if interruptedDestination != nil, interruptedLevelEntry, !needsNewAlignment {
      runLevelEntryFade(from: fadePosition, generation: fadeGeneration)
    } else if let destination = interruptedDestination {
      // Rhythm playback and vinyl stops advance the decks differently. Plan
      // again from the audible deck's current grid when play resumes.
      fadeTask?.cancel()
      fadeGeneration += 1
      settleInterruptedFade()
      if currentURL != destination {
        crossfade(seconds: interruptedLevelEntry ? Fade.levelEntry : Fade.phrase,
          destination: destination, immediate: interruptedLevelEntry)
      }
    }
    if phraseTask == nil { runWaitingMix() }
  }
}
#endif
