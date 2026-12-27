#if os(macOS)
import AppKit
import LemmingsAppCore
import NxlvKit

/**
 * Asks before the first network count, after the player has a profile.
 * The choice can change in Settings.
 */
@MainActor final class TelemetryConsentWindow {
    static let shared = TelemetryConsentWindow()
    private let telemetry: AnonymousTelemetry
    private var page: GameMenuPage?
    private var answer: ((Bool) -> Void)?
    private var pendingCountry: String?
    private weak var countryButton: GameActionButton?
    var isShowing: Bool { page != nil }
    /// Answers the open question, as Join or Not now would.
    func respond(join: Bool) { answer?(join) }

    init(telemetry: AnonymousTelemetry = .shared) {
        self.telemetry = telemetry
    }

    /// Asked after the first profile exists, so the worldwide total means something to the player.
    func showIfNeeded(in window: NSWindow, worldwide: String = "", completion: @escaping () -> Void) {
        guard telemetry.endpoint != nil, !telemetry.consentDecided else { completion(); return }
        let page = GameMenuPage(title: L10n.text("Join the count?"), subtitle: worldwide)
        page.showsGlobalNavigation = false
        page.backTitle = L10n.text("Not now")
        pendingCountry = nil
        let country = GameActionButton(title: RescueSharingPrivacy.countryTitle(nil), primary: false)
        country.frame = CGRect(x: 160, y: 115, width: 672, height: 64)
        country.wrapsTitle = true
        countryButton = country
        country.onPress = { [weak self, weak window] in
            guard let self, let window else { return }
            RescueSharingMenu.chooseCountry(in: window, selected: self.pendingCountry) { [weak self] code in
                guard let self else { return }
                self.pendingCountry = code
                self.countryButton?.title = RescueSharingPrivacy.countryTitle(code)
                self.countryButton?.setAccessibilityLabel(RescueSharingPrivacy.countryTitle(code))
                self.countryButton?.needsDisplay = true
            }
        }
        page.body.addSubview(country)
        page.addSecondaryAction(L10n.text("Privacy info")) { [weak window] in
            RescueSharingMenu.showPrivacy(in: window)
        }
        let details = [
            L10n.text("Your rescues add to the worldwide total."),
            L10n.text("Choose an optional country team. Public daily rankings ask separately."),
            L10n.text("Anonymous play counts show which levels need work. The service sees your network address."),
            L10n.text("Change this later in Settings > Privacy."),
        ]
        for (index, line) in details.enumerated() {
            let label = GameLabel(labelWithString: line)
            label.frame = CGRect(x: 0, y: 330 - index * 40, width: 992, height: 32)
            page.body.addSubview(label)
        }
        let choose: (Bool) -> Void = { [weak self, weak page] enabled in
            guard let self else { return }
            self.telemetry.decideInitialSharing(enabled, country: self.pendingCountry)
            self.pendingCountry = nil
            if let page { GameScreen.shared.dismiss(page) }
            self.page = nil
            self.answer = nil
            completion()
        }
        answer = choose
        page.onBack = { choose(false) }
        page.addPrimaryAction(L10n.text("Join")) { choose(true) }
        page.preferControllerControl(page.controllerBackButton)
        self.page = page
        GameScreen.shared.present(page, owner: window)
    }
}

/// Reuse the same explicit choice and disclosure in first-run and Settings.
@MainActor enum RescueSharingMenu {
    static func chooseCountry(in window: NSWindow?, selected: String?, onSelect: @escaping (String?) -> Void) {
        let page = GameMenuPage(title: L10n.text("Choose a country"),
            subtitle: L10n.text("Optional. Choose a team for future rescues; never your inferred location."))
        page.showsGlobalNavigation = false
        page.listColumnsEnabled = false
        let select: (String?) -> Void = { [weak page] code in
            onSelect(code)
            if let page { GameScreen.shared.dismiss(page) }
        }
        let none = page.addListAction(L10n.text("No country"), at: 0) { select(nil) }
        var focus = none
        for (index, code) in RescueCountry.sortedCodes().enumerated() {
            let row = page.addListAction(RescueCountry.name(code), at: index + 1) { select(code) }
            if code == selected { focus = row }
        }
        page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
        GameScreen.shared.present(page, owner: window, focus: focus)
    }

    static func showPrivacy(in window: NSWindow?, text: String = RescueSharingPrivacy.fullText) {
        let page = GameMenuPage(title: L10n.text("Privacy"))
        page.showsGlobalNavigation = false
        page.scrollableBodyHeight = 400
        let reading = RescuePrivacyReadingView(text: text)
        reading.frame = page.body.bounds
        reading.autoresizingMask = [.width, .height]
        page.body.addSubview(reading)
        page.onBack = { [weak page] in if let page { GameScreen.shared.dismiss(page) } }
        GameScreen.shared.present(page, owner: window, focus: page.controllerBackButton)
    }
}

@MainActor private final class RescuePrivacyReadingView: NSView {
    private let scroll = NSScrollView()
    private let document = GameSettingsDocument()
    private let label: GameLabel
    override var isFlipped: Bool { true }

    init(text: String) {
        label = GameLabel(wrappingLabelWithString: text)
        super.init(frame: .zero)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.documentView = document
        label.alignment = .left
        document.addSubview(label)
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        let width = max(1, scroll.contentSize.width - 32)
        label.preferredMaxLayoutWidth = width
        let height = label.intrinsicContentSize.height
        label.frame = CGRect(x: 16, y: 12, width: width, height: height)
        document.setFrameSize(NSSize(width: scroll.contentSize.width, height: max(scroll.contentSize.height, height + 24)))
    }
}

/// Resolves the public aggregate identifiers without guessing a private level identity.
enum TelemetryLevelTarget: Equatable {
    case classic(ClassicTitle, index: Int)
    case lemmings2(tribe: Int, index: Int)
    case lemmings3(tribe: Int, index: Int)

    init?(key: String) {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let game = String(parts[0]), level = String(parts[1])
        if game == "lemmings2" {
            let components = level.split(separator: "-")
            guard components.count == 2, components[0].first == "t", components[1].first == "l",
                  let tribe = Int(components[0].dropFirst()), let number = Int(components[1].dropFirst()),
                  (1...12).contains(tribe), (1...10).contains(number) else { return nil }
            self = .lemmings2(tribe: tribe - 1, index: number - 1)
        } else {
            guard level.hasPrefix("level-"), let number = Int(level.dropFirst(6)), number > 0 else { return nil }
            if game == "lemmings3" {
                guard number <= 90 else { return nil }
                self = .lemmings3(tribe: (number - 1) / 30, index: (number - 1) % 30)
            } else {
                guard let title = ClassicTitle(rawValue: game),
                      title != .lemmings2TheTribes, title != .lemmings3TheChronicles,
                      let maximum = title.expectedLevelCount, number <= maximum else { return nil }
                self = .classic(title, index: number - 1)
            }
        }
    }
}

/**
 * Shows local counts and, with an owner token, shared daily totals.
 */
@MainActor final class TelemetryDashboard {
    static let shared = TelemetryDashboard()
    var onStartLevel: ((TelemetryLevelTarget) -> Void)?
    private let telemetry: AnonymousTelemetry
    private var page: GameMenuPage?
    private var summary: AnonymousTelemetrySummary
    private var shared = false
    private var days = 30
    private var notice = L10n.text("This Mac only. Shared counts need the owner access token.")
    private weak var daysButton: NSButton?

    init(telemetry: AnonymousTelemetry = .shared) {
        self.telemetry = telemetry
        summary = telemetry.localSummary()
    }

    /// Shared counts are an owner tool. Players see this Mac's counts only.
    /// The owner reveals them with a saved token or by holding Option while opening the page.
    static func ownerToolsRevealed(telemetry: AnonymousTelemetry,
                                   modifiers: NSEvent.ModifierFlags = NSEvent.modifierFlags) -> Bool {
        telemetry.endpoint != nil && (telemetry.savedDashboardToken != nil || modifiers.contains(.option))
    }

    func show(owner: NSWindow?, ownerTools: Bool? = nil) {
        if let page, GameScreen.shared.contains(page) { GameScreen.shared.present(page, owner: owner); return }
        let ownerTools = telemetry.endpoint != nil && (ownerTools ?? Self.ownerToolsRevealed(telemetry: telemetry))
        summary = telemetry.localSummary()
        shared = false
        days = 30
        notice = ownerTools
            ? L10n.text("This Mac only. Shared counts need the owner access token.")
            : L10n.text("This Mac")
        let page = GameMenuPage(title: L10n.text("Play insights"), subtitle: L10n.text("Aggregate counts"))
        page.onBack = { [weak self, weak page] in
            if let page { GameScreen.shared.dismiss(page) }
            self?.page = nil
        }
        if ownerTools {
            page.addPrimaryAction(L10n.text("Load shared")) { [weak self] in self?.askForToken() }
            page.addSecondaryAction(L10n.text("This Mac")) { [weak self] in
                guard let self else { return }
                self.summary = self.telemetry.localSummary()
                self.shared = false
                self.notice = L10n.text("This Mac only. Shared counts need the owner access token.")
                self.daysButton?.isEnabled = false
                self.refresh()
            }
            daysButton = page.addSecondaryAction(L10n.text("Last 30 days"), at: 1) { [weak self] in
                guard let self else { return }
                self.days = self.days == 30 ? 7 : 30
                self.daysButton?.title = self.days == 30 ? L10n.text("Last 30 days") : L10n.text("Last 7 days")
                self.daysButton?.needsDisplay = true
                if self.shared { self.askForToken() }
            }
            daysButton?.isEnabled = false
        } else {
            daysButton = nil
        }
        self.page = page
        refresh()
        GameScreen.shared.present(page, owner: owner)
    }

    private func askForToken() {
        guard let owner = page?.window, telemetry.endpoint != nil else { return }
        if let token = telemetry.savedDashboardToken {
            loadShared(token: token)
            return
        }
        let alert = NSAlert()
        alert.messageText = L10n.text("Load shared play counts")
        let field = NSSecureTextField(frame: CGRect(x: 0, y: 0, width: 340, height: 26))
        field.placeholderString = L10n.text("Access token")
        field.setAccessibilityLabel(L10n.text("Dashboard access token"))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: L10n.text("Load"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        alert.beginSheetModal(for: owner) { [weak self] choice in
            let token = field.stringValue
            field.stringValue = ""
            guard choice == .alertFirstButtonReturn, let self else { return }
            self.loadShared(token: token)
        }
    }

    func loadShared(token: String) {
        notice = L10n.text("Loading shared counts…")
        summary = .init(days: days, counts: [])
        shared = false
        daysButton?.isEnabled = false
        refresh()
        Task { [weak self] in
            guard let self else { return }
            do {
                let loaded = try await telemetry.sharedSummary(token: token, days: days)
                guard page != nil else { return }
                summary = loaded
                shared = true
                daysButton?.isEnabled = true
                notice = L10n.text("Installs: all-time. Activity: last \(days) days. Opted-in devices only.")
            } catch {
                notice = L10n.text("Could not load shared counts. Check the token and service.")
            }
            refresh()
        }
    }

    private func refresh() {
        guard let page else { return }
        page.body.subviews.forEach { $0.removeFromSuperview() }
        let counts = summary.counts
        let starts = summary.total(.levelStart)
        let wins = summary.total(.levelWin)
        let fails = summary.total(.levelFail)
        let solo = summary.total(.levelStart, mode: "solo")
        let hotSeat = summary.total(.levelStart, mode: "hot_seat")
        let today = Self.utcDay()
        let activeToday = counts.filter { $0.event == AnonymousTelemetryEvent.Kind.activeDay.rawValue && $0.day == today }
            .reduce(0) { $0 + $1.count }
        card(L10n.text("OPTED-IN INSTALLS"), shared ? summary.optedInInstalls.map(String.init) ?? "N/A" : "N/A",
             x: 0, y: 338, in: page.body)
        card(L10n.text("LEVEL STARTS"), String(starts), x: 252, y: 338, in: page.body)
        card(L10n.text("WINS / FAILS"), "\(wins) / \(fails)", x: 504, y: 338, in: page.body)
        card(L10n.text("ALL MUSIC CHOSEN"), String(summary.total(.allSoundtracksSelected)), x: 756, y: 338, in: page.body)
        label(L10n.text("ACTIVE TODAY  \(shared ? String(activeToday) : "N/A")    SOLO  \(solo)    HOT SEAT  \(hotSeat)    MUSIC FINISHED  \(summary.total(.allSoundtracksDownloaded))"),
              x: 0, y: 287, width: 992, role: .heading, in: page.body)
        label(L10n.text("LEVELS WITH THE MOST FAILED OR UNFINISHED STARTS"), x: 0, y: 240,
              width: 992, role: .heading, in: page.body)
        let levels = summary.hardestLevels
        if levels.isEmpty {
            label(L10n.text("No level starts yet"), x: 0, y: 202, width: 992, in: page.body)
        }
        for (index, level) in levels.prefix(5).enumerated() {
            let y = CGFloat(202 - index * 39)
            let target = TelemetryLevelTarget(key: level.key)
            let counts = L10n.text("\(level.starts) starts   \(level.wins) wins   \(level.fails) fails")
            let button = TelemetryLevelButton(title: Self.levelName(level.key), counts: counts) { [weak self] in
                guard let self, let target else { return }
                self.onStartLevel?(target)
            }
            button.frame = CGRect(x: 0, y: y, width: 992, height: 34)
            button.isEnabled = target != nil && onStartLevel != nil
            let name = button.isEnabled ? L10n.text("Start \(Self.levelName(level.key))") : Self.levelName(level.key)
            button.setAccessibilityLabel(name + ", " + counts)
            if target == nil {
                button.setAccessibilityHelp(L10n.text("These counts combine multiple levels."))
            }
            page.body.addSubview(button)
        }
        label(notice, x: 0, y: 0, width: 992, in: page.body)
        page.needsDisplay = true
    }

    private func card(_ title: String, _ value: String, x: CGFloat, y: CGFloat, in view: NSView) {
        let card = TelemetryCard(frame: CGRect(x: x, y: y, width: 236, height: 100))
        let heading = label(title, x: 12, y: 58, width: 212, role: .heading, in: card)
        heading.setAccessibilityLabel(title)
        let number = label(value, x: 12, y: 13, width: 212, role: .title, in: card)
        number.setAccessibilityLabel("\(title): \(value)")
        view.addSubview(card)
    }

    @discardableResult private func label(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat,
                                          role: GameTypography.Role = .body, in view: NSView) -> GameLabel {
        let label = GameLabel(labelWithString: value)
        label.role = role
        label.frame = CGRect(x: x, y: y, width: width, height: 32)
        view.addSubview(label)
        return label
    }

    private static func levelName(_ key: String) -> String {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return L10n.text("Level") }
        let game = parts[0], level = parts[1]
        if game == "fan" { return L10n.text("Fan levels") }
        if game == "lemmings2" { return L10n.text("Lemmings 2 · \(level)") }
        if game == "lemmings3" { return L10n.text("Lemmings 3 · \(level)") }
        return "\(ClassicTitle(rawValue: game)?.displayName ?? L10n.text("Classic")) · \(level)"
    }

    private static func utcDay() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

@MainActor private final class TelemetryLevelButton: GameActionButton {
    private let counts: String
    init(title: String, counts: String, onPress: @escaping () -> Void) {
        self.counts = counts
        super.init(title: title, primary: false, onPress: onPress)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        GameStoneButton.draw(bounds, selected: isEnabled && isHighlighted, pixel: 1)
        GameControlText.draw(title, in: CGRect(x: 12, y: 0, width: 570, height: bounds.height), enabled: isEnabled)
        GameControlText.draw(counts, in: CGRect(x: 594, y: 0, width: 386, height: bounds.height), enabled: isEnabled)
        GameControlText.focus(self)
    }
}

@MainActor private final class TelemetryCard: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        GameDisplayPanel.draw(bounds)
    }
}
#endif
