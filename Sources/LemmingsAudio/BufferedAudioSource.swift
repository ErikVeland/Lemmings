import AVFoundation
import AudioToolbox
import os
import Foundation

/// PCM synthesis runs on a worker. Device callbacks only consume queued buffers.
/// Start with four blocks. Effects add a block after the first device callback.
final class BufferedAudioSource: @unchecked Sendable {
  private final class Batch: @unchecked Sendable {
    let buffers: [AVAudioPCMBuffer]
    // A batch is free when every player has returned its buffer.
    var pending: Int = 0
    init(format: AVAudioFormat, count: Int, frames: Int) {
      buffers = (0..<count).map { _ in
        AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
      }
    }
  }
  // A stop cancels further submissions and waits for the worker before
  // another start can reuse the same buffers.
  private final class EffectsRun: @unchecked Sendable {
    private let lock = NSLock()
    private weak var engine: AVAudioEngine?
    init(_ engine: AVAudioEngine) { self.engine = engine }
    func cancel() { lock.withLock { engine = nil } }
    var activeEngine: AVAudioEngine? { lock.withLock { engine } }
  }
  let nodes: [AVAudioPlayerNode]
  let frames = 512
  let depth = 4
  private let queue: DispatchQueue
  private let effectsWorker: DispatchQueue?
  private var effectsRun: EffectsRun?
  private let format: AVAudioFormat
  private let fill: @Sendable (Int, AVAudioPCMBuffer, Int64) -> Void
  private var generation = 0
  private var running = false
  private var nextFrame: Int64 = 0
  private var startFrame: Int64 = 0
  private var firstBufferSample: AVAudioFramePosition = 0
  private var lastPlayedFrame: Int64 = 0
  private var statistics = AudioBufferStatistics()
  private let positionLock = NSLock()
  private var publishedFrame: Int64 = 0
  private var publishedAt = 0.0
  private var publishedEnd: Int64 = 0
  private var publishedRunning = false

  private func publishPosition(_ frame: Int64, at uptime: Double = ProcessInfo.processInfo.systemUptime) {
    positionLock.lock()
    publishedFrame = frame
    publishedAt = uptime
    publishedEnd = nextFrame
    publishedRunning = running
    positionLock.unlock()
  }
  private let batches: [Batch]
  private var refillsDue = 0
  private var consumedEnd: Int64 = 0
  private var requestedEarly = false
  private var fillsInProgress = 0
  private var reserveSeconds: Double { Double(frames * (depth - 1)) / format.sampleRate }

  init(label: String, format: AVAudioFormat, count: Int = 1,
       fill: @escaping @Sendable (Int, AVAudioPCMBuffer, Int64) -> Void) {
    queue = DispatchQueue(label: label, qos: .userInteractive)
    effectsWorker = count > 1 ? DispatchQueue(label: label + ".fill", qos: .userInteractive) : nil
    self.format = format; self.fill = fill
    nodes = (0..<count).map { _ in AVAudioPlayerNode() }
    // Three blocks can still belong to slower voices. The fourth covers
    // the render quantum that can elapse before the first callback.
    let spares = count > 1 ? depth : 0
    let blockSize = frames
    batches = (0..<(depth + spares)).map { _ in Batch(format: format, count: count, frames: blockSize) }
  }

  // A queued completion can outlive the owner of the audio graph.
  private weak var playbackEngine: AVAudioEngine?

  private func attachedEngine() -> AVAudioEngine? {
    guard let engine = playbackEngine,
          nodes.allSatisfy({ $0.engine === engine }) else { return nil }
    return engine
  }

  private func invalidatePlayback() {
    effectsRun?.cancel()
    effectsRun = nil
    running = false
    generation &+= 1
    publishPosition(lastPlayedFrame)
    // Finish writing the old buffers before another start can reuse them.
    // The worker only sends asynchronous replies to this queue.
    if fillsInProgress > 0 {
      effectsWorker?.sync {}
      nextFrame += Int64(fillsInProgress * frames)
      fillsInProgress = 0
    }
  }

  /// Call after starting the engine. Never hold the synthesis lock.
  func start() {
    queue.sync {
      playbackEngine = nodes.first?.engine
      guard let engine = attachedEngine() else { invalidatePlayback(); return }
      defer { withExtendedLifetime(engine) {} }
      guard !running || !nodes.allSatisfy(\.isPlaying) else { return }
      if running {
        invalidatePlayback()
        for node in nodes { node.stop() }
      }
      generation &+= 1
      running = true
      if effectsWorker != nil { effectsRun = EffectsRun(engine) }
      statistics.starts += 1
      startFrame = nextFrame
      lastPlayedFrame = startFrame
      // Keep the first cue at its original latency. Once playback starts,
      // leave three full blocks even if a callback is one block late.
      refillsDue = nodes.count > 1 ? 1 : 0
      consumedEnd = startFrame
      requestedEarly = false
      for batch in batches { batch.pending = 0 }
      let initial = batches.prefix(depth)
      for batch in initial { prepare(batch) }
      // A bank of effects players can take longer to start than the entire
      // reserve. Arm them before the first player can consume a queued block.
      if nodes.count > 1 { for node in nodes { node.play() } }
      firstBufferSample = nodes.count > 1 || engine.isInManualRenderingMode ? playerSample ?? 0 : 0
      for batch in initial { schedule(batch, token: generation) }
      if nodes.count == 1 { nodes[0].play() }
      publishPosition(currentPlayedFrame ?? lastPlayedFrame)
    }
  }

  func stop() {
    queue.sync { stopOnQueue() }
  }

  func stopAfterPausingEngine() {
    queue.async { self.stopOnQueue() }
  }

  private func stopOnQueue() {
    guard let engine = attachedEngine() else { invalidatePlayback(); return }
    withExtendedLifetime(engine) {
      lastPlayedFrame = currentPlayedFrame ?? lastPlayedFrame
      invalidatePlayback()
      for node in nodes { node.stop() }
    }
  }

  func drain() {
    if let effectsWorker { queue.sync { effectsWorker.sync {} } }
    queue.sync {}
  }
  // UI reads never wait for synthesis, decoding or AVAudioPlayerNode work.
  var playedFrame: Int64 {
    positionLock.lock()
    defer { positionLock.unlock() }
    let elapsed = publishedRunning ? max(0, ProcessInfo.processInfo.systemUptime - publishedAt) : 0
    return min(publishedEnd, publishedFrame + Int64(elapsed * format.sampleRate))
  }
  private var playerSample: AVAudioFramePosition? {
    // Offline rendering can reuse an engine across several players. Use
    // the same engine clock at start and delivery, in source frames.
    if let engine = nodes.first?.engine, engine.isInManualRenderingMode {
      let rate = engine.manualRenderingFormat.sampleRate
      guard rate > 0 else { return nil }
      return Int64((Double(engine.manualRenderingSampleTime) * format.sampleRate / rate).rounded())
    }
    guard let time = nodes.first?.lastRenderTime,
      time.isSampleTimeValid || time.isHostTimeValid,
      let played = nodes[0].playerTime(forNodeTime: time), played.isSampleTimeValid else { return nil }
    return max(0, played.sampleTime)
  }
  private var currentPlayedFrame: Int64? {
    guard running else { return nil }
    return framePosition(for: playerSample)
  }
  private func framePosition(for sample: AVAudioFramePosition?) -> Int64? {
    sample.map { startFrame + max(0, $0 - firstBufferSample) }
  }
  var diagnostics: AudioBufferStatistics { queue.sync { statistics } }

  private func render(_ batch: Batch, at frame: Int64) {
    for (index, buffer) in batch.buffers.enumerated() {
      buffer.frameLength = AVAudioFrameCount(frames)
      fill(index, buffer, frame)
    }
  }

  private func prepare(_ batch: Batch) {
    let began = ProcessInfo.processInfo.systemUptime
    render(batch, at: nextFrame)
    nextFrame += Int64(frames)
    statistics.recordRefill(seconds: ProcessInfo.processInfo.systemUptime - began,
      reserveSeconds: reserveSeconds)
  }

  private func schedule(_ batch: Batch, token: Int) {
    guard running, generation == token else { return }
    batch.pending = nodes.count
    let elapsed = enqueue(batch, token: token)
    statistics.maximumScheduleSeconds = max(statistics.maximumScheduleSeconds ?? 0, elapsed)
  }

  private func enqueue(_ batch: Batch, token: Int) -> Double {
    let began = DispatchTime.now().uptimeNanoseconds
    for (index, node) in nodes.enumerated() {
      node.scheduleBuffer(batch.buffers[index], completionCallbackType: .dataConsumed) { [weak self] _ in
        guard let self else { return }
        let submitted = DispatchTime.now().uptimeNanoseconds
        self.queue.async(qos: .userInteractive, flags: .enforceQoS) { [weak self] in
          guard let self else { return }
          self.consume(batch, token: token, submitted: submitted)
        }
      }
    }
    return Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9
  }

  private func requestRefill(played: Int64?) {
    consumedEnd += Int64(frames)
    if !requestedEarly { refillsDue += 1 }
    // The device can be well into the next block before the first
    // completion arrives. Count that request once, even if storage is busy.
    let partial = (played ?? consumedEnd) - consumedEnd
    requestedEarly = partial >= Int64(frames / 2) && partial < Int64(frames)
    if requestedEarly { refillsDue += 1 }
  }

  private func replacement(afterConsuming batch: Batch, played: Int64? = nil) -> Batch? {
    // The first player to consume a block needs its replacement. Only the
    // last player releases the storage. If the pool is full, keep the
    // refill request until a player releases another block.
    let first = batch.pending == nodes.count
    if first { requestRefill(played: played) }
    batch.pending -= 1
    guard first || batch.pending == 0 else { return nil }
    return takeReplacement()
  }

  private func takeReplacement() -> Batch? {
    guard refillsDue > 0, let free = batches.first(where: { $0.pending == 0 }) else { return nil }
    refillsDue -= 1
    return free
  }

  private func consume(_ batch: Batch, token: Int, submitted: UInt64) {
    guard running, generation == token else { return }
    statistics.recordQueueWait(since: submitted, reserveSeconds: reserveSeconds)
    // Reading AVAudioPlayerNode here can stall the other completions.
    // Use the published estimate only to decide when to start the refill.
    let played = batch.pending == nodes.count && effectsRun != nil ? playedFrame : nil
    guard let free = replacement(afterConsuming: batch, played: played) else { return }
    guard let engine = attachedEngine() else { invalidatePlayback(); return }
    defer { withExtendedLifetime(engine) {} }
    guard let effectsWorker, let run = effectsRun else {
      prepare(free)
      schedule(free, token: token)
      recordDelivery(sample: playerSample, at: ProcessInfo.processInfo.systemUptime)
      return
    }
    // Reserve every voice before submission. A player can return its
    // buffer before the worker has scheduled the last voice in the bank.
    var replacement: Batch? = free
    while let block = replacement {
      block.pending = nodes.count
      let frame = nextFrame + Int64(fillsInProgress * frames)
      fillsInProgress += 1
      let requested = DispatchTime.now().uptimeNanoseconds
      effectsWorker.async(qos: .userInteractive, flags: .enforceQoS) { [self] in
        let began = DispatchTime.now().uptimeNanoseconds
        render(block, at: frame)
        let end = DispatchTime.now().uptimeNanoseconds
        guard let engine = run.activeEngine, nodes.allSatisfy({ $0.engine === engine }) else {
          queue.async { [self] in
            if running && generation == token { invalidatePlayback() }
          }
          return
        }
        // Submit the samples in fill order without waiting behind other
        // completions. Only the playback queue updates the clock.
        let delivery = DispatchTime.now().uptimeNanoseconds
        defer { withExtendedLifetime(engine) {} }
        let elapsed = enqueue(block, token: token)
        let submitted = DispatchTime.now().uptimeNanoseconds
        // Read the device clock after the last voice receives its samples.
        // A delayed report must use the same sample and timestamp.
        let sample = playerSample
        let uptime = ProcessInfo.processInfo.systemUptime
        queue.async(qos: .userInteractive, flags: .enforceQoS) { [self] in
          guard running, generation == token else { return }
          guard let engine = attachedEngine() else { invalidatePlayback(); return }
          defer { withExtendedLifetime(engine) {} }
          statistics.recordQueueWait(since: requested, until: began, reserveSeconds: reserveSeconds, stage: .synthesis)
          statistics.recordQueueWait(since: end, until: delivery, reserveSeconds: reserveSeconds, stage: .delivery)
          statistics.recordQueueWait(since: submitted, reserveSeconds: reserveSeconds, stage: .delivery)
          statistics.recordRefill(seconds: Double(end - began) / 1e9, reserveSeconds: reserveSeconds)
          statistics.maximumScheduleSeconds = max(statistics.maximumScheduleSeconds ?? 0, elapsed)
          fillsInProgress -= 1
          nextFrame += Int64(frames)
          recordDelivery(sample: sample, at: uptime)
        }
      }
      replacement = takeReplacement()
    }
  }

  private func recordDelivery(sample: AVAudioFramePosition?, at uptime: Double) {
    let previousEnd = nextFrame - Int64(frames)
    let played = framePosition(for: sample)
    if let played { statistics.observeReserve(frames: max(0, previousEnd - played)) }
    publishPosition(played ?? lastPlayedFrame, at: uptime)
  }
}

/// Worker measurements, not a hardware underrun counter. Safe to export off the audio thread.
public struct AudioBufferStatistics: Codable, Sendable {
  public enum WaitStage: String, Codable, Sendable { case completion, synthesis, delivery }
  private static let logger = Logger(subsystem: "com.ultimatelemmings.audio", category: "PCM")
  public internal(set) var starts = 0
  public internal(set) var refills = 0
  public internal(set) var refillFailures = 0
  public internal(set) var refillsOverReserve = 0
  public internal(set) var maximumRefillSeconds = 0.0
  public internal(set) var maximumQueueWaitSeconds = 0.0
  public internal(set) var longestQueueWaitStage: WaitStage?
  public internal(set) var maximumScheduleSeconds: Double?
  public internal(set) var queueWaitsOverReserve = 0
  public internal(set) var lastError: String?
  public internal(set) var emptyReserveObservations = 0
  public internal(set) var minimumReserveFrames: Int64?

  mutating func observeReserve(frames: Int64) {
    minimumReserveFrames = min(minimumReserveFrames ?? frames, frames)
    if frames == 0 {
      emptyReserveObservations += 1
      if emptyReserveObservations == 1 {
        Self.logger.error("Audio buffer reserve exhausted")
      }
    }
  }

  mutating func recordQueueWait(since submitted: UInt64, until end: UInt64 = DispatchTime.now().uptimeNanoseconds,
                                reserveSeconds: Double, stage: WaitStage = .completion) {
    let elapsed = Double(end - submitted) / 1_000_000_000
    if elapsed > maximumQueueWaitSeconds {
      maximumQueueWaitSeconds = elapsed
      longestQueueWaitStage = stage
    }
    if elapsed > reserveSeconds {
      queueWaitsOverReserve += 1
      if queueWaitsOverReserve == 1 {
        Self.logger.error("Audio worker delayed beyond reserve: \(elapsed, privacy: .public) seconds")
      }
    }
  }

  mutating func recordRefill(seconds: Double, reserveSeconds: Double) {
    refills += 1
    maximumRefillSeconds = max(maximumRefillSeconds, seconds)
    if seconds > reserveSeconds {
      refillsOverReserve += 1
      if refillsOverReserve == 1 {
        Self.logger.error("Audio refill exceeded reserve: \(seconds, privacy: .public) seconds, reserve \(reserveSeconds, privacy: .public)")
      }
    }
  }
  mutating func recordFailure(_ error: Error) {
    refillFailures += 1
    lastError = String(describing: error)
    Self.logger.error("Audio refill failed: \(String(describing: error), privacy: .public)")
  }
}

/// Peak protection follows EQ, pitch and reverb so their boosts cannot clip.
enum MusicOutputSafety {
  static func limiter() -> AVAudioUnitEffect {
    AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
      componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
  }
}
