import Foundation
import NxlvKit
import LemmingsAppCore

/// Optional soundtrack libraries and the rhythm loops that ride beside recordings.
public enum MusicLibrary {
    public static let changed = Notification.Name("MusicLibraryChanged")
    private static let highlightsKey = "PendingSoundtrackHighlights"
    @MainActor private static var downloadHighlights = DownloadedSoundtrackHighlights(
        pending: (UserDefaults.standard.stringArray(forKey: highlightsKey) ?? []).map {
            directory.appendingPathComponent($0).appendingPathComponent("Music")
        })

    public static var directory: URL {
        #if os(tvOS)
        let location = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let location = FileManager.SearchPathDirectory.applicationSupportDirectory
        #endif
        return FileManager.default.urls(for: location, in: .userDomainMask)[0]
            .appendingPathComponent("Ultimate Lemmings/MusicLibraries", isDirectory: true)
    }

    @MainActor public static func didInstall(_ pack: MusicLibraryCatalogue.Pack, in directory: URL = directory,
                                            highlight: Bool) {
        if highlight {
            downloadHighlights.enqueue(directory.appendingPathComponent(pack.id).appendingPathComponent("Music"))
            saveDownloadHighlights()
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    @MainActor static func startDownloadHighlight(attempt: UUID, matching trackID: String?, enabled: Bool,
                                                  play: (URL) -> Bool) -> Bool {
        let before = downloadHighlights.pending
        let started = downloadHighlights.start(attempt: attempt, matching: trackID, enabled: enabled, play: play)
        if before != downloadHighlights.pending { saveDownloadHighlights() }
        return started
    }

    @MainActor private static func saveDownloadHighlights() {
        let ids = downloadHighlights.pending.compactMap { root -> String? in
            let pack = root.deletingLastPathComponent()
            return pack.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL
                ? pack.lastPathComponent : nil
        }
        if ids.isEmpty { UserDefaults.standard.removeObject(forKey: highlightsKey) }
        else { UserDefaults.standard.set(ids, forKey: highlightsKey) }
    }

    public static func catalogue(at musicRoot: URL? = GameResources.resourceURL?.appendingPathComponent("Music")) -> MusicLibraryCatalogue? {
        guard let url = musicRoot?.appendingPathComponent("libraries.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? MusicLibraryCatalogue(data: data)
    }

    public static func installedRoots(in directory: URL = directory) -> [URL] {
        MusicLibraryStore.installedRoots(in: directory)
    }

    public static func isInstalled(_ pack: MusicLibraryCatalogue.Pack, in directory: URL = directory) -> Bool {
        MusicLibraryStore.isInstalled(pack, in: directory)
    }

    public static func hash(_ url: URL) throws -> String { try MusicLibraryStore.hash(url) }

    public static func rhythmURL(for source: URL, musicRoot: URL? = GameResources.resourceURL?.appendingPathComponent("Music")) -> URL? {
        for root in [musicRoot].compactMap({ $0 }) + installedRoots() {
            let prefix = root.standardizedFileURL.path + "/"
            guard source.standardizedFileURL.path.hasPrefix(prefix),
                  let data = try? Data(contentsOf: root.appendingPathComponent("rhythm.json")),
                  let catalogue = try? MusicRhythmCatalogue(data: data),
                  let entry = catalogue.variants.first(where: { $0.path == String(source.standardizedFileURL.path.dropFirst(prefix.count)) }),
                  (try? hash(source)) == entry.expectedSHA256 else { continue }
            let loop = root.appendingPathComponent(entry.loopPath)
            if (try? hash(loop)) == entry.sha256 { return loop }
        }
        return nil
    }
}

struct DownloadedSoundtrackHighlights {
    private(set) var pending: [URL]
    private var attempt: UUID?
    private var selection: URL?

    init(pending: [URL] = []) { self.pending = pending }

    mutating func enqueue(_ root: URL) {
        if !pending.contains(root) { pending.append(root) }
    }

    mutating func start(attempt: UUID, matching trackID: String?, enabled: Bool, play: (URL) -> Bool) -> Bool {
        if self.attempt == attempt { return enabled && selection.map(play) == true }
        self.attempt = attempt
        selection = nil
        guard enabled else { return false }
        while !pending.isEmpty {
            let root = pending.removeFirst()
            guard let catalogue = SoundtrackCatalogue.load(at: root) else { continue }
            let candidates = catalogue.tracks.sorted {
                let lhs = Self.rank($0, matching: trackID), rhs = Self.rank($1, matching: trackID)
                return lhs == rhs ? $0.id < $1.id : lhs < rhs
            }
            for track in candidates where Self.rank(track, matching: trackID) < 4 {
                for variant in track.variants where variant.confidence == "documented" {
                    let source = root.appendingPathComponent(variant.path)
                    if FileManager.default.isReadableFile(atPath: source.path), play(source) {
                        selection = source
                        return true
                    }
                }
            }
        }
        return false
    }

    private static func rank(_ track: SoundtrackCatalogue.Track, matching trackID: String?) -> Int {
        if track.id == trackID, ["level", "special", "seasonal"].contains(track.role) { return 0 }
        switch track.role {
        case "level": return 1
        case "seasonal", "special": return 2
        case "demo", "bonus": return 3
        default: return 4
        }
    }
}
