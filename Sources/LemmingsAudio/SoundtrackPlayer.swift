import AVFoundation
import NxlvKit
import LemmingsAppCore

/// Plays a soundtrack made of ordinary audio files.
///
/// The module player reproduces the Amiga hardware, note for note. This plays
/// recordings instead: a rip of the Amiga audio, a console version, or a
/// remix. Each folder of audio files is one soundtrack, so a player can keep
/// several and choose between them.
///
/// Recordings come from the main bundle, optional libraries or user files.
@MainActor public final class SoundtrackPlayer {
  public init() {}

  /// Extensions the system decoder reads without extra work.
  static public let audioExtensions: Set<String> = ["wav", "aif", "aiff", "aifc", "mp3", "m4a", "caf", "flac"]

  private var player: MusicFileDeck?
  public var audioDiagnostics: AudioBufferStatistics? { player?.audioDiagnostics }
  public var lastPlaybackError: String? { player?.lastPlaybackError }
  public var sourceSeconds: Double { player?.sourceSeconds ?? 0 }
  public private(set) var currentURL: URL?
  private var resumeAfterSleep = false
  private var outputSuspended = false
  private var pauseUsesRhythm = false
  public private(set) var tracks: [URL] = []
  public private(set) var volume: Float = 0.8
  public private(set) var muted = false
  public private(set) var playbackRate: Float = 1

  public func setTransitionTempo(_ ratio: Double, baseRate: Double) {
    player?.setDJPlaybackRate(Float(baseRate * ratio))
    player?.setMixTempoRatio(ratio)
  }
  private var speedPitch: Double = 0
  public private(set) var originalMix = false

  /// The soundtracks found under a root, one per folder.
  ///
  /// A folder counts only when it holds audio files directly. Module folders
  /// belong to the module player and are left out.
  static public func soundtracks(at root: URL) -> [String: [URL]] {
    var found: [String: [URL]] = [:]
    for directory in [root] + MusicLibrary.installedRoots() {
      for (name, urls) in recordings(in: directory) { found[name, default: []].append(contentsOf: urls) }
    }
    return found.mapValues { Array(Set($0)).sorted { $0.path < $1.path } }
  }

  private static func recordings(in root: URL) -> [String: [URL]] {
    let manager = FileManager.default
    guard let walker = manager.enumerator(at: root,
      includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return [:] }
    var found: [String: [URL]] = [:]
    let sourceOnly = SoundtrackCatalogue.load(at: root)?.sourceOnlyPaths ?? []
    for case let url as URL in walker {
      if url.lastPathComponent == "By Track" { walker.skipDescendants(); continue }
      guard audioExtensions.contains(url.pathExtension.lowercased()),
            (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
      guard let relative = relativePath(url, under: root), !sourceOnly.contains(relative) else { continue }
      let folder = (relative as NSString).deletingLastPathComponent
      found[folder, default: []].append(url)
    }
    return found.mapValues { $0.sorted { $0.path < $1.path } }
  }

  /// The path of a file below a root. The directory enumerator can return
  /// resolved paths for a root reached through a symbolic link, so compare
  /// both sides after resolution.
  static public func relativePath(_ url: URL, under root: URL) -> String? {
    let base = root.resolvingSymlinksInPath().path + "/"
    let path = url.resolvingSymlinksInPath().path
    return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : nil
  }

  /// Resolve recordings through composition identity before using legacy aliases.
  static public func matches(_ url: URL, trackID: String, root: URL) -> Bool {
    guard let relative = cataloguePath(url, root: root) else { return false }
    if let entry = SoundtrackCatalogue.load(at: root)?.entry(path: relative) {
      return entry.track.id == trackID && entry.variant.confidence == "documented"
    }
    return LevelMusicSelection.matchesRecording(url.deletingPathExtension().lastPathComponent,
      track: String(trackID.split(separator: ".").last ?? ""))
  }

  /// Some port-exclusive themes have no Amiga module counterpart.
  static public func recording(trackID: String, root: URL) -> URL? {
    guard let catalogue = SoundtrackCatalogue.load(at: root) else { return nil }
    let paths = Set((catalogue.track(id: trackID)?.variants ?? []).filter {
      audioExtensions.contains(URL(fileURLWithPath: $0.path).pathExtension.lowercased()) &&
        FileManager.default.isReadableFile(atPath: root.appendingPathComponent($0.path).path)
    }.map(\.path))
    return catalogue.select(trackID: trackID, cycle: 0, availablePaths: paths)
      .map { root.appendingPathComponent($0.path) }
  }

  static public func isSeasonal(_ name: String) -> Bool {
    let name = name.lowercased()
    return ["holiday", "xmas", "christmas"].contains { name.contains($0) }
  }

  static public func isSeasonal(_ title: ClassicTitle?) -> Bool {
    switch title {
    case .xmasLemmings1991, .xmasLemmings1992, .holidayLemmings1993, .holidayLemmings1994: return true
    default: return false
    }
  }

  static public func djSoundtracks(at root: URL, includeOtherSoundtracks: Bool = true, seasonal: Bool = false) -> [String: [URL]] {
    let roots = [root] + MusicLibrary.installedRoots() + (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map {
      [$0.appendingPathComponent("Ultimate Lemmings/Soundtracks", isDirectory: true)]
    } ?? [])
    var found: [String: [URL]] = [:]
    for directory in roots {
      guard let walker = FileManager.default.enumerator(at: directory,
        includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
      let catalogue = SoundtrackCatalogue.load(at: directory)
      let sourceOnly = catalogue?.sourceOnlyPaths ?? []
      for case let url as URL in walker {
        if url.lastPathComponent == "By Track" { walker.skipDescendants(); continue }
        guard audioExtensions.union(["mod"]).contains(url.pathExtension.lowercased()),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
        guard let trackPath = relativePath(url, under: directory), !sourceOnly.contains(trackPath) else { continue }
        let relative = (trackPath as NSString).deletingLastPathComponent
        let classic = relative == "lemmings_music_mod" || relative == "Traditional Remixes"
          || relative.hasPrefix("CoLD SToRAGE - Lemmings - the original AMIGA")
        let entry = catalogue?.entry(path: trackPath)
        let isHoliday = entry.map { $0.track.game == "holiday" } ?? isSeasonal(trackPath)
        guard isHoliday == seasonal else { continue }
        let exclusiveSpecial = entry.map { $0.track.role == "special" && !$0.track.variants.contains { $0.quality == "native-module" } } ?? false
        guard seasonal || includeOtherSoundtracks || classic || exclusiveSpecial else { continue }
        found[relative, default: []].append(url)
      }
    }
    return found.mapValues { $0.sorted { $0.path < $1.path } }
  }

  static public func cataloguePath(_ url: URL, root: URL?) -> String? {
    if let root, let path = relativePath(url, under: root) { return path }
    return installedLocation(for: url)?.path
  }

  static public func installedCatalogueEntry(for url: URL) -> (track: SoundtrackCatalogue.Track, variant: SoundtrackCatalogue.Variant)? {
    guard let location = installedLocation(for: url) else { return nil }
    return SoundtrackCatalogue.load(at: location.root)?.entry(path: location.path)
  }

  static func installedLocation(for url: URL) -> (root: URL, path: String)? {
    let directory = MusicLibrary.directory
    guard let relative = relativePath(url, under: directory) else { return nil }
    let pieces = relative.split(separator: "/")
    guard pieces.count >= 3, !pieces[0].hasPrefix("."), pieces[1] == "Music" else { return nil }
    return (directory.appendingPathComponent(String(pieces[0])).appendingPathComponent("Music"),
            pieces.dropFirst(2).joined(separator: "/"))
  }

  /// Installed libraries carry their own playback hashes after AAC encoding.
  static public func playbackProfile(for url: URL,
      musicRoot: URL? = GameResources.resourceURL?.appendingPathComponent("Music")) -> MusicPlaybackCatalogue.Entry? {
    var roots = [musicRoot].compactMap { $0 } + MusicLibrary.installedRoots()
    var parent = url.deletingLastPathComponent()
    for _ in 0..<8 {
      if FileManager.default.fileExists(atPath: parent.appendingPathComponent("recording-playback.json").path) {
        roots.append(parent); break
      }
      let next = parent.deletingLastPathComponent()
      if next == parent { break }; parent = next
    }
    for root in roots {
      guard let path = cataloguePath(url, root: root),
            let entry = MusicPlaybackCatalogue.load(at: root)?.entry(path: path),
            (try? MusicLibrary.hash(url)) == entry.expectedSHA256 else { continue }
      return entry
    }
    return nil
  }

  public func load(_ urls: [URL], originalMix: Bool = false) {
    // A braking or resting record keeps its place for the next attempt.
    if !vinylStopping && !vinylHeld { stop() }
    tracks = urls
    self.originalMix = originalMix
  }

  /// Plays a track, wrapping around, and returns its name for the status line.
  @discardableResult
  public func play(index: Int) -> String? {
    guard !tracks.isEmpty else { return nil }
    let url = tracks[((index % tracks.count) + tracks.count) % tracks.count]
    if vinylStopping {
      // The braking record finishes first. Its release starts this track.
      vinylPendingIndex = index
      return url.deletingPathExtension().lastPathComponent
    }
    guard let made = MusicFileDeck(url: url, rhythmURL: MusicLibrary.rhythmURL(for: url),
      profile: Self.playbackProfile(for: url), originalMix: originalMix) else { return nil }
    made.volume = muted ? 0 : volume * resultGain
    made.playbackRate = playbackRate
    made.setSpeedPitch(speedPitch)
    made.setNukeAmount(nukeAmount)
    made.setResultFilter(resultFilter)
    player?.stop()
    player = made
    if vinylHeld {
      vinylHeld = false
      vinylRamp.run(.start, apply: { made.setVinyl(rate: $0, gain: $1) }) { made.setVinyl(rate: 1, gain: 1) }
    }
    made.play()
    guard made.isPlaying else { currentURL = nil; return nil }
    currentURL = url
    return url.deletingPathExtension().lastPathComponent
  }

  private let vinylRamp = VinylRamp()
  private var vinylStopping = false
  private var vinylHeld = false
  private var vinylPendingIndex: Int?
  private var vinylReleaseRequested = false

  /// Brakes the playing track like a record stopped by hand.
  ///
  /// `vinylRelease()` lets it run on from the finger hold. A `play(index:)`
  /// releases its new track instead. Either waits for an unfinished brake.
  public func vinylStop() {
    guard let deck = player, deck.isPlaying, !vinylStopping, !vinylHeld else { return }
    vinylStopping = true
    vinylRamp.run(.stop, apply: { deck.setVinyl(rate: $0, gain: $1) }) { [weak self] in
      guard let self else { return }
      self.vinylStopping = false
      let release = self.vinylReleaseRequested
      self.vinylReleaseRequested = false
      // A resting record keeps turning silently at the slowest speed.
      self.vinylHeld = true
      if let index = self.vinylPendingIndex {
        self.vinylPendingIndex = nil
        self.play(index: index)
      } else if release {
        self.vinylRelease()
      }
    }
  }

  /// Lets a braked track run on from the finger hold.
  public func vinylRelease() {
    if vinylStopping { vinylReleaseRequested = true; return }
    guard vinylHeld, let deck = player else { return }
    vinylHeld = false
    vinylRamp.run(.start, apply: { deck.setVinyl(rate: $0, gain: $1) }) { deck.setVinyl(rate: 1, gain: 1) }
  }

  public func stop() {
    vinylRamp.cancel()
    vinylStopping = false
    vinylHeld = false
    vinylPendingIndex = nil
    vinylReleaseRequested = false
    resumeAfterSleep = false
    outputSuspended = false
    player?.stop()
    player = nil
  }

  public func suspendOutput(rhythmOnly: Bool = false, immediately: Bool = false, spinDownDuration: Double? = nil) {
    if immediately {
      vinylRamp.cancel()
      vinylStopping = false; vinylHeld = false
      vinylPendingIndex = nil; vinylReleaseRequested = false
      player?.setVinyl(rate: 1, gain: 1)
    }
    player?.cancelRewind()
    guard immediately || !outputSuspended || pauseUsesRhythm != rhythmOnly else { return }
    if !outputSuspended { resumeAfterSleep = isPlaying }
    outputSuspended = true
    pauseUsesRhythm = rhythmOnly
    player?.suspendOutput(rhythmOnly: rhythmOnly, immediately: immediately, spinDownDuration: spinDownDuration)
  }

  public func resumeOutput() {
    guard outputSuspended else {
      player?.recoverOutput()
      return
    }
    outputSuspended = false
    if resumeAfterSleep { player?.resumeOutput() }
    resumeAfterSleep = false
  }

  private var nukeAmount: Float = 0
  public func setNukeAmount(_ amount: Float) {
    nukeAmount = amount
    player?.setNukeAmount(amount)
  }
  var resultFilter: Float = 0 { didSet { player?.setResultFilter(resultFilter) } }

  var resultGain: Float = 1 { didSet { player?.volume = muted ? 0 : volume * resultGain } }

  public func setVolume(_ value: Double) {
    volume = Float(min(1, max(0, value)))
    player?.volume = muted ? 0 : volume * resultGain
  }

  public func playRewind() { player?.playRewind() }

  public func setPlaybackRate(_ value: Double) {
    playbackRate = Float(min(1, max(0.5, value)))
    player?.playbackRate = playbackRate
  }

  public func setSpeedPitch(_ cents: Double) {
    speedPitch = cents
    player?.setSpeedPitch(cents)
  }

  public func setMuted(_ value: Bool) {
    muted = value
    player?.volume = muted ? 0 : volume * resultGain
  }

  public var isPlaying: Bool { player?.isPlaying == true }
  public var hasCurrentTrack: Bool { player != nil }
}
