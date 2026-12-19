import Foundation
import LemmingsAppCore
import NxlvKit

extension MusicLibrary {
    /// A download can finish while the player reads the contributor list.
    @MainActor public static func observeCredits(
        in storage: AppStorage = .current(), activeResources: URL? = GameResources.resourceURL,
        _ update: @escaping @MainActor ([AboutContent.Paragraph]) -> Void
    ) -> Task<Void, Never> {
        Task {
            let changes = NotificationCenter.default.notifications(named: changed).map { _ in () }
            @MainActor func refresh() async {
                let rows = await installedCredits(in: storage, activeResources: activeResources)
                if !Task.isCancelled { update(rows) }
            }
            await refresh()
            for await _ in changes { await refresh() }
        }
    }

    static func installedCredits(in storage: AppStorage, activeResources: URL?) async -> [AboutContent.Paragraph] {
        var credits = InstalledMusicCredits()
        let active = activeResources ?? storage.resources
        let main = active.appendingPathComponent("Music")
        let catalogue = SoundtrackCatalogue.load(at: main)
        if let catalogue { credits.add(catalogue, at: main) }
        if let bank = ClassicMacMusicLibrary(root: active.appendingPathComponent("MacMusic")) {
            credits.add(bank, catalogue: catalogue)
        }
        let bundled = storage.resources.appendingPathComponent("Music")
        let libraries = storage.applicationSupport.appendingPathComponent("MusicLibraries")
        let otherRoots = [bundled, storage.resources.appendingPathComponent("AlternativeAssets/Music")]
            + installedRoots(in: libraries) + [storage.applicationSupport.appendingPathComponent("Soundtracks")]
        for root in otherRoots where root != main {
            if let other = SoundtrackCatalogue.load(at: root) { credits.add(other, at: root) }
        }
        for module in GameLoadingIntroModules.urls(in: storage, activeResources: active) {
            let name = module.deletingPathExtension().lastPathComponent
            guard let split = name.range(of: " - ") else { continue }
            credits.add(source: L10n.text("Intro sequence"), artist: String(name[..<split.lowerBound]),
                        title: String(name[split.upperBound...]))
        }
        return credits.paragraphs
    }
}

private struct InstalledMusicCredits {
    private var sources: [String: [String: Set<String>]] = [:]

    mutating func add(source: String, artist: String, title: String) {
        guard !artist.isEmpty, !title.isEmpty else { return }
        sources[source, default: [:]][artist, default: []].insert(title)
    }

    mutating func add(_ catalogue: SoundtrackCatalogue, at root: URL) {
        for track in catalogue.tracks {
            if Task.isCancelled { return }
            for variant in track.variants {
                let file = root.appendingPathComponent(variant.path)
                guard FileManager.default.isReadableFile(atPath: file.path),
                      (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                guard var artist = Self.credit(game: track.game, variant: variant) else { continue }
                if let licence = variant.licence, !licence.isEmpty { artist += " · " + licence }
                let source: String
                if track.game == "lix" { source = "Lix" }
                else if variant.remix != "original" { source = Self.gameName(track.game) + " · Remixes" }
                else if variant.quality == "composer-recording" { source = "Amiga recordings" }
                else { source = Self.gameName(track.game) + " · " + Self.portName(variant.port) }
                add(source: source, artist: artist, title: Self.title(track))
            }
        }
    }

    mutating func add(_ bank: ClassicMacMusicLibrary, catalogue: SoundtrackCatalogue?) {
        for path in ClassicMacMusicLibrary.requiredPaths {
            let family = String(path.prefix { $0 != "/" })
            let game = family == "xmas" ? "holiday" : family
            let name = bank.root.appendingPathComponent(path).deletingPathExtension().lastPathComponent
            let title = catalogue?.track(id: game + "." + name)?.title ?? name.capitalized
            add(source: Self.gameName(game) + " · " + L10n.text("Macintosh"),
                artist: game == "classic" ? "Brian Johnston, Tim Wright" : "Tony Williams", title: title)
        }
    }

    // Published packs retain the original filename for some remix titles.
    private static func title(_ track: SoundtrackCatalogue.Track) -> String {
        if track.id == "classic.march-of-the-greentops" { return "March of the Greentops" }
        if track.id.hasPrefix("ohno.mandelsoft-ohno_") { return "Track " + track.id.suffix(2) }
        if track.id.hasPrefix("paintball.mandelsoft-lpb_") { return "Paintball " + track.id.suffix(2) }
        return track.title
    }

    private static func credit(game: String, variant: SoundtrackCatalogue.Variant) -> String? {
        if let names = variant.credits?.trimmingCharacters(in: .whitespacesAndNewlines), !names.isEmpty {
            // The FM Towns tag for Dance of the Reed Flutes cuts off the last letter.
            if names == "Pyotr Ilyich Tchaikovsky, Tim Wrigh" { return names + "t" }
            return names.replacingOccurrences(of: "; ", with: ", ")
        }
        // Use the original game credits only for the corresponding releases.
        guard variant.remix == "original" else { return nil }
        if variant.port == "amiga", variant.quality != "native-module" { return nil }
        switch (game, variant.port) {
        case ("classic", "amiga"), ("holiday", "amiga"): return "Brian Johnston, Tim Wright"
        case ("ohno", "amiga"), ("demo", "amiga"): return "Brian Johnston"
        case ("lemmings2", "amiga"): return "Raymond Usher, Brian Johnston, David Whittaker"
        case ("lemmings3", "amiga"): return "Colin Anderson, Raymond Usher"
        case ("lemmings3d", "playstation"), ("lemmings3d", "saturn"): return "PC Music"
        case ("lemmings2006", "ps2"), ("lemmings2006", "psp"): return "Tim Follin"
        case ("classic", "playstation"): return "Phil Stringer"
        case ("classic", "arcade") where variant.path.hasPrefix("Lemmings_(Arcade)/"):
            return "Paul999 (VGM capture)"
        case ("classic", "pc-engine") where variant.path.hasPrefix("Lemmings_(PC_Engine_CD)/"),
             ("classic", "game-boy-color") where variant.path.hasPrefix("Lemmings_and_Oh_No_More_Lemmings_(Game_Boy_Color)/"):
            return "Zophar's Domain (archive)"
        default: return nil
        }
    }

    private static func gameName(_ game: String) -> String {
        switch game {
        case "classic": "Lemmings"
        case "ohno": "Oh No! More Lemmings"
        case "holiday": "Holiday Lemmings"
        case "lemmings2": "Lemmings 2"
        case "lemmings3": "Lemmings 3"
        case "lemmings3d": "Lemmings 3D"
        case "lemmings2006": "Lemmings (2006)"
        case "paintball": "Lemmings Paintball"
        case "demo": "Lemmings Demo"
        default: game.capitalized
        }
    }

    private static func portName(_ port: String) -> String {
        switch port {
        case "dos-opl2": "DOS AdLib"
        case "dos-opl3": "DOS OPL3"
        case "c64", "nes", "snes", "ps2", "psp", "pc-98", "x68000": port.uppercased()
        case "fm-towns": "FM Towns"
        case "pc-engine": "PC Engine CD"
        case "playstation": "PlayStation"
        default: port.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }

    var paragraphs: [AboutContent.Paragraph] {
        guard !sources.isEmpty else { return [] }
        var rows = [AboutContent.Paragraph(text: L10n.text("Music"), heading: true, title: true)]
        for (source, artists) in sources.sorted(by: { $0.key < $1.key }) {
            rows.append(.init(text: source, heading: true))
            for (artist, titles) in artists.sorted(by: { $0.key < $1.key }) {
                let tracks = titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                rows.append(.init(text: artist + " — " + tracks.joined(separator: ", ")))
            }
        }
        return rows
    }
}
