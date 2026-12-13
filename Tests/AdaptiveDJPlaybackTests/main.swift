import AVFoundation
import AppKit
import CryptoKit
import Foundation
import NxlvKit

// The director decides when the music changes. This checks the other half:
// that the player actually loads audio, starts it, and moves to a different
// track when a cue arrives. It runs against whatever soundtracks are
// installed, so it proves the real files play rather than a fixture.

private struct Failure: Error, CustomStringConvertible {
  let description: String
}

private func require(
  _ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String
) throws {
  guard condition() else { throw Failure(description: message()) }
}

private typealias Telemetry = AdaptiveDJEngine.Telemetry

extension MusicFileDeck {
@MainActor fileprivate static func checkSpeedPitchSignal() throws {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("pitch-tone-\(UUID().uuidString).wav")
  defer { try? FileManager.default.removeItem(at: url) }
  let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
  do {
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let tone = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
    tone.frameLength = 44100
    for channel in 0..<2 { for frame in 0..<44100 {
      tone.floatChannelData![channel][frame] = Float(sin(Double(frame) * 2 * .pi * 440 / 44100)) * 0.25
    } }
    try file.write(from: tone)
  }
  // Distinct tones prove the pause path removes the full mix and plays only
  // its rhythm asset, rather than filtering or merely turning it down.
  let rhythmURL = FileManager.default.temporaryDirectory.appendingPathComponent("drum-tone-\(UUID().uuidString).wav")
  defer { try? FileManager.default.removeItem(at: rhythmURL) }
  do {
    let file = try AVAudioFile(forWriting: rhythmURL, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
    buffer.frameLength = 44100
    for channel in 0..<2 { for frame in 0..<44100 {
      buffer.floatChannelData![channel][frame] = Float(sin(Double(frame) * 2 * .pi * 880 / 44100)) * 0.25
    } }
    try file.write(from: buffer)
  }
  do {
    let deck = MusicFileDeck(url: url, rhythmURL: rhythmURL)!
    deck.reverb.wetDryMix = 0; deck.equaliser.bypass = true
    try deck.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    deck.play()
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    deck.suspendOutput(rhythmOnly: true)
    RunLoop.current.run(until: Date().addingTimeInterval(0.12))
    try require(deck.musicLayer.outputVolume == 0 && deck.rhythmLayer.outputVolume == 1,
      "Rhythm pause left the full recording audible")
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    var samples: [Float] = []
    for _ in 0..<32 {
      let rendered = try deck.engine.renderOffline(1024, to: buffer)
      try require(rendered == .success, "Rhythm did not render")
      samples.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
    let crossings = (8193..<samples.count).filter { samples[$0-1] <= 0 && samples[$0] > 0 }.count
    let hz = Double(crossings) * 44100 / Double(samples.count - 8192)
    try require(abs(hz - 880) < 6, "Pause played the melody instead of the rhythm asset: \(hz) Hz")
    deck.suspendOutput()
    // Sample mid-brake. The turntable brake takes 0.5 seconds.
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    try require(deck.varispeed.rate < 0.8 && deck.sourceMixer.outputVolume < 0.9 && deck.sourceMixer.outputVolume > 0,
      "Vinyl stop did not reduce both speed and gain")
    try require(deck.musicLayer.outputVolume == 0, "Vinyl stop restored a paused melody")
    deck.resumeOutput()
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    try require(deck.engine.isRunning && deck.player.isPlaying && deck.varispeed.rate == 1,
      "A cancelled vinyl stop paused resumed output")
    try require(deck.musicLayer.outputVolume == 1 && deck.rhythmLayer.outputVolume == 0 && !deck.rhythmPlayer.isPlaying,
      "Resume retained a second rhythm voice")
    deck.suspendOutput()
    // The engine parks after the 0.5-second brake and its 1.2-second reverb tail.
    RunLoop.current.run(until: Date().addingTimeInterval(1.9))
    try require(!deck.engine.isRunning && !deck.player.isPlaying && deck.sourceMixer.outputVolume == 0,
      "Vinyl stop did not reach silence")
    deck.resumeOutput()
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    deck.suspendOutput(spinDownDuration: 0.12)
    RunLoop.current.run(until: Date().addingTimeInterval(0.07))
    try require(deck.varispeed.rate < 1 && deck.sourceMixer.outputVolume < 1,
      "Short scene brake did not lower rate and gain")
    deck.resumeOutput()
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    try require(deck.engine.isRunning && deck.player.isPlaying && deck.varispeed.rate == 1,
      "Rapid fold reactivation left a pending recording stop")
    deck.suspendOutput(spinDownDuration: 0.12)
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    try require(!deck.engine.isRunning && !deck.player.isPlaying && deck.sourceMixer.outputVolume == 0,
      "Short scene brake retained the 1.2-second reverb tail")
    deck.resumeOutput()
    deck.suspendOutput(spinDownDuration: 0.12)
    deck.suspendOutput(immediately: true)
    try require(!deck.engine.isRunning && !deck.player.isPlaying && deck.fadeTask == nil,
      "Backgrounding did not immediately override the recording brake")
    deck.stop()
  }
  try SoundtrackPlayer().checkOutputRecovery(url: url)
  try AdaptiveDJPlayer.checkOutputRecovery(url: url)
  print("PASS isolated recording rhythm, vinyl rate/gain ramp, silence and rapid resume")
  for tier in GameplaySpeed.steps {
    let deck = MusicFileDeck(url: url)!
    let ratio = GameplayMusicPitch.ratio(for: tier)
    deck.setSpeedPitch(1200 * log2(ratio))
    deck.reverb.wetDryMix = 0
    deck.equaliser.bypass = true
    try require(deck.playbackRate == 1 && deck.speedPitch.rate == 1, "Speed pitch altered the music tempo")
    try deck.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    try deck.engine.start()
    deck.player.scheduleFile(deck.file, at: nil)
    deck.player.play()
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    var samples: [Float] = []
    while samples.count < 32768 {
      let status = try deck.engine.renderOffline(1024, to: buffer)
      try require(status == .success, "Pitch graph failed to render audio")
      samples.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
    // Ignore the processor's initial latency. Measure the actual shifted tone.
    var crossings = 0
    for index in 8193..<samples.count where samples[index - 1] <= 0 && samples[index] > 0 { crossings += 1 }
    let frequency = Double(crossings) * 44100 / Double(samples.count - 8192)
    try require(deck.sourceSeconds > 0, "The recording did not expose its source sample position")
    try require(abs(frequency / 440 - ratio) < 0.012,
      "\(tier)× music rendered at \(frequency) Hz instead of \(440 * ratio) Hz")
    deck.setSpeedPitch(10000)
    try require(deck.speedPitch.pitch <= Float(1200 * log2(1.5)) + 0.001, "Audio graph exceeded the pitch cap")
    deck.setSpeedPitch(0)
    try require(deck.speedPitch.pitch == 0, "Normal speed retained pitch processing")
    deck.stop()
  }
  for rate: Float in [0.5, 1, 1.04] {
    let deck = MusicFileDeck(url: url)!
    deck.playbackRate = rate
    if rate > 1 { deck.setMixTempoRatio(Double(rate)) }
    try deck.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    try deck.engine.start()
    deck.player.scheduleFile(deck.file, at: nil)
    deck.player.play()
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    for _ in 0..<8 { _ = try deck.engine.renderOffline(1024, to: buffer) }
    let start = deck.sourceSeconds
    var matchedSamples: [Float] = []
    for _ in 0..<16 {
      let status = try deck.engine.renderOffline(1024, to: buffer)
      try require(status == .success, "Tempo graph failed to render")
      matchedSamples.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
    let observedRate = (deck.sourceSeconds - start) * 44100 / (16 * 1024)
    try require(abs(observedRate - Double(rate)) < 0.02, "Source position did not follow the rendered tempo: \(observedRate) vs \(rate)")
    if rate > 1 {
      let crossings = (1..<matchedSamples.count).filter { matchedSamples[$0 - 1] <= 0 && matchedSamples[$0] > 0 }.count
      let hz = Double(crossings) * 44100 / Double(matchedSamples.count)
      try require(abs(hz - 440) < 6, "Tempo matching changed musical pitch: \(hz) Hz")
    }
    deck.stop()
  }
  print("PASS rendered music pitch at every tier, unchanged tempo and hard pitch cap")
  print("PASS recording source position at slow, normal and matched playback rates")
}

}

extension ModuleMusicPlayer {
  fileprivate var graphForTest: AVAudioEngine { engine }
  fileprivate func checkSpeedPitch(_ cents: Double) throws {
    try require(speedPitch.pitch == Float(cents), "Module missed the speed pitch")
  }
}
extension MusicFileDeck {
  fileprivate var graphForTest: AVAudioEngine { engine }
  fileprivate var rhythmIsPlayingForTest: Bool { rhythmBuffer != nil && rhythmPlayer.isPlaying }
  fileprivate var repeatsForTest: Bool { repeats }
  fileprivate func checkSpeedPitch(_ cents: Double) throws {
    try require(speedPitch.pitch == Float(cents), "Recording missed the speed pitch")
  }
}
extension DJDeck {
  fileprivate var moduleForMixTest: ModuleMusicPlayer? { module }
  fileprivate var recordingRepeatsForTest: Bool? { recording?.repeatsForTest }
  fileprivate var graphForTest: AVAudioEngine? { recording?.graphForTest ?? module?.graphForTest }
  fileprivate func checkSpeedPitch(_ cents: Double) throws {
    try recording?.checkSpeedPitch(cents)
    try module?.checkSpeedPitch(cents)
  }
}
extension SoundtrackPlayer {
  fileprivate func checkOutputRecovery(url: URL) throws {
    load([url])
    setMuted(true)
    try require(play(index: 0) != nil, "Recorded soundtrack did not start")
    defer { stop() }
    guard let engine = player?.graphForTest else { throw Failure(description: "Missing recording graph") }
    engine.stop()
    resumeOutput()
    try require(engine.isRunning && isPlaying && currentURL == url && muted,
      "The recorded soundtrack did not recover its track and mute setting")
  }
}
extension AdaptiveDJPlayer {
  fileprivate static func checkArrangementHandoff() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("dj-alignment-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
    audio.frameLength = 44100
    for channel in 0..<2 { audio.floatChannelData![channel].initialize(repeating: 0, count: 44100) }
    let paths = ["a.wav", "b.wav", "c.wav", "d.wav"]
    var hashes: [String: String] = [:]
    for path in paths {
      let url = root.appendingPathComponent(path)
      do {
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        for _ in 0..<10 { try file.write(from: audio) }
      }
      hashes[path] = try SHA256.hash(data: Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }
    func write(_ value: [String: Any], as name: String) throws {
      try JSONSerialization.data(withJSONObject: value).write(to: root.appendingPathComponent(name))
    }
    let variants = paths.map { path in
      ["id": path, "path": path, "port": "amiga", "quality": "composer-recording", "remix": "original",
       "confidence": "documented", "sourcePath": path]
    }
    try write(["schemaVersion": 1, "tracks": [["id": "classic.fixture", "game": "classic", "title": "Fixture",
       "role": "level", "variants": variants]]], as: "catalogue.json")
    try write(["schemaVersion": 1, "variants": paths.map { path in
      ["variantID": path, "path": path, "sourceSHA256": hashes[path]!, "durationSeconds": 10.0,
       "bpmStatus": "needs-review", "barStatus": "needs-review", "beats": [], "downbeats": []]
    }], as: "timing.json")
    try write(["schemaVersion": 1, "sources": hashes, "pairs": [
      ["first": paths[0], "second": paths[1], "semitones": -6, "sections": [[0, 2.0, 6.0, 6.8, 0.9]]],
      ["first": paths[0], "second": paths[2], "sections": [[1.2, 3, 7.2, 9, 0.9]]]
    ]], as: "alignment.json")
    let dj = AdaptiveDJPlayer()
    let urls = paths.map { root.appendingPathComponent($0) }
    let first = urls[0], second = urls[1]
    dj.load(soundtracks: ["fixture": urls], catalogueRoot: root)
    dj.setVolume(0)
    defer { dj.stop() }
    try require(dj.startLevel(url: first, identity: "source"), "The source did not start")
    let outgoing = dj.activeDeck
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    try require(dj.startLevel(url: second, identity: "arrangement"), "The second arrangement did not start")
    let incoming = dj.activeDeck
    try require((incoming?.sourceSeconds ?? 0) > 2, "The second arrangement restarted at its opening")
    try require(abs(Double(incoming?.playbackRate ?? 0) - 0.8) < 0.001, "The local tempo ratio did not reach the incoming deck")
    try require(dj.fadingOut === outgoing && outgoing?.isPlaying == true,
      "The source stopped before the matching passage began")
    RunLoop.current.run(until: Date().addingTimeInterval(1.2))
    let firstRate = Double(outgoing?.playbackRate ?? 0)
    let secondRate = Double(incoming?.playbackRate ?? 0)
    try require(dj.isCrossfading && firstRate > 1.04 && (0.83..<0.97).contains(secondRate),
      "The transposed versions did not glide towards the destination tempo during the fade")
    let phaseError = abs(2 + (outgoing?.sourceSeconds ?? 0) * 0.8 - (incoming?.sourceSeconds ?? 0))
    try require(abs(secondRate / firstRate - 0.8) < 0.035 && phaseError < 0.14,
      "The decks lost their matching passage while the tempo changed (\(phaseError) s)")
    RunLoop.current.run(until: Date().addingTimeInterval(1.55))
    try require(!dj.isCrossfading && incoming?.playbackRate == 1 && outgoing?.isPlaying == false,
      "The incoming deck did not reach native tempo by the end of the fade")
    dj.stop()
    var legacyRate = 1.0
    let legacy = SourceClock(url: first, rate: 1, setTempo: { legacyRate = $0 * $1 }) { 0.3 }
    try require(dj.shuffle(from: first, scope: .sameTrack, identity: "legacy", sourceClock: legacy)
        && (dj.activeDeck?.sourceSeconds ?? 0) >= 2.23, "Legacy shuffle did not seek into the matching passage")
    dj.updateLegacyHandoff(position: 1)
    try require(abs(legacyRate - 1.25) < 0.001 && dj.activeDeck?.playbackRate == 1,
      "The legacy handoff did not move both decks to the destination tempo")
    dj.finishLegacyHandoff()
    try require(legacyRate == 1, "The legacy player retained a mix tempo for later tracks")
    dj.stop()
    try require(dj.startLevel(url: first, identity: "wait-source"), "The wait source did not start")
    try require(dj.startLevel(url: urls[2], identity: "wait-destination") && dj.currentURL == first
      && dj.playingDeckCount == 1, "A queued version started before the shared passage")
    dj.suspendOutput(immediately: true)
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    try require(dj.currentURL == first && dj.playingDeckCount == 0, "A queued passage started during suspension")
    dj.resumeOutput()
    let deadline = Date().addingTimeInterval(3)
    while dj.currentURL == first && Date() < deadline {
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    try require(dj.currentURL == urls[2] && (dj.activeDeck?.sourceSeconds ?? 0) >= 3,
      "The queued version did not enter at its corresponding passage")
    dj.stop()
    try require(dj.startLevel(url: first, identity: "hold-source"), "The hold source did not start")
    try require(dj.startLevel(url: urls[3], identity: "hold-unmatched") && dj.currentURL == first
      && !dj.isCrossfading, "An unmatched version replaced the current melody")
    print("PASS phrase gate, deferred and suspended launch, 20% tempo glide across a key change and legacy handoff")
  }

  fileprivate static func checkOutputRecovery(url: URL) throws {
    let dj = AdaptiveDJPlayer()
    dj.setMuted(true)
    try require(dj.startLevel(url: url, identity: "output-recovery"), "DJ track did not start")
    defer { dj.stop() }
    guard let deck = dj.activeDeck, let graph = deck.graphForTest else { throw Failure(description: "Missing DJ output graph") }
    let starts = deck.audioDiagnostics?.starts ?? 0
    graph.stop()
    dj.resumeOutput()
    try require(graph.isRunning && dj.isPlaying && dj.currentURL == url && dj.isMuted,
      "The DJ did not recover its current track and mute setting")
    try require(deck.audioDiagnostics?.starts == starts + 1, "The DJ did not refill the restarted graph")
    print("PASS DJ \(url.pathExtension) graph recovers its current track and mute setting")
  }

  fileprivate func checkWinningThemeIsLooped() throws {
    try require(activeDeck?.recordingRepeatsForTest == true,
      "The winning arrangement must keep looping through continued play and results")
  }
  fileprivate var activeDeckForTest: DJDeck? { activeDeck }
  fileprivate var openingHoldForTest: Double? { levelOpeningHoldEndSourceSeconds }
  fileprivate var rescueCueFiredForTest: Bool { !director.fired.isEmpty }
  fileprivate var incomingPlayingForTest: Bool { fadingIn?.isPlaying == true }
  fileprivate func expireOpeningHoldForTest() {
    levelOpeningHoldEndSourceSeconds = (activeDeck?.sourceSeconds ?? 0) - 0.01
  }
  fileprivate func checkInstalledAlignments(root: URL) throws {
    for (source, destination) in [
      ("lemmings_music_mod/cancan.mod", "Remixes/orig_music_mandelsoft/orig_06.m4a"),
      ("lemmings_2_music_mod_tsyu/medieval.mod", "Remixes/amigamer_-_lemmingstribes_-_medieval_lemmings_remix_-_amigaremix_01812.mp3"),
      ("All_New_World_of_Lemmings_(IBM_PC_AT)/06 Shadow 1.m4a", "lemmings_3_music_mod_tsyu/SHADOW1.mod")
    ] {
      let sourceURL = root.appendingPathComponent(source), destinationURL = root.appendingPathComponent(destination)
      guard let outgoing = makeDeck(sourceURL), let timing = outgoing.timing,
            let incomingTiming = verifiedTiming(for: destinationURL) else {
        throw Failure(description: "Missing timing for a real soundtrack transition: \(source)")
      }
      guard let position = stride(from: 0.3, to: timing.durationSeconds, by: 0.2).first(where: {
        matchedPassage(from: timing, to: incomingTiming, at: $0, rate: 1, duration: 3) != nil
      }) else { throw Failure(description: "Missing shared passage for \(source)") }
      currentURL = sourceURL
      deckA = outgoing
      setGain(1, for: outgoing)
      try require(outgoing.play(from: position), "Failed to seek the source deck for \(source)")
      try require(crossfade(seconds: Fade.phrase, destination: destinationURL), "Failed to mix \(source)")
      guard let incoming = fadingIn, let passage = tempoRamp?.passage else {
        throw Failure(description: "Real soundtrack pair did not start a phrase-aligned fade: \(source)")
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.55))
      let error = phaseError(for: passage, from: timing.position(at: outgoing.sourceSeconds), to: incoming)
      try require(abs(error ?? 1) < 0.14, "Real deck clocks lost alignment by \(error ?? 1) s for \(source)")
      stop()
    }
    print("PASS phrase seeks and running deck clocks in Classic, Lemmings 2 and Lemmings 3")
  }
  fileprivate func checkTimingRouting(root: URL) throws {
    guard let grid = timingCatalogue?.variants.first(where: {
      $0.supportsBarMixing && $0.downbeats.count > 16 && !$0.path.hasSuffix(".mod")
    }) else {
      throw Failure(description: "No analysed recording grid loaded")
    }
    guard let deck = makeDeck(root.appendingPathComponent(grid.path)) else {
      throw Failure(description: "Analysed recording did not load")
    }
    let openingEnd = openingHoldEnd(for: deck)
    try require(openingEnd >= 30 && openingEnd >= grid.downbeats[16],
      "A stable measured bar grid did not protect the opening 16 bars")
    try require(deck.timing?.variantID == grid.variantID && deck.beatInfo != nil, "Recording beat grid did not reach the DJ deck")
    deck.playbackRate = 1.04
    try require(abs((deck.beatInfo?.bpm ?? 0) - grid.baseBPM! * 1.04) < 0.001, "Tempo match lost the analysed base BPM")
    // Check the actual recording unit, not just the DJ wrapper's requested rate.
    try deck.checkMatchedRate()
    let saved = timingCatalogue
    defer { timingCatalogue = saved }
    var record = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("timing.json"))) as! [String: Any]
    var entries = record["variants"] as! [[String: Any]]
    for index in entries.indices { entries[index]["sourceSHA256"] = String(repeating: "0", count: 64); entries[index].removeValue(forKey: "playbackSHA256") }
    record["variants"] = entries
    timingCatalogue = try MusicTimingCatalogue(data: JSONSerialization.data(withJSONObject: record))
    let stale = makeDeck(root.appendingPathComponent(grid.path))
    try require(stale != nil && stale?.timing == nil, "A changed audio file kept its stale beat grid")
    print("PASS recording grid routing, actual tempo matching and stale-grid rejection")
  }
  fileprivate func checkModuleEnhancements(url: URL) throws {
    setEnhancements(.modern)
    guard let modern = makeDeck(url) else { throw Failure(description: "Modern module did not load") }
    try require(modern.usesModernModulePresetForTest, "Modern module enhancements did not reach the DJ deck")
    setEnhancements(.faithful)
    guard let faithful = makeDeck(url) else { throw Failure(description: "Faithful module did not load") }
    try require(!faithful.usesModernModulePresetForTest, "Faithful style did not reach the new DJ deck")
  }
  fileprivate func checkSpeedPitchRouting(recordingURL: URL) throws {
    let cents = 1200 * log2(GameplayMusicPitch.ratio(for: 10))
    let bpm = deckA?.beatInfo?.bpm
    setSpeedPitch(cents)
    try deckA?.checkSpeedPitch(cents)
    try require(deckA?.beatInfo?.bpm == bpm, "Module pitch altered the tracker clock")
    let incoming = makeDeck(recordingURL)
    try require(incoming != nil, "Incoming recording did not load")
    try incoming?.checkSpeedPitch(cents)
    setSpeedPitch(0)
    try deckA?.checkSpeedPitch(0)
  }
}
extension DJDeck {
  fileprivate var usesModernModulePresetForTest: Bool { module?.usesModernPreset == true }
  fileprivate func checkMatchedRate() throws {
    try require(abs((recording?.playbackRate ?? 0) - 1.04) < 0.001, "The recording unit clamped an upward tempo match")
  }
}

// No engine is started: these checks render the real MOD mixer into memory.
extension ModuleMusicPlayer {
  fileprivate var nukeGainForTest: Float { nukeEQ.bands[0].gain }
  fileprivate func checkModernMix() throws {
    try require(usesModernPreset, "DJ module ignored Modern")
    let mix = player!.enhancements
    try require(mix.voiceTuning[0]?.centering == ProTrackerEnhancements.modern.percussionCentering,
      "DJ module lost drum centring")
    try require(mix.stereoSeparation == 0.8 && mix.reverbMix == 0.07 && mix.lowGainDB > 0 && mix.highGainDB > 0,
      "DJ module lost its stereo, EQ or reverb treatment")
    var left = 0.0, right = 0.0
    for _ in 0..<4410 {
      let frame = nextSourceFrameLocked()
      left += Double(frame.left * frame.left); right += Double(frame.right * frame.right)
    }
    try require(right / left > 0.5, "Modern left-channel drum did not reach both ears")
    let seconds = sourceSeconds
    let beat = player!.player.secondsUntilNextBeat
    setEnhancements(.faithful)
    try require(sourceSeconds == seconds && player!.player.secondsUntilNextBeat == beat,
      "Changing music style restarted the track or beat grid")
    var rightEnergy: Float = 0
    for _ in 0..<4410 { rightEnergy += abs(nextSourceFrameLocked().right) }
    try require(rightEnergy == 0, "Faithful retained modern panning or a reverb tail")
    setEnhancements(.modern)
    let current = sourceSeconds
    setEnhancements(.modern)
    try require(sourceSeconds == current, "Reapplying Modern restarted the tune")
  }
}

extension AdaptiveDJPlayer {
  fileprivate static func checkModernMixRouting() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mix-test-\(UUID().uuidString).mod")
    defer { try? FileManager.default.removeItem(at: url) }
    var bytes = [UInt8](repeating: 0, count: 1084 + 1024 + 64)
    bytes[950] = 1
    for (index, value) in "M.K.".utf8.enumerated() { bytes[1080 + index] = value }
    for (index, value) in "kick".utf8.enumerated() { bytes[20 + index] = value }
    bytes[43] = 32; bytes[45] = 64; bytes[49] = 32
    bytes[1084] = 1; bytes[1085] = 172; bytes[1086] = 16
    for frame in 0..<64 { bytes[2108 + frame] = UInt8(bitPattern: frame < 32 ? 100 : -100) }
    try Data(bytes).write(to: url)
    let dj = AdaptiveDJPlayer()
    dj.deckA = dj.makeDeck(url); dj.deckB = dj.makeDeck(url)
    try require(dj.deckA?.moduleForMixTest != nil && dj.deckB?.moduleForMixTest != nil, "MOD decks did not load")
    try dj.deckA!.moduleForMixTest!.checkModernMix()
    try dj.deckB!.moduleForMixTest!.checkModernMix()
    dj.setEnhancements(.faithful)
    try require(dj.deckA?.moduleForMixTest?.usesModernPreset == false && dj.deckB?.moduleForMixTest?.usesModernPreset == false,
      "Faithful did not reach both crossfade decks")
    try require(dj.makeDeck(url)?.moduleForMixTest?.usesModernPreset == false, "New deck forgot Faithful")
    dj.setEnhancements(.modern)
    try require(dj.deckA?.moduleForMixTest?.usesModernPreset == true && dj.deckB?.moduleForMixTest?.usesModernPreset == true,
      "Modern did not reach both crossfade decks")
    try require(dj.makeDeck(url)?.moduleForMixTest?.usesModernPreset == true, "New deck forgot Modern")
    dj.setNukeAmount(1)
    try require(dj.deckA?.moduleForMixTest?.nukeGainForTest == 3 && dj.deckB?.moduleForMixTest?.nukeGainForTest == 3,
      "Nuke EQ did not reach both decks")
    try require(dj.makeDeck(url)?.moduleForMixTest?.nukeGainForTest == 3, "New deck lost nuke EQ")
    dj.setNukeAmount(0)
    try require(dj.deckA?.moduleForMixTest?.nukeGainForTest == 0 && dj.deckB?.moduleForMixTest?.nukeGainForTest == 0,
      "Nuke undo did not restore both decks")
    print("PASS DJ nuke EQ propagation, replacement deck and restoration")
    print("PASS DJ Modern/Faithful routing, drum signal, EQ/reverb and uninterrupted tracker clock")
    try checkOutputRecovery(url: url)
  }
}

@MainActor private func run(_ root: URL, signalOnly: Bool) throws {
  try AdaptiveDJPlayer.checkModernMixRouting()
  if CommandLine.arguments.contains("--mix-only") { return }
  try MusicFileDeck.checkSpeedPitchSignal()
  if signalOnly { return }
  let loopURL = FileManager.default.temporaryDirectory.appendingPathComponent("music-loop-\(UUID().uuidString).wav")
  defer { try? FileManager.default.removeItem(at: loopURL) }
  let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
  do {
    let file = try AVAudioFile(forWriting: loopURL, settings: format.settings)
    let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4410)!
    silence.frameLength = 4410
    for channel in 0..<2 { silence.floatChannelData![channel].initialize(repeating: 0, count: 4410) }
    try file.write(from: silence)
  }
  let oneShot = MusicFileDeck(url: loopURL, repeats: false, rhythmURL: loopURL)!
  oneShot.volume = 0; oneShot.play(); oneShot.suspendOutput(rhythmOnly: true)
  RunLoop.current.run(until: Date().addingTimeInterval(0.4))
  try require(!oneShot.isPlaying && !oneShot.rhythmIsPlayingForTest, "A completed one-shot left its rhythm loop playing")
  oneShot.stop()
  print("PASS one-shot rhythm stops with its cue")
  guard let recording = MusicFileDeck(url: loopURL) else { throw Failure(description: "Streaming fixture did not open") }
  recording.volume = 0; recording.play()
  RunLoop.current.run(until: Date().addingTimeInterval(0.8))
  try require(recording.completedLoops >= 3, "Stream did not queue consecutive loops")
  recording.suspendOutput()
  RunLoop.current.run(until: Date().addingTimeInterval(0.25))
  try require(!recording.isPlaying, "Stream ignored suspension")
  recording.resumeOutput()
  RunLoop.current.run(until: Date().addingTimeInterval(0.25))
  try require(recording.isPlaying, "Stream did not resume")
  recording.stop()
  RunLoop.current.run(until: Date().addingTimeInterval(0.25))
  try require(!recording.isPlaying && recording.completedLoops == 0, "Old streaming callback restarted stopped audio")

  guard let cue = MusicFileDeck(url: loopURL, repeats: false) else { throw Failure(description: "One-shot fixture did not open") }
  cue.volume = 0; cue.play()
  RunLoop.current.run(until: Date().addingTimeInterval(0.5))
  try require(cue.completedLoops == 1 && !cue.isPlaying, "One-shot cue repeated")
  cue.suspendOutput(); cue.resumeOutput()
  RunLoop.current.run(until: Date().addingTimeInterval(0.2))
  try require(cue.completedLoops == 1 && !cue.isPlaying, "Completed cue resumed after handover")
  cue.stop()

  let soundtracks = SoundtrackPlayer.djSoundtracks(at: root)
  guard !soundtracks.isEmpty else {
    throw Failure(description: "No soundtrack folders at \(root.path). Build the app or use --signal-only.")
  }
  try require(soundtracks.keys.contains { $0.contains("lemmings_2") }, "L2 modules missing from DJ")
  try require(soundtracks.keys.contains { $0.contains("lemmings_3") }, "L3 modules missing from DJ")
  let unsafeMP3 = root.appendingPathComponent("Lemmings (MP3)/13 As Long As You Try Your Best.mp3")
  try require(!soundtracks.values.flatMap { $0 }.contains(unsafeMP3), "DJ offered a replaced source MP3")
  try require(!SoundtrackPlayer.soundtracks(at: root).values.flatMap { $0 }.contains(unsafeMP3), "Album offered a replaced source MP3")
  let restricted = SoundtrackPlayer.djSoundtracks(at: root, includeOtherSoundtracks: false)
  try require(!restricted.keys.contains { $0.contains("lemmings_2") || $0.contains("lemmings_3") }, "DJ opt-out did not remove sequels")
  let tracks = soundtracks.values.reduce(0) { $0 + $1.count }
  print("  soundtracks: \(soundtracks.count), tracks: \(tracks)")

  let player = AdaptiveDJPlayer()
  player.load(soundtracks: soundtracks, catalogueRoot: root)
  try require(player.hasTracks, "the player found no tracks to mix")
  try player.checkTimingRouting(root: root)

  player.setVolume(0)  // The test makes no noise.
  try player.checkInstalledAlignments(root: root)
  let assigned = root.appendingPathComponent("lemmings_music_mod/cancan.mod")
  try player.checkModuleEnhancements(url: assigned)
  let module = try ProTrackerModule(data: Data(contentsOf: assigned))
  var clock = ProTrackerPlayer(module: module)
  try require(clock.secondsUntilNextBeat == 0, "Fresh module did not start on the beat")
  _ = clock.nextSample()
  let before = clock.secondsUntilNextBeat
  for _ in 0..<2205 { _ = clock.nextSample() }
  try require(abs((before - clock.secondsUntilNextBeat) - 0.05) < 0.001,
    "Beat clock did not follow rendered audio time")
  try require(player.startLevel(url: assigned, identity: "level-one"), "Assigned module did not start")
  try require(player.currentURL == assigned, "Assigned opening track ignored")
  try require(player.isPlaying, "the mix did not start")
  try require((player.openingHoldForTest ?? 0) - (player.activeDeckForTest?.sourceSeconds ?? 0) >= 29.9,
    "The selected track did not receive its 30 source-second opening")
  try player.checkSpeedPitchRouting(recordingURL: loopURL)
  let opening = player.currentTrackName
  try require(!opening.isEmpty, "the mix started without naming a track")
  print("  opened on: \(opening)")

  let initialDeck = player.activeDeckForTest
  RunLoop.current.run(until: Date().addingTimeInterval(0.12))
  let initialSource = initialDeck?.sourceSeconds ?? 0
  let initialHold = player.openingHoldForTest
  try require(player.startLevel(url: assigned, identity: "same-song-next-level"), "Same tune was rejected")
  try require(player.activeDeckForTest === initialDeck && !player.isCrossfading
      && (player.activeDeckForTest?.sourceSeconds ?? 0) >= initialSource
      && player.openingHoldForTest == initialHold,
    "A new level restarted its already selected tune or renewed the opening hold")
  player.startLevel(url: root.appendingPathComponent("lemmings_music_mod/doggie.mod"), identity: "same-song-next-level")
  try require(player.currentURL == assigned, "Repeated level entry replaced the track")
  let symlinkAlias = FileManager.default.temporaryDirectory.appendingPathComponent("dj-alias-\(UUID().uuidString).mod")
  try FileManager.default.createSymbolicLink(at: symlinkAlias, withDestinationURL: assigned)
  defer { try? FileManager.default.removeItem(at: symlinkAlias) }
  let sourceBeforeAlias = player.activeDeckForTest?.sourceSeconds ?? 0
  try require(player.startLevel(url: symlinkAlias, identity: "same-song-symlink"), "Symlinked tune was rejected")
  try require(player.activeDeckForTest === initialDeck && !player.isCrossfading
      && (player.activeDeckForTest?.sourceSeconds ?? 0) >= sourceBeforeAlias
      && player.openingHoldForTest == initialHold,
    "A symlink alias restarted its already playing tune or renewed the opening hold")

  // A quiet level must not move the music.
  let quiet = Telemetry(
    releasedCount: 10, totalCount: 10, savedCount: 0, requiredCount: 5,
    releaseRate: 50, dangerCount: 0, remainingSeconds: 300)
  for _ in 0..<60 { player.updateTelemetry(quiet) }
  try require(
    player.currentTrackName == opening,
    "a quiet level moved the mix to \(player.currentTrackName)")

  var danger = quiet
  danger.isNuking = true; danger.dangerCount = 100; danger.releaseRate = 99
  for _ in 0..<100 { player.updateTelemetry(danger) }
  player.load(soundtracks: soundtracks, catalogueRoot: root)
  try require(player.currentTrackName == opening, "Danger or library refresh changed level music")

  // Rescue feedback takes priority over the opening hold and bar alignment.
  var rescued = quiet
  rescued.savedCount = 5
  player.suspendOutput()
  player.updateTelemetry(rescued)
  try require(player.currentURL == assigned && !player.rescueCueFiredForTest,
    "Paused output started the jubilant arrangement or consumed its cue")
  player.resumeOutput()
  player.updateTelemetry(rescued)
  try require(player.currentURL != assigned && player.rescueCueFiredForTest,
    "A quick rescue waited for the opening section instead of celebrating")
  try require(player.incomingPlayingForTest && player.isCrossfading,
    "The jubilant arrangement did not start its smooth fade immediately")
  let celebration = player.currentURL
  let catalogue = SoundtrackCatalogue.load(at: root)!
  let celebrationPath = SoundtrackPlayer.cataloguePath(celebration!, root: root)!
  try require(catalogue.entry(path: celebrationPath)?.track.id == "classic.cancan",
    "Quota replaced the winning composition with a result jingle")
  try player.checkWinningThemeIsLooped()
  rescued.didWin = true; rescued.isComplete = true
  player.updateTelemetry(rescued)
  try require(player.currentURL == celebration, "Completed win repeated the quota transition")
  let nextLevel = root.appendingPathComponent("lemmings_music_mod/doggie.mod")
  try require(player.startLevel(url: nextLevel, identity: "level-two"), "Next level module did not load")
  try require(player.currentURL == nextLevel && player.incomingPlayingForTest && player.isCrossfading,
    "The next selected tune waited for a beat or bar before starting")

  // Keep this player's fade at level entry while the separate rapid-mix
  // fixture runs; its assertions below still inspect a live transition.
  player.suspendOutput()
  let rapid = AdaptiveDJPlayer()
  rapid.load(soundtracks: soundtracks, catalogueRoot: root)
  rapid.setVolume(0)
  try require(rapid.startLevel(url: assigned, identity: "rapid-one"), "Rapid mix could not start")
  let originalDeck = rapid.activeDeckForTest
  let originalHold = rapid.openingHoldForTest
  try require(rapid.startLevel(url: nextLevel, identity: "rapid-two"), "Rapid mix could not change tune")
  let arrivingDeck = rapid.activeDeckForTest
  try require(rapid.startLevel(url: nextLevel, identity: "rapid-three"), "Arriving tune was rejected")
  try require(rapid.activeDeckForTest === arrivingDeck && rapid.playingDeckCount == 2
      && rapid.isCrossfading, "Selecting the arriving tune cut off its current mix")
  try require(rapid.startLevel(url: assigned, identity: "rapid-four"), "Outgoing tune was rejected")
  try require(rapid.activeDeckForTest === originalDeck && rapid.playingDeckCount == 2
      && rapid.isCrossfading && rapid.openingHoldForTest == originalHold,
    "Selecting the outgoing tune restarted it, cut the mix or renewed its opening hold")
  RunLoop.current.run(until: Date().addingTimeInterval(2.9))
  try require(rapid.currentURL == assigned && rapid.playingDeckCount == 1,
    "Reversed mix did not settle on the already playing tune")
  rapid.stop()

  let triple = AdaptiveDJPlayer()
  triple.load(soundtracks: soundtracks, catalogueRoot: root)
  triple.setVolume(0)
  let thirdLevel = root.appendingPathComponent("lemmings_music_mod/lemming1.mod")
  try require(triple.startLevel(url: assigned, identity: "triple-one"), "Three-way mix could not start")
  let firstDeck = triple.activeDeckForTest
  try require(triple.startLevel(url: nextLevel, identity: "triple-two"), "Three-way mix could not start its second tune")
  let secondDeck = triple.activeDeckForTest
  RunLoop.current.run(until: Date().addingTimeInterval(0.4))
  let firstGain = firstDeck?.mixGain ?? 0
  let secondGain = secondDeck?.mixGain ?? 0
  try require(firstGain > 0.1 && secondGain > 0.1, "The initial mix lacked two audible tracks")
  try require(triple.startLevel(url: thirdLevel, identity: "triple-three"), "Third tune was rejected")
  try require(triple.currentURL == thirdLevel && triple.playingDeckCount == 3
      && firstDeck?.isPlaying == true && secondDeck?.isPlaying == true
      && (firstDeck?.mixGain ?? 0) > 0 && (secondDeck?.mixGain ?? 0) > 0,
    "A third level cut one of the two audible outgoing tracks")
  let invalidThird = FileManager.default.temporaryDirectory.appendingPathComponent("invalid-third-\(UUID().uuidString).mod")
  try Data("Not a module".utf8).write(to: invalidThird)
  defer { try? FileManager.default.removeItem(at: invalidThird) }
  try require(!triple.startLevel(url: invalidThird, identity: "triple-invalid")
      && triple.currentURL == thirdLevel && triple.playingDeckCount == 3,
    "A failed incoming decoder disturbed the audible composite mix")
  triple.suspendOutput()
  try require(triple.playingDeckCount == 0, "Three-way mix left a deck audible while suspended")
  RunLoop.current.run(until: Date().addingTimeInterval(0.4))
  triple.resumeOutput()
  try require(triple.playingDeckCount == 3, "Three-way mix did not resume every deck")
  RunLoop.current.run(until: Date().addingTimeInterval(0.4))
  let fourthLevel = root.appendingPathComponent("lemmings_music_mod/lemming2.mod")
  try require(triple.startLevel(url: fourthLevel, identity: "triple-four"), "Fourth tune was rejected")
  try require(triple.playingDeckCount == 4, "A rapid fourth selection cut an audible outgoing deck")
  RunLoop.current.run(until: Date().addingTimeInterval(2.0))
  try require(firstDeck?.isPlaying == false && triple.isCrossfading,
    "A later selection renewed the first outgoing deck beyond its own fade deadline")
  RunLoop.current.run(until: Date().addingTimeInterval(0.9))
  try require(triple.currentURL == fourthLevel && triple.playingDeckCount == 1
      && firstDeck?.isPlaying == false && secondDeck?.isPlaying == false,
    "The composite mix did not retire its outgoing tracks")
  triple.stop()
  try require(triple.playingDeckCount == 0, "Stop left a three-way mix deck playing")
  player.resumeOutput()

  // And it moves once, not on every frame that follows.
  let afterCue = player.currentTrackName
  for saved in 2...4 {
    var later = quiet
    later.savedCount = saved
    player.updateTelemetry(later)
  }
  try require(
    player.currentTrackName == afterCue,
    "the mix kept moving after the cue, ending on \(player.currentTrackName)")

  // Every audible outgoing deck stays in the mix until the fade retires it.
  try require(player.isPlaying, "the mix stopped during the crossfade")
  try require(player.playingDeckCount >= 2, "the outgoing mix was cut at level entry")
  let crossfadingTrack = player.currentTrackName

  // Suspending silences both decks. The level-entry fade resumes without a beat wait.
  player.suspendOutput()
  try require(player.playingDeckCount == 0, "suspending output did not pause both fading decks")

  // The game can call start() again for the next level without stopping the
  // DJ first (playMusicForCurrentLevel only stops the other music sources).
  // Calling it here, while suspended, must neither sneak in an audible deck
  // behind the suspension nor maroon the crossfade's other deck so it can
  // resurface later playing alongside a different track.
  player.resetLevel()
  player.start()
  try require(player.playingDeckCount == 0, "start() produced audible output while the mix was suspended")

  player.resumeOutput()
  try require(
    player.isCrossfading && (1...3).contains(player.playingDeckCount) && player.currentTrackName == crossfadingTrack,
    "resuming did not continue the original crossfade cleanly - a stray start() call left "
      + "\(player.playingDeckCount) deck(s) playing on \"\(player.currentTrackName)\" instead")

  player.suspendOutput()
  player.startLevel(url: assigned, identity: "retry")
  try require(player.playingDeckCount == 0, "New level bypassed suspension")
  player.resumeOutput()
  try require(player.currentURL == assigned && player.playingDeckCount == 1
      && !player.isCrossfading && player.activeDeckForTest?.mixGain == 1,
    "Retry resumed an outgoing track from silence to crossfade into its selection")
  RunLoop.current.run(until: Date().addingTimeInterval(2.9))
  try require(player.currentURL == assigned && player.playingDeckCount == 1, "Retry did not finish on the assigned single deck")
  player.updateTelemetry(.init(didWin: false, isComplete: true))
  try require(player.currentURL == assigned, "No failure theme should substitute an arbitrary tune")
  player.updateTelemetry(.init(savedCount: 5, requiredCount: 5, didWin: true, isComplete: true))
  try require(player.currentURL != assigned && player.rescueCueFiredForTest,
    "An early completed win lost its celebration")
  let earlyCelebration = player.currentURL
  player.updateTelemetry(.init(savedCount: 5, requiredCount: 5, didWin: true, isComplete: true))
  try require(player.currentURL == earlyCelebration, "Results repeated the early celebration")
  try require(player.startLevel(url: assigned, identity: "same-song-after-result"), "Same tune was rejected after results")
  try require(!player.rescueCueFiredForTest, "A new level kept the previous celebration cue")
  player.expireOpeningHoldForTest()
  player.updateTelemetry(rescued)
  try require(player.currentURL != assigned, "New level did not restore its one-shot rescue cue")
  player.stop()
  player.setCelebrationAlternates(false)
  let legacyClock = AdaptiveDJPlayer.SourceClock(url: assigned, rate: 1) { 0.3 }
  try require(!player.startCelebration(after: assigned, identity: "legacy-disabled", sourceClock: legacyClock),
    "A legacy celebration ignored the disabled alternates preference")
  player.setCelebrationAlternates(true)
  try require(player.startCelebration(after: assigned, identity: "legacy-win", sourceClock: legacyClock)
      && player.currentURL != assigned && player.rescueCueFiredForTest,
    "A completed legacy deck did not lift its own composition")
  try player.checkWinningThemeIsLooped()
  let legacyCelebration = player.currentURL
  player.updateTelemetry(.init(didWin: true, isComplete: true))
  try require(player.currentURL == legacyCelebration, "The legacy handoff repeated its celebration")
  player.stop()
  try require(!player.isPlaying, "the mix kept playing after stop")
  for (game, firstPath, nextPath) in [
    ("classic", "lemmings_music_mod/cancan.mod", "lemmings_music_mod/doggie.mod"),
    ("lemmings2", "lemmings_2_music_mod_tsyu/medieval.mod", "lemmings_2_music_mod_tsyu/egyptian.mod"),
    ("lemmings3", "lemmings_3_music_mod_tsyu/CLASSIC1.mod", "lemmings_3_music_mod_tsyu/CLASSIC2.mod")
  ] {
    let first = root.appendingPathComponent(firstPath)
    let next = root.appendingPathComponent(nextPath)
    try require(player.startLevel(url: first, identity: game + ":before-pause"), "Paused handover fixture did not start")
    let outgoing = player.activeDeckForTest
    player.suspendOutput()
    try require(player.startLevel(url: next, identity: game + ":after-pause")
        && player.playingDeckCount == 0, "\(game) selection bypassed silence")
    player.resumeOutput()
    try require(player.currentURL == next && player.playingDeckCount == 1
        && !player.isCrossfading && player.activeDeckForTest?.mixGain == 1
        && outgoing?.isPlaying == false,
      "\(game) resumed the outgoing track to mix from silence")
    let continuing = player.activeDeckForTest
    let hold = player.openingHoldForTest
    RunLoop.current.run(until: Date().addingTimeInterval(0.12))
    player.suspendOutput()
    let sourcePosition = continuing?.sourceSeconds ?? 0
    try require(player.startLevel(url: next, identity: game + ":same-after-pause"), "Same paused tune was rejected")
    player.resumeOutput()
    try require(player.activeDeckForTest === continuing && !player.isCrossfading
        && player.playingDeckCount == 1 && player.openingHoldForTest == hold
        && (continuing?.sourceSeconds ?? 0) >= sourcePosition,
      "\(game) restarted its same paused selection or renewed its opening hold")
    player.stop()
  }
  print("PASS direct track selection after silence and same-track resume in Classic, L2 and L3")
  let invalid = FileManager.default.temporaryDirectory.appendingPathComponent("invalid-dj-\(UUID().uuidString).mod")
  try Data("Not a module".utf8).write(to: invalid)
  defer { try? FileManager.default.removeItem(at: invalid) }
  try require(!player.startJourney(trackID: "missing", cycle: 0, identity: "invalid-module", fallback: invalid)
      && player.currentURL == nil,
    "A readable corrupt module suppressed the caller's fallback")
  for (trackID, modulePath) in [
    ("lemmings2.medieval", "lemmings_2_music_mod_tsyu/medieval.mod"),
    ("lemmings3.classic1", "lemmings_3_music_mod_tsyu/CLASSIC1.mod")
  ] {
    let fallback = root.appendingPathComponent(modulePath)
    let started = player.startJourney(trackID: trackID, cycle: 0, identity: trackID + ":first", fallback: fallback)
    try require(started && player.currentURL?.resolvingSymlinksInPath().standardizedFileURL == fallback.resolvingSymlinksInPath().standardizedFileURL,
      "\(trackID) did not start authentically: started=\(started), selected=\(player.currentURL?.path ?? "none"), expected=\(fallback.path)")
    player.stop()
    player.startJourney(trackID: trackID, cycle: 1, identity: trackID + ":later", fallback: fallback)
    try require(player.currentURL?.resolvingSymlinksInPath().standardizedFileURL != fallback.resolvingSymlinksInPath().standardizedFileURL,
      "Sequel did not select its alternate version")
    let alternate = player.currentURL
    player.startJourney(trackID: trackID, cycle: 1, identity: trackID + ":retry", fallback: fallback)
    try require(player.currentURL == alternate, "Retry changed sequel arrangement")
    player.stop()
  }
  let mariarti = root.appendingPathComponent("Archimedes/14. Professor Mariarti (Archimedes).mp3")
  try require(SoundtrackPlayer.recording(trackID: "classic.mariarti", root: root)?.resolvingSymlinksInPath().standardizedFileURL == mariarti.resolvingSymlinksInPath().standardizedFileURL,
    "Recording-only special fallback missing")
  player.load(soundtracks: restricted, catalogueRoot: root)
  try require(player.startJourney(trackID: "classic.mariarti", cycle: 0, identity: "mariarti", includeAlternates: false),
    "Special requires a nonexistent Amiga module")
  try require(player.currentURL?.resolvingSymlinksInPath().standardizedFileURL == mariarti.resolvingSymlinksInPath().standardizedFileURL && player.isPlaying,
    "Special recording did not start")
  player.stop()
  player.load(soundtracks: soundtracks, catalogueRoot: root)
  let sms = root.appendingPathComponent("Lemmings-SMS/Lemmings - 02 - Can-Can (Galop Infernal).m4a")
  player.startLevel(url: sms, identity: "sms-result")
  player.updateTelemetry(.init(didWin: false, isComplete: true))
  try require(player.currentURL == sms, "A failure replaced the track instead of preserving funeral mood")
  player.stop()
  print("PASS assigned tracks, score journeys in all engines, protected cues, retry stability and suspended crossfade")
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let arguments = CommandLine.arguments
let alignmentOnly = arguments.contains("--alignment-only")
let signalOnly = alignmentOnly || (arguments.count == 2 && ["--signal-only", "--mix-only"].contains(arguments[1]))
let root = URL(
  fileURLWithPath: arguments.count > 1
    ? arguments[1] : ".build/local/Ultimate Lemmings.app/Contents/Resources/Music")

do {
  try require(arguments.count <= 2, "Use one Music folder, --signal-only, --mix-only or --alignment-only.")
  try require(signalOnly || FileManager.default.fileExists(atPath: root.path),
    "No Music folder at \(root.path). Build the app or use --signal-only.")
  try MainActor.assumeIsolated {
    if !arguments.contains("--mix-only") { try AdaptiveDJPlayer.checkArrangementHandoff() }
    if !alignmentOnly { try run(root, signalOnly: signalOnly) }
  }
  print(alignmentOnly ? "Adaptive DJ alignment tests passed." : arguments.contains("--mix-only") ? "Adaptive DJ mix tests passed." :
    signalOnly ? "Adaptive DJ signal tests passed." : "Adaptive DJ playback tests passed.")
} catch {
  FileHandle.standardError.write(Data("Adaptive DJ playback tests failed: \(error)\n".utf8))
  exit(1)
}
