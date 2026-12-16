#if os(iOS) || os(tvOS) || os(visionOS)
import Foundation
import LemmingsAppCore
import LemmingsAudio
import NxlvKit

/// The optional soundtrack libraries: what exists, what is installed, and what is downloading.
@MainActor final class MobileMusicLibraries {
    static let shared = MobileMusicLibraries()

    static var directory: URL { MusicLibrary.directory }

    private(set) var progress: [String: Double] = [:]
    private(set) var failure: String?
    var onChange: (() -> Void)?
    private let installer = MusicLibraryInstaller()
    private var tasks: [String: Task<Void, Never>] = [:]
    private var allRequestedPacks: Set<String>?
    private var downloadAllPacks: [String: Int64] = [:]

    var catalogue: MusicLibraryCatalogue? {
        guard let url = GameResources.resourceURL?.appendingPathComponent("Music/libraries.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? MusicLibraryCatalogue(data: data)
    }

    var isDownloading: Bool { !tasks.isEmpty }

    var downloadAllProgress: Double? {
        let total = downloadAllPacks.values.reduce(0, +)
        guard total > 0 else { return nil }
        let received = downloadAllPacks.reduce(0.0) { sum, pack in
            sum + Double(pack.value) * (progress[pack.key] ?? 1)
        }
        return received / Double(total)
    }

    func isInstalled(_ pack: MusicLibraryCatalogue.Pack) -> Bool {
        MusicLibraryStore.isInstalled(pack, in: Self.directory)
    }

    func isBundled(_ pack: MusicLibraryCatalogue.Pack) -> Bool {
        guard let root = GameResources.resourceURL else { return false }
        return pack.files.filter { !$0.path.hasSuffix(".json") }.allSatisfy {
            FileManager.default.isReadableFile(atPath: root.appendingPathComponent($0.path).path)
        }
    }

    var downloadable: [MusicLibraryCatalogue.Pack] {
        (catalogue?.packs ?? []).filter { !isBundled($0) && !isInstalled($0) }
    }

    func downloadAll() {
        guard downloadAllPacks.isEmpty else { return }
        let packs = downloadable
        guard !packs.isEmpty else { return }
        for pack in packs { download(pack, individually: false) }
        downloadAllPacks = Dictionary(uniqueKeysWithValues: packs.filter { tasks[$0.id] != nil }.map { ($0.id, $0.bytes) })
        onChange?()
    }

    func download(_ pack: MusicLibraryCatalogue.Pack, individually: Bool = true) {
        guard tasks[pack.id] == nil, !isBundled(pack), !isInstalled(pack) else { return }
        let missing = Set(downloadable.map(\.id))
        let queued = Set(tasks.filter { !$0.value.isCancelled }.map(\.key)).union([pack.id])
        if !missing.isEmpty && missing.isSubset(of: queued) {
            allRequestedPacks = missing
            AnonymousTelemetry.shared.soundtrackAllSelected()
        }
        failure = nil
        progress[pack.id] = 0
        tasks[pack.id] = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.installer.download(pack, to: Self.directory) { [weak self] value in
                    Task { @MainActor in self?.report(value, for: pack.id) }
                }
                MusicLibrary.didInstall(pack, highlight: individually && !Task.isCancelled)
                try Task.checkCancellation()
                if self.allRequestedPacks?.remove(pack.id) != nil,
                   self.allRequestedPacks?.isEmpty == true {
                    if self.downloadable.isEmpty {
                        AnonymousTelemetry.shared.soundtrackAllDownloaded()
                    }
                    self.allRequestedPacks = nil
                }
            } catch {
                self.allRequestedPacks = nil
                if self.downloadAllPacks[pack.id] != nil { self.downloadAllPacks.removeAll() }
                if !Task.isCancelled, !(error is CancellationError) {
                    self.failure = (error as? LocalizedError)?.errorDescription ?? L10n.text("The download did not finish.")
                }
            }
            self.progress[pack.id] = nil
            self.tasks[pack.id] = nil
            if self.downloadAllPacks.keys.allSatisfy({ self.tasks[$0] == nil }) { self.downloadAllPacks.removeAll() }
            self.onChange?()
        }
        if individually { onChange?() }
    }

    /// The network reports many times a second. The page changes only when the whole percent does,
    /// and a late report never revives a download that has finished or been cancelled.
    private func report(_ value: Double, for id: String) {
        guard tasks[id] != nil, Int(value * 100) > Int((progress[id] ?? 0) * 100) else { return }
        progress[id] = value
        onChange?()
    }

    func cancel(_ pack: MusicLibraryCatalogue.Pack) {
        if allRequestedPacks?.contains(pack.id) == true { allRequestedPacks = nil }
        tasks[pack.id]?.cancel()
    }

    func remove(_ pack: MusicLibraryCatalogue.Pack) {
        allRequestedPacks = nil
        try? MusicLibraryStore.remove(pack, in: Self.directory)
        NotificationCenter.default.post(name: MusicLibrary.changed, object: nil)
        onChange?()
    }

    /// "73 MB" or "1.2 GB", the way the download is described to a player.
    static func size(_ bytes: Int64) -> String {
        bytes >= 1_000_000_000 ? String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
                               : "\(max(1, Int((Double(bytes) / 1_000_000).rounded()))) MB"
    }
}
#endif
