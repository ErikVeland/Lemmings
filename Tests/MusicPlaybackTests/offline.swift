import Foundation

extension MusicFileDeck {
  @MainActor static func checkRecordedLoopSignal() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("music-source-loop-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    do {
      let file = try AVAudioFile(forWriting: url, settings: format.settings)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 132300)!
      buffer.frameLength = 132300
      for channel in 0..<2 { for frame in 0..<132300 {
        // An intro, the repeatable body, and an unmistakable negative outro.
        buffer.floatChannelData![channel][frame] = frame < 44100 ? 0.1 : frame < 88200 ? 0.4 : -0.6
      } }
      try file.write(from: buffer)
    }
    let hash = String(repeating: "a", count: 64)
    let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "variants": [[
      "variantID": "fixture", "path": "fixture.wav", "sourceSHA256": hash,
      "sampleRate": 44100.0, "frameCount": 132300, "integratedLUFS": -22.0,
      "truePeakDBTP": -10.0, "gainDB": -3.0, "loopStatus": "verified-vgm",
      "loop": ["startFrame": 44100, "endFrame": 88200, "sourcePath": "fixture.vgm", "sourceSHA256": hash]]]])
    let profile = try MusicPlaybackCatalogue(data: data).variants[0]
    let deck = MusicFileDeck(url: url, profile: profile)!
    precondition(deck.equaliser.globalGain == -4, "Measured trim did not reach the recording graph")
    deck.reverb.wetDryMix = 0; deck.equaliser.bypass = true
    try deck.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    deck.play()
    deck.fadeTask?.cancel(); deck.fadeTask = nil; deck.sourceMixer.outputVolume = 1
    let starts = deck.audioDiagnostics.starts
    deck.play()
    precondition(deck.audioDiagnostics.starts == starts && deck.sourceMixer.outputVolume == 1,
      "Duplicate play restarted the queue or pulled live music into a fade")
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    var introFrames = 0, loopFrames = 0, outroFrames = 0
    for _ in 0..<260 {
      let result = try deck.engine.renderOffline(1024, to: buffer)
      precondition(result == .success)
      for frame in 0..<Int(buffer.frameLength) {
        let sample = buffer.floatChannelData![0][frame]
        if sample > 0.08 && sample < 0.12 { introFrames += 1 }
        if sample > 0.35 { loopFrames += 1 }
        if sample < -0.1 { outroFrames += 1 }
      }
      // Keep the main actor busy for the entire song. Refill must continue on
      // the decoder worker, even across several source-loop boundaries.
      deck.stream.drain()
    }
    print("Offline loop signal frames: intro=\(introFrames), body=\(loopFrames), outro=\(outroFrames), completed=\(deck.completedLoops)")
    precondition((40_000...46_000).contains(introFrames), "The intro repeated or went missing")
    precondition(loopFrames > 150_000 && outroFrames == 0, "Source loop repeated its fade/outro or stopped")
    precondition(deck.completedLoops >= 3, "Rendered loop completions did not replenish the queue")
    deck.engine.stop()
    deck.resumeOutput()
    precondition(deck.isPlaying && deck.engine.isRunning, "Recording did not recover after engine reset")
    deck.suspendOutput(immediately: true)
    precondition(!deck.isPlaying, "Original pause must park the recording immediately")
    deck.resumeOutput(vinylSpinUp: false)
    precondition(deck.isPlaying && deck.varispeed.rate == 1 && deck.sourceMixer.outputVolume == 1 && deck.fadeTask == nil,
      "Original resume must continue immediately at normal pitch and gain")
    deck.suspendOutput(immediately: true)
    deck.resumeOutput()
    precondition(deck.varispeed.rate < 1 && deck.fadeTask != nil, "Modern resume must retain its vinyl spin-up")
    deck.stop(); deck.engine.disableManualRenderingMode()
    print("PASS Original recording pause and steady-pitch resume; Modern spin-up unchanged")
    print("PASS offline recording signal with main actor held: intro once, continuing exact loop, no rendered outro/fade and measured trim routing")
  }

  @MainActor static func checkShortLoopAndPeakProtection() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("music-short-loop-\(UUID().uuidString).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
    source.frameLength = 4800
    for frame in 0..<4800 { source.floatChannelData![0][frame] = -0.8 + 1.6 * Float(frame) / 4800 }
    // Exercise compressed decoding, mono, 48 kHz and many loops per queue.
    do {
      let file = try AVAudioFile(forWriting: url, settings: [
        AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: 48000,
        AVNumberOfChannelsKey: 1, AVEncoderBitDepthHintKey: 16])
      try file.write(from: source)
    }
    let deck = MusicFileDeck(url: url, originalMix: true)!
    deck.equaliser.bypass = true; deck.reverb.wetDryMix = 0
    try deck.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    deck.play(); deck.fadeTask?.cancel(); deck.fadeTask = nil; deck.sourceMixer.outputVolume = 1
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    var previous: Float = 0
    var worstStep: Float = 0
    var energy = 0.0
    for block in 0..<50 {
      let result = try deck.engine.renderOffline(1024, to: output)
      precondition(result == .success)
      deck.stream.drain()
      for frame in 0..<Int(output.frameLength) {
        let sample = output.floatChannelData![0][frame]
        precondition(sample.isFinite && abs(sample) <= 1.001)
        if block > 0 { worstStep = max(worstStep, abs(sample - previous)) }
        previous = sample; energy += Double(sample * sample)
      }
    }
    precondition(deck.completedLoops >= 10 && energy > 1000, "Short compressed loops stopped while the UI was busy")
    precondition(worstStep < 0.08, "An abrupt loop seam reached the output: \(worstStep)")
    // Push the internal EQ above full scale. Peak protection follows the mix.
    deck.equaliser.bypass = false; deck.equaliser.globalGain = 18
    deck.setNukeAmount(1)
    for _ in 0..<30 {
      let result = try deck.engine.renderOffline(1024, to: output)
      precondition(result == .success)
      deck.stream.drain()
      for frame in 0..<Int(output.frameLength) {
        let sample = output.floatChannelData![0][frame]
        precondition(sample.isFinite && abs(sample) <= 1.001, "Boosted music clipped after its effects: \(sample)")
      }
    }
    deck.stop()
    deck.play(); deck.fadeTask?.cancel(); deck.fadeTask = nil; deck.sourceMixer.outputVolume = 1
    let result = try deck.engine.renderOffline(1024, to: output)
    precondition(result == .success)
    deck.stop(); deck.engine.disableManualRenderingMode()
    print("PASS short ALAC loops, mono 48 kHz, bounded decoding, smooth seams, post-effect peak protection and restart")
  }
}

try await MusicFileDeck.checkRecordedLoopSignal()
try MusicFileDeck.checkShortLoopAndPeakProtection()


private final class DecoderFault: @unchecked Sendable {
  // Reads only occur on the decoder worker.
  var reads = 0
  private let lock = NSLock()
  private var failures = 0
  func read(_ file: AVAudioFile, _ buffer: AVAudioPCMBuffer, _ count: AVAudioFrameCount) throws {
    reads += 1
    if reads > 8 { throw CocoaError(.fileReadUnknown) }
    try file.read(into: buffer, frameCount: count)
  }
  func complete(_ result: Result<Void, Error>) {
    if case .failure = result { lock.lock(); failures += 1; lock.unlock() }
  }
  var failureCount: Int { lock.lock(); defer { lock.unlock() }; return failures }
}

@MainActor func checkDecoderFailure() throws {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("refill-failure-\(UUID().uuidString).caf")
  defer { try? FileManager.default.removeItem(at: url) }
  let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
  do {
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
    input.frameLength = 44100
    for channel in 0..<2 { for frame in 0..<44100 { input.floatChannelData![channel][frame] = 0.1 } }
    try file.write(from: input)
  }
  let engine = AVAudioEngine()
  let node = AVAudioPlayerNode()
  engine.attach(node)
  engine.connect(node, to: engine.mainMixerNode, format: format)
  try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
  let fault = DecoderFault()
  let stream = MusicPCMStream(file: try AVAudioFile(forReading: url), node: node, repeats: true, profile: nil,
    read: { try fault.read($0, $1, $2) })
  try engine.start()
  try stream.start(offline: true) { fault.complete($0) }
  node.play()
  let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
  for _ in 0..<24 {
    let status = try engine.renderOffline(1024, to: output)
    precondition(status == .success)
    stream.drain()
  }
  precondition(fault.failureCount == 1 && stream.diagnostics.refillFailures == 1 && stream.diagnostics.lastError != nil,
    "Decoder failure was swallowed, reported as a completed loop, or delivered more than once")
  stream.stop(); node.stop(); engine.stop(); engine.disableManualRenderingMode()
  print("PASS decoder refill error reports one failure and cancels stale refill callbacks")
}
try checkDecoderFailure()
