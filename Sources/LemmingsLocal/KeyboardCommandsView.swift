#if os(macOS)
import AppKit
import LemmingsGameArt
#if canImport(NxlvKit)
import NxlvKit
#endif

struct KeyboardCommand: Hashable {
    let keys: String
    let action: String
    let group: String
    var skillTitle: String? = nil

    var displayKeys: String {
        keys.replacingOccurrences(of: "⌃", with: "Ctrl + ")
            .replacingOccurrences(of: "⌥", with: "Option + ")
            .replacingOccurrences(of: "⇧", with: "Shift + ")
            .replacingOccurrences(of: "⌘", with: "Cmd + ")
            .replacingOccurrences(of: "←", with: L10n.text("Left"))
            .replacingOccurrences(of: "→", with: L10n.text("Right"))
            .replacingOccurrences(of: "↑", with: L10n.text("Up"))
            .replacingOccurrences(of: "↓", with: L10n.text("Down"))
    }

    @MainActor static func menuCommands(in menu: NSMenu) -> [KeyboardCommand] {
        let audio = L10n.text("Audio")
        let appMenus = L10n.text("App menus")
        func collect(_ item: NSMenuItem, group: String) -> [KeyboardCommand] {
            guard !item.isHidden else { return [] }
            if let submenu = item.submenu { return submenu.items.flatMap { collect($0, group: group) } }
            guard !item.keyEquivalent.isEmpty else { return [] }
            let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            let modifiers = symbols.filter { item.keyEquivalentModifierMask.contains($0.0) }.map(\.1).joined()
            let key = item.keyEquivalent == " " ? L10n.text("Space") : item.keyEquivalent.uppercased()
            return [.init(keys: modifiers + key, action: item.title, group: group)]
        }
        return menu.items.flatMap { collect($0, group: $0.submenu?.title == audio ? audio : appMenus) }
    }
}

@MainActor final class KeyboardCommandsView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private enum Row {
        case heading(String)
        case command(KeyboardCommand)
    }

    let search = GameSearchField(frame: .zero)
    let category = GamePopUpButton(frame: .zero)
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("command"))
    private let empty = GameLabel(wrappingLabelWithString: L10n.text("No matching commands. Try another word or choose All commands."))
    private let groups: [(title: String, commands: [KeyboardCommand])]
    private var rows: [Row] = []

    override var isFlipped: Bool { true }

    init(commands: [KeyboardCommand]) {
        var seen = Set<KeyboardCommand>()
        let byGroup = Dictionary(grouping: commands.filter { seen.insert($0).inserted }, by: \.group)
        let order = [L10n.text("Gameplay"), L10n.text("Skills"), L10n.text("Speed"), L10n.text("Camera"),
                     L10n.text("Audio"), L10n.text("Hot Seat"), L10n.text("Menus & results"), L10n.text("L2 practice"),
                     L10n.text("Controller"), L10n.text("App menus")]
        let titles = order.filter { byGroup[$0] != nil } + byGroup.keys.filter { !order.contains($0) }.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        groups = titles.compactMap { title in byGroup[title].map { (title, $0) } }
        super.init(frame: .zero)

        search.placeholderString = L10n.text("Search")
        search.setAccessibilityLabel(L10n.text("Search keyboard commands"))
        search.delegate = self
        search.onConfirm = { [weak self] in self?.focusResults() }
        category.addItems(withTitles: [L10n.text("All commands")] + groups.map(\.title))
        category.setAccessibilityLabel(L10n.text("Command category"))
        category.target = self
        category.action = #selector(filterChanged)

        column.minWidth = 0
        column.maxWidth = 1120
        column.resizingMask = []
        table.addTableColumn(column)
        table.style = .plain
        table.headerView = nil
        table.floatsGroupRows = false
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.backgroundColor = .black
        table.gridColor = NSColor(calibratedWhite: 0.15, alpha: 1)
        table.gridStyleMask = .solidHorizontalGridLineMask
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(L10n.text("Keyboard commands"))
        scroll.documentView = table
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .none
        for view in [search, category, scroll, empty] as [NSView] { addSubview(view) }
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let width = bounds.width
        let gap: CGFloat = 12
        let controlHeight: CGFloat = 44
        let font = GameMenuArtwork.renderer()?.font(.small)
        let selectorWidth = max(168, ceil(category.itemTitles.map { GameTextLayout.width(of: $0, font: font) }.max() ?? 0) + 40)
        let stacked = width < selectorWidth + 200 + gap
        search.frame = CGRect(x: 0, y: 0, width: stacked ? width : width - selectorWidth - gap, height: controlHeight)
        category.frame = CGRect(x: stacked ? 0 : search.frame.maxX + gap, y: stacked ? search.frame.maxY + 8 : 0,
                                width: stacked ? width : selectorWidth, height: controlHeight)
        let top = category.frame.maxY + gap
        scroll.frame = CGRect(x: 0, y: top, width: width, height: max(0, bounds.height - top))
        let listWidth = floor(scroll.contentSize.width)
        if column.width != listWidth {
            column.width = listWidth
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: rows.indices))
        }
        empty.frame = CGRect(x: 12, y: top + 12, width: max(0, width - 24),
                             height: KeyboardCommandCell.textHeight(empty.stringValue, width: width - 24, body: true))
    }

    func controlTextDidChange(_ notification: Notification) { refresh() }
    @objc private func filterChanged() { refresh() }

    private func refresh() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let selection = category.indexOfSelectedItem
        rows = groups.enumerated().flatMap { index, group -> [Row] in
            guard selection <= 0 || index == selection - 1 else { return [] }
            let matches = group.commands.filter { row in
                query.isEmpty || "\(row.keys) \(row.displayKeys) \(row.action) \(row.group)".localizedStandardContains(query)
            }
            guard !matches.isEmpty else { return [] }
            let commands = matches.map(Row.command)
            return selection > 0 ? commands : [.heading(group.title)] + commands
        }
        table.deselectAll(nil)
        table.reloadData()
        if !rows.isEmpty { table.scrollRowToVisible(0) }
        empty.isHidden = !rows.isEmpty
        table.isEnabled = !rows.isEmpty
        search.needsDisplay = true
    }

    private func focusResults() {
        guard let window, let first = rows.firstIndex(where: { if case .command = $0 { return true }; return false }) else { return }
        GameScreen.shared.keyboardNavigation.focus(table, in: window)
        table.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
        let clip = scroll.contentView
        let target = CGRect(x: 0, y: table.rect(ofRow: first).minY,
                            width: clip.bounds.width, height: clip.bounds.height)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scroll.reflectScrolledClipView(clip)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .heading = rows[row] { return true }
        return false
    }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !self.tableView(tableView, isGroupRow: row) }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .heading(let title):
            return KeyboardCommandCell.textHeight(title, width: column.width - 24, body: false) + 12
        case .command(let command):
            return KeyboardCommandCell.frames(for: command, width: column.width).height
        }
    }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { KeyboardCommandHighlight() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .heading(let title):
            let label = GameLabel(wrappingLabelWithString: title)
            label.role = .heading
            label.alignment = .left
            let header = NSView(frame: CGRect(x: 0, y: 0, width: column.width, height: self.tableView(tableView, heightOfRow: row)))
            label.frame = header.bounds.insetBy(dx: 12, dy: 6)
            label.autoresizingMask = [.width, .height]
            header.addSubview(label)
            return header
        case .command(let command):
            return KeyboardCommandCell(command: command)
        }
    }
}

@MainActor private final class KeyboardCommandCell: NSView {
    private let command: KeyboardCommand
    private let keys: GameLabel
    private let action: GameLabel
    override var isFlipped: Bool { true }

    init(command: KeyboardCommand) {
        self.command = command
        keys = GameLabel(wrappingLabelWithString: command.displayKeys)
        action = GameLabel(wrappingLabelWithString: command.action)
        super.init(frame: .zero)
        keys.role = .heading
        keys.alignment = .left
        keys.isHidden = command.keys.isEmpty
        addSubview(keys)
        addSubview(action)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(command.keys.isEmpty ? command.action : "\(command.displayKeys). \(command.action)")
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let layout = Self.frames(for: command, width: bounds.width)
        keys.frame = layout.keys
        action.frame = layout.action
    }

    static func textHeight(_ text: String, width: CGFloat, body: Bool) -> CGFloat {
        let font = GameMenuArtwork.renderer()?.font(.small)
        let lines = GameTextLayout.lines(text, width: width, font: font, preservesCase: body).count
        return max(32, CGFloat(lines) * GameTextLayout.linePitch(text, font: font))
    }

    static func frames(for command: KeyboardCommand, width: CGFloat) -> (keys: CGRect, action: CGRect, height: CGFloat) {
        let inset: CGFloat = 12
        let inner = max(1, width - 2 * inset)
        let hasKeys = !command.keys.isEmpty
        let columns = width >= 520 && hasKeys
        let keyWidth = columns ? min(240, floor(inner * 0.37)) : inner
        let keyHeight = hasKeys ? textHeight(command.displayKeys, width: keyWidth, body: false) : 0
        let keyFrame = CGRect(x: inset, y: 8, width: keyWidth, height: keyHeight)
        let actionWidth = columns ? inner - keyWidth - inset : inner
        let actionHeight = textHeight(command.action, width: actionWidth, body: true)
        let actionFrame = CGRect(x: columns ? keyFrame.maxX + inset : inset,
                                 y: columns ? keyFrame.minY : keyFrame.maxY, width: actionWidth, height: actionHeight)
        return (keyFrame, actionFrame, max(keyFrame.maxY, actionFrame.maxY) + 8)
    }
}

@MainActor private final class KeyboardCommandHighlight: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        GameStyle.fill(bounds, NSColor(calibratedWhite: 0.11, alpha: 1))
        if isEmphasized {
            NSColor.white.setStroke()
            let outline = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
            outline.setLineDash([3, 3], count: 2, phase: 0)
            outline.stroke()
        }
    }
}
#endif
