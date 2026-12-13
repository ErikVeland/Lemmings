import CoreGraphics
import Foundation
import NxlvKit

/// Fixed TV viewports share the same bitmap rectangles for drawing and focus.
public enum TVMenuPresentation {
    public static func homePage(_ source: GameFrontEnd.Page) -> GameFrontEnd.Page {
        var page = source
        page.subtitle = source.subtitle.components(separatedBy: "\n").filter { !$0.isEmpty }.joined(separator: "  ")
        page.subtitleRuns = []
        return page
    }

    /// Give native directional focus a path through text with no buttons of its own.
    public static func readingStops(in layout: GameFrontEnd.Layout, viewportHeight: CGFloat,
                                    pinnedHeight: CGFloat) -> [CGRect] {
        let available = viewportHeight - pinnedHeight
        guard available > 0, layout.size.height > viewportHeight + 1 else { return [] }
        let controls = layout.targets.filter(\.action.enabled).map(\.frame)
        let unavailable = layout.targets.filter { !$0.action.enabled }.map(\.frame)
        var spans: [CGRect] = []
        for frame in ([layout.subtitle] + layout.details + unavailable).filter({ !$0.isEmpty }).sorted(by: { $0.minY < $1.minY }) {
            if let last = spans.last, last.intersects(frame) || frame.minY - last.maxY <= 32,
               !controls.contains(where: { $0.intersects(last.union(frame)) }) {
                spans[spans.count - 1] = last.union(frame)
            } else {
                spans.append(frame)
            }
        }
        let stride = max(16, floor(available / 3))
        return spans.flatMap { span in
            let count = max(1, Int(ceil(span.height / stride)))
            return (0..<count).map { index in
                let top = span.minY + floor(span.height * CGFloat(index) / CGFloat(count))
                let bottom = index == count - 1 ? span.maxY : span.minY + floor(span.height * CGFloat(index + 1) / CGFloat(count))
                return CGRect(x: span.minX, y: top, width: span.width, height: bottom - top)
            }
        }
    }

    public static func homeScale(_ preferred: CGFloat, page: GameFrontEnd.Page, width: CGFloat, height: CGFloat) -> CGFloat {
        guard page.home else { return preferred }
        for scale in stride(from: Int(preferred), through: 1, by: -1) {
            let value = CGFloat(scale)
            if homeLayout(page, width: width / value, height: height / value).size.height <= height / value {
                return value
            }
        }
        return 1
    }

    public static func homeLayout(_ page: GameFrontEnd.Page, width: CGFloat, height: CGFloat) -> GameFrontEnd.Layout {
        if page.home { return titleLayout(page, width: width, height: height) }
        let isGame: (GameFrontEnd.Action) -> Bool = {
            $0.id.hasPrefix("family.") || ["classic", "neolemmix", "l2", "l3"].contains($0.id)
        }
        if width < 500 {
            var stacked = page
            let destinations = page.rows.filter(isGame)
            let sessions = page.rows.filter { !isGame($0) }
            stacked.gameLibrary = false
            stacked.rows = destinations + sessions
            if let first = sessions.first, !destinations.isEmpty {
                stacked.rowGroupStarts.insert(first.id)
                stacked.rowHeadings[first.id] = L10n.text("Routes")
            }
            return GameFrontEnd.layout(stacked, width: width, minimumHeight: height)
        }
        let gap: CGFloat = 6, inset: CGFloat = 16
        let boardWidth = min(1200, width - 16), x = (width - boardWidth) / 2
        let inner = boardWidth - inset * 2
        let library = page.rows.filter(isGame)
        let centred = library.isEmpty
        let leadingWidth = centred ? min(inner, max(floor(inner * 0.45), 420)) : floor(inner * 0.30)
        let leadingX = centred ? x + (boardWidth - leadingWidth) / 2 : x + inset
        let libraryX = x + inset + leadingWidth + 16
        let libraryWidth = inner - leadingWidth - 16
        let libraryIDs = Set(library.map(\.id))
        let saved = page.rows.filter { !libraryIDs.contains($0.id) }
        var heading = CGRect(x: leadingX, y: 20, width: leadingWidth, height: 56)
        var targets: [GameFrontEnd.Target] = []
        var leftY = heading.maxY + 12
        for action in saved {
            let rowHeight = max(centred ? 48 : 36, GameTextLayout.height(action.title, width: leadingWidth - 48) + 8)
            targets.append(.init(action: action, frame: CGRect(x: leadingX, y: leftY, width: leadingWidth, height: rowHeight)))
            leftY += rowHeight + gap
        }
        let games = CGRect(x: libraryX, y: 20, width: libraryWidth, height: 22)
        var rightY: CGFloat = library.isEmpty ? 0 : games.maxY + 8
        let namedGames = library.filter { $0.gameLogo == nil }
        let minimumCell = namedGames.flatMap { $0.title.split(whereSeparator: \.isWhitespace) }
            .map { GameTextLayout.width(of: String($0)) + 48 }.max() ?? 44
        let gameColumns = min(3, max(1, Int((libraryWidth + gap) / (minimumCell + gap))))
        for (actions, columns, logo) in [(namedGames, gameColumns, false),
                                         (library.filter { $0.gameLogo != nil }, 2, true)] where !actions.isEmpty {
            let cell = (libraryWidth - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let rowHeight = logo ? CGFloat(56) : max(36, actions.map {
                GameTextLayout.height($0.title, width: cell - 48) + 8
            }.max() ?? 44)
            for (index, action) in actions.enumerated() {
                let count = min(columns, actions.count - (index / columns) * columns)
                let rowCell = (libraryWidth - CGFloat(count - 1) * gap) / CGFloat(count)
                targets.append(.init(action: action, frame: CGRect(x: libraryX + CGFloat(index % columns) * (rowCell + gap),
                    y: rightY + CGFloat(index / columns) * (rowHeight + gap), width: rowCell, height: rowHeight)))
            }
            rightY += CGFloat((actions.count + columns - 1) / columns) * (rowHeight + gap) + 4
        }
        var initials = CGRect(x: x + inset, y: max(leftY, rightY), width: inner,
            height: GameTextLayout.height(page.homeInitials, width: inner))
        var subtitle = CGRect(x: x + inset, y: initials.maxY + 6, width: inner,
            height: GameTextLayout.height(page.subtitle, width: inner))
        let footer = page.orderedFooter
        let icons = footer.filter { ["settings", "whatsNew"].contains($0.id) }
        let captions = footer.filter { !["settings", "whatsNew"].contains($0.id) }
        let footerMinimumCell = captions.flatMap { $0.title.split(whereSeparator: \.isWhitespace) }
            .map { GameTextLayout.width(of: String($0)) + 24 }.max() ?? 44
        let columns = max(1, min(footer.count, Int((inner + gap) / (max(44, footerMinimumCell) + gap))))
        let footerGrid = GameFooterGrid(actions: captions + icons, columns: columns, alignTrailing: false)
        let cell = (inner - CGFloat(footerGrid.columns - 1) * gap) / CGFloat(footerGrid.columns)
        let footerHeight = max(44, captions.map {
            GameTextLayout.height($0.title, width: cell - 24) + 8
        }.max() ?? 44)
        let footerY = subtitle.maxY + 8
        let footerTotalHeight = CGFloat(footerGrid.rows) * footerHeight + CGFloat(max(0, footerGrid.rows - 1)) * gap
        var contentHeight = footerY + footerTotalHeight + 20
        let logoGrowth = min(max(0, rightY - leftY) + max(0, height - contentHeight),
            max(0, GameMenuLogo.preferredHeight(width: heading.width) - heading.height))
        let contentGrowth = max(0, leftY + logoGrowth - max(leftY, rightY))
        heading.size.height += logoGrowth
        targets = targets.map { target in
            .init(action: target.action, frame: target.frame.offsetBy(dx: 0,
                dy: libraryIDs.contains(target.action.id) ? 0 : logoGrowth))
        }
        initials.origin.y += contentGrowth
        subtitle.origin.y += contentGrowth
        contentHeight += contentGrowth
        let actualHeight = max(height, contentHeight)
        let offset = floor((actualHeight - contentHeight) / 2)
        targets = targets.map { .init(action: $0.action, frame: $0.frame.offsetBy(dx: 0, dy: offset)) }
        for slot in footerGrid.slots {
            targets.append(.init(action: slot.action, frame: footerGrid.frame(for: slot,
                x: x + inset, y: actualHeight - footerTotalHeight - 20, width: inner,
                height: footerHeight, gap: gap, rowGap: gap)))
        }
        return .init(size: CGSize(width: width, height: actualHeight),
            board: CGRect(x: x, y: offset + 4, width: boardWidth, height: actualHeight - offset - 8),
            heading: heading.offsetBy(dx: 0, dy: offset), subtitle: subtitle.offsetBy(dx: 0, dy: offset),
            preview: .zero, details: [], targets: targets, initials: initials.offsetBy(dx: 0, dy: offset),
            rowHeadings: library.isEmpty ? [] : [(L10n.text("Games"), games.offsetBy(dx: 0, dy: offset))])
    }

    private static func titleLayout(_ page: GameFrontEnd.Page, width: CGFloat, height: CGFloat) -> GameFrontEnd.Layout {
        let content = min(620, width - 64), x = (width - content) / 2
        let heading = CGRect(x: x, y: 18, width: content, height: min(92, GameMenuLogo.preferredHeight(width: content)))
        let initials = CGRect(x: x, y: heading.maxY + 6, width: content,
            height: GameTextLayout.height(page.homeInitials, width: content))
        let subtitle = CGRect(x: x, y: initials.maxY + 4, width: content,
            height: GameTextLayout.height(page.subtitle, width: content))
        let primary = page.rows.first { $0.enabled && $0.primary }
        let secondary = page.rows.filter { $0.id != primary?.id }
        let peers = secondary.filter { $0.id == "play" } + secondary.filter { $0.id != "play" } + page.orderedFooter
        var y = subtitle.maxY + 12
        var targets: [GameFrontEnd.Target] = []
        if let primary {
            let size = max(52, GameTextLayout.height(primary.title, width: content - 48) + 12)
            targets.append(.init(action: primary, frame: CGRect(x: x, y: y, width: content, height: size)))
            y += size + 16
        }
        let grid = GameListGrid(actions: peers, width: content, maximumColumns: 2, minimumColumnWidth: 120,
            gap: 10, rowGap: 8, minimumHeight: 44, captionInset: 24, alignColumns: true)
        targets += grid.targets.map { .init(action: $0.action, frame: $0.frame.offsetBy(dx: x, dy: y)) }
        let usedHeight = y + grid.height + 18
        let offset = floor(max(0, (height - usedHeight) / 2))
        return .init(size: CGSize(width: width, height: max(height, usedHeight)),
            board: CGRect(x: x - 16, y: offset, width: content + 32, height: usedHeight),
            heading: heading.offsetBy(dx: 0, dy: offset), subtitle: subtitle.offsetBy(dx: 0, dy: offset),
            preview: .zero, details: [],
            targets: targets.map { .init(action: $0.action, frame: $0.frame.offsetBy(dx: 0, dy: offset)) },
            initials: initials.offsetBy(dx: 0, dy: offset), compactActionPanel: true)
    }

    private static func settingsWidth(_ page: GameFrontEnd.Page, width: CGFloat) -> CGFloat {
        min(page.settingsTabs == nil ? 1100 : 820, width - 16)
    }

    private static func settingsGrid(_ page: GameFrontEnd.Page, actions: [GameFrontEnd.Action], width: CGFloat) -> GameListGrid {
        GameListGrid(actions: actions, width: width, columnsEnabled: !page.singleColumnRows,
            minimumColumnWidth: page.settingsIndex ? 164 : 260,
            gap: 8, minimumHeight: 44, captionInset: 24, rowHeadings: page.rowHeadings,
            groupStarts: page.rowGroupStarts, alignColumns: page.settingsIndex)
    }

    public static func settingsLayout(_ page: GameFrontEnd.Page, width: CGFloat, height: CGFloat) -> GameFrontEnd.Layout {
        let boardWidth = settingsWidth(page, width: width), x = (width - boardWidth) / 2, inner = boardWidth - 32
        let heading = CGRect(x: x + 16, y: 16, width: inner,
            height: max(32, GameTextLayout.height(page.title, width: inner, face: .large)))
        let subtitle = CGRect(x: x + 16, y: heading.maxY, width: inner,
            height: GameTextLayout.height(page.subtitle, width: inner))
        var targets: [GameFrontEnd.Target] = []
        var y = subtitle.maxY + 12
        let grid = settingsGrid(page, actions: page.rows, width: inner)
        targets += grid.targets.map { .init(action: $0.action, frame: $0.frame.offsetBy(dx: x + 16, dy: y)) }
        let headings = grid.headings.map { ($0.0, $0.1.offsetBy(dx: x + 16, dy: y)) }
        if !page.rows.isEmpty { y += grid.height + 8 }
        var details: [CGRect] = []
        let readingWidth = min(720, inner)
        for (index, text) in page.details.enumerated() {
            let face: GameMenuTypography.Face = page.detailTitles.contains(index) ? .large : .small
            let size = GameTextLayout.height(text, width: readingWidth, face: face)
            details.append(CGRect(x: (width - readingWidth) / 2, y: y, width: readingWidth, height: size))
            y += size + page.detailGap
        }
        let footer = page.orderedFooter
        let footerColumns = max(1, min(3, footer.count))
        let loneSettingsBack = page.settingsTabs != nil && footer.count == 1 && footer[0].isBackNavigation
        let footerWidth = loneSettingsBack ? min(220, inner) : inner
        let footerCell = (footerWidth - CGFloat(footerColumns - 1) * 8) / CGFloat(footerColumns)
        let footerHeight = max(44, footer.map {
            GameTextLayout.height($0.visibleTitle, width: footerCell - ($0.primary ? 48 : 24)) + 12
        }.max() ?? 44)
        let footerY = y + 8
        for (index, action) in footer.enumerated() {
            targets.append(.init(action: action, frame: CGRect(x: x + 16 + CGFloat(index % footerColumns) * (footerCell + 8),
                y: footerY + CGFloat(index / footerColumns) * (footerHeight + 8), width: footerCell, height: footerHeight)))
        }
        let footerRows = (footer.count + footerColumns - 1) / footerColumns
        let contentHeight = footer.isEmpty ? y + 16 : footerY + CGFloat(footerRows) * (footerHeight + 8) + 8
        let actualHeight = max(height, contentHeight)
        let offset: CGFloat = 0
        return .init(size: CGSize(width: width, height: actualHeight),
            board: CGRect(x: x, y: 4 + offset, width: boardWidth, height: contentHeight - 8),
            heading: heading.offsetBy(dx: 0, dy: offset), subtitle: subtitle.offsetBy(dx: 0, dy: offset),
            preview: .zero, details: details,
            targets: targets.map { .init(action: $0.action, frame: $0.frame.offsetBy(dx: 0, dy: offset)) },
            rowHeadings: headings.map { ($0.0, $0.1.offsetBy(dx: 0, dy: offset)) },
            compactActionPanel: true)
    }
}
