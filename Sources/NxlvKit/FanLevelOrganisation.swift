import Foundation

/// Browsing groups never replace the pack and level identities used by saves.
public enum FanLevelOrganisation {
    public static let maximumRows = 10

    /// Retain one result per browser. Compare all display inputs so a replacement
    /// with the same pack ID can still change its title, creator or count.
    public struct Browser {
        private struct Input: Equatable {
            let packs: [Pack]
            let query: String
            let credits: [String: String]?
            let locale: Locale
            let language: String
            let expanded: Bool
        }
        private var last: (input: Input, root: Group)?
        private(set) var builds = 0

        public init() {}

        public mutating func root(_ packs: [Pack], query: String, credits: [String: String]? = nil,
                                  locale: Locale = .current) -> Group {
            let interface = L10n.interface
            let input = Input(packs: packs, query: query, credits: credits, locale: locale,
                              language: interface.language, expanded: interface.expandsText)
            if let last, last.input == input { return last.root }
            let root = credits.map { guide(packs, query: query, credits: $0) } ?? library(packs, query: query)
            last = (input, root)
            builds += 1
            return root
        }
    }

    public struct Pack: Equatable, Sendable {
        public let id: String
        public let title: String
        public let engine: LevelSourceEngine
        public let levelCount: Int?
        public let creator: String?

        var lessonTitle: String {
            if id == "fan:lldb-400" || id == "lldb-400" { return "The Unidentified Territory" }
            return title
        }

        public init(id: String, title: String, engine: LevelSourceEngine = .classic, levelCount: Int? = nil, creator: String? = nil) {
            self.id = id
            self.title = title
            self.engine = engine
            self.levelCount = levelCount
            self.creator = creator
        }
    }

    public enum Command: String, Sendable {
        case collections = "fanCollections", importPack = "sequelFan.import", sources = "sequelFan.sources", update = "fanUpdate"
    }

    public struct Group: Equatable, Sendable {
        public let id: String
        public let title: String
        public let packID: String?
        public let children: [Group]
        public var levelCount: Int? = nil
        public var command: Command? = nil
        public var packIDs: [String] {
            if id == "guide" { return children.first { $0.id == "browse" }?.packIDs ?? [] }
            if id == "browse" { return children.first { $0.id == "all" }?.packIDs ?? [] }
            return packID.map { [$0] } ?? children.flatMap(\.packIDs)
        }

        public var showsCount: Bool {
            command == nil && packID == nil && !["guide", "manage", "creators", "browse", "start", "all"].contains(id)
        }

        public var countLabel: String {
            if let levelCount {
                return L10n.plural("count.levels", count: levelCount, one: "%ld level", other: "%ld levels")
            }
            return L10n.plural("count.packs", count: packIDs.count, one: "%ld pack", other: "%ld packs")
        }

        public var navigationTitle: String {
            if !showsCount { return title }
            return title + "  " + countLabel
        }

        public func group(at path: [String]) -> Group? {
            guard let first = path.first else { return self }
            return children.first { $0.id == first }?.group(at: Array(path.dropFirst()))
        }
    }

    private enum Category: String, CaseIterable {
        case learning, magazines, fan, lemmings2, lemmings3, neolemmix, community, ports
        var title: String {
            switch self {
            case .learning: L10n.text("Learning")
            case .magazines: L10n.text("Magazines & books")
            case .fan: L10n.text("Fan packs")
            case .neolemmix: LevelSourceEngine.neolemmix.displayName
            case .lemmings2: LevelSourceEngine.lemmings2.displayName
            case .lemmings3: LevelSourceEngine.lemmings3.displayName
            case .community: L10n.text("Contests & community")
            case .ports: L10n.text("Ports & remakes")
            }
        }
    }

    public static func library(_ packs: [Pack], query: String = "") -> Group {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let unique = Dictionary(packs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let matches = unique.values.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        let categories = Category.allCases.compactMap { category -> Group? in
            let members = matches.filter { categoryFor($0) == category }
            guard !members.isEmpty else { return nil }
            let families = Dictionary(grouping: members) { series($0.title).lowercased() }
            let groups = families.map { key, packs -> Group in
                let ordered = packs.sorted { precedes($0.title, $1.title, tie: $0.id < $1.id) }
                let leaves = ordered.map { Group(id: "pack:" + $0.id, title: $0.title, packID: $0.id, children: []) }
                guard leaves.count > 1 else { return leaves[0] }
                return Group(id: "series:" + key, title: series(ordered[0].title), packID: nil,
                             children: bounded(leaves))
            }.sorted { precedes($0.title, $1.title, tie: $0.id < $1.id) }
            var group = Group(id: category.rawValue, title: category.title, packID: nil, children: bounded(groups))
            if category == .lemmings2 || category == .lemmings3 || category == .neolemmix {
                let counts = members.compactMap(\.levelCount)
                if counts.count == members.count { group.levelCount = counts.reduce(0, +) }
            }
            return group
        }
        return Group(id: "root", title: L10n.text("Fan Lemmings"), packID: nil, children: categories)
    }

    /// The same pack can appear in a lesson, a creator's list and the full catalogue.
    public static func guide(_ packs: [Pack], query: String = "", credits: [String: String] = [:]) -> Group {
        let unique = Dictionary(packs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func author(_ pack: Pack) -> String? {
            guard let value = pack.creator ?? credits[pack.id] ?? credits["fan:" + pack.id] else { return nil }
            let name = value.replacingOccurrences(of: #"(?i)^by\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        func leaf(_ pack: Pack, context: Bool = false) -> Group {
            let title = context ? pack.title + " (" + pack.engine.displayName + ")" : pack.title
            return Group(id: "pack:" + pack.id, title: title, packID: pack.id, children: [])
        }
        func ordered(_ a: Pack, _ b: Pack) -> Bool {
            precedes(a.title, b.title, tie: a.id < b.id)
        }
        let title = L10n.text("Fan Lemmings")
        let terms = query.split(whereSeparator: \.isWhitespace).map { searchKey(String($0)) }.filter { !$0.isEmpty }
        if !terms.isEmpty {
            let matches = unique.values.filter { pack in
                let identifier = pack.id.replacingOccurrences(of: "fan:", with: "")
                let databaseID = identifier.hasPrefix("lldb-") ? identifier : ""
                let fields = [pack.title, pack.lessonTitle, author(pack) ?? "", pack.engine.displayName, databaseID].map(searchKey)
                return terms.allSatisfy { term in fields.contains { $0.contains(term) } }
            }.sorted(by: ordered)
            return Group(id: "results", title: title, packID: nil, children: bounded(matches.map { leaf($0, context: true) }))
        }

        let catalogue = library(Array(unique.values))
        var choices: [Group] = []
        let lessons = unique.values.filter { pack in
            ["lldb-409", "lldb-400", "fan:lldb-409", "fan:lldb-400"].contains(pack.id) ||
                (pack.engine == .neolemmix && pack.title == "NeoLemmix Introduction Pack")
        }.sorted { a, b in
            if a.engine != b.engine { return a.engine == .classic }
            return ordered(a, b)
        }
        if !lessons.isEmpty {
            let steps = lessons.map { Group(id: "pack:" + $0.id, title: $0.lessonTitle, packID: $0.id, children: []) }
            choices.append(Group(id: "start", title: L10n.text("Start here"), packID: nil, children: steps))
        }
        if !catalogue.children.isEmpty {
            let alphabet = unique.values.sorted(by: ordered).map { leaf($0, context: true) }
            var shelves = [Group(id: "all", title: L10n.text("All packs A-Z"), packID: nil, children: bounded(alphabet))]
            let classic = unique.values.filter { $0.engine == .classic }
            let classicGroups = catalogue.children.filter { LevelSourceEngine(rawValue: $0.id) == nil }
            if !classicGroups.isEmpty {
                let counts = classic.compactMap(\.levelCount)
                shelves.append(Group(id: "classic", title: LevelSourceEngine.classic.displayName, packID: nil,
                                     children: classicGroups,
                                     levelCount: counts.count == classic.count ? counts.reduce(0, +) : nil))
            }
            shelves += catalogue.children.filter { LevelSourceEngine(rawValue: $0.id) != nil }
            choices.append(Group(id: "browse", title: L10n.text("Browse packs"), packID: nil, children: shelves))
        }
        var byCreator: [String: [Pack]] = [:]
        for pack in unique.values {
            if let name = author(pack) { byCreator[name, default: []].append(pack) }
        }
        if !byCreator.isEmpty {
            let creators = byCreator.keys.sorted { precedes($0, $1, tie: $0 < $1) }.map { name in
                Group(id: "creator:" + name, title: name, packID: nil,
                      children: bounded(byCreator[name, default: []].sorted(by: ordered).map { leaf($0, context: true) }))
            }
            choices.append(Group(id: "creators", title: L10n.text("Creators"), packID: nil, children: bounded(creators)))
        }
        choices.append(Group(id: "collections", title: L10n.text("Collections & playlists"), packID: nil,
                             children: [], command: .collections))
        choices.append(Group(id: "manage", title: L10n.text("Add packs"), packID: nil, children: [
            Group(id: "import", title: L10n.text("Import fan pack"), packID: nil, children: [], command: .importPack),
            Group(id: "sources", title: L10n.text("Find sequel packs"), packID: nil, children: [], command: .sources),
            Group(id: "update", title: L10n.text("Check for new packs"), packID: nil, children: [], command: .update)
        ]))
        return Group(id: "guide", title: title, packID: nil, children: choices)
    }

    private static func searchKey(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func precedes(_ lhs: String, _ rhs: String, tie: Bool) -> Bool {
        let order = lhs.lowercased().compare(rhs.lowercased(), options: .numeric)
        return order == .orderedSame ? tie : order == .orderedAscending
    }

    /// Alphabetical ranges also bound large series and future downloaded collections.
    private static func bounded(_ groups: [Group]) -> [Group] {
        guard groups.count > maximumRows else { return groups }
        let bands = ["0 - 9", "A - D", "E - H", "I - L", "M - P", "Q - T", "U - Z", "#"]
        func initial(_ title: String) -> String {
            String(title.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .prefix(1)).uppercased()
        }
        func band(_ title: String) -> String {
            let letter = initial(title)
            if let first = letter.first, first.isNumber { return bands[0] }
            for label in bands.dropFirst().dropLast() {
                if let first = label.first, let last = label.last, letter >= String(first), letter <= String(last) { return label }
            }
            return "#"
        }
        let byBand = Dictionary(grouping: groups) { band($0.title) }
        if byBand.count > 1 {
            return bands.compactMap { label in
                guard let members = byBand[label] else { return nil }
                return Group(id: "range:" + label, title: label, packID: nil, children: bounded(members))
            }
        }
        let letters = Dictionary(grouping: groups) { initial($0.title) }
        if letters.count > 1, letters.count <= maximumRows {
            return letters.keys.sorted().map { label in
                Group(id: "letter:" + label, title: label, packID: nil, children: bounded(letters[label]!))
            }
        }
        let size = Int(ceil(Double(groups.count) / Double(maximumRows)))
        return stride(from: 0, to: groups.count, by: size).map { start in
            let members = Array(groups[start..<min(start + size, groups.count)])
            let first = members[0], last = members[members.count - 1]
            let a = String(first.title.prefix(1)).uppercased(), b = String(last.title.prefix(1)).uppercased()
            let title = a == b ? String(first.title.prefix(10)) + " - " + String(last.title.prefix(10)) : a + " - " + b
            return Group(id: "range:" + first.id, title: title, packID: nil, children: bounded(members))
        }
    }

    private static func categoryFor(_ pack: Pack) -> Category {
        if pack.engine == .neolemmix { return .neolemmix }
        if pack.engine == .lemmings2 { return .lemmings2 }
        if pack.engine == .lemmings3 { return .lemmings3 }
        let name = pack.title.lowercased()
        if name == "tut" || name.contains("tutorial") || name.contains("practice") || name.contains("training") { return .learning }
        if name.contains("magazine") || name.contains("book club") || name.contains("book-club")
            || name.contains("official companion") || name == "save the lemmings" { return .magazines }
        if name.contains("contest") || name.contains("competition") || name.contains("level jam")
            || name.contains("level design game") || name == "comppak" || name == "justdigcomp"
            || name == "group levels" { return .community }
        if name.hasPrefix("dos ") || name.hasPrefix("[dos") || name.hasPrefix("amiga ") || name.hasPrefix("[amiga")
            || name.hasPrefix("genesis ") || name.hasPrefix("[genesis") || name.hasPrefix("psp special")
            || name.contains("remake") || name == "orig extra levels" { return .ports }
        return .fan
    }

    private static func series(_ title: String) -> String {
        let lower = title.lowercased()
        // Archive spelling and suffix variants of the same authored collection.
        let aliases: [(String, String)] = [
            ("geoo", "geoo"), ("elfpak", "elfpack"), ("elfpack", "elfpack"),
            ("timpack", "Timpack"), ("clamspamxmas", "ClamSpam Xmas"), ("clamspam", "ClamSpam"),
            ("grams88", "grams88"), ("lemmy556", "Lemmy556"), ("lemmy 556", "Lemmy556"),
            ("lemmings platinum", "Lemmings Platinum"), ("psp special", "PSP Special"),
            ("killermasters lemmings", "KillerMaster's Lemmings"),
            ("killermaster's lemmings", "KillerMaster's Lemmings"),
            ("ssam1221", "ssam1221's Lemmings"), ("van clan", "Van Clan"),
            ("deceit", "Deceit's Lemmings"), ("oh no more clemmings", "Oh No! More cLemmings"),
            ("oh no! more clemmings", "Oh No! More cLemmings"), ("holiday clemmings", "Holiday cLemmings"),
            ("clemmings ultimate", "cLemmings Ultimate Edition"), ("clemmings", "cLemmings"),
            ("pieuws lemmings 2007", "Pieuw's Lemmings 2007"), ("pieuw's lemmings 2007", "Pieuw's Lemmings 2007"),
            ("ji hoon", "Ji Hoon's Lemmings Remake"), ("lemmings plus dos project", "Lemmings Plus DOS Project"),
            ("dos amiga", "DOS / Amiga"), ("[dos/amiga]", "DOS / Amiga"),
            ("dos ", "DOS"), ("[dos]", "DOS"), ("amiga ", "Amiga"), ("[amiga]", "Amiga"),
            ("genesis ", "Genesis"), ("[genesis]", "Genesis")
        ]
        if let alias = aliases.first(where: { lower.hasPrefix($0.0) }) { return alias.1 }
        var stem = title.replacingOccurrences(of: "_", with: " ")
        for pattern in [#"(?i)\s*\(?version\s*\d+\)?$"#, #"(?i)\s*\(v\d+\)$"#,
                        #"(?i)[\s#(\-]*\d+\)?(?:dos|n|b|\s+preview)?$"#] {
            stem = stem.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        stem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        // A numeric title is a title, not an empty series name.
        return stem.isEmpty ? title : stem
    }
}

extension ClassicFanPack {
  public static func runtimeRoot(for portsRoot: URL) -> URL {
    let bundled = portsRoot.deletingLastPathComponent().appendingPathComponent("FanRuntime", isDirectory: true)
    return FileManager.default.fileExists(atPath: bundled.path) ? bundled : portsRoot
  }
}
